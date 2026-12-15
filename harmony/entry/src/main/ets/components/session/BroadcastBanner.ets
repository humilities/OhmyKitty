@Component
export struct BroadcastBanner {
  @Prop targetCount: number = 0;
  @Prop skippedProdCount: number = 0;
  onExit: () => void = () => {};

  build() {
    Row({ space: 8 }) {
      Row()
        .width(8)
        .height(8)
        .borderRadius(4)
        .backgroundColor('#F38BA8')

      Column({ space: 1 }) {
        Text(`广播模式 · 正在向 ${this.targetCount} 个窗格同步输入`)
          .fontColor('#FCE7EF')
          .fontSize(11)
          .fontWeight(FontWeight.Medium)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })

        if (this.skippedProdCount > 0) {
          Text(`已自动排除 ${this.skippedProdCount} 个生产环境窗格`)
            .fontColor('#F9E2AF')
            .fontSize(10)
        }
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      Button($r('app.string.broadcast_banner_exit'), { type: ButtonType.Normal, stateEffect: false })
        .height(24)
        .padding({ left: 10, right: 10 })
        .fontSize(10)
        .fontWeight(FontWeight.Medium)
        .fontColor('#11111B')
        .backgroundColor('#F38BA8')
        .borderRadius(6)
        .onClick(() => this.onExit())
    }
    .width('92%')
    .constraintSize({ maxWidth: 520 })
    .margin({ top: 8 })
    .padding({ left: 12, right: 8, top: 6, bottom: 6 })
    .backgroundColor('#EB3B1826')
    .border({ width: 1, color: '#F38BA8', radius: 10 })
    .shadow({ radius: 16, color: '#88000000', offsetX: 0, offsetY: 4 })
  }
}
