// 设置持久化：保存在本地 Preferences，App 重启后仍保留（指导书建议项）。
// 阈值修改时页面负责同步下发 set_thresholds 命令给网关。

import preferences from '@ohos.data.preferences';
import { common } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

const STORE_NAME: string = 't7settings';

export class AppSettings {
  // 阈值（与 protocol.md 第 5 节默认值一致）
  tempAlarm: number = 30;
  humiAlarm: number = 75;
  tempWarn: number = 28;
  humiWarn: number = 70;
  tempRelease: number = 27;
  humiRelease: number = 65;
  // 其它参数
  samplePeriod: number = 5;    // 采样周期（秒）
  ventDelay: number = 10;      // 通风延时（秒，预留）
  nodeName: string = 'node01';
  mqttUrl: string = 'tcp://broker.emqx.io:1883';
  commMode: string = 'Mock';   // 通信模式：Mock / MQTT
  saveHistory: boolean = true;

  private store: preferences.Preferences | undefined;
  inited: boolean = false; // init 是否真正完成（未被超时打断）

  async init(context: common.Context): Promise<void> {
    hilog.info(0x0000, 'T7Init', 'appSettings.init enter');
    this.store = await preferences.getPreferences(context, STORE_NAME);
    hilog.info(0x0000, 'T7Init', 'appSettings store ready');
    this.tempAlarm = await this.loadNum('tempAlarm', this.tempAlarm);
    this.humiAlarm = await this.loadNum('humiAlarm', this.humiAlarm);
    this.tempWarn = await this.loadNum('tempWarn', this.tempWarn);
    this.humiWarn = await this.loadNum('humiWarn', this.humiWarn);
    this.tempRelease = await this.loadNum('tempRelease', this.tempRelease);
    this.humiRelease = await this.loadNum('humiRelease', this.humiRelease);
    this.samplePeriod = await this.loadNum('samplePeriod', this.samplePeriod);
    this.ventDelay = await this.loadNum('ventDelay', this.ventDelay);
    this.nodeName = `${await this.store.get('nodeName', this.nodeName)}`;
    this.mqttUrl = `${await this.store.get('mqttUrl', this.mqttUrl)}`;
    this.commMode = `${await this.store.get('commMode', this.commMode)}`;
    this.saveHistory = (await this.store.get('saveHistory', this.saveHistory)) as boolean;
    this.inited = true;
  }

  async save(): Promise<void> {
    if (!this.store) {
      return;
    }
    await this.store.put('tempAlarm', this.tempAlarm);
    await this.store.put('humiAlarm', this.humiAlarm);
    await this.store.put('tempWarn', this.tempWarn);
    await this.store.put('humiWarn', this.humiWarn);
    await this.store.put('tempRelease', this.tempRelease);
    await this.store.put('humiRelease', this.humiRelease);
    await this.store.put('samplePeriod', this.samplePeriod);
    await this.store.put('ventDelay', this.ventDelay);
    await this.store.put('nodeName', this.nodeName);
    await this.store.put('mqttUrl', this.mqttUrl);
    await this.store.put('commMode', this.commMode);
    await this.store.put('saveHistory', this.saveHistory);
    await this.store.flush();
  }

  // ---- 运行时快照（曲线/告警/场景）持久化：让监测数据跨启动保留 ----
  async saveRuntimeData(json: string): Promise<void> {
    if (!this.store) {
      return;
    }
    await this.store.put('runtimeData', json);
    await this.store.flush();
  }

  async loadRuntimeData(): Promise<string> {
    if (!this.store) {
      return '';
    }
    return `${await this.store.get('runtimeData', '')}`;
  }

  private async loadNum(key: string, def: number): Promise<number> {
    const v: preferences.ValueType = await this.store!.get(key, def);
    return v as number;
  }
}

export const appSettings: AppSettings = new AppSettings();
