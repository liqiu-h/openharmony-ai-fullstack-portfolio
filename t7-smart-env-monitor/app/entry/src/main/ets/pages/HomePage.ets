// 首页：环境总览 —— 核心页面
// 通信行与测试按钮区读取 AppStorageV2 全局状态（进程级唯一，机制上保证同步）

import { SensorCard } from '../components/SensorCard';
import { StatusIndicator } from '../components/StatusIndicator';
import { envManager } from '../manager/EnvironmentManager';
import { appSettings } from '../settings/AppSettings';
import { SCENARIO_BOTH, SCENARIO_HIGH_HUMI, SCENARIO_HIGH_TEMP, SCENARIO_NORMAL,
  SCENARIO_OFFLINE } from '../comm/MockEnvironmentDataSource';
import { LEVEL_ALARM } from '../logic/ThresholdEvaluator';
import { getUIStore, UIStore } from '../model/UIStore';

@ComponentV2
export struct HomePage {
  private ui: UIStore = getUIStore();

  build() {
    Scroll() {
      Column({ space: 10 }) {
        Column({ space: 2 }) {
          Text('🏡 环境管家')
            .fontSize(22)
            .fontWeight(FontWeight.Bold)
            .width('100%')
          Text('环境监测与智能通风系统')
            .fontSize(14)
            .fontColor('#888888')
            .width('100%')
        }
        .width('100%')

        StatusIndicator({ level: envManager.state.envLevel })

        // 告警横幅
        if (envManager.state.envLevel === LEVEL_ALARM) {
          Text('⚠ 环境异常：LED 红灯闪烁，通风窗已打开')
            .fontSize(18)
            .fontColor('#E53935')
            .padding(10)
            .borderRadius(8)
            .backgroundColor('#FFEBEE')
            .width('100%')
        }

        Row({ space: 12 }) {
          SensorCard({
            label: '🌡️ 温度',
            value: envManager.state.temperature.toFixed(1),
            unit: '℃',
            color: envManager.state.temperature >= appSettings.tempWarn ? '#E53935' : '#4CAF50'
          })
          SensorCard({
            label: '💧 湿度',
            value: envManager.state.humidity.toFixed(1),
            unit: '%',
            color: envManager.state.humidity >= appSettings.humiWarn ? '#E53935' : '#4CAF50'
          })
        }
        .width('100%')

        Column({ space: 8 }) {
          this.infoRow('📡 节点状态', envManager.state.nodeOnline ? '在线' : '离线')
          this.infoRow('🔌 通信', this.ui.commDisplay)
          this.infoRow('💡 LED',
            this.ledText(envManager.state.ledState))
          this.infoRow('🪟 通风窗（舵机）',
            envManager.state.servoAngle === 0 ? '已关闭 0°' : `已打开 ${envManager.state.servoAngle}°`)
          this.infoRow('🎛️ 控制模式', envManager.state.mode === 'auto' ? '自动' : '手动')
          this.infoRow('🕒 数据更新时间', envManager.state.updateTime)
        }
        .padding(12)
        .borderRadius(12)
        .backgroundColor('#F5F7FA')
        .width('100%')

        // 场景测试按钮：仅 Mock 数据源下显示，便于集中验证异常场景
        // 用 visibility 控制显隐，两行三列紧凑网格
        Column({ space: 8 }) {
          Text('🧪 模拟测试').fontSize(18).fontColor('#666666')
          Row({ space: 8 }) {
            Button('正常').height(40).fontSize(15)
              .layoutWeight(1)
              .backgroundColor('#4CAF50').fontColor('#FFFFFF')
              .onClick(() => {
                envManager.setMockScenario(SCENARIO_NORMAL);
                this.toast('已切到正常环境，温湿度正在回落');
              })
            Button('高温').height(40).fontSize(15)
              .layoutWeight(1)
              .backgroundColor('#E53935').fontColor('#FFFFFF')
              .onClick(() => {
                envManager.setMockScenario(SCENARIO_HIGH_TEMP);
                this.toast('已模拟高温：约 10 秒越过告警线');
              })
            Button('高湿').height(40).fontSize(15)
              .layoutWeight(1)
              .backgroundColor('#1976D2').fontColor('#FFFFFF')
              .onClick(() => {
                envManager.setMockScenario(SCENARIO_HIGH_HUMI);
                this.toast('已模拟高湿：约 15 秒越过告警线');
              })
          }
          .width('100%')
          Row({ space: 8 }) {
            Button('双超标').height(40).fontSize(15)
              .layoutWeight(1)
              .backgroundColor('#D84315').fontColor('#FFFFFF')
              .onClick(() => {
                envManager.setMockScenario(SCENARIO_BOTH);
                this.toast('已模拟温湿度同时超标');
              })
            Button('离线').height(40).fontSize(15)
              .layoutWeight(1)
              .backgroundColor('#757575').fontColor('#FFFFFF')
              .onClick(() => {
                envManager.setMockScenario(SCENARIO_OFFLINE);
                this.toast('节点已停止上报，约 15 秒后判离线');
              })
            Button('在线').height(40).fontSize(15)
              .layoutWeight(1)
              .backgroundColor('#1976D2').fontColor('#FFFFFF')
              .onClick(() => {
                envManager.setMockScenario(SCENARIO_NORMAL);
                this.toast('节点恢复在线，执行器将自动恢复');
              })
          }
          .width('100%')
        }
        .padding(12)
        .borderRadius(12)
        .backgroundColor('#FFF8E1')
        .width('100%')
        .visibility(this.ui.sourceName === 'Mock' ? Visibility.Visible : Visibility.None)
      }
      .padding(16)
    }
    .scrollBar(BarState.Off)
  }

  private ledText(led: string): string {
    const suffix: string = envManager.state.mode === 'manual' ? '手动设定' : '自动联动';
    let name: string;
    if (led === 'fast') {
      name = '红灯快闪';
    } else if (led === 'slow') {
      name = '红灯慢闪';
    } else if (led === 'on') {
      name = '红灯常亮';
    } else {
      name = '熄灭';
    }
    return `${name}（${suffix}）`;
  }

  private toast(message: string): void {
    this.getUIContext().getPromptAction().showToast({ message: message });
  }

  @Builder
  infoRow(label: string, value: string) {
    Row() {
      Text(label).fontSize(18).fontColor('#666666')
      Blank()
      Text(value).fontSize(18).fontWeight(FontWeight.Medium)
    }
    .width('100%')
  }
}
