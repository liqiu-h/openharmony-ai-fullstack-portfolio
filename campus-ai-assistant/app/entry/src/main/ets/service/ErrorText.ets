/**
 * service/ErrorText.ets
 * ---------------------------------------------------------------------------
 * 把 HTTP 状态码 / 网络错误码翻译成「人话」（手册 7.9）。
 *
 * 三条原则：
 * 1. 说清原因——是密钥错了、被限流了，还是连不上电脑上的代理；
 * 2. 给出下一步——该检查什么；
 * 3. 提供出路——界面上配「重试」按钮（由气泡组件负责）。
 *
 * 错误信息只显示给用户，不会作为上下文发给模型（组装上下文时 ERROR 消息会被跳过）。
 */
import { ServerErrorBody } from '../model/ChatModels';

export interface ChatError {
  /** 状态码或错误码，写进错误卡片，方便填测试记录 */
  code: number;
  /** 原因：给用户看的一句话 */
  message: string;
  /** 下一步：怎么排查 */
  hint: string;
}

function serverMessage(body: string): string {
  if (body.length === 0) {
    return '';
  }
  try {
    const parsed: ServerErrorBody = JSON.parse(body) as ServerErrorBody;
    const detail = parsed.error;
    if (detail !== undefined && detail.message !== undefined && detail.message.length > 0) {
      return detail.message;
    }
  } catch (e) {
    // 返回体不是 JSON，忽略
  }
  return '';
}

function withDetail(message: string, body: string): string {
  const extra: string = serverMessage(body);
  if (extra.length === 0) {
    return message;
  }
  const cut: string = extra.length > 80 ? extra.substring(0, 80) + '…' : extra;
  return `${message}（服务端：${cut}）`;
}

/** HTTP 状态码 → 中文提示 */
export function fromStatus(status: number, body: string): ChatError {
  if (status === 200) {
    return {
      code: 200,
      message: '模型没有返回任何内容',
      hint: '可以点「重试」再发一次；若一直为空，请检查代理是否正常、模型名称是否正确。'
    };
  }
  if (status === 401 || status === 403) {
    return {
      code: status,
      message: withDetail('鉴权失败：API Key 错误、过期或无权访问', body),
      hint: '代理模式请检查电脑上代理的 UPSTREAM_KEY；直连模式请检查设置页里的密钥。'
    };
  }
  if (status === 402) {
    return {
      code: status,
      message: withDetail('账户余额不足', body),
      hint: '请联系老师充值或换用其他账号。'
    };
  }
  if (status === 400 || status === 422) {
    return {
      code: status,
      message: withDetail('请求参数有误', body),
      hint: '请检查设置页的模型名称、接入模式与请求地址是否正确。'
    };
  }
  if (status === 404) {
    return {
      code: status,
      message: '接口地址不对',
      hint: '请检查设置页的 URL：一般以 /v1/chat/completions 结尾，别漏了 /v1。'
    };
  }
  if (status === 429) {
    return {
      code: status,
      message: withDetail('请求太频繁或额度用完', body),
      hint: '请等一分钟再试；代理默认每个 IP 每分钟最多 20 次请求。'
    };
  }
  if (status >= 500) {
    return {
      code: status,
      message: withDetail('模型服务暂时不可用', body),
      hint: '这是服务端故障，请稍后点「重试」；若持续出现请联系老师。'
    };
  }
  return {
    code: status,
    message: withDetail(`请求失败（HTTP ${status}）`, body),
    hint: '请稍后重试；仍失败时把错误码记进测试记录并检查代理日志。'
  };
}

/** 网络错误码（BusinessError.code）→ 中文提示 */
export function fromNetworkCode(code: number, message: string): ChatError {
  if (code === 201) {
    return {
      code: code,
      message: '缺少网络权限',
      hint: '请确认 entry/src/main/module.json5 中声明了 ohos.permission.INTERNET。'
    };
  }
  if (code === 2300006) {
    return {
      code: code,
      message: '无法解析服务器地址',
      hint: '域名写错或设备没有网络，请检查地址拼写和网络连接。'
    };
  }
  if (code === 2300007) {
    return {
      code: code,
      message: '连不上服务器',
      hint: '请确认：①代理已启动 ②填的是电脑的局域网 IP（不能用 127.0.0.1）③手机与电脑在同一网络 ④电脑防火墙放行 Python。'
    };
  }
  if (code === 2300028) {
    return {
      code: code,
      message: '请求超时，请稍后重试',
      hint: '网络较差或服务长时间不响应；可先检查代理是否卡住，再点「重试」。'
    };
  }
  if (code === 2300997) {
    return {
      code: code,
      message: '不允许明文 HTTP 请求',
      hint: '请确认 AppScope/app.json5 中的 network.cleartextTraffic 已设为 true（实验代理是 http:// 地址）。'
    };
  }
  if (code === 2300998) {
    return {
      code: code,
      message: '不允许访问该域名',
      hint: '请检查地址是否写错，或换成实验允许的代理地址。'
    };
  }
  return {
    code: code,
    message: `网络请求失败（错误码 ${code}）`,
    hint: `${message}；请检查网络与代理后点「重试」。`
  };
}

/** 回答到一半连接断开 */
export function incompleteError(): ChatError {
  return {
    code: 200,
    message: '回答可能不完整',
    hint: '连接在生成中途断开，已保留生成的部分内容。可以点「重试」重新生成。'
  };
}
