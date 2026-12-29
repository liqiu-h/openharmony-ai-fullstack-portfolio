// 环境等级常量
export const LEVEL_NORMAL: string = 'normal';
export const LEVEL_WATCH: string = 'watch';
export const LEVEL_ALARM: string = 'alarm';
export const LEVEL_OFFLINE: string = 'offline';

export type EnvLevel = 'normal' | 'watch' | 'alarm';

export class ThresholdParams {
  tempAlarm: number = 30;    // 温度告警阈值 ℃
  humiAlarm: number = 75;    // 湿度告警阈值 %
  tempWarn: number = 28;     // 温度注意阈值 ℃
  humiWarn: number = 70;     // 湿度注意阈值 %
  tempRelease: number = 27;  // 温度恢复阈值 ℃
  humiRelease: number = 65;  // 湿度恢复阈值 %
}

// 带恢复区间的阈值判断（迟滞）。纯逻辑类：不碰 UI、不碰网络。
// 规则见 protocol.md 第 5 节；上板后板B网关固件（C 实现）需与本类行为一致。
export class ThresholdEvaluator {
  private params: ThresholdParams = new ThresholdParams();
  private level: EnvLevel = 'normal';

  setParams(p: ThresholdParams): void {
    this.params = p;
  }

  getParams(): ThresholdParams {
    return this.params;
  }

  getLevel(): EnvLevel {
    return this.level;
  }

  reset(): void {
    this.level = 'normal';
  }

  // 恢复持久化的等级（App 重启后续跑迟滞状态机）
  setLevel(level: EnvLevel): void {
    this.level = level;
  }

  // 输入最新温湿度，返回迁移后的环境等级
  evaluate(temp: number, humi: number): EnvLevel {
    const p: ThresholdParams = this.params;
    if (this.level === 'alarm') {
      // 迟滞：告警状态下温湿度都回落到恢复阈值以下才解除
      if (temp <= p.tempRelease && humi <= p.humiRelease) {
        this.level = 'normal';
      }
    } else if (temp >= p.tempAlarm || humi >= p.humiAlarm) {
      this.level = 'alarm';
    } else if (temp >= p.tempWarn || humi >= p.humiWarn) {
      this.level = 'watch';
    } else {
      this.level = 'normal';
    }
    return this.level;
  }
}
