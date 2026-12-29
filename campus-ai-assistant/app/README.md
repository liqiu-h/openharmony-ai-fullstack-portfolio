# 校园 AI 助手（CampusAI）

基于 HarmonyOS / ArkTS / ArkUI（Stage 模型）的流式问答应用：支持多轮上下文、本地校园知识检索、联网搜索（通过 PC 代理）、异常提示与本地会话持久化。

> **验证状态**：已完成 HarmonyOS 真机实测。PC 端 `MOCK` 模式与模拟器入口保留，用于异常场景复现和降级验证。

## 功能概览

- **对话界面**：消息气泡、快捷问题、流式输出、停止生成、重新生成、新建/清空会话；
- **大模型请求**：`requestInStream` 流式请求、SSE 解析（缓冲拼行、流式 UTF-8 解码、坏片段容错）；
- **多轮上下文**：system 提示 + 最近 6 轮 / 4000 字预算裁剪；
- **异常反馈**：将 HTTP 状态码与网络错误码转换为“原因 + 下一步 + 重试”提示；
- **本地持久化**：通过 Preferences 保存最多 20 个会话与设置，支持历史回看、单条删除与全部清除；
- **本地知识库**：`rawfile/campus_knowledge.json` 按关键词匹配，作为 system 资料注入并显示来源；
- **联网搜索**：请求携带 `search: true` 时，由 PC 代理检索网页并将摘要和来源交给模型，界面显示来源；
- **安全**：代理模式下 App 不保存任何服务密钥；直连模式的密钥仅在设置页运行时输入。代理或搜索配置中的密钥仅存放在电脑环境变量中。

## 目录结构

```text
app/
├── AppScope/app.json5                 应用级配置
├── entry/src/main/module.json5        模块配置与网络权限
├── entry/src/main/ets/
│   ├── entryability/EntryAbility.ets  入口，加载 pages/Index
│   ├── model/ChatModels.ets           ChatMessage / ApiMessage / SourceItem / 存储转换
│   ├── common/AppSettings.ets         运行配置（地址、模式、模型、密钥、联网开关）
│   ├── common/Prompts.ets             系统提示与快捷问题
│   ├── common/KnowledgeBase.ets       本地校园知识库加载、匹配与注入
│   ├── service/LlmService.ets         流式请求、seq 过期回调处理、停止生成
│   ├── service/SseParser.ets          行缓冲、util.TextDecoder 流式解码、来源事件
│   ├── service/ContextBuilder.ets     组装上下文并裁剪（含知识库资料）
│   ├── service/ErrorText.ets          状态码/错误码到中文提示的映射
│   ├── storage/ChatStore.ets          Preferences 会话与设置持久化
│   ├── components/MessageBubble.ets   气泡组件（@ObjectLink）
│   └── pages/                         聊天主页、历史页、设置页
└── entry/src/main/resources/rawfile/campus_knowledge.json
```

## 快速开始

### 1. 启动代理（模拟模式）

在仓库根目录执行：

```bash
cd campus-ai-assistant/proxy
MOCK=1 python aiProxy.py
```

Windows PowerShell：

```powershell
$env:MOCK = "1"
python aiProxy.py
```

浏览器访问 `http://127.0.0.1:8787/health`，应返回 `{"ok": true, "mode": "mock"}`。

### 2. 运行 App

1. 用 DevEco Studio 打开 `app/` 目录，等待项目同步完成；
2. 配置签名后，在 HarmonyOS 真机或模拟器上运行 `entry`；
3. 在 App 设置页填写代理地址：`http://<电脑局域网IP>:8787/v1/chat/completions`，模型名填 `mock-model`；
4. 回到聊天页提问，即可看到逐字输出。

> 模拟器/真机不能填 `127.0.0.1`，因为它指向设备自身。手机与电脑需处于同一网络，电脑防火墙需允许 8787 端口。局域网联调使用明文 HTTP；正式部署应改用 HTTPS。

### 3. 接入真实模型与联网搜索（可选）

在代理所在电脑设置环境变量：

```powershell
$env:UPSTREAM_URL = "https://api.example.com/v1/chat/completions"
$env:UPSTREAM_KEY = "your-api-key"
$env:UPSTREAM_MODEL = "your-model"
$env:SEARCH_PROVIDER = "bocha"      # 可选：bocha / tavily / serper / bing / so360 / mock
$env:SEARCH_KEY = "your-search-key"
python aiProxy.py
```

默认搜索源失败时会自动回退到备用平台；不需要联网时可在 App 设置页关闭搜索开关。

## 异常场景验证

`MOCK=1` 模式支持通过在问题中携带标记复现异常，用于验证客户端提示、连接清理和降级路径：

| 标记 | 模拟场景 |
| --- | --- |
| `#401` | 鉴权失败 |
| `#429` | 请求限流 |
| `#500` | 服务端错误 |
| `#badsse` | SSE 中出现无法解析的坏片段 |
| `#timeout` | 上游长时间不响应 |
| `#cut` | 回答中途连接断开 |
| `#empty` | 只返回结束标记、没有正文 |
| `#slow` | 慢速逐字输出 |

## 安全自查

发布前检查工程中是否残留密钥：

```powershell
Select-String -Path .\entry\src\main\ets\*.ets -Pattern "sk-|Bearer " -Recurse
```

密钥只应保存在电脑环境变量（代理模式）或设置页运行时输入（直连模式）；聊天记录仅保存在本机，可在设置页清除。

## 已知说明

- API 26 下 `router`、`promptAction`、`AlertDialog`、`getContext` 等接口会有废弃警告，不影响编译和运行；
- 命令行构建产物可能是未签名 HAP，DevEco 点击 Run 时会自动签名安装。
