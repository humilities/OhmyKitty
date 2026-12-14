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
  ];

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
    Column() {
      // Minimalist Kitty-style top session bar
      Row({ space: 8 }) {
        Circle({ width: 7, height: 7 })
          .fill(this.activeTarget === 'local' ? '#A6E3A1' : '#89B4FA')

        Text('ohmykitty')
          .fontColor('#CDD6F4')
          .fontSize(13)
          .fontWeight(FontWeight.Bold)
          .fontFamily('monospace')

        Text(this.activeTarget)
          .fontColor('#6C7086')
          .fontSize(11)
          .fontFamily('monospace')
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)

        Button('A-', { type: ButtonType.Normal })
          .height(26)
          .padding({ left: 8, right: 8 })
          .fontSize(11)
          .fontColor('#BAC2DE')
          .backgroundColor('#1E1E2E')
          .border({ width: 1, color: '#313244', radius: 6 })
          .onClick(() => this.adjustFontSize(-3))

        Button('A+', { type: ButtonType.Normal })
          .height(26)
          .padding({ left: 8, right: 8 })
          .fontSize(11)
          .fontColor('#BAC2DE')
          .backgroundColor('#1E1E2E')
          .border({ width: 1, color: '#313244', radius: 6 })
          .onClick(() => this.adjustFontSize(3))

        Button(this.showConnectBar ? 'Close' : 'SSH', { type: ButtonType.Normal })
          .height(26)
          .padding({ left: 10, right: 10 })
          .fontSize(11)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.showConnectBar ? '#11111B' : '#89B4FA')
          .backgroundColor(this.showConnectBar ? '#89B4FA' : '#1E1E2E')
          .border({ width: 1, color: '#313244', radius: 6 })
          .onClick(() => {
            this.showConnectBar = !this.showConnectBar;
          })
      }
      .width('100%')
      .height(40)
      .padding({ left: 12, right: 12 })
      .backgroundColor('#11111B')
      .border({ width: { bottom: 1 }, color: '#262637' })

      // Collapsible SSH Connection Drawer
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
        .width('100%')
        .padding({ left: 12, right: 12, top: 8, bottom: 10 })
        .backgroundColor('#181825')
        .border({ width: { bottom: 1 }, color: '#313244' })
      }

      // Main OpenGL ES 3.0 Terminal Canvas
      Stack() {
        XComponent({
          id: 'ohmykitty_surface',
          type: XComponentType.SURFACE,
          libraryname: 'ohmykitty_ohos'
        })
          .width('100%')
          .height('100%')
          .gesture(
            PinchGesture({ fingers: 2 })
              .onActionUpdate((event: GestureEvent) => {
                const next = Math.min(64, Math.max(22, this.fontSizePx * (event.scale > 1 ? 1.015 : 0.985)));
                this.fontSizePx = next;
                ohmykitty.setFontSize(this.fontSizePx);
              })
          )
      }
      .layoutWeight(1)
      .width('100%')
      .backgroundColor('#1E1E2E')

      // Bottom Sleek Keycap Accessory Dock
      Column({ space: 6 }) {
        Scroll() {
          Row({ space: 5 }) {
            ForEach(this.keys, (k: VirtualKey) => {
              Button(k.label, { type: ButtonType.Normal })
                .height(30)
                .padding({ left: 10, right: 10 })
                .fontSize(11)
                .fontFamily('monospace')
                .fontWeight(FontWeight.Medium)
                .backgroundColor(
                  (k.modifier === 'ctrl' && this.ctrlActive) || (k.modifier === 'alt' && this.altActive)
                    ? '#89B4FA'
                    : '#1E1E2E'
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
          .padding({ left: 10, right: 10 })
        }
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
        .width('100%')

        Row({ space: 6 }) {
          TextInput({ placeholder: 'Type command / 中文...', text: this.imeBuffer })
            .layoutWeight(1)
            .height(34)
            .fontSize(13)
            .fontColor('#CDD6F4')
            .placeholderColor('#6C7086')
            .backgroundColor('#1E1E2E')
            .border({ width: 1, color: '#313244', radius: 6 })
            .enterKeyType(EnterKeyType.Send)
            .onChange((val: string) => {
              if (val.length > 0) {
                this.dispatchCommittedText(val);
                this.imeBuffer = '';
              }
            })
            .onSubmit(() => {
              ohmykitty.sendRawBytes([0x0d]);
            })

          Button('⌫', { type: ButtonType.Normal })
            .height(34)
            .width(42)
            .fontSize(14)
            .backgroundColor('#1E1E2E')
            .fontColor('#F38BA8')
            .border({ width: 1, color: '#313244', radius: 6 })
            .onClick(() => {
              ohmykitty.sendRawBytes([0x7f]);
            })

          Button('↵', { type: ButtonType.Normal })
            .height(34)
            .width(42)
            .fontSize(14)
            .backgroundColor('#1E1E2E')
            .fontColor('#A6E3A1')
            .border({ width: 1, color: '#313244', radius: 6 })
            .onClick(() => {
              ohmykitty.sendRawBytes([0x0d]);
            })
        }
        .width('100%')
        .padding({ left: 10, right: 10 })
      }
      .width('100%')
      .padding({ top: 7, bottom: 8 })
      .backgroundColor('#11111B')
      .border({ width: { top: 1 }, color: '#262637' })
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#11111B')
  }
}
