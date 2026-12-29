// 环境状态指示条：按 protocol.md 第 5 节的四个等级显示

import { LEVEL_ALARM, LEVEL_OFFLINE, LEVEL_WATCH } from '../logic/ThresholdEvaluator';

@ComponentV2
export struct StatusIndicator {
  @Param level: string = 'normal';

  build() {
    Row() {
      Circle({ width: 10, height: 10 })
        .fill(this.color())
        .margin({ right: 8 })
      Text(this.text())
        .fontSize(20)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.color())
    }
    .justifyContent(FlexAlign.Center)
    .padding(10)
    .borderRadius(10)
    .backgroundColor(this.bgColor())
    .width('100%')
  }

  private text(): string {
    if (this.level === LEVEL_ALARM) {
      return '🚨 环境状态：严重告警';
    }
    if (this.level === LEVEL_WATCH) {
      return '⚠️ 环境状态：注意';
    }
    if (this.level === LEVEL_OFFLINE) {
      return '📴 环境状态：节点离线';
    }
    return '✅ 环境状态：正常';
  }

  private color(): string {
    if (this.level === LEVEL_ALARM) {
      return '#FFFFFF';
    }
    if (this.level === LEVEL_WATCH) {
      return '#B26A00';
    }
    if (this.level === LEVEL_OFFLINE) {
      return '#555555';
    }
    return '#1B5E20';
  }

  private bgColor(): string {
    if (this.level === LEVEL_ALARM) {
      return '#E53935';
    }
    if (this.level === LEVEL_WATCH) {
      return '#FFC107';
    }
    if (this.level === LEVEL_OFFLINE) {
      return '#E0E0E0';
    }
    return '#C8E6C9';
  }
}
