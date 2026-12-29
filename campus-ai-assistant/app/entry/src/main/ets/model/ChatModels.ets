/**
 * model/ChatModels.ets
 * ---------------------------------------------------------------------------
 * 统一数据模型（对应实验手册第六章）。
 *
 * 设计要点：
 * 1. 界面上的「一条气泡」和发给模型的「一条消息」不是同一个东西：
 *    气泡需要 id / 状态 / 耗时，模型只关心 role + content。
 *    所以这里分成 ChatMessage（界面）和 ApiMessage（网络）两套结构。
 * 2. ChatMessage 必须加 @Observed，配合气泡组件的 @ObjectLink，
 *    才能在流式追加文字时只刷新那一个气泡，而不是整页重建。
 * 3. 持久化时存的是普通对象 StoredMessage；读回来必须用 messageFromStored()
 *    重新 new 一遍，否则拿到的只是普通对象，界面不会跟着变（手册 7.10 的坑）。
 */

/** 助手消息的四种状态：生成中 / 完成 / 已停止 / 出错 */
export enum MsgStatus {
  STREAMING = 'streaming',
  DONE = 'done',
  STOPPED = 'stopped',
  ERROR = 'error'
}

/** 发给模型的一条消息（OpenAI 兼容格式） */
export interface ApiMessage {
  role: string; // 'system' | 'user' | 'assistant'
  content: string;
}

/** 请求体 */
export interface ChatRequestBody {
  model: string;
  messages: ApiMessage[];
  stream: boolean;
  /** 是否让代理先联网搜索（老师新增要求） */
  search: boolean;
}

/** 回答的参考来源：本地知识库（kind=kb）或联网搜索（kind=web） */
export class SourceItem {
  title: string = '';
  url: string = '';
  kind: string = 'web';
}

/** SSE 事件里用得到的部分（其余字段忽略） */
export interface SseDelta {
  role?: string;
  content?: string;
}

export interface SseChoice {
  index?: number;
  delta?: SseDelta;
  finish_reason?: string;
}

export interface SseChunk {
  id?: string;
  model?: string;
  choices?: SseChoice[];
  /** 代理在执行联网搜索后，会先发一条只带 sources 的事件 */
  sources?: SourceItem[];
}

/** 服务端错误响应体（用于把 error.message 取出来给用户看） */
export interface ServerErrorBody {
  error?: ServerErrorDetail;
}

export interface ServerErrorDetail {
  message?: string;
  code?: string;
}

/** 界面上的一条消息气泡（会被 @ObjectLink 监听） */
@Observed
export class ChatMessage {
  id: string = '';
  role: string = 'assistant';     // 'user' | 'assistant'
  content: string = '';
  status: MsgStatus = MsgStatus.DONE;
  createdAt: number = 0;
  errorText: string = '';         // 出错时显示在错误卡片上的文字
  model: string = '';             // 本次回答用的模型
  costMs: number = 0;             // 本次回答耗时（毫秒）
  sources: SourceItem[] = [];     // 参考来源（本地知识库 + 联网搜索）
}

/** 持久化用的普通对象（不能直接存 @Observed 实例，存 JSON 更稳） */
export interface StoredMessage {
  id: string;
  role: string;
  content: string;
  status: string;
  createdAt: number;
  errorText: string;
  model: string;
  costMs: number;
  /** 旧版本没有这个字段，读取时要兼容 */
  sources?: SourceItem[];
}

/** 会话列表里展示的元信息 */
export class SessionMeta {
  id: string = '';
  title: string = '';
  createdAt: number = 0;
  updatedAt: number = 0;
  count: number = 0;
}

/** 一个完整会话（存进 Preferences 的 JSON） */
export interface StoredSession {
  id: string;
  title: string;
  createdAt: number;
  updatedAt: number;
  messages: StoredMessage[];
}

/** 从历史页返回聊天页时携带的路由参数（ArkTS 要求明确类型） */
export class RouteParams {
  sessionId: string = '';
  /** 每次点击都不同的时间戳，防止重复读取同一个参数 */
  stamp: number = 0;
}

/** 生成唯一编号：时间戳 + 随机数 */
export function makeId(): string {
  const rand: number = Math.floor(Math.random() * 100000);
  return `${Date.now()}_${rand}`;
}

export function createUserMessage(text: string): ChatMessage {
  const m: ChatMessage = new ChatMessage();
  m.id = makeId();
  m.role = 'user';
  m.content = text;
  m.status = MsgStatus.DONE;
  m.createdAt = Date.now();
  return m;
}

export function createAssistantMessage(model: string): ChatMessage {
  const m: ChatMessage = new ChatMessage();
  m.id = makeId();
  m.role = 'assistant';
  m.content = '';
  m.status = MsgStatus.STREAMING;
  m.createdAt = Date.now();
  m.model = model;
  return m;
}

export function messageToStored(m: ChatMessage): StoredMessage {
  const s: StoredMessage = {
    id: m.id,
    role: m.role,
    content: m.content,
    status: m.status,
    createdAt: m.createdAt,
    errorText: m.errorText,
    model: m.model,
    costMs: m.costMs,
    sources: m.sources
  };
  return s;
}

function statusFromString(value: string): MsgStatus {
  if (value === MsgStatus.STREAMING) {
    return MsgStatus.STREAMING;
  }
  if (value === MsgStatus.STOPPED) {
    return MsgStatus.STOPPED;
  }
  if (value === MsgStatus.ERROR) {
    return MsgStatus.ERROR;
  }
  return MsgStatus.DONE;
}

/**
 * 重新 new 一条消息，保证它仍然是 @Observed 的实例。
 * 若保存时还在生成中，恢复为「已停止」——重启后不可能接着生成。
 */
export function messageFromStored(s: StoredMessage): ChatMessage {
  const m: ChatMessage = new ChatMessage();
  m.id = s.id;
  m.role = s.role;
  m.content = s.content;
  const st: MsgStatus = statusFromString(s.status);
  m.status = st === MsgStatus.STREAMING ? MsgStatus.STOPPED : st;
  m.createdAt = s.createdAt;
  m.errorText = s.errorText;
  m.model = s.model;
  m.costMs = s.costMs;
  // 兼容旧数据：没有 sources 字段时就是空列表
  const saved: SourceItem[] | undefined = s.sources;
  if (saved !== undefined && saved.length > 0) {
    const list: SourceItem[] = [];
    for (const one of saved) {
      const item: SourceItem = new SourceItem();
      item.title = one.title;
      item.url = one.url;
      item.kind = one.kind;
      list.push(item);
    }
    m.sources = list;
  }
  return m;
}

/** 耗时显示：4.8s / 850ms */
export function formatCost(costMs: number): string {
  if (costMs <= 0) {
    return '';
  }
  if (costMs < 1000) {
    return `${costMs}ms`;
  }
  return `${(costMs / 1000).toFixed(1)}s`;
}

function pad2(n: number): string {
  return n < 10 ? `0${n}` : `${n}`;
}

/** 会话时间显示：11月13日 14:05 */
export function formatTime(ms: number): string {
  const d: Date = new Date(ms);
  return `${d.getMonth() + 1}月${d.getDate()}日 ${pad2(d.getHours())}:${pad2(d.getMinutes())}`;
}
