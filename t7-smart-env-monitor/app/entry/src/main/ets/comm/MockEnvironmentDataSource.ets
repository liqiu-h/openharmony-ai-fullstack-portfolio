// 模拟数据源：同时扮演"节点（发数据）"和"网关（判断+执行器）"两个角色。
// 阶段3上板后由 板A(节点)+板B(网关) 通过 SLE+Wi-Fi 实现同样的行为（协议见 protocol.md）。
// 首页"模拟测试按钮"通过 setScenario() 切换场景。

import { EnvironmentDataListener, EnvironmentDataSource } from '../data/EnvironmentDataSource';
import { ThresholdEvaluator, ThresholdParams, EnvLevel } from '../logic/ThresholdEvaluator';

export const SCENARIO_NORMAL: string = 'normal';
export const SCENARIO_HIGH_TEMP: string = 'high_temp';
export const SCENARIO_HIGH_HUMI: string = 'high_humi';
export const SCENARIO_BOTH: string = 'both';
export const SCENARIO_OFFLINE: string = 'offline';

interface TargetPair {
  temp: number;
  humi: number;
}

const TARGETS: Record<string, TargetPair> = {
  'normal': { temp: 26.5, humi: 58.0 },
  'high_temp': { temp: 32.5, humi: 60.0 },
  'high_humi': { temp: 26.0, humi: 82.0 },
  'both': { temp: 33.0, humi: 83.0 },
};

// 每个周期朝目标前进的比例（指数逼近：越接近目标越慢，能演示迟滞防抖）
const RAMP_FACTOR: number = 0.45;

interface CommandObj {
  cmd: string;
  mode?: string;
  state?: string;
  angle?: number;
  temp_alarm?: number;
  humi_alarm?: number;
  temp_warn?: number;
  humi_warn?: number;
  temp_release?: number;
  humi_release?: number;
}

export class MockEnvironmentDataSource implements EnvironmentDataSource {
  private listener: EnvironmentDataListener | undefined;
  private timerId: number = -1;
  private periodMs: number = 5000;

  // ---- 节点侧状态 ----
  private temp: number = 26.5;
  private humi: number = 58.0;
  private lux: number = 320;
  private occupancy: boolean = true;
  private nodeOnline: boolean = true;
  private scenario: string = SCENARIO_NORMAL;
  private offlineTicks: number = 0;
  private offlineDetected: boolean = false;
  // 离线恢复后的第一个周期必须强制重发执行器状态，否则 App 的 envLevel 会卡在 offline
  private pendingForcePush: boolean = false;

  // ---- 网关侧状态（虚拟网关）----
  private evaluator: ThresholdEvaluator = new ThresholdEvaluator();
  private mode: string = 'auto';
  private servo: number = 0;
  private led: string = 'off';

  setPeriod(periodMs: number): void {
    this.periodMs = periodMs;
  }

  // ---- 供持久化快照读取（EnvironmentManager.persistRuntime 使用）----
  getScenario(): string {
    return this.scenario;
  }

  // ---- App 重启后恢复快照：续跑上一会话的场景与迟滞状态 ----
  restoreState(temp: number, humi: number, scenario: string, mode: string,
    servo: number, led: string, level: string, nodeOnline: boolean): void {
    this.temp = temp;
    this.humi = humi;
    this.scenario = scenario;
    this.mode = mode;
    this.servo = servo;
    this.led = led;
    this.nodeOnline = nodeOnline;
    this.offlineTicks = nodeOnline ? 0 : 3;
    this.offlineDetected = !nodeOnline; // 快照里已是离线：不重复发告警，App 端直接显示恢复的离线状态
    this.evaluator.setLevel(level as EnvLevel);
    // 离线恢复场景下，重新上线后要强制重发一次执行器状态
    if (nodeOnline) {
      this.pendingForcePush = true;
    }
  }

  getSourceName(): string {
    return 'Mock';
  }

  start(listener: EnvironmentDataListener): void {
    this.listener = listener;
    this.listener?.onConnState('connected'); // Mock 本地数据源：始终视为已连接
    // 启动即推一次当前状态，页面不用等第一个周期
    this.pushActuator();
    this.scheduleTick();
  }

  stop(): void {
    if (this.timerId >= 0) {
      clearTimeout(this.timerId);
      this.timerId = -1;
    }
  }

  // 切换模拟场景（对应首页测试按钮：正常/高温/高湿/双超标/离线/在线）
  setScenario(scenario: string): void {
    const wasOffline: boolean = !this.nodeOnline;
    this.scenario = scenario;
    this.nodeOnline = scenario !== SCENARIO_OFFLINE;
    if (this.nodeOnline) {
      this.offlineTicks = 0;
      if (wasOffline) {
        this.offlineDetected = false;
        // 离线恢复：下个周期强制重发执行器状态，App 端离线显示立刻刷新
        this.pendingForcePush = true;
      }
    }
  }

  sendCommand(json: string): void {
    let cmd: CommandObj;
    try {
      cmd = JSON.parse(json) as CommandObj;
    } catch (e) {
      return;
    }
    if (cmd.cmd === 'set_mode' && (cmd.mode === 'auto' || cmd.mode === 'manual')) {
      this.mode = cmd.mode;
      if (this.mode === 'auto') {
        // 恢复自动后立即按当前温湿度重新映射执行器
        this.runGateway(true);
      } else {
        this.pushActuator();
      }
    } else if (cmd.cmd === 'resume_auto') {
      this.mode = 'auto';
      this.runGateway(true);
    } else if (cmd.cmd === 'set_led' && this.mode === 'manual') {
      const st: string = cmd.state ?? 'off';
      if (st === 'off' || st === 'on' || st === 'slow' || st === 'fast') {
        this.led = st;
        this.pushActuator();
      }
    } else if (cmd.cmd === 'set_servo' && this.mode === 'manual') {
      this.servo = cmd.angle ?? 0;
      this.pushActuator();
    } else if (cmd.cmd === 'set_thresholds') {
      const p: ThresholdParams = this.evaluator.getParams();
      p.tempAlarm = cmd.temp_alarm ?? p.tempAlarm;
      p.humiAlarm = cmd.humi_alarm ?? p.humiAlarm;
      p.tempWarn = cmd.temp_warn ?? p.tempWarn;
      p.humiWarn = cmd.humi_warn ?? p.humiWarn;
      p.tempRelease = cmd.temp_release ?? p.tempRelease;
      p.humiRelease = cmd.humi_release ?? p.humiRelease;
      this.evaluator.setParams(p);
      // 阈值变了，立即按新阈值重新判断一次（自动模式下执行器马上跟随）
      if (this.mode === 'auto') {
        this.runGateway(true);
      }
    } else if (cmd.cmd === 'set_led' || cmd.cmd === 'set_servo') {
      // 自动模式下忽略手动执行器命令（与 protocol.md 第 4 节一致）
    }
  }

  // ---------- 内部实现 ----------

  private scheduleTick(): void {
    this.timerId = setTimeout(() => {
      this.tick();
    }, this.periodMs);
  }

  private tick(): void {
    if (this.nodeOnline) {
      this.offlineTicks = 0;
      this.rampValues();
      const ts: number = Math.floor(Date.now() / 1000);
      this.listener?.onTelemetry(this.temp, this.humi, this.lux, this.occupancy, ts);
      this.listener?.onStatus(true);
      const force: boolean = this.pendingForcePush;
      this.pendingForcePush = false;
      this.runGateway(force);
      if (this.mode !== 'auto') {
        // 手动模式：迟滞评估照常跑（告警记录不受影响），但执行器保持不动，
        // 这里只重发一次状态刷新显示（led/servo 为用户手动设定值）
        this.pushActuator();
      }
    } else {
      this.offlineTicks++;
      if (this.offlineTicks >= 3 && !this.offlineDetected) {
        this.offlineDetected = true;
        // 虚拟网关：连续 3 个周期未收到节点数据 -> 判离线（protocol.md 第 5 节）
        this.listener?.onStatus(false);
        this.led = 'fast';
        this.pushActuator();
        this.listener?.onAlarmEvent('offline',
          `节点连续 ${this.offlineTicks} 个周期无数据`, 'LED红灯快闪，舵机保持安全角度');
      }
    }
    this.scheduleTick();
  }

  // 温湿度指数逼近目标值：前几个周期变化快（现象明显），越接近阈值越慢（演示迟滞防抖）
  private rampValues(): void {
    const target: TargetPair = TARGETS[this.scenario] ?? TARGETS['normal'];
    // 噪声幅度要大于显示精度（0.1℃），否则四舍五入后曲线是一条直线
    this.temp = Math.round((this.expStep(this.temp, target.temp)
      + (Math.random() - 0.5) * 0.6) * 10) / 10;
    this.humi = Math.round((this.expStep(this.humi, target.humi)
      + (Math.random() - 0.5) * 0.4) * 10) / 10;
    this.lux = Math.max(0, this.lux + Math.floor((Math.random() - 0.5) * 40));
  }

  private expStep(cur: number, target: number): number {
    const next: number = cur + (target - cur) * RAMP_FACTOR;
    if (Math.abs(target - next) < 0.1) {
      return target;
    }
    return next;
  }

  private runGateway(force: boolean): void {
    const prevLevel: string = this.evaluator.getLevel();
    const level: string = this.evaluator.evaluate(this.temp, this.humi);

    // 告警事件：手动/自动模式都要记录（网关的告警日志不因手动模式而停）
    if (level === 'alarm' && prevLevel !== 'alarm') {
      const p: ThresholdParams = this.evaluator.getParams();
      const tempHigh: boolean = this.temp >= p.tempAlarm;
      const humiHigh: boolean = this.humi >= p.humiAlarm;
      const type: string = tempHigh && humiHigh ? 'both_high'
        : tempHigh ? 'temp_high' : 'humi_high';
      const detail: string = `温度 ${this.temp.toFixed(1)}℃，湿度 ${this.humi.toFixed(1)}%`;
      const action: string = this.mode === 'auto' ? 'LED快闪，舵机打开90°'
        : '手动模式：执行器保持不动，仅记录';
      this.listener?.onAlarmEvent(type, detail, action);
    } else if (prevLevel === 'alarm' && level !== 'alarm') {
      this.listener?.onAlarmEvent('recovered',
        `温度 ${this.temp.toFixed(1)}℃，湿度 ${this.humi.toFixed(1)}%，回落到恢复阈值以下`,
        'LED熄灭，舵机关闭');
    }

    // 执行器映射：只在自动模式下驱动（手动模式执行器由用户控制）
    if (this.mode === 'auto') {
      let led = this.led;
      let servo = this.servo;
      if (level === 'alarm') {
        led = 'fast';    // 告警：红灯快闪
        servo = 90;
      } else if (level === 'watch') {
        led = 'slow';    // 注意：红灯慢闪
        servo = 45;
      } else {
        led = 'off';     // 正常：熄灭
        servo = 0;
      }
      const changed: boolean = led !== this.led || servo !== this.servo;
      this.led = led;
      this.servo = servo;
      if (force || changed || level !== prevLevel) {
        this.pushActuator();
      }
    }
  }

  private pushActuator(): void {
    const level: string = this.nodeOnline ? this.evaluator.getLevel() : 'offline';
    this.listener?.onActuator(this.servo, this.led, this.mode, level);
  }
}
