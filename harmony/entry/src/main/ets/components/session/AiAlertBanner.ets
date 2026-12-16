import { AiAlertItem } from '../../services/AiNotifier';

/**
 * Sprint 3C + UX-1: Non-intrusive top alert banner for AI Waiting-for-Input and Task-Completed events.
 * Supports multi-alert queue indicator (e.g. "1/3") so rapid alerts from multiple AI agents never overwrite each other.
 */
@Component
export struct AiAlertBanner {
  @Prop alert: AiAlertItem = {
    id: 0,
    kind: 'info',
    title: '',
    body: '',
    source: 'osc99',
    tabId: 1,
    paneIdx: 0,
    hostId: '',
    hostName: '',
    createdAt: 0,
    read: false,
    repeatCount: 1
  };
  @Prop unreadCount: number = 1;
  @Prop topOffsetVp: number = 10;

  onOpenPrompt: () => void = () => {};
  onFocusTab: (tabId: number) => void = () => {};
  onOpenCenter: () => void = () => {};
  onDismiss: () => void = () => {};

  private isWaiting(): boolean {
    return this.alert.kind === 'waiting_input';
  }

  build() {
    Row({ space: 7 }) {
      Column({ space: 2 }) {
        Row({ space: 5 }) {
          Text(this.isWaiting() ? '⏳ AI 等待输入' : '✓ AI 任务完成')
            .fontColor(this.isWaiting() ? '#FAB387' : '#A6E3A1')
            .fontSize(11)
            .fontWeight(FontWeight.Bold)
          if (this.alert.hostName.length > 0) {
            Text(this.alert.hostName)
              .fontColor('#CDD6F4')
              .fontSize(9)
              .fontFamily('monospace')
              .padding({ left: 5, right: 5, top: 1, bottom: 1 })
              .backgroundColor('#1A1D2E')
              .borderRadius(4)
              .maxLines(1)
          }
          Text(this.alert.source === 'osc99' ? 'OSC 99' : '启发式')
            .fontColor('#9399B2')
            .fontSize(9)
            .fontFamily('monospace')
            .padding({ left: 4, right: 4, top: 1, bottom: 1 })
            .backgroundColor('#141520')
            .borderRadius(4)
          if (this.alert.repeatCount > 1) {
            Text(`×${this.alert.repeatCount}`)
              .fontColor('#F9E2AF')
              .fontSize(9)
              .fontFamily('monospace')
          }
        }
        Text(this.alert.body.length > 0 ? this.alert.body : this.alert.title)
          .fontColor('#E2E8F8')
          .fontSize(11)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      .onClick(() => this.onFocusTab(this.alert.tabId))

      if (this.unreadCount > 1) {
        Button(`队列 ${this.unreadCount}`, { type: ButtonType.Normal, stateEffect: false })
          .height(26)
          .padding({ left: 7, right: 7 })
          .fontSize(9)
          .fontColor('#CDD6F4')
          .backgroundColor('#22263A')
          .border({ width: 1, color: '#383E5C', radius: 7 })
          .onClick(() => this.onOpenCenter())
      }

      if (this.isWaiting()) {
        Button('写回复', { type: ButtonType.Normal, stateEffect: false })
          .height(26)
          .padding({ left: 9, right: 9 })
          .fontSize(10)
          .fontWeight(FontWeight.Medium)
          .fontColor('#11111B')
          .backgroundColor('#FAB387')
          .borderRadius(7)
          .onClick(() => this.onOpenPrompt())
      } else {
        Button('查看', { type: ButtonType.Normal, stateEffect: false })
          .height(26)
          .padding({ left: 9, right: 9 })
          .fontSize(10)
          .fontWeight(FontWeight.Medium)
          .fontColor('#11111B')
          .backgroundColor('#A6E3A1')
          .borderRadius(7)
          .onClick(() => this.onFocusTab(this.alert.tabId))
      }

      Button('✕', { type: ButtonType.Normal, stateEffect: false })
        .width(24)
        .height(24)
        .padding(0)
        .fontSize(10)
        .fontColor('#9399B2')
        .backgroundColor('#242638')
        .borderRadius(6)
        .onClick(() => this.onDismiss())
    }
    .width('92%')
    .constraintSize({ maxWidth: 540 })
    .margin({ top: this.topOffsetVp })
    .padding({ left: 10, right: 10, top: 8, bottom: 8 })
    .backgroundColor(this.isWaiting() ? '#F22A1E1A' : '#F2182820')
    .border({ width: 1.2, color: this.isWaiting() ? '#FAB387' : '#A6E3A1', radius: 11 })
    .shadow({ radius: 16, color: '#99000000', offsetX: 0, offsetY: 5 })
  }
}
