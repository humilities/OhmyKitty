import { HostEnv, ProtocolType } from '../../model/HostStore';
import {
  DisconnectReasonCode,
  formatDuration,
  reasonAdvice,
  reasonTitle,
  SessionConnectionState
} from '../../model/WorkspaceState';

@Component
export struct ConnectionBanner {
  @Prop connState: SessionConnectionState = 'local';
  @Prop hostLabel: string = '';
  @Prop protocol: ProtocolType = 'ssh';
  @Prop env: HostEnv = 'default';
  @Prop reasonCode: DisconnectReasonCode = '';
  @Prop reasonDetail: string = '';
  @Prop attempt: number = 0;
  @Prop countdownSec: number = 0;
  @Prop connectedAtMs: number = 0;
  @Prop gridCols: number = 80;
  @Prop gridRows: number = 24;
  @Prop topOffsetVp: number = 10;

  @State showDetails: boolean = false;

  onReconnectNow: () => void = () => {};
  onCancelReconnect: () => void = () => {};
  onReturnLocal: () => void = () => {};
  onDismiss: () => void = () => {};

  private accentColor(): string {
    if (this.connState === 'failed' || this.reasonCode === 'host_key_changed' || this.reasonCode === 'auth_failed') {
      return '#F38BA8';
    }
    if (this.connState === 'reconnecting' || this.connState === 'disconnected') {
      return '#F9E2AF';
    }
    if (this.connState === 'connecting') {
      return '#89B4FA';
    }
    return '#A6E3A1';
  }

  private stateBadgeLabel(): string {
    switch (this.connState) {
      case 'connecting': return '正在连接';
      case 'connected': return '已连接';
      case 'reconnecting': return '正在重连';
      case 'disconnected': return '已断开';
      case 'failed': return '连接失败';
      default: return '本地终端';
    }
  }

  build() {
    if (this.connState !== 'local' && this.connState !== 'connected') {
      Column({ space: 8 }) {
        Row({ space: 8 }) {
          Row()
            .width(8)
            .height(8)
            .borderRadius(4)
            .backgroundColor(this.accentColor())

          Column({ space: 2 }) {
            Text(
              this.connState === 'connecting'
                ? `正在连接 ${this.hostLabel} (${this.protocol.toUpperCase()})...`
                : `⚠ ${reasonTitle(this.reasonCode)}`
            )
              .fontColor('#F5E0DC')
              .fontSize(12)
              .fontWeight(FontWeight.Bold)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })

            if (this.connState === 'reconnecting') {
              Text(`第 ${this.attempt} 次尝试 · ${this.countdownSec} 秒后自动重连（原画面已保留）`)
                .fontColor('#F9E2AF')
                .fontSize(10)
            } else if (this.connState !== 'connecting') {
              Text(reasonAdvice(this.reasonCode))
                .fontColor('#BAC2DE')
                .fontSize(10)
                .maxLines(2)
            }
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)

          if (this.connState === 'failed') {
            Button('✕', { type: ButtonType.Normal, stateEffect: false })
              .width(24)
              .height(24)
              .padding(0)
              .fontSize(11)
              .fontColor('#CDD6F4')
              .backgroundColor('#242638')
              .borderRadius(6)
              .onClick(() => this.onDismiss())
          }
        }
        .width('100%')

        if (this.showDetails) {
          Column({ space: 4 }) {
            Text(`状态：${this.stateBadgeLabel()}  ·  协议：${this.protocol.toUpperCase()}  ·  尺寸：${this.gridCols} × ${this.gridRows}`)
              .fontColor('#9399B2')
              .fontSize(10)
              .fontFamily('monospace')
            if (this.connectedAtMs > 0) {
              Text(`本次连接时长：${formatDuration(this.connectedAtMs)}`)
                .fontColor('#9399B2')
                .fontSize(10)
                .fontFamily('monospace')
            }
            if (this.reasonDetail.length > 0) {
              Text(`底层信息：${this.reasonDetail}`)
                .fontColor('#F38BA8')
                .fontSize(10)
                .fontFamily('monospace')
                .maxLines(3)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            }
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .padding(8)
          .backgroundColor('#11111B')
          .border({ width: 1, color: '#2A2C3E', radius: 7 })
        }

        if (this.connState !== 'connecting') {
          Row({ space: 6 }) {
            Button($r('app.string.conn_reconnect_now'), { type: ButtonType.Normal, stateEffect: false })
              .height(26)
              .padding({ left: 10, right: 10 })
              .fontSize(10)
              .fontWeight(FontWeight.Medium)
              .fontColor('#11111B')
              .backgroundColor('#A6E3A1')
              .borderRadius(7)
              .onClick(() => this.onReconnectNow())

            if (this.connState === 'reconnecting') {
              Button($r('app.string.conn_cancel_reconn'), { type: ButtonType.Normal, stateEffect: false })
                .height(26)
                .padding({ left: 9, right: 9 })
                .fontSize(10)
                .fontColor('#F9E2AF')
                .backgroundColor('#242638')
                .border({ width: 1, color: '#453C5C', radius: 7 })
                .onClick(() => this.onCancelReconnect())
            }

            if (this.connState === 'disconnected' || this.connState === 'reconnecting') {
              Button($r('app.string.conn_return_local'), { type: ButtonType.Normal, stateEffect: false })
                .height(26)
                .padding({ left: 9, right: 9 })
                .fontSize(10)
                .fontColor('#CDD6F4')
                .backgroundColor('#242638')
                .border({ width: 1, color: '#34374E', radius: 7 })
                .onClick(() => this.onReturnLocal())
            }

            Blank()

            Button(
              this.showDetails ? $r('app.string.conn_hide_details') : $r('app.string.conn_show_details'),
              { type: ButtonType.Normal, stateEffect: false }
            )
              .height(26)
              .padding({ left: 8, right: 8 })
              .fontSize(10)
              .fontColor('#89B4FA')
              .backgroundColor('#1A1E30')
              .borderRadius(7)
              .onClick(() => {
                this.showDetails = !this.showDetails;
              })
          }
          .width('100%')
        }
      }
      .width('92%')
      .constraintSize({ maxWidth: 540 })
      .margin({ top: this.topOffsetVp })
      .padding(11)
      .backgroundColor('#F5161724')
      .border({ width: 1.2, color: this.accentColor(), radius: 12 })
      .shadow({ radius: 22, color: '#AA000000', offsetX: 0, offsetY: 6 })
    }
  }
}
