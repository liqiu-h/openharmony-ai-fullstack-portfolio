# T7 板端固件（板A 传感节点 / 板B 网关）

基于 WS63E（LiteOS）的星闪 + Wi-Fi 端侧物联网固件：板A 采集环境数据并通过 SLE 上报，板B 作为 SLE Server 与 Wi-Fi/MQTT 网关，负责迟滞判定、告警灯控制与通风窗状态输出。固件使用同一套二进制帧协议与 MQTT JSON 协议，可直接与 HarmonyOS App、PC 仿真器联调。

> **验证状态**：已完成 WS63E 真机与 HarmonyOS App 实测；PC 仿真器保留用于问题复现与回归对比。

## 目录结构

```text
firmware/
├── include/
│   ├── hal.h                  # 硬件适配层接口
│   ├── protocol.h             # 0xAA 0x55 + cmd + len + payload + crc8 帧结构
│   ├── hysteresis.h           # 迟滞状态机接口
│   └── sensors.h              # AHT20 / BMP280 驱动接口
├── common/
│   ├── protocol.c             # 帧打包/解析、CRC8、JSON 组装与命令字段提取
│   ├── hysteresis.c           # 正常/注意/告警/恢复判定
│   └── sensors.c              # AHT20(0x38) + BMP280 I2C 驱动
├── hal_ws63_a.c               # 板A：I2C、ADC、GPIO 与 SLE Client 适配
├── hal_ws63_b.c               # 板B：GPIO/PWM、SLE Server、Wi-Fi 与 MQTT 客户端
├── boardA_main.c              # 板A：采集 → 组帧 → SLE 上报（5 秒周期）
└── boardB_main.c              # 板B：SLE 收 → 迟滞判断 → LED/通风窗输出 → MQTT 收发
```

## 硬件连接

### 板A（传感节点）

| 模块 | 连接 |
| --- | --- |
| AHT20 温湿度 | 3.3V / GND；SDA → GPIO15，SCL → GPIO16；I2C 地址 `0x38` |
| BMP280 气压 | 与 AHT20 共用 I2C 总线；地址 `0x76` / `0x77` |
| HS-S20B 光敏 | 输出 → GPIO09（ADC_CHANNEL_2） |
| SR602 人体红外 | OUT → GPIO06（数字输入，内部下拉；高电平表示有人） |
| 板载心跳 LED | GPIO10（低电平点亮，每次采样上报闪烁） |

### 板B（网关）

| 模块 | 连接 |
| --- | --- |
| 外部 LED 告警模块 | 信号 → GPIO02（高电平点亮；灭 / 常亮 / 慢闪 / 快闪） |
| 板载通风窗模拟 LED | GPIO10，50Hz 软件 PWM，占空比 0% / 50% / 100% 对应 0° / 45° / 90° |
| Wi-Fi / MQTT | 连接 2.4GHz 热点，向 MQTT Broker 发布遥测/告警/执行器状态并订阅控制命令 |

> Wi-Fi 热点与 MQTT Broker 参数在 `boardB_main.c` 中配置；部署到新环境时请替换为本地参数，不要把真实凭据提交到公开仓库。

## 编译与烧录

1. 使用 WS63E SDK 工具链，将 `boardA_main.c` + `hal_ws63_a.c` + `common/*.c` 编译为板A固件；将 `boardB_main.c` + `hal_ws63_b.c` + `common/*.c` 编译为板B固件；
2. 按上表完成传感器、LED 与开发板接线，确认天线与供电正常；
3. 先烧录并启动板A，再烧录板B，最后启动 HarmonyOS App 连接同一 MQTT Broker。

## 串口观测点

- 板A：启动时可见 `[A] AHT20 init OK`、`[A] BMP280 init OK`；周期日志包含 `[A] tick=... temp=... humi=... lux=... pres=... occ=... sle=TX_OK`；
- 板B：启动后可见 `[B] SLE server advertising as T7_ENV_GW`；配对与联调日志包含 `[B] SLE->MQTT ...`、`[B][MQTT] Connected ...`；
- 手机 App：通信状态显示 `MQTT · 已连接`，遥测曲线、告警与执行器状态随板端数据变化。
