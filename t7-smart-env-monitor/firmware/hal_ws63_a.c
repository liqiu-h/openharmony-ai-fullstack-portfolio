/*
 * 适用平台：九联星闪开发板，海思 WS63E 芯片（nearlink_dk_3863）
 * hal_ws63_a.c —— 板 A（传感节点）WS63E SDK 硬件适配层实现 + LiteOS 任务入口
 */
#include <stdio.h>
#include <string.h>
#include "common_def.h"
#include "soc_osal.h"
#include "cmsis_os2.h"
#include "ohos_init.h"
#include "pinctrl.h"
#include "gpio.h"
#include "i2c.h"
#include "adc.h"
#include "adc_porting.h"
#include "sle_client_sdk.h"
#include "hal.h"

#define T7_I2C_BUS      I2C_BUS_1
#define T7_I2C_SDA_PIN  GPIO_15
#define T7_I2C_SCL_PIN  GPIO_16
#define T7_I2C_BAUDRATE 100000U

extern int boardA_app_main(void);

static osal_mutex g_hal_a_mutex;
static bool g_hal_a_mutex_inited = false;

void hal_lock(void)
{
    if (g_hal_a_mutex_inited) {
        (void)osal_mutex_lock(&g_hal_a_mutex);
    }
}

void hal_unlock(void)
{
    if (g_hal_a_mutex_inited) {
        (void)osal_mutex_unlock(&g_hal_a_mutex);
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

/* ---------- I2C1 (GPIO15=SDA, GPIO16=SCL) ---------- */
int hal_i2c_init(void)
{
    (void)uapi_gpio_init();
    (void)uapi_pin_set_mode(T7_I2C_SDA_PIN, PIN_MODE_2);
    (void)uapi_pin_set_mode(T7_I2C_SCL_PIN, PIN_MODE_2);
    (void)uapi_pin_set_pull(T7_I2C_SDA_PIN, PIN_PULL_TYPE_UP);
    (void)uapi_pin_set_pull(T7_I2C_SCL_PIN, PIN_PULL_TYPE_UP);
    return (uapi_i2c_master_init(T7_I2C_BUS, T7_I2C_BAUDRATE, 0) == ERRCODE_SUCC) ? 0 : -1;
}

int hal_i2c_write(uint8_t addr7, const uint8_t *buf, uint16_t len)
{
    i2c_data_t data = { 0 };
    data.send_buf = (uint8_t *)buf;
    data.send_len = len;
    return (uapi_i2c_master_write(T7_I2C_BUS, addr7, &data) == ERRCODE_SUCC) ? 0 : -1;
}

int hal_i2c_read(uint8_t addr7, uint8_t *buf, uint16_t len)
{
    i2c_data_t data = { 0 };
    data.receive_buf = buf;
    data.receive_len = len;
    return (uapi_i2c_master_read(T7_I2C_BUS, addr7, &data) == ERRCODE_SUCC) ? 0 : -1;
}

int hal_i2c_writeread(uint8_t addr7, uint8_t reg, uint8_t *buf, uint16_t len)
{
    uint8_t reg_addr = reg;
    i2c_data_t data = { 0 };
    data.send_buf = &reg_addr;
    data.send_len = 1;
    data.receive_buf = buf;
    data.receive_len = len;
    return (uapi_i2c_master_writeread(T7_I2C_BUS, addr7, &data) == ERRCODE_SUCC) ? 0 : -1;
}

/* ---------- ADC (GPIO09 = ADC_CHANNEL_2 -> HS-S20B 光敏) ---------- */
int hal_adc_init(void)
{
    return (uapi_adc_init(ADC_CLOCK_NONE) == ERRCODE_SUCC) ? 0 : -1;
}

int hal_adc_read_mv(uint8_t channel, uint16_t *mv_out)
{
    if (mv_out == NULL) {
        return -1;
    }
    uint16_t mv = 0;
    if (adc_port_read(channel, &mv) != ERRCODE_SUCC) {
        return -1;
    }
    *mv_out = mv;
    return 0;
}

/* ---------- GPIO (GPIO06 = SR602 红外输入；GPIO10 = 板载心跳灯) ---------- */
int hal_gpio_init_out(uint32_t pin)
{
    (void)uapi_gpio_init();
    (void)uapi_pin_set_mode((pin_t)pin, PIN_MODE_0);
    return (uapi_gpio_set_dir((pin_t)pin, GPIO_DIRECTION_OUTPUT) == ERRCODE_SUCC) ? 0 : -1;
}

int hal_gpio_init_in(uint32_t pin)
{
    (void)uapi_gpio_init();
    (void)uapi_pin_set_mode((pin_t)pin, PIN_MODE_0);
    (void)uapi_pin_set_pull((pin_t)pin, PIN_PULL_TYPE_DOWN);
    return (uapi_gpio_set_dir((pin_t)pin, GPIO_DIRECTION_INPUT) == ERRCODE_SUCC) ? 0 : -1;
}

void hal_gpio_write(uint32_t pin, bool high)
{
    (void)uapi_gpio_set_val((pin_t)pin, high ? GPIO_LEVEL_HIGH : GPIO_LEVEL_LOW);
}

bool hal_gpio_read(uint32_t pin)
{
    return (uapi_gpio_get_val((pin_t)pin) == GPIO_LEVEL_HIGH);
}

/* ---------- SLE Client ---------- */
static void t7_sle_client_evt_cb(const sle_client_event_info_t *info)
{
    if (info == NULL) {
        return;
    }
    if (info->event == SLE_CLIENT_EVT_SSAP_READY) {
        printf("[A][SLE] SSAP ready! Paired with gateway T7_ENV_GW (handle=%u)\r\n",
               (unsigned)info->ssap_handle);
    } else if (info->event == SLE_CLIENT_EVT_CONN_STATE &&
               info->conn_state == OH_SLE_ACB_STATE_DISCONNECTED) {
        printf("[A][SLE] Disconnected from gateway, restarting scan ...\r\n");
    }
}

int hal_sle_init_client(void)
{
    sle_client_register_event_listener(t7_sle_client_evt_cb);
    (void)osal_msleep(500);
    sle_client_stack_init();
    return 0;
}

bool hal_sle_is_ready(void)
{
    return (sle_client_is_ssap_ready() != 0);
}

int hal_sle_send(const uint8_t *data, uint16_t len)
{
    if (data == NULL || len == 0 || len > 250 || !hal_sle_is_ready()) {
        return -1;
    }
    return (sle_client_uart_send((uint8_t *)data, (uint8_t)len) == ERRCODE_SUCC) ? 0 : -1;
}

/* ---------- OpenHarmony / LiteOS 任务入口 ---------- */
static void *T7BoardATask(const char *arg)
{
    unused(arg);
    (void)osal_mutex_init(&g_hal_a_mutex);
    g_hal_a_mutex_inited = true;
    (void)boardA_app_main();
    return NULL;
}

static void T7BoardAEntry(void)
{
    osThreadAttr_t attr = {
        .name = "T7BoardATask",
        .stack_size = 0x3000,
        .priority = 24,
    };
    osal_kthread_lock();
    if (osThreadNew((osThreadFunc_t)T7BoardATask, NULL, &attr) == NULL) {
        printf("[A] Failed to create T7BoardATask!\r\n");
    }
    osal_kthread_unlock();
}

APP_FEATURE_INIT(T7BoardAEntry);
