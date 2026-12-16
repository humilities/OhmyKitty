import { AiNotifyFilterMode } from '../../model/HostStore';
import { AiAlertItem } from '../../services/AiNotifier';
import { formatRelativeTime } from '../../model/WorkspaceState';

/**
 * UX-1 + UX-3: AI Notification Queue, History & Privacy Policy Center (Obsidian Glass).
 * Retains multiple concurrent AI alerts with unread state, filter mode (all / waiting / completed),
 * lock-screen body privacy switch, per-host mute, and one-tap jump straight to the target session.
 */
@Component
export struct AiAlertCenterModal {
  @Prop alerts: AiAlertItem[] = [];
  @Prop notifyFilter: AiNotifyFilterMode = 'all';
  @Prop hideBodyOnLockScreen: boolean = false;
  @Prop mutedHosts: string[] = [];
  @Prop isLandscape: boolean = false;

  onJumpAlert: (item: AiAlertItem, openPrompt: boolean) => void = () => {};
  onChangeFilter: (mode: AiNotifyFilterMode) => void = () => {};
  onToggleHideBody: (hide: boolean) => void = () => {};
  onToggleMuteHost: (hostName: string) => void = () => {};
  onMarkAllRead: () => void = () => {};
  onClearAll: () => void = () => {};
  onClose: () => void = () => {};

  private unreadCount(): number {
    let n = 0;
    for (let i = 0; i < this.alerts.length; i++) {
      if (!this.alerts[i].read) {
        n += 1;
      }
    }
    return n;
  }

  build() {
    Column({ space: 10 }) {
      Row({ space: 8 }) {
        Column({ space: 2 }) {
          Row({ space: 6 }) {
            Text('AI 消息中心')
              .fontColor('#EDF1FF')
              .fontSize(14)
              .fontWeight(FontWeight.Bold)
            if (this.unreadCount() > 0) {
              Text(`${this.unreadCount()} 未读`)
                .fontColor('#11111B')
                .fontSize(9)
                .fontWeight(FontWeight.Bold)
                .padding({ left: 6, right: 6, top: 1, bottom: 1 })
                .backgroundColor('#FAB387')
                .borderRadius(6)
            }
          }
          Text('多任务排队不覆盖 · 点击直接定位原会话')
            .fontColor('#7A829E')
            .fontSize(10)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        if (this.unreadCount() > 0) {
          Button('全部已读', { type: ButtonType.Normal, stateEffect: false })
            .height(26)
            .padding({ left: 9, right: 9 })
            .fontSize(10)
            .fontColor('#89B4FA')
            .backgroundColor('#1A233A')
            .border({ width: 1, color: '#2E4069', radius: 7 })
            .onClick(() => this.onMarkAllRead())
        }

        Button('✕', { type: ButtonType.Normal, stateEffect: false })
          .width(28)
          .height(28)
          .padding(0)
          .fontSize(12)
          .fontColor('#9EA7C4')
          .backgroundColor('#1C2032')
          .border({ width: 1, color: '#2E344D', radius: 8 })
          .onClick(() => this.onClose())
      }
      .width('100%')

      // UX-3 Notification Filter & Privacy Controls
      Row({ space: 5 }) {
        ForEach([
          ['all', '全部提醒'],
          ['waiting_only', '仅等待确认'],
          ['completed_only', '仅任务完成']
        ], (pair: string[]) => {
          Button(pair[1], { type: ButtonType.Normal, stateEffect: false })
            .height(24)
            .padding({ left: 8, right: 8 })
            .fontSize(9)
            .fontColor(this.notifyFilter === pair[0] ? '#11111B' : '#BAC2DE')
            .backgroundColor(this.notifyFilter === pair[0] ? '#89B4FA' : '#191C2B')
            .border({ width: 1, color: this.notifyFilter === pair[0] ? '#89B4FA' : '#2A3047', radius: 6 })
            .onClick(() => this.onChangeFilter(pair[0] as AiNotifyFilterMode))
        }, (pair: string[]) => pair[0])

        Blank()

        Button(this.hideBodyOnLockScreen ? '🔒 锁屏隐正文' : '🔓 显正文', {
          type: ButtonType.Normal,
          stateEffect: false
        })
          .height(24)
          .padding({ left: 8, right: 8 })
          .fontSize(9)
          .fontColor(this.hideBodyOnLockScreen ? '#A6E3A1' : '#9EA7C4')
          .backgroundColor(this.hideBodyOnLockScreen ? '#172920' : '#191C2B')
          .border({ width: 1, color: this.hideBodyOnLockScreen ? '#2B4E3B' : '#2A3047', radius: 6 })
          .onClick(() => this.onToggleHideBody(!this.hideBodyOnLockScreen))
      }
      .width('100%')

      if (this.alerts.length === 0) {
        Column({ space: 6 }) {
          Text('暂无 AI 任务消息')
            .fontColor('#9EA7C4')
            .fontSize(12)
          Text('当远端 Claude / Codex / Gemini (agy) 等待输入确认或完成任务时，通知会按时间排队保留在这里。')
            .fontColor('#6C738F')
            .fontSize(10)
            .textAlign(TextAlign.Center)
        }
        .width('100%')
        .padding({ top: 24, bottom: 24, left: 12, right: 12 })
        .backgroundColor('#141724')
        .border({ width: 1, color: '#23283B', radius: 10 })
      } else {
        Scroll() {
          Column({ space: 7 }) {
            ForEach(this.alerts, (item: AiAlertItem) => {
              Column({ space: 6 }) {
                Row({ space: 6 }) {
                  Row()
                    .width(7)
                    .height(7)
                    .borderRadius(4)
                    .backgroundColor(
                      !item.read
                        ? (item.kind === 'waiting_input' ? '#FAB387' : '#A6E3A1')
                        : '#45475A'
                    )
                  Text(item.title.length > 0 ? item.title : (item.kind === 'waiting_input' ? 'AI 等待输入' : 'AI 任务完成'))
                    .fontColor(item.read ? '#9EA7C4' : '#EDF1FF')
                    .fontSize(12)
                    .fontWeight(item.read ? FontWeight.Normal : FontWeight.Bold)
                    .layoutWeight(1)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                  if (item.repeatCount > 1) {
                    Text(`×${item.repeatCount}`)
                      .fontColor('#F9E2AF')
                      .fontSize(9)
                      .fontFamily('monospace')
                  }
                  Text(formatRelativeTime(item.createdAt))
                    .fontColor('#6C738F')
                    .fontSize(9)
                    .fontFamily('monospace')
                }
                .width('100%')

                Row({ space: 5 }) {
                  if (item.hostName.length > 0) {
                    Text(item.hostName)
                      .fontColor('#89B4FA')
                      .fontSize(9)
                      .fontFamily('monospace')
                      .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                      .backgroundColor('#14192B')
                      .borderRadius(4)
                  }
                  Text(item.source === 'osc99' ? 'OSC 99 精准' : '启发式推测')
                    .fontColor('#7A829E')
                    .fontSize(9)
                    .fontFamily('monospace')
                    .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                    .backgroundColor('#10121C')
                    .borderRadius(4)
                }
                .width('100%')

                if (item.body.length > 0) {
                  Text(item.body)
                    .fontColor('#BAC2DE')
                    .fontSize(11)
                    .maxLines(3)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .width('100%')
                }

                Row({ space: 6 }) {
                  if (item.kind === 'waiting_input') {
                    Button('直达并回复', { type: ButtonType.Normal, stateEffect: false })
                      .height(25)
                      .padding({ left: 9, right: 9 })
                      .fontSize(10)
                      .fontWeight(FontWeight.Medium)
                      .fontColor('#11111B')
                      .backgroundColor('#FAB387')
                      .borderRadius(6)
                      .onClick(() => this.onJumpAlert(item, true))
                  }
                  Button('定位会话', { type: ButtonType.Normal, stateEffect: false })
                    .height(25)
                    .padding({ left: 9, right: 9 })
                    .fontSize(10)
                    .fontColor('#EDF1FF')
                    .backgroundColor('#23283D')
                    .border({ width: 1, color: '#343B59', radius: 6 })
                    .onClick(() => this.onJumpAlert(item, false))

                  if (item.hostName.length > 0) {
                    Blank()
                    Button(this.mutedHosts.includes(item.hostName) ? '取消静音' : '静音此机', {
                      type: ButtonType.Normal,
                      stateEffect: false
                    })
                      .height(24)
                      .padding({ left: 7, right: 7 })
                      .fontSize(9)
                      .fontColor(this.mutedHosts.includes(item.hostName) ? '#F9E2AF' : '#7A829E')
                      .backgroundColor('#161826')
                      .border({ width: 1, color: '#2A3047', radius: 6 })
                      .onClick(() => this.onToggleMuteHost(item.hostName))
                  }
                }
                .width('100%')
              }
              .width('100%')
              .padding(10)
              .backgroundColor(item.read ? '#151824' : '#1B1F30')
              .border({
                width: 1,
                color: item.read ? '#23273A' : (item.kind === 'waiting_input' ? '#5A3E30' : '#2C4A3A'),
                radius: 10
              })
            }, (item: AiAlertItem) => `${item.id}_${item.read ? 1 : 0}_${item.repeatCount}`)
          }
        }
        .align(Alignment.TopStart)
        .constraintSize({ maxHeight: this.isLandscape ? 190 : 320 })

        Row() {
          Blank()
          Button('清空消息历史', { type: ButtonType.Normal, stateEffect: false })
            .height(28)
            .padding({ left: 10, right: 10 })
            .fontSize(10)
            .fontColor('#F38BA8')
            .backgroundColor('#2D1B24')
            .border({ width: 1, color: '#522C3D', radius: 7 })
            .onClick(() => this.onClearAll())
        }
        .width('100%')
      }
    }
    .width('92%')
    .constraintSize({ maxWidth: 520 })
    .margin({ top: this.isLandscape ? 14 : 52 })
    .padding(14)
    .backgroundColor('#F7131522')
    .border({ width: 1, color: '#30354D', radius: 16 })
    .shadow({ radius: 32, color: '#CC000000', offsetX: 0, offsetY: 12 })
  }
}
