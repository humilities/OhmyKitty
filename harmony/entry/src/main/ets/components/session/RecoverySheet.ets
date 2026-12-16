import { HostEnv } from '../../model/HostStore';
import { formatRelativeTime, SavedTabSnapshot } from '../../model/WorkspaceState';

@Component
export struct RecoverySheet {
  @Prop savedTabs: SavedTabSnapshot[] = [];
  @Prop savedAt: number = 0;
  @Prop isLandscape: boolean = false;

  onRestoreAll: () => void = () => {};
  onRestoreLayoutOnly: () => void = () => {};
  onRestoreOne: (tab: SavedTabSnapshot) => void = () => {};
  onDismiss: () => void = () => {};

  private envDotColor(env?: HostEnv): string {
    if (env === 'prod') return '#F38BA8';
    if (env === 'dev') return '#A6E3A1';
    if (env === 'test') return '#89B4FA';
    return '#94E2D5';
  }

  private splitLabel(tab: SavedTabSnapshot): string {
    if (tab.splitMode === 'h') {
      return `左右分屏 ${Math.round(tab.splitRatio * 100)}%`;
    }
    if (tab.splitMode === 'v') {
      return `上下分屏 ${Math.round(tab.splitRatio * 100)}%`;
    }
    return '单窗格';
  }

  private remoteCount(): number {
    let n = 0;
    for (let i = 0; i < this.savedTabs.length; i++) {
      if (this.savedTabs[i].wasRemote) {
        n += 1;
      }
    }
    return n;
  }

  build() {
    Column({ space: 10 }) {
      Row({ space: 8 }) {
        Column({ space: 2 }) {
          Text($r('app.string.recovery_title'))
            .fontColor('#EDF1FF')
            .fontSize(14)
            .fontWeight(FontWeight.Bold)
          Text(`${this.savedTabs.length} 个标签 · ${this.remoteCount()} 个远程会话 · ${formatRelativeTime(this.savedAt)}`)
            .fontColor('#8A93B2')
            .fontSize(10)
            .fontFamily('monospace')
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Button('✕', { type: ButtonType.Normal, stateEffect: false })
          .width(28)
          .height(28)
          .padding(0)
          .fontSize(11)
          .fontColor('#CDD6F4')
          .backgroundColor('#1C2032')
          .border({ width: 1, color: '#2E344D', radius: 8 })
          .onClick(() => this.onDismiss())
      }
      .width('100%')

      Scroll() {
        Column({ space: 7 }) {
          ForEach(this.savedTabs, (tab: SavedTabSnapshot, idx: number) => {
            Row({ space: 8 }) {
              Row()
                .width(8)
                .height(8)
                .borderRadius(4)
                .backgroundColor(tab.wasRemote ? this.envDotColor(tab.env) : '#6C7086')

              Column({ space: 2 }) {
                Row({ space: 6 }) {
                  Text(`#${idx + 1} ${tab.hostName || tab.label}`)
                    .fontColor('#EDF1FF')
                    .fontSize(12)
                    .fontWeight(FontWeight.Medium)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                  if (tab.wasRemote && tab.protocol) {
                    Text(tab.protocol.toUpperCase())
                      .fontColor(tab.protocol === 'mosh' ? '#94E2D5' : '#89B4FA')
                      .fontSize(9)
                      .fontFamily('monospace')
                      .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                      .backgroundColor('#10121C')
                      .borderRadius(4)
                  }
                  if (tab.tmuxSession && tab.tmuxSession.length > 0) {
                    Text(`tmux:${tab.tmuxSession}`)
                      .fontColor('#CBA6F7')
                      .fontSize(9)
                      .fontFamily('monospace')
                      .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                      .backgroundColor('#1F1930')
                      .borderRadius(4)
                      .maxLines(1)
                  }
                }
                Text(
                  `${this.splitLabel(tab)}${tab.lastCwd && tab.lastCwd.length > 0 ? ` · ${tab.lastCwd}` : ''} · ${formatRelativeTime(tab.lastActiveAt)}`
                )
                  .fontColor('#7A829E')
                  .fontSize(10)
                  .fontFamily('monospace')
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)

              Button(
                tab.wasRemote ? $r('app.string.recovery_continue') : $r('app.string.recovery_open'),
                { type: ButtonType.Normal, stateEffect: false }
              )
                .height(26)
                .padding({ left: 10, right: 10 })
                .fontSize(10)
                .fontWeight(FontWeight.Medium)
                .fontColor('#11111B')
                .backgroundColor(tab.wasRemote ? '#A6E3A1' : '#89B4FA')
                .borderRadius(7)
                .onClick(() => this.onRestoreOne(tab))
            }
            .width('100%')
            .padding(9)
            .backgroundColor('#191C2B')
            .border({ width: 1, color: '#262B40', radius: 10 })
          }, (tab: SavedTabSnapshot, idx: number) => `${idx}_${tab.label}_${tab.hostId ?? ''}`)
        }
      }
      .align(Alignment.TopStart)
      .constraintSize({ maxHeight: this.isLandscape ? 140 : 220 })

      Text('恢复所有标签将逐一精准绑定对应主机并还原分屏/目录，不会自动重放历史危险命令。')
        .fontColor('#6C738F')
        .fontSize(10)
        .width('100%')

      Row({ space: 8 }) {
        Button('仅恢复布局', { type: ButtonType.Normal, stateEffect: false })
          .layoutWeight(1)
          .height(32)
          .fontSize(11)
          .fontColor('#CDD6F4')
          .backgroundColor('#1C2032')
          .border({ width: 1, color: '#2E344D', radius: 8 })
          .onClick(() => this.onRestoreLayoutOnly())

        Button($r('app.string.recovery_restore_all'), { type: ButtonType.Normal, stateEffect: false })
          .layoutWeight(1)
          .height(32)
          .fontSize(11)
          .fontWeight(FontWeight.Medium)
          .fontColor('#11111B')
          .backgroundColor('#89B4FA')
          .borderRadius(8)
          .onClick(() => this.onRestoreAll())
      }
      .width('100%')
    }
    .width(this.isLandscape ? '76%' : '92%')
    .constraintSize({ maxWidth: 500 })
    .margin({ top: this.isLandscape ? 14 : 52 })
    .padding(14)
    .backgroundColor('#F7131522')
    .border({ width: 1, color: '#30354D', radius: 16 })
    .shadow({ radius: 32, color: '#CC000000', offsetX: 0, offsetY: 12 })
  }
}
