import { InputRouter } from '../../services/InputRouter';

@Component
export struct PastePreview {
  @Prop initialText: string = '';
  @Prop broadcastActive: boolean = false;
  @Prop hasSplitPanes: boolean = false;
  @Prop isLandscape: boolean = false;

  @State draftText: string = '';
  @State stripTrailingNewline: boolean = true;
  @State sendToOtherPanes: boolean = false;
  @State editMode: boolean = false;

  onCancel: () => void = () => {};
  onConfirm: (finalText: string, stripTrailing: boolean, broadcastAll: boolean) => void = () => {};

  aboutToAppear(): void {
    this.draftText = this.initialText;
    this.stripTrailingNewline = true;
    this.sendToOtherPanes = this.broadcastActive;
    this.editMode = false;
  }

  build() {
    Column({ space: 10 }) {
      Row({ space: 8 }) {
        Text($r('app.string.paste_preview_title'))
          .fontColor('#F9E2AF')
          .fontSize(13)
          .fontWeight(FontWeight.Bold)
          .layoutWeight(1)

        Text(`${InputRouter.countLines(this.draftText)} 行 · ${this.draftText.length} 字`)
          .fontColor('#9399B2')
          .fontSize(11)
          .fontFamily('monospace')
      }
      .width('100%')

      if (this.editMode) {
        TextArea({ text: this.draftText })
          .width('100%')
          .height(this.isLandscape ? 110 : 170)
          .fontSize(11)
          .fontFamily('monospace')
          .fontColor('#E2E8F8')
          .backgroundColor('#11111B')
          .border({ width: 1, color: '#89B4FA', radius: 8 })
          .onChange((v: string) => {
            this.draftText = v;
          })
      } else {
        Scroll() {
          Text(this.draftText)
            .width('100%')
            .fontSize(11)
            .fontFamily('monospace')
            .fontColor('#CDD6F4')
            .lineHeight(17)
        }
        .align(Alignment.TopStart)
        .width('100%')
        .constraintSize({ maxHeight: this.isLandscape ? 110 : 170 })
        .padding(9)
        .backgroundColor('#11111B')
        .border({ width: 1, color: '#2A2C3E', radius: 8 })
      }

      Column({ space: 6 }) {
        Row({ space: 8 }) {
          Checkbox()
            .select(this.stripTrailingNewline)
            .selectedColor('#A6E3A1')
            .width(16)
            .height(16)
            .onChange((val: boolean) => {
              this.stripTrailingNewline = val;
            })
          Text($r('app.string.paste_strip_trailing_newline'))
            .fontColor('#CDD6F4')
            .fontSize(11)
            .layoutWeight(1)
            .onClick(() => {
              this.stripTrailingNewline = !this.stripTrailingNewline;
            })
        }
        .width('100%')

        if (this.hasSplitPanes || this.broadcastActive) {
          Row({ space: 8 }) {
            Checkbox()
              .select(this.sendToOtherPanes)
              .selectedColor('#F38BA8')
              .width(16)
              .height(16)
              .onChange((val: boolean) => {
                this.sendToOtherPanes = val;
              })
            Text($r('app.string.paste_broadcast_sync'))
              .fontColor(this.sendToOtherPanes ? '#F38BA8' : '#A6ADC8')
              .fontSize(11)
              .layoutWeight(1)
              .onClick(() => {
                this.sendToOtherPanes = !this.sendToOtherPanes;
              })
          }
          .width('100%')
        }
      }
      .width('100%')

      Row({ space: 8 }) {
        Button($r('app.string.paste_cancel'), { type: ButtonType.Normal, stateEffect: false })
          .layoutWeight(1)
          .height(34)
          .fontSize(12)
          .fontColor('#CDD6F4')
          .backgroundColor('#242638')
          .border({ width: 1, color: '#34374E', radius: 8 })
          .onClick(() => this.onCancel())

        Button($r('app.string.paste_edit'), { type: ButtonType.Normal, stateEffect: false })
          .layoutWeight(1)
          .height(34)
          .fontSize(12)
          .fontColor(this.editMode ? '#11111B' : '#89B4FA')
          .backgroundColor(this.editMode ? '#89B4FA' : '#1E2438')
          .border({ width: 1, color: '#89B4FA', radius: 8 })
          .onClick(() => {
            this.editMode = !this.editMode;
          })

        Button($r('app.string.paste_confirm'), { type: ButtonType.Normal, stateEffect: false })
          .layoutWeight(1)
          .height(34)
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor('#11111B')
          .backgroundColor('#A6E3A1')
          .borderRadius(8)
          .onClick(() => {
            this.onConfirm(this.draftText, this.stripTrailingNewline, this.sendToOtherPanes);
          })
      }
      .width('100%')
    }
    .width(this.isLandscape ? '76%' : '92%')
    .constraintSize({ maxWidth: 500 })
    .margin({ top: this.isLandscape ? 16 : 64 })
    .padding(14)
    .backgroundColor('#FA161724')
    .border({ width: 1.5, color: '#F9E2AF', radius: 14 })
    .shadow({ radius: 28, color: '#BB000000', offsetX: 0, offsetY: 10 })
  }
}
