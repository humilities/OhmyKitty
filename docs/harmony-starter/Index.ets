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

  private lastPanY: number = 0;
  private imeController: TextInputController = new TextInputController();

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
    { label: 'BS', bytes: [0x7f] },
    { label: 'RET', bytes: [0x0d] },
  ];

  private summonKeyboard(): void {
    try {
      const fc = this.getUIContext().getFocusController();
      fc.clearFocus();
      fc.requestFocus('ohmykitty_ime');
    } catch (_) {
      // Fallback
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
    Stack({ alignContent: Alignment.TopCenter }) {
      // Nearly-invisible focusable IME proxy (opacity 0.01 ensures ArkUI reliably attaches soft keyboard)
      TextInput({ text: this.imeBuffer, controller: this.imeController })
        .id('ohmykitty_ime')
        .width(24)
        .height(24)
        .opacity(0.01)
        .focusable(true)
        .enableKeyboardOnFocus(true)
        .caretColor(Color.Transparent)
        .backgroundColor(Color.Transparent)
        .enterKeyType(EnterKeyType.Send)
        .onChange((val: string) => {
          if (val.length > 0) {
            this.dispatchCommittedText(val);
            this.imeBuffer = '';
          }
        })
        .onSubmit(() => {
          ohmykitty.sendRawBytes([0x0d]);
          this.summonKeyboard();
        })

      // Main 100% Fullscreen Terminal + Slim Bottom Keycap Bar
      Column() {
        XComponent({
          id: 'ohmykitty_surface',
          type: XComponentType.SURFACE,
          libraryname: 'ohmykitty_ohos'
        })
          .layoutWeight(1)
          .width('100%')
          .gesture(
            GestureGroup(GestureMode.Parallel,
              TapGesture({ count: 1 })
                .onAction(() => {
                  if (this.showConnectBar) {
                    this.showConnectBar = false;
                  } else {
                    this.summonKeyboard();
                  }
                }),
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

        // Ultra-slim single-row bottom bar (zero overlap with terminal canvas!)
        Row({ space: 4 }) {
          Button('SSH', { type: ButtonType.Normal })
            .height(28)
            .padding({ left: 8, right: 8 })
            .fontSize(11)
            .fontFamily('monospace')
            .fontWeight(FontWeight.Medium)
            .backgroundColor(this.showConnectBar ? '#89B4FA' : '#181825')
            .fontColor(this.showConnectBar ? '#11111B' : '#89B4FA')
            .border({ width: 1, color: '#313244', radius: 6 })
            .onClick(() => {
              this.showConnectBar = !this.showConnectBar;
            })

          Button('KB', { type: ButtonType.Normal })
            .height(28)
            .padding({ left: 8, right: 8 })
            .fontSize(11)
            .fontFamily('monospace')
            .fontWeight(FontWeight.Medium)
            .backgroundColor('#181825')
            .fontColor('#A6E3A1')
            .border({ width: 1, color: '#313244', radius: 6 })
            .onClick(() => this.summonKeyboard())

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
        .backgroundColor('#11111B')
        .border({ width: { top: 1 }, color: '#262637' })
      }
      .width('100%')
      .height('100%')
      .backgroundColor('#1E1E2E')

      // Floating Frosted SSH & Font Settings Drawer (only visible when SSH button tapped)
      if (this.showConnectBar) {
        Column({ space: 8 }) {
          Row({ space: 8 }) {
            Circle({ width: 6, height: 6 })
              .fill(this.activeTarget === 'local' ? '#A6E3A1' : '#89B4FA')
            Text(`OhmyKitty · ${this.activeTarget}`)
              .fontColor('#CDD6F4')
              .fontSize(12)
              .fontFamily('monospace')
              .layoutWeight(1)
            Button('A-', { type: ButtonType.Normal })
              .height(24)
              .padding({ left: 8, right: 8 })
              .fontSize(11)
              .fontColor('#BAC2DE')
              .backgroundColor('#1E1E2E')
              .border({ width: 1, color: '#313244', radius: 5 })
              .onClick(() => this.adjustFontSize(-3))
            Button('A+', { type: ButtonType.Normal })
              .height(24)
              .padding({ left: 8, right: 8 })
              .fontSize(11)
              .fontColor('#BAC2DE')
              .backgroundColor('#1E1E2E')
              .border({ width: 1, color: '#313244', radius: 5 })
              .onClick(() => this.adjustFontSize(3))
          }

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
        .margin({ top: 18 })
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
