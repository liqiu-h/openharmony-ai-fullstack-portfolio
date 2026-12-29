# 智慧病房监测系统（Ward_ai）

基于 HarmonyOS / ArkTS / ArkUI 的病房体征监测应用，配套 Python TCP 服务端与 SQLite 数据库。App 负责登录、病房列表实时刷新、异常告警与病人详情查询；账号与健康数据统一存储在服务端 `data.db`，App 不保存业务数据。

> **验证状态**：已完成 HarmonyOS 真机实测（登录、体征轮询、异常弹窗、详情查询与异常提示）；服务端运行于本地 PC。

## 功能与实现

| 模块 | 实现方式 |
| --- | --- |
| TCP 请求层 | `Request.ets` 的 `sendRequest(action, params)`：创建、绑定、连接、发送、累积收包、JSON 解析并关闭连接 |
| 登录 | 查询服务端 `users` 表；账号不存在、密码错误、无法连接服务器三种情况分别提示 |
| 列表页 | 每 5 秒轮询 `health_data` 表，通过 `List + ForEach` 展示床号、姓名与正常/异常状态 |
| 异常告警 | 以 `Set<number>` 记录已提示床号，同一病人只弹一次，避免重复弹窗 |
| 详情页 | 路由只携带床号，`onPageShow` 时按需查询最新数据，以 2×2 `Grid` 展示指标，超标项红色高亮 |
| 服务端 | Python TCP Socket + SQLite；`data.db` 保存 `users` 与 `health_data` 两张表 |

## 快速运行

### 1. 启动服务端

在仓库根目录执行：

```bash
cd smart-ward-system/server
python simpleServer.py
```

首次启动会自动建表、写入测试账号 `doctor` / `nurse`，并生成 6 位病人的健康数据（1 床和 4 床数据故意超标），随后打印本机 IP。数据保存在 `server/data.db`。

重置数据：停止服务端，删除 `data.db`，再重新启动。

### 2. 运行 App

1. 用 DevEco Studio 打开 `smart-ward-system/app`，等待 Sync 完成；
2. 配置签名，在 HarmonyOS 真机上运行 `entry`；
3. 登录页填写：

| 字段 | 值 |
| --- | --- |
| 账号 | `doctor` |
| 密码 | `123456` |
| 服务器 IP | 服务端打印的局域网 IP |
| 端口 | `4120` |

登录成功后，列表页每 5 秒刷新一次；1 床和 4 床会显示异常并弹出告警；点击条目进入详情页查看各项体征。

> 真机与电脑需处于同一局域网。`server/simpleClient.py` 可用于在电脑端查看数据库内容。

## 数据库结构

```text
users
  id(0)  account(1)  password(2)  name(3)  role(4)

health_data
  bed(0)  name(1)  gender(2)  age(3)  sbp(4)  dbp(5)  glu(6)  spo2(7)  time(8)
```

## 正常范围与异常判断

| 指标 | 正常范围 | 判断函数 |
| --- | --- | --- |
| 血压 | 收缩压 90–139，舒张压 60–89 mmHg | `bpError` |
| 血氧 | 95%–100% | `spo2Error` |
| 血糖 | 4.4–7.1 mmol/L | `gluError` |

任一指标超出范围即判定异常，弹窗中会给出具体原因。

## 实现说明

- **流式 TCP 响应**：App 侧累积收到的数据片，只有可解析为完整 JSON 时才结束；`finished` 标志位防止重复回调。
- **定时器清理**：页面退出时销毁轮询定时器，避免后台定时任务与内存泄漏。
- **按需查询**：列表跳转只传床号，详情页自行拉取最新体征，保证打开详情时看到的是新一轮数据。
- **三种登录异常**：账号不存在、密码错误、网络异常分别提示，避免统一显示“登录失败”。
- **兼容性**：项目已通过 DevEco hvigor 构建；部分界面 API 在新版本 SDK 下会有废弃警告，不影响运行。

> 本项目聚焦 TCP、SQLite 与实时 UI 联动，采用 SQL 文本协议和明文测试账号，仅适合本地演示环境，不应直接部署到公网。
