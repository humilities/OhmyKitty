import { HostEnv } from '../../model/HostStore';
import { formatRelativeTime, SavedTabSnapshot } from '../../model/WorkspaceState';

@Component
export struct RecoverySheet {
  @Prop savedTabs: SavedTabSnapshot[] = [];
  @Prop savedAt: number = 0;
  @Prop isLandscape: boolean = false;

  onRestoreAll: () => void = () => {};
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

  build() {
    Column({ space: 10 }) {
      Row({ space: 8 }) {
        Column({ space: 2 }) {
          Text($r('app.string.recovery_title'))
            .fontColor('#E2E8F8')
            .fontSize(14)
            .fontWeight(FontWeight.Bold)
          Text(`上次工作区 · ${formatRelativeTime(this.savedAt)} · ${this.savedTabs.length} 个标签`)
            .fontColor('#9399B2')
            .fontSize(10)
            .fontFamily('monospace')
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Button('✕', { type: ButtonType.Normal, stateEffect: false })
          .width(26)
          .height(26)
          .padding(0)
          .fontSize(11)
          .fontColor('#CDD6F4')
          .backgroundColor('#242638')
          .borderRadius(7)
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
                  Text(tab.hostName || tab.label)
                    .fontColor('#E2E8F8')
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
                      .backgroundColor('#141520')
                      .borderRadius(4)
                  }
                }
                Text(`${this.splitLabel(tab)} · ${formatRelativeTime(tab.lastActiveAt)}`)
                  .fontColor('#7F849C')
                  .fontSize(10)
                  .fontFamily('monospace')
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
            .backgroundColor('#1B1C2A')
            .border({ width: 1, color: '#282A3D', radius: 9 })
          }, (tab: SavedTabSnapshot, idx: number) => `${idx}_${tab.label}_${tab.hostId ?? ''}`)
        }
      }
      .constraintSize({ maxHeight: this.isLandscape ? 140 : 220 })

      Text($r('app.string.recovery_honest_note'))
        .fontColor('#6C7086')
        .fontSize(10)
        .width('100%')

      Row({ space: 8 }) {
        Button($r('app.string.recovery_ignore'), { type: ButtonType.Normal, stateEffect: false })
          .layoutWeight(1)
          .height(32)
          .fontSize(11)
          .fontColor('#CDD6F4')
          .backgroundColor('#242638')
          .border({ width: 1, color: '#34374E', radius: 8 })
          .onClick(() => this.onDismiss())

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
    .backgroundColor('#FA161724')
    .border({ width: 1.5, color: '#89B4FA', radius: 14 })
    .shadow({ radius: 28, color: '#BB000000', offsetX: 0, offsetY: 10 })
  }
}
