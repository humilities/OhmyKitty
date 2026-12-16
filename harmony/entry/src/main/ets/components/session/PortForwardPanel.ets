import ohmykitty from 'libohmykitty_ohos.so';

export interface ActiveForwardItem {
  id: number;
  localPort: number;
  remoteHost: string;
  remotePort: number;
}

interface ForwardStartResponse {
  ok: boolean;
  id?: number;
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
 * Sprint 4B: Active SSH/Mosh Local Port Forwarding (-L) Manager with Stop & Browser Preview.
 */
@Component
export struct PortForwardPanel {
  @Prop isRemoteConnected: boolean = false;
  @Prop @Watch('onRefreshSignal') refreshTrigger: number = 0;

  onOpenBrowserUrl: (url: string) => void = () => {};
  onToast: (msg: string) => void = () => {};

  @State fwdLocalPort: string = '8080';
  @State fwdRemoteHost: string = '127.0.0.1';
  @State fwdRemotePort: string = '5173';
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

  private startForward(): void {
    const lp = parseInt(this.fwdLocalPort, 10) || 0;
    const rp = parseInt(this.fwdRemotePort, 10);
    const rh = this.fwdRemoteHost.trim() || '127.0.0.1';
    if (!rp || rp < 1 || rp > 65535 || (lp !== 0 && (lp < 1024 || lp > 65535))) {
      this.errorMsg = '本地端口需为 1024–65535（或 0 自动分配），远端端口 1–65535';
      return;
    }
    this.errorMsg = '';
    try {
      const raw = ohmykitty.startLocalForward(lp, rh, rp);
      const res = JSON.parse(raw) as ForwardStartResponse;
      if (res.ok) {
        this.onToast(`隧道已开启：127.0.0.1:${res.localPort} → ${res.remoteHost}:${res.remotePort}`);
        this.refreshForwards();
      } else {
        this.errorMsg = res.error ?? '开启端口转发失败';
      }
    } catch (_) {
      this.errorMsg = '开启端口转发失败';
    }
  }

  private stopForward(id: number): void {
    const ok = ohmykitty.stopLocalForward(id);
    if (ok) {
      this.onToast(`已停止隧道 #${id}`);
      this.refreshForwards();
    }
  }

  build() {
    Column({ space: 10 }) {
      Row() {
        Text('本地端口转发 · -L 127.0.0.1:本地 → 远端:端口')
          .fontColor('#6C7086')
          .fontSize(10)
          .fontFamily('monospace')
          .layoutWeight(1)
        Button($r('app.string.btn_reload'), { type: ButtonType.Normal, stateEffect: false })
          .height(22)
          .padding({ left: 8, right: 8 })
          .fontSize(10)
          .fontColor('#89B4FA')
          .backgroundColor('#161724')
          .border({ width: 1, color: '#2A2C3E', radius: 6 })
          .onClick(() => this.refreshForwards())
      }
      .width('100%')

      if (this.errorMsg.length > 0) {
        Text(this.errorMsg)
          .fontColor('#F38BA8')
          .fontSize(11)
          .width('100%')
      }

      Row({ space: 6 }) {
        TextInput({ placeholder: '本地端口', text: this.fwdLocalPort })
          .layoutWeight(1)
          .height(34)
          .fontSize(12)
          .fontColor('#E2E8F8')
          .placeholderColor('#6C7086')
          .backgroundColor('#161724')
          .border({ width: 1, color: '#2A2C3E', radius: 8 })
          .onChange((v) => { this.fwdLocalPort = v; })

        TextInput({ placeholder: '远端地址', text: this.fwdRemoteHost })
          .layoutWeight(2)
          .height(34)
          .fontSize(12)
          .fontColor('#E2E8F8')
          .placeholderColor('#6C7086')
          .backgroundColor('#161724')
          .border({ width: 1, color: '#2A2C3E', radius: 8 })
          .onChange((v) => { this.fwdRemoteHost = v; })

        TextInput({ placeholder: '远端端口', text: this.fwdRemotePort })
          .layoutWeight(1)
          .height(34)
          .fontSize(12)
          .fontColor('#E2E8F8')
          .placeholderColor('#6C7086')
          .backgroundColor('#161724')
          .border({ width: 1, color: '#2A2C3E', radius: 8 })
          .onChange((v) => { this.fwdRemotePort = v; })
      }
      .width('100%')

      Button($r('app.string.fwd_start'), { type: ButtonType.Normal, stateEffect: false })
        .width('100%')
        .height(34)
        .fontSize(12)
        .fontWeight(FontWeight.Medium)
        .backgroundColor('#89B4FA')
        .fontColor('#11111B')
        .borderRadius(9)
        .onClick(() => this.startForward())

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
              Row()
                .width(7)
                .height(7)
                .borderRadius(4)
                .backgroundColor('#A6E3A1')
              Text(`127.0.0.1:${f.localPort} → ${f.remoteHost}:${f.remotePort}`)
                .fontColor('#E2E8F8')
                .fontSize(11)
                .fontFamily('monospace')
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .layoutWeight(1)

              Button('预览', { type: ButtonType.Normal, stateEffect: false })
                .height(24)
                .padding({ left: 8, right: 8 })
                .fontSize(10)
                .fontColor('#11111B')
                .backgroundColor('#94E2D5')
                .borderRadius(6)
                .onClick(() => this.onOpenBrowserUrl(`http://127.0.0.1:${f.localPort}`))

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
          }, (f: ActiveForwardItem) => `fwd_${f.id}_${f.localPort}`)
        }
        .width('100%')
      } else {
        Text('提示：终端中双击 http://localhost:5173 等本地开发地址，也可一键建隧道并在手机浏览器打开。')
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
