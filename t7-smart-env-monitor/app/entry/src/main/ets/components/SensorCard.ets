// 通用传感器卡片：标签 + 大号数值 + 单位

@ComponentV2
export struct SensorCard {
  @Param label: string = '';
  @Param value: string = '';
  @Param unit: string = '';
  @Param color: string = '#4CAF50';

  build() {
    Column() {
      Text(this.label)
        .fontSize(18)
        .fontColor('#666666')
      Row() {
        Text(this.value)
          .fontSize(40)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.color)
        Text(this.unit)
          .fontSize(18)
          .fontColor('#666666')
          .margin({ left: 4, bottom: 6 })
      }
      .alignItems(VerticalAlign.Bottom)
    }
    .alignItems(HorizontalAlign.Start)
    .padding(10)
    .borderRadius(12)
    .backgroundColor('#F5F7FA')
    .layoutWeight(1)
  }
}
