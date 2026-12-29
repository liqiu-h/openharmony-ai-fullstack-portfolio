/*
 * 适用平台：九联星闪开发板，海思 WS63E 芯片（nearlink_dk_3863）
 * sensors.c —— AHT20 / BMP280 寄存器级驱动（自动兼容 BMP280 0x77 与 0x76 双地址）
 */
#include <stdio.h>
#include <string.h>
#include "sensors.h"
#include "hal.h"

/* ============================ AHT20 (0x38) ============================ */
#define AHT20_ADDR 0x38

int aht20_init(void)
{
    hal_msleep(40);
    uint8_t rst = 0xBA;
    (void)hal_i2c_write(AHT20_ADDR, &rst, 1);
    hal_msleep(25);

    uint8_t cmd[3] = { 0xBE, 0x08, 0x00 };
    if (hal_i2c_write(AHT20_ADDR, cmd, 3) != 0) {
        return -1;
    }
    hal_msleep(15);
    return 0;
}

bool aht20_read(float *temp_c, float *humi_pct)
{
    uint8_t cmd[3] = { 0xAC, 0x33, 0x00 };
    if (hal_i2c_write(AHT20_ADDR, cmd, 3) != 0) {
        return false;
    }
    hal_msleep(80);

    uint8_t d[7] = { 0 };
    if (hal_i2c_read(AHT20_ADDR, d, 7) != 0) {
        return false;
    }
    if ((d[0] & 0x80) != 0) {
        hal_msleep(30);
        if (hal_i2c_read(AHT20_ADDR, d, 7) != 0 || (d[0] & 0x80) != 0) {
            return false;
        }
    }

    uint32_t raw_h = ((uint32_t)d[1] << 12) | ((uint32_t)d[2] << 4) | (d[3] >> 4);
    uint32_t raw_t = (((uint32_t)d[3] & 0x0F) << 16) | ((uint32_t)d[4] << 8) | d[5];

    *humi_pct = (float)raw_h * 100.0f / 1048576.0f;
    *temp_c   = (float)raw_t * 200.0f / 1048576.0f - 50.0f;
    return true;
}

/* ============================ BMP280 (0x77 / 0x76) ============================ */
typedef struct {
    uint16_t dig_T1;
    int16_t  dig_T2, dig_T3;
    uint16_t dig_P1;
    int16_t  dig_P2, dig_P3, dig_P4, dig_P5, dig_P6, dig_P7, dig_P8, dig_P9;
    int32_t  t_fine;
} BmpCalib;

static BmpCalib g_bmp;
static uint8_t  g_bmp_addr = 0x77;

uint8_t bmp280_get_addr(void)
{
    return g_bmp_addr;
}

static bool bmp280_probe_addr(uint8_t addr)
{
    uint8_t id = 0;
    if (hal_i2c_writeread(addr, 0xD0, &id, 1) != 0) {
        return false;
    }
    /* 0x58/0x56/0x57 为 BMP280，0x60 为同系列兼容 BME280 */
    return (id == 0x58 || id == 0x56 || id == 0x57 || id == 0x60);
}

int bmp280_init(void)
{
    if (bmp280_probe_addr(0x77)) {
        g_bmp_addr = 0x77;
    } else if (bmp280_probe_addr(0x76)) {
        g_bmp_addr = 0x76;
    } else {
        return -1;
    }

    uint8_t c[24] = { 0 };
    if (hal_i2c_writeread(g_bmp_addr, 0x88, c, 24) != 0) {
        return -2;
    }

    g_bmp.dig_T1 = (uint16_t)(c[0] | ((uint16_t)c[1] << 8));
    g_bmp.dig_T2 = (int16_t)(c[2] | ((uint16_t)c[3] << 8));
    g_bmp.dig_T3 = (int16_t)(c[4] | ((uint16_t)c[5] << 8));
    g_bmp.dig_P1 = (uint16_t)(c[6] | ((uint16_t)c[7] << 8));
    g_bmp.dig_P2 = (int16_t)(c[8] | ((uint16_t)c[9] << 8));
    g_bmp.dig_P3 = (int16_t)(c[10] | ((uint16_t)c[11] << 8));
    g_bmp.dig_P4 = (int16_t)(c[12] | ((uint16_t)c[13] << 8));
    g_bmp.dig_P5 = (int16_t)(c[14] | ((uint16_t)c[15] << 8));
    g_bmp.dig_P6 = (int16_t)(c[16] | ((uint16_t)c[17] << 8));
    g_bmp.dig_P7 = (int16_t)(c[18] | ((uint16_t)c[19] << 8));
    g_bmp.dig_P8 = (int16_t)(c[20] | ((uint16_t)c[21] << 8));
    g_bmp.dig_P9 = (int16_t)(c[22] | ((uint16_t)c[23] << 8));

    uint8_t cfg[2] = { 0xF5, 0x1C };
    (void)hal_i2c_write(g_bmp_addr, cfg, 2);
    uint8_t cm[2] = { 0xF4, 0x27 };
    (void)hal_i2c_write(g_bmp_addr, cm, 2);
    return 0;
}

bool bmp280_read(float *pres_hpa)
{
    uint8_t d[6] = { 0 };
    if (hal_i2c_writeread(g_bmp_addr, 0xF7, d, 6) != 0) {
        return false;
    }

    int32_t adc_P = ((int32_t)d[0] << 12) | ((int32_t)d[1] << 4) | (d[2] >> 4);
    int32_t adc_T = ((int32_t)d[3] << 12) | ((int32_t)d[4] << 4) | (d[5] >> 4);

    float t1 = ((float)adc_T / 16384.0f - (float)g_bmp.dig_T1 / 1024.0f) * (float)g_bmp.dig_T2;
    float t2 = ((float)adc_T / 131072.0f - (float)g_bmp.dig_T1 / 8192.0f);
    t2 = t2 * t2 * (float)g_bmp.dig_T3;
    g_bmp.t_fine = (int32_t)(t1 + t2);

    float var1 = ((float)g_bmp.t_fine / 2.0f) - 64000.0f;
    float var2 = var1 * var1 * (float)g_bmp.dig_P6 / 32768.0f;
    var2 = var2 + var1 * (float)g_bmp.dig_P5 * 2.0f;
    var2 = var2 / 4.0f + (float)g_bmp.dig_P4 * 65536.0f;
    var1 = ((float)g_bmp.dig_P3 * var1 * var1 / 524288.0f
            + (float)g_bmp.dig_P2 * var1) / 524288.0f;
    var1 = (1.0f + var1 / 32768.0f) * (float)g_bmp.dig_P1;
    if (var1 == 0.0f) {
        return false;
    }

    float p = 1048576.0f - (float)adc_P;
    p = (p - var2 / 4096.0f) * 6250.0f / var1;
    var1 = (float)g_bmp.dig_P9 * p * p / 2147483648.0f;
    var2 = p * (float)g_bmp.dig_P8 / 32768.0f;
    p = p + (var1 + var2 + (float)g_bmp.dig_P7) / 16.0f;

    *pres_hpa = p / 100.0f;
    return true;
}
