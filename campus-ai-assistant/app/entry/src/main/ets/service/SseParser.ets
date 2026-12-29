/**
 * service/SseParser.ets
 * ---------------------------------------------------------------------------
 * SSE 流式解析（手册 7.5）。
 *
 * 网络是「按字节包」到达的，一包数据可能在任意位置被切断，所以要处理三件事：
 *  1. 半行：先用缓冲区攒着，见到换行符 \n 才切出一整行；
 *  2. 半个汉字：UTF-8 一个汉字占 3 字节，必须用 TextDecoder 的 {stream:true} 流式解码；
 *  3. 坏片段：非 data: 行（注释、空行）跳过，JSON.parse 用 try/catch 兜底。
 *
 * 每解析出一点新增文字，就通过 onDelta 回调交给页面拼到同一条助手消息上。
 */
import { util } from '@kit.ArkTS';
import { SourceItem, SseChoice, SseChunk, SseDelta } from '../model/ChatModels';

export class SseParser {
  private buffer: string = '';
  private decoder: util.TextDecoder = util.TextDecoder.create('utf-8');
  private receivedChars: number = 0;
  private badLines: number = 0;
  private done: boolean = false;
  private onDelta: (text: string) => void;
  private onSources: ((sources: SourceItem[]) => void) | null;

  constructor(onDelta: (text: string) => void, onSources?: (sources: SourceItem[]) => void) {
    this.onDelta = onDelta;
    this.onSources = onSources !== undefined ? onSources : null;
  }

  /** 收到一块网络数据时调用 */
  feed(data: ArrayBuffer): void {
    if (this.done) {
      return;
    }
    const piece: string = this.decoder.decodeToString(new Uint8Array(data), { stream: true });
    this.buffer += piece;
    let idx: number = this.buffer.indexOf('\n');
    while (idx >= 0) {
      let line: string = this.buffer.substring(0, idx);
      this.buffer = this.buffer.substring(idx + 1);
      if (line.endsWith('\r')) {
        line = line.substring(0, line.length - 1);
      }
      this.handleLine(line);
      if (this.done) {
        this.buffer = '';
        return;
      }
      idx = this.buffer.indexOf('\n');
    }
  }

  /** 流结束时调用：把解码器里残留的半个字符和最后一行没有换行的数据冲出来 */
  finish(): void {
    const tail: string = this.decoder.decodeToString(new Uint8Array(0), { stream: false });
    if (tail.length > 0) {
      this.buffer += tail;
    }
    if (this.buffer.length > 0) {
      const rest: string = this.buffer;
      this.buffer = '';
      this.handleLine(rest);
    }
  }

  private handleLine(line: string): void {
    const trimmed: string = line.trim();
    if (trimmed.length === 0) {
      return; // 事件之间的空行
    }
    if (trimmed.startsWith(':')) {
      return; // SSE 注释行（有些服务端会用来发心跳）
    }
    if (!trimmed.startsWith('data:')) {
      return; // 非 data 行不属于本实验的解析范围
    }
    const payload: string = trimmed.substring(5).trim();
    if (payload.length === 0) {
      return;
    }
    if (payload === '[DONE]') {
      this.done = true;
      return;
    }
    try {
      const chunk: SseChunk = JSON.parse(payload) as SseChunk;

      // 代理先发的一条「只带 sources」的事件：联网搜索的参考来源
      const rawSources: SourceItem[] | undefined = chunk.sources;
      if (rawSources !== undefined && rawSources.length > 0) {
        const list: SourceItem[] = [];
        for (const one of rawSources) {
          const item: SourceItem = new SourceItem();
          item.title = one.title;
          item.url = one.url;
          item.kind = one.kind !== undefined && one.kind.length > 0 ? one.kind : 'web';
          list.push(item);
        }
        if (this.onSources !== null) {
          this.onSources(list);
        }
      }

      const choices: SseChoice[] | undefined = chunk.choices;
      if (choices === undefined || choices.length === 0) {
        return;
      }
      const delta: SseDelta | undefined = choices[0].delta;
      if (delta === undefined) {
        return;
      }
      const content: string | undefined = delta.content;
      if (content !== undefined && content.length > 0) {
        this.receivedChars += content.length;
        this.onDelta(content);
      }
    } catch (e) {
      // 坏片段：记一笔后跳过，不影响后面正常的数据
      this.badLines += 1;
    }
  }

  /** 是否收到了 [DONE] 结束标志 */
  isDone(): boolean {
    return this.done;
  }

  /** 累计收到多少个字符（用于判断“空回答”与“中途断开”） */
  getReceivedChars(): number {
    return this.receivedChars;
  }

  /** 跳过了多少条坏片段（用于测试记录） */
  getBadLines(): number {
    return this.badLines;
  }
}
