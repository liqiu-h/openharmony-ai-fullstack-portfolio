// 设备控制页：自动/手动模式切换、手动控制舵机与 LED、恢复自动控制
// 指令通过 envManager.sendCommand() 发给网关（Mock 模式下由虚拟网关本地处理）

import { ServoControl } from '../components/ServoControl';
import { envManager } from '../manager/EnvironmentManager';
import { CommandMessage } from '../model/Messages';

@ComponentV2
export struct DevicePage {
  build() {
    Scroll() {
      Column({ space: 14 }) {
        Text('🎛️ 设备控制')
          .fontSize(22)
          .fontWeight(FontWeight.Bold)
          .width('100%')

        // 当前状态
        Column({ space: 6 }) {
          Text('📍 当前状态').fontSize(18).fontColor('#666666')
          Row() {
            Text('模式：').fontSize(18)
            Text(envManager.state.mode === 'auto' ? '自动控制' : '手动控制')
              .fontSize(18)
              .fontWeight(FontWeight.Medium)
              .fontColor(envManager.state.mode === 'auto' ? '#4CAF50' : '#1976D2')
          }
          Row() {
            Text('LED：').fontSize(18)
            Text(this.ledText()).fontSize(18).fontWeight(FontWeight.Medium)
          }
          Row() {
            Text('舵机：').fontSize(18)
            Text(`${envManager.state.servoAngle}°`).fontSize(18).fontWeight(FontWeight.Medium)
          }
        }
        .padding(14)
        .borderRadius(12)
        .backgroundColor('#F5F7FA')
        .width('100%')

        // 模式切换
        Column({ space: 8 }) {
          Text('🔀 模式切换').fontSize(18).fontColor('#666666')
          Row({ space: 12 }) {
            Button('🤖 自动模式')
              .width(120)
              .backgroundColor(envManager.state.mode === 'auto' ? '#4CAF50' : '#E8F5E9')
              .fontColor(envManager.state.mode === 'auto' ? '#FFFFFF' : '#4CAF50')
              .onClick(() => {
                this.send({ cmd: 'set_mode', mode: 'auto' });
              })
            Button('✋ 手动模式')
              .width(120)
              .backgroundColor(envManager.state.mode === 'manual' ? '#1976D2' : '#E3F2FD')
              .fontColor(envManager.state.mode === 'manual' ? '#FFFFFF' : '#1976D2')
              .onClick(() => {
                this.send({ cmd: 'set_mode', mode: 'manual' });
              })
          }
        }
        .padding(14)
        .borderRadius(12)
        .backgroundColor('#F5F7FA')
        .width('100%')

        // 舵机控制（手动模式下生效；自动模式禁用，网关负责联动）
        Column({ space: 8 }) {
          Text(`🪟 舵机控制（手动模式生效，当前 ${envManager.state.servoAngle}°）`)
            .fontSize(18)
            .fontColor('#666666')
          ServoControl({
            current: envManager.state.servoAngle,
            manualEnabled: envManager.state.mode === 'manual',
            onAngle: (a: number) => {
              this.send({ cmd: 'set_servo', angle: a });
            }
          })
        }
        .padding(14)
        .borderRadius(12)
        .backgroundColor('#F5F7FA')
        .width('100%')

        // LED 控制（手动模式下生效；自动模式禁用）
        Column({ space: 8 }) {
          Text('💡 LED 控制（手动模式生效）').fontSize(18).fontColor('#666666')
          Row({ space: 8 }) {
            Button('⚫ 熄灭')
              .layoutWeight(1)
              .fontSize(15)
              .enabled(envManager.state.mode === 'manual')
              .opacity(envManager.state.mode === 'manual' ? 1 : 0.45)
              .backgroundColor(envManager.state.ledState === 'off' ? '#4CAF50' : '#E8F5E9')
              .fontColor(envManager.state.ledState === 'off' ? '#FFFFFF' : '#4CAF50')
              .onClick(() => {
                this.send({ cmd: 'set_led', state: 'off' });
              })
            Button('🔴 常亮')
              .layoutWeight(1)
              .fontSize(15)
              .enabled(envManager.state.mode === 'manual')
              .opacity(envManager.state.mode === 'manual' ? 1 : 0.45)
              .backgroundColor(envManager.state.ledState === 'on' ? '#E53935' : '#FFEBEE')
              .fontColor(envManager.state.ledState === 'on' ? '#FFFFFF' : '#E53935')
              .onClick(() => {
                this.send({ cmd: 'set_led', state: 'on' });
              })
            Button('慢闪')
              .layoutWeight(1)
              .fontSize(15)
              .enabled(envManager.state.mode === 'manual')
              .opacity(envManager.state.mode === 'manual' ? 1 : 0.45)
              .backgroundColor(envManager.state.ledState === 'slow' ? '#FFB300' : '#FFF8E1')
              .fontColor(envManager.state.ledState === 'slow' ? '#FFFFFF' : '#FFB300')
              .onClick(() => {
                this.send({ cmd: 'set_led', state: 'slow' });
              })
            Button('快闪')
              .layoutWeight(1)
              .fontSize(15)
              .enabled(envManager.state.mode === 'manual')
              .opacity(envManager.state.mode === 'manual' ? 1 : 0.45)
              .backgroundColor(envManager.state.ledState === 'fast' ? '#E53935' : '#FFEBEE')
              .fontColor(envManager.state.ledState === 'fast' ? '#FFFFFF' : '#E53935')
              .onClick(() => {
                this.send({ cmd: 'set_led', state: 'fast' });
              })
          }
          .width('100%')
          if (envManager.state.mode !== 'manual') {
            Text('ℹ️ 当前为自动模式，执行器由网关联动；切换手动模式后可控制')
              .fontSize(15)
              .fontColor('#1976D2')
          }
        }
        .padding(14)
        .borderRadius(12)
        .backgroundColor('#F5F7FA')
        .width('100%')

        Button('🔄 恢复自动控制')
          .width('100%')
          .backgroundColor('#4CAF50')
          .onClick(() => {
            this.send({ cmd: 'resume_auto' });
          })
      }
      .padding(16)
    }
    .scrollBar(BarState.Off)
  }

  private send(cmd: CommandMessage): void {
    envManager.sendCommand(JSON.stringify(cmd));
    // 命令确认提示：Mock 本地立即生效；MQTT 模式下执行器状态以网关回显（actuator）为准，
    // 这里提示"已发送"，避免用户误以为已立即执行
    if (!envManager.isMock()) {
      this.getUIContext().getPromptAction()
        .showToast({ message: '指令已发送，等待网关执行回执' });
    }
  }

  private ledText(): string {
    const led: string = envManager.state.ledState;
    if (led === 'fast') {
      return '红灯快闪（告警）';
    }
    if (led === 'slow') {
      return '红灯慢闪（注意）';
    }
    if (led === 'on') {
      return '红灯常亮';
    }
    return '熄灭（正常）';
  }
}
