/* hysteresis.h —— 迟滞状态机（C 版，与 App logic/ThresholdEvaluator.ets 逐行同构）
 * 三档：normal → watch → alarm；解除必须回落到恢复阈值以下（防临界反复开关）
 */
#ifndef T7_HYSTERESIS_H
#define T7_HYSTERESIS_H

#include <stdint.h>

typedef enum { LEVEL_NORMAL = 0, LEVEL_WATCH = 1, LEVEL_ALARM = 2 } EnvLevel;

typedef struct {
    float temp_alarm;    /* 30 */
    float humi_alarm;    /* 75 */
    float temp_warn;     /* 28 */
    float humi_warn;     /* 70 */
    float temp_release;  /* 27 */
    float humi_release;  /* 65 */
} ThresholdParams;

void hyst_reset(ThresholdParams *p);                 /* 恢复默认阈值 + normal */
EnvLevel hyst_evaluate(ThresholdParams *p, EnvLevel cur,
                       float temp, float humi);
const char *hyst_level_str(EnvLevel lv);             /* normal/watch/alarm */

#endif /* T7_HYSTERESIS_H */
