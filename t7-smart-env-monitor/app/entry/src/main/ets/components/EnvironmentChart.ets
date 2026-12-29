// 温湿度历史曲线 v2：上下两个面板（温度 / 湿度），各自独立量程、标注告警阈值线。
// 解决旧版"两组曲线共用一个量程导致误读"的问题；宽度自适应屏幕。
// 通过 envManager.registerChart 订阅刷新，不依赖装饰器。

import { envManager } from '../manager/EnvironmentManager';
import { appSettings } from '../settings/AppSettings';

@ComponentV2
export struct EnvironmentChart {
  private settings: CanvasRenderingContext2D =
    new CanvasRenderingContext2D(new RenderingContextSettings(true));
  private ready: boolean = false;
  private chartW: number = 320;
  private readonly chartH: number = 240;
  private onChartUpdate: () => void = () => {
    this.draw();
  };

  aboutToAppear(): void {
    envManager.registerChart(this.onChartUpdate);
  }

  aboutToDisappear(): void {
    envManager.unregisterChart(this.onChartUpdate);
  }

  build() {
    Column() {
      Canvas(this.settings)
        .width('100%')
        .height(this.chartH)
        .backgroundColor('#FAFAFA')
        .borderRadius(8)
        .onReady(() => {
          this.ready = true;
          this.draw();
        })
        .onAreaChange((oldValue: Area, newValue: Area) => {
          const w: number = Number(newValue.width);
          if (w > 0 && Math.abs(w - this.chartW) > 1) {
            this.chartW = w;
            this.draw();
          }
        })
      Row() {
        Circle({ width: 8, height: 8 }).fill('#E53935').margin({ right: 4 })
        Text('🌡️ 温度℃').fontSize(14).margin({ right: 16 })
        Circle({ width: 8, height: 8 }).fill('#1976D2').margin({ right: 4 })
        Text('💧 湿度%').fontSize(14)
      }.margin({ top: 8 })
    }
  }

  private draw(): void {
    if (!this.ready) {
      return;
    }
    const ctx: CanvasRenderingContext2D = this.settings;
    const w: number = this.chartW;
    const h: number = this.chartH;
    ctx.clearRect(0, 0, w, h);

    // 上面板：温度；下面板：湿度（各自独立量程，避免共用纵轴造成误读）
    const gap: number = 36;
    const panelH: number = (h - gap - 16) / 2;
    const times: number[] = envManager.timeHistory;
    this.drawPanel(envManager.tempHistory, '#E53935', 8, 8 + panelH,
      `🌡️ 温度（℃）`, appSettings.tempAlarm, times, false);
    this.drawPanel(envManager.humiHistory, '#1976D2', 8 + panelH + gap, h - 8,
      `💧 湿度（%）`, appSettings.humiAlarm, times, true);
  }

  // 画一个面板：网格 + 阈值线 + 曲线 + 标签；withTime 时在面板底部画 3 个时间刻度
  private drawPanel(data: number[], color: string, yTop: number, yBottom: number,
    label: string, threshold: number, times: number[], withTime: boolean): void {
    const ctx: CanvasRenderingContext2D = this.settings;
    const w: number = this.chartW;
    const padX: number = 12;
    // 底部预留时间刻度区
    const timeH: number = withTime ? 16 : 0;
    const cyBottom: number = yBottom - timeH;

    if (data.length < 2) {
      ctx.fillStyle = '#999999';
      ctx.font = '14px sans-serif';
      ctx.fillText('⏳ 等待数据…', w / 2 - 44, (yTop + yBottom) / 2);
      return;
    }

    // 独立量程：波动小于 1 也拉开显示，再留 15% 边距
    let min = Math.min(...data);
    let max = Math.max(...data);
    if (max - min < 1) {
      const mid: number = (min + max) / 2;
      min = mid - 0.5;
      max = mid + 0.5;
    }
    const margin: number = (max - min) * 0.15;
    min -= margin;
    max += margin;

    // 网格
    ctx.strokeStyle = '#E0E0E0';
    ctx.lineWidth = 1;
    for (let i = 1; i <= 2; i++) {
      const y = yTop + (cyBottom - yTop) * i / 3;
      ctx.beginPath();
      ctx.moveTo(padX, y);
      ctx.lineTo(w - padX, y);
      ctx.stroke();
    }

    // 告警阈值线（橙色细线，落在量程内才画）
    if (threshold > min && threshold < max) {
      const ty = cyBottom - (cyBottom - yTop) * (threshold - min) / (max - min);
      ctx.strokeStyle = '#FFB300';
      ctx.beginPath();
      ctx.moveTo(padX, ty);
      ctx.lineTo(w - padX, ty);
      ctx.stroke();
    }

    // 曲线
    ctx.strokeStyle = color;
    ctx.lineWidth = 2;
    ctx.beginPath();
    for (let i = 0; i < data.length; i++) {
      const px = padX + (w - 2 * padX) * i / (data.length - 1);
      const py = cyBottom - (cyBottom - yTop) * (data[i] - min) / (max - min);
      if (i === 0) {
        ctx.moveTo(px, py);
      } else {
        ctx.lineTo(px, py);
      }
    }
    ctx.stroke();

    // 时间刻度：面板底部起点/中点/终点三个标签（HH:mm），与采样时间戳一一对应
    if (withTime && times.length >= 2) {
      ctx.fillStyle = '#888888';
      ctx.font = '12px sans-serif';
      const n = times.length;
      for (const idx of [0, Math.floor((n - 1) / 2), n - 1]) {
        const d = new Date(times[idx] * 1000);
        const p = (v: number): string => (v < 10 ? `0${v}` : `${v}`);
        const label = `${p(d.getHours())}:${p(d.getMinutes())}`;
        const px = padX + (w - 2 * padX) * idx / (n - 1);
        ctx.fillText(label, Math.min(Math.max(px - 18, padX), w - padX - 34), yBottom - 2);
      }
    }

    // 面板标签 + 当前量程范围
    ctx.fillStyle = '#555555';
    ctx.font = '13px sans-serif';
    ctx.fillText(label, padX + 2, yTop + 14);
    ctx.fillStyle = color;
    ctx.font = '12px sans-serif';
    const range: string = `${Math.min(...data).toFixed(1)} ~ ${Math.max(...data).toFixed(1)}`;
    ctx.fillText(range, w - padX - 88, yTop + 14);
  }
}
