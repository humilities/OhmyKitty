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
  @State fontSizePx: number = 42;

  private readonly keys: VirtualKey[] = [
    { label: 'ESC', bytes: [0x1b] },
    { label: 'TAB', bytes: [0x09] },
    { label: 'CTRL', modifier: 'ctrl' },
    { label: 'ALT', modifier: 'alt' },
    { label: '↑', bytes: [0x1b, 0x5b, 0x41] },
    { label: '↓', bytes: [0x1b, 0x5b, 0x42] },
    { label: '←', bytes: [0x1b, 0x5b, 0x44] },
    { label: '→', bytes: [0x1b, 0x5b, 0x43] },
    { label: '|', bytes: [0x7c] },
    { label: '/', bytes: [0x2f] },
    { label: '-', bytes: [0x2d] },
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

  build() {
    Column() {
      // Top minimal Kitty-style bar
      Row() {
        Text(`OhmyKitty v${ohmykitty.engineVersion()}`)
          .fontColor('#CDD6F4')
          .fontSize(14)
          .fontWeight(FontWeight.Medium)

        Blank()

        Button(this.showConnectBar ? 'Hide SSH' : 'SSH')
          .height(28)
          .fontSize(12)
          .backgroundColor('#313244')
          .fontColor('#89B4FA')
          .onClick(() => {
            this.showConnectBar = !this.showConnectBar;
          })
      }
      .width('100%')
      .height(40)
      .padding({ left: 12, right: 12 })
      .backgroundColor('#181825')

      // Collapsible Quick SSH Connection Panel
      if (this.showConnectBar) {
        Column({ space: 6 }) {
          Row({ space: 6 }) {
            TextInput({ placeholder: 'Host / IP', text: this.host })
              .layoutWeight(3)
              .height(34)
              .fontSize(13)
              .fontColor('#CDD6F4')
              .placeholderColor('#6C7086')
              .backgroundColor('#313244')
              .onChange((v) => { this.host = v; })
            TextInput({ placeholder: '22', text: this.port })
              .layoutWeight(1)
              .height(34)
              .fontSize(13)
              .fontColor('#CDD6F4')
              .backgroundColor('#313244')
              .onChange((v) => { this.port = v; })
          }
          Row({ space: 6 }) {
            TextInput({ placeholder: 'User', text: this.username })
              .layoutWeight(1)
              .height(34)
              .fontSize(13)
              .fontColor('#CDD6F4')
              .backgroundColor('#313244')
              .onChange((v) => { this.username = v; })
            TextInput({ placeholder: 'Password', text: this.password })
              .type(InputType.Password)
              .layoutWeight(1)
              .height(34)
              .fontSize(13)
              .fontColor('#CDD6F4')
              .backgroundColor('#313244')
              .onChange((v) => { this.password = v; })
            Button('Connect')
              .height(34)
              .fontSize(13)
              .backgroundColor('#A6E3A1')
              .fontColor('#1E1E2E')
              .onClick(() => {
                if (this.host.trim().length > 0) {
                  ohmykitty.connectSsh(
                    this.host.trim(),
                    parseInt(this.port, 10) || 22,
                    this.username.trim() || 'root',
                    this.password
                  );
                  this.showConnectBar = false;
                }
              })
          }
        }
        .width('100%')
        .padding(8)
        .backgroundColor('#181825')
      }

      // Main OpenGL ES 3.0 Terminal Surface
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
                const next = Math.min(72, Math.max(24, this.fontSizePx * (event.scale > 1 ? 1.02 : 0.98)));
                this.fontSizePx = next;
                ohmykitty.setFontSize(this.fontSizePx);
              })
          )
      }
      .layoutWeight(1)
      .width('100%')
      .backgroundColor('#1E1E2E')

      // IME Input Bar + One-shot Virtual Modifier Key Bar
      Row({ space: 6 }) {
        TextInput({ placeholder: '输入命令 / 中文...', text: this.imeBuffer })
          .layoutWeight(1)
          .height(36)
          .fontSize(14)
          .fontColor('#CDD6F4')
          .placeholderColor('#6C7086')
          .backgroundColor('#313244')
          .enterKeyType(EnterKeyType.Send)
          .onChange((val: string) => {
            if (val.length > 0) {
              this.dispatchCommittedText(val);
              this.imeBuffer = '';
            }
          })
          .onSubmit(() => {
            ohmykitty.sendRawBytes([0x0d]); // CR
          })

        Button('⌫')
          .height(36)
          .width(44)
          .backgroundColor('#313244')
          .fontColor('#F38BA8')
          .onClick(() => {
            ohmykitty.sendRawBytes([0x7f]);
          })

        Button('↵')
          .height(36)
          .width(44)
          .backgroundColor('#313244')
          .fontColor('#A6E3A1')
          .onClick(() => {
            ohmykitty.sendRawBytes([0x0d]);
          })
      }
      .width('100%')
      .padding({ left: 8, right: 8, top: 4, bottom: 4 })
      .backgroundColor('#181825')

      Scroll() {
        Row({ space: 6 }) {
          ForEach(this.keys, (k: VirtualKey) => {
            Button(k.label)
              .height(32)
              .fontSize(12)
              .backgroundColor(
                (k.modifier === 'ctrl' && this.ctrlActive) || (k.modifier === 'alt' && this.altActive)
                  ? '#89B4FA'
                  : '#313244'
              )
              .fontColor(
                (k.modifier === 'ctrl' && this.ctrlActive) || (k.modifier === 'alt' && this.altActive)
                  ? '#1E1E2E'
                  : '#CDD6F4'
              )
              .onClick(() => this.onVirtualKeyClick(k))
          })
        }
        .padding({ left: 8, right: 8, bottom: 6 })
      }
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .width('100%')
      .backgroundColor('#181825')
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#1E1E2E')
  }
}
