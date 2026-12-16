import { HostEnv, HostProfile } from '../../model/HostStore';
import { ProjectEntryAction, ProjectWorkspace, RecentFileRecord } from '../../model/ProjectStore';
import { formatRelativeTime, SavedTabSnapshot, SessionConnectionState } from '../../model/WorkspaceState';
import { AiAlertItem } from '../../services/AiNotifier';

export interface HomeActiveTabSummary {
  id: number;
  label: string;
  hostName: string;
  connState: SessionConnectionState;
  env: HostEnv;
}

/**
 * UX-2: 3-Second "Continue Work" Mobile Home Dashboard (Obsidian Glass).
 * Brings together Resume Last Workspace, Live Sessions & AI Alerts, Project Workspaces,
 * Quick Devices, Recent SFTP Files, and Drafts into a single scannable launchpad.
 */
@Component
export struct HomeDashboard {
  @Prop projects: ProjectWorkspace[] = [];
  @Prop hosts: HostProfile[] = [];
  @Prop activeTabs: HomeActiveTabSummary[] = [];
  @Prop recoveryTabs: SavedTabSnapshot[] = [];
  @Prop recoverySavedAt: number = 0;
  @Prop aiAlerts: AiAlertItem[] = [];
  @Prop recentFiles: RecentFileRecord[] = [];
  @Prop draftCount: number = 0;
  @Prop isLandscape: boolean = false;

  onOpenSearch: () => void = () => {};
  onOpenSettings: () => void = () => {};
  onEnterTerminal: () => void = () => {};
  onResumeWorkspace: () => void = () => {};
  onFocusTab: (tabId: number) => void = () => {};
  onOpenAiAlerts: () => void = () => {};
  onJumpAiAlert: (item: AiAlertItem) => void = () => {};
  onOpenProject: (project: ProjectWorkspace, action: ProjectEntryAction) => void = () => {};
  onCreateProject: () => void = () => {};
  onEditProject: (project: ProjectWorkspace) => void = () => {};
  onConnectHost: (host: HostProfile) => void = () => {};
  onOpenHostsPanel: () => void = () => {};
  onOpenRecentFile: (rec: RecentFileRecord) => void = () => {};
  onOpenDraftCenter: () => void = () => {};

  private hostNameById(hostId: string): string {
    const found = this.hosts.find((h: HostProfile) => h.id === hostId);
    return found ? found.name : '未绑定主机';
  }

  private remoteActiveTabs(): HomeActiveTabSummary[] {
    return this.activeTabs.filter((t: HomeActiveTabSummary) => t.connState !== 'local');
  }

  private unreadAlerts(): AiAlertItem[] {
    return this.aiAlerts.filter((a: AiAlertItem) => !a.read);
  }

  private quickHosts(): HostProfile[] {
    const pinned = this.hosts.filter((h: HostProfile) => h.pinned === true);
    const rest = this.hosts.filter((h: HostProfile) => h.pinned !== true);
    return [...pinned, ...rest].slice(0, 8);
  }

  private fileBaseName(path: string): string {
    const parts = path.split('/').filter((s: string) => s.length > 0);
    return parts.length > 0 ? parts[parts.length - 1] : path;
  }

  private continueSummaryTitle(): string {
    const remote = this.remoteActiveTabs();
    if (remote.length > 0) {
      return remote[0].hostName || remote[0].label;
    }
    if (this.recoveryTabs.length > 0) {
      const firstRemote = this.recoveryTabs.find((t: SavedTabSnapshot) => t.wasRemote);
      if (firstRemote) {
        return firstRemote.hostName || firstRemote.label;
      }
      return this.recoveryTabs[0].label;
    }
    return '';
  }

  private continueSummarySub(): string {
    const remote = this.remoteActiveTabs();
    if (remote.length > 0) {
      return `${remote.length} 个活跃远程会话 · 点击立即回到终端`;
    }
    if (this.recoveryTabs.length > 0) {
      return `${this.recoveryTabs.length} 个上次保存标签 · ${formatRelativeTime(this.recoverySavedAt)}`;
    }
    return '';
  }

  build() {
    Column() {
      Column({ space: 11 }) {
        // Header Row
        Row({ space: 8 }) {
          Column({ space: 1 }) {
            Text('OhmyKitty')
              .fontColor('#EDF1FF')
              .fontSize(17)
              .fontWeight(FontWeight.Bold)
            Text('移动远程开发工作台')
              .fontColor('#7A829E')
              .fontSize(10)
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)

          if (this.draftCount > 0) {
            Button(`草稿 ${this.draftCount}`, { type: ButtonType.Normal, stateEffect: false })
              .height(28)
              .padding({ left: 9, right: 9 })
              .fontSize(10)
              .fontColor('#89B4FA')
              .backgroundColor('#182238')
              .border({ width: 1, color: '#2E4069', radius: 8 })
              .onClick(() => this.onOpenDraftCenter())
          }

          Button('⚙', { type: ButtonType.Normal, stateEffect: false })
            .width(30)
            .height(30)
            .padding(0)
            .fontSize(14)
            .fontColor('#BAC2DE')
            .backgroundColor('#1B1F30')
            .border({ width: 1, color: '#2C324A', radius: 9 })
            .onClick(() => this.onOpenSettings())

          Button('终端 ✕', { type: ButtonType.Normal, stateEffect: false })
            .height(30)
            .padding({ left: 10, right: 10 })
            .fontSize(11)
            .fontWeight(FontWeight.Medium)
            .fontColor('#11111B')
            .backgroundColor('#A6E3A1')
            .borderRadius(9)
            .onClick(() => this.onEnterTerminal())
        }
        .width('100%')

        // Unified Global Search Trigger Pill
        Row({ space: 8 }) {
          Text('⌘')
            .fontColor('#89B4FA')
            .fontSize(13)
            .fontWeight(FontWeight.Bold)
          Text('搜索主机、项目、会话、文件、草稿或设置...')
            .fontColor('#7A829E')
            .fontSize(12)
            .layoutWeight(1)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .width('100%')
        .height(38)
        .padding({ left: 12, right: 12 })
        .backgroundColor('#0C0E17')
        .border({ width: 1, color: '#2B314A', radius: 11 })
        .onClick(() => this.onOpenSearch())

        Scroll() {
          Column({ space: 12 }) {
            // 1. Continue Work Hero Card
            if (this.continueSummaryTitle().length > 0) {
              Column({ space: 7 }) {
                Row({ space: 6 }) {
                  Text('继续工作')
                    .fontColor('#89B4FA')
                    .fontSize(10)
                    .fontWeight(FontWeight.Bold)
                    .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                    .backgroundColor('#162038')
                    .borderRadius(5)
                  if (this.unreadAlerts().length > 0) {
                    Text(`⏳ ${this.unreadAlerts().length} 条 AI 待处理`)
                      .fontColor('#FAB387')
                      .fontSize(10)
                      .fontWeight(FontWeight.Medium)
                      .onClick(() => this.onOpenAiAlerts())
                  }
                  Blank()
                }
                .width('100%')

                Row({ space: 10 }) {
                  Column({ space: 3 }) {
                    Text(this.continueSummaryTitle())
                      .fontColor('#EDF1FF')
                      .fontSize(15)
                      .fontWeight(FontWeight.Bold)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                    Text(this.continueSummarySub())
                      .fontColor('#8A93B2')
                      .fontSize(10)
                      .fontFamily('monospace')
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                  }
                  .alignItems(HorizontalAlign.Start)
                  .layoutWeight(1)

                  Button(this.remoteActiveTabs().length > 0 ? '回到终端 →' : '恢复工作 →', {
                    type: ButtonType.Normal,
                    stateEffect: false
                  })
                    .height(32)
                    .padding({ left: 12, right: 12 })
                    .fontSize(11)
                    .fontWeight(FontWeight.Medium)
                    .fontColor('#11111B')
                    .backgroundColor('#89B4FA')
                    .borderRadius(9)
                    .onClick(() => {
                      if (this.remoteActiveTabs().length > 0) {
                        this.onEnterTerminal();
                      } else {
                        this.onResumeWorkspace();
                      }
                    })
                }
                .width('100%')
              }
              .width('100%')
              .padding(12)
              .backgroundColor('#171B2C')
              .border({ width: 1, color: '#334168', radius: 13 })
            }

            // 2. Live Sessions & Unread AI Alerts Strip
            if (this.remoteActiveTabs().length > 0 || this.unreadAlerts().length > 0) {
              Column({ space: 6 }) {
                Row() {
                  Text('实时会话与 AI 动态')
                    .fontColor('#9EA7C4')
                    .fontSize(11)
                    .fontWeight(FontWeight.Medium)
                  Blank()
                  if (this.aiAlerts.length > 0) {
                    Text(`全部消息 (${this.aiAlerts.length}) >`)
                      .fontColor('#FAB387')
                      .fontSize(10)
                      .onClick(() => this.onOpenAiAlerts())
                  }
                }
                .width('100%')

                ForEach(this.unreadAlerts().slice(0, 3), (al: AiAlertItem) => {
                  Row({ space: 8 }) {
                    Row()
                      .width(7)
                      .height(7)
                      .borderRadius(4)
                      .backgroundColor(al.kind === 'waiting_input' ? '#FAB387' : '#A6E3A1')
                    Column({ space: 1 }) {
                      Text(`${al.hostName || 'AI'} · ${al.title || (al.kind === 'waiting_input' ? '等待确认' : '已完成')}`)
                        .fontColor('#EDF1FF')
                        .fontSize(11)
                        .fontWeight(FontWeight.Medium)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                      if (al.body.length > 0) {
                        Text(al.body)
                          .fontColor('#8A93B2')
                          .fontSize(10)
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                      }
                    }
                    .alignItems(HorizontalAlign.Start)
                    .layoutWeight(1)

                    Text(formatRelativeTime(al.createdAt))
                      .fontColor('#6C738F')
                      .fontSize(9)
                      .fontFamily('monospace')
                  }
                  .width('100%')
                  .padding({ left: 10, right: 10, top: 8, bottom: 8 })
                  .backgroundColor('#201A1E')
                  .border({ width: 1, color: '#4B3630', radius: 10 })
                  .onClick(() => this.onJumpAiAlert(al))
                }, (al: AiAlertItem) => `home_al_${al.id}_${al.repeatCount}`)

                ForEach(this.remoteActiveTabs(), (tab: HomeActiveTabSummary) => {
                  Row({ space: 8 }) {
                    Row()
                      .width(7)
                      .height(7)
                      .borderRadius(4)
                      .backgroundColor(
                        tab.connState === 'connected' ? '#A6E3A1' :
                        (tab.connState === 'connecting' || tab.connState === 'reconnecting' ? '#F9E2AF' : '#F38BA8')
                      )
                    Text(tab.hostName || tab.label)
                      .fontColor('#EDF1FF')
                      .fontSize(11)
                      .layoutWeight(1)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                    Text(
                      tab.connState === 'connected' ? '在线' :
                      (tab.connState === 'connecting' ? '连接中' :
                      (tab.connState === 'reconnecting' ? '重连中' : '已断开'))
                    )
                      .fontColor(tab.connState === 'connected' ? '#A6E3A1' : '#F9E2AF')
                      .fontSize(9)
                      .fontFamily('monospace')
                  }
                  .width('100%')
                  .padding({ left: 10, right: 10, top: 7, bottom: 7 })
                  .backgroundColor('#171A29')
                  .border({ width: 1, color: '#262B40', radius: 9 })
                  .onClick(() => this.onFocusTab(tab.id))
                }, (tab: HomeActiveTabSummary) => `home_tab_${tab.id}_${tab.connState}`)
              }
              .width('100%')
            }

            // 3. Project Workspaces (Core Differentiator)
            Column({ space: 7 }) {
              Row() {
                Text(`项目工作区 (${this.projects.length})`)
                  .fontColor('#9EA7C4')
                  .fontSize(11)
                  .fontWeight(FontWeight.Medium)
                Blank()
                Button('+ 新建项目', { type: ButtonType.Normal, stateEffect: false })
                  .height(25)
                  .padding({ left: 9, right: 9 })
                  .fontSize(10)
                  .fontColor('#11111B')
                  .backgroundColor('#CBA6F7')
                  .borderRadius(7)
                  .onClick(() => this.onCreateProject())
              }
              .width('100%')

              if (this.projects.length === 0) {
                Column({ space: 6 }) {
                  Text('将「主机 + 目录 + tmux + AI 工具 + 预览端口」绑定为一个项目')
                    .fontColor('#BAC2DE')
                    .fontSize(11)
                    .textAlign(TextAlign.Center)
                  Text('下次打开首页点一下项目，即可直达终端、AI 工作台、SFTP 目录或 Git Diff。')
                    .fontColor('#6C738F')
                    .fontSize(10)
                    .textAlign(TextAlign.Center)
                }
                .width('100%')
                .padding({ top: 14, bottom: 14, left: 12, right: 12 })
                .backgroundColor('#151826')
                .border({ width: 1, color: '#252A3F', radius: 11 })
                .onClick(() => this.onCreateProject())
              } else {
                ForEach(this.projects, (proj: ProjectWorkspace) => {
                  Column({ space: 7 }) {
                    Row({ space: 7 }) {
                      Row()
                        .width(9)
                        .height(9)
                        .borderRadius(5)
                        .backgroundColor(proj.accentColor || '#89B4FA')
                      Column({ space: 1 }) {
                        Row({ space: 5 }) {
                          if (proj.pinned) {
                            Text('★')
                              .fontColor('#F9E2AF')
                              .fontSize(10)
                          }
                          Text(proj.name)
                            .fontColor('#EDF1FF')
                            .fontSize(13)
                            .fontWeight(FontWeight.Bold)
                            .maxLines(1)
                            .textOverflow({ overflow: TextOverflow.Ellipsis })
                          Text(this.hostNameById(proj.hostId))
                            .fontColor('#89B4FA')
                            .fontSize(9)
                            .fontFamily('monospace')
                            .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                            .backgroundColor('#13192C')
                            .borderRadius(4)
                            .maxLines(1)
                        }
                        Text(
                          `${proj.workDir}${proj.tmuxSession ? ` · tmux:${proj.tmuxSession}` : ''}${proj.defaultAiTool ? ` · ${proj.defaultAiTool}` : ''}`
                        )
                          .fontColor('#7A829E')
                          .fontSize(10)
                          .fontFamily('monospace')
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                      }
                      .alignItems(HorizontalAlign.Start)
                      .layoutWeight(1)

                      Button('编辑', { type: ButtonType.Normal, stateEffect: false })
                        .height(24)
                        .padding({ left: 7, right: 7 })
                        .fontSize(9)
                        .fontColor('#9EA7C4')
                        .backgroundColor('#22263A')
                        .borderRadius(6)
                        .onClick(() => this.onEditProject(proj))
                    }
                    .width('100%')

                    Row({ space: 6 }) {
                      Button('终端', { type: ButtonType.Normal, stateEffect: false })
                        .layoutWeight(1)
                        .height(26)
                        .fontSize(10)
                        .fontWeight(FontWeight.Medium)
                        .fontColor('#11111B')
                        .backgroundColor('#89B4FA')
                        .borderRadius(7)
                        .onClick(() => this.onOpenProject(proj, 'terminal'))

                      Button('AI', { type: ButtonType.Normal, stateEffect: false })
                        .layoutWeight(1)
                        .height(26)
                        .fontSize(10)
                        .fontColor('#CBA6F7')
                        .backgroundColor('#231D34')
                        .border({ width: 1, color: '#41355E', radius: 7 })
                        .onClick(() => this.onOpenProject(proj, 'ai'))

                      Button('文件', { type: ButtonType.Normal, stateEffect: false })
                        .layoutWeight(1)
                        .height(26)
                        .fontSize(10)
                        .fontColor('#94E2D5')
                        .backgroundColor('#17262A')
                        .border({ width: 1, color: '#2B4A52', radius: 7 })
                        .onClick(() => this.onOpenProject(proj, 'sftp'))

                      Button('Git', { type: ButtonType.Normal, stateEffect: false })
                        .layoutWeight(1)
                        .height(26)
                        .fontSize(10)
                        .fontColor('#A6E3A1')
                        .backgroundColor('#172920')
                        .border({ width: 1, color: '#2B4E3B', radius: 7 })
                        .onClick(() => this.onOpenProject(proj, 'git'))

                      if (proj.devPort > 0) {
                        Button(`:${proj.devPort}`, { type: ButtonType.Normal, stateEffect: false })
                          .height(26)
                          .padding({ left: 7, right: 7 })
                          .fontSize(10)
                          .fontFamily('monospace')
                          .fontColor('#F9E2AF')
                          .backgroundColor('#262218')
                          .border({ width: 1, color: '#4D442A', radius: 7 })
                          .onClick(() => this.onOpenProject(proj, 'preview'))
                      }
                    }
                    .width('100%')
                  }
                  .width('100%')
                  .padding(10)
                  .backgroundColor('#181B2B')
                  .border({ width: 1, color: '#272C42', radius: 11 })
                }, (proj: ProjectWorkspace) => `${proj.id}_${proj.lastOpenedAt}_${proj.pinned ? 1 : 0}`)
              }
            }
            .width('100%')

            // 4. Quick Devices Strip
            Column({ space: 6 }) {
              Row() {
                Text('常用设备')
                  .fontColor('#9EA7C4')
                  .fontSize(11)
                  .fontWeight(FontWeight.Medium)
                Blank()
                Text('管理全部 >')
                  .fontColor('#89B4FA')
                  .fontSize(10)
                  .onClick(() => this.onOpenHostsPanel())
              }
              .width('100%')

              Scroll() {
                Row({ space: 7 }) {
                  ForEach(this.quickHosts(), (h: HostProfile) => {
                    Button(
                      `${h.pinned ? '★ ' : ''}${h.name}`,
                      { type: ButtonType.Normal, stateEffect: false }
                    )
                      .height(30)
                      .padding({ left: 11, right: 11 })
                      .fontSize(11)
                      .fontColor(h.env === 'prod' ? '#F38BA8' : '#EDF1FF')
                      .backgroundColor('#191D2E')
                      .border({ width: 1, color: h.env === 'prod' ? '#522C3D' : '#2C324B', radius: 9 })
                      .onClick(() => this.onConnectHost(h))
                  }, (h: HostProfile) => `qh_${h.id}_${h.name}`)

                  Button('+ 添加主机', { type: ButtonType.Normal, stateEffect: false })
                    .height(30)
                    .padding({ left: 11, right: 11 })
                    .fontSize(11)
                    .fontColor('#89B4FA')
                    .backgroundColor('#141A2C')
                    .border({ width: 1, color: '#2B3A63', radius: 9 })
                    .onClick(() => this.onOpenHostsPanel())
                }
              }
              .scrollable(ScrollDirection.Horizontal)
              .scrollBar(BarState.Off)
              .width('100%')
            }
            .width('100%')

            // 5. Recent SFTP Files
            if (this.recentFiles.length > 0) {
              Column({ space: 6 }) {
                Text('最近打开的远端文件')
                  .fontColor('#9EA7C4')
                  .fontSize(11)
                  .fontWeight(FontWeight.Medium)
                  .width('100%')

                ForEach(this.recentFiles.slice(0, 5), (rec: RecentFileRecord) => {
                  Row({ space: 8 }) {
                    Text('FILE')
                      .fontColor('#94E2D5')
                      .fontSize(9)
                      .fontFamily('monospace')
                      .padding({ left: 5, right: 5, top: 2, bottom: 2 })
                      .backgroundColor('#121B22')
                      .borderRadius(4)
                    Column({ space: 1 }) {
                      Text(this.fileBaseName(rec.remotePath))
                        .fontColor('#EDF1FF')
                        .fontSize(11)
                        .fontWeight(FontWeight.Medium)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                      Text(`${rec.hostName} · ${rec.remotePath}`)
                        .fontColor('#7A829E')
                        .fontSize(9)
                        .fontFamily('monospace')
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                    }
                    .alignItems(HorizontalAlign.Start)
                    .layoutWeight(1)

                    Text(formatRelativeTime(rec.openedAt))
                      .fontColor('#6C738F')
                      .fontSize(9)
                      .fontFamily('monospace')
                  }
                  .width('100%')
                  .padding({ left: 10, right: 10, top: 7, bottom: 7 })
                  .backgroundColor('#161927')
                  .border({ width: 1, color: '#24293D', radius: 9 })
                  .onClick(() => this.onOpenRecentFile(rec))
                }, (rec: RecentFileRecord) => `${rec.id}_${rec.openedAt}`)
              }
              .width('100%')
            }
          }
          .padding({ bottom: 8 })
        }
        .align(Alignment.TopStart)
        .layoutWeight(1)
        .scrollBar(BarState.Off)
      }
      .width(this.isLandscape ? '86%' : '94%')
      .constraintSize({ maxWidth: 660, maxHeight: this.isLandscape ? '92%' : '88%' })
      .padding(14)
      .backgroundColor('#F7121420')
      .border({ width: 1, color: '#30354D', radius: 18 })
      .shadow({ radius: 36, color: '#DD000000', offsetX: 0, offsetY: 14 })
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
    .backgroundColor('#AA0B0C14')
  }
}
