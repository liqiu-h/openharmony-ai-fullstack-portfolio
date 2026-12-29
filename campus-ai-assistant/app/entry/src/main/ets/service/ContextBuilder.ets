/**
 * service/ContextBuilder.ets
 * ---------------------------------------------------------------------------
 * 组装上下文并裁剪（手册 7.2、7.8）。
 *
 * 为什么需要它：
 *  - 模型没有记忆，每一轮都要把历史重新发过去，所以历史越长越贵、越慢；
 *  - 模型有上下文窗口上限，超了会直接报错；
 *  - 早期无关话题还会干扰当前回答。
 *
 * 裁剪策略（手册图 7-9）：保头（system 提示）、保尾（最近对话），
 * 丢掉超出预算的旧对话。这个函数只“挑选并复制”，绝不修改界面上的消息，
 * 符合「不得静默篡改用户原意」的要求。
 */
import { ApiMessage, ChatMessage, MsgStatus } from '../model/ChatModels';
import { buildSystemPrompt } from '../common/Prompts';

/** 最多带最近 6 轮对话（12 条消息） */
export const MAX_HISTORY_MESSAGES: number = 12;
/** 历史总字数预算 */
export const MAX_HISTORY_CHARS: number = 4000;

export class ContextResult {
  /** 最终发给模型的完整 messages（system + 历史 + 本次提问） */
  messages: ApiMessage[] = [];
  /** 实际带上的历史条数（不含 system 和本次提问），用于设置页展示 */
  historyCount: number = 0;
  /** 因预算被丢掉的历史条数 */
  droppedCount: number = 0;
}

export function buildContext(history: ChatMessage[], question: string, kbText: string): ContextResult {
  // 1. 只保留能发给模型的历史：用户/助手的正常消息，跳过出错与空白
  const usable: ChatMessage[] = [];
  for (const m of history) {
    if (m.role !== 'user' && m.role !== 'assistant') {
      continue;
    }
    if (m.status === MsgStatus.ERROR) {
      continue;
    }
    if (m.content.trim().length === 0) {
      continue;
    }
    usable.push(m);
  }

  // 2. 从最近一条往前挑，直到条数或字数超预算
  const picked: ChatMessage[] = [];
  let chars: number = question.length;
  for (let i = usable.length - 1; i >= 0; i--) {
    const m: ChatMessage = usable[i];
    if (picked.length >= MAX_HISTORY_MESSAGES) {
      break;
    }
    if (chars + m.content.length > MAX_HISTORY_CHARS) {
      break;
    }
    picked.unshift(m);
    chars += m.content.length;
  }

  // 3. 保证上下文以 user 开头（以 assistant 开头模型会“接不上话”）
  while (picked.length > 0 && picked[0].role === 'assistant') {
    picked.shift();
  }

  // 4. 拼成最终数组：system 在最前，本地知识库其次，本次提问在最后
  const result: ContextResult = new ContextResult();
  const system: ApiMessage = { role: 'system', content: buildSystemPrompt() };
  result.messages.push(system);
  if (kbText.length > 0) {
    const kb: ApiMessage = { role: 'system', content: kbText };
    result.messages.push(kb);
  }
  for (const m of picked) {
    const api: ApiMessage = { role: m.role, content: m.content };
    result.messages.push(api);
  }
  const current: ApiMessage = { role: 'user', content: question };
  result.messages.push(current);

  result.historyCount = picked.length;
  result.droppedCount = usable.length - picked.length;
  return result;
}
