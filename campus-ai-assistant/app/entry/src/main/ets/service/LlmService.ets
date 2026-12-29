/**
 * service/LlmService.ets
 * ---------------------------------------------------------------------------
 * 发起流式请求、转发增量、停止生成（手册 7.4、7.7）。
 *
 * 关键点：
 * 1. 用 requestInStream（不是 request）：数据通过 dataReceive 事件一块块到达，
 *    整个响应结束后 Promise 返回 HTTP 状态码；
 * 2. 用请求编号 seq 让“过期回调”作废：每发一次新请求或点一次停止，seq 加 1，
 *    回调里先核对号码，对不上就直接丢弃（否则旧回答的字会混进新回答）；
 * 3. 停止生成三件事：seq++ 作废回调、destroy() 断开连接、由页面把状态改为“已停止”；
 * 4. 结束判定统一在这里做：状态码非 200 / 空回答 / 没有收到 [DONE] 都算失败，
 *    只有正常收到 [DONE] 才算完成。
 */
import { util } from '@kit.ArkTS';
import { BusinessError } from '@kit.BasicServicesKit';
import { http } from '@kit.NetworkKit';
import { ApiMessage, ChatRequestBody, SourceItem } from '../model/ChatModels';
import { AppSettings } from '../common/AppSettings';
import { ChatError, fromNetworkCode, fromStatus, incompleteError } from './ErrorText';
import { SseParser } from './SseParser';

export interface StreamCallbacks {
  /** 收到一段新增文字 */
  onDelta: (text: string) => void;
  /** 正常完成：[DONE] 已收到 */
  onDone: (statusCode: number, costMs: number) => void;
  /** 出错：已带上给用户看的原因、下一步和错误码 */
  onError: (err: ChatError) => void;
  /** 代理联网搜索后返回的参考来源（可选） */
  onSources?: (sources: SourceItem[]) => void;
}

export class LlmService {
  private req: http.HttpRequest | null = null;
  private seq: number = 0;
  private running: boolean = false;

  isRunning(): boolean {
    return this.running;
  }

  /**
   * 发起一次流式请求。
   * @param settings 运行时配置（地址、模式、模型、密钥）
   * @param messages 已经组装好的上下文（system + 历史 + 本次提问）
   * @param callbacks 三个回调，界面怎么变由调用方决定
   */
  start(settings: AppSettings, messages: ApiMessage[], callbacks: StreamCallbacks): void {
    this.seq += 1;
    const mySeq: number = this.seq;
    this.running = true;
    const startedAt: number = Date.now();
    const url: string = settings.requestUrl().trim();

    // 请求头：代理模式不带密钥；只有直连模式才加 Authorization
    const headers: Record<string, string> = {
      'Content-Type': 'application/json',
      'Accept': 'text/event-stream'
    };
    if (settings.isDirect() && settings.apiKey.trim().length > 0) {
      headers['Authorization'] = 'Bearer ' + settings.apiKey.trim();
    }

    const body: ChatRequestBody = {
      model: settings.model,
      messages: messages,
      stream: true,
      // 联网搜索由代理执行；直连模式下没有代理，不带这个自定义字段
      search: settings.webSearch && !settings.isDirect()
    };
    const options: http.HttpRequestOptions = {
      method: http.RequestMethod.POST,
      header: headers,
      extraData: JSON.stringify(body),
      usingCache: false,    // 流式回答不能被缓存
      connectTimeout: 10000, // 连接超时 10 秒
      readTimeout: 45000     // 整个请求最长 45 秒：#timeout 暗号（90 秒不响应）会在这里超时
    };

    const req: http.HttpRequest = http.createHttp();
    this.req = req;

    // 单独留一份原始返回，用来看服务端 4xx/5xx 到底说了什么
    const rawDecoder: util.TextDecoder = util.TextDecoder.create('utf-8');
    let rawBody: string = '';

    const parser: SseParser = new SseParser((text: string): void => {
      if (mySeq !== this.seq) {
        return; // 过期回调，丢弃
      }
      callbacks.onDelta(text);
    }, (sources: SourceItem[]): void => {
      if (mySeq !== this.seq) {
        return;
      }
      const cb = callbacks.onSources;
      if (cb !== undefined) {
        cb(sources);
      }
    });

    req.on('dataReceive', (data: ArrayBuffer): void => {
      if (mySeq !== this.seq) {
        return;
      }
      if (rawBody.length < 2000) {
        rawBody += rawDecoder.decodeToString(new Uint8Array(data));
      }
      parser.feed(data);
    });

    req.on('dataEnd', (): void => {
      if (mySeq !== this.seq) {
        return;
      }
      parser.finish(); // 冲刷残留的半个汉字 / 最后一行
    });

    req.requestInStream(url, options).then((code: number): void => {
      if (mySeq !== this.seq) {
        return;
      }
      parser.finish();
      const costMs: number = Date.now() - startedAt;
      this.running = false;
      this.release();

      // 情况一：服务器报错（401/402/429/500…）
      if (code !== 200) {
        callbacks.onError(fromStatus(code, rawBody));
        return;
      }
      // 情况二：200 但一个字都没收到（#empty）
      if (parser.getReceivedChars() === 0) {
        callbacks.onError(fromStatus(200, rawBody));
        return;
      }
      // 情况三：收到了文字但没有 [DONE]（#cut，连接中途断开）
      if (!parser.isDone()) {
        callbacks.onError(incompleteError());
        return;
      }
      // 情况四：正常完成
      callbacks.onDone(code, costMs);
    }).catch((err: BusinessError): void => {
      if (mySeq !== this.seq) {
        return;
      }
      const costMs: number = Date.now() - startedAt;
      this.running = false;
      this.release();
      callbacks.onError(fromNetworkCode(err.code, err.message));
    });
  }

  /** 停止生成：作废回调 + 断开连接（状态由页面改成“已停止”） */
  stop(): void {
    this.seq += 1;
    this.running = false;
    this.release();
  }

  private release(): void {
    if (this.req !== null) {
      const old: http.HttpRequest = this.req;
      this.req = null;
      try {
        old.off('dataReceive');
        old.off('dataEnd');
        old.destroy();
      } catch (e) {
        // 已经释放过就忽略
      }
    }
  }
}
