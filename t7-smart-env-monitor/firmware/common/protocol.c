/*
 * 适用平台：九联星闪开发板，海思 WS63E 芯片（nearlink_dk_3863）
 * protocol.c —— SLE 帧打包/流式状态机解析 + 定点 JSON 组装/解析
 */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include "protocol.h"

/* ---------- crc8：多项式 0x07，初值 0x00 ---------- */
uint8_t crc8(const uint8_t *data, uint16_t len)
{
    uint8_t crc = 0x00;
    for (uint16_t i = 0; i < len; i++) {
        crc ^= data[i];
        for (int b = 0; b < 8; b++) {
            crc = (crc & 0x80) ? (uint8_t)((crc << 1) ^ 0x07) : (uint8_t)(crc << 1);
        }
    }
    return crc;
}

/* ---------- SLE 帧打包：AA 55 | cmd | len | payload | crc ---------- */
uint16_t frame_pack(uint8_t cmd, const uint8_t *payload, uint16_t payload_len,
                    uint8_t *out, uint16_t out_cap)
{
    if (payload_len > FRAME_MAX_PAYLOAD || out_cap < (uint16_t)(payload_len + 5)) {
        return 0;
    }
    out[0] = FRAME_HEAD0;
    out[1] = FRAME_HEAD1;
    out[2] = cmd;
    out[3] = (uint8_t)(payload_len & 0xFF);
    if (payload_len > 0 && payload != NULL) {
        memcpy(&out[4], payload, payload_len);
    }
    out[4 + payload_len] = crc8(payload, payload_len);
    return (uint16_t)(payload_len + 5);
}

/* ---------- SLE 单字节流式解析状态机 ---------- */
typedef enum { ST_H0, ST_H1, ST_CMD, ST_LEN, ST_PAYLOAD, ST_CRC } FState;

static FState g_st = ST_H0;
static uint8_t g_cmd = 0;
static uint8_t g_len = 0;
static uint16_t g_idx = 0;
static uint8_t g_buf[FRAME_MAX_PAYLOAD];

int frame_feed_byte(uint8_t b, uint8_t *out_cmd, uint8_t *out_payload, uint16_t *out_len)
{
    switch (g_st) {
    case ST_H0:
        g_st = (b == FRAME_HEAD0) ? ST_H1 : ST_H0;
        break;
    case ST_H1:
        if (b == FRAME_HEAD1) {
            g_st = ST_CMD;
        } else if (b == FRAME_HEAD0) {
            g_st = ST_H1; /* 兼容连续 0xAA 0xAA 0x55 同步 */
        } else {
            g_st = ST_H0;
        }
        break;
    case ST_CMD:
        g_cmd = b;
        g_st = ST_LEN;
        break;
    case ST_LEN:
        g_len = b;
        g_idx = 0;
        if (g_len > FRAME_MAX_PAYLOAD) {
            g_st = ST_H0;
            return -1;
        }
        g_st = (g_len == 0) ? ST_CRC : ST_PAYLOAD;
        break;
    case ST_PAYLOAD:
        g_buf[g_idx++] = b;
        if (g_idx >= g_len) {
            g_st = ST_CRC;
        }
        break;
    case ST_CRC:
        g_st = ST_H0;
        if (crc8(g_buf, g_len) == b) {
            *out_cmd = g_cmd;
            *out_len = g_len;
            if (g_len > 0) {
                memcpy(out_payload, g_buf, g_len);
            }
            return 1;
        }
        return -1;
    default:
        g_st = ST_H0;
        break;
    }
    return 0;
}

/* ---------- 整数定点数转 1 位小数字符串（彻底规避嵌入式 snprintf %f 问题） ---------- */
void fmt_fixed1(char *out, int cap, float val)
{
    int neg = (val < 0.0f) ? 1 : 0;
    float abs_v = neg ? -val : val;
    int tenths = (int)(abs_v * 10.0f + 0.5f);
    snprintf(out, (size_t)cap, "%s%d.%d", neg ? "-" : "", tenths / 10, tenths % 10);
}

int json_telemetry(char *buf, int cap, float temp, float humi, int lux,
                   float pres, bool occupancy, long ts)
{
    char st[16], sh[16], sp[16];
    fmt_fixed1(st, sizeof(st), temp);
    fmt_fixed1(sh, sizeof(sh), humi);
    fmt_fixed1(sp, sizeof(sp), pres);
    if (lux < 0) {
        lux = 0;
    }
    return snprintf(buf, (size_t)cap,
        "{\"temp\":%s,\"humi\":%s,\"lux\":%d,\"pres\":%s,\"occupancy\":%s,\"ts\":%ld}",
        st, sh, lux, sp, occupancy ? "true" : "false", ts);
}

int json_status(char *buf, int cap, bool online, int rssi, const char *fw)
{
    return snprintf(buf, (size_t)cap,
        "{\"online\":%s,\"rssi\":%d,\"fw\":\"%s\"}",
        online ? "true" : "false", rssi, fw);
}

int json_actuator(char *buf, int cap, int servo, const char *led,
                  const char *mode, const char *level, long ts)
{
    return snprintf(buf, (size_t)cap,
        "{\"servo\":%d,\"led\":\"%s\",\"mode\":\"%s\",\"level\":\"%s\",\"ts\":%ld}",
        servo, led, mode, level, ts);
}

int json_alarm(char *buf, int cap, const char *type, float value,
               float threshold, const char *action, long ts)
{
    char sv[16], sth[16];
    fmt_fixed1(sv, sizeof(sv), value);
    fmt_fixed1(sth, sizeof(sth), threshold);
    return snprintf(buf, (size_t)cap,
        "{\"type\":\"%s\",\"value\":%s,\"threshold\":%s,\"action\":\"%s\",\"ts\":%ld}",
        type, sv, sth, action, ts);
}

/* ---------- 轻量 JSON 字段提取（跳过冒号前后空白） ---------- */
static const char *find_key_value(const char *json, const char *key)
{
    if (json == NULL || key == NULL) {
        return NULL;
    }
    char pat[48];
    snprintf(pat, sizeof(pat), "\"%s\"", key);
    const char *p = strstr(json, pat);
    if (p == NULL) {
        return NULL;
    }
    p += strlen(pat);
    while (*p == ' ' || *p == '\t' || *p == '\r' || *p == '\n') {
        p++;
    }
    if (*p != ':') {
        return NULL;
    }
    p++;
    while (*p == ' ' || *p == '\t' || *p == '\r' || *p == '\n') {
        p++;
    }
    return p;
}

bool json_get_str(const char *json, const char *key, char *out, int cap)
{
    if (out == NULL || cap <= 1) {
        return false;
    }
    const char *p = find_key_value(json, key);
    if (p == NULL || *p != '"') {
        return false;
    }
    p++;
    int n = 0;
    while (*p && *p != '"' && n < cap - 1) {
        out[n++] = *p++;
    }
    out[n] = '\0';
    return (*p == '"');
}

bool json_get_num(const char *json, const char *key, float *out)
{
    if (out == NULL) {
        return false;
    }
    const char *p = find_key_value(json, key);
    if (p == NULL || ((*p < '0' || *p > '9') && *p != '-' && *p != '+')) {
        return false;
    }
    char *endptr = NULL;
    float v = strtof(p, &endptr);
    if (endptr == p) {
        return false;
    }
    *out = v;
    return true;
}

bool json_get_bool(const char *json, const char *key, bool *out)
{
    if (out == NULL) {
        return false;
    }
    const char *p = find_key_value(json, key);
    if (p == NULL) {
        return false;
    }
    if (strncmp(p, "true", 4) == 0) {
        *out = true;
        return true;
    }
    if (strncmp(p, "false", 5) == 0) {
        *out = false;
        return true;
    }
    return false;
}
