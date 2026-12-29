/**
 * pages/HistoryPage.ets
 * ---------------------------------------------------------------------------
 * 会话历史页（手册 5.3、7.10）。
 *
 *  - 按更新时间倒序列出已保存的会话，标题取第一条提问的前 20 个字；
 *  - 点击某条：router.back() 带上会话 id 回到聊天页，聊天页在 onPageShow 里读取；
 *  - 左滑删除单条；右上角“全部清除”是实验要求的清除入口。
 */
import { common } from '@kit.AbilityKit';
import { promptAction, router } from '@kit.ArkUI';
import { formatTime, RouteParams, SessionMeta } from '../model/ChatModels';
import { ChatStore } from '../storage/ChatStore';

@Entry
@Component
struct HistoryPage {
  @State sessions: SessionMeta[] = [];
  private store: ChatStore = ChatStore.get();

  onPageShow(): void {
    this.reload();
  }

  private async reload(): Promise<void> {
    const ctx: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
    await this.store.init(ctx);
    this.sessions = await this.store.listSessions();
  }

  private openSession(id: string): void {
    const params: RouteParams = new RouteParams();
    params.sessionId = id;
    params.stamp = Date.now();
    router.back({ url: 'pages/Index', params: params });
  }

  private deleteOne(id: string): void {
    this.store.deleteSession(id).then((): void => {
      promptAction.showToast({ message: '已删除', duration: 1500 });
      this.reload();
    }).catch((err: Error): void => {
      promptAction.showToast({ message: '删除失败', duration: 1500 });
    });
  }

  private confirmClearAll(): void {
    if (this.sessions.length === 0) {
      promptAction.showToast({ message: '还没有会话', duration: 1500 });
      return;
    }
    AlertDialog.show({
      title: '清除全部会话',
      message: '清除后不可恢复，确定继续吗？',
      autoCancel: true,
      primaryButton: {
        value: '取消',
        action: (): void => {
        }
      },
      secondaryButton: {
        value: '全部清除',
        fontColor: '#D4380D',
        action: (): void => {
          this.doClearAll();
        }
      }
    });
  }

  private async doClearAll(): Promise<void> {
    await this.store.clearAllSessions();
    promptAction.showToast({ message: '已清除全部会话', duration: 1500 });
    this.reload();
  }

  @Builder
  deleteAction(id: string) {
    Row() {
      Text('删除').fontSize(13).fontColor(Color.White)
    }
    .width(64)
    .height(66)
    .justifyContent(FlexAlign.Center)
    .backgroundColor('#D4380D')
    .borderRadius(12)
    .onClick((): void => {
      this.deleteOne(id);
    })
  }

  @Builder
  sessionItem(s: SessionMeta) {
    Column() {
      Text(s.title.length > 0 ? s.title : '新会话')
        .fontSize(15)
        .fontWeight(FontWeight.Medium)
        .fontColor('#1C1E21')
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')
      Row() {
        Text(formatTime(s.updatedAt)).fontSize(11).fontColor('#9AA0AA')
        Blank()
        Text(`${s.count} 条消息`).fontSize(11).fontColor('#9AA0AA')
      }
      .width('100%')
      .margin({ top: 6 })
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
    .padding(14)
    .backgroundColor('#FFFFFF')
    .borderRadius(12)
  }

  build() {
    Column() {
      Row() {
        Text('←')
          .fontSize(20)
          .fontColor('#1C1E21')
          .padding({ left: 4, right: 10, top: 2, bottom: 2 })
          .onClick((): void => {
            router.back();
          })
        Text('会话历史').fontSize(18).fontWeight(FontWeight.Bold).fontColor('#1C1E21')
        Blank()
        Text('全部清除')
          .fontSize(12)
          .fontColor('#D4380D')
          .padding({ left: 9, right: 9, top: 6, bottom: 6 })
          .borderRadius(14)
          .backgroundColor('#FFF1F0')
          .onClick((): void => {
            this.confirmClearAll();
          })
      }
      .width('100%')
      .padding({ left: 12, right: 12, top: 10, bottom: 10 })
      .backgroundColor('#FFFFFF')

      if (this.sessions.length === 0) {
        Column() {
          Text('还没有保存的会话').fontSize(14).fontColor('#9AA0AA')
          Text('回聊天页问几个问题，就会自动保存到这里').fontSize(11).fontColor('#B0B5BD').margin({ top: 6 })
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else {
        List({ space: 10 }) {
          ForEach(this.sessions, (s: SessionMeta) => {
            ListItem() {
              this.sessionItem(s)
            }
            .swipeAction({
              end: {
                builder: (): void => {
                  this.deleteAction(s.id);
                },
                actionAreaDistance: 64,
                onAction: (): void => {
                  this.deleteOne(s.id);
                }
              }
            })
            .onClick((): void => {
              this.openSession(s.id);
            })
          }, (s: SessionMeta) => s.id)
        }
        .width('100%')
        .layoutWeight(1)
        .padding({ left: 12, right: 12, top: 10 })
        .scrollBar(BarState.Auto)
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#F7F8FA')
  }
}
