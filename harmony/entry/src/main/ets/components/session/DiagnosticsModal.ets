import ohmykitty from 'libohmykitty_ohos.so';

interface PerfStatsPayload {
  engineVersion?: string;
  frameCount?: number;
  lastFrameMs?: number;
  avgFrameMs?: number;
  maxFrameMs?: number;
  viewportW?: number;
  viewportH?: number;
  cols?: number;
  rows?: number;
  cellW?: number;
  cellH?: number;
  fontPx?: number;
  tabCount?: number;
  paneCount?: number;
  uptimeSecs?: number;
}

interface RegressionCheckItem {
  id: string;
  title: string;
}

const REGRESSION_ITEMS: RegressionCheckItem[] = [
  { id: 'T01', title: '中文长句与 AI Prompt 多行编辑、加密草稿恢复' },
  { id: 'T02', title: 'Ctrl 三态锁定、方向键/BS 长按连发、光标触控板' },
  { id: 'T03', title: '回滚全文搜索（正则/中文/最近错误/过滤日志视图）' },
  { id: 'T04', title: '长按划词操作栏 + 双击路径/URL/IP/Commit/JSON/色块' },
  { id: 'T05', title: '多行粘贴安全预览与按窗格 Bracketed Paste' },
  { id: 'T06', title: 'SSH / Mosh 5 态连接、断线保画与自动重连' },
  { id: 'T07', title: '纯 Rust ProxyJump (-J) 跳板机与 ~/.ssh/config 导入' },
  { id: 'T08', title: 'tmux 图形化会话、只读旁观与桌面尺寸保护' },
  { id: 'T09', title: 'AI 工作台扫描、一键进入、Git Diff 审查与传图' },
  { id: 'T10', title: 'SFTP OSC 7 联动、新建/改名/删除/上传与冲突 Diff' },
  { id: 'T11', title: '端口转发活跃列表、停止与 localhost:PORT 一键预览' },
  { id: 'T12', title: '分屏拖动比例、交换窗格、广播自动跳过 PROD' },
];

/**
 * Sprint 4E: Live GPU Performance Telemetry & Real-Device Regression Verification Console.
 */
@Component
export struct DiagnosticsModal {
  @Prop formFactorLabel: string = '';
  @Prop isLandscape: boolean = false;

  onCopyReport: (reportText: string) => void = () => {};
  onClose: () => void = () => {};

  @State stats: PerfStatsPayload = {};
  @State checkedIds: string[] = [];

  aboutToAppear(): void {
    this.refresh();
  }

  private refresh(): void {
    try {
      const raw = ohmykitty.getPerfStats();
      this.stats = JSON.parse(raw) as PerfStatsPayload;
    } catch (_) {
      this.stats = {};
    }
  }

  private frameLatencyColor(ms: number): string {
    if (ms <= 8.33) {
      return '#A6E3A1';
    }
    if (ms <= 16.67) {
      return '#F9E2AF';
    }
    return '#F38BA8';
  }

  private toggleCheck(id: string): void {
    const idx = this.checkedIds.indexOf(id);
    if (idx >= 0) {
      this.checkedIds = this.checkedIds.filter((x: string): boolean => x !== id);
    } else {
      this.checkedIds = [...this.checkedIds, id];
    }
  }

  private buildTextReport(): string {
    const lines: string[] = [
      `# OhmyKitty 真机性能与回归自检快照`,
      `- 引擎版本: v${this.stats.engineVersion ?? '0.1.0'}`,
      `- 设备形态: ${this.formFactorLabel}`,
      `- 渲染分辨率: ${this.stats.viewportW ?? 0} × ${this.stats.viewportH ?? 0} px`,
      `- 终端网格: ${this.stats.cols ?? 0} × ${this.stats.rows ?? 0} (字号 ${this.stats.fontPx ?? 0}px, 单元 ${this.stats.cellW ?? 0}×${this.stats.cellH ?? 0}px)`,
      `- GPU 帧统计: 总帧数 ${this.stats.frameCount ?? 0} | 最近 ${this.stats.lastFrameMs ?? 0}ms | 平均 ${this.stats.avgFrameMs ?? 0}ms | 峰值 ${this.stats.maxFrameMs ?? 0}ms`,
      `- 标签/窗格: ${this.stats.tabCount ?? 1} Tabs / ${this.stats.paneCount ?? 1} Panes | 运行 ${this.stats.uptimeSecs ?? 0}s`,
      `- 已勾选回归项: ${this.checkedIds.length}/${REGRESSION_ITEMS.length} (${this.checkedIds.join(', ') || '无'})`,
    ];
    return lines.join('\n');
  }

  build() {
    Column({ space: 10 }) {
      Row({ space: 8 }) {
        Column({ space: 2 }) {
          Text('GPU 性能诊断与真机回归清单')
            .fontColor('#E2E8F8')
            .fontSize(14)
            .fontWeight(FontWeight.Bold)
          Text(`OhmyKitty v${this.stats.engineVersion ?? '0.1.0'} · ${this.formFactorLabel || 'HarmonyOS'}`)
            .fontColor('#7F849C')
            .fontSize(10)
            .fontFamily('monospace')
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Button('刷新', { type: ButtonType.Normal, stateEffect: false })
          .height(26)
          .padding({ left: 9, right: 9 })
          .fontSize(10)
          .fontColor('#89B4FA')
          .backgroundColor('#1E263D')
          .border({ width: 1, color: '#3B4E75', radius: 6 })
          .onClick(() => this.refresh())

        Button('复制报告', { type: ButtonType.Normal, stateEffect: false })
          .height(26)
          .padding({ left: 9, right: 9 })
          .fontSize(10)
          .fontColor('#11111B')
          .backgroundColor('#A6E3A1')
          .borderRadius(6)
          .onClick(() => this.onCopyReport(this.buildTextReport()))

        Button('✕', { type: ButtonType.Normal, stateEffect: false })
          .width(26)
          .height(26)
          .padding(0)
          .fontSize(11)
          .fontColor('#9399B2')
          .backgroundColor('#242638')
          .borderRadius(6)
          .onClick(() => this.onClose())
      }
      .width('100%')

      Scroll() {
        Column({ space: 8 }) {
          // Live GPU Telemetry Grid
          Row({ space: 6 }) {
            Column({ space: 2 }) {
              Text('平均帧耗')
                .fontColor('#7F849C')
                .fontSize(9)
              Text(`${this.stats.avgFrameMs ?? 0} ms`)
                .fontColor(this.frameLatencyColor(this.stats.avgFrameMs ?? 0))
                .fontSize(13)
                .fontWeight(FontWeight.Bold)
                .fontFamily('monospace')
            }
            .layoutWeight(1)
            .padding(8)
            .backgroundColor('#1B1C2A')
            .border({ width: 1, color: '#282A3D', radius: 9 })

            Column({ space: 2 }) {
              Text('最近 / 峰值')
                .fontColor('#7F849C')
                .fontSize(9)
              Text(`${this.stats.lastFrameMs ?? 0} / ${this.stats.maxFrameMs ?? 0}ms`)
                .fontColor('#89B4FA')
                .fontSize(11)
                .fontWeight(FontWeight.Medium)
                .fontFamily('monospace')
            }
            .layoutWeight(1)
            .padding(8)
            .backgroundColor('#1B1C2A')
            .border({ width: 1, color: '#282A3D', radius: 9 })

            Column({ space: 2 }) {
              Text('渲染总帧数')
                .fontColor('#7F849C')
                .fontSize(9)
              Text(`${this.stats.frameCount ?? 0}`)
                .fontColor('#CBA6F7')
                .fontSize(13)
                .fontWeight(FontWeight.Bold)
                .fontFamily('monospace')
            }
            .layoutWeight(1)
            .padding(8)
            .backgroundColor('#1B1C2A')
            .border({ width: 1, color: '#282A3D', radius: 9 })
          }
          .width('100%')

          Text(
            `画布 ${this.stats.viewportW ?? 0}×${this.stats.viewportH ?? 0}px · 网格 ${this.stats.cols ?? 0}×${this.stats.rows ?? 0} · 单元 ${this.stats.cellW ?? 0}×${this.stats.cellH ?? 0}px · ${this.stats.tabCount ?? 1} Tab / ${this.stats.paneCount ?? 1} Pane`
          )
            .fontColor('#9399B2')
            .fontSize(10)
            .fontFamily('monospace')
            .width('100%')
            .padding(8)
            .backgroundColor('#11121B')
            .border({ width: 1, color: '#282A3D', radius: 8 })

          // Interactive T01-T12 checklist
          Text(`发布前真机自检（已通过 ${this.checkedIds.length}/${REGRESSION_ITEMS.length}）`)
            .fontColor('#F9E2AF')
            .fontSize(10)
            .fontWeight(FontWeight.Medium)
            .width('100%')

          ForEach(REGRESSION_ITEMS, (item: RegressionCheckItem) => {
            Row({ space: 8 }) {
              Text(this.checkedIds.indexOf(item.id) >= 0 ? '☑' : '☐')
                .fontColor(this.checkedIds.indexOf(item.id) >= 0 ? '#A6E3A1' : '#6C7086')
                .fontSize(13)
              Text(item.id)
                .fontColor('#89B4FA')
                .fontSize(10)
                .fontFamily('monospace')
                .fontWeight(FontWeight.Bold)
              Text(item.title)
                .fontColor(this.checkedIds.indexOf(item.id) >= 0 ? '#A6E3A1' : '#CDD6F4')
                .fontSize(11)
                .layoutWeight(1)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            }
            .width('100%')
            .padding({ left: 8, right: 8, top: 6, bottom: 6 })
            .backgroundColor('#1B1C2A')
            .border({
              width: 1,
              color: this.checkedIds.indexOf(item.id) >= 0 ? '#355A3E' : '#282A3D',
              radius: 8
            })
            .onClick(() => this.toggleCheck(item.id))
          }, (it: RegressionCheckItem) => `${it.id}_${this.checkedIds.indexOf(it.id) >= 0}`)
        }
      }
      .align(Alignment.TopStart)
      .constraintSize({ maxHeight: this.isLandscape ? 230 : 390 })
    }
    .width('92%')
    .constraintSize({ maxWidth: 540 })
    .padding(15)
    .backgroundColor('#F7131522')
    .border({ width: 1, color: '#30354D', radius: 18 })
    .shadow({ radius: 32, color: '#CC000000', offsetX: 0, offsetY: 12 })
  }
}
