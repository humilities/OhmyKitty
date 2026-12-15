import { HostEnv } from '../../model/HostStore';

@Component
export struct EnvironmentBadge {
  @Prop env: HostEnv = 'default';

  private envLineColor(): string {
    if (this.env === 'prod') {
      return '#F38BA8';
    }
    if (this.env === 'dev') {
      return '#A6E3A1';
    }
    if (this.env === 'test') {
      return '#89B4FA';
    }
    return '#00000000';
  }

  build() {
    if (this.env !== 'default') {
      Stack({ alignContent: Alignment.TopEnd }) {
        // Subtle 2.5vp full-width top indicator bar (zero intrusion in fullscreen)
        Row()
          .width('100%')
          .height(2.5)
          .backgroundColor(this.envLineColor())

        // Production servers also display an unmistakable compact PROD pill
        if (this.env === 'prod') {
          Text('PROD')
            .fontColor('#11111B')
            .fontSize(9)
            .fontWeight(FontWeight.Bold)
            .fontFamily('monospace')
            .padding({ left: 6, right: 6, top: 2, bottom: 2 })
            .margin({ top: 6, right: 10 })
            .backgroundColor('#E6F38BA8')
            .borderRadius(4)
        }
      }
      .width('100%')
      .hitTestBehavior(HitTestMode.None)
    }
  }
}
