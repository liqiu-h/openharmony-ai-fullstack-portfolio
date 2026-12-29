// 舵机角度选择组件：0° / 45° / 90° 三档，当前档位高亮

@ComponentV2
export struct ServoControl {
  @Param current: number = 0;
  @Param manualEnabled: boolean = true; // 自动模式下禁用，提示切换手动
  @Event onAngle: (a: number) => void = (a: number) => {};

  private angles: number[] = [0, 45, 90];

  build() {
    Row({ space: 12 }) {
      ForEach(this.angles, (a: number) => {
        Button(this.label(a))
          .width(96)
          .enabled(this.manualEnabled)
          .opacity(this.manualEnabled ? 1 : 0.45)
          .backgroundColor(this.current === a ? '#1976D2' : '#E3F2FD')
          .fontColor(this.current === a ? '#FFFFFF' : '#1976D2')
          .onClick(() => {
            this.onAngle(a);
          })
      }, (a: number) => a.toString())
    }
  }

  private label(a: number): string {
    if (a === 0) {
      return '关闭 0°';
    }
    return `打开 ${a}°`;
  }
}
