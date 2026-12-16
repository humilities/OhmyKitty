import ohmykitty from 'libohmykitty_ohos.so';

interface SnapshotTheme {
  id: string;
  label: string;
  frameBg: string;
  cardBg: string;
  textColor: string;
  accent: string;
}

/**
 * UX-4: Carbon-Style Terminal Snapshot & Redacted Share Modal (Obsidian Glass).
 * Formats selected terminal text or recent output into a clean, shareable code card
 * with 1-tap secret/IP redaction, theme frame switching, Markdown export, and plain-text copy.
 */
@Component
export struct TerminalSnapshotModal {
  @Prop initialText: string = '';
  @Prop hostLabel: string = 'local';
  @Prop isLandscape: boolean = false;

  onCopyText: (text: string, label: string) => void = () => {};
  onClose: () => void = () => {};

  @State rawText: string = '';
  @State themeIdx: number = 0;
  @State showHostHeader: boolean = true;
  @State redactSecrets: boolean = true;
  @State trimBlanks: boolean = true;

  private readonly themes: SnapshotTheme[] = [
    { id: 'catppuccin', label: 'Mocha', frameBg: '#2A2542', cardBg: '#161622', textColor: '#E2E8F8', accent: '#CBA6F7' },
    { id: 'tokyo', label: 'Tokyo', frameBg: '#1C2A48', cardBg: '#111626', textColor: '#C0CAF5', accent: '#7AA2F7' },
    { id: 'nord', label: 'Nord', frameBg: '#273545', cardBg: '#1D2530', textColor: '#E5E9F0', accent: '#88C0D0' },
    { id: 'dracula', label: 'Dracula', frameBg: '#33223D', cardBg: '#1D1A29', textColor: '#F8F8F2', accent: '#FF79C6' }
  ];

  aboutToAppear(): void {
    if (this.initialText.trim().length > 0) {
      this.rawText = this.initialText;
    } else {
      try {
        this.rawText = ohmykitty.getRecentScreenText(45);
      } catch (_) {
        this.rawText = '';
      }
    }
  }

  private processedText(): string {
    let txt = this.rawText;
    if (this.trimBlanks) {
      const lines = txt.split('\n');
      const cleaned: string[] = [];
      let prevBlank = false;
      for (let i = 0; i < lines.length; i++) {
        const l = lines[i].trimEnd();
        if (l.length === 0) {
          if (!prevBlank && cleaned.length > 0) {
            cleaned.push('');
            prevBlank = true;
          }
        } else {
          cleaned.push(l);
          prevBlank = false;
        }
      }
      while (cleaned.length > 0 && cleaned[cleaned.length - 1] === '') {
        cleaned.pop();
      }
      txt = cleaned.join('\n');
    }
    if (this.redactSecrets) {
      // Mask IPv4 addresses, API keys (sk-..., ghp_..., Bearer ...), and email addresses
      txt = txt
        .replace(/\b(?:\d{1,3}\.){3}\d{1,3}\b/g, '***.***.***.***')
        .replace(/(Bearer\s+)[A-Za-z0-9._\-]{12,}/gi, '$1[REDACTED]')
        .replace(/\b(sk-[A-Za-z0-9_\-]{12,}|ghp_[A-Za-z0-9]{12,}|AIza[A-Za-z0-9_\-]{16,})\b/g, '[API_KEY_REDACTED]')
        .replace(/[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}/g, '[EMAIL_REDACTED]');
    }
    return txt;
  }

  private currentTheme(): SnapshotTheme {
    return this.themes[this.themeIdx] ?? this.themes[0];
  }

  build() {
    Column({ space: 10 }) {
      Row({ space: 8 }) {
        Text('终端快照 & 脱敏分享')
          .fontColor('#EDF1FF')
          .fontSize(14)
          .fontWeight(FontWeight.Bold)
          .layoutWeight(1)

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

      // Controls strip: Themes + Toggles
      Scroll() {
        Row({ space: 6 }) {
          ForEach(this.themes, (t: SnapshotTheme, idx: number) => {
            Button(t.label, { type: ButtonType.Normal, stateEffect: false })
              .height(25)
              .padding({ left: 9, right: 9 })
              .fontSize(10)
              .fontColor(this.themeIdx === idx ? '#11111B' : t.accent)
              .backgroundColor(this.themeIdx === idx ? t.accent : '#181B2B')
              .border({ width: 1, color: t.accent, radius: 7 })
              .onClick(() => { this.themeIdx = idx; })
          }, (t: SnapshotTheme) => t.id)

          Button(this.redactSecrets ? '🛡 已脱敏' : '🛡 原文', { type: ButtonType.Normal, stateEffect: false })
            .height(25)
            .padding({ left: 8, right: 8 })
            .fontSize(10)
            .fontColor(this.redactSecrets ? '#A6E3A1' : '#F9E2AF')
            .backgroundColor(this.redactSecrets ? '#172920' : '#262218')
            .border({ width: 1, color: this.redactSecrets ? '#2B4E3B' : '#4D442A', radius: 7 })
            .onClick(() => { this.redactSecrets = !this.redactSecrets; })

          Button(this.showHostHeader ? '☑ 主机名' : '☐ 主机名', { type: ButtonType.Normal, stateEffect: false })
            .height(25)
            .padding({ left: 8, right: 8 })
            .fontSize(10)
            .fontColor('#BAC2DE')
            .backgroundColor('#181B2B')
            .border({ width: 1, color: '#2B314A', radius: 7 })
            .onClick(() => { this.showHostHeader = !this.showHostHeader; })
        }
      }
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .width('100%')

      // Carbon-style Preview Card
      Column() {
        Column({ space: 8 }) {
          // macOS-style title dots + optional host label
          Row({ space: 6 }) {
            Row().width(9).height(9).borderRadius(5).backgroundColor('#F38BA8')
            Row().width(9).height(9).borderRadius(5).backgroundColor('#F9E2AF')
            Row().width(9).height(9).borderRadius(5).backgroundColor('#A6E3A1')
            if (this.showHostHeader) {
              Text(`OhmyKitty · ${this.redactSecrets ? 'remote-host' : this.hostLabel}`)
                .fontColor('#7A829E')
                .fontSize(10)
                .fontFamily('monospace')
                .margin({ left: 6 })
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            }
          }
          .width('100%')

          Scroll() {
            Text(this.processedText() || '（暂无可快照的终端内容）')
              .fontColor(this.currentTheme().textColor)
              .fontSize(10)
              .fontFamily('monospace')
              .lineHeight(15)
              .copyOption(CopyOptions.LocalDevice)
              .width('100%')
          }
          .align(Alignment.TopStart)
          .constraintSize({ maxHeight: this.isLandscape ? 165 : 270 })
        }
        .width('100%')
        .padding(12)
        .backgroundColor(this.currentTheme().cardBg)
        .border({ width: 1, color: '#2D324D', radius: 12 })
        .shadow({ radius: 16, color: '#88000000', offsetX: 0, offsetY: 6 })
      }
      .id('omk_snapshot_card')
      .width('100%')
      .padding(12)
      .backgroundColor(this.currentTheme().frameBg)
      .borderRadius(14)

      // Export actions
      Row({ space: 8 }) {
        Button('复制 Markdown', { type: ButtonType.Normal, stateEffect: false })
          .layoutWeight(1)
          .height(34)
          .fontSize(11)
          .fontWeight(FontWeight.Medium)
          .fontColor('#11111B')
          .backgroundColor('#CBA6F7')
          .borderRadius(9)
          .onClick(() => {
            const header = this.showHostHeader ? `<!-- OhmyKitty Snapshot -->\n` : '';
            this.onCopyText(`${header}\`\`\`sh\n${this.processedText()}\n\`\`\``, '已复制 Markdown 代码块');
          })

        Button('复制纯文本', { type: ButtonType.Normal, stateEffect: false })
          .layoutWeight(1)
          .height(34)
          .fontSize(11)
          .fontColor('#EDF1FF')
          .backgroundColor('#23283D')
          .border({ width: 1, color: '#343B59', radius: 9 })
          .onClick(() => {
            this.onCopyText(this.processedText(), '已复制脱敏终端文本');
          })
      }
      .width('100%')
    }
    .width('92%')
    .constraintSize({ maxWidth: 560 })
    .margin({ top: this.isLandscape ? 10 : 40 })
    .padding(14)
    .backgroundColor('#F7131522')
    .border({ width: 1, color: '#30354D', radius: 16 })
    .shadow({ radius: 32, color: '#CC000000', offsetX: 0, offsetY: 12 })
  }
}
