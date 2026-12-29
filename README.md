# AI Full-Stack & OpenHarmony Portfolio

[![Python CI](https://github.com/liqiu-h/openharmony-ai-fullstack-portfolio/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/liqiu-h/openharmony-ai-fullstack-portfolio/actions/workflows/ci.yml)

> 端侧 AI 应用 · OpenHarmony（ArkTS / ArkUI）· Python 全栈 · 端侧 OCR · 星闪（SLE）与物联网通信

本仓库整理了 4 个完整工程源码，覆盖 **LLM 应用、端侧 AI 视觉、端侧物联网与 TCP 实时数据系统**。仓库仅保留源码，不包含签名证书、API 密钥与本地构建产物。

> **验证状态**：4 个项目均已完成 HarmonyOS 真机 / WS63E 开发板实测；仓库同时保留 PC 模拟器与 Mock 模式，便于复现异常、验证降级流程和回归测试。

## 持续集成（CI）

仓库使用 GitHub Actions 执行 Python 语法检查与单元测试，覆盖 AI 代理的文本清洗、SSE 输出、查询构造、结果去重、限流阈值，以及 TCP 故障注入服务的分片逻辑。工作流位于 [`.github/workflows/ci.yml`](./.github/workflows/ci.yml)。

---

## 项目总览

| 目录 | 项目名称 | 核心定位 | 关键技术栈 |
| :--- | :--- | :--- | :--- |
| [`campus-ai-assistant`](./campus-ai-assistant) | **校园 AI 智能助手** | LLM 流式对话 + 本地知识检索 + 联网搜索 | ArkTS/ArkUI、Python HTTP 代理、SSE、`util.TextDecoder` 流式解码、IP 限流、Mock 异常注入 |
| [`t7-smart-env-monitor`](./t7-smart-env-monitor) | **T7 星闪（SLE）端侧环境管家** | WS63E 节点 + 网关 + HarmonyOS App 的端侧物联网系统 | OpenHarmony（WS63E + ArkTS）、星闪 SLE、MQTT、迟滞状态机、PC 仿真器 |
| [`timetable-ocr`](./timetable-ocr) | **课程表端侧 OCR 智能录入** | 端侧 OCR 识别、课表结构化解析与校正 | ArkTS/ArkUI、`@kit.CoreVisionKit`（OCR）、正则解析引擎、冲突检测、Preferences |
| [`smart-ward-system`](./smart-ward-system) | **智慧病房监测系统** | TCP 通信 + 实时体征监测 + SQLite 持久化 | ArkTS/ArkUI、Python TCP Socket、SQLite、流式收包校验、Promise 封装 |

---

## 各项目核心架构与亮点

### 1. 校园 AI 智能助手（`campus-ai-assistant`）
- **客户端（`app/`）**：基于 `http.requestInStream` 实现流式问答流程；`SseParser` 使用行缓冲拼行与 `util.TextDecoder` 流式解码处理跨包 UTF-8 中文截断；通过递增请求号 `seq` 与 `destroy()` 避免快速重发或中途停止时的回调串台；使用 `@Observed` + `@ObjectLink` 实现气泡级局部刷新；实现“保头保尾（6 轮 / 4000 字）”上下文滑动裁剪。
- **代理服务（`proxy/aiProxy.py`）**：基于 Python 标准库实现，无第三方依赖；API Key 仅通过服务端环境变量注入；支持线程安全 IP 滑动窗口限流、64KB 请求体限制和请求元数据日志（不记录对话正文）；支持本地知识库检索注入、多源联网搜索失败降级以及 `MOCK=1` 异常注入测试（`#401/#429/#500/#badsse/#timeout/#cut`）。

### 2. T7 星闪（SLE）端侧环境管家（`t7-smart-env-monitor`）
- **三端同构协议（`protocol.md`）**：定义 5 类上下行 MQTT Topic（`telemetry`/`status`/`alarm`/`actuator`/`command`），板端固件（`firmware/`）、PC 仿真器（`simulator/`）与手机 App（`app/`）使用相同 JSON 协议。
- **端侧闭环与迟滞状态机**：WS63E 节点采集温湿度、光照与人体红外数据，经星闪 SLE 上报网关；网关内置带恢复区间的迟滞状态机（30℃ 告警 / 27℃ 恢复）防止执行器抖动，支持连续 3 周期无心跳离线判定、手动/自动模式切换与阈值动态下发。

### 3. 课程表端侧 OCR 智能录入（`timetable-ocr`）
- 接入 HarmonyOS 原生端侧视觉能力 `@kit.CoreVisionKit`（`textRecognition`）实现离线文字识别，通过 `ocrRequestId` 防止连续选图导致的异步结果覆盖；已完成 HarmonyOS 真机实测。
- `CourseParser` 解析引擎支持缺失字段标红人工校正、时间槽冲突检测（合并/覆盖双策略）及周视图/列表双视图切换。

### 4. 智慧病房监测系统（`smart-ward-system`）
- 移动端封装基于 Promise 的 TCP Socket 请求层，通过累积收包与 JSON 解析处理流式数据，以 `finished` 标志避免重复回调，并在页面退出时清理轮询定时器。
- 结合 `Set<number>` 对已告警床号去重，避免重复弹窗；服务端基于 Python Socket + SQLite 持久化用户与健康数据。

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

> **安全说明**：鸿蒙工程中的个人签名配置不会提交到仓库；服务端代理密钥应通过环境变量注入，切勿硬编码或提交到版本库。
