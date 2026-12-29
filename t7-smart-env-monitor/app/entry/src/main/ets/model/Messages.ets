// 协议报文对象：与 protocol.md 中的 JSON 字段一一对应（阶段3板端固件按同一文档实现）

export interface TelemetryMessage {
  temp: number;       // 温度 ℃
  humi: number;       // 湿度 %
  lux: number;        // 光照
  occupancy: boolean; // 是否有人
  ts: number;         // Unix 时间戳（秒）
}

export interface NodeStatusMessage {
  online: boolean;
  rssi: number;
  fw: string;
}

export interface AlarmMessage {
  type: string;       // temp_high / humi_high / both_high / recovered / offline
  value: number;
  threshold: number;
  action: string;
  ts: number;
}

export interface ActuatorMessage {
  servo: number;      // 0 / 45 / 90
  led: string;        // off / on / slow / fast（单色红灯状态）
  mode: string;       // auto / manual
  level: string;      // normal / watch / alarm / offline
  ts: number;
}

export interface CommandMessage {
  cmd: string;        // set_mode / set_led / set_servo / set_thresholds / resume_auto
  mode?: string;
  state?: string;     // set_led 的红灯状态 off / on / slow / fast
  angle?: number;
  temp_alarm?: number;
  humi_alarm?: number;
  temp_warn?: number;   // 注意阈值（接近告警的预警线）
  humi_warn?: number;
  temp_release?: number;
  humi_release?: number;
}

export interface AlarmRecord {
  type: string;       // temp_high / humi_high / both_high / offline
  time: string;       // 发生时间 HH:mm:ss
  temp: number;
  humi: number;
  detail: string;     // 告警说明
  action: string;     // 系统采取的动作
  recoverTime: string; // 恢复时间，未恢复为 ''
  status: string;     // active / recovered
}

// 运行时快照：退出 App 后持久化到 Preferences，重新进入时恢复，
// 让"监测一直在进行"的效果延续（曲线/告警记录/场景都续跑）
export interface RuntimeData {
  temp: number;
  humi: number;
  scenario: string;   // Mock 场景（normal / high_temp / high_humi / both / offline）
  mode: string;       // auto / manual
  servo: number;
  led: string;
  nodeOnline: boolean;
  level: string;      // 网关判定的环境等级
  tempHistory: number[];
  humiHistory: number[];
  timeHistory: number[];   // 与 tempHistory 等长的采样时间戳（秒），供曲线时间刻度
  alarms: AlarmRecord[];
}
