@Component
export struct NewOutputBadge {
  @Prop unreadLines: number = 0;
  @Prop bottomOffsetVp: number = 78;
  onJumpToBottom: () => void = () => {};

  private formatCount(n: number): string {
    return n.toString().replace(/\B(?=(\d{3})+(?!\d))/g, ',');
  }

  build() {
    if (this.unreadLines > 0) {
      Row({ space: 6 }) {
        Text(`↓ 还有 ${this.formatCount(this.unreadLines)} 行新输出`)
          .fontColor('#11111B')
          .fontSize(11)
          .fontFamily('monospace')
          .fontWeight(FontWeight.Medium)
      }
      .height(30)
      .padding({ left: 13, right: 13 })
      .backgroundColor('#EB89B4FA')
      .border({ width: 1, color: '#B4BEFE', radius: 15 })
      .shadow({ radius: 14, color: '#80000000', offsetX: 0, offsetY: 4 })
      .position({ x: '50%', y: '100%' })
      .markAnchor({ x: '50%', y: 30 + this.bottomOffsetVp })
      .onClick(() => this.onJumpToBottom())
    }
  }
}
