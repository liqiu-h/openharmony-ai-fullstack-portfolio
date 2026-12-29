// 业务层单例：持有全局 EnvironmentState、告警记录、历史曲线数据。
// 页面只读本单例，数据源切换（Mock <-> MQTT）不影响页面。

import { EnvironmentState } from '../model/EnvironmentState';
import { AlarmRecord, RuntimeData, CommandMessage } from '../model/Messages';
import { EnvironmentDataListener, EnvironmentDataSource } from '../data/EnvironmentDataSource';
import { MockEnvironmentDataSource } from '../comm/MockEnvironmentDataSource';
import { MqttEnvironmentDataSource } from '../comm/MqttEnvironmentDataSource';
import { appSettings } from '../settings/AppSettings';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { getUIStore, UIStore } from '../model/UIStore';

// 数据源类型：Mock（本地模拟）/ MQTT（真实通信，M1 联调）
export const SOURCE_MOCK: string = 'Mock';
export const SOURCE_MQTT: string = 'MQTT';

// 告警弹窗回调：kind = 'alarm'（弹窗）/ 'offline'（弹窗）/ 'recovered'（Toast）
export type AlertCallback = (kind: string, title: string, message: string) => void;

export class EnvironmentManager implements EnvironmentDataListener {
  readonly state: EnvironmentState = new EnvironmentState();
  private ui: UIStore = getUIStore();

  // 告警记录（新记录在前）
  private alarms: AlarmRecord[] = [];
  private alarmListeners: Array<(list: AlarmRecord[]) => void> = [];
  private alertListener: AlertCallback | undefined;
  // 显式源通知：不依赖 @Trace 自动刷新，页面注册回调强制更新
  private sourceListeners: Array<(sourceName: string, connState: string) => void> = [];

  // 持久化快照（restorePersisted 保存，供 applyRestoredToSource 恢复数据源）
  private restoredData: RuntimeData | undefined;
  private lastPersistMs: number = 0;  // 批量落盘节流：普通采样 30s 一次，告警等关键事件立即写

  // 历史曲线（最多保留 120 个采样点）
  tempHistory: number[] = [];
  humiHistory: number[] = [];
  timeHistory: number[] = [];   // 采样时间戳（秒），与上面两数组等长
  private chartListeners: Array<() => void> = [];

  private source: EnvironmentDataSource | undefined;

  // ---------- 生命周期 ----------
  readonly instanceId: string = `${Math.floor(Math.random() * 100000)}`;

  startWith(source: EnvironmentDataSource): void {
    this.stop();
    this.source = source;
    // P0：数据源名纳入 @Trace；切换/启动时重置实时状态，避免旧链路状态残留
    this.state.sourceName = source.getSourceName();
    this.state.nodeOnline = false;
    this.state.envLevel = 'offline';
    this.state.connState = 'connecting';
    // 同步写 AppStorageV2 全局状态（UI 显式读取，保证跨页同步）
    this.ui.sourceName = this.state.sourceName;
    this.ui.connState = 'connecting';
    this.ui.commDisplay = `${this.state.sourceName} · 连接中…`;
    this.ui.mockUi = this.state.sourceName === 'Mock';
    hilog.info(0x0000, 'T7Init', 'startWith id=%{public}s source=%{public}s',
      this.instanceId, this.state.sourceName);
    this.notifySource();
    source.start(this);
  }

  stop(): void {
    this.source?.stop();
    this.source = undefined;
  }

  isMock(): boolean {
    return this.getSourceName() === 'Mock';
  }

  // 启动自检用：数据源是否已就绪
  hasSource(): boolean {
    return this.source !== undefined;
  }

  getSourceName(): string {
    return this.source?.getSourceName() ?? '未连接';
  }

  // 切换数据源（设置页"通信模式"调用）：kind = SOURCE_MOCK / SOURCE_MQTT
  switchSource(kind: string): void {
    if (kind === SOURCE_MQTT) {
      const mqtt: MqttEnvironmentDataSource = new MqttEnvironmentDataSource();
      mqtt.setServer(appSettings.mqttUrl); // 设置页配置的 broker 地址真正传入客户端
      this.startWith(mqtt);
    } else {
      this.startWith(new MockEnvironmentDataSource());
    }
  }

  // 把设置页保存的阈值下发网关（Mock 虚拟网关 / MQTT 真实网关同一条命令）
  applyThresholds(): void {
    const cmd: CommandMessage = {
      cmd: 'set_thresholds',
      temp_alarm: appSettings.tempAlarm,
      humi_alarm: appSettings.humiAlarm,
      temp_warn: appSettings.tempWarn,
      humi_warn: appSettings.humiWarn,
      temp_release: appSettings.tempRelease,
      humi_release: appSettings.humiRelease,
    };
    this.sendCommand(JSON.stringify(cmd));
  }

  // ---------- 对页面的操作入口 ----------
  setMockScenario(scenario: string): void {
    if (this.source instanceof MockEnvironmentDataSource) {
      this.source.setScenario(scenario);
    }
  }

  setMockPeriod(periodMs: number): void {
    if (this.source instanceof MockEnvironmentDataSource) {
      this.source.setPeriod(periodMs);
    }
  }

  sendCommand(json: string): void {
    this.source?.sendCommand(json);
  }

  // ---------- 图表/告警订阅（避免依赖装饰器，直接用回调） ----------
  registerChart(cb: () => void): void {
    this.chartListeners.push(cb);
    cb(); // 注册时立即重绘一次：切页/恢复历史后曲线马上有内容
  }

  unregisterChart(cb: () => void): void {
    this.chartListeners = this.chartListeners.filter((c: () => void) => c !== cb);
  }

  registerAlarms(cb: (list: AlarmRecord[]) => void): void {
    this.alarmListeners.push(cb);
    cb(this.alarms);
  }

  // 注册告警弹窗回调（Index 页注册，用它的 UIContext 弹窗）
  registerAlert(cb: AlertCallback): void {
    this.alertListener = cb;
  }

  registerSourceListener(cb: (sourceName: string, connState: string) => void): void {
    this.sourceListeners.push(cb);
    cb(this.state.sourceName, this.state.connState); // 注册即推当前值
  }

  unregisterSourceListener(cb: (sourceName: string, connState: string) => void): void {
    this.sourceListeners = this.sourceListeners.filter((c) => c !== cb);
  }

  private notifySource(): void {
    for (const cb of this.sourceListeners) {
      cb(this.state.sourceName, this.state.connState);
    }
  }

  unregisterAlarms(cb: (list: AlarmRecord[]) => void): void {
    this.alarmListeners = this.alarmListeners.filter((c) => c !== cb);
  }

  clearAlarms(): void {
    this.alarms = [];
    this.notifyAlarms();
    this.persistRuntime();
  }

  // ---------- 运行时快照持久化（退出 App 后重进数据不丢，监测续跑） ----------

  private persistRuntime(force: boolean = false): void {
    if (!appSettings.saveHistory) {
      return; // 设置页关闭了"保存历史数据"则不落盘
    }
    const nowMs: number = Date.now();
    if (!force && nowMs - this.lastPersistMs < 30000) {
      return; // 批量保存：30 秒内的普通采样合并为一次写入
    }
    this.lastPersistMs = nowMs;
    const mock = this.source instanceof MockEnvironmentDataSource ? this.source : undefined;
    const data: RuntimeData = {
      temp: this.state.temperature,
      humi: this.state.humidity,
      scenario: mock?.getScenario() ?? 'normal',
      mode: this.state.mode,
      servo: this.state.servoAngle,
      led: this.state.ledState,
      nodeOnline: this.state.nodeOnline,
      level: this.state.envLevel,
      tempHistory: this.tempHistory,
      humiHistory: this.humiHistory,
      timeHistory: this.timeHistory,
      alarms: this.alarms,
    };
    appSettings.saveRuntimeData(JSON.stringify(data));
  }

  // 启动时调用：从 Preferences 恢复历史曲线与告警记录
  async restorePersisted(): Promise<void> {
    const json: string = await appSettings.loadRuntimeData();
    if (json === '') {
      return;
    }
    try {
      const d: RuntimeData = JSON.parse(json) as RuntimeData;
      if (!d || !Array.isArray(d.tempHistory)) {
        return;
      }
      this.tempHistory = d.tempHistory;
      this.humiHistory = d.humiHistory;
      if (d.timeHistory && d.timeHistory.length === d.tempHistory.length) {
        this.timeHistory = d.timeHistory;
      } else {
        // 旧版本快照没有时间戳：按当前时间倒推补齐，保证曲线时间刻度可用
        const nowSec: number = Math.floor(Date.now() / 1000);
        const n: number = d.tempHistory.length;
        this.timeHistory = d.tempHistory.map((_: number, i: number): number =>
          nowSec - (n - 1 - i) * 5);
      }
      this.alarms = d.alarms ?? [];
      this.restoredData = d;
      // 页面立刻显示恢复后的数据
      this.state.temperature = d.temp;
      this.state.humidity = d.humi;
      this.state.mode = d.mode;
      this.state.servoAngle = d.servo;
      this.state.ledState = d.led;
      // 实时状态（nodeOnline/envLevel）不恢复——由新数据源连接后重新决定
      this.state.updateTime = '（历史数据恢复）';
      this.chartListeners.forEach((cb: () => void) => cb());
      this.notifyAlarms();
    } catch (e) {
      // 快照损坏则忽略，按全新会话运行
    }
  }

  // 在 startWith 之后调用：把快照中的场景/温湿度恢复给 Mock 数据源，监测续跑
  applyRestoredToSource(): void {
    const d = this.restoredData;
    if (!d || !this.source) {
      return;
    }
    if (this.source instanceof MockEnvironmentDataSource) {
      this.source.restoreState(d.temp, d.humi, d.scenario, d.mode, d.servo, d.led, d.level, d.nodeOnline);
    }
    this.restoredData = undefined;
  }

  // 只读访问当前告警记录（供详情页统计）
  alarmsList(): AlarmRecord[] {
    return this.alarms;
  }

  // ---------- EnvironmentDataListener 回调（数据源 -> 业务层） ----------
  onTelemetry(temp: number, humi: number, lux: number, occupancy: boolean, ts: number): void {
    this.state.temperature = temp;
    this.state.humidity = humi;
    this.state.lux = lux;
    this.state.occupancy = occupancy;
    this.state.updateTime = EnvironmentManager.fmtTime(new Date());
    this.tempHistory.push(temp);
    this.humiHistory.push(humi);
    this.timeHistory.push(ts);
    if (this.tempHistory.length > 120) {
      this.tempHistory.shift();
      this.humiHistory.shift();
      this.timeHistory.shift();
    }
    this.chartListeners.forEach((cb: () => void) => cb());
    this.persistRuntime(); // 节流：普通采样 30s 才真正写盘，告警/恢复等事件立即写
  }

  onStatus(online: boolean): void {
    this.state.nodeOnline = online;
    if (online) {
      // 收到新执行器状态前保留离线等级，避免显示过期的正常状态。
      // 节点重新上线：把"离线"类记录标记为已恢复（与环境告警的恢复分开处理）
      let changed = false;
      for (const r of this.alarms) {
        if (r.status === 'active' && r.type === 'offline') {
          r.recoverTime = EnvironmentManager.fmtDateTime(new Date());
          r.status = 'recovered';
          changed = true;
        }
      }
      if (changed) {
        this.notifyAlarms();
      }
    } else {
      this.state.envLevel = 'offline';
    }
  }

  onConnState(state: string): void {
    this.state.connState = state;
    this.ui.connState = state;
    this.ui.commDisplay = `${this.ui.sourceName} · ${state === 'connecting' ? '连接中…'
      : state === 'disconnected' ? '已断开' : '已连接'}`;
    hilog.info(0x0000, 'T7State', 'id=%{public}s source=%{public}s conn=%{public}s',
      this.instanceId, this.state.sourceName, this.state.connState);
    this.notifySource();
  }

  onActuator(servo: number, led: string, mode: string, level: string): void {
    this.state.servoAngle = servo;
    this.state.ledState = led;
    this.state.mode = mode;
    // 离线优先：节点离线时网关等级无效
    this.state.envLevel = this.state.nodeOnline ? level : 'offline';
  }

  onAlarmEvent(type: string, detail: string, action: string): void {
    if (type === 'recovered') {
      // 环境告警解除：只回填"环境类"未恢复记录，不碰离线记录
      // （离线记录的恢复由节点重新上线触发，见 onStatus）
      const envTypes: string[] = ['temp_high', 'humi_high', 'both_high'];
      for (const r of this.alarms) {
        if (r.status === 'active' && envTypes.indexOf(r.type) >= 0) {
          r.recoverTime = EnvironmentManager.fmtDateTime(new Date());
          r.status = 'recovered';
          break;
        }
      }
      this.notifyAlarms();
      this.alertListener?.('recovered', '环境恢复正常', '温湿度已回落到恢复阈值以下，执行器已自动复位');
      this.persistRuntime(true);
      return;
    }
    const record: AlarmRecord = {
      type: type,
      time: EnvironmentManager.fmtDateTime(new Date()),
      temp: this.state.temperature,
      humi: this.state.humidity,
      detail: detail,
      action: action,
      recoverTime: '',
      status: 'active',
    };
    this.alarms = [record, ...this.alarms];
    if (this.alarms.length > 50) {
      this.alarms = this.alarms.slice(0, 50); // 告警记录上限 50 条，避免无限增长
    }
    this.notifyAlarms();
    // 告警/离线弹窗（明显提示），recovered 走上面的 Toast
    const title: string = type === 'offline' ? '节点离线' : '环境告警';
    this.alertListener?.('alarm', title, `${detail}\n系统动作：${action}`);
    this.persistRuntime();
  }

  private notifyAlarms(): void {
    const snapshot: AlarmRecord[] = this.alarms;
    this.alarmListeners.forEach((cb) => cb(snapshot));
  }

  static fmtTime(d: Date): string {
    const p = (n: number): string => (n < 10 ? `0${n}` : `${n}`);
    return `${p(d.getHours())}:${p(d.getMinutes())}:${p(d.getSeconds())}`;
  }

  // 完整日期时间（yyyy-MM-dd HH:mm:ss），用于告警记录——跨天运行时才能对上时间
  static fmtDateTime(d: Date): string {
    const p = (n: number): string => (n < 10 ? `0${n}` : `${n}`);
    return `${d.getFullYear()}-${p(d.getMonth() + 1)}-${p(d.getDate())} ${p(d.getHours())}:${p(d.getMinutes())}:${p(d.getSeconds())}`;
  }
}

// 全局单例
export const envManager: EnvironmentManager = new EnvironmentManager();
