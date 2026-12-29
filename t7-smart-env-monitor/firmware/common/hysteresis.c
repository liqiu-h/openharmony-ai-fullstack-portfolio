/* hysteresis.c —— 迟滞判定（纯逻辑，可直接 PC 上单测） */
#include "hysteresis.h"

void hyst_reset(ThresholdParams *p)
{
    p->temp_alarm = 30.0f;
    p->humi_alarm = 75.0f;
    p->temp_warn = 28.0f;
    p->humi_warn = 70.0f;
    p->temp_release = 27.0f;
    p->humi_release = 65.0f;
}

/* 与 App ThresholdEvaluator.evaluate 完全一致的分支逻辑 */
EnvLevel hyst_evaluate(ThresholdParams *p, EnvLevel cur, float temp, float humi)
{
    if (cur == LEVEL_ALARM) {
        /* 迟滞：温湿度都回落到恢复阈值以下才解除 */
        if (temp <= p->temp_release && humi <= p->humi_release) {
            return LEVEL_NORMAL;
        }
        return LEVEL_ALARM;
    }
    if (temp >= p->temp_alarm || humi >= p->humi_alarm) {
        return LEVEL_ALARM;
    }
    if (temp >= p->temp_warn || humi >= p->humi_warn) {
        return LEVEL_WATCH;
    }
    return LEVEL_NORMAL;
}

const char *hyst_level_str(EnvLevel lv)
{
    switch (lv) {
    case LEVEL_ALARM: return "alarm";
    case LEVEL_WATCH: return "watch";
    default:          return "normal";
    }
}
