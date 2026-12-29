// 通信模式持久化（PersistenceV2，同步读写）：
// 启动时同步读取，点按钮立即生效并自动落盘——彻底摆脱 async Preferences 依赖
import { PersistenceV2 } from '@kit.ArkUI';

@ObservedV2
export class CommModeStore {
  @Trace mode: string = 'Mock'; // Mock / MQTT
}

let cached: CommModeStore | undefined = undefined;

// 惰性连接：必须在 UI 上下文就绪后调用（Index.aboutToAppear 中首次调用）
export function getCommStore(): CommModeStore {
  if (!cached) {
    cached = PersistenceV2.connect(CommModeStore, 'CommModeStore', (): CommModeStore => new CommModeStore()) as CommModeStore;
  }
  return cached;
}
