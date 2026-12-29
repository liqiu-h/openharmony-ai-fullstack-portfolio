# 智慧病房（Ward_ai）

实验 3 的课程作业，按课件《三个页面结构总回顾》的思路写的：**App 只做 query 查询，
数据全部放在服务器那边的 data.db 里**。共三个页面。

- App 工程：`Ward_ai/`（DevEco Studio 打开这个目录；你 DevEco 里的 `ward_ai` 工程内容一样）
- 服务器：`../simpleServer/`（实验手册给的示例代码，只加了一点监听地址 + 启动时造数据）

## 一、三个页面

| 页面 | 文件 | 干什么 |
| --- | --- | --- |
| 登录页 | `entry/src/main/ets/pages/Login.ets` | 输入账号密码 → 用 query 查 users 表 → 账号不存在 / 密码错误 / 网络异常 分开提示 → 成功 pushUrl 跳列表页 |
| 列表页 | `entry/src/main/ets/pages/WardList.ets` | `setInterval` 每 5 秒 query 一次 health_data，List+ForEach 显示床号、姓名、正常/异常；异常用 `Set<number>` 去重后弹 AlertDialog |
| 详情页 | `entry/src/main/ets/pages/RecordDetail.ets` | 只接收床号，`onPageShow` 自己 query 这个病人的数据，2×2 Grid 四宫格显示，超标用红色边框 |

两个公共文件：

| 文件 | 干什么 |
| --- | --- |
| `entry/src/main/ets/common/Request.ets` | `sendRequest(action, params)`：TCP 创建 → 绑定 → 连接 → 发送 → 收数据 → 关闭 |
| `entry/src/main/ets/common/Data.ets` | `Patient` 数据结构 + 正常范围判断（`isAbnormal`、`reasonText`） |

## 二、跑起来（两步）

### 1. 启动服务器

```bash
cd ../simpleServer
python simpleServer.py
```

第一次启动时服务器会自己：
- 建 `users` 表和 `health_data` 表
- 写入测试账号 `doctor` / `nurse`
- 随机生成 6 位病人的健康数据（1 床和 4 床故意超标）

数据都存在服务器目录下的 **`data.db`** 里。启动后会打印 **本机 IP**，App 登录页要填它。

> 想重新生成一批数据：停掉服务器 → 删掉 `data.db` → 再启动服务器。

### 2. 运行 App

DevEco Studio 里打开 `Ward_ai`（或你新建的 `ward_ai`），点「同步」后运行。

登录页填：

| 栏位 | 填什么 |
| --- | --- |
| 账号 | `doctor` |
| 密码 | `123456` |
| 服务器 IP | 第 1 步服务器打印的本机 IP |
| 端口 | `4120` |

登录成功后：

- 列表页每 5 秒刷新一次，1 床和 4 床显示红色「异常」，同时弹出告警弹窗；
- 点任意病人进入详情页，看这个人的数据，超标项是红色边框。

`simpleClient.py` 是可选的：在电脑上查看数据库里到底有什么。

## 三、数据库（服务器端的 data.db）

```
users
  id(0)  account(1)  password(2)  name(3)  role(4)

health_data
  bed(0)  name(1)  gender(2)  age(3)  sbp(4)  dbp(5)  glu(6)  spo2(7)  time(8)
```

App 登录时 `res.data[0][2]` 取到的就是密码、`res.data[0][3]` 是姓名；
列表页把每一行按下标转成 `Patient` 对象。

## 四、正常范围

| 指标 | 范围 | 判断在哪 |
| --- | --- | --- |
| 血压 | 高压 90~139，低压 60~89 mmHg | `Data.ets` 的 `bpError` |
| 血氧 | 95%~100% | `Data.ets` 的 `spo2Error` |
| 血糖 | 4.4~7.1 mmol/L | `Data.ets` 的 `gluError` |

任意一项超标就算异常（`isAbnormal`），弹窗里会写清楚是哪一项（`reasonText`）。

## 五、实验要求对照

| 要求 | 在哪 |
| --- | --- |
| 通过网络连接本地服务器 | `Request.ets` 的 TCP Socket |
| 病人数据和账号保存在服务器数据库 | `simpleServer.py` 的 `init_data()` 写 `data.db` |
| 运行前先造一部分病人数据 | 服务器第一次启动自动生成 6 位病人（`init_data`） |
| 通过网络完成 UI 实时渲染 | 列表页 5 秒轮询 + `@State patients` |
| 账号密码登录，账号密码在服务器数据库 | 登录页 query users 表，三种情况分开提示 |
| 实时监控血压/血糖/血氧，异常弹窗 | `checkAbnormal` + `AlertDialog.show` |
| 点击条目查看具体健康数据 | `pushUrl` 只带床号 → 详情页自己 query → Grid 四宫格 |

## 六、说明

1. **数据为什么在服务器**：`data.db` 就在 `simpleServer/` 目录下，由服务器建表和写入，
   App 一行数据都不存，只负责查出来显示。
2. **为什么 App 用 query 而不是自定义 action**：课件就是这么设计的——服务器保持示例
   代码的 `create_table` / `insert` / `query` 三个动作不动，App 只管发 SQL。
3. **弹窗为什么不会刷屏**：用 `Set<number>` 记住已经提醒过的床号，同一个病人只弹一次。
4. **详情页为什么只传床号**：课件《跳转设计》讲的方案二，详情页自己查一次，
   保证打开时看到的是最新数据。
5. **登录三种情况分开提示**：账号不存在 / 密码错误 / 无法连接服务器，不能都写「登录失败」。
6. **编译情况**：已用 DevEco 的 hvigor 编译通过（`BUILD SUCCESSFUL`，无错误）。
   `router.pushUrl`、`AlertDialog.show` 会有「已废弃」的黄色提示，是 API 18 以后版本的原因，
   不影响运行。
