// MQTT 数据源：阶段2联调使用，与 PC 模拟器（simulator/t7_simulator.py）对接。
// 基于 @ohos/mqtt 2.0.34 真实 API：
//   new MqttClient({url, clientId}) → messageArrived(cb) → connect(opts) → subscribe(opts) → publish(opts)
// 可靠性：连接失败/意外断线时按指数退避自动重连（3s → 6s → 12s → …，上限 30s）；
//         只接收本组节点（节点名匹配设置页"节点名称"）的消息，防止公共 broker 串台。

import { MqttClient, MqttClientOptions, MqttConnectOptions, MqttPublishOptions,
  MqttSubscribeOptions, MqttMessage, MqttResponse } from '@ohos/mqtt';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { EnvironmentDataListener, EnvironmentDataSource } from '../data/EnvironmentDataSource';
import { MessageParser } from './MessageParser';
import { appSettings } from '../settings/AppSettings';

const TAG = 'T7MQTT';
const TOPIC_PREFIX: string = 'hongmeng/t7';
const RETRY_MIN_MS: number = 3000;
const RETRY_MAX_MS: number = 30000;

export class MqttEnvironmentDataSource implements EnvironmentDataSource {
  private listener: EnvironmentDataListener | undefined;
  private client: MqttClient | undefined;
  private url: string = 'tcp://broker.emqx.io:1883';
  private connected: boolean = false;
  private stopped: boolean = true;      // stop() 后不再重连
  private retryCount: number = 0;
  private retryTimerId: number = -1;
  private attempt: number = 0;
  private heartbeatTimer: number = -1;
  private connectionTimer: number = -1;
  private epoch: number = 0;          // 连接代次：超时/重连后使迟到回调失效

  setServer(url: string): void {
    this.url = url;
  }

  getSourceName(): string {
    return 'MQTT';
  }

  start(listener: EnvironmentDataListener): void {
    this.listener = listener;
    this.stopped = false;
    this.retryCount = 0;
    this.epoch++;
    const gen: number = this.epoch;
    this.listener?.onConnState('connecting');

    const clientOptions: MqttClientOptions = {
      url: this.url,
      clientId: `t7app_${Math.floor(Math.random() * 100000)}`,
      // 关键修复：必须显式使用内存持久化。
      // 缺省的文件持久化（persistenceType=0）需要提供有效目录，
      // 否则原生层 MQTTAsync_create 返回 rc=-2（PERSISTENCE_ERROR），Initialize fail。
      persistenceType: 1
    };
    this.client = new MqttClient(clientOptions);

    // 消息回调必须先于 subscribe 注册，避免漏消息
    this.client.messageArrived((err: Error, msg: MqttMessage) => {
      if (this.stopped || gen !== this.epoch) {
        return; // 已停止/已换代的迟到回调，丢弃
      }
      if (err || !msg) {
        return;
      }
      this.handleMessage(msg.topic, msg.payload);
    });

    // 连接意外断开（网络抖动/broker 重启）→ 自动重连
    this.client.connectLost((err: Error, resp: MqttResponse) => {
      if (this.stopped || gen !== this.epoch) {
        return;
      }
      this.clearConnectionTimer();
      this.attempt++;
      this.connected = false;
      this.listener?.onStatus(false);
      this.listener?.onConnState('disconnected');
      this.scheduleReconnect();
    });

    this.connectToBroker(gen);
  }

  private connectToBroker(gen: number): void {
    if (this.stopped || gen !== this.epoch || !this.client) {
      return;
    }
    const attempt: number = ++this.attempt;
    this.listener?.onConnState('connecting');
    hilog.info(0x0000, TAG, 'connect begin (gen=%{public}d)', gen);
    const options: MqttConnectOptions = { cleanSession: true, keepAliveInterval: 60, connectTimeout: 30 };
    const client: MqttClient = this.client;
    this.clearConnectionTimer();
    this.connectionTimer = setTimeout(() => {
      if (!this.stopped && gen === this.epoch && attempt === this.attempt) {
        this.attempt++;
        this.failConnect('connect/subscribe timeout');
      }
    }, 15000);
    try {
      client.connect(options).then((resp: MqttResponse) => {
        if (this.stopped || gen !== this.epoch || attempt !== this.attempt) {
          return;
        }
        hilog.info(0x0000, TAG, 'connect resolved, code=%{public}d', resp.code);
        if (resp.code !== 0) {
          this.failConnect('broker code=' + resp.code);
          return;
        }
        this.connected = true;
        const sub: MqttSubscribeOptions = { topic: TOPIC_PREFIX + '/#', qos: 0 };
        client.subscribe(sub).then((result: MqttResponse) => {
          if (this.stopped || gen !== this.epoch || attempt !== this.attempt) {
            return;
          }
          if (result.code !== 0) {
            this.failConnect('subscribe code=' + result.code);
            return;
          }
          this.clearConnectionTimer();
          this.retryCount = 0;
          hilog.info(0x0000, TAG, 'subscribe success');
          this.listener?.onConnState('connected');
        }).catch((e: Error) => {
          if (!this.stopped && gen === this.epoch && attempt === this.attempt) {
            this.failConnect('subscribe: ' + e.message);
          }
        });
      }).catch((e: Error) => {
        if (!this.stopped && gen === this.epoch && attempt === this.attempt) {
          this.failConnect('connect: ' + e.message);
        }
      });
    } catch (e) {
      this.failConnect('connect exception: ' + (e as Error).message);
    }
  }

  private clearConnectionTimer(): void {
    if (this.connectionTimer >= 0) {
      clearTimeout(this.connectionTimer);
      this.connectionTimer = -1;
    }
  }

  private failConnect(reason: string): void {
    this.clearConnectionTimer();
    this.attempt++;
    if (this.connected && this.client) {
      this.client.disconnect().catch((e: Error) => {
        hilog.error(0x0000, TAG, 'disconnect after failure: %{public}s', e.message);
      });
    }
    this.connected = false;
    hilog.error(0x0000, TAG, 'connect fail: %{public}s', reason);
    this.listener?.onConnState('disconnected');
    this.scheduleReconnect();
  }

  private scheduleReconnect(): void {
    if (this.stopped || this.retryTimerId >= 0) {
      return;
    }
    this.retryCount++;
    const delay: number = Math.min(RETRY_MIN_MS * Math.pow(2, this.retryCount - 1), RETRY_MAX_MS);
    const gen: number = this.epoch;
    this.retryTimerId = setTimeout(() => {
      this.retryTimerId = -1;
      this.connectToBroker(gen);
    }, delay);
  }

  private resetHeartbeat(): void {
    if (this.heartbeatTimer >= 0) {
      clearTimeout(this.heartbeatTimer);
    }
    const gen: number = this.epoch;
    this.heartbeatTimer = setTimeout(() => {
      if (!this.stopped && gen === this.epoch) {
        this.heartbeatTimer = -1;
        this.listener?.onStatus(false);
      }
    }, Math.max(1, appSettings.samplePeriod) * 3000);
  }

  stop(): void {
    this.stopped = true;
    this.epoch++;
    this.attempt++;
    this.clearConnectionTimer();
    if (this.heartbeatTimer >= 0) {
      clearTimeout(this.heartbeatTimer);
      this.heartbeatTimer = -1;
    }
    if (this.retryTimerId >= 0) {
      clearTimeout(this.retryTimerId);
      this.retryTimerId = -1;
    }
    if (this.connected && this.client) {
      this.client.disconnect().catch((e: Error) => {
        hilog.error(0x0000, TAG, 'disconnect: %{public}s', e.message);
      });
    }
    this.connected = false;
    this.listener?.onConnState('disconnected');
    this.listener = undefined;
  }

  sendCommand(json: string): void {
    if (!this.connected || !this.client) {
      hilog.warn(0x0000, TAG, 'command skipped: disconnected');
      return;
    }
    const pubOptions: MqttPublishOptions = {
      topic: TOPIC_PREFIX + '/gateway/command', payload: json, qos: 0
    };
    this.client.publish(pubOptions).catch((e: Error) => {
      hilog.error(0x0000, TAG, 'publish: %{public}s', e.message);
    });
  }

  // 按 topic 分发，并做两层校验：
  //  1) 节点编号必须与设置页"节点名称"一致（防止公共 broker 上其他人的消息串台）
  //  2) payload 字段由 MessageParser 严格校验（缺失/非法 → 丢弃）
  private msgCount: number = 0;

  private handleMessage(topic: string, payload: string): void {
    this.msgCount++;
    if (this.msgCount % 5 === 1) {
      hilog.info(0x0000, TAG, 'msg #%{public}d topic=%{public}s', this.msgCount, topic);
    }
    const sub: string = topic.substring(TOPIC_PREFIX.length + 1);
    const parts: string[] = sub.split('/');
    if (parts.length < 2) {
      return;
    }
    const nodeTopic: boolean = parts[0] === appSettings.nodeName;
    const gatewayTopic: boolean = parts[0] === 'gateway';
    if ((!nodeTopic && !gatewayTopic) || parts.length !== 2) {
      return;
    }
    const suffix: string = sub.substring(parts[0].length + 1);
    if (nodeTopic && suffix === 'telemetry') {
      const m = MessageParser.parseTelemetry(payload);
      if (m) {
        this.resetHeartbeat();
        this.listener?.onStatus(true);
        this.listener?.onTelemetry(m.temp, m.humi, m.lux, m.occupancy, m.ts);
      }
    } else if (nodeTopic && suffix === 'status') {
      const m = MessageParser.parseStatus(payload);
      if (m) {
        if (m.online) {
          this.resetHeartbeat();
        }
        this.listener?.onStatus(m.online);
      }
    } else if (gatewayTopic && suffix === 'actuator') {
      const m = MessageParser.parseActuator(payload);
      if (m) {
        this.listener?.onActuator(m.servo, m.led, m.mode, m.level);
      }
    } else if (gatewayTopic && suffix === 'alarm') {
      const m = MessageParser.parseAlarm(payload);
      if (m) {
        this.listener?.onAlarmEvent(m.type, `值 ${m.value}，阈值 ${m.threshold}`, m.action);
      }
    }
  }
}
