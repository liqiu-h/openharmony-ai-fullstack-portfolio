/**
 * common/AppSettings.ets
 * ---------------------------------------------------------------------------
 * 运行时配置：地址、模型、接入模式、密钥、是否保存聊天记录。
 *
 * 这些值都不写死在代码里，而是由「设置页」填写后存进 Preferences，
 * 所以换电脑 / 换模型 / 换代理地址都不用重新编译 App（手册 7.4、7.10）。
 */

export class AppSettings {
  /** 'proxy' 代理模式（推荐，App 里没有密钥） | 'direct' 直连模式（仅个人调试） */
  mode: string = 'proxy';
  /** 代理地址，例如 http://192.168.1.100:8787/v1/chat/completions */
  proxyUrl: string = '';
  /** 直连模式的平台地址（示例值，正式使用请查平台官方文档） */
  directUrl: string = 'https://api.deepseek.com/chat/completions';
  /** 模型名称；代理端设置 UPSTREAM_MODEL 时会以代理端为准 */
  model: string = 'mock-model';
  /** 仅在直连模式下使用；代理模式这里应为空 */
  apiKey: string = '';
  /** 是否把聊天记录保存到本机 */
  saveHistory: boolean = true;
  /** 是否让电脑上的代理先联网搜索，再把资料交给模型（老师新增要求） */
  webSearch: boolean = true;

  isDirect(): boolean {
    return this.mode === 'direct';
  }

  /** 当前实际请求的地址 */
  requestUrl(): string {
    return this.mode === 'direct' ? this.directUrl : this.proxyUrl;
  }

  isConfigured(): boolean {
    return this.requestUrl().trim().length > 0;
  }
}

/** 持久化用的普通对象 */
export interface StoredSettings {
  mode: string;
  proxyUrl: string;
  directUrl: string;
  model: string;
  apiKey: string;
  saveHistory: boolean;
  /** 旧版本没有这个字段，读取时按默认 true 处理 */
  webSearch?: boolean;
}

export function settingsToStored(s: AppSettings): StoredSettings {
  const out: StoredSettings = {
    mode: s.mode,
    proxyUrl: s.proxyUrl,
    directUrl: s.directUrl,
    model: s.model,
    apiKey: s.apiKey,
    saveHistory: s.saveHistory,
    webSearch: s.webSearch
  };
  return out;
}

export function settingsFromStored(s: StoredSettings): AppSettings {
  const out: AppSettings = new AppSettings();
  out.mode = s.mode === 'direct' ? 'direct' : 'proxy';
  out.proxyUrl = s.proxyUrl;
  out.directUrl = s.directUrl.length > 0 ? s.directUrl : 'https://api.deepseek.com/chat/completions';
  out.model = s.model.length > 0 ? s.model : 'mock-model';
  out.apiKey = s.apiKey;
  out.saveHistory = s.saveHistory;
  out.webSearch = s.webSearch !== undefined ? s.webSearch : true;
  return out;
}

/** 上一次请求的测试信息（设置页展示，方便写测试记录） */
export class LastStats {
  statusCode: number = 0;
  costMs: number = 0;
  contextCount: number = 0;
  at: number = 0;
}

export interface StoredStats {
  statusCode: number;
  costMs: number;
  contextCount: number;
  at: number;
}
