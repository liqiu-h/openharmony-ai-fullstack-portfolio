/*
 * 适用平台：九联星闪开发板，海思 WS63E 芯片（nearlink_dk_3863）
 * boardA_main.c —— 星闪传感采集节点固件（SLE Client）
 *
 * 硬件接线（板A + 面包板，全部传感器统一 3.3V 供电）：
 *   1. AHT20 + BMP280 : SDA -> GPIO15 (I2C1_SDA), SCL -> GPIO16 (I2C1_SCL)
 *   2. HS-S20B 光敏    : S   -> GPIO09 (ADC_CHANNEL_2, 2U)
 *   3. SR602 人体红外  : OUT -> GPIO06 (普通数字输入，内部下拉，高电平=有人)
 *   4. 板载心跳 LED    : GPIO10（低电平点亮，每发送一轮 SLE 数据闪烁一次）
 */
#include <stdio.h>
#include <string.h>
#include "hal.h"
#include "protocol.h"
#include "sensors.h"

#define IR_PIN             6U      /* SR602 OUT -> GPIO06 */
#define LIGHT_ADC_CHANNEL  2U      /* HS-S20B S -> GPIO09 (ADC_CHANNEL_2) */
#define HB_LED_PIN         10U     /* 九联板载 LED -> GPIO10（低电平亮） */
#define SAMPLE_PERIOD_MS   5000U   /* 5 秒采样上报周期 */

int boardA_app_main(void)
{
    char json[240];
    char logbuf[256];
    uint8_t frame[FRAME_MAX_PAYLOAD + 8];
    long tick = 0;

    hal_uart_log("[A] boot: T7 NearLink sensor node v1.1 (WS63E)");

    hal_gpio_init_out(HB_LED_PIN);
    hal_gpio_write(HB_LED_PIN, true); /* 板载灯高电平熄灭 */
    hal_gpio_init_in(IR_PIN);
    hal_adc_init();
    hal_i2c_init();

    bool aht_ok = (aht20_init() == 0);
    hal_uart_log(aht_ok ? "[A] AHT20 init OK (0x38)" : "[A] AHT20 init FAIL - check GPIO15/16 & 3V3");

    bool bmp_ok = (bmp280_init() == 0);
    if (bmp_ok) {
        snprintf(logbuf, sizeof(logbuf), "[A] BMP280 init OK (addr=0x%02X)", (unsigned)bmp280_get_addr());
        hal_uart_log(logbuf);
    } else {
        hal_uart_log("[A] BMP280 init FAIL - check I2C wiring");
    }

    hal_sle_init_client();
    hal_uart_log("[A] SLE client started, scanning for gateway T7_ENV_GW ...");

    for (;;) {
        float t = 0.0f, h = 0.0f, p = 0.0f;
        uint16_t light_mv = 0;

        /* 若上电时 I2C 模块接触不良，运行期自动重试初始化 */
        if (!aht_ok) {
            aht_ok = (aht20_init() == 0);
        }
        if (!bmp_ok) {
            bmp_ok = (bmp280_init() == 0);
        }

        bool ok_t = aht_ok ? aht20_read(&t, &h) : false;
        bool ok_p = bmp_ok ? bmp280_read(&p) : false;
        bool ok_l = (hal_adc_read_mv(LIGHT_ADC_CHANNEL, &light_mv) == 0);
        bool occ  = hal_gpio_read(IR_PIN);

        if (!ok_t) {
            t = 0.0f;
            h = 0.0f;
        }
        if (!ok_p) {
            p = 0.0f;
        }
        /* 九联板 + HS-S20B：强光电压高，室内正常约 900~1200 mV -> 换算为约 300~400 lux */
        int lux = ok_l ? (int)((uint32_t)light_mv / 3U) : 0;

        /* 1) 发送 telemetry 帧 */
        json_telemetry(json, sizeof(json), t, h, lux, p, occ, tick * 5);
        uint16_t n = frame_pack(CMD_TELEMETRY, (const uint8_t *)json,
                                (uint16_t)strlen(json), frame, sizeof(frame));
        int tx_rc = -1;
        if (n > 0 && hal_sle_is_ready()) {
            tx_rc = hal_sle_send(frame, n);
        }

        /* 板载 LED 闪亮 80ms 作为采样与星闪发送心跳指示，同时给 SLE 协议栈留帧间隔 */
        hal_gpio_write(HB_LED_PIN, false);
        hal_msleep(80);
        hal_gpio_write(HB_LED_PIN, true);

        /* 2) 发送 status 心跳帧（每采样周期一条，与 protocol.md 3.2 一致） */
        if (hal_sle_is_ready()) {
            json_status(json, sizeof(json), true, -52, "1.1");
            n = frame_pack(CMD_STATUS, (const uint8_t *)json,
                           (uint16_t)strlen(json), frame, sizeof(frame));
            if (n > 0) {
                (void)hal_sle_send(frame, n);
            }
        }

        char st[16], sh[16], sp[16];
        fmt_fixed1(st, sizeof(st), t);
        fmt_fixed1(sh, sizeof(sh), h);
        fmt_fixed1(sp, sizeof(sp), p);
        snprintf(logbuf, sizeof(logbuf),
                 "[A] tick=%ld temp=%sC humi=%s%% lux=%d(%umV) pres=%shPa occ=%d sle=%s",
                 tick, st, sh, lux, (unsigned)light_mv, sp, occ ? 1 : 0,
                 (tx_rc == 0) ? "TX_OK" : (hal_sle_is_ready() ? "TX_ERR" : "WAIT_GW"));
        hal_uart_log(logbuf);

        tick++;
        hal_msleep(SAMPLE_PERIOD_MS - 80U);
    }
    return 0;
}
