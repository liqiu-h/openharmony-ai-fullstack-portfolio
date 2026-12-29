// 进程级全局 UI 状态（AppStorageV2）：跨页面共享、机制上保证同步
// 通信行与按钮区的显示一律读这里，manager 是唯一写入方
import { AppStorageV2 } from '@kit.ArkUI';

@ObservedV2
export class UIStore {
  @Trace sourceName: string = 'Mock';       // Mock / MQTT
  @Trace connState: string = 'disconnected'; // connecting / connected / disconnected
  @Trace commDisplay: string = 'Mock · 已连接';
  @Trace mockUi: boolean = true;             // 测试按钮区显隐
}

let cached: UIStore | undefined = undefined;

export function getUIStore(): UIStore {
  if (!cached) {
    cached = AppStorageV2.connect(UIStore, 'T7UIStore',
      (): UIStore => new UIStore()) as UIStore;
  }
  return cached;
}
