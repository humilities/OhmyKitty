import { common } from '@kit.AbilityKit';
import { pasteboard } from '@kit.BasicServicesKit';
import ohmykitty from 'libohmykitty_ohos.so';
import { AuthType, HostProfile, HostStore } from '../model/HostStore';
import { KeyVault } from '../model/KeyVault';

interface VirtualKey {
  label: string;
  bytes?: number[];
  modifier?: 'ctrl' | 'alt';
  action?: 'paste';
}

interface ThemePreset {
  id: string;
  label: string;
  swatch: string;
}

interface TabItem {
  id: number;
  label: string;
}

const IME_SENTINEL: string = ' ';

@Entry
@Component
struct Index {
  @State ctrlActive: boolean = false;
  @State altActive: boolean = false;
  @State keyboardVisible: boolean = false;
  @StorageProp('keyboardHeightPx') @Watch('onKeyboardHeightChange') keyboardHeightPx: number = 0;
  @State imeBuffer: string = IME_SENTINEL;

  @State showConnectBar: boolean = false;
  @State showAddForm: boolean = false;
  @State savedHosts: HostProfile[] = [];
  @State statusNotice: string = '';

  @State aliasName: string = '';
  @State host: string = '';
  @State port: string = '22';
  @State username: string = 'root';
  @State authType: AuthType = 'password';
  @State password: string = '';
  @State privateKeyPem: string = '';

  @State tabs: TabItem[] = [{ id: 1, label: 'local' }];
  @State activeTabId: number = 1;
  @State activeTheme: string = 'catppuccin';
  @State kittyKeyboard: boolean = false;
  @State fontSizePx: number = 36;
  @State dockExpanded: boolean = true;

  private readonly themes: ThemePreset[] = [
    { id: 'catppuccin', label: 'Mocha', swatch: '#CBA6F7' },
    { id: 'dracula', label: 'Dracula', swatch: '#FF79C6' },
    { id: 'tokyo-night', label: 'Tokyo', swatch: '#7AA2F7' },
    { id: 'nord', label: 'Nord', swatch: '#88C0D0' },
    { id: 'gruvbox', label: 'Gruvbox', swatch: '#FE8019' },
  ];

  private lastPanY: number = 0;
  private hostStore?: HostStore;

  private readonly keys: VirtualKey[] = [
    { label: 'ESC', bytes: [0x1b] },
    { label: 'TAB', bytes: [0x09] },
    { label: 'CTRL', modifier: 'ctrl' },
    { label: 'ALT', modifier: 'alt' },
    { label: 'PASTE', action: 'paste' },
    { label: '^C', bytes: [0x03] },
    { label: '^D', bytes: [0x04] },
    { label: '^L', bytes: [0x0c] },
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

  aboutToAppear(): void {
    try {
      const ctx = this.getUIContext().getHostContext() as common.Context;
      if (ctx) {
        this.hostStore = new HostStore(ctx);
        this.savedHosts = this.hostStore.list();
        this.activeTheme = this.hostStore.getTheme();
        ohmykitty.setTheme(this.activeTheme);
      }
    } catch (_) {
      this.savedHosts = [];
    }
  }

  private activeTabLabel(): string {
    const found = this.tabs.find((t) => t.id === this.activeTabId);
    return found ? found.label : 'local';
  }

  private updateActiveTabLabel(label: string): void {
    this.tabs = this.tabs.map((t) => {
      if (t.id === this.activeTabId) {
        return { id: t.id, label: label };
      }
      return t;
    });
  }

  private onCreateTab(): void {
    const newId = ohmykitty.createTab();
    this.tabs = [...this.tabs, { id: newId, label: `tab#${newId}` }];
    this.activeTabId = newId;
  }

  private onSwitchTab(id: number): void {
    this.activeTabId = id;
    ohmykitty.switchTab(id);
  }

  private onCloseTab(id: number): void {
    if (this.tabs.length <= 1) {
      return;
    }
    ohmykitty.closeTab(id);
    const remaining = this.tabs.filter((t) => t.id !== id);
    this.tabs = remaining;
    if (this.activeTabId === id && remaining.length > 0) {
      this.activeTabId = remaining[remaining.length - 1].id;
    }
  }

  private async pasteFromClipboard(): Promise<void> {
    try {
      const pb = pasteboard.getSystemPasteboard();
      const data = await pb.getData();
      const text = data.getPrimaryText();
      if (text && text.length > 0) {
        ohmykitty.sendInput(text);
      }
    } catch (_) {
      this.statusNotice = 'Clipboard empty or unavailable';
    }
  }

  private async copyScreenToClipboard(): Promise<void> {
    try {
      const text = ohmykitty.copyVisibleText();
      if (text.length > 0) {
        const pb = pasteboard.getSystemPasteboard();
        const data = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text);
        await pb.setData(data);
        this.statusNotice = 'Copied terminal screen to clipboard';
      }
    } catch (_) {
      this.statusNotice = 'Copy failed';
    }
  }

  private onKeyboardHeightChange(): void {
    this.keyboardVisible = this.keyboardHeightPx > 0;
  }

  private dockBottomMarginVp(): number {
    if (this.keyboardHeightPx > 0) {
      return Math.round(this.getUIContext().px2vp(this.keyboardHeightPx)) + 10;
    }
    return 24;
  }

  private hideKeyboard(): void {
    try {
      this.getUIContext().getFocusController().clearFocus();
    } catch (_) {
      // ignore
    }
    this.keyboardVisible = false;
  }

  private showKeyboard(): void {
    try {
      this.getUIContext().getFocusController().requestFocus('ohmykitty_ime');
      this.keyboardVisible = true;
    } catch (_) {
      // ignore
    }
  }

  private toggleKeyboard(): void {
    if (this.keyboardVisible) {
      this.hideKeyboard();
    } else {
      this.showKeyboard();
    }
  }

  private selectTheme(id: string): void {
    this.activeTheme = id;
    ohmykitty.setTheme(id);
    if (this.hostStore) {
      this.hostStore.setTheme(id);
    }
  }

  private dispatchCommittedText(text: string): void {
    if (!text) {
      return;
    }
    if (this.ctrlActive && text.length === 1) {
      const code = text.toLowerCase().charCodeAt(0);
      if (code >= 97 && code <= 122) {
        if (this.kittyKeyboard) {
          ohmykitty.sendInput(`\x1b[${code};5u`);
        } else {
          ohmykitty.sendRawBytes([code - 96]);
        }
        this.ctrlActive = false;
        return;
      }
    }
    if (this.altActive) {
      if (this.kittyKeyboard && text.length === 1) {
        ohmykitty.sendInput(`\x1b[${text.charCodeAt(0)};3u`);
        this.altActive = false;
        return;
      }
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
    if (key.action === 'paste') {
      this.pasteFromClipboard();
      return;
    }
    if (key.bytes) {
      if (this.altActive && key.bytes[0] !== 0x1b) {
        ohmykitty.sendRawBytes([0x1b, ...key.bytes]);
        this.altActive = false;
      } else {
        ohmykitty.sendRawBytes(key.bytes);
      }
      if (this.ctrlActive) {
        this.ctrlActive = false;
      }
    }
  }

  private adjustFontSize(delta: number): void {
    this.fontSizePx = Math.min(64, Math.max(22, this.fontSizePx + delta));
    ohmykitty.setFontSize(this.fontSizePx);
  }

  private async connectSavedHost(profile: HostProfile): Promise<void> {
    this.statusNotice = 'Unlocking HUKS vault...';
    try {
      const secret = await KeyVault.decryptSecret(profile.encryptedSecret);
      if (profile.authType === 'key') {
        ohmykitty.connectSshWithKey(profile.host, profile.port, profile.username, secret);
      } else {
        ohmykitty.connectSsh(profile.host, profile.port, profile.username, secret);
      }
      this.updateActiveTabLabel(`${profile.username}@${profile.host}`);
      this.statusNotice = '';
      this.showConnectBar = false;
      this.hideKeyboard();
    } catch (err) {
      this.statusNotice = `HUKS decrypt failed: ${JSON.stringify(err)}`;
    }
  }

  private async saveAndConnect(): Promise<void> {
    const h = this.host.trim();
    if (!h) {
      this.statusNotice = 'Please enter Host / IP';
      return;
    }
    const u = this.username.trim() || 'root';
    const p = parseInt(this.port, 10) || 22;
    const rawSecret = this.authType === 'key' ? this.privateKeyPem.trim() : this.password;

    let encrypted = '';
    if (rawSecret.length > 0) {
      try {
        encrypted = await KeyVault.encryptSecret(rawSecret);
      } catch (err) {
        this.statusNotice = `HUKS encrypt failed: ${JSON.stringify(err)}`;
        return;
      }
    }

    const profile: HostProfile = {
      id: `${Date.now()}`,
      name: this.aliasName.trim() || `${u}@${h}`,
      host: h,
      port: p,
      username: u,
      authType: this.authType,
      encryptedSecret: encrypted,
    };

    if (this.hostStore) {
      this.savedHosts = this.hostStore.upsert(profile);
    }

    if (this.authType === 'key') {
      ohmykitty.connectSshWithKey(h, p, u, rawSecret);
    } else {
      ohmykitty.connectSsh(h, p, u, rawSecret);
    }

    this.updateActiveTabLabel(`${u}@${h}`);
    this.aliasName = '';
    this.password = '';
    this.privateKeyPem = '';
    this.statusNotice = '';
    this.showAddForm = false;
    this.showConnectBar = false;
    this.hideKeyboard();
  }

  private deleteHost(id: string): void {
    if (this.hostStore) {
      this.savedHosts = this.hostStore.remove(id);
    }
  }

  build() {
    Stack({ alignContent: Alignment.Top }) {
      // Nearly-invisible focusable IME proxy with 1-char sentinel so Backspace works
      // and PreviewText guard so Chinese/symbol IME composing never duplicates characters.
      TextInput({ text: this.imeBuffer })
        .id('ohmykitty_ime')
        .width(24)
        .height(24)
        .opacity(0.01)
        .focusable(true)
        .enableKeyboardOnFocus(true)
        .caretColor(Color.Transparent)
        .backgroundColor(Color.Transparent)
        .enterKeyType(EnterKeyType.Send)
        .onFocus(() => {
          this.keyboardVisible = true;
          if (this.imeBuffer.length === 0) {
            this.imeBuffer = IME_SENTINEL;
          }
        })
        .onBlur(() => {
          this.keyboardVisible = false;
        })
        .onChange((val: string, previewText?: PreviewText) => {
          if (previewText && previewText.value.length > 0) {
            return;
          }
          if (val === IME_SENTINEL) {
            return;
          }
          if (val.length === 0) {
            ohmykitty.sendRawBytes([0x7f]);
            this.imeBuffer = IME_SENTINEL;
            return;
          }
          let committed = val;
          if (val.startsWith(IME_SENTINEL)) {
            committed = val.slice(1);
          } else if (val.endsWith(IME_SENTINEL)) {
            committed = val.slice(0, val.length - 1);
          }
          if (committed.length > 0) {
            this.dispatchCommittedText(committed);
          }
          this.imeBuffer = IME_SENTINEL;
        })
        .onSubmit(() => {
          ohmykitty.sendRawBytes([0x0d]);
          this.imeBuffer = IME_SENTINEL;
          this.showKeyboard();
        })

      // Main 100% Fullscreen Terminal Canvas
      XComponent({
        id: 'ohmykitty_surface',
        type: XComponentType.SURFACE,
        libraryname: 'ohmykitty_ohos'
      })
        .width('100%')
        .height('100%')
        .gesture(
          GestureGroup(GestureMode.Exclusive,
            PinchGesture({ fingers: 2 })
              .onActionUpdate((event: GestureEvent) => {
                const next = Math.min(64, Math.max(22, this.fontSizePx * (event.scale > 1 ? 1.015 : 0.985)));
                this.fontSizePx = next;
                ohmykitty.setFontSize(this.fontSizePx);
              }),
            PanGesture({ fingers: 1, direction: PanDirection.Vertical, distance: 12 })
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
              }),
            TapGesture({ count: 1 })
              .onAction(() => {
                if (this.showConnectBar) {
                  this.showConnectBar = false;
                  this.hideKeyboard();
                } else {
                  this.toggleKeyboard();
                }
              })
          )
        )

      // Floating Frosted Capsule Dock (glides smoothly above soft keyboard)
      if (this.dockExpanded) {
        Row({ space: 5 }) {
          Button(`T${this.activeTabId}`, { type: ButtonType.Normal })
            .height(30)
            .padding({ left: 8, right: 8 })
            .fontSize(11)
            .fontFamily('monospace')
            .fontWeight(FontWeight.Medium)
            .backgroundColor(this.showConnectBar ? '#89B4FA' : '#242536')
            .fontColor(this.showConnectBar ? '#11111B' : '#89B4FA')
            .borderRadius(9)
            .onClick(() => {
              this.showConnectBar = !this.showConnectBar;
              if (this.showConnectBar) {
                this.hideKeyboard();
              }
            })

          Button('KB', { type: ButtonType.Normal })
            .height(30)
            .padding({ left: 8, right: 8 })
            .fontSize(11)
            .fontFamily('monospace')
            .fontWeight(FontWeight.Medium)
            .backgroundColor(this.keyboardVisible ? '#A6E3A1' : '#242536')
            .fontColor(this.keyboardVisible ? '#11111B' : '#A6E3A1')
            .borderRadius(9)
            .onClick(() => this.toggleKeyboard())

          Scroll() {
            Row({ space: 5 }) {
              ForEach(this.keys, (k: VirtualKey) => {
                Button(k.label, { type: ButtonType.Normal })
                  .height(30)
                  .padding({ left: 9, right: 9 })
                  .fontSize(11)
                  .fontFamily('monospace')
                  .fontWeight(FontWeight.Medium)
                  .backgroundColor(
                    (k.modifier === 'ctrl' && this.ctrlActive) || (k.modifier === 'alt' && this.altActive)
                      ? '#89B4FA'
                      : '#242536'
                  )
                  .fontColor(
                    (k.modifier === 'ctrl' && this.ctrlActive) || (k.modifier === 'alt' && this.altActive)
                      ? '#11111B'
                      : (k.action === 'paste' ? '#F9E2AF' : '#CDD6F4')
                  )
                  .borderRadius(9)
                  .onClick(() => this.onVirtualKeyClick(k))
              })
            }
            .padding({ left: 2, right: 4 })
          }
          .scrollable(ScrollDirection.Horizontal)
          .scrollBar(BarState.Off)
          .layoutWeight(1)

          Button('▾', { type: ButtonType.Normal })
            .height(30)
            .width(28)
            .fontSize(12)
            .backgroundColor('#242536')
            .fontColor('#9399B2')
            .borderRadius(9)
            .onClick(() => {
              this.dockExpanded = false;
            })
        }
        .width('90%')
        .height(42)
        .padding({ left: 7, right: 7 })
        .position({ x: '5%', y: '100%' })
        .markAnchor({ x: 0, y: 42 + this.dockBottomMarginVp() })
        .animation({ duration: 160, curve: Curve.EaseOut })
        .backgroundColor('#E6181825')
        .border({ width: 1, color: '#45475A', radius: 15 })
        .shadow({ radius: 18, color: '#80000000', offsetX: 0, offsetY: 6 })
      } else {
        Button('⌘', { type: ButtonType.Normal })
          .width(40)
          .height(34)
          .fontSize(15)
          .fontColor('#CDD6F4')
          .backgroundColor('#CC181825')
          .border({ width: 1, color: '#45475A', radius: 12 })
          .shadow({ radius: 12, color: '#66000000', offsetX: 0, offsetY: 4 })
          .position({ x: '100%', y: '100%' })
          .markAnchor({ x: 58, y: 34 + this.dockBottomMarginVp() })
          .animation({ duration: 160, curve: Curve.EaseOut })
          .onClick(() => {
            this.dockExpanded = true;
          })
      }

      // Floating Frosted Control Drawer: Multi-Tab + Themes + HUKS Hosts
      if (this.showConnectBar) {
        Column({ space: 10 }) {
          // Drawer Header
          Row({ space: 6 }) {
            Row()
              .width(6)
              .height(6)
              .borderRadius(3)
              .backgroundColor(this.activeTabLabel() === 'local' ? '#A6E3A1' : '#89B4FA')
            Text(this.activeTabLabel())
              .fontColor('#CDD6F4')
              .fontSize(12)
              .fontFamily('monospace')
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)

            Button('Copy', { type: ButtonType.Normal })
              .height(24)
              .padding({ left: 7, right: 7 })
              .fontSize(10)
              .fontColor('#F9E2AF')
              .backgroundColor('#1E1E2E')
              .border({ width: 1, color: '#313244', radius: 5 })
              .onClick(() => {
                this.copyScreenToClipboard();
              })

            if (this.activeTabLabel() !== 'local' && !this.activeTabLabel().startsWith('tab#')) {
              Button('Disc', { type: ButtonType.Normal })
                .height(24)
                .padding({ left: 7, right: 7 })
                .fontSize(10)
                .fontColor('#F38BA8')
                .backgroundColor('#1E1E2E')
                .border({ width: 1, color: '#313244', radius: 5 })
                .onClick(() => {
                  ohmykitty.disconnectSsh();
                  this.updateActiveTabLabel('local');
                })
            }

            Button('A-', { type: ButtonType.Normal })
              .height(24)
              .padding({ left: 6, right: 6 })
              .fontSize(11)
              .fontColor('#BAC2DE')
              .backgroundColor('#1E1E2E')
              .border({ width: 1, color: '#313244', radius: 5 })
              .onClick(() => this.adjustFontSize(-3))

            Button('A+', { type: ButtonType.Normal })
              .height(24)
              .padding({ left: 6, right: 6 })
              .fontSize(11)
              .fontColor('#BAC2DE')
              .backgroundColor('#1E1E2E')
              .border({ width: 1, color: '#313244', radius: 5 })
              .onClick(() => this.adjustFontSize(3))

            Button(this.showAddForm ? 'List' : '+ Host', { type: ButtonType.Normal })
              .height(24)
              .padding({ left: 8, right: 8 })
              .fontSize(11)
              .fontColor('#11111B')
              .backgroundColor('#89B4FA')
              .borderRadius(5)
              .onClick(() => {
                this.showAddForm = !this.showAddForm;
                this.statusNotice = '';
              })
          }

          // Multi-Tab Strip
          Scroll() {
            Row({ space: 6 }) {
              ForEach(this.tabs, (tab: TabItem) => {
                Row({ space: 4 }) {
                  Text(`#${tab.id} ${tab.label}`)
                    .fontSize(11)
                    .fontFamily('monospace')
                    .fontColor(this.activeTabId === tab.id ? '#11111B' : '#CDD6F4')
                    .onClick(() => this.onSwitchTab(tab.id))
                  if (this.tabs.length > 1) {
                    Text('✕')
                      .fontSize(10)
                      .fontColor(this.activeTabId === tab.id ? '#11111B' : '#F38BA8')
                      .padding({ left: 2 })
                      .onClick(() => this.onCloseTab(tab.id))
                  }
                }
                .height(26)
                .padding({ left: 8, right: 8 })
                .backgroundColor(this.activeTabId === tab.id ? '#A6E3A1' : '#1E1E2E')
                .border({ width: 1, color: '#313244', radius: 6 })
              })

              Button('+ Tab', { type: ButtonType.Normal })
                .height(26)
                .padding({ left: 8, right: 8 })
                .fontSize(11)
                .fontFamily('monospace')
                .fontColor('#89B4FA')
                .backgroundColor('#1E1E2E')
                .border({ width: 1, color: '#45475A', radius: 6 })
                .onClick(() => this.onCreateTab())
            }
          }
          .scrollable(ScrollDirection.Horizontal)
          .scrollBar(BarState.Off)
          .width('100%')

          if (this.statusNotice.length > 0) {
            Text(this.statusNotice)
              .fontColor('#A6E3A1')
              .fontSize(11)
              .width('100%')
          }

          // Kitty Theme Swatches + Kitty Keyboard / Graphics Quick Controls
          Scroll() {
            Row({ space: 6 }) {
              ForEach(this.themes, (t: ThemePreset) => {
                Button(t.label, { type: ButtonType.Normal })
                  .height(24)
                  .padding({ left: 8, right: 8 })
                  .fontSize(10)
                  .fontFamily('monospace')
                  .fontColor(this.activeTheme === t.id ? '#11111B' : '#CDD6F4')
                  .backgroundColor(this.activeTheme === t.id ? t.swatch : '#1E1E2E')
                  .border({ width: 1, color: t.swatch, radius: 6 })
                  .onClick(() => this.selectTheme(t.id))
              })

              Button(this.kittyKeyboard ? 'CSI-u ON' : 'CSI-u', { type: ButtonType.Normal })
                .height(24)
                .padding({ left: 8, right: 8 })
                .fontSize(10)
                .fontFamily('monospace')
                .fontColor(this.kittyKeyboard ? '#11111B' : '#A6E3A1')
                .backgroundColor(this.kittyKeyboard ? '#A6E3A1' : '#1E1E2E')
                .border({ width: 1, color: '#313244', radius: 6 })
                .onClick(() => {
                  this.kittyKeyboard = !this.kittyKeyboard;
                })

              Button('Img Demo', { type: ButtonType.Normal })
                .height(24)
                .padding({ left: 8, right: 8 })
                .fontSize(10)
                .fontFamily('monospace')
                .fontColor('#F5C2E7')
                .backgroundColor('#1E1E2E')
                .border({ width: 1, color: '#313244', radius: 6 })
                .onClick(() => {
                  ohmykitty.demoKittyImage();
                  this.showConnectBar = false;
                })
            }
          }
          .scrollable(ScrollDirection.Horizontal)
          .scrollBar(BarState.Off)
          .width('100%')

          // Saved Hosts List
          if (!this.showAddForm && this.savedHosts.length > 0) {
            Scroll() {
              Column({ space: 6 }) {
                ForEach(this.savedHosts, (item: HostProfile) => {
                  Row({ space: 8 }) {
                    Column({ space: 2 }) {
                      Text(item.name)
                        .fontColor('#CDD6F4')
                        .fontSize(13)
                        .fontWeight(FontWeight.Medium)
                      Text(`${item.username}@${item.host}:${item.port} · ${item.authType === 'key' ? 'HUKS Key' : 'HUKS Pass'}`)
                        .fontColor('#9399B2')
                        .fontSize(11)
                        .fontFamily('monospace')
                    }
                    .alignItems(HorizontalAlign.Start)
                    .layoutWeight(1)

                    Button('Conn', { type: ButtonType.Normal })
                      .height(28)
                      .padding({ left: 10, right: 10 })
                      .fontSize(11)
                      .fontColor('#11111B')
                      .backgroundColor('#A6E3A1')
                      .borderRadius(6)
                      .onClick(() => {
                        this.connectSavedHost(item);
                      })

                    Button('✕', { type: ButtonType.Normal })
                      .height(28)
                      .width(28)
                      .fontSize(11)
                      .fontColor('#F38BA8')
                      .backgroundColor('#1E1E2E')
                      .border({ width: 1, color: '#313244', radius: 6 })
                      .onClick(() => this.deleteHost(item.id))
                  }
                  .width('100%')
                  .padding(8)
                  .backgroundColor('#1E1E2E')
                  .border({ width: 1, color: '#313244', radius: 8 })
                })
              }
            }
            .constraintSize({ maxHeight: 180 })
          }

          // Add Host Form
          if (this.showAddForm || this.savedHosts.length === 0) {
            Column({ space: 8 }) {
              Row({ space: 8 }) {
                TextInput({ placeholder: 'Alias (optional)', text: this.aliasName })
                  .layoutWeight(2)
                  .height(34)
                  .fontSize(12)
                  .fontColor('#CDD6F4')
                  .placeholderColor('#6C7086')
                  .backgroundColor('#1E1E2E')
                  .border({ width: 1, color: '#313244', radius: 6 })
                  .onChange((v) => { this.aliasName = v; })

                Button('Pass', { type: ButtonType.Normal })
                  .height(34)
                  .padding({ left: 10, right: 10 })
                  .fontSize(11)
                  .fontColor(this.authType === 'password' ? '#11111B' : '#BAC2DE')
                  .backgroundColor(this.authType === 'password' ? '#CBA6F7' : '#1E1E2E')
                  .border({ width: 1, color: '#313244', radius: 6 })
                  .onClick(() => { this.authType = 'password'; })

                Button('Key', { type: ButtonType.Normal })
                  .height(34)
                  .padding({ left: 10, right: 10 })
                  .fontSize(11)
                  .fontColor(this.authType === 'key' ? '#11111B' : '#BAC2DE')
                  .backgroundColor(this.authType === 'key' ? '#CBA6F7' : '#1E1E2E')
                  .border({ width: 1, color: '#313244', radius: 6 })
                  .onClick(() => { this.authType = 'key'; })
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

                if (this.authType === 'password') {
                  TextInput({ placeholder: 'Password (HUKS encrypted)', text: this.password })
                    .type(InputType.Password)
                    .layoutWeight(2)
                    .height(34)
                    .fontSize(12)
                    .fontColor('#CDD6F4')
                    .placeholderColor('#6C7086')
                    .backgroundColor('#1E1E2E')
                    .border({ width: 1, color: '#313244', radius: 6 })
                    .onChange((v) => { this.password = v; })
                }
              }

              if (this.authType === 'key') {
                TextArea({ placeholder: 'Paste OpenSSH / PEM Private Key (stored in HUKS)...', text: this.privateKeyPem })
                  .width('100%')
                  .height(72)
                  .fontSize(11)
                  .fontFamily('monospace')
                  .fontColor('#CDD6F4')
                  .placeholderColor('#6C7086')
                  .backgroundColor('#1E1E2E')
                  .border({ width: 1, color: '#313244', radius: 6 })
                  .onChange((v) => { this.privateKeyPem = v; })
              }

              Button('Save to HUKS & Connect', { type: ButtonType.Normal })
                .width('100%')
                .height(34)
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .backgroundColor('#A6E3A1')
                .fontColor('#11111B')
                .borderRadius(6)
                .onClick(() => {
                  this.saveAndConnect();
                })
            }
          }
        }
        .width('92%')
        .margin({ top: 14 })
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
