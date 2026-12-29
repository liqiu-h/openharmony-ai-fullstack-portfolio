# AI Full-Stack & OpenHarmony Portfolio

> 端云协同 AI · 移动原生开发（ArkTS / ArkUI）· Python 全栈 · 端侧视觉 OCR · 星闪（SLE）与物联网通信

本仓库整理了个人在 **AI 全栈应用、端侧 AI 视觉、端云协同物联网（AIoT）及底层网络通信** 方向的 4 个代表性工程源码（已脱敏，不含签名证书、API 密钥及实验文档）。

---

## 项目总览

| 目录 | 项目名称 | 核心定位 | 关键技术栈 |
| :--- | :--- | :--- | :--- |
| [`campus-ai-assistant`](./campus-ai-assistant) | **校园 AI 智能助手** | 全栈 LLM 流式对话 + 知识库 + 联网搜索 | ArkTS/ArkUI、Python HTTP 代理、SSE 流式解析、`TextDecoder`、IP 限流、Mock 异常注入 |
| [`t7-smart-env-monitor`](./t7-smart-env-monitor) | **T7 星闪（SLE）端云协同环境管家** | 南北向端云协同 AIoT 系统 | OpenHarmony（WS63E + ArkTS）、星闪 SLE、MQTT、迟滞控制状态机、Python 仿真器 |
| [`timetable-ocr`](./timetable-ocr) | **课程表端侧 OCR 智能录入** | 端侧离线 AI 视觉识别与解析 | ArkTS/ArkUI、`@kit.CoreVisionKit`（OCR）、正则解析引擎、冲突检测、Preferences |
| [`smart-ward-system`](./smart-ward-system) | **校医院智慧病房与电子病历系统** | TCP 底层通信 + 实时体征监控全栈 | ArkTS/ArkUI、Python TCP Socket、SQLite、半包/粘包校验、Promise 封装 |

---

## 各项目核心架构与亮点

### 1. 校园 AI 智能助手（`campus-ai-assistant`）
- **客户端（`app/`）**：基于 `http.requestInStream` 实现七步问答流水线；手写 `SseParser` 缓冲区拼行与 `TextDecoder({ stream: true })` 解决跨包 UTF-8 中文截断；通过递增请求号 `seq` 与 `destroy()` 彻底消除快速重发/中途打断引发的异步竞态；使用 `@Observed` + `@ObjectLink` 实现气泡级细粒度局部刷新；实现“保头保尾（6 轮 / 4000 字）”上下文滑动裁剪。
- **代理服务（`proxy/aiProxy.py`）**：零第三方依赖 Python 标准库实现，API Key 严格隔离于服务端环境变量；支持线程安全 IP 滑动窗口限流、64KB 请求体防护、隐私脱敏日志；支持本地知识库打分注入与多源联网搜索（博查/Tavily 失败自动降级至 360/Bing）及 `MOCK=1` 异常注入测试（`#401/#429/#500/#badsse/#timeout/#cut`）。

### 2. T7 星闪（SLE）端云协同环境管家（`t7-smart-env-monitor`）
- **三端同构协议（`protocol.md`）**：定义 5 类上下行 MQTT Topic（`telemetry`/`status`/`alarm`/`actuator`/`command`），实现板端固件（`firmware/`）、PC 仿真替身（`simulator/`）与手机 App（`app/`）零改码无缝切换。
- **端云闭环与迟滞状态机**：WS63E 节点采集温湿度/光照/人体红外，经星闪 SLE 上报网关；网关内置带恢复区间的迟滞状态机（30℃ 告警 / 27℃ 恢复）防止执行器抖动，并支持连续 3 周期无心跳离线判定与手动/自动模式切换。

### 3. 课程表端侧 OCR 智能录入（`timetable-ocr`）
- 接入鸿蒙原生端侧视觉能力 `@kit.CoreVisionKit`（`textRecognition`）实现离线文字识别，并通过 `ocrRequestId` 防止连续选图引发的异步结果覆盖。
- 自研 `CourseParser` 解析引擎，支持缺失字段标红人工校正、时间槽冲突检测（合并/覆盖双策略）及周视图/列表双视图切换。

### 4. 校医院智慧病房与电子病历系统（`smart-ward-system`）
- 移动端封装基于 Promise 的 TCP Socket 请求层，处理流式 TCP 半包/粘包拼接校验与 `finished` 防重复回调，并在 `aboutToDisappear` 严格清理轮询定时器防止内存泄漏。
- 结合 `Set<number>` 实现 $O(1)$ 已告警床号去重防止弹窗风暴，服务端基于 Python Socket + SQLite 持久化。

---

## 快速体验（以校园 AI 助手代理为例）

```bash
# 模拟模式（无需 API Key，支持 #401 / #timeout / #badsse 等异常注入测试）
MOCK=1 python campus-ai-assistant/proxy/aiProxy.py

# 真实模式（OpenAI 兼容接口）
UPSTREAM_URL="https://api.example.com/v1/chat/completions" \
UPSTREAM_KEY="your-api-key" \
UPSTREAM_MODEL="your-model" \
python campus-ai-assistant/proxy/aiProxy.py
```

> **安全说明**：所有鸿蒙工程中的 `signingConfigs` 均已清空，运行前请在 DevEco Studio 中配置个人调试签名；服务端代理密钥请通过环境变量注入，切勿硬编码提交。
