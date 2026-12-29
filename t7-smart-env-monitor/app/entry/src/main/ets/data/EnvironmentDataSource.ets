// 数据源抽象：业务层（EnvironmentManager）只依赖本接口。
// MockEnvironmentDataSource 与 MqttEnvironmentDataSource 是两个可互换实现，
// 切换实现只需在 pages/Index.ets 里换一行，页面代码不改。

import { EnvironmentState } from '../model/EnvironmentState';

export interface EnvironmentDataListener {
  // 节点遥测（telemetry）
  onTelemetry(temp: number, humi: number, lux: number, occupancy: boolean, ts: number): void;
  // 节点心跳（status）
  onStatus(online: boolean): void;
  // 网关执行器回显（actuator），level 为网关判定等级
  onActuator(servo: number, led: string, mode: string, level: string): void;
  // 告警事件（alarm topic / 模拟网关产生）
  onAlarmEvent(type: string, detail: string, action: string): void;
  // 通信连接状态：connecting / connected / disconnected
  onConnState(state: string): void;
}

export interface EnvironmentDataSource {
  start(listener: EnvironmentDataListener): void;
  stop(): void;
  // 手动控制指令（JSON，见 protocol.md 第 4 节），发给网关处理
  sendCommand(json: string): void;
  getSourceName(): string;
}
