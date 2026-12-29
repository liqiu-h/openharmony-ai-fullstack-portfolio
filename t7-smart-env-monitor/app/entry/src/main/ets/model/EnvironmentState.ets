// UI 侧全局状态：字段变化自动刷新绑定它的页面
// 注意：这是"展示状态"，与协议报文（Messages.ets）分离，协议字段变化不影响页面

@ObservedV2
export class EnvironmentState {
  @Trace nodeId: string = 'node01';
  @Trace temperature: number = 0;
  @Trace humidity: number = 0;
  @Trace lux: number = 0;
  @Trace occupancy: boolean = false;
  @Trace servoAngle: number = 0;
  @Trace ledState: string = 'off';
  @Trace nodeOnline: boolean = false;
  @Trace mode: string = 'auto';
  @Trace envLevel: string = 'offline'; // normal / watch / alarm / offline
  @Trace sourceName: string = 'Mock';        // 当前数据源名（响应式，切换即刷新 UI）
  @Trace connState: string = 'disconnected'; // connecting / connected / disconnected
  @Trace updateTime: string = '';
}
