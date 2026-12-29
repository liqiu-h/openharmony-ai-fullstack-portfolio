/**
 * common/KnowledgeBase.ets
 * ---------------------------------------------------------------------------
 * 本地校园知识库（老师新增要求之一）。
 *
 * 思路和手册 7.2 的「动态注入信息 / 校园知识卡片」一致：
 * 把学校官网公开的校历、图书馆、办事流程等资料放在 rawfile 里，
 * 提问命中关键词时，把相关条目作为一条 system 消息拼进上下文，
 * 让模型“照着资料说”，而不是凭空编造。
 *
 * 特点：
 * - 完全在本机，不需要联网、不需要密钥；
 * - 资料里明确写了“以官网为准”，回答里也会带上来源；
 * - 命中的资料会作为「参考来源（📚）」显示在气泡下方。
 */
import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { SourceItem } from '../model/ChatModels';

/** 知识库条目（与 campus_knowledge.json 的字段一一对应） */
interface KbEntry {
  id: string;
  title: string;
  keywords: string[];
  content: string;
  source: string;
  updated: string;
  /** 官方页面地址，有的话在气泡下方可以点击打开 */
  url?: string;
}

class ScoredEntry {
  entry: KbEntry | null = null;
  score: number = 0;
}

/** 一次匹配的结果：要拼进上下文的文字 + 要显示在气泡下方的来源 */
export class KbMatch {
  systemText: string = '';
  sources: SourceItem[] = [];
  hitCount: number = 0;
}

export class KnowledgeBase {
  private static entries: KbEntry[] = [];
  private static loaded: boolean = false;

  /** 在页面启动时调用一次（重复调用无副作用） */
  static load(context: common.UIAbilityContext): void {
    if (KnowledgeBase.loaded) {
      return;
    }
    try {
      const bytes: Uint8Array = context.resourceManager.getRawFileContentSync('campus_knowledge.json');
      const text: string = util.TextDecoder.create('utf-8').decodeToString(bytes);
      const parsed: KbEntry[] = JSON.parse(text) as KbEntry[];
      KnowledgeBase.entries = parsed;
      KnowledgeBase.loaded = parsed.length > 0;
    } catch (e) {
      KnowledgeBase.entries = [];
      KnowledgeBase.loaded = false;
    }
  }

  static isLoaded(): boolean {
    return KnowledgeBase.loaded;
  }

  /** 按关键词命中数量打分，取前 2 条 */
  static match(question: string): KbMatch {
    const result: KbMatch = new KbMatch();
    if (!KnowledgeBase.loaded) {
      return result;
    }
    const q: string = question.toLowerCase();
    const scored: ScoredEntry[] = [];
    for (const e of KnowledgeBase.entries) {
      let score: number = 0;
      for (const k of e.keywords) {
        const key: string = k.toLowerCase().trim();
        if (key.length > 0 && q.indexOf(key) >= 0) {
          score += key.length >= 2 ? 2 : 1;
        }
      }
      if (score > 0) {
        const se: ScoredEntry = new ScoredEntry();
        se.entry = e;
        se.score = score;
        scored.push(se);
      }
    }
    if (scored.length === 0) {
      return result;
    }
    scored.sort((a: ScoredEntry, b: ScoredEntry): number => b.score - a.score);
    const top: ScoredEntry[] = scored.slice(0, 2);

    const lines: string[] = [
      '【校园知识库（本机）】以下为学校官网资料（截至更新时间）；若与联网搜索结果或你的记忆冲突，以本知识库为准；若与官网最新通知冲突，以官网为准：'
    ];
    let idx: number = 0;
    for (const se of top) {
      const e: KbEntry | null = se.entry;
      if (e === null) {
        continue;
      }
      idx += 1;
      lines.push(`[${idx}] ${e.title}（来源：${e.source}，更新：${e.updated}）\n${e.content}`);
      const src: SourceItem = new SourceItem();
      src.title = e.title;
      const link: string | undefined = e.url;
      src.url = link !== undefined ? link : '';
      src.kind = 'kb';
      result.sources.push(src);
    }
    lines.push('回答要求：结合以上资料回答，引用时标注 [序号]；资料没有覆盖的内容要说明“未查到”，并提示以学校官网为准。');
    result.systemText = lines.join('\n');
    result.hitCount = idx;
    return result;
  }
}
