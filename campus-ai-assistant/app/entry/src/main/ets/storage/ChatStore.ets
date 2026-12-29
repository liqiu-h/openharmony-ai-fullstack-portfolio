/**
 * storage/ChatStore.ets
 * ---------------------------------------------------------------------------
 * 会话与设置的持久化（手册 7.10），基于 Preferences。
 *
 * 几个容易踩的坑：
 * 1. put() 之后必须 flush()，否则不一定真正落盘；
 * 2. JSON.parse 出来的是普通对象，不是 @Observed 的 ChatMessage 实例，
 *    直接显示会导致流式刷新失效——必须用 messageFromStored() 重新 new 一遍；
 * 3. 保存时还在“生成中”的消息，读回来要恢复成“已停止”；
 * 4. 最多保存 20 个会话，最新的排最前面。
 */
import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import {
  AppSettings,
  LastStats,
  settingsFromStored,
  settingsToStored,
  StoredSettings,
  StoredStats
} from '../common/AppSettings';
import {
  ChatMessage,
  messageFromStored,
  messageToStored,
  SessionMeta,
  StoredMessage,
  StoredSession
} from '../model/ChatModels';

const PREF_NAME: string = 'campus_ai_store';
const KEY_SESSIONS: string = 'sessions';
const KEY_SETTINGS: string = 'settings';
const KEY_STATS: string = 'last_stats';
const MAX_SESSIONS: number = 20;

export class ChatStore {
  private static shared: ChatStore | null = null;
  private pref: preferences.Preferences | null = null;

  static get(): ChatStore {
    if (ChatStore.shared === null) {
      ChatStore.shared = new ChatStore();
    }
    return ChatStore.shared;
  }

  /** 每个页面在 onPageShow / aboutToAppear 里调用一次即可（重复调用无副作用） */
  async init(context: common.UIAbilityContext): Promise<void> {
    if (this.pref !== null) {
      return;
    }
    const options: preferences.Options = { name: PREF_NAME };
    this.pref = await preferences.getPreferences(context, options);
  }

  // ---------------------------------------------------------------- 会话
  private async readSessions(): Promise<StoredSession[]> {
    if (this.pref === null) {
      return [];
    }
    const raw = await this.pref.get(KEY_SESSIONS, '[]');
    const text: string = raw as string;
    if (text.length === 0) {
      return [];
    }
    try {
      const list: StoredSession[] = JSON.parse(text) as StoredSession[];
      return list;
    } catch (e) {
      return [];
    }
  }

  /** 历史页用的会话列表（元信息，不含消息正文） */
  async listSessions(): Promise<SessionMeta[]> {
    const all: StoredSession[] = await this.readSessions();
    const out: SessionMeta[] = [];
    for (const s of all) {
      const meta: SessionMeta = new SessionMeta();
      meta.id = s.id;
      meta.title = s.title;
      meta.createdAt = s.createdAt;
      meta.updatedAt = s.updatedAt;
      meta.count = s.messages.length;
      out.push(meta);
    }
    out.sort((a: SessionMeta, b: SessionMeta): number => b.updatedAt - a.updatedAt);
    return out;
  }

  /** 读取某个会话的消息；没有则返回空数组 */
  async loadMessages(id: string): Promise<ChatMessage[]> {
    const all: StoredSession[] = await this.readSessions();
    for (const s of all) {
      if (s.id === id) {
        const list: ChatMessage[] = [];
        for (const sm of s.messages) {
          list.push(messageFromStored(sm));
        }
        return list;
      }
    }
    return [];
  }

  /** 保存/更新一个会话（没有消息就当作删除） */
  async saveSession(id: string, title: string, createdAt: number, messages: ChatMessage[]): Promise<void> {
    if (this.pref === null) {
      return;
    }
    if (messages.length === 0) {
      await this.deleteSession(id);
      return;
    }
    const stored: StoredSession = {
      id: id,
      title: title,
      createdAt: createdAt,
      updatedAt: Date.now(),
      messages: messages.map((m: ChatMessage): StoredMessage => messageToStored(m))
    };
    const all: StoredSession[] = await this.readSessions();
    const next: StoredSession[] = [];
    let replaced: boolean = false;
    for (const s of all) {
      if (s.id === id) {
        next.push(stored);
        replaced = true;
      } else {
        next.push(s);
      }
    }
    if (!replaced) {
      next.push(stored);
    }
    next.sort((a: StoredSession, b: StoredSession): number => b.updatedAt - a.updatedAt);
    const trimmed: StoredSession[] = next.length > MAX_SESSIONS ? next.slice(0, MAX_SESSIONS) : next;
    await this.pref.put(KEY_SESSIONS, JSON.stringify(trimmed));
    await this.pref.flush();
  }

  async deleteSession(id: string): Promise<void> {
    if (this.pref === null) {
      return;
    }
    const all: StoredSession[] = await this.readSessions();
    const next: StoredSession[] = [];
    for (const s of all) {
      if (s.id !== id) {
        next.push(s);
      }
    }
    await this.pref.put(KEY_SESSIONS, JSON.stringify(next));
    await this.pref.flush();
  }

  /** 清除全部聊天记录（设置页的清除入口 / 历史页的“全部清除”） */
  async clearAllSessions(): Promise<void> {
    if (this.pref === null) {
      return;
    }
    await this.pref.put(KEY_SESSIONS, '[]');
    await this.pref.flush();
  }

  // ---------------------------------------------------------------- 设置
  async loadSettings(): Promise<AppSettings> {
    if (this.pref === null) {
      return new AppSettings();
    }
    const raw = await this.pref.get(KEY_SETTINGS, '');
    const text: string = raw as string;
    if (text.length === 0) {
      return new AppSettings();
    }
    try {
      const stored: StoredSettings = JSON.parse(text) as StoredSettings;
      return settingsFromStored(stored);
    } catch (e) {
      return new AppSettings();
    }
  }

  async saveSettings(s: AppSettings): Promise<void> {
    if (this.pref === null) {
      return;
    }
    await this.pref.put(KEY_SETTINGS, JSON.stringify(settingsToStored(s)));
    await this.pref.flush();
  }

  // ------------------------------------------------ 上一次请求的测试信息
  async saveLastStats(stats: LastStats): Promise<void> {
    if (this.pref === null) {
      return;
    }
    const stored: StoredStats = {
      statusCode: stats.statusCode,
      costMs: stats.costMs,
      contextCount: stats.contextCount,
      at: stats.at
    };
    await this.pref.put(KEY_STATS, JSON.stringify(stored));
    await this.pref.flush();
  }

  async loadLastStats(): Promise<LastStats> {
    const out: LastStats = new LastStats();
    if (this.pref === null) {
      return out;
    }
    const raw = await this.pref.get(KEY_STATS, '');
    const text: string = raw as string;
    if (text.length === 0) {
      return out;
    }
    try {
      const stored: StoredStats = JSON.parse(text) as StoredStats;
      out.statusCode = stored.statusCode;
      out.costMs = stored.costMs;
      out.contextCount = stored.contextCount;
      out.at = stored.at;
    } catch (e) {
      return out;
    }
    return out;
  }
}
