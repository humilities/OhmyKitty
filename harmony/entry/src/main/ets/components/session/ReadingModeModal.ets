import ohmykitty from 'libohmykitty_ohos.so';

interface MarkdownBlock {
  idx: number;
  kind: 'h1' | 'h2' | 'h3' | 'code' | 'table' | 'quote' | 'list' | 'paragraph';
  lang: string;
  text: string;
}

/**
 * UX-3: Native Mobile AI Markdown Reading Mode (Obsidian Glass).
 * Extracts soft-wrap-rejoined recent terminal output from Rust (zero ANSI noise) and renders
 * headings, scrollable fenced code blocks (with 1-tap independent copy), tables, quotes,
 * lists, and free-selectable prose with live font scaling.
 */
@Component
export struct ReadingModeModal {
  @Prop isLandscape: boolean = false;
  @Prop canvasHeightVp: number = 420;

  onCopyText: (text: string, label: string) => void = () => {};
  onSendToAiEditor: (text: string) => void = () => {};
  onClose: () => void = () => {};

  @State rawText: string = '';
  @State blocks: MarkdownBlock[] = [];
  @State fontSizeVp: number = 13;
  @State lineLimit: number = 160;

  aboutToAppear(): void {
    this.refreshFromTerminal();
  }

  private refreshFromTerminal(): void {
    try {
      this.rawText = ohmykitty.getRecentScreenText(this.lineLimit);
      this.blocks = this.parseMarkdown(this.rawText);
    } catch (_) {
      this.rawText = '';
      this.blocks = [];
    }
  }

  private parseMarkdown(src: string): MarkdownBlock[] {
    const lines = src.split('\n');
    const out: MarkdownBlock[] = [];
    let i = 0;
    let id = 0;

    while (i < lines.length) {
      const line = lines[i];
      const trimmed = line.trim();

      if (trimmed.length === 0) {
        i += 1;
        continue;
      }

      // Fenced code block ```lang ... ```
      if (trimmed.startsWith('```')) {
        const lang = trimmed.slice(3).trim();
        const codeLines: string[] = [];
        i += 1;
        while (i < lines.length && !lines[i].trim().startsWith('```')) {
          codeLines.push(lines[i]);
          i += 1;
        }
        if (i < lines.length) {
          i += 1;
        }
        out.push({ idx: id++, kind: 'code', lang: lang || 'code', text: codeLines.join('\n') });
        continue;
      }

      // Headings
      if (trimmed.startsWith('### ')) {
        out.push({ idx: id++, kind: 'h3', lang: '', text: trimmed.slice(4).trim() });
        i += 1;
        continue;
      }
      if (trimmed.startsWith('## ')) {
        out.push({ idx: id++, kind: 'h2', lang: '', text: trimmed.slice(3).trim() });
        i += 1;
        continue;
      }
      if (trimmed.startsWith('# ')) {
        out.push({ idx: id++, kind: 'h1', lang: '', text: trimmed.slice(2).trim() });
        i += 1;
        continue;
      }

      // Markdown table lines (starting & containing |)
      if (trimmed.startsWith('|') && trimmed.includes('|', 1)) {
        const tableLines: string[] = [];
        while (i < lines.length && lines[i].trim().startsWith('|')) {
          tableLines.push(lines[i].trim());
          i += 1;
        }
        out.push({ idx: id++, kind: 'table', lang: '', text: tableLines.join('\n') });
        continue;
      }

      // Blockquote
      if (trimmed.startsWith('>')) {
        const qLines: string[] = [];
        while (i < lines.length && lines[i].trim().startsWith('>')) {
          qLines.push(lines[i].trim().replace(/^>\s?/, ''));
          i += 1;
        }
        out.push({ idx: id++, kind: 'quote', lang: '', text: qLines.join('\n') });
        continue;
      }

      // Bullet or numbered list item
      if (/^([-*•]|\d+[.)])\s+/.test(trimmed)) {
        out.push({ idx: id++, kind: 'list', lang: '', text: trimmed });
        i += 1;
        continue;
      }

      // Regular paragraph (merge consecutive plain prose lines)
      const pLines: string[] = [line];
      i += 1;
      while (i < lines.length) {
        const nxt = lines[i].trim();
        if (
          nxt.length === 0 ||
          nxt.startsWith('```') ||
          nxt.startsWith('#') ||
          nxt.startsWith('>') ||
          nxt.startsWith('|') ||
          /^([-*•]|\d+[.)])\s+/.test(nxt)
        ) {
          break;
        }
        pLines.push(lines[i]);
        i += 1;
      }
      out.push({ idx: id++, kind: 'paragraph', lang: '', text: pLines.join('\n') });
    }
    return out;
  }

  build() {
    Column({ space: 9 }) {
      // Header Bar
      Row({ space: 6 }) {
        Text('阅读模式')
          .fontColor('#EDF1FF')
          .fontSize(14)
          .fontWeight(FontWeight.Bold)
        Text(`${this.lineLimit} 行`)
          .fontColor('#8A93B2')
          .fontSize(10)
          .fontFamily('monospace')
        Blank()

        Button('A-', { type: ButtonType.Normal, stateEffect: false })
          .height(26)
          .padding({ left: 8, right: 8 })
          .fontSize(10)
          .fontColor('#CDD6F4')
          .backgroundColor('#1C2032')
          .border({ width: 1, color: '#2E344D', radius: 7 })
          .onClick(() => {
            this.fontSizeVp = Math.max(10, this.fontSizeVp - 1);
          })

        Button('A+', { type: ButtonType.Normal, stateEffect: false })
          .height(26)
          .padding({ left: 8, right: 8 })
          .fontSize(10)
          .fontColor('#CDD6F4')
          .backgroundColor('#1C2032')
          .border({ width: 1, color: '#2E344D', radius: 7 })
          .onClick(() => {
            this.fontSizeVp = Math.min(20, this.fontSizeVp + 1);
          })

        Button('刷新', { type: ButtonType.Normal, stateEffect: false })
          .height(26)
          .padding({ left: 8, right: 8 })
          .fontSize(10)
          .fontColor('#89B4FA')
          .backgroundColor('#1A233A')
          .border({ width: 1, color: '#2E4069', radius: 7 })
          .onClick(() => this.refreshFromTerminal())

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

      // Content Reader Area
      Scroll() {
        Column({ space: 8 }) {
          if (this.blocks.length === 0) {
            Text('当前终端暂无可阅读的输出内容。')
              .fontColor('#7A829E')
              .fontSize(12)
              .padding(20)
              .width('100%')
          } else {
            ForEach(this.blocks, (blk: MarkdownBlock) => {
              if (blk.kind === 'h1' || blk.kind === 'h2' || blk.kind === 'h3') {
                Text(blk.text)
                  .fontColor(blk.kind === 'h1' ? '#CBA6F7' : (blk.kind === 'h2' ? '#89B4FA' : '#94E2D5'))
                  .fontSize(blk.kind === 'h1' ? this.fontSizeVp + 4 : (blk.kind === 'h2' ? this.fontSizeVp + 2 : this.fontSizeVp + 1))
                  .fontWeight(FontWeight.Bold)
                  .copyOption(CopyOptions.LocalDevice)
                  .width('100%')
                  .padding({ top: 4 })
              } else if (blk.kind === 'code') {
                Column({ space: 5 }) {
                  Row() {
                    Text(blk.lang)
                      .fontColor('#94E2D5')
                      .fontSize(9)
                      .fontFamily('monospace')
                    Blank()
                    Button('复制代码', { type: ButtonType.Normal, stateEffect: false })
                      .height(22)
                      .padding({ left: 8, right: 8 })
                      .fontSize(9)
                      .fontColor('#89B4FA')
                      .backgroundColor('#1A233A')
                      .border({ width: 1, color: '#2E4069', radius: 5 })
                      .onClick(() => this.onCopyText(blk.text, '已复制代码块'))
                  }
                  .width('100%')

                  Scroll() {
                    Text(blk.text)
                      .fontColor('#E2E8F8')
                      .fontSize(Math.max(10, this.fontSizeVp - 1))
                      .fontFamily('monospace')
                      .copyOption(CopyOptions.LocalDevice)
                  }
                  .scrollable(ScrollDirection.Horizontal)
                  .scrollBar(BarState.Off)
                  .width('100%')
                }
                .width('100%')
                .padding(9)
                .backgroundColor('#0B0D15')
                .border({ width: 1, color: '#252B42', radius: 9 })
              } else if (blk.kind === 'table') {
                Scroll() {
                  Text(blk.text)
                    .fontColor('#CDD6F4')
                    .fontSize(Math.max(10, this.fontSizeVp - 1))
                    .fontFamily('monospace')
                    .copyOption(CopyOptions.LocalDevice)
                    .padding(8)
                }
                .scrollable(ScrollDirection.Horizontal)
                .scrollBar(BarState.Off)
                .width('100%')
                .backgroundColor('#101320')
                .border({ width: 1, color: '#262C42', radius: 8 })
              } else if (blk.kind === 'quote') {
                Text(blk.text)
                  .fontColor('#BAC2DE')
                  .fontSize(this.fontSizeVp)
                  .copyOption(CopyOptions.LocalDevice)
                  .width('100%')
                  .padding({ left: 10, right: 8, top: 6, bottom: 6 })
                  .backgroundColor('#161928')
                  .border({ width: { left: 3, top: 0, right: 0, bottom: 0 }, color: '#CBA6F7', radius: 4 })
              } else if (blk.kind === 'list') {
                Text(blk.text)
                  .fontColor('#E2E8F8')
                  .fontSize(this.fontSizeVp)
                  .lineHeight(this.fontSizeVp + 7)
                  .copyOption(CopyOptions.LocalDevice)
                  .width('100%')
                  .padding({ left: 6 })
              } else {
                Text(blk.text)
                  .fontColor('#DCE3F7')
                  .fontSize(this.fontSizeVp)
                  .lineHeight(this.fontSizeVp + 7)
                  .copyOption(CopyOptions.LocalDevice)
                  .width('100%')
              }
            }, (blk: MarkdownBlock) => `md_${blk.idx}_${this.fontSizeVp}`)
          }
        }
        .alignItems(HorizontalAlign.Start)
        .padding({ left: 6, right: 6, top: 4, bottom: 12 })
      }
      .align(Alignment.TopStart)
      .width('100%')
      .height(Math.max(190, Math.min(410, this.canvasHeightVp - (this.isLandscape ? 120 : 185))))
      .backgroundColor('#141724')
      .border({ width: 1, color: '#252B40', radius: 11 })

      // Footer actions
      Row({ space: 8 }) {
        Button('复制全文', { type: ButtonType.Normal, stateEffect: false })
          .layoutWeight(1)
          .height(32)
          .fontSize(11)
          .fontColor('#89B4FA')
          .backgroundColor('#1A233A')
          .border({ width: 1, color: '#2E4069', radius: 8 })
          .onClick(() => this.onCopyText(this.rawText, '已复制阅读模式全文'))

        Button('引用追问 AI', { type: ButtonType.Normal, stateEffect: false })
          .layoutWeight(1)
          .height(32)
          .fontSize(11)
          .fontWeight(FontWeight.Medium)
          .fontColor('#11111B')
          .backgroundColor('#CBA6F7')
          .borderRadius(8)
          .onClick(() => {
            const snippet = this.rawText.slice(-1800);
            this.onSendToAiEditor(`基于以下输出继续分析：\n\`\`\`\n${snippet}\n\`\`\`\n`);
          })
      }
      .width('100%')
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
