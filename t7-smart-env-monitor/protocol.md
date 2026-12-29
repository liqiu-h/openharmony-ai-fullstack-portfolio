# T7 环境监测与智能通风系统 —— 通信协议 v0.1

> 适用范围：PC 模拟器、WS63E 开发板（板A环境节点 / 板B网关）、HarmonyOS App。
> 三方实现必须遵循同一份协议；修改协议须更新本文档并同步所有实现。

## 1. 系统架构

```
[传感器 AHT20/光敏/人体]                          [手机 App]
      │  I2C/ADC/GPIO                              │  Wi-Fi
[板A 环境节点] ────── SLE（星闪）──────▶ [板B 网关] ──────┴──▶ [MQTT Broker]
  ADC采集、定时上报              接收、阈值判断、     ▲            │
                                LED/舵机控制        │            │
                                          hongmeng/t7/# 全部报文
```

项目支持三种运行方式：

- **App Mock**：App 使用内置模拟数据源，无需 MQTT。
- **PC 模拟器闭环**：PC 上 Python 模拟器扮演“节点 + 网关”，App 通过 MQTT 接入。
- **真机联调**：板A（节点）+ 板B（网关）固件收发与模拟器相同格式的 JSON，App 不改代码；已完成 WS63E 与 HarmonyOS 真机实测。

## 2. Topic 一览

| Topic | 方向 | 发布者 | 说明 |
|---|---|---|---|
| `hongmeng/t7/node01/telemetry` | 上行 | 节点 | 温湿度/光照/人体遥测 |
| `hongmeng/t7/node01/status` | 上行 | 节点 | 心跳与在线状态 |
| `hongmeng/t7/gateway/alarm` | 上行 | 网关 | 告警事件（进入/解除/离线） |
| `hongmeng/t7/gateway/actuator` | 上行 | 网关 | 执行器当前状态回显 |
| `hongmeng/t7/gateway/command` | 下行 | App | 控制命令（发给网关） |

多节点时把 `node01` 换成节点名（`node02`…），节点名可在设置页配置。

## 3. 上行报文

### 3.1 telemetry

```json
{"temp": 31.5, "humi": 72.0, "lux": 320, "occupancy": true, "ts": 1766553600}
```

| 字段 | 类型 | 说明 |
|---|---|---|
| `temp` | number | 温度 ℃，保留 1 位小数 |
| `humi` | number | 相对湿度 %，保留 1 位小数 |
| `lux` | number | 光照（ADC 换算值，0~4095 或 lux） |
| `occupancy` | bool | 是否有人（人体红外） |
| `ts` | number | Unix 时间戳（秒） |

### 3.2 status（心跳，每采样周期一条）

```json
{"online": true, "rssi": -52, "fw": "0.1"}
```

`online` 恒为 true；**离线由网关/App 按"超时未收到"判定**，不在线上报 false。

### 3.3 alarm

```json
{"type": "temp_high", "value": 31.5, "threshold": 30, "action": "LED快闪，舵机打开90°", "ts": 1766553600}
```

| type | 含义 |
|---|---|
| `temp_high` / `humi_high` / `both_high` | 温/湿度告警（进入告警态时发一条） |
| `recovered` | 告警解除（回落到恢复阈值以下时发一条） |
| `offline` | 节点离线（连续 3 个采样周期无数据） |

### 3.4 actuator（状态变化时 + 每周期回显）

```json
{"servo": 90, "led": "fast", "mode": "auto", "level": "alarm", "ts": 1766553600}
```

| 字段 | 取值 |
|---|---|
| `servo` | 0 / 45 / 90（通风窗角度） |
| `led` | off / on / slow / fast（单色红灯状态：熄灭/常亮/慢闪/快闪） |
| `mode` | auto / manual |
| `level` | normal / watch / alarm / offline（网关当前判定等级） |

## 4. 下行命令（gateway/command）

| cmd | 附加字段 | 说明 |
|---|---|---|
| `set_mode` | `mode`: auto / manual | 切换自动/手动 |
| `set_led` | `state`: off / on / slow / fast | 手动模式下设置红灯状态 |
| `set_servo` | `angle`: 0 / 45 / 90 | 手动模式下设置舵机 |
| `set_thresholds` | `temp_alarm` `humi_alarm` `temp_release` `humi_release` | App 下发阈值 |
| `resume_auto` | 无 | 等价 `set_mode:auto` |

示例：`{"cmd": "set_servo", "angle": 45}`

**手动模式规则**：手动模式下自动判断逻辑继续运行（告警事件照发），但**不改变**执行机构；恢复自动后立即按当前温湿度重新映射执行器。

## 5. 环境状态机（带恢复区间的迟滞判断）

默认参数：告警 30℃ / 75%，注意 28℃ / 70%，恢复 27℃ / 65%。

| 当前状态 | 触发条件 | 迁移到 |
|---|---|---|
| normal | temp ≥ 30 或 humi ≥ 75 | **alarm** |
| normal | temp ≥ 28 或 humi ≥ 70 | watch |
| watch | temp ≥ 30 或 humi ≥ 75 | **alarm** |
| alarm | temp ≤ 27 且 humi ≤ 65 | **normal**（发 recovered） |
| alarm | 27 < temp < 30（或湿度滞留区间） | 保持 alarm（迟滞，防抖动） |
| 任意 | 连续 3 个采样周期无 status/telemetry | **offline** |

### 执行器映射（auto 模式）

| level | LED（单色红灯） | 舵机 | App 显示 |
|---|---|---|---|
| normal | off 熄灭 | 0° | 环境正常 |
| watch | slow 慢闪 | 45° | 注意 |
| alarm | fast 快闪 | 90° | 严重告警 |
| offline | fast 快闪 | 保持安全角度（不变） | 节点离线 |

## 6. 时序参数

| 参数 | 默认值 | 存放 |
|---|---|---|
| 采样周期 | 5 s | App 设置页下发 `set_thresholds` 外的周期约定：节点固定周期，模拟器 `--period` |
| 离线判定 | 3 × 采样周期 | 网关 + App 双端实现 |
| 通风延时 | 10 s（预留） | 防止舵机频繁动作 |
| 阈值 | 见第 5 节 | App 设置页 → Preferences + `set_thresholds` 下发 |

## 7. 板间 SLE 帧映射

SLE 采用二进制帧，payload 为对应 JSON 字段的数值形式：

```
0xAA 0x55 | cmd | len | payload | crc8
cmd: 0x01 telemetry  0x02 status  0x10 command
```

网关收到 SLE 帧后解出 telemetry/status，再按本协议发 MQTT；App→网关的 command 由网关 MQTT 接收（Wi-Fi 方向），不必经 SLE 下发。

## 8. 测试矩阵（按状态机生成）

| 编号 | 操作 | 预期 |
|---|---|---|
| T01 | 模拟正常环境 | 绿灯 / 舵机 0° / App 显示正常 |
| T02 | 模拟高温（≥30℃） | 红灯 / 舵机 90° / 告警记录 temp_high |
| T03 | 模拟高湿（≥75%） | 同上，humi_high |
| T04 | 温湿度同时超标 | both_high，单条告警记录 |
| T05 | 高温后降温到 28℃ | 保持告警（迟滞生效） |
| T06 | 继续降到 ≤27℃ | recovered，LED 熄灭 / 舵机 0° |
| T07 | 模拟节点离线 | 3 周期后 offline 告警，红灯快闪 |
| T08 | 离线后恢复在线 | 状态恢复，按当前温湿度重新映射 |
| T09 | 手动模式设舵机 45° | actuator 回显 servo=45，mode=manual |
| T10 | 手动模式下触发高温 | 告警事件发出，但执行器不变 |
| T11 | 恢复自动 | 执行器立即按当前温湿度重新映射 |
| T12 | App 修改阈值下发 | 网关按新阈值判定 |
