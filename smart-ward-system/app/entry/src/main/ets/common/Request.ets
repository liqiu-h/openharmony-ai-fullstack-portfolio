// 和服务器通信的地方：三个页面都调用这里的 sendRequest 函数
// 协议和示例代码一样：一条连接发一条 JSON 请求，服务器回一条 JSON，然后断开

import { socket } from '@kit.NetworkKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { util } from '@kit.ArkTS';
import { hilog } from '@kit.PerformanceAnalysisKit';

// 服务器地址：改成你电脑的 IP（启动 simpleServer.py 时会打印出来）
export let serverIp: string = '127.0.0.1';
export let serverPort: number = 4120;

// 网络调试日志开关：做《网络调试实验手册》时保持 true；
// 实验做完、平时跑可以改成 false，日志窗口就干净了
const NET_DEBUG: boolean = true;

// 打一条带 NETDBG 标签的网络日志（在 DevEco 的 Log 窗口里搜 NETDBG 就能看到）
function netLog(msg: string): void {
  if (NET_DEBUG) {
    hilog.info(0x0000, 'NETDBG', '%{public}s', msg);
  }
}

// 登录页可以改服务器地址
export function setServer(ip: string, port: number): void {
  serverIp = ip;
  serverPort = port;
}

// 发给服务器的参数
export interface QueryParams {
  query: string;
}

// 服务器返回的结果，data 是查询出来的行，每行是一个数组
export interface QueryResult {
  status: string;
  message?: string;
  data?: Object[][];
}

// 把收到的字节转成文字（一个汉字占 3 个字节，要这样转，不然乱码）
function bytesToText(buffer: ArrayBuffer): string {
  const decoder = util.TextDecoder.create('utf-8');
  try {
    return decoder.decodeToString(new Uint8Array(buffer));
  } catch (e) {
    // 收到的数据刚好把一个汉字切成两半，等下一段
    return '';
  }
}

// 给服务器发一条请求，返回服务器回的结果
export function sendRequest(action: string, params: QueryParams): Promise<QueryResult> {
  return new Promise<QueryResult>((resolve: (result: QueryResult) => void) => {
    const tcp = socket.constructTCPSocketInstance();
    let receiveText: string = '';
    let finished: boolean = false;

    // 拼请求 JSON，例如 {"action":"query","query":"SELECT * FROM health_data"}
    const json: string = '{"action":"' + action + '","query":' +
      JSON.stringify(params.query) + '}';

    // 调试用：请求到底有多少字节（服务器只 recv 1024 字节，超了会被截断）
    const reqBytes: Uint8Array = new util.TextEncoder().encodeInto(json);
    netLog('发送 action=' + action + ' bytes=' + reqBytes.length);

    // 收到服务器回的数据
    tcp.on('message', (info: socket.SocketMessageInfo) => {
      const piece: string = bytesToText(info.message);
      receiveText = receiveText + piece;

      // 调试用：这一片多少字节、解码出多少字符、累计多少、里面有几个"坏字符"
      const bad: number = receiveText.split('\uFFFD').length - 1;
      netLog('收到一片 bytes=' + info.message.byteLength + ' chars=' + piece.length +
        ' total=' + receiveText.length + ' 替换符=' + bad);

      try {
        const result = JSON.parse(receiveText) as QueryResult;
        netLog('解析成功 status=' + result.status);
        if (finished === false) {
          finished = true;
          resolve(result);
        }
        tcp.close();
      } catch (e) {
        // 还没收完，等下一段
        netLog('还没收完 tail=' + receiveText.substring(Math.max(0, receiveText.length - 20)));
      }
    });

    // 连接出错
    tcp.on('error', (err: BusinessError) => {
      netLog('socket error: ' + err.message);
      if (finished === false) {
        finished = true;
        resolve({ status: 'error', message: '无法连接服务器' });
      }
    });

    // 服务器断开连接
    tcp.on('close', () => {
      netLog('socket close（服务器主动断开）');
      if (finished === false) {
        finished = true;
        resolve({ status: 'error', message: '无法连接服务器' });
      }
    });

    // 1. 绑定本机地址
    const bindAddress: socket.NetAddress = { address: '0.0.0.0', port: 0, family: 1 };
    tcp.bind(bindAddress).then(() => {
      // 2. 连接服务器
      const serverAddress: socket.NetAddress = {
        address: serverIp,
        port: serverPort,
        family: 1
      };
      const connectOptions: socket.TCPConnectOptions = {
        address: serverAddress,
        timeout: 5000
      };
      return tcp.connect(connectOptions);
    }).then(() => {
      // 3. 把请求发出去
      const sendOptions: socket.TCPSendOptions = { data: json, encoding: 'UTF-8' };
      return tcp.send(sendOptions);
    }).catch((err: BusinessError) => {
      netLog('bind / connect / send 失败: ' + err.message);
      if (finished === false) {
        finished = true;
        resolve({ status: 'error', message: '无法连接服务器' });
      }
    });
  });
}
