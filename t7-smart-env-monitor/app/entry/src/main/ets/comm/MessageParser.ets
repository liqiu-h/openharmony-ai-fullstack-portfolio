// MQTT payload -> 协议对象的解析器。字段与 protocol.md 一一对应。
// v2：严格校验——JSON 解析失败、必填字段缺失、类型错误、数值超出合理范围，
//     一律返回 undefined，调用方丢弃该条消息（防止脏数据污染页面与告警）。

import { ActuatorMessage, AlarmMessage, NodeStatusMessage, TelemetryMessage } from '../model/Messages';

export class MessageParser {
  // 数值字段：必须是有限数字，且落在 [min, max] 内
  private static num(o: Record<string, Object>, key: string, min: number, max: number): number | undefined {
    const v = o[key] as number;
    if (typeof v !== 'number' || !isFinite(v) || v < min || v > max) {
      return undefined;
    }
    return v;
  }

  private static str(o: Record<string, Object>, key: string, allowed: string[] | undefined): string | undefined {
    const v = o[key] as string;
    if (typeof v !== 'string' || v === '') {
      return undefined;
    }
    if (allowed && allowed.indexOf(v) < 0) {
      return undefined;
    }
    return v;
  }

  static parseTelemetry(payload: string): TelemetryMessage | undefined {
    try {
      const o: Record<string, Object> = JSON.parse(payload) as Record<string, Object>;
      const temp = MessageParser.num(o, 'temp', -50, 100);
      const humi = MessageParser.num(o, 'humi', 0, 100);
      if (temp === undefined || humi === undefined) {
        return undefined;
      }
      return {
        temp: temp,
        humi: humi,
        lux: MessageParser.num(o, 'lux', 0, 100000) ?? 0,
        occupancy: (o['occupancy'] as boolean) ?? false,
        ts: MessageParser.num(o, 'ts', 0, 1e12) ?? 0,
      };
    } catch (e) {
      return undefined;
    }
  }

  static parseStatus(payload: string): NodeStatusMessage | undefined {
    try {
      const o: Record<string, Object> = JSON.parse(payload) as Record<string, Object>;
      const online = o['online'] as boolean;
      if (typeof online !== 'boolean') {
        return undefined;
      }
      return {
        online: online,
        rssi: MessageParser.num(o, 'rssi', -120, 0) ?? 0,
        fw: (o['fw'] as string) ?? '',
      };
    } catch (e) {
      return undefined;
    }
  }

  static parseAlarm(payload: string): AlarmMessage | undefined {
    try {
      const o: Record<string, Object> = JSON.parse(payload) as Record<string, Object>;
      const type = MessageParser.str(o, 'type',
        ['temp_high', 'humi_high', 'both_high', 'recovered', 'offline']);
      if (type === undefined) {
        return undefined;
      }
      return {
        type: type,
        value: MessageParser.num(o, 'value', -50, 1e6) ?? 0,
        threshold: MessageParser.num(o, 'threshold', 0, 1e6) ?? 0,
        action: MessageParser.str(o, 'action', undefined) ?? '',
        ts: MessageParser.num(o, 'ts', 0, 1e12) ?? 0,
      };
    } catch (e) {
      return undefined;
    }
  }

  static parseActuator(payload: string): ActuatorMessage | undefined {
    try {
      const o: Record<string, Object> = JSON.parse(payload) as Record<string, Object>;
      const servo = MessageParser.num(o, 'servo', 0, 180);
      const led = MessageParser.str(o, 'led', ['off', 'on', 'slow', 'fast']);
      const mode = MessageParser.str(o, 'mode', ['auto', 'manual']);
      const level = MessageParser.str(o, 'level', ['normal', 'watch', 'alarm', 'offline']);
      if (servo === undefined || led === undefined || mode === undefined || level === undefined) {
        return undefined;
      }
      return {
        servo: servo,
        led: led,
        mode: mode,
        level: level,
        ts: MessageParser.num(o, 'ts', 0, 1e12) ?? 0,
      };
    } catch (e) {
      return undefined;
    }
  }
}
