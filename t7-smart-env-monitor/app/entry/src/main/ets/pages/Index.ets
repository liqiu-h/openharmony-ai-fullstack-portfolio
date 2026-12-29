// 入口页：底部 Tab 导航五个页面
// 第一版默认使用 Mock 数据源（无需开发板）；MQTT 联调时把
// new MockEnvironmentDataSource() 换成 new MqttEnvironmentDataSource() 即可。

import { HomePage } from './HomePage';
import { DetailPage } from './DetailPage';
import { DevicePage } from './DevicePage';
import { AlarmPage } from './AlarmPage';
import { SettingsPage } from './SettingsPage';
import { envManager, SOURCE_MOCK, SOURCE_MQTT } from '../manager/EnvironmentManager';
import { appSettings } from '../settings/AppSettings';
import { MockEnvironmentDataSource } from '../comm/MockEnvironmentDataSource';
import { MqttEnvironmentDataSource } from '../comm/MqttEnvironmentDataSource';
import { getCommStore } from '../settings/CommModeStore';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { Context } from '@kit.AbilityKit';

@Entry
@ComponentV2
struct Index {
  @Local currentIndex: number = 0;

  aboutToAppear(): void {
    hilog.info(0x0000, 'T7Init', 'aboutToAppear id=%{public}s hasSource=%{public}s source=%{public}s',
      envManager.instanceId, `${envManager.hasSource()}`, envManager.state.sourceName);
    // 告警/离线弹窗、恢复 Toast（用页面自己的 UIContext 展示）
    envManager.registerAlert((kind: string, title: string, message: string) => {
      if (kind === 'recovered') {
        this.getUIContext().getPromptAction().showToast({ message: message });
      } else {
        this.getUIContext().showAlertDialog({
          title: title,
          message: message,
          autoCancel: true,
          alignment: DialogAlignment.Center,
          primaryButton: {
            value: '知道了',
            action: () => {}
          },
          secondaryButton: {
            value: '查看告警',
            action: () => {
              this.currentIndex = 3;
            }
          }
        });
      }
    });
    this.initAfter(); // 后台异步补做设置加载 / 快照恢复
  }

  // 后台初始化：设置 -> 按保存的通信模式切换数据源 -> 恢复快照 -> 下发阈值
  // 每步独立容错；Mock 已在 aboutToAppear 同步启动，这里任何一步卡死都不影响 App 可用
  private async initAfter(): Promise<void> {
    hilog.info(0x0000, 'T7Init', 'initAfter start');
    let ctx: Context | undefined = undefined;
    try {
      ctx = this.getUIContext().getHostContext();
    } catch (e) {
      // 某些场景拿不到 host context，退回旧 API
    }
    try {
      // 3 秒超时保护：Preferences 在部分设备上可能不返回，卡住则用默认参数继续
      const timeout = new Promise<void>((resolve) => setTimeout(resolve, 3000));
      await Promise.race([appSettings.init(ctx ?? getContext(this)), timeout]);
      hilog.info(0x0000, 'T7Init', 'settings init complete=%{public}s', `${appSettings.inited}`);
    } catch (e) {
      hilog.error(0x0000, 'T7Init', 'settings failed: %{public}s', (e as Error).message);
    }
    // 配置加载后统一通过 switchSource 应用 Broker 地址。保留用户已手动启动的数据源。
    if (!envManager.hasSource()) {
      const mode: string = getCommStore().mode;
      appSettings.commMode = mode;
      envManager.switchSource(mode === SOURCE_MQTT ? SOURCE_MQTT : SOURCE_MOCK);
    }
    try {
      const timeout = new Promise<void>((resolve) => setTimeout(resolve, 3000));
      await Promise.race([envManager.restorePersisted(), timeout]);
      envManager.applyRestoredToSource();
      hilog.info(0x0000, 'T7Init', 'restore ok');
    } catch (e) {
      hilog.error(0x0000, 'T7Init', `restore failed: ${(e as Error).message}`);
      // 快照损坏则按全新会话运行
    }
    envManager.applyThresholds(); // 启动即把保存的全部阈值（含注意阈值）下发给网关
    hilog.info(0x0000, 'T7Init', `initAfter done, source=${envManager.getSourceName()}`);
  }

  build() {
    Tabs({ barPosition: BarPosition.End, index: this.currentIndex }) {
      TabContent() {
        HomePage()
      }
      .tabBar('首页')

      TabContent() {
        DetailPage()
      }
      .tabBar('详情')

      TabContent() {
        DevicePage()
      }
      .tabBar('控制')

      TabContent() {
        AlarmPage()
      }
      .tabBar('告警')

      TabContent() {
        SettingsPage()
      }
      .tabBar('设置')
    }
    .scrollable(false)
  }
}
