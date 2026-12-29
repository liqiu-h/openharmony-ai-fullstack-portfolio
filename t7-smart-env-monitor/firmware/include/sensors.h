/*
 * 适用平台：九联星闪开发板，海思 WS63E 芯片（nearlink_dk_3863）
 * sensors.h —— AHT20(0x38 温湿度) + BMP280(0x77/0x76 自动探测气压) I2C 驱动接口
 */
#ifndef T7_SENSORS_H
#define T7_SENSORS_H

#include <stdint.h>
#include <stdbool.h>

int  aht20_init(void);
bool aht20_read(float *temp_c, float *humi_pct);

int  bmp280_init(void);
bool bmp280_read(float *pres_hpa);
uint8_t bmp280_get_addr(void);

#endif /* T7_SENSORS_H */
