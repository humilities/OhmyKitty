import ohmykitty from 'libohmykitty_ohos.so';

export interface ActiveForwardItem {
  id: number;
  kind?: string; // 'local' | 'remote' | 'socks5'
  localPort: number;
  remoteHost: string;
  remotePort: number;
}

interface ForwardStartResponse {
  ok: boolean;
  id?: number;
  kind?: string;
  localPort?: number;
  remoteHost?: string;
  remotePort?: number;
  error?: string;
}

interface ForwardListResponse {
  ok: boolean;
  forwards?: ActiveForwardItem[];
}

/**
 * Sprint 4B + 5C: Unified SSH Tunnel Manager supporting:
 * - `-L` Local Port Forwarding (127.0.0.1:local -> remoteHost:remotePort)
 * - `-R` Reverse Port Forwarding (remote:remotePort -> localHost:localPort)
 * - `-D` Dynamic Local SOCKS5 Proxy (RFC 1928 over SSH direct-tcpip)
 */
@Component
export struct PortForwardPanel {
  @Prop isRemoteConnected: boolean = false;
  @Prop @Watch('onRefreshSignal') refreshTrigger: number = 0;

  onOpenBrowserUrl: (url: string) => void = () => {};
  onCopyText: (text: string, msg: string) => void = () => {};
  onToast: (msg: string) => void = () => {};

  @State mode: 'local' | 'remote' | 'socks5' = 'local';
  @State fwdLocalPort: string = '8080';
  @State fwdRemoteHost: string = '127.0.0.1';
  @State fwdRemotePort: string = '5173';
  @State socksPort: string = '10808';
  @State forwards: ActiveForwardItem[] = [];
  @State errorMsg: string = '';

  aboutToAppear(): void {
    this.refreshForwards();
  }

  private onRefreshSignal(): void {
    this.refreshForwards();
  }

  private refreshForwards(): void {
    if (!this.isRemoteConnected) {
      this.forwards = [];
      return;
    }
    try {
      const raw = ohmykitty.listLocalForwards();
      const res = JSON.parse(raw) as ForwardListResponse;
      this.forwards = res.forwards ?? [];
    } catch (_) {
      this.forwards = [];
    }
  }

  private startTunnel(): void {
    this.errorMsg = '';
    try {
      let raw = '';
      if (this.mode === 'socks5') {
        const sp = parseInt(this.socksPort, 10) || 10808;
        if (sp < 1024 || sp > 65535) {
          this.errorMsg = 'SOCKS5 本地端口需为 1024–65535';
          return;
        }
        raw = ohmykitty.startSocks5Proxy(sp);
      } else if (this.mode === 'remote') {
        const rp = parseInt(this.fwdRemotePort, 10);
        const lp = parseInt(this.fwdLocalPort, 10);
        const lh = this.fwdRemoteHost.trim() || '127.0.0.1';
        if (!rp || rp < 1 || rp > 65535 || !lp || lp < 1 || lp > 65535) {
          this.errorMsg = '远端监听端口与本地目标端口需为 1–65535';
          return;
        }
        raw = ohmykitty.startRemoteForward(rp, lh, lp);
      } else {
        const lp = parseInt(this.fwdLocalPort, 10) || 0;
        const rp = parseInt(this.fwdRemotePort, 10);
        const rh = this.fwdRemoteHost.trim() || '127.0.0.1';
        if (!rp || rp < 1 || rp > 65535 || (lp !== 0 && (lp < 1024 || lp > 65535))) {
          this.errorMsg = '本地端口需为 1024–65535（或 0 自动分配），远端端口 1–65535';
          return;
        }
        raw = ohmykitty.startLocalForward(lp, rh, rp);
      }
      const res = JSON.parse(raw) as ForwardStartResponse;
      if (res.ok) {
        if (res.kind === 'socks5') {
          this.onToast(`SOCKS5 动态代理已开启：socks5://127.0.0.1:${res.localPort}`);
        } else if (res.kind === 'remote') {
          this.onToast(`反向隧道已开启：remote:${res.remotePort} → ${res.remoteHost}:${res.localPort}`);
        } else {
          this.onToast(`本地隧道已开启：127.0.0.1:${res.localPort} → ${res.remoteHost}:${res.remotePort}`);
        }
        this.refreshForwards();
      } else {
        this.errorMsg = res.error ?? '开启隧道失败';
      }
    } catch (_) {
      this.errorMsg = '开启隧道失败';
    }
  }

  private stopForward(id: number): void {
    const ok = ohmykitty.stopLocalForward(id);
    if (ok) {
      this.onToast(`已停止隧道 #${id}`);
      this.refreshForwards();
    }
  }

  private kindTag(kind?: string): string {
    if (kind === 'remote') {
      return '-R';
    }
    if (kind === 'socks5') {
      return '-D';
    }
    return '-L';
  }

  private kindColor(kind?: string): string {
    if (kind === 'remote') {
      return '#FAB387';
    }
    if (kind === 'socks5') {
      return '#CBA6F7';
    }
    return '#89B4FA';
  }

  private tunnelLabel(f: ActiveForwardItem): string {
    if (f.kind === 'socks5') {
      return `socks5://127.0.0.1:${f.localPort}`;
    }
    if (f.kind === 'remote') {
      return `remote:${f.remotePort} → ${f.remoteHost}:${f.localPort}`;
    }
    return `127.0.0.1:${f.localPort} → ${f.remoteHost}:${f.remotePort}`;
  }

  build() {
    Column({ space: 10 }) {
      Row({ space: 6 }) {
        Row({ space: 3 }) {
          Button('-L 本地', { type: ButtonType.Normal, stateEffect: false })
            .layoutWeight(1)
            .height(26)
            .fontSize(11)
            .fontWeight(this.mode === 'local' ? FontWeight.Bold : FontWeight.Normal)
            .fontColor(this.mode === 'local' ? '#11111B' : '#9AA2BE')
            .backgroundColor(this.mode === 'local' ? '#89B4FA' : Color.Transparent)
            .borderRadius(7)
            .onClick(() => { this.mode = 'local'; this.errorMsg = ''; })

          Button('-R 反向', { type: ButtonType.Normal, stateEffect: false })
            .layoutWeight(1)
            .height(26)
            .fontSize(11)
            .fontWeight(this.mode === 'remote' ? FontWeight.Bold : FontWeight.Normal)
            .fontColor(this.mode === 'remote' ? '#11111B' : '#9AA2BE')
            .backgroundColor(this.mode === 'remote' ? '#FAB387' : Color.Transparent)
            .borderRadius(7)
            .onClick(() => { this.mode = 'remote'; this.errorMsg = ''; })

          Button('-D SOCKS5', { type: ButtonType.Normal, stateEffect: false })
            .layoutWeight(1)
            .height(26)
            .fontSize(11)
            .fontWeight(this.mode === 'socks5' ? FontWeight.Bold : FontWeight.Normal)
            .fontColor(this.mode === 'socks5' ? '#11111B' : '#9AA2BE')
            .backgroundColor(this.mode === 'socks5' ? '#CBA6F7' : Color.Transparent)
            .borderRadius(7)
            .onClick(() => { this.mode = 'socks5'; this.errorMsg = ''; })
        }
        .layoutWeight(1)
        .padding(3)
        .backgroundColor('#0F111B')
        .border({ width: 1, color: '#24283D', radius: 9 })

        Button($r('app.string.btn_reload'), { type: ButtonType.Normal, stateEffect: false })
          .height(32)
          .padding({ left: 9, right: 9 })
          .fontSize(10)
          .fontColor('#9CC2FF')
          .backgroundColor('#171D30')
          .border({ width: 1, color: '#2B3859', radius: 8 })
          .onClick(() => this.refreshForwards())
      }
      .width('100%')

      if (this.errorMsg.length > 0) {
        Text(this.errorMsg)
          .fontColor('#F38BA8')
          .fontSize(11)
          .width('100%')
      }

      if (this.mode === 'socks5') {
        Row({ space: 8 }) {
          Text('127.0.0.1:')
            .fontColor('#9399B2')
            .fontSize(12)
            .fontFamily('monospace')
          TextInput({ placeholder: 'SOCKS5 端口 (如 10808)', text: this.socksPort })
            .layoutWeight(1)
            .height(34)
            .fontSize(12)
            .fontColor('#E2E8F8')
            .placeholderColor('#6C7086')
            .backgroundColor('#161724')
            .border({ width: 1, color: '#2A2C3E', radius: 8 })
            .onChange((v: string) => { this.socksPort = v; })
        }
        .width('100%')
      } else {
        Row({ space: 6 }) {
          TextInput({
            placeholder: this.mode === 'remote' ? '远端端口' : '本地端口',
            text: this.mode === 'remote' ? this.fwdRemotePort : this.fwdLocalPort
          })
            .layoutWeight(1)
            .height(34)
            .fontSize(12)
            .fontColor('#E2E8F8')
            .placeholderColor('#6C7086')
            .backgroundColor('#161724')
            .border({ width: 1, color: '#2A2C3E', radius: 8 })
            .onChange((v: string) => {
              if (this.mode === 'remote') {
                this.fwdRemotePort = v;
              } else {
                this.fwdLocalPort = v;
              }
            })

          TextInput({
            placeholder: this.mode === 'remote' ? '本机目标地址' : '远端地址',
            text: this.fwdRemoteHost
          })
            .layoutWeight(2)
            .height(34)
            .fontSize(12)
            .fontColor('#E2E8F8')
            .placeholderColor('#6C7086')
            .backgroundColor('#161724')
            .border({ width: 1, color: '#2A2C3E', radius: 8 })
            .onChange((v: string) => { this.fwdRemoteHost = v; })

          TextInput({
            placeholder: this.mode === 'remote' ? '本机端口' : '远端端口',
            text: this.mode === 'remote' ? this.fwdLocalPort : this.fwdRemotePort
          })
            .layoutWeight(1)
            .height(34)
            .fontSize(12)
            .fontColor('#E2E8F8')
            .placeholderColor('#6C7086')
            .backgroundColor('#161724')
            .border({ width: 1, color: '#2A2C3E', radius: 8 })
            .onChange((v: string) => {
              if (this.mode === 'remote') {
                this.fwdLocalPort = v;
              } else {
                this.fwdRemotePort = v;
              }
            })
        }
        .width('100%')
      }

      Button(
        this.mode === 'socks5'
          ? '启动 -D 动态 SOCKS5 代理'
          : (this.mode === 'remote' ? '启动 -R 反向端口映射' : '启动 -L 本地端口转发'),
        { type: ButtonType.Normal, stateEffect: false }
      )
        .width('100%')
        .height(34)
        .fontSize(12)
        .fontWeight(FontWeight.Medium)
        .backgroundColor(this.mode === 'socks5' ? '#CBA6F7' : (this.mode === 'remote' ? '#FAB387' : '#89B4FA'))
        .fontColor('#11111B')
        .borderRadius(9)
        .onClick(() => this.startTunnel())

      // Active Tunnels List
      if (this.forwards.length > 0) {
        Column({ space: 6 }) {
          Text(`活跃隧道 (${this.forwards.length})`)
            .fontColor('#A6E3A1')
            .fontSize(10)
            .fontWeight(FontWeight.Medium)
            .width('100%')

          ForEach(this.forwards, (f: ActiveForwardItem) => {
            Row({ space: 6 }) {
              Text(this.kindTag(f.kind))
                .fontColor('#11111B')
                .fontSize(9)
                .fontWeight(FontWeight.Bold)
                .padding({ left: 5, right: 5, top: 2, bottom: 2 })
                .backgroundColor(this.kindColor(f.kind))
                .borderRadius(4)

              Text(this.tunnelLabel(f))
                .fontColor('#E2E8F8')
                .fontSize(11)
                .fontFamily('monospace')
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .layoutWeight(1)

              if (f.kind === 'socks5') {
                Button('复制', { type: ButtonType.Normal, stateEffect: false })
                  .height(24)
                  .padding({ left: 8, right: 8 })
                  .fontSize(10)
                  .fontColor('#11111B')
                  .backgroundColor('#CBA6F7')
                  .borderRadius(6)
                  .onClick(() => this.onCopyText(`socks5://127.0.0.1:${f.localPort}`, '已复制 SOCKS5 代理地址'))
              } else if (f.kind !== 'remote') {
                Button('预览', { type: ButtonType.Normal, stateEffect: false })
                  .height(24)
                  .padding({ left: 8, right: 8 })
                  .fontSize(10)
                  .fontColor('#11111B')
                  .backgroundColor('#94E2D5')
                  .borderRadius(6)
                  .onClick(() => this.onOpenBrowserUrl(`http://127.0.0.1:${f.localPort}`))
              }

              Button('停止', { type: ButtonType.Normal, stateEffect: false })
                .height(24)
                .padding({ left: 8, right: 8 })
                .fontSize(10)
                .fontColor('#F38BA8')
                .backgroundColor('#2B1F29')
                .border({ width: 1, color: '#5A3444', radius: 6 })
                .onClick(() => this.stopForward(f.id))
            }
            .width('100%')
            .padding({ left: 8, right: 8, top: 6, bottom: 6 })
            .backgroundColor('#161724')
            .border({ width: 1, color: '#26283A', radius: 8 })
          }, (f: ActiveForwardItem) => `fwd_${f.id}_${f.kind ?? 'l'}_${f.localPort}`)
        }
        .width('100%')
      } else {
        Text('提示：支持 -L 本地转发（一键浏览器预览）、-R 反向暴露本机端口，以及纯 Rust RFC 1928 -D 动态 SOCKS5 代理。')
          .fontColor('#6C7086')
          .fontSize(10)
          .width('100%')
      }
    }
    .width('100%')
    .padding(10)
    .backgroundColor('#1B1C2A')
    .border({ width: 1, color: '#282A3D', radius: 12 })
  }
}
