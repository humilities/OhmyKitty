import ohmykitty from 'libohmykitty_ohos.so';

export interface TmuxWindowInfo {
  index: number;
  name: string;
  active: boolean;
  panes: number;
  command: string;
}

export interface TmuxSessionInfo {
  name: string;
  windowsCount: number;
  attached: number;
  created: number;
  activity: number;
  windows: TmuxWindowInfo[];
}

export interface TmuxInspectResponse {
  ok: boolean;
  available?: boolean;
  version?: string;
  serverRunning?: boolean;
  sessions?: TmuxSessionInfo[];
  error?: string;
}

interface TmuxActionResponse {
  ok: boolean;
  name?: string;
  readOnly?: boolean;
  protected?: boolean;
  error?: string;
}

/**
 * Sprint 3A: Graphical `tmux` Session & Window Manager.
 *
 * - Inspects remote `tmux` via lightweight SSH exec side-channel (works on both SSH and Mosh)
 * - Lists sessions, attached client count, windows & running commands
 * - Supports Create, Attach, Read-Only Observe (`-r`), Window Jump, Rename, Detach, and 2-tap Kill
 * - Protects desktop tmux viewport sizes (`aggressive-resize on` + `window-size largest/latest`, never `-d`)
 */
@Component
export struct TmuxPanel {
  @Prop isRemoteConnected: boolean = false;
  @Prop hostLabel: string = 'local';
  @Prop protectDesktopSize: boolean = true;
  @Prop @Watch('onRefreshSignal') refreshTrigger: number = 0;

  onToggleProtectDesktop: (enabled: boolean) => void = () => {};
  onAttached: (sessionName: string, readOnly: boolean) => void = () => {};
  onCopyInstallCmd: (cmd: string) => void = () => {};
  onToast: (msg: string) => void = () => {};

  @State busy: boolean = false;
  @State available: boolean = true;
  @State tmuxVersion: string = '';
  @State serverRunning: boolean = false;
  @State sessions: TmuxSessionInfo[] = [];
  @State errorMsg: string = '';

  @State newSessionName: string = '';
  @State renamingSession: string = '';
  @State renameDraft: string = '';
  @State confirmKillSession: string = '';

  aboutToAppear(): void {
    if (this.isRemoteConnected) {
      this.refreshSessions();
    }
  }

  private onRefreshSignal(): void {
    if (this.isRemoteConnected) {
      this.refreshSessions();
    }
  }

  private refreshSessions(): void {
    if (!this.isRemoteConnected) {
      this.sessions = [];
      this.errorMsg = '';
      return;
    }
    this.busy = true;
    this.errorMsg = '';
    this.confirmKillSession = '';
    try {
      const raw = ohmykitty.tmuxInspect();
      const res = JSON.parse(raw) as TmuxInspectResponse;
      if (!res.ok) {
        this.errorMsg = res.error ?? '探测 tmux 失败';
        this.sessions = [];
      } else {
        this.available = res.available === true;
        this.tmuxVersion = res.version ?? '';
        this.serverRunning = res.serverRunning === true;
        this.sessions = res.sessions ?? [];
      }
    } catch (_) {
      this.errorMsg = '解析 tmux 状态失败';
    }
    this.busy = false;
  }

  private createSession(andAttach: boolean): void {
    const clean = this.newSessionName.trim() || `dev-${this.sessions.length + 1}`;
    this.busy = true;
    this.errorMsg = '';
    try {
      const raw = ohmykitty.tmuxCreateSession(clean);
      const res = JSON.parse(raw) as TmuxActionResponse;
      if (!res.ok) {
        this.errorMsg = res.error ?? '新建会话失败';
        this.busy = false;
        return;
      }
      this.newSessionName = '';
      if (andAttach) {
        this.busy = false;
        this.attachSession(clean, false, -1);
      } else {
        this.onToast(`已新建 tmux 会话：${clean}`);
        this.refreshSessions();
      }
    } catch (_) {
      this.errorMsg = '新建会话失败';
      this.busy = false;
    }
  }

  private attachSession(name: string, readOnly: boolean, windowIndex: number): void {
    try {
      const raw = ohmykitty.tmuxAttachSession(
        name,
        readOnly,
        this.protectDesktopSize,
        windowIndex >= 0 ? windowIndex : undefined
      );
      const res = JSON.parse(raw) as TmuxActionResponse;
      if (!res.ok) {
        this.errorMsg = res.error ?? '进入会话失败';
        return;
      }
      this.onAttached(name, readOnly);
    } catch (_) {
      this.errorMsg = '进入会话失败';
    }
  }

  private commitRename(oldName: string): void {
    const next = this.renameDraft.trim();
    if (!next || next === oldName) {
      this.renamingSession = '';
      return;
    }
    try {
      const raw = ohmykitty.tmuxRenameSession(oldName, next);
      const res = JSON.parse(raw) as TmuxActionResponse;
      if (!res.ok) {
        this.errorMsg = res.error ?? '重命名失败';
        return;
      }
      this.renamingSession = '';
      this.renameDraft = '';
      this.onToast(`会话已改名为 ${next}`);
      this.refreshSessions();
    } catch (_) {
      this.errorMsg = '重命名失败';
    }
  }

  private detachSession(name: string): void {
    try {
      const raw = ohmykitty.tmuxDetachSession(name);
      const res = JSON.parse(raw) as TmuxActionResponse;
      if (!res.ok) {
        this.errorMsg = res.error ?? '断开客户端失败';
        return;
      }
      this.onToast(`已断开 ${name} 的附着客户端（后台进程保留）`);
      this.refreshSessions();
    } catch (_) {
      this.errorMsg = '断开客户端失败';
    }
  }

  private killSession(name: string): void {
    if (this.confirmKillSession !== name) {
      this.confirmKillSession = name;
      return;
    }
    this.confirmKillSession = '';
    try {
      const raw = ohmykitty.tmuxKillSession(name);
      const res = JSON.parse(raw) as TmuxActionResponse;
      if (!res.ok) {
        this.errorMsg = res.error ?? '结束会话失败';
        return;
      }
      this.onToast(`已结束 tmux 会话：${name}`);
      this.refreshSessions();
    } catch (_) {
      this.errorMsg = '结束会话失败';
    }
  }

  private formatAge(unixSec: number): string {
    if (!unixSec || unixSec <= 0) {
      return '';
    }
    const diff = Math.max(0, Math.floor(Date.now() / 1000) - unixSec);
    if (diff < 60) {
      return '刚刚活跃';
    }
    if (diff < 3600) {
      return `${Math.floor(diff / 60)}分钟前`;
    }
    if (diff < 86400) {
      return `${Math.floor(diff / 3600)}小时前`;
    }
    return `${Math.floor(diff / 86400)}天前`;
  }

  build() {
    Column({ space: 8 }) {
      // Header bar: tmux status + desktop-size protection toggle + refresh
      Row({ space: 6 }) {
        Text('TMUX 会话工作台')
          .fontColor('#94E2D5')
          .fontSize(11)
          .fontWeight(FontWeight.Medium)
        if (this.tmuxVersion.length > 0) {
          Text(this.tmuxVersion)
            .fontColor('#7F849C')
            .fontSize(10)
            .fontFamily('monospace')
        }
        Blank()
        Button(this.protectDesktopSize ? '桌面尺寸保护 ON' : '桌面尺寸保护 OFF', {
          type: ButtonType.Normal,
          stateEffect: false
        })
          .height(24)
          .padding({ left: 8, right: 8 })
          .fontSize(10)
          .fontColor(this.protectDesktopSize ? '#A6E3A1' : '#7F849C')
          .backgroundColor(this.protectDesktopSize ? '#1F2F28' : '#161724')
          .border({ width: 1, color: this.protectDesktopSize ? '#3B5E48' : '#2A2C3E', radius: 6 })
          .onClick(() => this.onToggleProtectDesktop(!this.protectDesktopSize))

        Button(this.busy ? '...' : $r('app.string.btn_reload'), {
          type: ButtonType.Normal,
          stateEffect: false
        })
          .height(24)
          .padding({ left: 8, right: 8 })
          .fontSize(10)
          .fontColor('#89B4FA')
          .backgroundColor('#161724')
          .border({ width: 1, color: '#2A2C3E', radius: 6 })
          .onClick(() => this.refreshSessions())
      }
      .width('100%')

      if (!this.isRemoteConnected) {
        Column({ space: 6 }) {
          Text('未连接远端主机')
            .fontColor('#CDD6F4')
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
          Text('请先连接 SSH 或 Mosh 主机，再管理远端 tmux 持久化会话（断网/切后台任务不断）。')
            .fontColor('#7F849C')
            .fontSize(11)
        }
        .width('100%')
        .padding(12)
        .alignItems(HorizontalAlign.Start)
        .backgroundColor('#161724')
        .border({ width: 1, color: '#26283A', radius: 10 })
      } else if (!this.available && !this.busy) {
        Column({ space: 8 }) {
          Text(`当前主机 (${this.hostLabel}) 未安装 tmux`)
            .fontColor('#F9E2AF')
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
          Text('建议安装 tmux 以在弱网/熄屏时保留远端编译、Neovim 与 AI Agent 进程。')
            .fontColor('#A6ADC8')
            .fontSize(11)
          Row({ space: 8 }) {
            Button('复制 Ubuntu 安装命令', { type: ButtonType.Normal, stateEffect: false })
              .height(28)
              .padding({ left: 10, right: 10 })
              .fontSize(11)
              .fontColor('#89B4FA')
              .backgroundColor('#24304A')
              .border({ width: 1, color: '#3B4E75', radius: 7 })
              .onClick(() => this.onCopyInstallCmd('sudo apt update && sudo apt install -y tmux'))
          }
        }
        .width('100%')
        .padding(12)
        .alignItems(HorizontalAlign.Start)
        .backgroundColor('#1B1C2A')
        .border({ width: 1, color: '#3B3424', radius: 10 })
      } else {
        // Protective policy hint
        Text(
          this.protectDesktopSize
            ? '🛡 已开启桌面尺寸保护：只读观察用 largest 零干扰，交互加入用 latest，绝不使用 -d 踢掉电脑端。'
            : 'ℹ 已关闭桌面尺寸保护：按远端 tmux 默认窗口尺寸策略附着。'
        )
          .fontColor('#7F849C')
          .fontSize(10)
          .width('100%')

        if (this.errorMsg.length > 0) {
          Text(this.errorMsg)
            .fontColor('#F38BA8')
            .fontSize(11)
            .width('100%')
        }

        // Quick create session bar
        Row({ space: 6 }) {
          TextInput({ placeholder: '新建会话名（如 dev / ai）', text: this.newSessionName })
            .layoutWeight(1)
            .height(32)
            .fontSize(12)
            .fontColor('#E2E8F8')
            .placeholderColor('#585B70')
            .backgroundColor('#12131C')
            .border({ width: 1, color: '#2A2C3E', radius: 8 })
            .onChange((v: string) => {
              this.newSessionName = v;
            })
          Button('新建', { type: ButtonType.Normal, stateEffect: false })
            .height(32)
            .padding({ left: 10, right: 10 })
            .fontSize(11)
            .fontColor('#CDD6F4')
            .backgroundColor('#242638')
            .border({ width: 1, color: '#34374E', radius: 8 })
            .onClick(() => this.createSession(false))
          Button('新建并进入', { type: ButtonType.Normal, stateEffect: false })
            .height(32)
            .padding({ left: 10, right: 10 })
            .fontSize(11)
            .fontWeight(FontWeight.Medium)
            .fontColor('#11111B')
            .backgroundColor('#94E2D5')
            .borderRadius(8)
            .onClick(() => this.createSession(true))
        }
        .width('100%')

        // Sessions list
        if (this.sessions.length === 0 && !this.busy) {
          Text(
            this.serverRunning
              ? '当前没有运行中的 tmux 会话，可在上方新建。'
              : '远端 tmux 服务尚未启动，点击上方「新建并进入」立即开启持久化工作区。'
          )
            .fontColor('#7F849C')
            .fontSize(11)
            .width('100%')
            .padding({ top: 6, bottom: 6 })
        } else {
          Scroll() {
            Column({ space: 7 }) {
              ForEach(this.sessions, (sess: TmuxSessionInfo) => {
                Column({ space: 6 }) {
                  // Row 1: session identity + status badges
                  Row({ space: 6 }) {
                    Row()
                      .width(7)
                      .height(7)
                      .borderRadius(4)
                      .backgroundColor(sess.attached > 0 ? '#A6E3A1' : '#6C7086')
                    Text(sess.name)
                      .fontColor('#E2E8F8')
                      .fontSize(13)
                      .fontFamily('monospace')
                      .fontWeight(FontWeight.Bold)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                    Text(`${sess.windowsCount} 窗`)
                      .fontColor('#89B4FA')
                      .fontSize(9)
                      .fontFamily('monospace')
                      .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                      .backgroundColor('#141520')
                      .borderRadius(4)
                    if (sess.attached > 0) {
                      Text(`${sess.attached} 端在线`)
                        .fontColor('#A6E3A1')
                        .fontSize(9)
                        .fontFamily('monospace')
                        .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                        .backgroundColor('#192A22')
                        .borderRadius(4)
                    } else {
                      Text('后台挂起')
                        .fontColor('#9399B2')
                        .fontSize(9)
                        .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                        .backgroundColor('#141520')
                        .borderRadius(4)
                    }
                    Blank()
                    if (sess.activity > 0) {
                      Text(this.formatAge(sess.activity))
                        .fontColor('#6C7086')
                        .fontSize(9)
                    }
                  }
                  .width('100%')

                  // Optional inline rename bar
                  if (this.renamingSession === sess.name) {
                    Row({ space: 6 }) {
                      TextInput({ text: this.renameDraft, placeholder: '输入新会话名' })
                        .layoutWeight(1)
                        .height(28)
                        .fontSize(11)
                        .fontColor('#E2E8F8')
                        .backgroundColor('#12131C')
                        .border({ width: 1, color: '#89B4FA', radius: 6 })
                        .onChange((v: string) => {
                          this.renameDraft = v;
                        })
                      Button('确定', { type: ButtonType.Normal, stateEffect: false })
                        .height(28)
                        .padding({ left: 9, right: 9 })
                        .fontSize(10)
                        .fontColor('#11111B')
                        .backgroundColor('#A6E3A1')
                        .borderRadius(6)
                        .onClick(() => this.commitRename(sess.name))
                      Button('取消', { type: ButtonType.Normal, stateEffect: false })
                        .height(28)
                        .padding({ left: 8, right: 8 })
                        .fontSize(10)
                        .fontColor('#9399B2')
                        .backgroundColor('#161724')
                        .borderRadius(6)
                        .onClick(() => {
                          this.renamingSession = '';
                        })
                    }
                    .width('100%')
                  }

                  // Row 2: interactive window chips (tap any window to jump straight into it!)
                  if (sess.windows.length > 0) {
                    Scroll() {
                      Row({ space: 5 }) {
                        ForEach(sess.windows, (w: TmuxWindowInfo) => {
                          Button(`#${w.index} ${w.name} (${w.command})`, {
                            type: ButtonType.Normal,
                            stateEffect: false
                          })
                            .height(23)
                            .padding({ left: 7, right: 7 })
                            .fontSize(10)
                            .fontFamily('monospace')
                            .fontColor(w.active ? '#CBA6F7' : '#A6ADC8')
                            .backgroundColor(w.active ? '#26203A' : '#141520')
                            .border({ width: 1, color: w.active ? '#584480' : '#26283A', radius: 6 })
                            .onClick(() => this.attachSession(sess.name, false, w.index))
                        }, (w: TmuxWindowInfo) => `${sess.name}_w_${w.index}_${w.name}`)
                      }
                    }
                    .scrollable(ScrollDirection.Horizontal)
                    .scrollBar(BarState.Off)
                    .width('100%')
                  }

                  // Row 3: Action buttons (Attach / Read-Only / Rename / Detach / Kill)
                  Row({ space: 5 }) {
                    Button('进入', { type: ButtonType.Normal, stateEffect: false })
                      .height(26)
                      .padding({ left: 10, right: 10 })
                      .fontSize(10)
                      .fontWeight(FontWeight.Medium)
                      .fontColor('#11111B')
                      .backgroundColor('#89B4FA')
                      .borderRadius(6)
                      .onClick(() => this.attachSession(sess.name, false, -1))

                    Button('只读观察', { type: ButtonType.Normal, stateEffect: false })
                      .height(26)
                      .padding({ left: 9, right: 9 })
                      .fontSize(10)
                      .fontColor('#94E2D5')
                      .backgroundColor('#1A2C30')
                      .border({ width: 1, color: '#2F555D', radius: 6 })
                      .onClick(() => this.attachSession(sess.name, true, -1))

                    Button('改名', { type: ButtonType.Normal, stateEffect: false })
                      .height(26)
                      .padding({ left: 8, right: 8 })
                      .fontSize(10)
                      .fontColor('#BAC2DE')
                      .backgroundColor('#161724')
                      .border({ width: 1, color: '#2A2C3E', radius: 6 })
                      .onClick(() => {
                        this.renamingSession = sess.name;
                        this.renameDraft = sess.name;
                      })

                    if (sess.attached > 0) {
                      Button('断开端', { type: ButtonType.Normal, stateEffect: false })
                        .height(26)
                        .padding({ left: 8, right: 8 })
                        .fontSize(10)
                        .fontColor('#F9E2AF')
                        .backgroundColor('#29241A')
                        .border({ width: 1, color: '#52462E', radius: 6 })
                        .onClick(() => this.detachSession(sess.name))
                    }

                    Blank()

                    Button(this.confirmKillSession === sess.name ? '确认结束?' : '结束', {
                      type: ButtonType.Normal,
                      stateEffect: false
                    })
                      .height(26)
                      .padding({ left: 8, right: 8 })
                      .fontSize(10)
                      .fontColor(this.confirmKillSession === sess.name ? '#11111B' : '#F38BA8')
                      .backgroundColor(this.confirmKillSession === sess.name ? '#F38BA8' : '#261A22')
                      .border({ width: 1, color: '#5A3444', radius: 6 })
                      .onClick(() => this.killSession(sess.name))
                  }
                  .width('100%')
                }
                .width('100%')
                .padding(10)
                .backgroundColor('#1B1C2A')
                .border({ width: 1, color: '#282A3D', radius: 10 })
              }, (s: TmuxSessionInfo) => `${s.name}_${s.windowsCount}_${s.attached}_${s.activity}`)
            }
          }
          .align(Alignment.TopStart)
          .constraintSize({ maxHeight: 220 })
        }
      }
    }
    .width('100%')
  }
}
