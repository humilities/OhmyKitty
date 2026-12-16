@Component
export struct TerminalSearchBar {
  @Prop @Watch('onPropQueryChange') query: string = '';
  @Prop useRegex: boolean = false;
  @Prop caseSensitive: boolean = false;
  @Prop totalMatches: number = 0;
  @Prop currentIndex: number = 0;
  @Prop errorText: string = '';
  @Prop topOffsetVp: number = 10;

  @State localQuery: string = '';
  private debounceTimer: number = -1;

  onSearch: (query: string, useRegex: boolean, caseSensitive: boolean) => void = () => {};
  onStep: (forward: boolean) => void = () => {};
  onJumpLatestError: () => void = () => {};
  onOpenFilterView: (query: string, useRegex: boolean, caseSensitive: boolean) => void = () => {};
  onClose: () => void = () => {};

  aboutToAppear(): void {
    this.localQuery = this.query;
  }

  private onPropQueryChange(): void {
    if (this.query !== this.localQuery) {
      this.localQuery = this.query;
    }
  }

  aboutToDisappear(): void {
    if (this.debounceTimer >= 0) {
      clearTimeout(this.debounceTimer);
      this.debounceTimer = -1;
    }
  }

  private scheduleSearch(nextQuery: string, nextRegex: boolean, nextCase: boolean): void {
    if (this.debounceTimer >= 0) {
      clearTimeout(this.debounceTimer);
    }
    this.debounceTimer = setTimeout(() => {
      this.onSearch(nextQuery, nextRegex, nextCase);
      this.debounceTimer = -1;
    }, 150);
  }

  build() {
    Column({ space: 6 }) {
      Row({ space: 5 }) {
        Text('🔍')
          .fontSize(12)
          .margin({ left: 2 })

        TextInput({ placeholder: $r('app.string.search_placeholder'), text: this.localQuery })
          .layoutWeight(1)
          .height(30)
          .padding({ left: 6, right: 6, top: 0, bottom: 0 })
          .fontSize(12)
          .fontFamily('monospace')
          .fontColor('#E2E8F8')
          .placeholderColor('#6C7086')
          .backgroundColor('#11111B')
          .border({ width: 1, color: this.errorText.length > 0 ? '#F38BA8' : '#313244', radius: 7 })
          .onChange((val: string) => {
            this.localQuery = val;
            this.scheduleSearch(val, this.useRegex, this.caseSensitive);
          })
          .onSubmit(() => {
            if (this.debounceTimer >= 0) {
              clearTimeout(this.debounceTimer);
              this.debounceTimer = -1;
              this.onSearch(this.localQuery, this.useRegex, this.caseSensitive);
            } else {
              this.onStep(false);
            }
          })

        Text(this.totalMatches > 0 ? `${this.currentIndex}/${this.totalMatches}` : '0/0')
          .fontColor(this.totalMatches > 0 ? '#F9E2AF' : '#6C7086')
          .fontSize(11)
          .fontFamily('monospace')
          .constraintSize({ minWidth: 36 })
          .textAlign(TextAlign.Center)

        Button('↑', { type: ButtonType.Normal, stateEffect: false })
          .width(26)
          .height(26)
          .padding(0)
          .fontSize(12)
          .fontColor(this.totalMatches > 0 ? '#E2E8F8' : '#585B70')
          .backgroundColor('#242638')
          .borderRadius(6)
          .onClick(() => this.onStep(false))

        Button('↓', { type: ButtonType.Normal, stateEffect: false })
          .width(26)
          .height(26)
          .padding(0)
          .fontSize(12)
          .fontColor(this.totalMatches > 0 ? '#E2E8F8' : '#585B70')
          .backgroundColor('#242638')
          .borderRadius(6)
          .onClick(() => this.onStep(true))

        Button('✕', { type: ButtonType.Normal, stateEffect: false })
          .width(26)
          .height(26)
          .padding(0)
          .fontSize(11)
          .fontColor('#CDD6F4')
          .backgroundColor('#313244')
          .borderRadius(6)
          .onClick(() => this.onClose())
      }
      .width('100%')

      Row({ space: 6 }) {
        Button('Aa', { type: ButtonType.Normal, stateEffect: false })
          .height(22)
          .padding({ left: 8, right: 8 })
          .fontSize(10)
          .fontFamily('monospace')
          .fontWeight(FontWeight.Medium)
          .fontColor(this.caseSensitive ? '#11111B' : '#9399B2')
          .backgroundColor(this.caseSensitive ? '#89B4FA' : '#161724')
          .border({ width: 1, color: this.caseSensitive ? '#89B4FA' : '#2A2C3E', radius: 6 })
          .onClick(() => {
            const nextCase = !this.caseSensitive;
            this.onSearch(this.localQuery, this.useRegex, nextCase);
          })

        Button('.*', { type: ButtonType.Normal, stateEffect: false })
          .height(22)
          .padding({ left: 8, right: 8 })
          .fontSize(10)
          .fontFamily('monospace')
          .fontWeight(FontWeight.Medium)
          .fontColor(this.useRegex ? '#11111B' : '#9399B2')
          .backgroundColor(this.useRegex ? '#CBA6F7' : '#161724')
          .border({ width: 1, color: this.useRegex ? '#CBA6F7' : '#2A2C3E', radius: 6 })
          .onClick(() => {
            const nextRegex = !this.useRegex;
            this.onSearch(this.localQuery, nextRegex, this.caseSensitive);
          })

        Button('最近错误', { type: ButtonType.Normal, stateEffect: false })
          .height(22)
          .padding({ left: 7, right: 7 })
          .fontSize(10)
          .fontColor('#F38BA8')
          .backgroundColor('#2B1A22')
          .border({ width: 1, color: '#5A2D3D', radius: 6 })
          .onClick(() => this.onJumpLatestError())

        Button('过滤', { type: ButtonType.Normal, stateEffect: false })
          .height(22)
          .padding({ left: 7, right: 7 })
          .fontSize(10)
          .fontColor(this.localQuery.length > 0 ? '#94E2D5' : '#6C7086')
          .backgroundColor('#182428')
          .border({ width: 1, color: this.localQuery.length > 0 ? '#325259' : '#2A2C3E', radius: 6 })
          .onClick(() => {
            if (this.localQuery.trim().length > 0) {
              this.onOpenFilterView(this.localQuery, this.useRegex, this.caseSensitive);
            }
          })

        if (this.errorText.length > 0) {
          Text(this.errorText)
            .fontColor('#F38BA8')
            .fontSize(10)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
        } else if (this.localQuery.length > 0 && this.totalMatches === 0) {
          Text($r('app.string.search_no_matches'))
            .fontColor('#7F849C')
            .fontSize(10)
            .layoutWeight(1)
        } else {
          Text($r('app.string.search_hint'))
            .fontColor('#6C7086')
            .fontSize(10)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
        }
      }
      .width('100%')
    }
    .width('92%')
    .constraintSize({ maxWidth: 540 })
    .margin({ top: this.topOffsetVp })
    .padding({ left: 9, right: 9, top: 8, bottom: 7 })
    .backgroundColor('#F2161724')
    .border({ width: 1, color: this.errorText.length > 0 ? '#F38BA8' : '#F9E2AF', radius: 12 })
    .shadow({ radius: 20, color: '#99000000', offsetX: 0, offsetY: 6 })
  }
}
