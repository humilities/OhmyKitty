import ohmykitty from 'libohmykitty_ohos.so';

interface GpuMetricItem {
  name: string;
  util: number;
  memUsedMb: number;
  memTotalMb: number;
  tempC: number;
}

interface ServerStatsResponse {
  ok: boolean;
  hostname?: string;
  uptime?: string;
  loadAvg?: string;
  cpuCores?: number;
  memUsedMb?: number;
  memTotalMb?: number;
  diskUsed?: string;
  diskTotal?: string;
  diskPercent?: number;
  gpus?: GpuMetricItem[];
  error?: string;
}

/**
 * Sprint 4D: Lightweight read-only Remote Server Monitor Card.
 * Inspects Hostname, Uptime, Load Average, CPU Cores, RAM, Disk, and NVIDIA GPU metrics
 * over the SSH/Mosh exec side-channel without touching the interactive PTY.
 */
@Component
export struct ServerMonitorModal {
  @Prop isLandscape: boolean = false;
  @Prop hostLabel: string = '';

  onClose: () => void = () => {};

  @State loading: boolean = false;
  @State errorMsg: string = '';
  @State hostname: string = '';
  @State uptime: string = '';
  @State loadAvg: string = '';
  @State cpuCores: number = 0;
  @State memUsedMb: number = 0;
  @State memTotalMb: number = 0;
  @State diskUsed: string = '';
  @State diskTotal: string = '';
  @State diskPercent: number = 0;
  @State gpus: GpuMetricItem[] = [];

  aboutToAppear(): void {
    this.refreshStats();
  }

  private memPercent(): number {
    if (this.memTotalMb <= 0) {
      return 0;
    }
    return Math.min(100, Math.round((this.memUsedMb * 100) / this.memTotalMb));
  }

  private usageColor(pct: number): string {
    if (pct >= 85) {
      return '#F38BA8';
    }
    if (pct >= 65) {
      return '#F9E2AF';
    }
    return '#A6E3A1';
  }

  private formatMemGb(mb: number): string {
    if (mb >= 1024) {
      return `${(mb / 1024).toFixed(1)} GB`;
    }
    return `${mb} MB`;
  }

  private refreshStats(): void {
    this.loading = true;
    this.errorMsg = '';
    setTimeout(() => {
      try {
        const raw = ohmykitty.serverInspectStats();
        const res = JSON.parse(raw) as ServerStatsResponse;
        if (!res.ok) {
          this.errorMsg = res.error ?? '获取服务器状态失败（请确认已连接远端主机）';
          this.loading = false;
          return;
        }
        this.hostname = res.hostname ?? '';
        this.uptime = res.uptime ?? '';
        this.loadAvg = res.loadAvg ?? '';
        this.cpuCores = res.cpuCores ?? 0;
        this.memUsedMb = res.memUsedMb ?? 0;
        this.memTotalMb = res.memTotalMb ?? 0;
        this.diskUsed = res.diskUsed ?? '';
        this.diskTotal = res.diskTotal ?? '';
        this.diskPercent = res.diskPercent ?? 0;
        this.gpus = Array.isArray(res.gpus) ? res.gpus : [];
      } catch (err) {
        this.errorMsg = `状态采集异常: ${JSON.stringify(err)}`;
      }
      this.loading = false;
    }, 30);
  }

  @Builder
  private renderBar(label: string, rightText: string, pct: number, barColor: string) {
    Column({ space: 5 }) {
      Row() {
        Text(label)
          .fontColor('#CDD6F4')
          .fontSize(11)
          .fontWeight(FontWeight.Medium)
        Blank()
        Text(rightText)
          .fontColor('#9399B2')
          .fontSize(11)
          .fontFamily('monospace')
      }
      .width('100%')

      Stack({ alignContent: Alignment.Start }) {
        Row()
          .width('100%')
          .height(6)
          .backgroundColor('#11121B')
          .borderRadius(3)
        Row()
          .width(`${Math.max(2, Math.min(100, pct))}%`)
          .height(6)
          .backgroundColor(barColor)
          .borderRadius(3)
      }
      .width('100%')
      .height(6)
    }
    .width('100%')
    .padding(10)
    .backgroundColor('#1B1C2A')
    .border({ width: 1, color: '#282A3D', radius: 10 })
  }

  build() {
    Column({ space: 10 }) {
      // Header
      Row({ space: 8 }) {
        Column({ space: 2 }) {
          Row({ space: 6 }) {
            Text('服务器状态监控')
              .fontColor('#E2E8F8')
              .fontSize(14)
              .fontWeight(FontWeight.Bold)
            if (this.hostname.length > 0) {
              Text(this.hostname)
                .fontColor('#94E2D5')
                .fontSize(10)
                .fontFamily('monospace')
                .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                .backgroundColor('#1A2B2E')
                .borderRadius(5)
            }
          }
          if (this.hostLabel.length > 0 || this.uptime.length > 0) {
            Text(this.uptime.length > 0 ? `${this.hostLabel ? this.hostLabel + ' · ' : ''}${this.uptime}` : this.hostLabel)
              .fontColor('#7F849C')
              .fontSize(10)
              .fontFamily('monospace')
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Button(this.loading ? '采集中...' : '刷新', { type: ButtonType.Normal, stateEffect: false })
          .height(28)
          .padding({ left: 10, right: 10 })
          .fontSize(11)
          .fontColor('#89B4FA')
          .backgroundColor('#202B44')
          .border({ width: 1, color: '#3B4E75', radius: 7 })
          .onClick(() => {
            if (!this.loading) {
              this.refreshStats();
            }
          })

        Button('✕', { type: ButtonType.Normal, stateEffect: false })
          .width(28)
          .height(28)
          .padding(0)
          .fontSize(12)
          .fontColor('#9399B2')
          .backgroundColor('#242638')
          .borderRadius(7)
          .onClick(() => this.onClose())
      }
      .width('100%')

      if (this.errorMsg.length > 0) {
        Text(this.errorMsg)
          .fontColor('#F38BA8')
          .fontSize(11)
          .width('100%')
          .padding(10)
          .backgroundColor('#2A1A24')
          .border({ width: 1, color: '#5A2A3C', radius: 9 })
      } else if (this.loading && this.hostname.length === 0) {
        Text('正在通过 SSH 侧信道采集 CPU / 内存 / 磁盘 / GPU 状态...')
          .fontColor('#7F849C')
          .fontSize(11)
          .width('100%')
          .textAlign(TextAlign.Center)
          .padding({ top: 18, bottom: 18 })
      } else {
        Scroll() {
          Column({ space: 8 }) {
            // Load Avg + CPU Cores summary row
            Row({ space: 8 }) {
              Column({ space: 3 }) {
                Text('负载 (1 / 5 / 15m)')
                  .fontColor('#7F849C')
                  .fontSize(10)
                Text(this.loadAvg.length > 0 ? this.loadAvg : '--')
                  .fontColor('#89B4FA')
                  .fontSize(13)
                  .fontWeight(FontWeight.Medium)
                  .fontFamily('monospace')
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(2)
              .padding(10)
              .backgroundColor('#1B1C2A')
              .border({ width: 1, color: '#282A3D', radius: 10 })

              Column({ space: 3 }) {
                Text('CPU 核心')
                  .fontColor('#7F849C')
                  .fontSize(10)
                Text(this.cpuCores > 0 ? `${this.cpuCores} Cores` : '--')
                  .fontColor('#CBA6F7')
                  .fontSize(13)
                  .fontWeight(FontWeight.Medium)
                  .fontFamily('monospace')
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)
              .padding(10)
              .backgroundColor('#1B1C2A')
              .border({ width: 1, color: '#282A3D', radius: 10 })
            }
            .width('100%')

            // RAM
            if (this.memTotalMb > 0) {
              this.renderBar(
                `内存 (RAM) · ${this.memPercent()}%`,
                `${this.formatMemGb(this.memUsedMb)} / ${this.formatMemGb(this.memTotalMb)}`,
                this.memPercent(),
                this.usageColor(this.memPercent())
              )
            }

            // Root Disk
            if (this.diskTotal.length > 0) {
              this.renderBar(
                `根磁盘 (/) · ${this.diskPercent}%`,
                `${this.diskUsed} / ${this.diskTotal}`,
                this.diskPercent,
                this.usageColor(this.diskPercent)
              )
            }

            // NVIDIA GPUs (only shown when detected on host)
            if (this.gpus.length > 0) {
              Column({ space: 6 }) {
                Text(`GPU 加速卡 (${this.gpus.length})`)
                  .fontColor('#CBA6F7')
                  .fontSize(10)
                  .fontWeight(FontWeight.Medium)
                  .width('100%')

                ForEach(this.gpus, (gpu: GpuMetricItem, idx: number) => {
                  Column({ space: 5 }) {
                    Row({ space: 6 }) {
                      Text(`#${idx} ${gpu.name}`)
                        .fontColor('#E2E8F8')
                        .fontSize(11)
                        .fontWeight(FontWeight.Medium)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                        .layoutWeight(1)
                      Text(`${gpu.tempC}°C`)
                        .fontColor(gpu.tempC >= 80 ? '#F38BA8' : '#F9E2AF')
                        .fontSize(10)
                        .fontFamily('monospace')
                      Text(`GPU ${gpu.util}%`)
                        .fontColor(this.usageColor(gpu.util))
                        .fontSize(10)
                        .fontFamily('monospace')
                        .fontWeight(FontWeight.Bold)
                    }
                    .width('100%')

                    Row() {
                      Text('显存 VRAM')
                        .fontColor('#7F849C')
                        .fontSize(10)
                      Blank()
                      Text(`${this.formatMemGb(gpu.memUsedMb)} / ${this.formatMemGb(gpu.memTotalMb)}`)
                        .fontColor('#9399B2')
                        .fontSize(10)
                        .fontFamily('monospace')
                    }
                    .width('100%')

                    Stack({ alignContent: Alignment.Start }) {
                      Row()
                        .width('100%')
                        .height(5)
                        .backgroundColor('#11121B')
                        .borderRadius(3)
                      Row()
                        .width(`${gpu.memTotalMb > 0 ? Math.max(2, Math.min(100, Math.round((gpu.memUsedMb * 100) / gpu.memTotalMb))) : 2}%`)
                        .height(5)
                        .backgroundColor('#CBA6F7')
                        .borderRadius(3)
                    }
                    .width('100%')
                    .height(5)
                  }
                  .width('100%')
                  .padding(9)
                  .backgroundColor('#1B1C2A')
                  .border({ width: 1, color: '#332C4A', radius: 10 })
                }, (g: GpuMetricItem, idx: number) => `gpu_${idx}_${g.name}_${g.util}_${g.memUsedMb}`)
              }
              .width('100%')
            }
          }
        }
        .align(Alignment.TopStart)
        .constraintSize({ maxHeight: this.isLandscape ? 230 : 380 })
      }
    }
    .width('92%')
    .constraintSize({ maxWidth: 500 })
    .padding(15)
    .backgroundColor('#F7131522')
    .border({ width: 1, color: '#30354D', radius: 18 })
    .shadow({ radius: 32, color: '#CC000000', offsetX: 0, offsetY: 12 })
  }
}
