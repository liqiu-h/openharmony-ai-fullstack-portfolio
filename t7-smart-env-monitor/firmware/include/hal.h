/*
 * 适用平台：九联星闪开发板，海思 WS63E 芯片（nearlink_dk_3863）
 * hal.h —— 硬件适配层接口（固件逻辑层与 WS63E SDK 的唯一边界）
 */
#ifndef T7_HAL_H
#define T7_HAL_H

#include <stdint.h>
#include <stdbool.h>

/* 统一加 t7_ 符号前缀，彻底避免与海思 WS63 SDK 底层 hal_i2c/hal_gpio/hal_pwm/hal_adc 重名冲突 */
#define hal_i2c_init       t7_hal_i2c_init
#define hal_i2c_write      t7_hal_i2c_write
#define hal_i2c_read       t7_hal_i2c_read
#define hal_i2c_writeread  t7_hal_i2c_writeread
#define hal_msleep         t7_hal_msleep
#define hal_adc_init       t7_hal_adc_init
#define hal_adc_read_mv    t7_hal_adc_read_mv
#define hal_gpio_init_out  t7_hal_gpio_init_out
#define hal_gpio_init_in   t7_hal_gpio_init_in
#define hal_gpio_write     t7_hal_gpio_write
#define hal_gpio_read      t7_hal_gpio_read
#define hal_pwm_init       t7_hal_pwm_init
#define hal_pwm_set_angle  t7_hal_pwm_set_angle
#define hal_sle_init_server t7_hal_sle_init_server
#define hal_sle_init_client t7_hal_sle_init_client
#define hal_sle_is_ready   t7_hal_sle_is_ready
#define hal_sle_send       t7_hal_sle_send
#define hal_wifi_connect   t7_hal_wifi_connect
#define hal_mqtt_start     t7_hal_mqtt_start
#define hal_mqtt_publish   t7_hal_mqtt_publish
#define hal_mqtt_subscribe t7_hal_mqtt_subscribe
#define hal_uart_log       t7_hal_uart_log
#define hal_lock           t7_hal_lock
#define hal_unlock         t7_hal_unlock

/* ---------- I2C（板A：GPIO15=SDA, GPIO16=SCL；AHT20 0x38 + BMP280 0x77/0x76） ---------- */
int hal_i2c_init(void);
int hal_i2c_write(uint8_t addr7, const uint8_t *buf, uint16_t len);
int hal_i2c_read(uint8_t addr7, uint8_t *buf, uint16_t len);
int hal_i2c_writeread(uint8_t addr7, uint8_t reg, uint8_t *buf, uint16_t len);
void hal_msleep(uint32_t ms);

/* ---------- ADC（板A：HS-S20B 光敏传感器 S -> GPIO09 / ADC_CHANNEL_2） ---------- */
int hal_adc_init(void);
int hal_adc_read_mv(uint8_t channel, uint16_t *mv_out);

/* ---------- GPIO（板A：GPIO06 红外 OUT + GPIO10 心跳灯；板B：GPIO02 外接 LED 模块） ---------- */
int hal_gpio_init_out(uint32_t pin);
int hal_gpio_init_in(uint32_t pin);
void hal_gpio_write(uint32_t pin, bool high);
bool hal_gpio_read(uint32_t pin);

/* ---------- PWM / 通风指示（板B：板载 GPIO10 LED 占空比模拟通风窗 0/45/90 度） ---------- */
int hal_pwm_init(uint32_t pin);
void hal_pwm_set_angle(uint32_t pin, uint8_t angle);

/* ---------- SLE 星闪（板A=Client 发送端，板B=Server 接收端） ---------- */
int hal_sle_init_server(void);
int hal_sle_init_client(void);
bool hal_sle_is_ready(void);
int hal_sle_send(const uint8_t *data, uint16_t len);
void boardB_on_sle_bytes(const uint8_t *data, uint16_t len);

/* ---------- Wi-Fi + MQTT（板B：连接热点并对接局域网 Mosquitto Broker） ---------- */
int hal_wifi_connect(const char *ssid, const char *pwd);
int hal_mqtt_start(const char *broker_uri);
int hal_mqtt_publish(const char *topic, const char *json);
int hal_mqtt_subscribe(const char *topic);
void boardB_on_mqtt_message(const char *topic, const char *payload);

/* ---------- 串口日志与并发互斥锁 ---------- */
int hal_uart_log(const char *line);
void hal_lock(void);
void hal_unlock(void);

#endif /* T7_HAL_H */
