// 设置页：配置阈值与运行参数，保存在本地 Preferences，App 重启后仍保留。
// 保存后立即生效：采样周期 → Mock 数据源；阈值 → set_thresholds 下发网关；
// 通信模式（Mock/MQTT）→ 立即切换数据源，MQTT 地址传入客户端。

import { appSettings } from '../settings/AppSettings';
import { envManager, SOURCE_MOCK, SOURCE_MQTT } from '../manager/EnvironmentManager';
import { getCommStore } from '../settings/CommModeStore';

@ComponentV2
export struct SettingsPage {
  @Local tempAlarm: string = '30';
  @Local humiAlarm: string = '75';
  @Local tempWarn: string = '28';
  @Local humiWarn: string = '70';
  @Local tempRelease: string = '27';
  @Local humiRelease: string = '65';
  @Local samplePeriod: string = '5';
  @Local nodeName: string = 'node01';
  @Local mqttUrl: string = 'tcp://broker.emqx.io:1883';
  @Local commMode: string = SOURCE_MOCK;
  @Local saveHistory: boolean = true;
  @Local savedTip: string = '';
  @Local tipOk: boolean = true;

  aboutToAppear(): void {
    this.commMode = getCommStore().mode; // 同步读取持久化模式
    this.tempAlarm = appSettings.tempAlarm.toString();
    this.humiAlarm = appSettings.humiAlarm.toString();
    this.tempWarn = appSettings.tempWarn.toString();
    this.humiWarn = appSettings.humiWarn.toString();
    this.tempRelease = appSettings.tempRelease.toString();
    this.humiRelease = appSettings.humiRelease.toString();
    this.samplePeriod = appSettings.samplePeriod.toString();
    this.nodeName = appSettings.nodeName;
    this.mqttUrl = appSettings.mqttUrl;
    this.commMode = getCommStore().mode;
    this.saveHistory = appSettings.saveHistory;
  }

  build() {
    Scroll() {
      Column({ space: 14 }) {
        Text('⚙️ 设置')
          .fontSize(22)
          .fontWeight(FontWeight.Bold)
          .width('100%')

        // 通信模式：Mock（本地模拟）/ MQTT（真实通信）
        Column({ space: 8 }) {
          Text('📡 通信模式').fontSize(18).fontColor('#666666')
          Row({ space: 12 }) {
            Button('🧪 Mock 模拟')
              .width(140)
              .backgroundColor(this.commMode === SOURCE_MOCK ? '#4CAF50' : '#E8F5E9')
              .fontColor(this.commMode === SOURCE_MOCK ? '#FFFFFF' : '#4CAF50')
              .onClick(() => {
                this.commMode = SOURCE_MOCK;
                this.applyCommMode(SOURCE_MOCK); // 点击立即生效并持久化
              })
            Button('🌐 MQTT 通信')
              .width(140)
              .backgroundColor(this.commMode === SOURCE_MQTT ? '#1976D2' : '#E3F2FD')
              .fontColor(this.commMode === SOURCE_MQTT ? '#FFFFFF' : '#1976D2')
              .onClick(() => {
                this.commMode = SOURCE_MQTT;
                this.applyCommMode(SOURCE_MQTT);
              })
          }
          Text(this.commMode === SOURCE_MQTT
            ? '保存后立即连接下方 MQTT 地址（先启动 PC 模拟器或板端网关）'
            : '本地模拟数据，无需硬件；MQTT 联调请切换到 MQTT 模式')
            .fontSize(15)
            .fontColor('#999999')
          this.textInput('🌐 MQTT 服务器地址', this.mqttUrl, (v: string) => {
            this.mqttUrl = v;
          })
        }
        .padding(14)
        .borderRadius(12)
        .backgroundColor('#F5F7FA')
        .width('100%')

        Column({ space: 10 }) {
          Text('🎯 告警/恢复阈值').fontSize(18).fontColor('#666666')
          this.numInput('🌡️ 温度告警阈值（℃）', this.tempAlarm, (v: string) => {
            this.tempAlarm = v;
          })
          this.numInput('💧 湿度告警阈值（%）', this.humiAlarm, (v: string) => {
            this.humiAlarm = v;
          })
          this.numInput('⚠️ 温度注意阈值（℃）', this.tempWarn, (v: string) => {
            this.tempWarn = v;
          })
          this.numInput('⚠️ 湿度注意阈值（%）', this.humiWarn, (v: string) => {
            this.humiWarn = v;
          })
          this.numInput('🌡️ 温度恢复阈值（℃）', this.tempRelease, (v: string) => {
            this.tempRelease = v;
          })
          this.numInput('💧 湿度恢复阈值（%）', this.humiRelease, (v: string) => {
            this.humiRelease = v;
          })
        }
        .padding(14)
        .borderRadius(12)
        .backgroundColor('#F5F7FA')
        .width('100%')

        Column({ space: 10 }) {
          Text('🛠️ 运行参数').fontSize(18).fontColor('#666666')
          this.numInput('⏱️ 采样周期（秒）', this.samplePeriod, (v: string) => {
            this.samplePeriod = v;
          })
          this.textInput('📡 节点名称', this.nodeName, (v: string) => {
            this.nodeName = v;
          })
          Row() {
            Text('🗄️ 保存历史数据').fontSize(18)
            Blank()
            Toggle({ type: ToggleType.Switch, isOn: this.saveHistory })
              .onChange((on: boolean) => {
                this.saveHistory = on;
              })
          }
          .width('100%')
        }
        .padding(14)
        .borderRadius(12)
        .backgroundColor('#F5F7FA')
        .width('100%')

        Button('💾 保存设置')
          .width('100%')
          .backgroundColor('#1976D2')
          .onClick(() => {
            this.onSave();
          })

        Text('🧷 构建标识：v0.2.5-1300-全局状态')
          .fontSize(14)
          .fontColor('#999999')

        if (this.savedTip !== '') {
          Text(this.savedTip)
            .fontSize(17)
            .fontColor(this.tipOk ? '#4CAF50' : '#E53935')
        }
      }
      .padding(16)
    }
    .scrollBar(BarState.Off)
  }

  // 通信模式即时切换：Mock/MQTT 按钮点击立即生效
  // 即使 Preferences 加载卡住（appSettings 未初始化），切换依然可用
  private applyCommMode(mode: string): void {
    getCommStore().mode = mode; // PersistenceV2 同步持久化：重启后保持所选模式
    appSettings.commMode = mode;
    try {
      if (envManager.getSourceName() !== mode) {
        envManager.switchSource(mode);
      }
      this.tipOk = true;
      this.savedTip = `通信模式已切换为 ${mode}${mode === SOURCE_MQTT ? '（地址：' + appSettings.mqttUrl + '）' : ''}`;
    } catch (e) {
      this.tipOk = false;
      this.savedTip = `切换失败：${(e as Error).message}`;
    }
  }

  private async onSave(): Promise<void> {
    // ---- 输入合法性校验：恢复 < 注意 < 告警，均在 (0,100]；采样周期 1~120 秒 ----
    const ta = Number(this.tempAlarm);
    const ha = Number(this.humiAlarm);
    const tw = Number(this.tempWarn);
    const hw = Number(this.humiWarn);
    const tr = Number(this.tempRelease);
    const hr = Number(this.humiRelease);
    const sp = Number(this.samplePeriod);
    const numOk = (v: number): boolean => isFinite(v) && v > 0;
    if (!numOk(ta) || !numOk(ha) || !numOk(tw) || !numOk(hw) || !numOk(tr) || !numOk(hr)) {
      this.tipOk = false;
      this.savedTip = '保存失败：阈值必须为正数';
      return;
    }
    if (!(tr < tw && tw < ta && ta <= 100) || !(hr < hw && hw < ha && ha <= 100)) {
      this.tipOk = false;
      this.savedTip = '保存失败：需满足 恢复阈值 < 注意阈值 < 告警阈值 ≤ 100';
      return;
    }
    if (!(sp >= 1 && sp <= 120)) {
      this.tipOk = false;
      this.savedTip = '保存失败：采样周期需在 1 ~ 120 秒之间';
      return;
    }

    appSettings.tempAlarm = ta;
    appSettings.humiAlarm = ha;
    appSettings.tempWarn = tw;
    appSettings.humiWarn = hw;
    appSettings.tempRelease = tr;
    appSettings.humiRelease = hr;
    appSettings.samplePeriod = sp;
    appSettings.nodeName = this.nodeName;
    appSettings.mqttUrl = this.mqttUrl;
    getCommStore().mode = this.commMode;
    appSettings.saveHistory = this.saveHistory;
    await appSettings.save();

    // 1. 采样周期立即生效（Mock 数据源）
    envManager.setMockPeriod(appSettings.samplePeriod * 1000);
    // 重新建立 MQTT 连接以应用地址和节点配置。
    appSettings.commMode = this.commMode;
    if (this.commMode === SOURCE_MQTT || envManager.getSourceName() !== this.commMode) {
      envManager.switchSource(this.commMode);
    }
    // 3. 全部阈值（含注意阈值）下发网关
    envManager.applyThresholds();

    const modeChanged: boolean = envManager.getSourceName() === SOURCE_MQTT;
    this.tipOk = true;
    this.savedTip = `已保存 ${new Date().toLocaleTimeString()}（阈值已下发网关${modeChanged ? '，已应用 MQTT 配置' : ''}）`;
  }

  @Builder
  numInput(label: string, value: string, onChange: (v: string) => void) {
    Column({ space: 4 }) {
      Text(label).fontSize(17).fontColor('#555555')
      TextInput({ text: value })
        .height(40)
        .inputFilter('[0-9.]')
        .onChange(onChange)
    }
    .width('100%')
  }

  @Builder
  textInput(label: string, value: string, onChange: (v: string) => void) {
    Column({ space: 4 }) {
      Text(label).fontSize(17).fontColor('#555555')
      TextInput({ text: value })
        .height(40)
        .onChange(onChange)
    }
    .width('100%')
  }
}
