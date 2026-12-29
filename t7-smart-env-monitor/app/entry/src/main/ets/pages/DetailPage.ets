// 数据详情页：温湿度曲线 + 最近数据统计（最大/最小/平均）+ 告警/恢复状态摘要

import { EnvironmentChart } from '../components/EnvironmentChart';
import { envManager } from '../manager/EnvironmentManager';

@ComponentV2
export struct DetailPage {
  @Local refreshCount: number = 0;
  private onChartUpdate: () => void = () => {
    this.refreshCount++;
  };

  aboutToAppear(): void {
    envManager.registerChart(this.onChartUpdate);
  }

  aboutToDisappear(): void {
    envManager.unregisterChart(this.onChartUpdate);
  }

  build() {
    Scroll() {
      Column({ space: 12 }) {
        Text('📈 温湿度曲线（最近 120 个采样点）')
          .fontSize(20)
          .fontWeight(FontWeight.Bold)
          .width('100%')

        EnvironmentChart()

        Column({ space: 6 }) {
          Text(`📊 最近数据统计（${envManager.tempHistory.length} 个采样点）`)
            .fontSize(18)
            .fontColor('#666666')
          this.statRow('🌡️ 温度范围',
            `${this.minOf(envManager.tempHistory).toFixed(1)} ~ ${this.maxOf(envManager.tempHistory).toFixed(1)} ℃`)
          this.statRow('💧 湿度范围',
            `${this.minOf(envManager.humiHistory).toFixed(1)} ~ ${this.maxOf(envManager.humiHistory).toFixed(1)} %`)
          this.statRow('🌡️ 温度均值', `${this.avgOf(envManager.tempHistory).toFixed(1)} ℃`)
          this.statRow('💧 湿度均值', `${this.avgOf(envManager.humiHistory).toFixed(1)} %`)
        }
        .padding(14)
        .borderRadius(12)
        .backgroundColor('#F5F7FA')
        .width('100%')

        Column({ space: 6 }) {
          this.statRow('🔔 告警次数', `${this.alarmCount()} 次`)
          this.statRow('🧭 当前状态', this.statusText())
        }
        .padding(14)
        .borderRadius(12)
        .backgroundColor('#F5F7FA')
        .width('100%')
      }
      .padding(16)
    }
    .scrollBar(BarState.Off)
  }

  private minOf(data: number[]): number {
    return data.length > 0 ? Math.min(...data) : 0;
  }

  private maxOf(data: number[]): number {
    return data.length > 0 ? Math.max(...data) : 0;
  }

  private avgOf(data: number[]): number {
    if (data.length === 0) {
      return 0;
    }
    let sum = 0;
    for (const v of data) {
      sum += v;
    }
    return sum / data.length;
  }

  private alarmCount(): number {
    let n = 0;
    for (const r of envManager.alarmsList()) {
      if (r.type !== 'recovered') {
        n++;
      }
    }
    return n;
  }

  private statusText(): string {
    const level: string = envManager.state.envLevel;
    if (level === 'alarm') {
      return '告警未解除';
    }
    if (level === 'offline') {
      return '节点离线';
    }
    if (level === 'watch') {
      return '注意（接近阈值）';
    }
    return '正常';
  }

  @Builder
  statRow(label: string, value: string) {
    Row() {
      Text(label).fontSize(18).fontColor('#666666')
      Blank()
      Text(value).fontSize(18).fontWeight(FontWeight.Medium)
    }
    .width('100%')
  }
}
