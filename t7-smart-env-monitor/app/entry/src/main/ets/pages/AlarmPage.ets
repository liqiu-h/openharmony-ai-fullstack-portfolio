// 告警记录页：保存和查看异常事件（类型/时间/温湿度/动作/恢复时间/状态）

import { envManager } from '../manager/EnvironmentManager';
import { AlarmRecord } from '../model/Messages';

@ComponentV2
export struct AlarmPage {
  @Local records: AlarmRecord[] = [];
  private onAlarms: (list: AlarmRecord[]) => void = (list: AlarmRecord[]) => {
    this.records = list;
  };

  aboutToAppear(): void {
    envManager.registerAlarms(this.onAlarms);
  }

  aboutToDisappear(): void {
    envManager.unregisterAlarms(this.onAlarms);
  }

  build() {
    Column() {
      Row() {
        Text('🚨 告警记录')
          .fontSize(22)
          .fontWeight(FontWeight.Bold)
        Blank()
        Button('🗑️ 清空')
          .height(32)
          .fontSize(17)
          .backgroundColor('#EEEEEE')
          .fontColor('#555555')
          .onClick(() => {
            envManager.clearAlarms();
          })
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 12, bottom: 12 })

      if (this.records.length === 0) {
        Column() {
          Text('✅ 暂无告警记录，环境一切正常').fontSize(18).fontColor('#999999')
        }
        .justifyContent(FlexAlign.Center)
        .width('100%')
        .layoutWeight(1)
      } else {
        List({ space: 10 }) {
          ForEach(this.records, (r: AlarmRecord) => {
            ListItem() {
              Column({ space: 4 }) {
                Row() {
                  Text(this.typeText(r.type))
                    .fontSize(18)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(this.typeColor(r.type))
                  Blank()
                  Text(r.status === 'active' ? '未解除' : '已恢复')
                    .fontSize(14)
                    .fontColor(r.status === 'active' ? '#E53935' : '#4CAF50')
                }
                .width('100%')
                Text(r.time).fontSize(17).fontColor('#333333')
                Text(r.detail).fontSize(17).fontColor('#666666')
                Text(`系统动作：${r.action}`).fontSize(17).fontColor('#666666')
                if (r.recoverTime !== '') {
                  Text(`恢复时间：${r.recoverTime}`).fontSize(17).fontColor('#4CAF50')
                }
              }
              .alignItems(HorizontalAlign.Start)
              .padding(12)
              .borderRadius(12)
              .backgroundColor(r.status === 'active' ? '#FFEBEE' : '#F5F7FA')
              .width('100%')
            }
          }, (r: AlarmRecord) => `${r.type}_${r.time}_${r.status}`)
        }
        .padding({ left: 16, right: 16 })
        .layoutWeight(1)
      }
    }
  }

  private typeText(type: string): string {
    if (type === 'temp_high') {
      return '🔥 温度告警';
    }
    if (type === 'humi_high') {
      return '💧 湿度告警';
    }
    if (type === 'both_high') {
      return '🔥💧 温湿度同时告警';
    }
    if (type === 'offline') {
      return '📴 节点离线';
    }
    return type;
  }

  private typeColor(type: string): string {
    return type === 'offline' ? '#757575' : '#E53935';
  }
}
