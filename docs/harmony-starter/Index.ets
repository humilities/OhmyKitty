import ohmykitty from 'libohmykitty_ohos.so';

interface VirtualKey {
  label: string;
  bytes?: number[];
  modifier?: 'ctrl' | 'alt';
}

@Entry
@Component
struct Index {
  @State ctrlActive: boolean = false;
  @State altActive: boolean = false;
  @State imeBuffer: string = '';
  @State showConnectBar: boolean = false;
  @State host: string = '';
  @State port: string = '22';
  @State username: string = 'root';
  @State password: string = '';
  @State activeTarget: string = 'local';
  @State fontSizePx: number = 36;
  @State showKeyBar: boolean = true;

  private lastPanY: number = 0;

  private readonly keys: VirtualKey[] = [
    { label: 'ESC', bytes: [0x1b] },
    { label: 'TAB', bytes: [0x09] },
    { label: 'CTRL', modifier: 'ctrl' },
    { label: 'ALT', modifier: 'alt' },
    { label: '^C', bytes: [0x03] },
    { label: '↑', bytes: [0x1b, 0x5b, 0x41] },
    { label: '↓', bytes: [0x1b, 0x5b, 0x42] },
    { label: '←', bytes: [0x1b, 0x5b, 0x44] },
    { label: '→', bytes: [0x1b, 0x5b, 0x43] },
    { label: '|', bytes: [0x7c] },
    { label: '/', bytes: [0x2f] },
    { label: '-', bytes: [0x2d] },
    { label: '~', bytes: [0x7e] },
    { label: '⌫', bytes: [0x7f] },
    { label: '↵', bytes: [0x0d] },
  ];

  private focusIme(): void {
    try {
      this.getUIContext().getFocusController().requestFocus('ohmykitty_ime');
    } catch (_) {
      // Fallback if focus controller unavailable
    }
  }

  private dispatchCommittedText(text: string): void {
    if (!text) {
      return;
    }
    if (this.ctrlActive && text.length === 1) {
      const code = text.toLowerCase().charCodeAt(0);
      if (code >= 97 && code <= 122) {
        ohmykitty.sendRawBytes([code - 96]);
        this.ctrlActive = false;
        return;
      }
    }
    if (this.altActive) {
      ohmykitty.sendRawBytes([0x1b]);
      this.altActive = false;
    }
    ohmykitty.sendInput(text);
  }

  private onVirtualKeyClick(key: VirtualKey): void {
    if (key.modifier === 'ctrl') {
      this.ctrlActive = !this.ctrlActive;
      return;
    }
    if (key.modifier === 'alt') {
      this.altActive = !this.altActive;
      return;
    }
    if (key.bytes) {
      ohmykitty.sendRawBytes(key.bytes);
    }
  }

  private adjustFontSize(delta: number): void {
    this.fontSizePx = Math.min(64, Math.max(22, this.fontSizePx + delta));
    ohmykitty.setFontSize(this.fontSizePx);
  }

  build() {
    Stack({ alignContent: Alignment.TopEnd }) {
      // Hidden 1x1 IME proxy so tapping the terminal summons system keyboard without stealing screen space
      TextInput({ text: this.imeBuffer })
        .id('ohmykitty_ime')
        .width(1)
        .height(1)
        .opacity(0)
        .enterKeyType(EnterKeyType.Send)
        .onChange((val: string) => {
          if (val.length > 0) {
            this.dispatchCommittedText(val);
            this.imeBuffer = '';
          }
        })
        .onSubmit(() => {
          ohmykitty.sendRawBytes([0x0d]);
          this.focusIme();
        })

      // Layer 1: Fullscreen Borderless Terminal + Optional Slim Accessory Strip
      Column() {
        XComponent({
          id: 'ohmykitty_surface',
          type: XComponentType.SURFACE,
          libraryname: 'ohmykitty_ohos'
        })
          .layoutWeight(1)
          .width('100%')
          .onClick(() => {
            if (this.showConnectBar) {
              this.showConnectBar = false;
            } else {
              this.focusIme();
            }
          })
          .gesture(
            GestureGroup(GestureMode.Parallel,
              PinchGesture({ fingers: 2 })
                .onActionUpdate((event: GestureEvent) => {
                  const next = Math.min(64, Math.max(22, this.fontSizePx * (event.scale > 1 ? 1.015 : 0.985)));
                  this.fontSizePx = next;
                  ohmykitty.setFontSize(this.fontSizePx);
                }),
              PanGesture({ fingers: 1, direction: PanDirection.Vertical })
                .onActionStart((event: GestureEvent) => {
                  this.lastPanY = event.offsetY;
                })
                .onActionUpdate((event: GestureEvent) => {
                  const dy = event.offsetY - this.lastPanY;
                  const step = 18;
                  if (Math.abs(dy) >= step) {
                    const lines = Math.trunc(dy / step);
                    ohmykitty.scrollLines(lines);
                    this.lastPanY = event.offsetY;
                  }
                })
            )
          )

        // Single ultra-compact keycap strip (36vp total)
        if (this.showKeyBar) {
          Row({ space: 4 }) {
            Button('⌨', { type: ButtonType.Normal })
              .height(28)
              .width(34)
              .fontSize(13)
              .backgroundColor('#181825')
              .fontColor('#89B4FA')
              .border({ width: 1, color: '#313244', radius: 6 })
              .onClick(() => this.focusIme())

            Scroll() {
              Row({ space: 4 }) {
                ForEach(this.keys, (k: VirtualKey) => {
                  Button(k.label, { type: ButtonType.Normal })
                    .height(28)
                    .padding({ left: 9, right: 9 })
                    .fontSize(11)
                    .fontFamily('monospace')
                    .fontWeight(FontWeight.Medium)
                    .backgroundColor(
                      (k.modifier === 'ctrl' && this.ctrlActive) || (k.modifier === 'alt' && this.altActive)
                        ? '#89B4FA'
                        : '#181825'
                    )
                    .fontColor(
                      (k.modifier === 'ctrl' && this.ctrlActive) || (k.modifier === 'alt' && this.altActive)
                        ? '#11111B'
                        : '#CDD6F4'
                    )
                    .border({
                      width: 1,
                      color: (k.modifier === 'ctrl' && this.ctrlActive) || (k.modifier === 'alt' && this.altActive)
                        ? '#89B4FA'
                        : '#313244',
                      radius: 6
                    })
                    .onClick(() => this.onVirtualKeyClick(k))
                })
              }
            }
            .scrollable(ScrollDirection.Horizontal)
            .scrollBar(BarState.Off)
            .layoutWeight(1)
          }
          .width('100%')
          .height(36)
          .padding({ left: 6, right: 6 })
          .backgroundColor('#181825')
          .border({ width: { top: 1 }, color: '#262637' })
        }
      }
      .width('100%')
      .height('100%')
      .backgroundColor('#1E1E2E')

      // Layer 2: Translucent Floating Top-Right Control Pill (zero permanent header bar!)
      Row({ space: 6 }) {
        Circle({ width: 6, height: 6 })
          .fill(this.activeTarget === 'local' ? '#A6E3A1' : '#89B4FA')

        Text(this.activeTarget)
          .fontColor('#BAC2DE')
          .fontSize(11)
          .fontFamily('monospace')
          .maxLines(1)
          .constraintSize({ maxWidth: 110 })
          .textOverflow({ overflow: TextOverflow.Ellipsis })

        Text('A-')
          .fontColor('#9399B2')
          .fontSize(11)
          .padding({ left: 4, right: 4, top: 2, bottom: 2 })
          .onClick(() => this.adjustFontSize(-3))

        Text('A+')
          .fontColor('#9399B2')
          .fontSize(11)
          .padding({ left: 4, right: 4, top: 2, bottom: 2 })
          .onClick(() => this.adjustFontSize(3))

        Text(this.showConnectBar ? '✕' : 'SSH')
          .fontColor('#89B4FA')
          .fontSize(11)
          .fontWeight(FontWeight.Medium)
          .padding({ left: 4, right: 2, top: 2, bottom: 2 })
          .onClick(() => {
            this.showConnectBar = !this.showConnectBar;
          })
      }
      .height(28)
      .padding({ left: 10, right: 10 })
      .margin({ top: 6, right: 10 })
      .backgroundColor('#CC11111B')
      .border({ width: 1, color: '#313244', radius: 14 })

      // Layer 3: Floating Frosted SSH Connection Card
      if (this.showConnectBar) {
        Column({ space: 8 }) {
          Row({ space: 8 }) {
            TextInput({ placeholder: 'Host / IP', text: this.host })
              .layoutWeight(3)
              .height(34)
              .fontSize(13)
              .fontColor('#CDD6F4')
              .placeholderColor('#6C7086')
              .backgroundColor('#1E1E2E')
              .border({ width: 1, color: '#313244', radius: 6 })
              .onChange((v) => { this.host = v; })

            TextInput({ placeholder: '22', text: this.port })
              .layoutWeight(1)
              .height(34)
              .fontSize(13)
              .fontColor('#CDD6F4')
              .backgroundColor('#1E1E2E')
              .border({ width: 1, color: '#313244', radius: 6 })
              .onChange((v) => { this.port = v; })
          }

          Row({ space: 8 }) {
            TextInput({ placeholder: 'User', text: this.username })
              .layoutWeight(1)
              .height(34)
              .fontSize(13)
              .fontColor('#CDD6F4')
              .placeholderColor('#6C7086')
              .backgroundColor('#1E1E2E')
              .border({ width: 1, color: '#313244', radius: 6 })
              .onChange((v) => { this.username = v; })

            TextInput({ placeholder: 'Password', text: this.password })
              .type(InputType.Password)
              .layoutWeight(1)
              .height(34)
              .fontSize(13)
              .fontColor('#CDD6F4')
              .placeholderColor('#6C7086')
              .backgroundColor('#1E1E2E')
              .border({ width: 1, color: '#313244', radius: 6 })
              .onChange((v) => { this.password = v; })

            Button('Connect', { type: ButtonType.Normal })
              .height(34)
              .padding({ left: 12, right: 12 })
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .backgroundColor('#A6E3A1')
              .fontColor('#11111B')
              .borderRadius(6)
              .onClick(() => {
                const h = this.host.trim();
                const u = this.username.trim() || 'root';
                if (h.length > 0) {
                  ohmykitty.connectSsh(h, parseInt(this.port, 10) || 22, u, this.password);
                  this.activeTarget = `${u}@${h}`;
                  this.showConnectBar = false;
                }
              })
          }
        }
        .width('92%')
        .margin({ top: 42, right: 14 })
        .padding(12)
        .backgroundColor('#F2181825')
        .border({ width: 1, color: '#45475A', radius: 10 })
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#1E1E2E')
  }
}
