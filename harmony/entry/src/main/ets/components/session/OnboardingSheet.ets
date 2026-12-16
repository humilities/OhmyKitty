interface FaqItem {
  q: string;
  a: string;
}

@Component
export struct OnboardingSheet {
  @Prop isLandscape: boolean = false;
  @State showFaq: boolean = false;

  onAddFirstHost: () => void = () => {};
  onRunDemo: () => void = () => {};
  onDismiss: () => void = () => {};

  private readonly faqs: FaqItem[] = [
    {
      q: 'SSH 和 Mosh 有什么区别？',
      a: 'SSH 基于 TCP，适合稳定网络、端口转发和 SFTP；Mosh 基于 UDP 加密同步，切 Wi-Fi/5G 或进电梯断网不会断线，且 OhmyKitty 在 Mosh 模式下已自动提供 SSH SFTP 旁路。'
    },
    {
      q: '为什么要保存主机指纹（TOFU）？',
      a: '首次连接服务器时保存 SHA-256 指纹，后续每次连接自动比对。如果指纹意外改变，会立刻拦截并警告中间人攻击。'
    },
    {
      q: '为什么推荐在服务器安装 tmux？',
      a: 'SSH 重连会进入新的 Shell；配合 tmux 后，即便手机彻底退后台或关机，远端 Neovim、编译任务和 AI 编程会话依然持续运行，回来一键接管。'
    },
    {
      q: '如何开始使用移动端 Neovim 与 AI 编程？',
      a: '打开 Neovim 后直接用手指点选文件树与滑动滚轮，点底部 VIM 切换快捷栏；输入复杂命令或超长 AI 提示词，点底部 ✎ 使用多行加密草稿编辑框。'
    }
  ];

  build() {
    Column({ space: 10 }) {
      Row({ space: 8 }) {
        Column({ space: 2 }) {
          Text($r('app.string.onboarding_welcome'))
            .fontColor('#CBA6F7')
            .fontSize(15)
            .fontWeight(FontWeight.Bold)
          Text($r('app.string.onboarding_subtitle'))
            .fontColor('#9399B2')
            .fontSize(11)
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

      if (!this.showFaq) {
        Column({ space: 8 }) {
          Button($r('app.string.onboarding_add_host'), { type: ButtonType.Normal, stateEffect: false })
            .width('100%')
            .height(36)
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor('#11111B')
            .backgroundColor('#89B4FA')
            .borderRadius(9)
            .onClick(() => this.onAddFirstHost())

          Button($r('app.string.onboarding_demo'), { type: ButtonType.Normal, stateEffect: false })
            .width('100%')
            .height(34)
            .fontSize(12)
            .fontColor('#A6E3A1')
            .backgroundColor('#1B2924')
            .border({ width: 1, color: '#325245', radius: 9 })
            .onClick(() => this.onRunDemo())

          Row({ space: 8 }) {
            Button($r('app.string.onboarding_guide'), { type: ButtonType.Normal, stateEffect: false })
              .layoutWeight(1)
              .height(32)
              .fontSize(11)
              .fontColor('#F9E2AF')
              .backgroundColor('#242638')
              .border({ width: 1, color: '#3A3D55', radius: 8 })
              .onClick(() => {
                this.showFaq = true;
              })

            Button($r('app.string.onboarding_skip'), { type: ButtonType.Normal, stateEffect: false })
              .layoutWeight(1)
              .height(32)
              .fontSize(11)
              .fontColor('#CDD6F4')
              .backgroundColor('#1B1C2A')
              .border({ width: 1, color: '#2A2C3E', radius: 8 })
              .onClick(() => this.onDismiss())
          }
          .width('100%')
        }
        .width('100%')
      } else {
        Scroll() {
          Column({ space: 8 }) {
            ForEach(this.faqs, (item: FaqItem) => {
              Column({ space: 3 }) {
                Text(item.q)
                  .fontColor('#F9E2AF')
                  .fontSize(11)
                  .fontWeight(FontWeight.Bold)
                  .width('100%')
                Text(item.a)
                  .fontColor('#CDD6F4')
                  .fontSize(11)
                  .lineHeight(17)
                  .width('100%')
              }
              .width('100%')
              .padding(9)
              .backgroundColor('#1B1C2A')
              .border({ width: 1, color: '#282A3D', radius: 9 })
            })
          }
        }
        .align(Alignment.TopStart)
        .constraintSize({ maxHeight: this.isLandscape ? 160 : 250 })

        Row({ space: 8 }) {
          Button('返回', { type: ButtonType.Normal, stateEffect: false })
            .layoutWeight(1)
            .height(32)
            .fontSize(11)
            .fontColor('#CDD6F4')
            .backgroundColor('#242638')
            .borderRadius(8)
            .onClick(() => {
              this.showFaq = false;
            })

          Button($r('app.string.onboarding_add_host'), { type: ButtonType.Normal, stateEffect: false })
            .layoutWeight(2)
            .height(32)
            .fontSize(11)
            .fontWeight(FontWeight.Medium)
            .fontColor('#11111B')
            .backgroundColor('#89B4FA')
            .borderRadius(8)
            .onClick(() => this.onAddFirstHost())
        }
        .width('100%')
      }
    }
    .width(this.isLandscape ? '76%' : '92%')
    .constraintSize({ maxWidth: 500 })
    .margin({ top: this.isLandscape ? 14 : 60 })
    .padding(14)
    .backgroundColor('#FA161724')
    .border({ width: 1.5, color: '#CBA6F7', radius: 14 })
    .shadow({ radius: 28, color: '#BB000000', offsetX: 0, offsetY: 10 })
  }
}
