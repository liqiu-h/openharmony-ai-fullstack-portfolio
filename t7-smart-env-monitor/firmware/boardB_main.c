/*
 * 适用平台：九联星闪开发板，海思 WS63E 芯片（nearlink_dk_3863）
 * boardB_main.c —— 星闪+Wi-Fi 智能边缘网关固件（SLE Server + Wi-Fi STA + MQTT Client）
 *
 * 硬件接线（板B）：
 *   1. 外接带底板 LED 模块 : SIG/IN -> GPIO02（高电平点亮：灭/常亮/慢闪/快闪）
 *   2. 板载通风模拟 LED    : GPIO10（低电平点亮：50Hz PWM 占空比 0%/50%/100% 模拟通风窗 0/45/90 度）
 *   3. Wi-Fi 热点配置      : SSID="abc", PWD="123456789", Broker="tcp://192.168.43.9:1883"
 */
#include <stdio.h>
#include <string.h>
#include "hal.h"
#include "protocol.h"
#include "hysteresis.h"

#define LED_PIN          2U      /* 外接 LED 模块信号脚 -> GPIO02 */
#define SERVO_PWM_PIN    10U     /* 板载 LED 模拟通风窗 -> GPIO10 */
#define OFFLINE_AFTER_S  15L     /* 连续 15 秒无板A星闪帧判离线（3 × 5s） */
#define WIFI_SSID        "abc"
#define WIFI_PWD         "123456789"
#define MQTT_URI         "tcp://192.168.43.9:1883"

static ThresholdParams g_th;
static EnvLevel g_level         = LEVEL_NORMAL;
static EnvLevel g_last_reported = LEVEL_NORMAL;
static char g_mode[12]          = "auto";   /* auto / manual */
static char g_led[12]           = "off";    /* off / on / slow / fast */
static int  g_servo             = 0;        /* 0 / 45 / 90 */

static float g_temp = 0.0f, g_humi = 0.0f, g_pres = 0.0f;
static int   g_lux  = 0;
static bool  g_occ  = false;
static bool  g_node_online = false;
static long  g_uptime_s = 0;
static long  g_last_rx_s = -100;

static void safe_copy(char *dst, size_t cap, const char *src)
{
    snprintf(dst, cap, "%s", src);
}

static void apply_actuators(void)
{
    if (strcmp(g_mode, "auto") == 0) {
        if (!g_node_online) {
            /* 协议第 5 节：节点离线时 LED 快闪，通风窗保持安全角度不变 */
            safe_copy(g_led, sizeof(g_led), "fast");
        } else {
            switch (g_level) {
            case LEVEL_ALARM:
                g_servo = 90;
                safe_copy(g_led, sizeof(g_led), "fast");
                break;
            case LEVEL_WATCH:
                g_servo = 45;
                safe_copy(g_led, sizeof(g_led), "slow");
                break;
            default:
                g_servo = 0;
                safe_copy(g_led, sizeof(g_led), "off");
                break;
            }
        }
    }
    hal_pwm_set_angle(SERVO_PWM_PIN, (uint8_t)g_servo);
}

static void publish_state(void)
{
    char buf[200];
    const char *lv = g_node_online ? hyst_level_str(g_level) : "offline";
    json_actuator(buf, sizeof(buf), g_servo, g_led, g_mode, lv, g_uptime_s);
    (void)hal_mqtt_publish(TOPIC_ACTUATOR, buf);
}

static void evaluate_and_report(bool force_publish)
{
    char buf[240];
    EnvLevel prev = g_level;
    g_level = hyst_evaluate(&g_th, g_level, g_temp, g_humi);

    apply_actuators();

    if (g_level != g_last_reported) {
        if (g_level == LEVEL_ALARM) {
            bool t_hi = (g_temp >= g_th.temp_alarm);
            bool h_hi = (g_humi >= g_th.humi_alarm);
            const char *atype = (t_hi && h_hi) ? "both_high" : (t_hi ? "temp_high" : "humi_high");
            float val = t_hi ? g_temp : g_humi;
            float thv = t_hi ? g_th.temp_alarm : g_th.humi_alarm;
            const char *act = (strcmp(g_mode, "auto") == 0)
                ? "LED快闪，通风打开90°" : "手动模式：仅告警记录，执行器保持不变";
            json_alarm(buf, sizeof(buf), atype, val, thv, act, g_uptime_s);
            (void)hal_mqtt_publish(TOPIC_ALARM, buf);
        } else if (g_last_reported == LEVEL_ALARM) {
            json_alarm(buf, sizeof(buf), "recovered", g_temp, g_th.temp_release,
                       "LED熄灭，通风关闭", g_uptime_s);
            (void)hal_mqtt_publish(TOPIC_ALARM, buf);
        }
        g_last_reported = g_level;
    }

    if (force_publish || g_level != prev) {
        publish_state();
    }
}

/* ---- SLE 收到来自板 A 的字节流（按单字节状态机喂入，杜绝死循环与粘包问题） ---- */
void boardB_on_sle_bytes(const uint8_t *data, uint16_t len)
{
    uint8_t cmd = 0;
    uint8_t payload[FRAME_MAX_PAYLOAD + 1];
    uint16_t plen = 0;
    char logbuf[200];

    for (uint16_t i = 0; i < len; i++) {
        int r = frame_feed_byte(data[i], &cmd, payload, &plen);
        if (r <= 0) {
            continue;
        }
        payload[plen <= FRAME_MAX_PAYLOAD ? plen : FRAME_MAX_PAYLOAD] = '\0';
        hal_lock();
        bool was_offline = !g_node_online;
        g_node_online = true;
        g_last_rx_s = g_uptime_s;

        if (cmd == CMD_TELEMETRY) {
            float v = 0.0f;
            bool b = false;
            if (json_get_num((const char *)payload, "temp", &v)) { g_temp = v; }
            if (json_get_num((const char *)payload, "humi", &v)) { g_humi = v; }
            if (json_get_num((const char *)payload, "lux",  &v)) { g_lux  = (int)v; }
            if (json_get_num((const char *)payload, "pres", &v)) { g_pres = v; }
            if (json_get_bool((const char *)payload, "occupancy", &b)) { g_occ = b; }

            /* 先透传遥测 JSON 给 App，再执行迟滞状态机与执行器同步 */
            (void)hal_mqtt_publish(TOPIC_TELEMETRY, (const char *)payload);
            evaluate_and_report(true);

            char st[16], sh[16];
            fmt_fixed1(st, sizeof(st), g_temp);
            fmt_fixed1(sh, sizeof(sh), g_humi);
            snprintf(logbuf, sizeof(logbuf),
                     "[B] SLE->MQTT temp=%s humi=%s lux=%d occ=%d level=%s led=%s vent=%d",
                     st, sh, g_lux, g_occ ? 1 : 0, hyst_level_str(g_level), g_led, g_servo);
            hal_uart_log(logbuf);
        } else if (cmd == CMD_STATUS) {
            (void)hal_mqtt_publish(TOPIC_STATUS, (const char *)payload);
            if (was_offline) {
                evaluate_and_report(true);
            }
        }
        hal_unlock();
    }
}

/* ---- 手机 App 下发控制命令（MQTT 回调） ---- */
void boardB_on_mqtt_message(const char *topic, const char *payload)
{
    if (topic == NULL || payload == NULL || strcmp(topic, TOPIC_COMMAND) != 0) {
        return;
    }
    char cmd[24] = { 0 };
    char s[24]   = { 0 };
    char logbuf[160];
    float v = 0.0f;

    if (!json_get_str(payload, "cmd", cmd, sizeof(cmd))) {
        return;
    }
    snprintf(logbuf, sizeof(logbuf), "[B] MQTT cmd=%s payload=%s", cmd, payload);
    hal_uart_log(logbuf);

    hal_lock();
    if (strcmp(cmd, "set_thresholds") == 0) {
        if (json_get_num(payload, "temp_alarm",   &v)) { g_th.temp_alarm   = v; }
        if (json_get_num(payload, "humi_alarm",   &v)) { g_th.humi_alarm   = v; }
        if (json_get_num(payload, "temp_warn",    &v)) { g_th.temp_warn    = v; }
        if (json_get_num(payload, "humi_warn",    &v)) { g_th.humi_warn    = v; }
        if (json_get_num(payload, "temp_release", &v)) { g_th.temp_release = v; }
        if (json_get_num(payload, "humi_release", &v)) { g_th.humi_release = v; }
        if (g_node_online) {
            evaluate_and_report(true);
        } else {
            publish_state();
        }
        hal_unlock();
        return;
    } else if (strcmp(cmd, "set_mode") == 0 && json_get_str(payload, "mode", s, sizeof(s))) {
        if (strcmp(s, "auto") == 0 || strcmp(s, "manual") == 0) {
            safe_copy(g_mode, sizeof(g_mode), s);
            apply_actuators();
        }
    } else if (strcmp(cmd, "resume_auto") == 0) {
        safe_copy(g_mode, sizeof(g_mode), "auto");
        apply_actuators();
    } else if (strcmp(cmd, "set_led") == 0 && strcmp(g_mode, "manual") == 0 &&
               json_get_str(payload, "state", s, sizeof(s))) {
        if (strcmp(s, "off") == 0 || strcmp(s, "on") == 0 ||
            strcmp(s, "slow") == 0 || strcmp(s, "fast") == 0) {
            safe_copy(g_led, sizeof(g_led), s);
        }
    } else if (strcmp(cmd, "set_servo") == 0 && strcmp(g_mode, "manual") == 0 &&
               json_get_num(payload, "angle", &v)) {
        int a = (int)v;
        if (a >= 0 && a <= 180) {
            g_servo = a;
            hal_pwm_set_angle(SERVO_PWM_PIN, (uint8_t)g_servo);
        }
    }
    publish_state();
    hal_unlock();
}

/* ---- 主循环：250ms 节拍（精准驱动快闪 2Hz / 慢闪 0.5Hz + 1s 离线计时） ---- */
int boardB_app_main(void)
{
    hal_uart_log("[B] boot: T7 NearLink+WiFi edge gateway v1.1 (WS63E)");
    hyst_reset(&g_th);

    hal_gpio_init_out(LED_PIN);
    hal_gpio_write(LED_PIN, false);
    hal_pwm_init(SERVO_PWM_PIN);
    hal_pwm_set_angle(SERVO_PWM_PIN, 0);

    /* 先启动星闪 SLE Server 广播，让板 A 随时能配对连入 */
    hal_sle_init_server();
    hal_uart_log("[B] SLE server advertising as T7_ENV_GW");

    /* 连接手机 2.4GHz 热点并启动 MQTT 客户端（带断线自动重连） */
    if (hal_wifi_connect(WIFI_SSID, WIFI_PWD) == 0) {
        hal_uart_log("[B] Wi-Fi connected to hotspot 'abc'");
    } else {
        hal_uart_log("[B] Wi-Fi initial connect failed, background MQTT task will retry");
    }
    (void)hal_mqtt_subscribe(TOPIC_COMMAND);
    (void)hal_mqtt_start(MQTT_URI);

    uint32_t tick250 = 0;
    for (;;) {
        hal_msleep(250);
        tick250++;

        /* 外接 LED 模块（GPIO02 高电平亮）：
         *   fast : 250ms 翻转一次（每秒闪 2 下）
         *   slow : 1000ms 翻转一次（亮 1s / 灭 1s）
         *   on   : 常亮
         *   off  : 熄灭
         */
        hal_lock();
        bool led_on = false;
        if (strcmp(g_led, "fast") == 0) {
            led_on = ((tick250 & 1U) != 0U);
        } else if (strcmp(g_led, "slow") == 0) {
            led_on = (((tick250 / 4U) & 1U) != 0U);
        } else if (strcmp(g_led, "on") == 0) {
            led_on = true;
        } else {
            led_on = false;
        }
        hal_gpio_write(LED_PIN, led_on);

        /* 每满 4 个 250ms = 1 秒，推进网关秒级时钟与离线检测 */
        if ((tick250 % 4U) == 0U) {
            g_uptime_s++;

            if (g_node_online && (g_uptime_s - g_last_rx_s) > OFFLINE_AFTER_S) {
                char buf[200];
                g_node_online = false;
                apply_actuators();
                publish_state();
                json_alarm(buf, sizeof(buf), "offline", 0.0f, 0.0f,
                           "LED红灯快闪，通风保持安全开度", g_uptime_s);
                (void)hal_mqtt_publish(TOPIC_ALARM, buf);
                hal_uart_log("[B] WARN: sensor node offline (>15s no SLE frame)");
            }

            if ((g_uptime_s % 10L) == 0L) {
                publish_state();
            }
        }
        hal_unlock();
    }
    return 0;
}
