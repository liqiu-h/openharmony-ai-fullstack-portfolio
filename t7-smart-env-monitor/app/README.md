# T7EnvironmentMonitor

基于鸿蒙与星闪通信的环境监测与智能通风系统 —— HarmonyOS 手机端 App。

工程由本仓库（DevEco Studio 6.0 / SDK 6.0.2(22) / Stage 模型 / ArkTS）直接打开即可使用。

> 验证状态：已完成 HarmonyOS 真机与 WS63E 板端的 MQTT 联调实测；Mock 与 PC 模拟器模式保留，用于演示、异常复现和回归验证。

## 打开步骤

1. DevEco Studio → **File → Open** → 选择本目录（`t7-smart-env-monitor/app`）
2. 等待 Sync 完成（首次会下载依赖）
3. 签名：**File → Project Structure → Signing Configs** → 勾选 Automatically generate signature（需已登录华为账号）
4. 连接 HarmonyOS 真机（或选择模拟器）→ 点击 **Run**

## 通信模式切换（不用改代码）

**设置页 → 📡 通信模式 → 选择并保存**，立即生效，首页"🔌 通信"行实时显示连接状态：

- **🧪 Mock 模拟**（默认）：本地模拟数据，无需硬件；首页底部有六个场景测试按钮（正常/高温/高湿/双超标/离线/在线）
- **🌐 MQTT 通信**：连接设置页填写的 MQTT 服务器地址，消费真实消息；
  连接失败/断线自动重连（指数退避 3s→30s）；只接收与所配置"节点名称"匹配的消息

数据持久化：曲线（120 点）、告警记录（50 条上限）、场景与阈值保存在本地 Preferences，
退出 App 重进后恢复并继续监测。关闭"保存历史数据"开关则每次全新开始。

## MQTT 联调

### 真机联调

1. 确认板A、板B已按固件说明烧录并上电，板B已连接 2.4GHz 热点与同一 MQTT Broker；
2. App 设置页通信模式选择 **MQTT**，地址填 `tcp://<Broker IP>:1883`，保存；
3. 首页通信状态显示 `MQTT · 已连接` 后，观察遥测曲线与告警联动；
4. 在控制页发送命令，板B执行并在执行器状态中回显。

### 可选：PC 模拟器联调

1. PC 启动 broker 与模拟器（`../simulator/t7_simulator.py`）：

```bash
# 终端1：本机 broker（纯 Python，零安装；无需 mosquitto）
uv run --with amqtt python broker.py

# 终端2：板端替身模拟器
uv run --with paho-mqtt python t7_simulator.py --host 127.0.0.1 --port 1883
```

2. App 设置页：通信模式选 **MQTT**，地址填 `tcp://<PC 局域网 IP>:1883`，保存
3. 首页通信状态显示 `MQTT · 已连接` 后，切换模拟器场景验证曲线/告警联动；
   控制页发命令，模拟器终端应打印收到的 command

> `@ohos/mqtt` 各版本接口略有差异，如编译/运行报错，只需调整
> `comm/MqttEnvironmentDataSource.ets` 一个文件。

## 目录结构

```
entry/src/main/ets/
├── entryability/EntryAbility.ets     # 入口 Ability（加载 pages/Index）
├── pages/                            # 页面层：Index(Tabs) + 五个页面
├── components/                       # 组件层：SensorCard / StatusIndicator / EnvironmentChart / ServoControl
├── manager/EnvironmentManager.ets    # 业务层单例：状态、告警、历史数据、数据源切换
├── logic/ThresholdEvaluator.ets      # 迟滞状态机（与模拟器、板B固件同构）
├── comm/                             # 通信层：Mock / MQTT 数据源 + MessageParser（严格校验）
├── data/EnvironmentDataSource.ets    # 数据源接口（业务层只依赖此接口）
├── model/                            # 协议报文与 UI 状态模型
└── settings/AppSettings.ets          # Preferences 持久化设置
```

协议（topic、JSON 字段、状态机）见仓库根目录 `protocol.md`。
