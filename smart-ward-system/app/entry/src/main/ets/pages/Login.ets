// 登录页：把账号密码发给服务器，服务器查 users 表后告诉我们对不对

import { router } from '@kit.ArkUI';
import { sendRequest, setServer } from '../common/Request';

@Entry
@Component
struct Login {
  @State account: string = 'doctor';
  @State password: string = '123456';
  @State ip: string = '127.0.0.1';
  @State port: string = '4120';
  @State tip: string = '';

  build() {
    Column() {
      Text('智慧病房')
        .fontSize(34)
        .fontWeight(FontWeight.Bold)
        .fontColor('#FFFFFF')
        .margin({ top: 80 })

      Text('病人健康实时监控')
        .fontSize(14)
        .fontColor('#8A9BB8')
        .margin({ top: 10, bottom: 30 })

      // 账号
      Text('请输入账号')
        .fontSize(14)
        .fontColor('#8A9BB8')
        .width('100%')

      TextInput({ placeholder: '账号', text: this.account })
        .height(50)
        .margin({ top: 6 })
        .onChange((value: string) => {
          this.account = value;
        })

      // 密码
      Text('请输入密码')
        .fontSize(14)
        .fontColor('#8A9BB8')
        .width('100%')
        .margin({ top: 16 })

      TextInput({ placeholder: '密码', text: this.password })
        .type(InputType.Password)
        .height(50)
        .margin({ top: 6 })
        .onChange((value: string) => {
          this.password = value;
        })

      // 服务器地址（电脑 IP）
      Text('服务器 IP 和端口')
        .fontSize(14)
        .fontColor('#8A9BB8')
        .width('100%')
        .margin({ top: 16 })

      Row({ space: 10 }) {
        TextInput({ placeholder: '电脑 IP', text: this.ip })
          .height(46)
          .layoutWeight(2)
          .onChange((value: string) => {
            this.ip = value;
          })
        TextInput({ placeholder: '端口', text: this.port })
          .type(InputType.Number)
          .height(46)
          .layoutWeight(1)
          .onChange((value: string) => {
            this.port = value;
          })
      }
      .width('100%')
      .margin({ top: 6 })

      // 提示信息
      if (this.tip.length > 0) {
        Text(this.tip)
          .fontSize(13)
          .fontColor('#FF5C5C')
          .margin({ top: 14 })
      }

      Button('登 录')
        .width('100%')
        .height(48)
        .margin({ top: 26 })
        .backgroundColor('#3D8BFD')
        .onClick(() => {
          this.login();
        })
    }
    .width('100%')
    .height('100%')
    .padding({ left: 30, right: 30 })
    .backgroundColor('#0B1220')
  }

  // 点登录按钮执行这里
  async login() {
    if (this.account.length === 0 || this.password.length === 0) {
      this.tip = '账号和密码不能为空';
      return;
    }
    const portNumber: number = Number.parseInt(this.port);
    if (Number.isNaN(portNumber)) {
      this.tip = '端口号填错了';
      return;
    }
    setServer(this.ip, portNumber);
    this.tip = '正在连接服务器...';

    // 去服务器查这个账号
    const sql: string = "SELECT * FROM users WHERE account='" + this.account + "'";
    const res = await sendRequest('query', { query: sql });

    // 网络异常
    if (res.status !== 'success' || !res.data) {
      this.tip = '无法连接服务器，请检查 IP 和端口';
      return;
    }

    // 账号不存在
    if (res.data.length === 0) {
      this.tip = '账号不存在';
      return;
    }

    // 密码错误（users 表第 2 列是 password，第 3 列是 name）
    const password: string = res.data[0][2] as string;
    if (password !== this.password) {
      this.tip = '密码错误';
      return;
    }

    // 登录成功，记住名字，跳到列表页
    const name: string = res.data[0][3] as string;
    AppStorage.setOrCreate('userName', name);
    this.tip = '';
    router.pushUrl({ url: 'pages/WardList' });
  }
}