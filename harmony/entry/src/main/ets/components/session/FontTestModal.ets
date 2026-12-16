import ohmykitty from 'libohmykitty_ohos.so';

/**
 * Sprint 4E: Font Alignment, Missing-Glyph Benchmark & Viewport Safe-Padding Calibration Modal.
 * Lets users inspect exact 2:1 CJK/ASCII alignment, Nerd Font icons, TrueColor gradients,
 * and fine-tune notch/cutout safe padding directly on their real device.
 */
@Component
export struct FontTestModal {
  @Prop fontSizePx: number = 36;
  @Prop safeTopPx: number = 0;
  @Prop safeSidePx: number = 0;
  @Prop formFactorLabel: string = '';
  @Prop isLandscape: boolean = false;

  onChangeFontSize: (nextPx: number) => void = () => {};
  onFit80Cols: () => void = () => {};
  onChangeSafePadding: (topPx: number, sidePx: number) => void = () => {};
  onRunTerminalBenchmark: () => void = () => {};
  onClose: () => void = () => {};

  private readonly topPresets: number[] = [0, 24, 48, 72, 96];
  private readonly sidePresets: number[] = [0, 24, 48, 72];

  build() {
    Column({ space: 10 }) {
      Row({ space: 8 }) {
        Column({ space: 2 }) {
          Text('字体对齐 · 缺字测试与视口边距')
            .fontColor('#E2E8F8')
            .fontSize(14)
            .fontWeight(FontWeight.Bold)
          Text(`当前形态：${this.formFactorLabel || (this.isLandscape ? '横屏' : '竖屏')} · JetBrains Mono NF + HarmonyOS Sans SC`)
            .fontColor('#7F849C')
            .fontSize(10)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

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

      Scroll() {
        Column({ space: 10 }) {
          // 1. Live Benchmark Trigger
          Column({ space: 7 }) {
            Text('终端内实景对齐测试（直接渲染至 GPU 画布，不向远端发送命令）')
              .fontColor('#CBA6F7')
              .fontSize(11)
              .fontWeight(FontWeight.Medium)
              .width('100%')

            Text('将输出 2:1 中英等宽竖线标尺、Box-Drawing 表格边框、Starship/LazyVim Nerd Font 图标、Emoji 宽字符与 24-bit TrueColor 渐变条。')
              .fontColor('#A6ADC8')
              .fontSize(10)
              .width('100%')

            Button('在终端运行对齐与缺字测试图', { type: ButtonType.Normal, stateEffect: false })
              .width('100%')
              .height(34)
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor('#11111B')
              .backgroundColor('#CBA6F7')
              .borderRadius(9)
              .onClick(() => {
                ohmykitty.runFontBenchmark();
                this.onRunTerminalBenchmark();
              })
          }
          .width('100%')
          .padding(10)
          .backgroundColor('#1B1C2A')
          .border({ width: 1, color: '#332C4A', radius: 11 })

          // 2. Font Size Fine-Tuning
          Column({ space: 6 }) {
            Row({ space: 6 }) {
              Text(`终端字号：${Math.round(this.fontSizePx)} px`)
                .fontColor('#CDD6F4')
                .fontSize(11)
                .fontFamily('monospace')
                .layoutWeight(1)

              Button('−2', { type: ButtonType.Normal, stateEffect: false })
                .height(26)
                .padding({ left: 9, right: 9 })
                .fontSize(11)
                .fontFamily('monospace')
                .fontColor('#E2E8F8')
                .backgroundColor('#242638')
                .borderRadius(6)
                .onClick(() => this.onChangeFontSize(Math.max(16, this.fontSizePx - 2)))

              Button('默认 36', { type: ButtonType.Normal, stateEffect: false })
                .height(26)
                .padding({ left: 8, right: 8 })
                .fontSize(10)
                .fontColor('#94E2D5')
                .backgroundColor('#18292E')
                .border({ width: 1, color: '#2F555D', radius: 6 })
                .onClick(() => this.onChangeFontSize(36))

              Button('+2', { type: ButtonType.Normal, stateEffect: false })
                .height(26)
                .padding({ left: 9, right: 9 })
                .fontSize(11)
                .fontFamily('monospace')
                .fontColor('#E2E8F8')
                .backgroundColor('#242638')
                .borderRadius(6)
                .onClick(() => this.onChangeFontSize(Math.min(64, this.fontSizePx + 2)))

              Button('80列', { type: ButtonType.Normal, stateEffect: false })
                .height(26)
                .padding({ left: 8, right: 8 })
                .fontSize(10)
                .fontColor('#89B4FA')
                .backgroundColor('#1E263D')
                .border({ width: 1, color: '#3B4E75', radius: 6 })
                .onClick(() => this.onFit80Cols())
            }
            .width('100%')
          }
          .width('100%')
          .padding(10)
          .backgroundColor('#1B1C2A')
          .border({ width: 1, color: '#282A3D', radius: 11 })

          // 3. Viewport Safe Padding (Notch / Punch-Hole / Foldable Edge Tuning)
          Column({ space: 8 }) {
            Text('挖孔 / 曲屏 / 折叠屏终端安全边距（物理像素 px）')
              .fontColor('#CDD6F4')
              .fontSize(11)
              .fontWeight(FontWeight.Medium)
              .width('100%')

            Row({ space: 5 }) {
              Text('顶部')
                .fontColor('#7F849C')
                .fontSize(10)
                .width(34)
              ForEach(this.topPresets, (px: number) => {
                Button(`${px}`, { type: ButtonType.Normal, stateEffect: false })
                  .layoutWeight(1)
                  .height(26)
                  .padding(0)
                  .fontSize(10)
                  .fontFamily('monospace')
                  .fontColor(this.safeTopPx === px ? '#11111B' : '#9399B2')
                  .backgroundColor(this.safeTopPx === px ? '#89B4FA' : '#161724')
                  .border({ width: 1, color: this.safeTopPx === px ? '#89B4FA' : '#2A2C3E', radius: 6 })
                  .onClick(() => this.onChangeSafePadding(px, this.safeSidePx))
              }, (px: number) => `top_${px}`)
            }
            .width('100%')

            Row({ space: 5 }) {
              Text('左右')
                .fontColor('#7F849C')
                .fontSize(10)
                .width(34)
              ForEach(this.sidePresets, (px: number) => {
                Button(`${px}`, { type: ButtonType.Normal, stateEffect: false })
                  .layoutWeight(1)
                  .height(26)
                  .padding(0)
                  .fontSize(10)
                  .fontFamily('monospace')
                  .fontColor(this.safeSidePx === px ? '#11111B' : '#9399B2')
                  .backgroundColor(this.safeSidePx === px ? '#94E2D5' : '#161724')
                  .border({ width: 1, color: this.safeSidePx === px ? '#94E2D5' : '#2A2C3E', radius: 6 })
                  .onClick(() => this.onChangeSafePadding(this.safeTopPx, px))
              }, (px: number) => `side_${px}`)
            }
            .width('100%')

            Text('提示：横屏遇前摄挖孔遮挡首列字符时，将「左右」调至 48 或 72px 即可完全避开。')
              .fontColor('#6C7086')
              .fontSize(9)
              .width('100%')
          }
          .width('100%')
          .padding(10)
          .backgroundColor('#1B1C2A')
          .border({ width: 1, color: '#282A3D', radius: 11 })
        }
      }
      .align(Alignment.TopStart)
      .constraintSize({ maxHeight: this.isLandscape ? 235 : 400 })
    }
    .width('92%')
    .constraintSize({ maxWidth: 500 })
    .padding(15)
    .backgroundColor('#F7131522')
    .border({ width: 1, color: '#30354D', radius: 18 })
    .shadow({ radius: 32, color: '#CC000000', offsetX: 0, offsetY: 12 })
  }
}
