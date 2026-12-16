import ohmykitty from 'libohmykitty_ohos.so';

export type AiSessionState = 'waiting_input' | 'running' | 'completed';

export interface AiSessionItem {
  target: string;
  sessionName: string;
  windowIndex: number;
  windowName: string;
  paneIndex: number;
  toolId: string;
  toolLabel: string;
  status: AiSessionState;
  confidence: string;
  cwd: string;
  command: string;
  tailPreview: string;
  activity: number;
}

interface AiInspectResponse {
  ok: boolean;
  tmuxAvailable?: boolean;
  serverNow?: number;
  sessions?: AiSessionItem[];
  error?: string;
}

interface AiActionResponse {
  ok: boolean;
  readOnly?: boolean;
  error?: string;
}

interface QuickLauncher {
  cmd: string;
  label: string;
  color: string;
}

/**
 * Sprint 3C: Restrained 5-Feature AI Workbench MVP.
 *
 * 1. AI Sessions List (Claude Code / Codex / Gemini / OpenCode / Aider inside tmux, transparently marked as heuristic)
 * 2. One-Tap Enter Session (exact pane selection + desktop size protection + optional read-only observe)
 * 3. Direct Multi-Line AI Prompt Entry (jumps straight into CommandEditor in AI Prompt mode)
 * 4. Waiting-for-Input Alerting + System Notification toggle
 * 5. Task-Completed Alerting + 1-tap OSC 99 Hook setup helper
 */
@Component
export struct AiPanel {
  @Prop isRemoteConnected: boolean = false;
  @Prop hostLabel: string = 'local';
  @Prop activeCwd: string = '';
  @Prop protectDesktopSize: boolean = true;
  @Prop notificationsEnabled: boolean = true;
  @Prop unreadAlertCount: number = 0;
  @Prop @Watch('onRefreshSignal') refreshTrigger: number = 0;

  onToggleNotifications: (enabled: boolean) => void = () => {};
  onEnteredSession: (label: string, readOnly: boolean, openPromptAfter: boolean) => void = () => {};
  onOpenPromptOnly: () => void = () => {};
  onOpenPromptLibrary: () => void = () => {};
  onOpenReadingMode: () => void = () => {};
  onOpenTimeline: () => void = () => {};
  onOpenAlertCenter: () => void = () => {};
  onOpenGitDiff: (cwd: string) => void = () => {};
  onUploadImageToAi: (cwd: string) => void = () => {};
  onDetectedWaitingOrDone: (kind: 'waiting_input' | 'completed', title: string, body: string) => void = () => {};
  onCopyHook: (snippet: string) => void = () => {};
  onToast: (msg: string) => void = () => {};

  @State busy: boolean = false;
  @State tmuxAvailable: boolean = true;
  @State sessions: AiSessionItem[] = [];
  @State errorMsg: string = '';
  @State showHookGuide: boolean = false;
  @State confirmKillSession: string = '';

  private readonly launchers: QuickLauncher[] = [
    { cmd: 'claude', label: 'Claude', color: '#FAB387' },
    { cmd: 'codex', label: 'Codex', color: '#94E2D5' },
    { cmd: 'agy', label: 'Gemini (agy)', color: '#89B4FA' },
    { cmd: 'opencode', label: 'OpenCode', color: '#CBA6F7' },
    { cmd: 'aider', label: 'Aider', color: '#A6E3A1' },
  ];

  private lastAlertedKey: string = '';

  aboutToAppear(): void {
    if (this.isRemoteConnected) {
      this.scanAiSessions();
    }
  }

  private onRefreshSignal(): void {
    if (this.isRemoteConnected) {
      this.scanAiSessions();
    }
  }

  private scanAiSessions(): void {
    if (!this.isRemoteConnected) {
      this.sessions = [];
      this.errorMsg = '';
      return;
    }
    this.busy = true;
    this.errorMsg = '';
    try {
      const raw = ohmykitty.aiInspectSessions();
      const res = JSON.parse(raw) as AiInspectResponse;
      if (!res.ok) {
        this.errorMsg = res.error ?? '扫描远端 AI 会话失败';
        this.sessions = [];
      } else {
        this.tmuxAvailable = res.tmuxAvailable === true;
        this.sessions = res.sessions ?? [];
        // Surface waiting_input highlight once per session state change
        const waiting = this.sessions.find((s) => s.status === 'waiting_input');
        if (waiting) {
          const key = `${waiting.target}:${waiting.activity}:wait`;
          if (key !== this.lastAlertedKey) {
            this.lastAlertedKey = key;
            this.onDetectedWaitingOrDone(
              'waiting_input',
              `${waiting.toolLabel} (${waiting.sessionName}) 等待输入`,
              waiting.tailPreview || '检测到确认提示，请回到终端回复。'
            );
          }
        }
      }
    } catch (_) {
      this.errorMsg = '解析 AI 会话列表失败';
    }
    this.busy = false;
  }

  private enterSession(item: AiSessionItem, readOnly: boolean, openPromptAfter: boolean): void {
    try {
      const raw = ohmykitty.aiEnterSession(
        item.sessionName,
        item.windowIndex,
        item.paneIndex,
        readOnly,
        this.protectDesktopSize
      );
      const res = JSON.parse(raw) as AiActionResponse;
      if (!res.ok) {
        this.errorMsg = res.error ?? '进入 AI 会话失败';
        return;
      }
      this.onEnteredSession(`${item.toolLabel} · ${item.sessionName}`, readOnly, openPromptAfter);
    } catch (_) {
      this.errorMsg = '进入 AI 会话失败';
    }
  }

  private launchTool(cmd: string, label: string): void {
    if (!this.isRemoteConnected) {
      this.onToast('请先连接 SSH 或 Mosh 主机');
      return;
    }
    const suffix = Math.floor(Date.now() / 1000) % 1000;
    const sessName = `ai-${cmd}-${suffix}`;
    this.busy = true;
    this.errorMsg = '';
    try {
      const raw = ohmykitty.aiLaunchSession(
        sessName,
        cmd,
        this.activeCwd.length > 0 ? this.activeCwd : undefined,
        this.protectDesktopSize
      );
      const res = JSON.parse(raw) as AiActionResponse;
      if (!res.ok) {
        this.errorMsg = res.error ?? `启动 ${label} 失败`;
        this.busy = false;
        return;
      }
      this.busy = false;
      this.onEnteredSession(`${label} · ${sessName}`, false, false);
    } catch (_) {
      this.errorMsg = `启动 ${label} 失败`;
      this.busy = false;
    }
  }

  private detachTmuxClient(): void {
    if (!this.isRemoteConnected) {
      return;
    }
    // Send tmux detach prefix (`Ctrl-b d`) so ONLY the phone's tmux client detaches
    // (never disconnects desktop clients), returning cleanly to plain Shell while AI stays alive!
    ohmykitty.sendRawBytes([0x02, 0x64]);
    this.onToast('已脱离 tmux 回到普通 Shell（AI 仍在后台运行）');
  }

  private killAiSession(sessionName: string): void {
    if (this.confirmKillSession !== sessionName) {
      this.confirmKillSession = sessionName;
      return;
    }
    this.confirmKillSession = '';
    try {
      const raw = ohmykitty.tmuxKillSession(sessionName);
      const res = JSON.parse(raw) as AiActionResponse;
      if (res.ok) {
        this.onToast(`已结束 AI 会话：${sessionName}`);
        this.scanAiSessions();
      } else {
        this.errorMsg = res.error ?? '结束会话失败';
      }
    } catch (_) {
      this.errorMsg = '结束会话异常';
    }
  }

  private statusLabel(st: AiSessionState): string {
    if (st === 'waiting_input') return '等待输入';
    if (st === 'completed') return '疑似完成';
    return '运行中';
  }

  private statusColor(st: AiSessionState): string {
    if (st === 'waiting_input') return '#FAB387';
    if (st === 'completed') return '#A6E3A1';
    return '#89B4FA';
  }

  private statusBg(st: AiSessionState): string {
    if (st === 'waiting_input') return '#2B1F1A';
    if (st === 'completed') return '#172720';
    return '#182236';
  }

  private countByStatus(st: AiSessionState): number {
    let n = 0;
    for (let i = 0; i < this.sessions.length; i++) {
      if (this.sessions[i].status === st) {
        n += 1;
      }
    }
    return n;
  }

  private shortCwd(cwd: string): string {
    if (!cwd) {
      return '';
    }
    const parts = cwd.split('/').filter((p) => p.length > 0);
    if (parts.length <= 2) {
      return cwd;
    }
    return `…/${parts[parts.length - 2]}/${parts[parts.length - 1]}`;
  }

  build() {
    Column({ space: 9 }) {
      // Header bar: Title + compact live counters + Notification toggle + Refresh
      Row({ space: 6 }) {
        Text('AI 工作台')
          .fontColor('#E8ECFF')
          .fontSize(12)
          .fontWeight(FontWeight.Bold)

        if (this.isRemoteConnected && this.sessions.length > 0) {
          Row({ space: 8 }) {
            Row({ space: 4 }) {
              Row().width(6).height(6).borderRadius(3).backgroundColor('#FAB387')
              Text(`${this.countByStatus('waiting_input')}`)
                .fontColor('#FAB387')
                .fontSize(10)
                .fontFamily('monospace')
            }
            Row({ space: 4 }) {
              Row().width(6).height(6).borderRadius(3).backgroundColor('#89B4FA')
              Text(`${this.countByStatus('running')}`)
                .fontColor('#89B4FA')
                .fontSize(10)
                .fontFamily('monospace')
            }
            Row({ space: 4 }) {
              Row().width(6).height(6).borderRadius(3).backgroundColor('#A6E3A1')
              Text(`${this.countByStatus('completed')}`)
                .fontColor('#A6E3A1')
                .fontSize(10)
                .fontFamily('monospace')
            }
          }
          .padding({ left: 8, right: 8, top: 3, bottom: 3 })
          .backgroundColor('#121420')
          .border({ width: 1, color: '#25293E', radius: 99 })
        }

        Blank()

        Button(this.notificationsEnabled ? '通知开' : '通知关', {
          type: ButtonType.Normal,
          stateEffect: false
        })
          .height(26)
          .padding({ left: 9, right: 9 })
          .fontSize(10)
          .fontColor(this.notificationsEnabled ? '#A6E3A1' : '#7F849C')
          .backgroundColor(this.notificationsEnabled ? '#172720' : '#161826')
          .border({ width: 1, color: this.notificationsEnabled ? '#2E5440' : '#292D44', radius: 8 })
          .onClick(() => this.onToggleNotifications(!this.notificationsEnabled))

        Button(this.busy ? '...' : $r('app.string.btn_reload'), {
          type: ButtonType.Normal,
          stateEffect: false
        })
          .height(26)
          .padding({ left: 10, right: 10 })
          .fontSize(10)
          .fontColor('#9CC2FF')
          .backgroundColor('#171D30')
          .border({ width: 1, color: '#2B3859', radius: 8 })
          .onClick(() => this.scanAiSessions())
      }
      .width('100%')

      // Action Grid Row 1: Primary CTA + 3 uniform Obsidian Glass actions (zero clutter)
      Row({ space: 6 }) {
        Button('写 Prompt', { type: ButtonType.Normal, stateEffect: false })
          .layoutWeight(1)
          .height(31)
          .padding(0)
          .fontSize(11)
          .fontWeight(FontWeight.Bold)
          .fontColor('#11111B')
          .backgroundColor('#CBA6F7')
          .borderRadius(9)
          .onClick(() => this.onOpenPromptOnly())

        Button('模板库', { type: ButtonType.Normal, stateEffect: false })
          .layoutWeight(1)
          .height(31)
          .padding(0)
          .fontSize(11)
          .fontColor('#DCE3F8')
          .backgroundColor('#181B2A')
          .border({ width: 1, color: '#2B3048', radius: 9 })
          .onClick(() => this.onOpenPromptLibrary())

        Button('阅读模式', { type: ButtonType.Normal, stateEffect: false })
          .layoutWeight(1)
          .height(31)
          .padding(0)
          .fontSize(11)
          .fontColor('#DCE3F8')
          .backgroundColor('#181B2A')
          .border({ width: 1, color: '#2B3048', radius: 9 })
          .onClick(() => this.onOpenReadingMode())

        Button(this.unreadAlertCount > 0 ? `消息 ${this.unreadAlertCount}` : '消息', {
          type: ButtonType.Normal,
          stateEffect: false
        })
          .layoutWeight(1)
          .height(31)
          .padding(0)
          .fontSize(11)
          .fontColor(this.unreadAlertCount > 0 ? '#FAB387' : '#DCE3F8')
          .backgroundColor(this.unreadAlertCount > 0 ? '#271D1A' : '#181B2A')
          .border({ width: 1, color: this.unreadAlertCount > 0 ? '#543A2E' : '#2B3048', radius: 9 })
          .onClick(() => this.onOpenAlertCenter())
      }
      .width('100%')

      // Action Grid Row 2: 4 balanced remote tools (NO duplicate buttons!)
      if (this.isRemoteConnected) {
        Row({ space: 6 }) {
          Button('Git 审查', { type: ButtonType.Normal, stateEffect: false })
            .layoutWeight(1)
            .height(29)
            .padding(0)
            .fontSize(10.5)
            .fontColor('#A6E3A1')
            .backgroundColor('#161B26')
            .border({ width: 1, color: '#28363B', radius: 8 })
            .onClick(() => this.onOpenGitDiff(this.activeCwd))

          Button('传图给 AI', { type: ButtonType.Normal, stateEffect: false })
            .layoutWeight(1)
            .height(29)
            .padding(0)
            .fontSize(10.5)
            .fontColor('#F9E2AF')
            .backgroundColor('#191B26')
            .border({ width: 1, color: '#383431', radius: 8 })
            .onClick(() => this.onUploadImageToAi(this.activeCwd))

          Button('时间线', { type: ButtonType.Normal, stateEffect: false })
            .layoutWeight(1)
            .height(29)
            .padding(0)
            .fontSize(10.5)
            .fontColor('#BAC2DE')
            .backgroundColor('#161826')
            .border({ width: 1, color: '#292D44', radius: 8 })
            .onClick(() => this.onOpenTimeline())

          Button('脱离 tmux', { type: ButtonType.Normal, stateEffect: false })
            .layoutWeight(1)
            .height(29)
            .padding(0)
            .fontSize(10.5)
            .fontColor('#F38BA8')
            .backgroundColor('#211722')
            .border({ width: 1, color: '#422837', radius: 8 })
            .onClick(() => this.detachTmuxClient())
        }
        .width('100%')
      }

      if (!this.isRemoteConnected) {
        Column({ space: 6 }) {
          Text('未连接远端开发机')
            .fontColor('#E2E8F8')
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
          Text('连接 SSH 或 Mosh 后，可自动发现远端 tmux 中的 Claude / Codex / Gemini / OpenCode / Aider 会话，并接收等待输入与任务完成提醒。')
            .fontColor('#7F849C')
            .fontSize(11)
        }
        .width('100%')
        .padding(12)
        .alignItems(HorizontalAlign.Start)
        .backgroundColor('#161826')
        .border({ width: 1, color: '#272B40', radius: 10 })
      } else {
        if (!this.tmuxAvailable && !this.busy) {
          Text(`当前主机 (${this.hostLabel}) 未安装 tmux，AI 会话列表依赖 tmux；OSC 99 通知与多行 AI Prompt 仍可直接使用。`)
            .fontColor('#F9E2AF')
            .fontSize(10)
            .width('100%')
        } else {
          Text('状态基于 tmux 进程与末行文本启发式判断；配置 OSC 99 Hook 可获 100% 精准提醒。')
            .fontColor('#6F7691')
            .fontSize(10)
            .width('100%')
        }

        if (this.errorMsg.length > 0) {
          Text(this.errorMsg)
            .fontColor('#F38BA8')
            .fontSize(11)
            .width('100%')
        }

        // Quick launch strip
        if (this.tmuxAvailable) {
          Row({ space: 6 }) {
            Text('新建')
              .fontColor('#7F849C')
              .fontSize(10)
            Scroll() {
              Row({ space: 6 }) {
                ForEach(this.launchers, (l: QuickLauncher) => {
                  Button(`+ ${l.label}`, { type: ButtonType.Normal, stateEffect: false })
                    .height(26)
                    .padding({ left: 9, right: 9 })
                    .fontSize(10)
                    .fontFamily('monospace')
                    .fontColor(l.color)
                    .backgroundColor('#151825')
                    .border({ width: 1, color: '#2A2F46', radius: 8 })
                    .onClick(() => this.launchTool(l.cmd, l.label))
                }, (l: QuickLauncher) => l.cmd)
              }
              .padding({ right: 12 })
            }
            .scrollable(ScrollDirection.Horizontal)
            .scrollBar(BarState.Off)
            .layoutWeight(1)
          }
          .width('100%')
        }

        // AI Sessions List
        if (this.sessions.length === 0 && !this.busy && this.tmuxAvailable) {
          Column({ space: 4 }) {
            Text('暂未发现运行中的 AI CLI 会话')
              .fontColor('#B8C0D9')
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
            Text('可在上方新建 Claude / Codex / Gemini / OpenCode / Aider，或在电脑端 tmux 中启动后点击「刷新」。')
              .fontColor('#6C7086')
              .fontSize(10)
          }
          .width('100%')
          .padding(11)
          .alignItems(HorizontalAlign.Start)
          .backgroundColor('#151724')
          .border({ width: 1, color: '#262A3E', radius: 10 })
        } else if (this.sessions.length > 0) {
          Scroll() {
            Column({ space: 8 }) {
              ForEach(this.sessions, (item: AiSessionItem) => {
                Column({ space: 7 }) {
                  Row({ space: 6 }) {
                    Text(item.toolLabel)
                      .fontColor('#EEF2FF')
                      .fontSize(12)
                      .fontWeight(FontWeight.Bold)
                    Row({ space: 4 }) {
                      Row()
                        .width(5)
                        .height(5)
                        .borderRadius(3)
                        .backgroundColor(this.statusColor(item.status))
                      Text(this.statusLabel(item.status))
                        .fontColor(this.statusColor(item.status))
                        .fontSize(9.5)
                        .fontWeight(FontWeight.Medium)
                    }
                    .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                    .backgroundColor(this.statusBg(item.status))
                    .borderRadius(6)

                    Text('启发式')
                      .fontColor('#787F99')
                      .fontSize(9)
                      .padding({ left: 5, right: 5, top: 2, bottom: 2 })
                      .backgroundColor('#121420')
                      .borderRadius(5)
                    Blank()
                    Text(item.target)
                      .fontColor('#6C7086')
                      .fontSize(9.5)
                      .fontFamily('monospace')
                  }
                  .width('100%')

                  if (item.cwd.length > 0) {
                    Text(this.shortCwd(item.cwd))
                      .fontColor('#8C94B0')
                      .fontSize(10)
                      .fontFamily('monospace')
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .width('100%')
                  }

                  if (item.tailPreview.length > 0) {
                    Text(item.tailPreview)
                      .fontColor(item.status === 'waiting_input' ? '#FCE8D5' : '#A6ADC8')
                      .fontSize(10)
                      .fontFamily('monospace')
                      .maxLines(2)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .width('100%')
                      .padding({ left: 8, right: 8, top: 5, bottom: 5 })
                      .backgroundColor('#10121C')
                      .border({ width: 1, color: '#202436', radius: 7 })
                  }

                  Row({ space: 6 }) {
                    Button('进入', { type: ButtonType.Normal, stateEffect: false })
                      .layoutWeight(1)
                      .height(28)
                      .fontSize(10.5)
                      .fontWeight(FontWeight.Medium)
                      .fontColor('#11111B')
                      .backgroundColor(item.status === 'waiting_input' ? '#FAB387' : '#89B4FA')
                      .borderRadius(7)
                      .onClick(() => this.enterSession(item, false, false))

                    Button('发 Prompt', { type: ButtonType.Normal, stateEffect: false })
                      .layoutWeight(1)
                      .height(28)
                      .fontSize(10.5)
                      .fontWeight(FontWeight.Medium)
                      .fontColor('#11111B')
                      .backgroundColor('#CBA6F7')
                      .borderRadius(7)
                      .onClick(() => this.enterSession(item, false, true))

                    Button('只读', { type: ButtonType.Normal, stateEffect: false })
                      .height(28)
                      .padding({ left: 9, right: 9 })
                      .fontSize(10)
                      .fontColor('#94E2D5')
                      .backgroundColor('#162328')
                      .border({ width: 1, color: '#28454C', radius: 7 })
                      .onClick(() => this.enterSession(item, true, false))

                    Button('Diff', { type: ButtonType.Normal, stateEffect: false })
                      .height(28)
                      .padding({ left: 8, right: 8 })
                      .fontSize(10)
                      .fontColor('#F9E2AF')
                      .backgroundColor('#221E18')
                      .border({ width: 1, color: '#453B29', radius: 7 })
                      .onClick(() => this.onOpenGitDiff(item.cwd || this.activeCwd))

                    Button(this.confirmKillSession === item.sessionName ? '确认' : '结束', {
                      type: ButtonType.Normal,
                      stateEffect: false
                    })
                      .height(28)
                      .padding({ left: 8, right: 8 })
                      .fontSize(10)
                      .fontColor(this.confirmKillSession === item.sessionName ? '#11111B' : '#F38BA8')
                      .backgroundColor(this.confirmKillSession === item.sessionName ? '#F38BA8' : '#231822')
                      .border({ width: 1, color: this.confirmKillSession === item.sessionName ? '#F38BA8' : '#452A38', radius: 7 })
                      .onClick(() => this.killAiSession(item.sessionName))
                  }
                  .width('100%')
                }
                .width('100%')
                .padding(10)
                .backgroundColor('#171A28')
                .border({
                  width: 1,
                  color: item.status === 'waiting_input' ? '#FAB387' : '#292D44',
                  radius: 11
                })
              }, (item: AiSessionItem) => `${item.target}_${item.status}_${item.activity}`)
            }
          }
          .align(Alignment.TopStart)
          .constraintSize({ maxHeight: 205 })
        }

        // Collapsible OSC 99 deterministic Hook guide
        Column({ space: 6 }) {
          Row() {
            Text('精准提醒 Hook 配置（OSC 99 · 零误报）')
              .fontColor('#94E2D5')
              .fontSize(10.5)
              .fontWeight(FontWeight.Medium)
              .layoutWeight(1)
            Text(this.showHookGuide ? '收起 ▴' : '展开 ▾')
              .fontColor('#7F849C')
              .fontSize(10)
          }
          .width('100%')
          .onClick(() => {
            this.showHookGuide = !this.showHookGuide;
          })

          if (this.showHookGuide) {
            Text('在 Claude Code / Codex / Shell Hook 中输出 OSC 99 序列，即可触发鸿蒙原生通知与顶部动作条：')
              .fontColor('#A6ADC8')
              .fontSize(10)
              .width('100%')
            Row({ space: 6 }) {
              Button('复制「等待输入」Hook', { type: ButtonType.Normal, stateEffect: false })
                .layoutWeight(1)
                .height(27)
                .fontSize(10)
                .fontColor('#FAB387')
                .backgroundColor('#261D19')
                .border({ width: 1, color: '#4E352B', radius: 7 })
                .onClick(() => {
                  this.onCopyHook("printf '\\033]99;;Waiting for input\\033\\\\'");
                })
              Button('复制「任务完成」Hook', { type: ButtonType.Normal, stateEffect: false })
                .layoutWeight(1)
                .height(27)
                .fontSize(10)
                .fontColor('#A6E3A1')
                .backgroundColor('#182720')
                .border({ width: 1, color: '#2D4F3C', radius: 7 })
                .onClick(() => {
                  this.onCopyHook("printf '\\033]99;;Task completed\\033\\\\'");
                })
            }
            .width('100%')
          }
        }
        .width('100%')
        .padding(9)
        .backgroundColor('#151724')
        .border({ width: 1, color: '#262A3E', radius: 10 })
      }
    }
    .width('100%')
  }
}
