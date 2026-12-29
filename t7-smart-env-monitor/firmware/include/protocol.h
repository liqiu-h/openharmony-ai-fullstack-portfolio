/*
 * 适用平台：九联星闪开发板，海思 WS63E 芯片（nearlink_dk_3863）
 * protocol.h —— SLE 二进制帧打包/解析 + MQTT JSON 编解码（与 protocol.md 一一对应）
 * SLE 链路帧：0xAA 0x55 | cmd(1B) | len(1B) | payload(len B) | crc8(1B)，总长 len + 5
 */
#ifndef T7_PROTOCOL_H
#define T7_PROTOCOL_H

#include <stdint.h>
#include <stdbool.h>

#define FRAME_HEAD0       0xAA
#define FRAME_HEAD1       0x55
#define FRAME_MAX_PAYLOAD 240

/* cmd 字节（SLE 帧内） */
#define CMD_TELEMETRY 0x01
#define CMD_STATUS    0x02
#define CMD_ACTUATOR  0x03
#define CMD_COMMAND   0x04

/* MQTT topic（与 protocol.md 第 2 节一致） */
#define TOPIC_TELEMETRY "hongmeng/t7/node01/telemetry"
#define TOPIC_STATUS    "hongmeng/t7/node01/status"
#define TOPIC_ACTUATOR  "hongmeng/t7/gateway/actuator"
#define TOPIC_COMMAND   "hongmeng/t7/gateway/command"
#define TOPIC_ALARM     "hongmeng/t7/gateway/alarm"

uint8_t crc8(const uint8_t *data, uint16_t len);

/* 打包：out 需容纳 payload_len + 5 字节；返回总字节数（失败返回 0） */
uint16_t frame_pack(uint8_t cmd, const uint8_t *payload, uint16_t payload_len,
                    uint8_t *out, uint16_t out_cap);

/* 单字节流式解析：返回 1=得到完整一帧，0=继续接收，-1=CRC错误已丢弃 */
int frame_feed_byte(uint8_t b, uint8_t *out_cmd, uint8_t *out_payload, uint16_t *out_len);

/* JSON 组装（内部采用整数定点数格式化，规避嵌入式 libc %f 裁剪问题） */
void fmt_fixed1(char *out, int cap, float val);
int json_telemetry(char *buf, int cap, float temp, float humi, int lux,
                   float pres, bool occupancy, long ts);
int json_status(char *buf, int cap, bool online, int rssi, const char *fw);
int json_actuator(char *buf, int cap, int servo, const char *led,
                  const char *mode, const char *level, long ts);
int json_alarm(char *buf, int cap, const char *type, float value,
               float threshold, const char *action, long ts);

/* 轻量 JSON 字段提取（兼容冒号后任意空格及无引号布尔值） */
bool json_get_str(const char *json, const char *key, char *out, int cap);
bool json_get_num(const char *json, const char *key, float *out);
bool json_get_bool(const char *json, const char *key, bool *out);

#endif /* T7_PROTOCOL_H */
