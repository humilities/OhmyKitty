const cardStorage = new LocalStorage();

/**
 * UX-5: HarmonyOS Desktop Service Card UI (2x2 & 2x4 Obsidian Glass).
 * Tapping actions launches EntryAbility with `omkAction` router parameters.
 */
@Entry(cardStorage)
@Component
struct WidgetCard {
  @LocalStorageProp('hostCount') hostCount: number = 0;
  @LocalStorageProp('projectCount') projectCount: number = 0;
  @LocalStorageProp('recentHostName') recentHostName: string = 'OhmyKitty 远端工作台';
  @LocalStorageProp('recentHostAddr') recentHostAddr: string = 'SSH · Mosh · AI CLI';
  @LocalStorageProp('recentProjectName') recentProjectName: string = '继续上次工作';
  @LocalStorageProp('recentProjectDir') recentProjectDir: string = '~';

  private launchAction(action: string): void {
    postCardAction(this, {
      action: 'router',
      abilityName: 'EntryAbility',
      params: {
        omkAction: action
      }
    });
  }

  build() {
    Column({ space: 8 }) {
      Row({ space: 6 }) {
        Text('🐱')
          .fontSize(14)
        Text('OhmyKitty')
          .fontColor('#CBA6F7')
          .fontSize(13)
          .fontWeight(FontWeight.Bold)
        Blank()
        Text(`${this.projectCount} 项目 · ${this.hostCount} 主机`)
          .fontColor('#6C7086')
          .fontSize(10)
      }
      .width('100%')

      Column({ space: 3 }) {
        Text(this.recentProjectName)
          .fontColor('#F2F4FF')
          .fontSize(13)
          .fontWeight(FontWeight.Bold)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
        Text(`${this.recentHostName} · ${this.recentProjectDir}`)
          .fontColor('#9399B2')
          .fontSize(10)
          .fontFamily('monospace')
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
      }
      .width('100%')
      .padding(8)
      .backgroundColor('#1A1B2A')
      .border({ width: 1, color: '#2E3148', radius: 10 })
      .onClick(() => this.launchAction('resume_workspace'))

      Row({ space: 6 }) {
        Button('续工作', { type: ButtonType.Normal, stateEffect: false })
          .layoutWeight(1)
          .height(28)
          .fontSize(11)
          .fontWeight(FontWeight.Medium)
          .fontColor('#11111B')
          .backgroundColor('#89B4FA')
          .borderRadius(8)
          .onClick(() => this.launchAction('resume_workspace'))

        Button('AI 台', { type: ButtonType.Normal, stateEffect: false })
          .layoutWeight(1)
          .height(28)
          .fontSize(11)
          .fontColor('#CBA6F7')
          .backgroundColor('#251E38')
          .border({ width: 1, color: '#4B396E', radius: 8 })
          .onClick(() => this.launchAction('open_ai'))

        Button('首页', { type: ButtonType.Normal, stateEffect: false })
          .layoutWeight(1)
          .height(28)
          .fontSize(11)
          .fontColor('#94E2D5')
          .backgroundColor('#162628')
          .border({ width: 1, color: '#2B4C4F', radius: 8 })
          .onClick(() => this.launchAction('open_home'))
      }
      .width('100%')
    }
    .width('100%')
    .height('100%')
    .padding(12)
    .backgroundColor('#11121E')
    .justifyContent(FlexAlign.SpaceBetween)
  }
}
