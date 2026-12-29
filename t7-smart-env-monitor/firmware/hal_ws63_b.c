/*
 * 适用平台：九联星闪开发板，海思 WS63E 芯片（nearlink_dk_3863）
 * hal_ws63_b.c —— 板 B（边缘网关）WS63E SDK 硬件适配层实现：
 *   - GPIO02 外接带底板 LED 模块（告警灯）
 *   - GPIO10 板载 LED 50Hz 软件 PWM（0%/50%/100% 占空比等效模拟通风窗 0/45/90 度）
 *   - 星闪 SLE Server（广播名 T7_ENV_GW，接收板 A 帧回调喂给 boardB_on_sle_bytes）
 *   - Wi-Fi STA + 基于 lwIP Socket 的自包含 MQTT 3.1.1 客户端（带自动保活与断线重连）
 */
#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "common_def.h"
#include "securec.h"
#include "soc_osal.h"
#include "systick.h"
#include "cmsis_os2.h"
#include "ohos_init.h"
#include "pinctrl.h"
#include "gpio.h"
#include "wifi_device.h"
#include "wifi_event.h"
#include "wifi_scan_info.h"
#include "lwip/inet.h"
#include "lwip/netifapi.h"
#include "lwip/sockets.h"
#include "sle_server_sdk.h"
#include "sle_errcode.h"
#include "hal.h"

extern int boardB_app_main(void);

static osal_mutex g_hal_b_mutex;
static bool g_hal_b_mutex_inited = false;

void hal_lock(void)
{
    if (g_hal_b_mutex_inited) {
        (void)osal_mutex_lock(&g_hal_b_mutex);
    }
}

void hal_unlock(void)
{
    if (g_hal_b_mutex_inited) {
        (void)osal_mutex_unlock(&g_hal_b_mutex);
    }
}

void hal_msleep(uint32_t ms)
{
    (void)osal_msleep(ms);
}

int hal_uart_log(const char *line)
{
    if (line != NULL) {
        printf("%s\r\n", line);
    }
    return 0;
}

/* ==================== GPIO & 板载 GPIO10 50Hz 软件 PWM ==================== */
static volatile uint8_t g_vent_angle = 0;
static uint32_t g_vent_pin = 10U;
static bool g_vent_pwm_started = false;

int hal_gpio_init_out(uint32_t pin)
{
    (void)uapi_gpio_init();
    (void)uapi_pin_set_mode((pin_t)pin, PIN_MODE_0);
    return (uapi_gpio_set_dir((pin_t)pin, GPIO_DIRECTION_OUTPUT) == ERRCODE_SUCC) ? 0 : -1;
}

void hal_gpio_write(uint32_t pin, bool high)
{
    (void)uapi_gpio_set_val((pin_t)pin, high ? GPIO_LEVEL_HIGH : GPIO_LEVEL_LOW);
}

/* 板载 GPIO10 低电平点亮：0°=常灭，45°=10ms亮/10ms灭(50%亮度无频闪)，90°=常亮 */
static void *VentPwmTask(const char *arg)
{
    unused(arg);
    uint32_t phase = 0;
    for (;;) {
        uint8_t ang = g_vent_angle;
        if (ang == 0U) {
            (void)uapi_gpio_set_val((pin_t)g_vent_pin, GPIO_LEVEL_HIGH);
            (void)osal_msleep(50);
        } else if (ang >= 90U) {
            (void)uapi_gpio_set_val((pin_t)g_vent_pin, GPIO_LEVEL_LOW);
            (void)osal_msleep(50);
        } else {
            phase ^= 1U;
            (void)uapi_gpio_set_val((pin_t)g_vent_pin, phase ? GPIO_LEVEL_LOW : GPIO_LEVEL_HIGH);
            (void)osal_msleep(10);
        }
    }
    return NULL;
}

int hal_pwm_init(uint32_t pin)
{
    g_vent_pin = pin;
    (void)hal_gpio_init_out(pin);
    (void)uapi_gpio_set_val((pin_t)pin, GPIO_LEVEL_HIGH); /* 默认灭 */
    if (!g_vent_pwm_started) {
        g_vent_pwm_started = true;
        osThreadAttr_t attr = {
            .name = "VentPwmTask",
            .stack_size = 0x1000,
            .priority = 25,
        };
        (void)osThreadNew((osThreadFunc_t)VentPwmTask, NULL, &attr);
    }
    return 0;
}

void hal_pwm_set_angle(uint32_t pin, uint8_t angle)
{
    unused(pin);
    g_vent_angle = angle;
}

/* ==================== SLE Server ==================== */
static void t7_sle_rx_hook(uint8_t *buf, uint16_t len)
{
    if (buf != NULL && len > 0) {
        boardB_on_sle_bytes(buf, len);
    }
}

int hal_sle_init_server(void)
{
    sle_uart_server_register_msg(t7_sle_rx_hook);
    (void)osal_msleep(500);
    return (sle_uart_server_init() == ERRCODE_SLE_SUCCESS) ? 0 : -1;
}

/* ==================== Wi-Fi STA 连接 ==================== */
#define T7_WIFI_IFNAME "wlan0"

static volatile int g_wifi_connected = 0;
static volatile int g_wifi_scan_done = 0;
static bool g_wifi_sta_inited = false;
static wifi_scan_info_stru g_scan_list[32];
static char g_saved_ssid[33] = { 0 };
static char g_saved_pwd[65]  = { 0 };

static void t7_wifi_conn_cb(int32_t state, const wifi_linked_info_stru *info, int32_t reason)
{
    unused(info);
    g_wifi_connected = (state == WIFI_STATE_AVALIABLE) ? 1 : 0;
    printf("[B][WiFi] state=%d reason=%d\r\n", (int)state, (int)reason);
}

static void t7_wifi_scan_cb(int32_t state, int32_t size)
{
    unused(state);
    unused(size);
    g_wifi_scan_done = 1;
}

static wifi_event_stru g_t7_wifi_ev = {
    .wifi_event_connection_changed = t7_wifi_conn_cb,
    .wifi_event_scan_state_changed = t7_wifi_scan_cb,
};

int hal_wifi_connect(const char *ssid, const char *pwd)
{
    if (ssid == NULL || ssid[0] == '\0') {
        return -1;
    }
    snprintf(g_saved_ssid, sizeof(g_saved_ssid), "%s", ssid);
    snprintf(g_saved_pwd,  sizeof(g_saved_pwd),  "%s", (pwd != NULL) ? pwd : "");

    if (!g_wifi_sta_inited) {
        if (wifi_register_event_cb(&g_t7_wifi_ev) != ERRCODE_SUCC) {
            printf("[B][WiFi] register event cb fail\r\n");
            return -1;
        }
        while (wifi_is_wifi_inited() == 0) {
            (void)osal_msleep(100);
        }
        if (wifi_sta_enable() != ERRCODE_SUCC) {
            printf("[B][WiFi] wifi_sta_enable fail\r\n");
            return -1;
        }
        g_wifi_sta_inited = true;
    }

    size_t ssid_len = strlen(g_saved_ssid);
    size_t pwd_len  = strlen(g_saved_pwd);

    for (uint32_t attempt = 0; attempt < 3; attempt++) {
        wifi_sta_config_stru cfg;
        (void)memset_s(&cfg, sizeof(cfg), 0, sizeof(cfg));
        (void)memcpy_s(cfg.ssid, sizeof(cfg.ssid), g_saved_ssid, ssid_len);
        if (pwd_len > 0) {
            (void)memcpy_s(cfg.pre_shared_key, sizeof(cfg.pre_shared_key), g_saved_pwd, pwd_len);
        }
        cfg.security_type = (pwd_len > 0) ? WIFI_SEC_TYPE_WPA2PSK : WIFI_SEC_TYPE_OPEN;
        cfg.ip_type = DHCP;

        g_wifi_scan_done = 0;
        (void)wifi_sta_scan();
        for (uint32_t w = 0; w < 40 && g_wifi_scan_done == 0; w++) {
            (void)osal_msleep(100);
        }

        uint32_t cnt = 32;
        (void)memset_s(g_scan_list, sizeof(g_scan_list), 0, sizeof(g_scan_list));
        if (wifi_sta_get_scan_info(g_scan_list, &cnt) == ERRCODE_SUCC) {
            for (uint32_t i = 0; i < cnt; i++) {
                if (strcmp(g_scan_list[i].ssid, g_saved_ssid) == 0) {
                    (void)memcpy_s(cfg.bssid, sizeof(cfg.bssid), g_scan_list[i].bssid, sizeof(cfg.bssid));
                    if ((int)g_scan_list[i].security_type >= 0) {
                        cfg.security_type = g_scan_list[i].security_type;
                    }
                    printf("[B][WiFi] found hotspot '%s' sec=%d\r\n", g_saved_ssid, (int)cfg.security_type);
                    break;
                }
            }
        }

        g_wifi_connected = 0;
        if (wifi_sta_connect(&cfg) == ERRCODE_SUCC) {
            for (uint32_t w = 0; w < 80 && g_wifi_connected == 0; w++) {
                (void)osal_msleep(100);
            }
            if (g_wifi_connected != 0) {
                struct netif *nif = netifapi_netif_find(T7_WIFI_IFNAME);
                if (nif != NULL && netifapi_dhcp_start(nif) == ERR_OK) {
                    for (uint32_t dw = 0; dw < 120 && g_wifi_connected != 0; dw++) {
                        if (ip_addr_isany(&nif->ip_addr) == 0) {
                            printf("[B][WiFi] DHCP IP: %s\r\n", ipaddr_ntoa(&nif->ip_addr));
                            return 0;
                        }
                        (void)osal_msleep(100);
                    }
                }
            }
        }
        (void)wifi_sta_disconnect();
        g_wifi_connected = 0;
        (void)osal_msleep(500);
    }
    return -1;
}

/* ==================== 轻量自包含 MQTT 3.1.1 客户端（lwIP Socket + 自动重连） ==================== */
static int g_mqtt_sock = -1;
static volatile bool g_mqtt_ready = false;
static osal_mutex g_mqtt_tx_lock;
static bool g_mqtt_lock_inited = false;
static char g_broker_host[64] = "192.168.43.9";
static uint16_t g_broker_port = 1883;
static char g_sub_topic[96]   = "hongmeng/t7/gateway/command";

static int mqtt_enc_varlen(uint8_t *out, uint32_t len)
{
    int n = 0;
    do {
        uint8_t d = (uint8_t)(len % 128U);
        len /= 128U;
        if (len > 0) {
            d |= 0x80U;
        }
        out[n++] = d;
    } while (len > 0 && n < 4);
    return n;
}

static bool sock_send_all(int fd, const uint8_t *buf, size_t len)
{
    size_t sent = 0;
    while (sent < len) {
        int r = lwip_send(fd, buf + sent, len - sent, 0);
        if (r <= 0) {
            return false;
        }
        sent += (size_t)r;
    }
    return true;
}

static void parse_broker_uri(const char *uri)
{
    if (uri == NULL) {
        return;
    }
    const char *p = strstr(uri, "://");
    p = (p != NULL) ? (p + 3) : uri;
    const char *colon = strchr(p, ':');
    if (colon != NULL) {
        size_t hlen = (size_t)(colon - p);
        if (hlen >= sizeof(g_broker_host)) {
            hlen = sizeof(g_broker_host) - 1;
        }
        memcpy(g_broker_host, p, hlen);
        g_broker_host[hlen] = '\0';
        int port = atoi(colon + 1);
        if (port > 0 && port < 65536) {
            g_broker_port = (uint16_t)port;
        }
    } else {
        snprintf(g_broker_host, sizeof(g_broker_host), "%s", p);
    }
}

static int mqtt_connect_once(void)
{
    struct sockaddr_in addr;
    (void)memset_s(&addr, sizeof(addr), 0, sizeof(addr));
    addr.sin_family = AF_INET;
    addr.sin_port   = htons(g_broker_port);
    addr.sin_addr.s_addr = inet_addr(g_broker_host);

    int fd = lwip_socket(AF_INET, SOCK_STREAM, 0);
    if (fd < 0) {
        return -1;
    }
    struct timeval tv = { .tv_sec = 5, .tv_usec = 0 };
    (void)lwip_setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof(tv));
    (void)lwip_setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, sizeof(tv));

    if (lwip_connect(fd, (struct sockaddr *)&addr, sizeof(addr)) != 0) {
        lwip_close(fd);
        return -1;
    }

    /* 1) 发送 MQTT 3.1.1 CONNECT 报文 */
    const char *cid = "t7_boardB_ws63";
    uint16_t cid_len = (uint16_t)strlen(cid);
    uint8_t pkt[64];
    uint32_t rem = 10U + 2U + cid_len;
    int pos = 0;
    pkt[pos++] = 0x10U;
    pos += mqtt_enc_varlen(&pkt[pos], rem);
    pkt[pos++] = 0x00U; pkt[pos++] = 0x04U;
    pkt[pos++] = 'M';   pkt[pos++] = 'Q'; pkt[pos++] = 'T'; pkt[pos++] = 'T';
    pkt[pos++] = 0x04U; /* Protocol Level 4 = MQTT 3.1.1 */
    pkt[pos++] = 0x02U; /* Clean Session */
    pkt[pos++] = 0x00U; pkt[pos++] = 0x3CU; /* KeepAlive 60s */
    pkt[pos++] = (uint8_t)(cid_len >> 8);
    pkt[pos++] = (uint8_t)(cid_len & 0xFFU);
    memcpy(&pkt[pos], cid, cid_len);
    pos += cid_len;

    if (!sock_send_all(fd, pkt, (size_t)pos)) {
        lwip_close(fd);
        return -1;
    }

    uint8_t connack[4] = { 0 };
    int r = lwip_recv(fd, connack, 4, 0);
    if (r < 4 || connack[0] != 0x20U || connack[3] != 0x00U) {
        lwip_close(fd);
        return -1;
    }

    /* 2) 发送 SUBSCRIBE 订阅下行控制主题 */
    if (g_sub_topic[0] != '\0') {
        uint8_t subpkt[160];
        uint16_t tlen = (uint16_t)strlen(g_sub_topic);
        uint32_t srem = 2U + 2U + tlen + 1U;
        int sp = 0;
        subpkt[sp++] = 0x82U; /* SUBSCRIBE fixed header */
        sp += mqtt_enc_varlen(&subpkt[sp], srem);
        subpkt[sp++] = 0x00U; subpkt[sp++] = 0x01U; /* Packet ID 1 */
        subpkt[sp++] = (uint8_t)(tlen >> 8);
        subpkt[sp++] = (uint8_t)(tlen & 0xFFU);
        memcpy(&subpkt[sp], g_sub_topic, tlen);
        sp += tlen;
        subpkt[sp++] = 0x00U; /* QoS 0 */
        if (!sock_send_all(fd, subpkt, (size_t)sp)) {
            lwip_close(fd);
            return -1;
        }
    }
    return fd;
}

static void *MqttWorkerTask(const char *arg)
{
    unused(arg);
    static uint8_t rx_buf[1024];
    size_t rx_len = 0;
    uint64_t last_ping_ms = 0;

    for (;;) {
        if (g_wifi_connected == 0 && g_saved_ssid[0] != '\0') {
            printf("[B][MQTT] Wi-Fi offline, reconnecting hotspot '%s' ...\r\n", g_saved_ssid);
            (void)hal_wifi_connect(g_saved_ssid, g_saved_pwd);
        }

        if (!g_mqtt_ready) {
            int fd = mqtt_connect_once();
            if (fd < 0) {
                printf("[B][MQTT] connect %s:%u failed, retry in 3s ...\r\n",
                       g_broker_host, (unsigned)g_broker_port);
                (void)osal_msleep(3000);
                continue;
            }
            (void)osal_mutex_lock(&g_mqtt_tx_lock);
            g_mqtt_sock = fd;
            g_mqtt_ready = true;
            (void)osal_mutex_unlock(&g_mqtt_tx_lock);
            rx_len = 0;
            last_ping_ms = uapi_systick_get_ms();
            printf("[B][MQTT] Connected to %s:%u & subscribed '%s'!\r\n",
                   g_broker_host, (unsigned)g_broker_port, g_sub_topic);
        }

        /* 使用 select 轮询接收（200ms 超时），兼顾下行命令实时响应与定时 PINGREQ */
        fd_set rfds;
        FD_ZERO(&rfds);
        FD_SET(g_mqtt_sock, &rfds);
        struct timeval tv = { .tv_sec = 0, .tv_usec = 200000 };
        int sel = lwip_select(g_mqtt_sock + 1, &rfds, NULL, NULL, &tv);
        if (sel > 0 && FD_ISSET(g_mqtt_sock, &rfds)) {
            if (rx_len >= sizeof(rx_buf) - 1) {
                rx_len = 0;
            }
            int n = lwip_recv(g_mqtt_sock, rx_buf + rx_len, sizeof(rx_buf) - rx_len, 0);
            if (n <= 0) {
                printf("[B][MQTT] Broker connection lost, reconnecting ...\r\n");
                (void)osal_mutex_lock(&g_mqtt_tx_lock);
                lwip_close(g_mqtt_sock);
                g_mqtt_sock = -1;
                g_mqtt_ready = false;
                (void)osal_mutex_unlock(&g_mqtt_tx_lock);
                (void)osal_msleep(1000);
                continue;
            }
            rx_len += (size_t)n;

            /* 流式切分所有已到齐的 MQTT 报文 */
            while (rx_len >= 2) {
                uint8_t hdr = rx_buf[0];
                uint32_t mult = 1;
                uint32_t rem_len = 0;
                size_t idx = 1;
                bool complete_varint = false;
                while (idx < rx_len && idx <= 4) {
                    uint8_t eb = rx_buf[idx++];
                    rem_len += (uint32_t)(eb & 0x7FU) * mult;
                    if ((eb & 0x80U) == 0) {
                        complete_varint = true;
                        break;
                    }
                    mult *= 128U;
                }
                if (!complete_varint) {
                    if (rx_len > 4) {
                        rx_len = 0;
                    }
                    break;
                }
                size_t pkt_total = idx + rem_len;
                if (pkt_total > sizeof(rx_buf)) {
                    rx_len = 0;
                    break;
                }
                if (rx_len < pkt_total) {
                    break; /* 半包，继续收 */
                }

                /* 处理 PUBLISH 下行消息 */
                if ((hdr & 0xF0U) == 0x30U && rem_len >= 2U) {
                    size_t p = idx;
                    uint16_t tlen = (uint16_t)(((uint16_t)rx_buf[p] << 8) | rx_buf[p + 1]);
                    p += 2;
                    uint8_t qos = (uint8_t)((hdr >> 1) & 0x03U);
                    size_t pid_bytes = (qos > 0) ? 2U : 0U;
                    if (p + tlen + pid_bytes <= pkt_total) {
                        char topic[96];
                        char payload[320];
                        size_t tc = (tlen < sizeof(topic) - 1) ? tlen : (sizeof(topic) - 1);
                        memcpy(topic, &rx_buf[p], tc);
                        topic[tc] = '\0';
                        p += tlen;
                        if (qos == 1U) {
                            uint8_t ack[4] = { 0x40U, 0x02U, rx_buf[p], rx_buf[p + 1] };
                            (void)osal_mutex_lock(&g_mqtt_tx_lock);
                            if (g_mqtt_sock >= 0) {
                                (void)sock_send_all(g_mqtt_sock, ack, 4);
                            }
                            (void)osal_mutex_unlock(&g_mqtt_tx_lock);
                        }
                        p += pid_bytes;
                        size_t plen = pkt_total - p;
                        size_t pc = (plen < sizeof(payload) - 1) ? plen : (sizeof(payload) - 1);
                        memcpy(payload, &rx_buf[p], pc);
                        payload[pc] = '\0';
                        boardB_on_mqtt_message(topic, payload);
                    }
                }

                if (rx_len > pkt_total) {
                    memmove(rx_buf, rx_buf + pkt_total, rx_len - pkt_total);
                }
                rx_len -= pkt_total;
            }
        }

        /* 每 20 秒发一次 PINGREQ 保活 */
        uint64_t now_ms = uapi_systick_get_ms();
        if (g_mqtt_ready && (now_ms - last_ping_ms) >= 20000ULL) {
            uint8_t ping[2] = { 0xC0U, 0x00U };
            (void)osal_mutex_lock(&g_mqtt_tx_lock);
            if (g_mqtt_sock >= 0 && !sock_send_all(g_mqtt_sock, ping, 2)) {
                lwip_close(g_mqtt_sock);
                g_mqtt_sock = -1;
                g_mqtt_ready = false;
            }
            (void)osal_mutex_unlock(&g_mqtt_tx_lock);
            last_ping_ms = now_ms;
        }
    }
    return NULL;
}

int hal_mqtt_subscribe(const char *topic)
{
    if (topic != NULL && topic[0] != '\0') {
        snprintf(g_sub_topic, sizeof(g_sub_topic), "%s", topic);
    }
    return 0;
}

int hal_mqtt_start(const char *broker_uri)
{
    parse_broker_uri(broker_uri);
    if (!g_mqtt_lock_inited) {
        (void)osal_mutex_init(&g_mqtt_tx_lock);
        g_mqtt_lock_inited = true;
    }
    osThreadAttr_t attr = {
        .name = "MqttWorkerTask",
        .stack_size = 0x3000,
        .priority = 24,
    };
    return (osThreadNew((osThreadFunc_t)MqttWorkerTask, NULL, &attr) != NULL) ? 0 : -1;
}

int hal_mqtt_publish(const char *topic, const char *json)
{
    if (!g_mqtt_ready || topic == NULL || json == NULL) {
        return -1;
    }
    uint16_t tlen = (uint16_t)strlen(topic);
    uint16_t plen = (uint16_t)strlen(json);
    uint32_t rem  = 2U + tlen + plen;
    uint8_t pkt[420];
    if (rem + 5U > sizeof(pkt)) {
        return -1;
    }
    int pos = 0;
    pkt[pos++] = 0x30U; /* PUBLISH QoS 0 */
    pos += mqtt_enc_varlen(&pkt[pos], rem);
    pkt[pos++] = (uint8_t)(tlen >> 8);
    pkt[pos++] = (uint8_t)(tlen & 0xFFU);
    memcpy(&pkt[pos], topic, tlen);
    pos += tlen;
    memcpy(&pkt[pos], json, plen);
    pos += plen;

    int rc = -1;
    (void)osal_mutex_lock(&g_mqtt_tx_lock);
    if (g_mqtt_ready && g_mqtt_sock >= 0) {
        if (sock_send_all(g_mqtt_sock, pkt, (size_t)pos)) {
            rc = 0;
        } else {
            lwip_close(g_mqtt_sock);
            g_mqtt_sock = -1;
            g_mqtt_ready = false;
        }
    }
    (void)osal_mutex_unlock(&g_mqtt_tx_lock);
    return rc;
}

/* ==================== OpenHarmony / LiteOS 任务入口 ==================== */
static void *T7BoardBTask(const char *arg)
{
    unused(arg);
    (void)osal_mutex_init(&g_hal_b_mutex);
    g_hal_b_mutex_inited = true;
    (void)boardB_app_main();
    return NULL;
}

static void T7BoardBEntry(void)
{
    osThreadAttr_t attr = {
        .name = "T7BoardBTask",
        .stack_size = 0x4000,
        .priority = 24,
    };
    osal_kthread_lock();
    if (osThreadNew((osThreadFunc_t)T7BoardBTask, NULL, &attr) == NULL) {
        printf("[B] Failed to create T7BoardBTask!\r\n");
    }
    osal_kthread_unlock();
}

APP_FEATURE_INIT(T7BoardBEntry);
