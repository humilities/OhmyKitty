import { common } from '@kit.AbilityKit';
import { pasteboard } from '@kit.BasicServicesKit';
import ohmykitty from 'libohmykitty_ohos.so';
import { AuthType, CommandSnippet, HostProfile, HostStore } from '../model/HostStore';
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
  lastHost?: HostProfile;
}

interface HostKeyChallengeInfo {
  host: string;
  port: number;
  keyType: string;
  fingerprint: string;
  changed: boolean;
}

type DrawerTab = 'hosts' | 'snippets' | 'forward';

// Lowercase multi-char anchor so HarmonyOS IME never auto-capitalizes, never triggers
// double-space-to-period, and always has characters before caret for onWillDelete (Backspace).
const IME_ANCHOR: string = 'ohmykittyanchor';

@Entry
@Component
struct Index {
  @State ctrlActive: boolean = false;
  @State altActive: boolean = false;
  @State keyboardVisible: boolean = false;
  @StorageProp('keyboardHeightPx') @Watch('onKeyboardHeightChange') keyboardHeightPx: number = 0;

  @State showConnectBar: boolean = false;
  @State drawerTab: DrawerTab = 'hosts';
  @State showAddForm: boolean = false;
  @State savedHosts: HostProfile[] = [];
  @State snippets: CommandSnippet[] = [];
  @State statusNotice: string = '';

  // Host form state
  @State aliasName: string = '';
  @State host: string = '';
  @State port: string = '22';
  @State username: string = 'root';
  @State authType: AuthType = 'password';
  @State password: string = '';
  @State privateKeyPem: string = '';

  // Snippet form state
  @State newSnippetLabel: string = '';
  @State newSnippetCmd: string = '';

  // Local Port Forward form state (-L localPort:remoteHost:remotePort)
  @State fwdLocalPort: string = '8080';
  @State fwdRemoteHost: string = '127.0.0.1';
  @State fwdRemotePort: string = '80';

  // TOFU host key verification modal state
  @State pendingChallenge: HostKeyChallengeInfo | null = null;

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
  private tofuPollTimer: number = -1;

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
        this.snippets = this.hostStore.listSnippets();
        this.activeTheme = this.hostStore.getTheme();
        ohmykitty.setTheme(this.activeTheme);
      }
    } catch (_) {
      this.savedHosts = [];
    }
    this.startTofuPoller();
  }

  aboutToDisappear(): void {
    if (this.tofuPollTimer >= 0) {
      clearInterval(this.tofuPollTimer);
      this.tofuPollTimer = -1;
    }
  }

  private startTofuPoller(): void {
    if (this.tofuPollTimer >= 0) {
      return;
    }
    this.tofuPollTimer = setInterval(() => {
      if (this.pendingChallenge !== null) {
        return;
      }
      const raw = ohmykitty.pollHostKeyChallenge();
      if (raw && raw.length > 0) {
        try {
          this.pendingChallenge = JSON.parse(raw) as HostKeyChallengeInfo;
          this.hideKeyboard();
        } catch (_) {
          // ignore malformed challenge
        }
      }
    }, 250);
  }

  private respondTofu(trust: boolean): void {
    const ch = this.pendingChallenge;
    this.pendingChallenge = null;
    if (trust && ch && this.hostStore) {
      this.hostStore.saveKnownFingerprint(ch.host, ch.port, ch.fingerprint);
    }
    ohmykitty.respondHostKey(trust);
  }

  private activeTab(): TabItem | undefined {
    return this.tabs.find((t) => t.id === this.activeTabId);
  }

  private activeTabLabel(): string {
    const found = this.activeTab();
    return found ? found.label : 'local';
  }

  private updateActiveTab(label: string, lastHost?: HostProfile): void {
    this.tabs = this.tabs.map((t) => {
      if (t.id === this.activeTabId) {
        return { id: t.id, label: label, lastHost: lastHost ?? t.lastHost };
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
      const knownFp = this.hostStore ? this.hostStore.getKnownFingerprint(profile.host, profile.port) : '';
      if (profile.authType === 'key') {
        ohmykitty.connectSshWithKey(profile.host, profile.port, profile.username, secret, knownFp || undefined);
      } else {
        ohmykitty.connectSsh(profile.host, profile.port, profile.username, secret, knownFp || undefined);
      }
      this.updateActiveTab(`${profile.username}@${profile.host}`, profile);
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

    const knownFp = this.hostStore ? this.hostStore.getKnownFingerprint(h, p) : '';
    if (this.authType === 'key') {
      ohmykitty.connectSshWithKey(h, p, u, rawSecret, knownFp || undefined);
    } else {
      ohmykitty.connectSsh(h, p, u, rawSecret, knownFp || undefined);
    }

    this.updateActiveTab(`${u}@${h}`, profile);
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

  private startPortForward(): void {
    const lp = parseInt(this.fwdLocalPort, 10);
    const rp = parseInt(this.fwdRemotePort, 10);
    const rh = this.fwdRemoteHost.trim() || '127.0.0.1';
    if (!lp || !rp || lp < 1024 || lp > 65535 || rp < 1 || rp > 65535) {
      this.statusNotice = 'Local port must be 1024-65535, remote port 1-65535';
      return;
    }
    ohmykitty.startLocalForward(lp, rh, rp);
    this.statusNotice = `Requested -L 127.0.0.1:${lp} -> ${rh}:${rp}`;
    this.showConnectBar = false;
  }

  build() {
    Stack({ alignContent: Alignment.Top }) {
      // Synchronous IME proxy using onWillInsert + onWillDelete (API 12+):
      // Returning false prevents any buffer mutation -> ZERO async race conditions,
      // ZERO duplicate/garbled symbols, ZERO broken Backspace, and clean Chinese IME commits!
      TextInput({ text: IME_ANCHOR })
        .id('ohmykitty_ime')
        .width(24)
        .height(24)
        .opacity(0.01)
        .focusable(true)
        .enableKeyboardOnFocus(true)
        .enableAutoFill(false)
        .caretColor(Color.Transparent)
        .backgroundColor(Color.Transparent)
        .enterKeyType(EnterKeyType.Send)
        .onFocus(() => {
          this.keyboardVisible = true;
        })
        .onBlur(() => {
          this.keyboardVisible = false;
        })
        .onWillInsert((info: InsertValue) => {
          if (info.insertValue && info.insertValue.length > 0) {
            this.dispatchCommittedText(info.insertValue);
          }
          return false;
        })
        .onWillDelete((info: DeleteValue) => {
          const count = Math.max(1, info.deleteValue ? info.deleteValue.length : 1);
          for (let i = 0; i < count; i++) {
            ohmykitty.sendRawBytes([0x7f]);
          }
          return false;
        })
        .onSubmit(() => {
          ohmykitty.sendRawBytes([0x0d]);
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
            PanGesture({ fingers: 1, direction: PanDirection.Vertical, distance: 8 })
              .onActionStart((event: GestureEvent) => {
                this.lastPanY = event.offsetY;
              })
              .onActionUpdate((event: GestureEvent) => {
                const dy = event.offsetY - this.lastPanY;
                const step = 10;
                if (Math.abs(dy) >= step) {
                  const lines = Math.trunc(dy / step);
                  ohmykitty.scrollLines(lines);
                  this.lastPanY += lines * step;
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

      // Floating Frosted Control Drawer: Multi-Tab + Hosts + Snippets + Port Forward
      if (this.showConnectBar) {
        Column({ space: 9 }) {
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

            if (this.activeTab()?.lastHost) {
              Button('Reconn', { type: ButtonType.Normal })
                .height(24)
                .padding({ left: 7, right: 7 })
                .fontSize(10)
                .fontColor('#A6E3A1')
                .backgroundColor('#1E1E2E')
                .border({ width: 1, color: '#313244', radius: 5 })
                .onClick(() => {
                  const last = this.activeTab()?.lastHost;
                  if (last) {
                    this.connectSavedHost(last);
                  }
                })
            }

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
                  this.updateActiveTab('local');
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

          // Section Switcher: Hosts | Snippets | Port Forward (-L)
          Row({ space: 6 }) {
            Button('Hosts', { type: ButtonType.Normal })
              .layoutWeight(1)
              .height(26)
              .fontSize(11)
              .fontFamily('monospace')
              .fontColor(this.drawerTab === 'hosts' ? '#11111B' : '#BAC2DE')
              .backgroundColor(this.drawerTab === 'hosts' ? '#89B4FA' : '#1E1E2E')
              .border({ width: 1, color: '#313244', radius: 6 })
              .onClick(() => { this.drawerTab = 'hosts'; })

            Button('Snippets', { type: ButtonType.Normal })
              .layoutWeight(1)
              .height(26)
              .fontSize(11)
              .fontFamily('monospace')
              .fontColor(this.drawerTab === 'snippets' ? '#11111B' : '#BAC2DE')
              .backgroundColor(this.drawerTab === 'snippets' ? '#CBA6F7' : '#1E1E2E')
              .border({ width: 1, color: '#313244', radius: 6 })
              .onClick(() => { this.drawerTab = 'snippets'; })

            Button('Forward -L', { type: ButtonType.Normal })
              .layoutWeight(1)
              .height(26)
              .fontSize(11)
              .fontFamily('monospace')
              .fontColor(this.drawerTab === 'forward' ? '#11111B' : '#BAC2DE')
              .backgroundColor(this.drawerTab === 'forward' ? '#94E2D5' : '#1E1E2E')
              .border({ width: 1, color: '#313244', radius: 6 })
              .onClick(() => { this.drawerTab = 'forward'; })
          }

          if (this.statusNotice.length > 0) {
            Text(this.statusNotice)
              .fontColor('#A6E3A1')
              .fontSize(11)
              .width('100%')
          }

          // Kitty Theme Swatches + CSI-u + Graphics Demo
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

          // TAB 1: HOSTS
          if (this.drawerTab === 'hosts') {
            if (this.savedHosts.length > 0) {
              Row() {
                Text('Saved Servers (HUKS)')
                  .fontColor('#9399B2')
                  .fontSize(11)
                  .layoutWeight(1)
                Button(this.showAddForm ? 'Back to List' : '+ New Host', { type: ButtonType.Normal })
                  .height(24)
                  .padding({ left: 8, right: 8 })
                  .fontSize(10)
                  .fontColor('#11111B')
                  .backgroundColor('#89B4FA')
                  .borderRadius(5)
                  .onClick(() => {
                    this.showAddForm = !this.showAddForm;
                  })
              }
              .width('100%')
            }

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
              .constraintSize({ maxHeight: 170 })
            }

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

          // TAB 2: SNIPPETS (One-Tap Dev Commands)
          if (this.drawerTab === 'snippets') {
            Column({ space: 8 }) {
              Scroll() {
                Column({ space: 6 }) {
                  ForEach(this.snippets, (s: CommandSnippet) => {
                    Row({ space: 8 }) {
                      Column({ space: 2 }) {
                        Text(s.label)
                          .fontColor('#CDD6F4')
                          .fontSize(12)
                          .fontWeight(FontWeight.Medium)
                        Text(s.command.trim())
                          .fontColor('#9399B2')
                          .fontSize(11)
                          .fontFamily('monospace')
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                      }
                      .alignItems(HorizontalAlign.Start)
                      .layoutWeight(1)

                      Button('Run', { type: ButtonType.Normal })
                        .height(26)
                        .padding({ left: 10, right: 10 })
                        .fontSize(11)
                        .fontColor('#11111B')
                        .backgroundColor('#CBA6F7')
                        .borderRadius(6)
                        .onClick(() => {
                          ohmykitty.sendInput(s.command);
                          this.showConnectBar = false;
                        })

                      Button('✕', { type: ButtonType.Normal })
                        .height(26)
                        .width(26)
                        .fontSize(10)
                        .fontColor('#F38BA8')
                        .backgroundColor('#1E1E2E')
                        .border({ width: 1, color: '#313244', radius: 6 })
                        .onClick(() => {
                          if (this.hostStore) {
                            this.snippets = this.hostStore.removeSnippet(s.id);
                          }
                        })
                    }
                    .width('100%')
                    .padding(7)
                    .backgroundColor('#1E1E2E')
                    .border({ width: 1, color: '#313244', radius: 7 })
                  })
                }
              }
              .constraintSize({ maxHeight: 150 })

              Row({ space: 6 }) {
                TextInput({ placeholder: 'Label', text: this.newSnippetLabel })
                  .layoutWeight(1)
                  .height(32)
                  .fontSize(12)
                  .fontColor('#CDD6F4')
                  .placeholderColor('#6C7086')
                  .backgroundColor('#1E1E2E')
                  .border({ width: 1, color: '#313244', radius: 6 })
                  .onChange((v) => { this.newSnippetLabel = v; })

                TextInput({ placeholder: 'Command (e.g. tail -f app.log)', text: this.newSnippetCmd })
                  .layoutWeight(2)
                  .height(32)
                  .fontSize(12)
                  .fontColor('#CDD6F4')
                  .placeholderColor('#6C7086')
                  .backgroundColor('#1E1E2E')
                  .border({ width: 1, color: '#313244', radius: 6 })
                  .onChange((v) => { this.newSnippetCmd = v; })

                Button('Add', { type: ButtonType.Normal })
                  .height(32)
                  .padding({ left: 10, right: 10 })
                  .fontSize(11)
                  .fontColor('#11111B')
                  .backgroundColor('#A6E3A1')
                  .borderRadius(6)
                  .onClick(() => {
                    if (this.newSnippetCmd.trim().length > 0 && this.hostStore) {
                      this.snippets = this.hostStore.addSnippet(this.newSnippetLabel, this.newSnippetCmd);
                      this.newSnippetLabel = '';
                      this.newSnippetCmd = '';
                    }
                  })
              }
            }
          }

          // TAB 3: SSH LOCAL PORT FORWARDING (-L)
          if (this.drawerTab === 'forward') {
            Column({ space: 8 }) {
              Text('SSH Local Port Forward (-L 127.0.0.1:Local -> Remote:Port)')
                .fontColor('#9399B2')
                .fontSize(11)
                .width('100%')

              Row({ space: 6 }) {
                TextInput({ placeholder: 'Local (8080)', text: this.fwdLocalPort })
                  .layoutWeight(1)
                  .height(34)
                  .fontSize(12)
                  .fontColor('#CDD6F4')
                  .backgroundColor('#1E1E2E')
                  .border({ width: 1, color: '#313244', radius: 6 })
                  .onChange((v) => { this.fwdLocalPort = v; })

                TextInput({ placeholder: 'Remote Host', text: this.fwdRemoteHost })
                  .layoutWeight(2)
                  .height(34)
                  .fontSize(12)
                  .fontColor('#CDD6F4')
                  .backgroundColor('#1E1E2E')
                  .border({ width: 1, color: '#313244', radius: 6 })
                  .onChange((v) => { this.fwdRemoteHost = v; })

                TextInput({ placeholder: 'Port', text: this.fwdRemotePort })
                  .layoutWeight(1)
                  .height(34)
                  .fontSize(12)
                  .fontColor('#CDD6F4')
                  .backgroundColor('#1E1E2E')
                  .border({ width: 1, color: '#313244', radius: 6 })
                  .onChange((v) => { this.fwdRemotePort = v; })
              }

              Button('Start Local Tunnel', { type: ButtonType.Normal })
                .width('100%')
                .height(34)
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .backgroundColor('#94E2D5')
                .fontColor('#11111B')
                .borderRadius(6)
                .onClick(() => this.startPortForward())
            }
          }
        }
        .width('92%')
        .margin({ top: 14 })
        .padding(12)
        .backgroundColor('#F2181825')
        .border({ width: 1, color: '#45475A', radius: 10 })
      }

      // SSH TOFU Host Key Verification Security Modal
      if (this.pendingChallenge !== null) {
        Column({ space: 10 }) {
          Text(this.pendingChallenge.changed ? '⚠ HOST KEY CHANGED!' : 'Verify SSH Host Key (TOFU)')
            .fontColor(this.pendingChallenge.changed ? '#F38BA8' : '#F9E2AF')
            .fontSize(14)
            .fontWeight(FontWeight.Bold)
            .width('100%')

          Text(
            this.pendingChallenge.changed
              ? `WARNING: The host key for ${this.pendingChallenge.host}:${this.pendingChallenge.port} has CHANGED! This could indicate a MITM attack.`
              : `First time connecting to ${this.pendingChallenge.host}:${this.pendingChallenge.port}. Verify the server fingerprint:`
          )
            .fontColor('#CDD6F4')
            .fontSize(12)
            .width('100%')

          Text(`${this.pendingChallenge.keyType}\n${this.pendingChallenge.fingerprint}`)
            .fontColor('#94E2D5')
            .fontSize(11)
            .fontFamily('monospace')
            .width('100%')
            .padding(8)
            .backgroundColor('#11111B')
            .border({ width: 1, color: '#313244', radius: 6 })

          Row({ space: 10 }) {
            Button('Reject', { type: ButtonType.Normal })
              .layoutWeight(1)
              .height(34)
              .fontSize(12)
              .fontColor('#CDD6F4')
              .backgroundColor('#313244')
              .borderRadius(6)
              .onClick(() => this.respondTofu(false))

            Button('Trust & Save', { type: ButtonType.Normal })
              .layoutWeight(1)
              .height(34)
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor('#11111B')
              .backgroundColor(this.pendingChallenge.changed ? '#F38BA8' : '#A6E3A1')
              .borderRadius(6)
              .onClick(() => this.respondTofu(true))
          }
        }
        .width('90%')
        .margin({ top: 80 })
        .padding(14)
        .backgroundColor('#FA181825')
        .border({ width: 1.5, color: this.pendingChallenge.changed ? '#F38BA8' : '#F9E2AF', radius: 12 })
        .shadow({ radius: 24, color: '#AA000000', offsetX: 0, offsetY: 8 })
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#1E1E2E')
  }
}
