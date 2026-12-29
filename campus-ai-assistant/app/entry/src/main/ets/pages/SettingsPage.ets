/**
 * pages/SettingsPage.ets
 * ---------------------------------------------------------------------------
 * 设置页（手册 5.3、7.10）。
 *
 *  - 接入模式：代理（推荐）/ 直连；
 *  - 代理地址、平台地址、模型名称都放在运行时配置里，改完保存即可，无需重新编译；
 *  - API Key 只在直连模式可填，输入框用 Password 类型打码，保存进应用沙箱；
 *  - “保存聊天记录”开关 + “清除全部聊天记录”入口（隐私要求）；
 *  - 底部显示上一次请求的状态码、耗时、上下文条数，方便写测试记录。
 */
import { common } from '@kit.AbilityKit';
import { promptAction, router } from '@kit.ArkUI';
import { AppSettings, LastStats } from '../common/AppSettings';
import { formatTime } from '../model/ChatModels';
import { ChatStore } from '../storage/ChatStore';

@Entry
@Component
struct SettingsPage {
  @State proxyMode: boolean = true;
  @State proxyUrl: string = '';
  @State directUrl: string = '';
  @State modelName: string = 'mock-model';
  @State apiKey: string = '';
  @State saveHistory: boolean = true;
  @State webSearch: boolean = true;
  @State statsText: string = '还没有请求记录';
  private store: ChatStore = ChatStore.get();

  onPageShow(): void {
    this.reload();
  }

  private async reload(): Promise<void> {
    const ctx: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
    await this.store.init(ctx);
    const s: AppSettings = await this.store.loadSettings();
    this.proxyMode = !s.isDirect();
    this.proxyUrl = s.proxyUrl;
    this.directUrl = s.directUrl;
    this.modelName = s.model;
    this.apiKey = s.apiKey;
    this.saveHistory = s.saveHistory;
    this.webSearch = s.webSearch;

    const stats: LastStats = await this.store.loadLastStats();
    if (stats.statusCode === 0) {
      this.statsText = '还没有请求记录';
    } else {
      this.statsText = `上次请求：HTTP ${stats.statusCode} · ${stats.costMs}ms · 上下文 ${stats.contextCount} 条 · ${formatTime(stats.at)}`;
    }
  }

  private async save(): Promise<void> {
    const url: string = this.proxyMode ? this.proxyUrl.trim() : this.directUrl.trim();
    if (url.length === 0) {
      promptAction.showToast({ message: this.proxyMode ? '请填写代理地址' : '请填写平台地址', duration: 2000 });
      return;
    }
    if (!url.startsWith('http')) {
      promptAction.showToast({ message: '地址应以 http:// 或 https:// 开头', duration: 2000 });
      return;
    }
    if (!this.proxyMode && this.apiKey.trim().length === 0) {
      promptAction.showToast({ message: '直连模式需要填写 API Key', duration: 2000 });
      return;
    }

    const s: AppSettings = new AppSettings();
    s.mode = this.proxyMode ? 'proxy' : 'direct';
    s.proxyUrl = this.proxyUrl.trim();
    s.directUrl = this.directUrl.trim();
    s.model = this.modelName.trim().length > 0 ? this.modelName.trim() : 'mock-model';
    // 代理模式下不保存密钥：密钥只放在电脑的环境变量里
    s.apiKey = this.proxyMode ? '' : this.apiKey.trim();
    s.saveHistory = this.saveHistory;
    s.webSearch = this.webSearch;

    await this.store.saveSettings(s);
    promptAction.showToast({ message: '已保存，返回聊天页即可生效', duration: 1800 });
    router.back();
  }

  private confirmClearHistory(): void {
    AlertDialog.show({
      title: '清除全部聊天记录',
      message: '本机保存的所有会话都会被删除，且不可恢复。确定继续吗？',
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
          this.doClearHistory();
        }
      }
    });
  }

  private async doClearHistory(): Promise<void> {
    await this.store.clearAllSessions();
    promptAction.showToast({ message: '已清除全部聊天记录', duration: 1800 });
  }

  @Builder
  sectionTitle(text: string) {
    Text(text)
      .fontSize(12)
      .fontColor('#8A8F99')
      .width('100%')
      .margin({ top: 18, bottom: 6 })
  }

  @Builder
  modeButton(label: string, isProxy: boolean) {
    Text(label)
      .fontSize(13)
      .fontColor(this.proxyMode === isProxy ? Color.White : '#4E5969')
      .backgroundColor(this.proxyMode === isProxy ? '#3D7EFF' : '#EEF1F6')
      .padding({ left: 16, right: 16, top: 9, bottom: 9 })
      .borderRadius(18)
      .margin({ right: 10 })
      .onClick((): void => {
        this.proxyMode = isProxy;
      })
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
        Text('设置').fontSize(18).fontWeight(FontWeight.Bold).fontColor('#1C1E21')
        Blank()
      }
      .width('100%')
      .padding({ left: 12, right: 12, top: 10, bottom: 10 })
      .backgroundColor('#FFFFFF')

      Scroll() {
        Column() {
          this.sectionTitle('接入模式')
          Row() {
            this.modeButton('代理模式', true)
            this.modeButton('直连模式', false)
          }
          .width('100%')

          Text(this.proxyMode
            ? '代理模式（推荐）：密钥只放在电脑的环境变量里，App 中不含任何密钥。'
            : '直连模式：App 直接请求平台并在请求头带密钥，密钥保存在本机沙箱，仅限个人调试，不可分发。')
            .fontSize(11)
            .fontColor('#8A8F99')
            .lineHeight(17)
            .margin({ top: 8 })

          if (this.proxyMode) {
            this.sectionTitle('代理地址')
            TextInput({ text: $$this.proxyUrl, placeholder: 'http://电脑IP:8787/v1/chat/completions' })
              .width('100%')
              .height(44)
              .fontSize(13)
              .backgroundColor('#FFFFFF')
              .borderRadius(10)
            Text('提示：模拟器/真机不能填 127.0.0.1（那指的是设备自己），要填电脑的局域网 IP。')
              .fontSize(11)
              .fontColor('#8A8F99')
              .lineHeight(17)
              .margin({ top: 6 })
          } else {
            this.sectionTitle('平台地址')
            TextInput({ text: $$this.directUrl, placeholder: 'https://api.deepseek.com/chat/completions' })
              .width('100%')
              .height(44)
              .fontSize(13)
              .backgroundColor('#FFFFFF')
              .borderRadius(10)

            this.sectionTitle('API Key（仅直连模式）')
            TextInput({ text: $$this.apiKey, placeholder: 'sk-…' })
              .width('100%')
              .height(44)
              .fontSize(13)
              .type(InputType.Password)
              .backgroundColor('#FFFFFF')
              .borderRadius(10)
            Text('密钥只保存在本机沙箱；提交作业前请全局搜索「sk-」「Bearer」，确认代码里没有残留。')
              .fontSize(11)
              .fontColor('#8A8F99')
              .lineHeight(17)
              .margin({ top: 6 })
          }

          this.sectionTitle('模型名称')
          TextInput({ text: $$this.modelName, placeholder: 'mock-model' })
            .width('100%')
            .height(44)
            .fontSize(13)
            .backgroundColor('#FFFFFF')
            .borderRadius(10)
          Text('模拟模式下代理会忽略模型名；真实转发时若代理设置了 UPSTREAM_MODEL，以代理端为准。')
            .fontSize(11)
            .fontColor('#8A8F99')
            .lineHeight(17)
            .margin({ top: 6 })

          this.sectionTitle('联网搜索')
          Row() {
            Column() {
              Text('回答前先联网搜索').fontSize(14).fontColor('#1C1E21')
              Text('由电脑上的代理执行搜索；App 里不需要搜索 key').fontSize(11).fontColor('#9AA0AA').margin({ top: 2 })
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)

            Toggle({ type: ToggleType.Switch, isOn: this.webSearch })
              .selectedColor('#3D7EFF')
              .onChange((isOn: boolean): void => {
                this.webSearch = isOn;
              })
          }
          .width('100%')
          .padding(12)
          .backgroundColor('#FFFFFF')
          .borderRadius(10)
          Text('开启后，代理会先搜索网页，把摘要和来源一起交给模型；关闭则只用本地校园知识库 + 模型本身。')
            .fontSize(11)
            .fontColor('#8A8F99')
            .lineHeight(17)
            .margin({ top: 6 })

          this.sectionTitle('聊天记录')
          Row() {
            Column() {
              Text('保存聊天记录').fontSize(14).fontColor('#1C1E21')
              Text('关闭后新会话不再保存到本机').fontSize(11).fontColor('#9AA0AA').margin({ top: 2 })
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)

            Toggle({ type: ToggleType.Switch, isOn: this.saveHistory })
              .selectedColor('#3D7EFF')
              .onChange((isOn: boolean): void => {
                this.saveHistory = isOn;
              })
          }
          .width('100%')
          .padding(12)
          .backgroundColor('#FFFFFF')
          .borderRadius(10)

          Row() {
            Text('清除全部聊天记录').fontSize(14).fontColor('#D4380D').layoutWeight(1)
            Text('›').fontSize(16).fontColor('#B0B5BD')
          }
          .width('100%')
          .padding(12)
          .backgroundColor('#FFFFFF')
          .borderRadius(10)
          .margin({ top: 10 })
          .onClick((): void => {
            this.confirmClearHistory();
          })

          this.sectionTitle('测试信息')
          Text(this.statsText)
            .fontSize(12)
            .fontColor('#4E5969')
            .width('100%')
            .padding(12)
            .backgroundColor('#FFFFFF')
            .borderRadius(10)

          this.sectionTitle('隐私与安全')
          Text('· 不向模型发送学号、密码、身份证号、手机号等个人隐私；\n· 聊天记录只保存在本机，可随时清除；\n· 密钥只能通过代理的环境变量或本页运行时输入，不写进源码。')
            .fontSize(11)
            .fontColor('#8A8F99')
            .lineHeight(18)
            .width('100%')
            .padding(12)
            .backgroundColor('#FFFFFF')
            .borderRadius(10)
        }
        .width('100%')
        .padding({ left: 16, right: 16, bottom: 20 })
      }
      .width('100%')
      .layoutWeight(1)
      .align(Alignment.Top)
      .scrollBar(BarState.Auto)

      Row() {
        Button('保存设置')
          .width('100%')
          .height(44)
          .fontSize(15)
          .backgroundColor('#3D7EFF')
          .fontColor(Color.White)
          .borderRadius(22)
          .onClick((): void => {
            this.save();
          })
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 8, bottom: 12 })
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#F7F8FA')
  }
}
