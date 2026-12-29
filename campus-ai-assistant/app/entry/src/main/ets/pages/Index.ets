/**
 * pages/Index.ets
 * ---------------------------------------------------------------------------
 * 聊天主页（手册 5.1、7.6、7.7）。
 *
 * 一次提问的完整流程（对应手册 4.3 的“七站”）：
 *   1. 输入与校验：空输入、生成中连点、断网、未配置地址 → 直接拦下
 *   2. 拍历史快照（必须在追加空回答之前！）
 *   3. 追加用户消息，清空输入框
 *   4. 组装上下文（system + 裁剪后的历史 + 本次提问）
 *   5. 追加一条空的助手消息，进入“生成中”
 *   6. 发起流式请求，增量文字拼到同一条助手消息上
 *   7. 收尾：改状态、算耗时、存会话、更新测试信息
 */
import { common, Want } from '@kit.AbilityKit';
import { BusinessError, pasteboard } from '@kit.BasicServicesKit';
import { promptAction, router } from '@kit.ArkUI';
import { connection } from '@kit.NetworkKit';
import { AppSettings, LastStats } from '../common/AppSettings';
import { getQuickQuestions } from '../common/Prompts';
import { KnowledgeBase, KbMatch } from '../common/KnowledgeBase';
import { ChatMessage, MsgStatus, SourceItem, RouteParams, createAssistantMessage, createUserMessage } from '../model/ChatModels';
import { ChatError } from '../service/ErrorText';
import { buildContext, ContextResult } from '../service/ContextBuilder';
import { LlmService, StreamCallbacks } from '../service/LlmService';
import { ChatStore } from '../storage/ChatStore';
import { MessageBubble } from '../components/MessageBubble';

@Entry
@Component
struct Index {
  @State messages: ChatMessage[] = [];
  @State inputText: string = '';
  @State isStreaming: boolean = false;
  @State settings: AppSettings = new AppSettings();
  @State sessionId: string = '';
  @State sessionCreatedAt: number = 0;
  @State notice: string = '';
  @State quickList: string[] = getQuickQuestions();
  @State contextCount: number = 0;
  private scroller: Scroller = new Scroller();
  private llm: LlmService = new LlmService();
  private store: ChatStore = ChatStore.get();
  private deltaTick: number = 0;
  private handledStamp: number = -1;

  aboutToAppear(): void {
    this.resetSession();
    // 加载本地校园知识库（rawfile），失败也不影响聊天
    try {
      const ctx: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
      KnowledgeBase.load(ctx);
    } catch (e) {
      // 忽略：没有知识库就只走联网搜索/模型本身
    }
  }

  onPageShow(): void {
    this.reloadPage();
  }

  onPageHide(): void {
    this.persistSession();
  }

  /** 新建一个空会话（只改内存，不涉及持久化） */
  private resetSession(): void {
    this.sessionId = `${Date.now()}_${Math.floor(Math.random() * 10000)}`;
    this.sessionCreatedAt = Date.now();
    this.messages = [];
    this.inputText = '';
    this.isStreaming = false;
  }

  private async reloadPage(): Promise<void> {
    const ctx: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
    await this.store.init(ctx);
    this.settings = await this.store.loadSettings();
    this.notice = this.settings.isConfigured() ? '' : '还没配置代理地址：点右上角「设置」，填入电脑的局域网 IP';

    // 从历史页返回时，路由参数里带着要打开的会话 id
    try {
      const raw: Object | undefined = router.getParams() as Object | undefined;
      if (raw === undefined || raw === null) {
        return;
      }
      const params: RouteParams = raw as RouteParams;
      if (params.sessionId !== undefined && params.sessionId.length > 0 && params.stamp !== this.handledStamp) {
        this.handledStamp = params.stamp;
        await this.loadSession(params.sessionId);
      }
    } catch (e) {
      // 没有路由参数，忽略
    }
  }

  private async loadSession(id: string): Promise<void> {
    if (this.isStreaming) {
      this.stopStreaming();
    }
    const list: ChatMessage[] = await this.store.loadMessages(id);
    if (list.length === 0) {
      return;
    }
    this.messages = list;
    this.sessionId = id;
    this.sessionCreatedAt = list[0].createdAt;
    this.scrollToBottomSoon();
  }

  // ------------------------------------------------------------ 发送流程
  private send(text: string): void {
    const question: string = text.trim();
    if (question.length === 0) {
      promptAction.showToast({ message: '请先输入问题', duration: 1500 });
      return;
    }
    if (this.isStreaming) {
      return; // 生成中重复点击，直接忽略
    }
    if (!connection.hasDefaultNetSync()) {
      promptAction.showToast({ message: '当前没有网络连接', duration: 2000 });
      return;
    }
    if (!this.settings.isConfigured()) {
      this.notice = '还没配置代理地址：点右上角「设置」，填入电脑的局域网 IP';
      promptAction.showToast({ message: '请先在设置页填写代理地址', duration: 2000 });
      return;
    }

    // 第 2 步：拍历史快照（必须在追加空回答之前，否则上下文里会带上空回答）
    const snapshot: ChatMessage[] = [];
    for (const m of this.messages) {
      snapshot.push(m);
    }

    // 第 3 步：用户消息上屏
    const userMsg: ChatMessage = createUserMessage(question);
    this.messages.push(userMsg);
    this.inputText = '';
    if (this.sessionCreatedAt === 0) {
      this.sessionCreatedAt = Date.now();
    }

    // 第 4 步：组装上下文（先查本地知识库，命中就作为一条 system 消息）
    const kb: KbMatch = KnowledgeBase.match(question);
    const ctxResult: ContextResult = buildContext(snapshot, question, kb.systemText);
    this.contextCount = ctxResult.historyCount;

    // 第 5 步：追加空回答，进入生成中
    const reply: ChatMessage = createAssistantMessage(this.settings.model);
    reply.sources = kb.sources;
    this.messages.push(reply);
    this.isStreaming = true;
    this.deltaTick = 0;
    this.scrollToBottomSoon();

    // 第 6 步：发请求
    this.startStream(ctxResult, reply);
  }

  private startStream(ctxResult: ContextResult, reply: ChatMessage): void {
    const callbacks: StreamCallbacks = {
      onDelta: (text: string): void => {
        reply.content += text;
        this.deltaTick += 1;
        if (this.deltaTick % 4 === 0) {
          this.scrollToBottom();
        }
      },
      onDone: (statusCode: number, costMs: number): void => {
        reply.status = MsgStatus.DONE;
        reply.costMs = costMs;
        reply.model = this.settings.model;
        this.finishRequest(statusCode, costMs);
      },
      onError: (err: ChatError): void => {
        reply.status = MsgStatus.ERROR;
        reply.costMs = Date.now() - reply.createdAt;
        reply.errorText = `${err.message}\n${err.hint}\n错误码 ${err.code}`;
        this.finishRequest(err.code, reply.costMs);
      },
      onSources: (sources: SourceItem[]): void => {
        // 代理联网搜索完成后先推送来源，再推送回答文字
        reply.sources = reply.sources.concat(sources);
      }
    };
    this.llm.start(this.settings, ctxResult.messages, callbacks);
  }

  /** 收尾：界面状态、耗时、持久化、测试信息 */
  private finishRequest(statusCode: number, costMs: number): void {
    this.isStreaming = false;
    const stats: LastStats = new LastStats();
    stats.statusCode = statusCode;
    stats.costMs = costMs;
    stats.contextCount = this.contextCount;
    stats.at = Date.now();
    this.store.saveLastStats(stats);
    this.persistSession();
    this.scrollToBottomSoon();
  }

  private persistSession(): void {
    if (!this.settings.saveHistory) {
      return;
    }
    if (this.messages.length === 0) {
      return;
    }
    let title: string = '新会话';
    for (const m of this.messages) {
      if (m.role === 'user' && m.content.trim().length > 0) {
        title = m.content.trim().substring(0, 20);
        break;
      }
    }
    this.store.saveSession(this.sessionId, title, this.sessionCreatedAt, this.messages);
  }

  // ------------------------------------------------------------ 停止/重生成
  private stopStreaming(): void {
    if (!this.isStreaming) {
      return;
    }
    // 停止生成三件事：作废回调、断开连接、把状态改成已停止（文字保留）
    this.llm.stop();
    for (let i = this.messages.length - 1; i >= 0; i--) {
      const m: ChatMessage = this.messages[i];
      if (m.status === MsgStatus.STREAMING) {
        m.status = MsgStatus.STOPPED;
        m.costMs = Date.now() - m.createdAt;
        break;
      }
    }
    this.isStreaming = false;
    this.persistSession();
  }

  private canRegenerate(): boolean {
    if (this.isStreaming || this.messages.length === 0) {
      return false;
    }
    const last: ChatMessage = this.messages[this.messages.length - 1];
    return last.role === 'assistant';
  }

  private regenerate(): void {
    if (this.isStreaming) {
      return;
    }
    let lastUserIdx: number = -1;
    for (let i = this.messages.length - 1; i >= 0; i--) {
      if (this.messages[i].role === 'user') {
        lastUserIdx = i;
        break;
      }
    }
    if (lastUserIdx < 0) {
      return;
    }
    if (!this.settings.isConfigured()) {
      this.notice = '还没配置代理地址：点右上角「设置」，填入电脑的局域网 IP';
      promptAction.showToast({ message: '请先在设置页填写代理地址', duration: 2000 });
      return;
    }
    const question: string = this.messages[lastUserIdx].content;
    const snapshot: ChatMessage[] = [];
    for (let i = 0; i < lastUserIdx; i++) {
      snapshot.push(this.messages[i]);
    }
    // 删掉这条提问之后的所有回答（含错误卡片），再重新生成
    this.messages.splice(lastUserIdx + 1, this.messages.length - lastUserIdx - 1);
    const kb: KbMatch = KnowledgeBase.match(question);
    const ctxResult: ContextResult = buildContext(snapshot, question, kb.systemText);
    this.contextCount = ctxResult.historyCount;
    const reply: ChatMessage = createAssistantMessage(this.settings.model);
    reply.sources = kb.sources;
    this.messages.push(reply);
    this.isStreaming = true;
    this.deltaTick = 0;
    this.scrollToBottomSoon();
    this.startStream(ctxResult, reply);
  }

  private retryMessage(item: ChatMessage): void {
    if (item.role === 'assistant') {
      this.regenerate();
    }
  }

  // ------------------------------------------------------------ 会话操作
  private newChat(): void {
    if (this.isStreaming) {
      this.stopStreaming();
    }
    this.persistSession();
    this.resetSession();
  }

  private confirmClearChat(): void {
    AlertDialog.show({
      title: '清空当前会话',
      message: '界面上的聊天记录会被清空（会话编号不变），确定继续吗？',
      autoCancel: true,
      primaryButton: {
        value: '取消',
        action: (): void => {
        }
      },
      secondaryButton: {
        value: '清空',
        fontColor: '#D4380D',
        action: (): void => {
          this.doClearChat();
        }
      }
    });
  }

  private doClearChat(): void {
    if (this.isStreaming) {
      this.stopStreaming();
    }
    this.store.deleteSession(this.sessionId);
    this.messages = [];
    this.inputText = '';
  }

  // ------------------------------------------------------------ 工具方法
  private canSend(): boolean {
    return this.inputText.trim().length > 0 && !this.isStreaming;
  }

  private goSettings(): void {
    router.pushUrl({ url: 'pages/SettingsPage' });
  }

  private goHistory(): void {
    router.pushUrl({ url: 'pages/HistoryPage' });
  }

  private copyReply(text: string): void {
    if (text.length === 0) {
      return;
    }
    const data: pasteboard.PasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text);
    pasteboard.getSystemPasteboard().setData(data).then((): void => {
      promptAction.showToast({ message: '已复制', duration: 1500 });
    }).catch((err: BusinessError): void => {
      promptAction.showToast({ message: '复制失败', duration: 1500 });
    });
  }

  /** 点击参考来源：用系统浏览器打开网页 */
  private openLink(url: string): void {
    if (url.length === 0) {
      return;
    }
    const ctx: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
    const want: Want = {
      action: 'ohos.want.action.viewData',
      uri: url
    };
    ctx.startAbility(want).catch((err: BusinessError): void => {
      promptAction.showToast({ message: '没有可打开该链接的应用', duration: 2000 });
    });
  }

  private scrollToBottom(): void {
    try {
      this.scroller.scrollEdge(Edge.Bottom);
    } catch (e) {
      // 列表还没渲染时忽略
    }
  }

  private scrollToBottomSoon(): void {
    setTimeout((): void => {
      this.scrollToBottom();
    }, 60);
  }

  // ------------------------------------------------------------ 界面
  @Builder
  topBar() {
    Row() {
      Column() {
        Text('校园AI助手')
          .fontSize(18)
          .fontWeight(FontWeight.Bold)
          .fontColor('#1C1E21')
        Text('深圳技术大学')
          .fontSize(10)
          .fontColor('#9AA0AA')
      }
      .alignItems(HorizontalAlign.Start)
      .margin({ right: 8 })

      Blank()

      Text('历史')
        .fontSize(12)
        .fontColor('#4E5969')
        .padding({ left: 9, right: 9, top: 6, bottom: 6 })
        .borderRadius(14)
        .backgroundColor('#EEF1F6')
        .onClick(() => this.goHistory())
      Text('设置')
        .fontSize(12)
        .fontColor('#4E5969')
        .padding({ left: 9, right: 9, top: 6, bottom: 6 })
        .borderRadius(14)
        .backgroundColor('#EEF1F6')
        .margin({ left: 6 })
        .onClick(() => this.goSettings())
      Text('新建')
        .fontSize(12)
        .fontColor('#4E5969')
        .padding({ left: 9, right: 9, top: 6, bottom: 6 })
        .borderRadius(14)
        .backgroundColor('#EEF1F6')
        .margin({ left: 6 })
        .onClick(() => this.newChat())
      Text('清空')
        .fontSize(12)
        .fontColor('#4E5969')
        .padding({ left: 9, right: 9, top: 6, bottom: 6 })
        .borderRadius(14)
        .backgroundColor('#EEF1F6')
        .margin({ left: 6 })
        .onClick(() => this.confirmClearChat())
    }
    .width('100%')
    .padding({ left: 16, right: 12, top: 10, bottom: 10 })
    .backgroundColor('#FFFFFF')
  }

  @Builder
  noticeBar() {
    Row() {
      Text('⚠').fontSize(11).fontColor('#B26A00')
      Text(this.notice)
        .fontSize(11)
        .fontColor('#8A5A00')
        .layoutWeight(1)
        .margin({ left: 4 })
      Text('去设置')
        .fontSize(11)
        .fontColor('#B26A00')
        .fontWeight(FontWeight.Medium)
        .onClick(() => this.goSettings())
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 6, bottom: 6 })
    .backgroundColor('#FFF7E6')
  }

  @Builder
  welcome() {
    Column() {
      Text('👋').fontSize(40).margin({ bottom: 12 })
      Text('你好，我是校园AI助手')
        .fontSize(18)
        .fontWeight(FontWeight.Bold)
        .fontColor('#1C1E21')
      Text('可以问我校历、办事流程、学习方法…\n拿不准的信息，请以学校官网为准。')
        .fontSize(13)
        .fontColor('#6B7280')
        .textAlign(TextAlign.Center)
        .lineHeight(20)
        .margin({ top: 8 })

      Column() {
        ForEach(this.quickList, (q: string) => {
          Text(q)
            .fontSize(13)
            .fontColor('#3D7EFF')
            .padding({ left: 14, right: 14, top: 10, bottom: 10 })
            .backgroundColor('#FFFFFF')
            .borderRadius(18)
            .border({ width: 1, color: '#D6E4FF' })
            .margin({ top: 8 })
            .onClick(() => this.send(q))
        }, (q: string) => q)
      }
      .width('100%')
      .alignItems(HorizontalAlign.Center)
      .margin({ top: 16 })

      Text('AI生成内容仅供参考，重要信息请以学校官方通知为准')
        .fontSize(10)
        .fontColor('#9AA0AA')
        .textAlign(TextAlign.Center)
        .margin({ top: 20 })
    }
    .width('100%')
    .layoutWeight(1)
    .justifyContent(FlexAlign.Center)
    .padding(24)
  }

  @Builder
  messageList() {
    List({ space: 12, scroller: this.scroller }) {
      ForEach(this.messages, (item: ChatMessage) => {
        ListItem() {
          MessageBubble({
            message: item,
            onRetry: (): void => {
              this.retryMessage(item);
            },
            onCopy: (text: string): void => {
              this.copyReply(text);
            },
            onOpenLink: (url: string): void => {
              this.openLink(url);
            }
          })
        }
      }, (item: ChatMessage) => item.id)
    }
    .width('100%')
    .layoutWeight(1)
    .padding({ top: 8, bottom: 8 })
    .scrollBar(BarState.Auto)
    .edgeEffect(EdgeEffect.Spring)
  }

  @Builder
  regenBar() {
    Row() {
      Blank()
      Button('↻ 重新生成')
        .height(30)
        .fontSize(12)
        .fontColor('#3D7EFF')
        .backgroundColor('#EEF4FF')
        .borderRadius(15)
        .onClick(() => this.regenerate())
      Blank()
    }
    .width('100%')
    .padding({ top: 4, bottom: 4 })
  }

  @Builder
  inputBar() {
    Column() {
      Row() {
        TextInput({ text: $$this.inputText, placeholder: this.isStreaming ? '正在生成回答…' : '输入你的问题，最多 500 字' })
          .layoutWeight(1)
          .height(44)
          .maxLength(500)
          .enabled(!this.isStreaming)
          .backgroundColor('#FFFFFF')
          .borderRadius(22)
          .padding({ left: 16, right: 16 })
          .fontSize(14)
          .onSubmit((enterKey: EnterKeyType): void => {
            if (this.canSend()) {
              this.send(this.inputText);
            }
          })
        Button(this.isStreaming ? '停止' : '发送')
          .height(44)
          .width(72)
          .margin({ left: 8 })
          .borderRadius(22)
          .fontSize(14)
          .fontColor(Color.White)
          .backgroundColor(this.isStreaming ? '#FF8A3D' : (this.canSend() ? '#3D7EFF' : '#C9CDD4'))
          .enabled(this.isStreaming || this.canSend())
          .onClick((): void => {
            if (this.isStreaming) {
              this.stopStreaming();
            } else {
              this.send(this.inputText);
            }
          })
      }
      .width('100%')

      Row() {
        Text('AI生成内容仅供参考，重要信息请以学校官方通知为准')
          .fontSize(10)
          .fontColor('#9AA0AA')
          .layoutWeight(1)
        Text(`${this.inputText.length}/500`)
          .fontSize(10)
          .fontColor('#9AA0AA')
      }
      .width('100%')
      .margin({ top: 6 })
    }
    .padding({ left: 12, right: 12, top: 10, bottom: 10 })
  }

  build() {
    Column() {
      this.topBar()
      if (this.notice.length > 0) {
        this.noticeBar()
      }
      if (this.messages.length === 0) {
        this.welcome()
      } else {
        this.messageList()
      }
      if (this.canRegenerate()) {
        this.regenBar()
      }
      this.inputBar()
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#F7F8FA')
  }
}
