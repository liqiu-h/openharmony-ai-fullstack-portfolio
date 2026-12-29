// 健康管理列表页：每 5 秒向服务器查一次，刷新界面
// 发现异常就弹窗提醒（同一个病人只提醒一次，不然会一直弹）

import { router } from '@kit.ArkUI';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { sendRequest } from '../common/Request';
import { Patient, RecordParams, isAbnormal, reasonText } from '../common/Data';

@Entry
@Component
struct WardList {
  @State patients: Patient[] = [];
  @State userName: string = '';
  @State errorTip: string = '';

  private timerId: number = -1;
  // 已经提醒过的床号，防止同一个异常每 5 秒弹一次
  private alerted: Set<number> = new Set<number>();

  aboutToAppear() {
    const name: string | undefined = AppStorage.get<string>('userName');
    if (name) {
      this.userName = name;
    }
    this.loadData();
    // 5 秒轮询一次，实现实时监控
    this.timerId = setInterval(() => {
      this.loadData();
    }, 5000);
  }

  // 页面不显示了就停掉定时器
  aboutToDisappear() {
    if (this.timerId >= 0) {
      clearInterval(this.timerId);
    }
  }

  build() {
    Column() {
      // 标题栏
      Row() {
        Column() {
          Text('健康管理')
            .fontSize(20)
            .fontWeight(FontWeight.Bold)
            .fontColor('#FFFFFF')
          Text('登录人：' + this.userName)
            .fontSize(12)
            .fontColor('#8A9BB8')
            .margin({ top: 4 })
        }
        .alignItems(HorizontalAlign.Start)

        Blank()

        Button('返回')
          .fontSize(13)
          .backgroundColor('#16233A')
          .onClick(() => {
            router.back();
          })
      }
      .width('100%')
      .padding(14)

      // 调试点：把拿到的条数显示出来，方便判断是"没拿到"还是"没渲染"
      Text('病人总数：' + this.patients.length)
        .fontSize(12)
        .fontColor('#8A9BB8')
        .width('100%')
        .padding({ left: 14, bottom: 6 })

      // 连不上服务器时提示一下
      if (this.errorTip.length > 0) {
        Text(this.errorTip)
          .fontSize(12)
          .fontColor('#FF5C5C')
          .width('100%')
          .padding({ left: 14, bottom: 8 })
      }

      // 病人列表
      List({ space: 10 }) {
        ForEach(this.patients, (p: Patient) => {
          ListItem() {
            Row() {
              Text(p.bed + '床')
                .fontSize(15)
                .fontColor('#FFFFFF')
                .width(56)
              Text(p.name)
                .fontSize(17)
                .fontColor('#FFFFFF')
                .fontWeight(FontWeight.Bold)
                .width(80)
              Text(isAbnormal(p) ? '异常' : '正常')
                .fontSize(13)
                .fontColor(isAbnormal(p) ? Color.Red : '#2ED47A')
                .layoutWeight(1)
            }
            .width('100%')
            .padding(12)
            .backgroundColor('#16233A')
            .borderRadius(10)
            .onClick(() => {
              // 只把床号传过去，详情页自己去查
              const params: RecordParams = { bed: p.bed };
              router.pushUrl({ url: 'pages/RecordDetail', params: params });
            })
          }
        }, (p: Patient) => p.bed + '')
      }
      .layoutWeight(1)
      .width('100%')
      .padding({ left: 14, right: 14 })
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#0B1220')
  }

  // 去服务器查病人数据
  async loadData() {
    const res = await sendRequest('query', { query: 'SELECT * FROM health_data ORDER BY bed' });
    // 调试点：把服务器回来的状态和行数打到日志里（DevEco 的日志窗口能看）
    hilog.info(0x0000, 'WardDBG', 'loadData status=%{public}s rows=%{public}d',
      res.status, res.data ? res.data.length : -1);

    if (res.status !== 'success' || !res.data) {
      this.errorTip = '连不上服务器：' + (res.message ? res.message : '请检查服务器是否已启动');
      return;
    }
    if (res.data.length === 0) {
      this.errorTip = '服务器返回 0 条数据，请先在电脑上运行 simpleServer.py';
      return;
    }
    this.errorTip = '';

    // 数据库的每一行是一个数组，转成 Patient 对象
    const list: Patient[] = [];
    for (let i = 0; i < res.data.length; i++) {
      const row: Object[] = res.data[i];
      const p: Patient = {
        bed: row[0] as number,
        name: row[1] as string,
        gender: row[2] as string,
        age: row[3] as number,
        sbp: row[4] as number,
        dbp: row[5] as number,
        glu: row[6] as number,
        spo2: row[7] as number,
        time: row[8] as string
      };
      list.push(p);
    }
    this.patients = list;
    hilog.info(0x0000, 'WardDBG', 'mapped count=%{public}d', this.patients.length);
    this.checkAbnormal(list);
  }

  // 检查有没有异常，有就弹窗
  checkAbnormal(list: Patient[]) {
    let message: string = '';
    for (let i = 0; i < list.length; i++) {
      const p: Patient = list[i];
      if (!isAbnormal(p)) {
        continue;
      }
      if (this.alerted.has(p.bed)) {
        continue;              // 这个病人已经提醒过了，不重复弹
      }
      this.alerted.add(p.bed);
      message = message + p.bed + '床 ' + p.name + '\n' + reasonText(p) + '\n\n';
    }

    if (message.length > 0) {
      AlertDialog.show({
        title: '警告',
        message: message,
        confirm: {
          value: '知道了',
          action: () => {
          }
        }
      });
    }
  }
}
