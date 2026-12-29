// 病人详情页：只接收床号，自己向服务器查这个病人的数据
// 用 2x2 四宫格显示血压、血糖、血氧和基本信息，超标用红色边框

import { router } from '@kit.ArkUI';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { sendRequest } from '../common/Request';
import { Patient, RecordParams, bpError, gluError, spo2Error } from '../common/Data';

// 一张指标卡片
// 注意：这里必须用 @Component + @Prop，不能用 @Builder 传值参数，
// 因为 @Builder 的值参数不会随着父页面数据变化而刷新（会一直显示初始值）。
@Component
struct InfoCard {
  @Prop title: string = '';
  @Prop value: string = '';
  @Prop unit: string = '';
  @Prop isError: boolean = false;

  build() {
    Column() {
      Text(this.title)
        .fontSize(13)
        .fontColor('#8A9BB8')
      Text(this.value)
        .fontSize(22)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.isError ? Color.Red : '#FFFFFF')
        .margin({ top: 8 })
      Text(this.unit)
        .fontSize(11)
        .fontColor('#5A6B85')
        .margin({ top: 4 })
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .backgroundColor('#16233A')
    .borderRadius(12)
    .border({ width: 2, color: this.isError ? Color.Red : '#16233A' })
  }
}

@Entry
@Component
struct RecordDetail {
  @State bed: number = 0;
  @State patient: Patient = {
    bed: 0,
    name: '',
    gender: '',
    age: 0,
    sbp: 0,
    dbp: 0,
    glu: 0,
    spo2: 0,
    time: ''
  };

  aboutToAppear() {
    // 接收列表页传过来的床号
    const params = router.getParams() as RecordParams;
    this.bed = params.bed;
  }

  // 页面一显示就去查最新数据
  onPageShow() {
    this.loadData();
  }

  build() {
    Column() {
      // 标题栏
      Row() {
        Text('‹')
          .fontSize(28)
          .fontColor('#3D8BFD')
          .onClick(() => {
            router.back();
          })
        Text(this.patient.name)
          .fontSize(20)
          .fontWeight(FontWeight.Bold)
          .fontColor('#FFFFFF')
          .margin({ left: 10 })
        Blank()
        Text(this.bed + '床')
          .fontSize(14)
          .fontColor('#8A9BB8')
      }
      .width('100%')
      .padding(14)
      .alignItems(VerticalAlign.Center)

      // 测量时间
      Text('测量时间：' + this.patient.time)
        .fontSize(12)
        .fontColor('#8A9BB8')
        .width('100%')
        .padding({ left: 14, bottom: 12 })

      // 2x2 四宫格
      Grid() {
        GridItem() {
          InfoCard({
            title: '血压',
            value: this.patient.sbp + '/' + this.patient.dbp,
            unit: 'mmHg',
            isError: bpError(this.patient.sbp, this.patient.dbp)
          })
        }

        GridItem() {
          InfoCard({
            title: '血糖',
            value: '' + this.patient.glu,
            unit: 'mmol/L',
            isError: gluError(this.patient.glu)
          })
        }

        GridItem() {
          InfoCard({
            title: '血氧',
            value: '' + this.patient.spo2,
            unit: '%',
            isError: spo2Error(this.patient.spo2)
          })
        }

        GridItem() {
          InfoCard({
            title: '基本信息',
            value: this.patient.gender,
            unit: this.patient.age + '岁',
            isError: false
          })
        }
      }
      .columnsTemplate('1fr 1fr')
      .rowsTemplate('1fr 1fr')
      .columnsGap(12)
      .rowsGap(12)
      .width('100%')
      .height(300)
      .padding({ left: 14, right: 14 })

      Text('红色边框表示这一项超出正常范围\n血压 90~139 / 60~89，血糖 4.4~7.1，血氧 95~100')
        .fontSize(11)
        .fontColor('#5A6B85')
        .margin({ top: 20 })
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#0B1220')
  }

  // 去服务器查这个病人的数据
  async loadData() {
    const sql: string = 'SELECT * FROM health_data WHERE bed=' + this.bed;
    const res = await sendRequest('query', { query: sql });
    hilog.info(0x0000, 'WardDBG', 'detail bed=%{public}d status=%{public}s rows=%{public}d',
      this.bed, res.status, res.data ? res.data.length : -1);

    if (res.status !== 'success' || !res.data) {
      return;
    }
    if (res.data.length === 0) {
      return;
    }

    const row: Object[] = res.data[0];
    this.patient = {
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
  }
}
