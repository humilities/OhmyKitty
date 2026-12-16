import ohmykitty from 'libohmykitty_ohos.so';

interface CommandBlockItem {
  command: string;
  output: string;
  lineCount: number;
}

interface CommandBlocksResp {
  ok: boolean;
  blocks?: CommandBlockItem[];
}

/**
 * UX-4: Optional Warp-style Command Blocks View Modal (Obsidian Glass).
 * Segments terminal scrollback into clean command+output cards with 1-tap copy command,
 * copy output, collapse/expand long outputs, send to AI, or generate a Carbon snapshot.
 */
@Component
export struct CommandBlocksModal {
  @Prop isLandscape: boolean = false;
  @Prop canvasHeightVp: number = 420;

  onCopyText: (text: string, label: string) => void = () => {};
  onSendToAi: (text: string) => void = () => {};
  onOpenSnapshot: (text: string) => void = () => {};
  onSaveAsSnippet: (command: string) => void = () => {};
  onClose: () => void = () => {};

  @State blocks: CommandBlockItem[] = [];
  @State filterQuery: string = '';
  @State expandedIndices: number[] = [];

  aboutToAppear(): void {
    this.loadBlocks();
  }

  private loadBlocks(): void {
    try {
      const raw = ohmykitty.getCommandBlocks(35);
      const res = JSON.parse(raw) as CommandBlocksResp;
      if (res.ok && Array.isArray(res.blocks)) {
        // Show newest commands at top for effortless mobile review
        this.blocks = res.blocks.slice().reverse();
      }
    } catch (_) {
      this.blocks = [];
    }
  }

  private filteredBlocks(): CommandBlockItem[] {
    const q = this.filterQuery.trim().toLowerCase();
    if (!q) {
      return this.blocks;
    }
    return this.blocks.filter((b: CommandBlockItem) =>
      b.command.toLowerCase().includes(q) || b.output.toLowerCase().includes(q)
    );
  }

  private isExpanded(idx: number): boolean {
    return this.expandedIndices.includes(idx);
  }

  private toggleExpand(idx: number): void {
    if (this.expandedIndices.includes(idx)) {
      this.expandedIndices = this.expandedIndices.filter((x: number) => x !== idx);
    } else {
      this.expandedIndices = [...this.expandedIndices, idx];
    }
  }

  private displayOutput(b: CommandBlockItem, idx: number): string {
    if (!b.output) {
      return '（无标准输出）';
    }
    if (this.isExpanded(idx) || b.lineCount <= 7) {
      return b.output;
    }
    const lines = b.output.split('\n');
    return `${lines.slice(0, 6).join('\n')}\n…（共 ${b.lineCount} 行，点击展开全部）`;
  }

  build() {
    Column({ space: 9 }) {
      Row({ space: 8 }) {
        Column({ space: 1 }) {
          Text(`命令分块视图 (${this.blocks.length})`)
            .fontColor('#EDF1FF')
            .fontSize(14)
            .fontWeight(FontWeight.Bold)
          Text('按命令独立折叠、复制输出、收藏片段或生成快照（随时切换传统终端）')
            .fontColor('#7A829E')
            .fontSize(10)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Button('刷新', { type: ButtonType.Normal, stateEffect: false })
          .height(26)
          .padding({ left: 8, right: 8 })
          .fontSize(10)
          .fontColor('#89B4FA')
          .backgroundColor('#1A233A')
          .border({ width: 1, color: '#2E4069', radius: 7 })
          .onClick(() => this.loadBlocks())

        Button('✕', { type: ButtonType.Normal, stateEffect: false })
          .width(28)
          .height(28)
          .padding(0)
          .fontSize(12)
          .fontColor('#9EA7C4')
          .backgroundColor('#1C2032')
          .border({ width: 1, color: '#2E344D', radius: 8 })
          .onClick(() => this.onClose())
      }
      .width('100%')

      TextInput({ placeholder: '搜索历史命令或输出关键词...', text: this.filterQuery })
        .width('100%')
        .height(32)
        .padding({ left: 10, right: 10, top: 0, bottom: 0 })
        .fontSize(11)
        .fontColor('#EDF1FF')
        .placeholderColor('#636B87')
        .backgroundColor('#0B0D15')
        .border({ width: 1, color: '#282E45', radius: 8 })
        .onChange((v: string) => {
          this.filterQuery = v;
        })

      if (this.filteredBlocks().length === 0) {
        Text('当前终端回滚暂未识别到命令块（运行几条 Shell 命令后再点击刷新即可分块浏览）。')
          .fontColor('#7A829E')
          .fontSize(11)
          .padding(20)
          .textAlign(TextAlign.Center)
          .width('100%')
          .backgroundColor('#141724')
          .border({ width: 1, color: '#23283B', radius: 10 })
      } else {
        Scroll() {
          Column({ space: 8 }) {
            ForEach(this.filteredBlocks(), (b: CommandBlockItem, idx: number) => {
              Column({ space: 6 }) {
                Row({ space: 6 }) {
                  Text(`$ ${b.command}`)
                    .fontColor('#A6E3A1')
                    .fontSize(11)
                    .fontFamily('monospace')
                    .fontWeight(FontWeight.Bold)
                    .maxLines(2)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .layoutWeight(1)
                  Text(`${b.lineCount} 行`)
                    .fontColor('#7A829E')
                    .fontSize(9)
                    .fontFamily('monospace')
                    .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                    .backgroundColor('#10121C')
                    .borderRadius(4)
                }
                .width('100%')

                Text(this.displayOutput(b, idx))
                  .fontColor(b.output.length > 0 ? '#CDD6F4' : '#6C738F')
                  .fontSize(10)
                  .fontFamily('monospace')
                  .width('100%')
                  .padding(8)
                  .backgroundColor('#0B0D15')
                  .border({ width: 1, color: '#22273B', radius: 7 })
                  .onClick(() => {
                    if (b.lineCount > 7) {
                      this.toggleExpand(idx);
                    }
                  })

                Scroll() {
                  Row({ space: 6 }) {
                    Button('复制命令', { type: ButtonType.Normal, stateEffect: false })
                      .height(24)
                      .padding({ left: 8, right: 8 })
                      .fontSize(9)
                      .fontColor('#89B4FA')
                      .backgroundColor('#1A233A')
                      .border({ width: 1, color: '#2E4069', radius: 6 })
                      .onClick(() => this.onCopyText(b.command, '已复制命令'))

                    if (b.output.length > 0) {
                      Button('复制输出', { type: ButtonType.Normal, stateEffect: false })
                        .height(24)
                        .padding({ left: 8, right: 8 })
                        .fontSize(9)
                        .fontColor('#94E2D5')
                        .backgroundColor('#17262A')
                        .border({ width: 1, color: '#2B4A52', radius: 6 })
                        .onClick(() => this.onCopyText(b.output, '已复制命令输出'))
                    }

                    Button('问 AI', { type: ButtonType.Normal, stateEffect: false })
                      .height(24)
                      .padding({ left: 8, right: 8 })
                      .fontSize(9)
                      .fontColor('#11111B')
                      .backgroundColor('#CBA6F7')
                      .borderRadius(6)
                      .onClick(() => {
                        this.onSendToAi(`请分析以下命令及输出：\n\`\`\`sh\n$ ${b.command}\n${b.output.slice(0, 2200)}\n\`\`\``);
                      })

                    Button('快照', { type: ButtonType.Normal, stateEffect: false })
                      .height(24)
                      .padding({ left: 8, right: 8 })
                      .fontSize(9)
                      .fontColor('#F9E2AF')
                      .backgroundColor('#262218')
                      .border({ width: 1, color: '#4D442A', radius: 6 })
                      .onClick(() => this.onOpenSnapshot(`$ ${b.command}\n${b.output}`))

                    Button('存片段', { type: ButtonType.Normal, stateEffect: false })
                      .height(24)
                      .padding({ left: 8, right: 8 })
                      .fontSize(9)
                      .fontColor('#A6E3A1')
                      .backgroundColor('#172920')
                      .border({ width: 1, color: '#2B4E3B', radius: 6 })
                      .onClick(() => this.onSaveAsSnippet(b.command))

                    if (b.lineCount > 7) {
                      Button(this.isExpanded(idx) ? '折叠' : '展开', { type: ButtonType.Normal, stateEffect: false })
                        .height(24)
                        .padding({ left: 8, right: 8 })
                        .fontSize(9)
                        .fontColor('#BAC2DE')
                        .backgroundColor('#22263A')
                        .borderRadius(6)
                        .onClick(() => this.toggleExpand(idx))
                    }
                  }
                }
                .scrollable(ScrollDirection.Horizontal)
                .scrollBar(BarState.Off)
                .width('100%')
              }
              .width('100%')
              .padding(10)
              .backgroundColor('#181B2B')
              .border({ width: 1, color: '#272C42', radius: 10 })
            }, (b: CommandBlockItem, idx: number) => `cb_${idx}_${b.command}_${this.isExpanded(idx) ? 1 : 0}`)
          }
        }
        .align(Alignment.TopStart)
        .width('100%')
        .height(Math.max(185, Math.min(390, this.canvasHeightVp - (this.isLandscape ? 125 : 195))))
      }
    }
    .width('94%')
    .constraintSize({ maxWidth: 620 })
    .margin({ top: this.isLandscape ? 10 : 38 })
    .padding(13)
    .backgroundColor('#F7131522')
    .border({ width: 1, color: '#30354D', radius: 16 })
    .shadow({ radius: 32, color: '#CC000000', offsetX: 0, offsetY: 12 })
  }
}
