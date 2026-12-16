import ohmykitty from 'libohmykitty_ohos.so';

/**
 * Sprint 4C: Precision 4-Way Cursor Trackpad Overlay.
 *
 * Slide one finger across the frosted pad like a laptop trackpad to move the terminal cursor
 * precisely (left/right/up/down) inside long shell commands, Neovim buffers, or AI CLI inputs.
 */
@Component
export struct CursorTrackpad {
  @Prop bottomOffsetVp: number = 78;
  onClose: () => void = () => {};

  @State fineMode: boolean = false;
  @State lastDirHint: string = '四向滑动精准移动光标';

  private lastX: number = 0;
  private lastY: number = 0;
  private accumX: number = 0;
  private accumY: number = 0;

  private stepX(): number {
    return this.fineMode ? 24 : 14;
  }

  private stepY(): number {
    return this.fineMode ? 26 : 16;
  }

  private emitArrow(dir: 'up' | 'down' | 'left' | 'right'): void {
    if (dir === 'up') {
      ohmykitty.sendRawBytes([0x1b, 0x5b, 0x41]);
      this.lastDirHint = '↑ 上移';
    } else if (dir === 'down') {
      ohmykitty.sendRawBytes([0x1b, 0x5b, 0x42]);
      this.lastDirHint = '↓ 下移';
    } else if (dir === 'right') {
      ohmykitty.sendRawBytes([0x1b, 0x5b, 0x43]);
      this.lastDirHint = '→ 右移';
    } else {
      ohmykitty.sendRawBytes([0x1b, 0x5b, 0x44]);
      this.lastDirHint = '← 左移';
    }
  }

  build() {
    Column({ space: 6 }) {
      // Top mini bar: Home / End / DelWord / Sensitivity / Close
      Row({ space: 5 }) {
        Text('⊹ 触控光标板')
          .fontColor('#94E2D5')
          .fontSize(10)
          .fontWeight(FontWeight.Medium)
        Blank()
        Button('行首', { type: ButtonType.Normal, stateEffect: false })
          .height(22)
          .padding({ left: 7, right: 7 })
          .fontSize(10)
          .fontColor('#CDD6F4')
          .backgroundColor('#242638')
          .borderRadius(6)
          .onClick(() => ohmykitty.sendRawBytes([0x01]))
        Button('行尾', { type: ButtonType.Normal, stateEffect: false })
          .height(22)
          .padding({ left: 7, right: 7 })
          .fontSize(10)
          .fontColor('#CDD6F4')
          .backgroundColor('#242638')
          .borderRadius(6)
          .onClick(() => ohmykitty.sendRawBytes([0x05]))
        Button('删词', { type: ButtonType.Normal, stateEffect: false })
          .height(22)
          .padding({ left: 7, right: 7 })
          .fontSize(10)
          .fontColor('#F9E2AF')
          .backgroundColor('#29241A')
          .borderRadius(6)
          .onClick(() => ohmykitty.sendRawBytes([0x17]))
        Button(this.fineMode ? '精细' : '标准', { type: ButtonType.Normal, stateEffect: false })
          .height(22)
          .padding({ left: 7, right: 7 })
          .fontSize(10)
          .fontColor(this.fineMode ? '#11111B' : '#94E2D5')
          .backgroundColor(this.fineMode ? '#94E2D5' : '#18292E')
          .borderRadius(6)
          .onClick(() => { this.fineMode = !this.fineMode; })
        Button('✕', { type: ButtonType.Normal, stateEffect: false })
          .width(22)
          .height(22)
          .padding(0)
          .fontSize(10)
          .fontColor('#9399B2')
          .backgroundColor('#242638')
          .borderRadius(6)
          .onClick(() => this.onClose())
      }
      .width('100%')

      // Interactive Touchpad Surface
      Stack({ alignContent: Alignment.Center }) {
        Column({ space: 4 }) {
          Text('▲')
            .fontColor('#45475A')
            .fontSize(10)
          Row({ space: 28 }) {
            Text('◀')
              .fontColor('#45475A')
              .fontSize(10)
            Text(this.lastDirHint)
              .fontColor('#A6ADC8')
              .fontSize(11)
              .fontFamily('monospace')
            Text('▶')
              .fontColor('#45475A')
              .fontSize(10)
          }
          Text('▼')
            .fontColor('#45475A')
            .fontSize(10)
        }
      }
      .width('100%')
      .height(82)
      .backgroundColor('#E011121B')
      .border({ width: 1, color: '#3B4E75', radius: 10 })
      .gesture(
        PanGesture({ fingers: 1, direction: PanDirection.All, distance: 2 })
          .onActionStart((event: GestureEvent) => {
            this.lastX = event.offsetX;
            this.lastY = event.offsetY;
            this.accumX = 0;
            this.accumY = 0;
          })
          .onActionUpdate((event: GestureEvent) => {
            const dx = event.offsetX - this.lastX;
            const dy = event.offsetY - this.lastY;
            this.lastX = event.offsetX;
            this.lastY = event.offsetY;
            this.accumX += dx;
            this.accumY += dy;

            const sx = this.stepX();
            while (this.accumX >= sx) {
              this.emitArrow('right');
              this.accumX -= sx;
            }
            while (this.accumX <= -sx) {
              this.emitArrow('left');
              this.accumX += sx;
            }

            const sy = this.stepY();
            while (this.accumY >= sy) {
              this.emitArrow('down');
              this.accumY -= sy;
            }
            while (this.accumY <= -sy) {
              this.emitArrow('up');
              this.accumY += sy;
            }
          })
          .onActionEnd(() => {
            this.accumX = 0;
            this.accumY = 0;
          })
      )
    }
    .width('86%')
    .constraintSize({ maxWidth: 420 })
    .padding(8)
    .position({ x: '50%', y: '100%' })
    .markAnchor({ x: '50%', y: 126 + this.bottomOffsetVp })
    .backgroundColor('#EE181825')
    .border({ width: 1.2, color: '#45475A', radius: 13 })
    .shadow({ radius: 18, color: '#99000000', offsetX: 0, offsetY: 6 })
  }
}
