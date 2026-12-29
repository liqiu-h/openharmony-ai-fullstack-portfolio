# T7 板端固件（板A 传感节点 / 板B 网关）

> 语言：C99（WS63E LiteOS）。**逻辑层已按 protocol.md 完整实现**，硬件适配层（hal.h）等拿到
> SDK 例程后填实现——逻辑代码不随板子型号改变。

## 目录

```
firmware/
├── include/
│   ├── hal.h          # 硬件适配层接口（唯一需要接 SDK 的地方）
│   ├── protocol.h     # 帧格式 0xAA 0x55 + cmd + len + payload + crc8 + JSON 组帧
│   ├── hysteresis.h   # 迟滞状态机（与 App ThresholdEvaluator.ets 同构）
│   └── sensors.h      # AHT20 / BMP280 驱动接口
├── common/
│   ├── protocol.c     # 帧打包/解析、crc8、JSON 组装、命令字段提取
│   ├── hysteresis.c   # 告警/注意/恢复三档判定
│   └── sensors.c      # AHT20(0x38) + BMP280(0x76) I2C 驱动（寄存器级，可直接用）
├── boardA_main.c      # 板A：采集 → 组帧 → SLE 上报（5 秒周期）
└── boardB_main.c      # 板B：SLE 收 → 迟滞判断 → LED/舵机 → Wi-Fi MQTT 收发
```

## 接线表（板A）

| 模块 | 模块引脚 | 板A 引脚 | 备注 |
|---|---|---|---|
| AHT20 | VCC / GND / SCL / SDA | 3.3V / GND / I2C SCL / I2C SDA | 地址 0x38 |
| BMP280 | VCC / GND / SCL / SDA | 与 AHT20 **并线共用** SCL/SDA | 地址 0x76（SDO 接 GND）|
| 红外人体 | VCC / GND / OUT | 3.3V / GND / GPIO（待定引脚） | 高电平=有人 |
| 板载 LED | — | 板载 | 心跳指示（固件②不用） |

板B：舵机（VCC 5V / GND / PWM 信号）+ 板载红色 LED + Wi-Fi 天线（板载）。

## 拿到板子后的适配清单（按顺序）

1. **搭环境**：指导书工具链 + 烧录工具（对应"环境搭建"章节）
2. **烧官方 demo** 验证板子健康：I2C 例程、SLE 例程、Wi-Fi/MQTT 例程
3. **填 hal.h 对应实现**（把 demo 里的 API 接进来）：
   - `hal_i2c_init/read/write` ← I2C 例程
   - `hal_gpio_init/read` ← GPIO 例程
   - `hal_pwm_set_angle` ← PWM/舵机例程
   - `hal_sle_send` / SLE 收回调 ← `sle_uart` / `24_sle_humi` demo
   - `hal_wifi_connect` / `hal_mqtt_*` ← `easy_wifi` / `mqtt_sensor` demo
4. **编译烧录**：先板A（串口看采集值）→ 再板B（串口看 JSON）→ 双板联调 → App 验证

## 串口验证点

- 板A：5 秒一条 `[A] temp=26.5 humi=58.2 pres=1013.2 occ=1`，SLE tx 计数递增
- 板B：收到帧打印 `[B] RX n=1 crc=OK`，判断结果 `level=normal`，MQTT 连接后 App 收到
