/**
 * components/MessageBubble.ets
 * ---------------------------------------------------------------------------
 * 自定义消息气泡（手册 5.1、7.6）。
 *
 * 为什么用 @ObjectLink 而不是 @Prop：
 * 流式输出时变的是「某个对象内部的 content」。@State 数组只能感知 push/删除，
 * 看不到对象内部属性变化，界面会“文字在变但不动”；@Observed + @ObjectLink
 * 能让变化精准落到这一个气泡上，刷新流畅且不影响其它消息。
 *
 * 气泡覆盖的状态：
 *  - 生成中：显示闪烁光标「▍」，内容为空时显示“正在思考…”
 *  - 完成：底部标注“AI生成内容，仅供参考”+ 模型 + 耗时 + 复制
 *  - 已停止：保留已生成文字，并标“已停止”
 *  - 出错：错误卡片（原因 + 下一步 + 错误码 + 重试）
 */
import { ChatMessage, MsgStatus, SourceItem, formatCost } from '../model/ChatModels';

@Component
export struct MessageBubble {
  @ObjectLink message: ChatMessage;
  /** 错误卡片上的“重试”回调 */
  onRetry: () => void = (): void => {};
  /** 复制回答的回调 */
  onCopy: (text: string) => void = (text: string): void => {};
  /** 点击参考来源，用浏览器打开 */
  onOpenLink: (url: string) => void = (url: string): void => {};
  @State cursorVisible: boolean = true;
  private timerId: number = -1;

  aboutToAppear(): void {
    if (this.message.status === MsgStatus.STREAMING) {
      this.timerId = setInterval((): void => {
        if (this.message.status !== MsgStatus.STREAMING) {
          this.cursorVisible = true;
          if (this.timerId >= 0) {
            clearInterval(this.timerId);
            this.timerId = -1;
          }
          return;
        }
        this.cursorVisible = !this.cursorVisible;
      }, 500);
    }
  }

  aboutToDisappear(): void {
    if (this.timerId >= 0) {
      clearInterval(this.timerId);
      this.timerId = -1;
    }
  }

  /** 生成中显示光标；不可见时用空格占位，避免文字左右跳动 */
  private cursorText(): string {
    if (this.message.status === MsgStatus.STREAMING) {
      return this.cursorVisible ? '▍' : ' ';
    }
    return '';
  }

  build() {
    Row() {
      if (this.message.role === 'user') {
        Blank()
        Text(this.message.content)
          .fontSize(15)
          .fontColor(Color.White)
          .lineHeight(22)
          .padding({ left: 14, right: 14, top: 10, bottom: 10 })
          .backgroundColor('#3D7EFF')
          .borderRadius({ topLeft: 16, topRight: 16, bottomLeft: 16, bottomRight: 4 })
          .constraintSize({ maxWidth: '76%' })
          .copyOption(CopyOptions.LocalDevice)
      } else {
        Column() {
          if (this.message.content.length > 0) {
            Column() {
              Text(this.message.content + this.cursorText())
                .fontSize(15)
                .fontColor('#1C1E21')
                .lineHeight(23)
                .copyOption(CopyOptions.LocalDevice)
            }
            .alignItems(HorizontalAlign.Start)
            .padding({ left: 14, right: 14, top: 10, bottom: 10 })
            .backgroundColor('#F2F3F5')
            .borderRadius({ topLeft: 4, topRight: 16, bottomLeft: 16, bottomRight: 16 })
          } else if (this.message.status === MsgStatus.STREAMING) {
            Row() {
              LoadingProgress().width(16).height(16).color('#3D7EFF')
              Text('正在思考…').fontSize(13).fontColor('#8A8F99').margin({ left: 6 })
            }
            .padding({ left: 14, right: 14, top: 10, bottom: 10 })
            .backgroundColor('#F2F3F5')
            .borderRadius(16)
          }

          if (this.message.sources.length > 0) {
            this.sourcesBlock()
          }

          if (this.message.status === MsgStatus.ERROR) {
            this.errorCard()
          }

          if (this.message.status === MsgStatus.DONE || this.message.status === MsgStatus.STOPPED) {
            this.footer()
          }
        }
        .alignItems(HorizontalAlign.Start)
        .constraintSize({ maxWidth: '84%' })
        Blank()
      }
    }
    .width('100%')
    .padding({ left: 12, right: 12 })
  }

  @Builder
  sourcesBlock() {
    Column() {
      Text('参考来源').fontSize(10).fontColor('#9AA0AA').margin({ bottom: 2 })
      ForEach(this.message.sources, (src: SourceItem) => {
        Row() {
          Text(src.kind === 'kb' ? '📚' : '🌐').fontSize(10)
          Text(src.title)
            .fontSize(10)
            .fontColor(src.url.length > 0 ? '#3D7EFF' : '#6B7280')
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .margin({ left: 4 })
            .layoutWeight(1)
        }
        .width('100%')
        .padding({ top: 2, bottom: 2 })
        .onClick((): void => {
          if (src.url.length > 0) {
            this.onOpenLink(src.url);
          }
        })
      }, (src: SourceItem) => `${src.kind}|${src.title}|${src.url}`)
    }
    .alignItems(HorizontalAlign.Start)
    .padding({ left: 2, right: 2, top: 4 })
    .constraintSize({ maxWidth: '84%' })
  }

  @Builder
  footer() {
    Row() {
      Text('AI生成内容，仅供参考').fontSize(10).fontColor('#9AA0AA')
      if (this.message.model.length > 0) {
        Text(` · ${this.message.model}`).fontSize(10).fontColor('#9AA0AA')
      }
      if (this.message.costMs > 0) {
        Text(` · ${formatCost(this.message.costMs)}`).fontSize(10).fontColor('#9AA0AA')
      }
      if (this.message.status === MsgStatus.STOPPED) {
        Text(' · 已停止').fontSize(10).fontColor('#FF8A3D')
      }
      Blank()
      Button('复制')
        .height(22)
        .fontSize(10)
        .padding({ left: 8, right: 8 })
        .backgroundColor('#E8EAED')
        .fontColor('#4E5969')
        .onClick(() => this.onCopy(this.message.content))
    }
    .margin({ top: 4 })
  }

  @Builder
  errorCard() {
    Column() {
      Row() {
        Text('⚠').fontSize(13).fontColor('#D4380D')
        Text(' 请求失败').fontSize(13).fontWeight(FontWeight.Medium).fontColor('#D4380D')
      }

      Text(this.message.errorText)
        .fontSize(12)
        .fontColor('#8C2B22')
        .lineHeight(18)
        .margin({ top: 4 })

      Row() {
        Button('重试')
          .height(28)
          .fontSize(12)
          .padding({ left: 14, right: 14 })
          .backgroundColor('#D4380D')
          .fontColor(Color.White)
          .onClick(() => this.onRetry())
      }
      .margin({ top: 8 })
    }
    .alignItems(HorizontalAlign.Start)
    .padding(10)
    .backgroundColor('#FFF1F0')
    .borderRadius(10)
    .border({ width: 1, color: '#FFD6D6' })
    .margin({ top: 6 })
  }
}
