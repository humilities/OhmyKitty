import ohmykitty from 'libohmykitty_ohos.so';

export type SftpDocKind = 'text' | 'markdown' | 'latex';
export type FileEditState = 'loaded' | 'dirty' | 'saving' | 'saved' | 'save_failed' | 'conflict';

export interface RichDocBlock {
  kind: 'h1' | 'h2' | 'h3' | 'code' | 'math' | 'quote' | 'bullet' | 'meta' | 'para';
  text: string;
}

interface SftpSaveSafeResponse {
  ok: boolean;
  saved?: boolean;
  conflict?: boolean;
  atomic?: boolean;
  bytes?: number;
  newMtime?: number;
  newHash?: string;
  remoteMtime?: number;
  remoteContent?: string;
  warning?: string;
  error?: string;
}

interface DiffLine {
  kind: 'same' | 'add' | 'del';
  text: string;
}

interface LineSnippetItem {
  lineNum: number;
  text: string;
  isTarget: boolean;
}

@Component
export struct FileEditor {
  @Prop remotePath: string = '';
  @Prop initialContent: string = '';
  @Prop initialMtime: number = 0;
  @Prop initialHash: string = '';
  @Prop readOnly: boolean = false;
  @Prop docKind: SftpDocKind = 'text';
  @Prop recoveredDraft: string = '';
  @Prop jumpToLine: number = 0;
  @Prop isLandscape: boolean = false;
  @Prop canvasHeightVp: number = 400;

  @State content: string = '';
  @State baseMtime: number = 0;
  @State baseHash: string = '';
  @State editState: FileEditState = 'loaded';
  @State editMode: boolean = true;
  @State docBlocks: RichDocBlock[] = [];
  @State statusMessage: string = '';
  @State localEditedAtMs: number = 0;

  // Draft recovery banner
  @State showDraftOffer: boolean = false;
  // Unsaved close guard
  @State confirmCloseArmed: boolean = false;

  // Conflict state
  @State conflictRemoteMtime: number = 0;
  @State conflictRemoteContent: string = '';
  @State showDiffView: boolean = false;
  @State diffLines: DiffLine[] = [];
  @State showSaveAsInput: boolean = false;
  @State saveAsPath: string = '';

  // UX-4: Find & Replace inside remote file editor
  @State showFindBar: boolean = false;
  @State findQuery: string = '';
  @State replaceQuery: string = '';

  private draftTimer: number = -1;
  private closeTimer: number = -1;

  onDraftSave: (text: string) => void = () => {};
  onDraftClear: () => void = () => {};
  onDownload: (path: string) => void = () => {};
  onOpenNative: (path: string) => void = () => {};
  onAskAiLine: (promptText: string) => void = () => {};
  onToast: (msg: string) => void = () => {};
  onClose: () => void = () => {};

  aboutToAppear(): void {
    this.content = this.initialContent;
    this.baseMtime = this.initialMtime;
    this.baseHash = this.initialHash;
    this.editState = 'loaded';
    this.editMode = this.docKind === 'text';
    if (this.docKind !== 'text') {
      this.docBlocks = this.parseRichDocBlocks(this.initialContent, this.docKind);
    }
    this.showDraftOffer = !this.readOnly && this.recoveredDraft.length > 0 && this.recoveredDraft !== this.initialContent;
    this.saveAsPath = this.suggestSaveAsPath(this.remotePath);
  }

  aboutToDisappear(): void {
    if (this.draftTimer >= 0) {
      clearTimeout(this.draftTimer);
      this.draftTimer = -1;
    }
    if (this.closeTimer >= 0) {
      clearTimeout(this.closeTimer);
      this.closeTimer = -1;
    }
  }

  private suggestSaveAsPath(path: string): string {
    const dot = path.lastIndexOf('.');
    const slash = path.lastIndexOf('/');
    if (dot > slash && dot > 0) {
      return `${path.slice(0, dot)}.local${path.slice(dot)}`;
    }
    return `${path}.local`;
  }

  private countFindMatches(): number {
    const q = this.findQuery;
    if (!q) {
      return 0;
    }
    let count = 0;
    let pos = this.content.indexOf(q);
    while (pos >= 0 && count < 999) {
      count += 1;
      pos = this.content.indexOf(q, pos + q.length);
    }
    return count;
  }

  private applyFindReplace(replaceAll: boolean): void {
    const q = this.findQuery;
    if (!q || this.readOnly) {
      return;
    }
    const idx = this.content.indexOf(q);
    if (idx < 0) {
      this.statusMessage = '未找到匹配项';
      return;
    }
    const next = replaceAll
      ? this.content.split(q).join(this.replaceQuery)
      : `${this.content.slice(0, idx)}${this.replaceQuery}${this.content.slice(idx + q.length)}`;
    this.content = next;
    this.editState = 'dirty';
    this.localEditedAtMs = Date.now();
    this.onDraftSave(next);
    this.statusMessage = replaceAll ? '已全部替换' : '已替换首处匹配';
  }

  private totalLineCount(): number {
    if (!this.content) {
      return 0;
    }
    return this.content.split('\n').length;
  }

  private formatUnixTime(sec: number): string {
    if (sec <= 0) {
      return '未知';
    }
    const d = new Date(sec * 1000);
    const pad = (n: number): string => n < 10 ? `0${n}` : `${n}`;
    return `${pad(d.getHours())}:${pad(d.getMinutes())}:${pad(d.getSeconds())}`;
  }

  private getJumpLineContext(): LineSnippetItem[] {
    if (this.jumpToLine <= 0) {
      return [];
    }
    const lines = this.content.replace(/\r\n/g, '\n').split('\n');
    if (lines.length === 0) {
      return [];
    }
    const targetIdx = Math.min(lines.length - 1, Math.max(0, this.jumpToLine - 1));
    const start = Math.max(0, targetIdx - 2);
    const end = Math.min(lines.length - 1, targetIdx + 2);
    const items: LineSnippetItem[] = [];
    for (let i = start; i <= end; i++) {
      items.push({
        lineNum: i + 1,
        text: lines[i],
        isTarget: i === targetIdx,
      });
    }
    return items;
  }

  private computeSimpleDiff(remoteText: string, localText: string): DiffLine[] {
    const rLines = remoteText.replace(/\r\n/g, '\n').split('\n');
    const lLines = localText.replace(/\r\n/g, '\n').split('\n');
    const out: DiffLine[] = [];
    const maxLen = Math.max(rLines.length, lLines.length);
    let shown = 0;
    for (let i = 0; i < maxLen && shown < 160; i++) {
      const r = i < rLines.length ? rLines[i] : undefined;
      const l = i < lLines.length ? lLines[i] : undefined;
      if (r === l && r !== undefined) {
        out.push({ kind: 'same', text: `  ${r}` });
        shown++;
      } else {
        if (r !== undefined) {
          out.push({ kind: 'del', text: `- ${r}` });
          shown++;
        }
        if (l !== undefined) {
          out.push({ kind: 'add', text: `+ ${l}` });
          shown++;
        }
      }
    }
    return out;
  }

  private stripLatexInline(raw: string): string {
    return raw
      .replace(/\\textbf\{([^}]*)\}/g, '$1')
      .replace(/\\textit\{([^}]*)\}/g, '$1')
      .replace(/\\emph\{([^}]*)\}/g, '$1')
      .replace(/\\texttt\{([^}]*)\}/g, '`$1`')
      .replace(/\\cite\{([^}]*)\}/g, '[$1]')
      .replace(/\\ref\{([^}]*)\}/g, '[$1]')
      .replace(/\\label\{[^}]*\}/g, '')
      .replace(/\\\\\s*$/g, '')
      .trim();
  }

  private parseRichDocBlocks(src: string, kind: SftpDocKind): RichDocBlock[] {
    const blocks: RichDocBlock[] = [];
    const lines = src.replace(/\r\n/g, '\n').split('\n');
    if (kind === 'markdown') {
      let inCode = false;
      let codeBuf: string[] = [];
      let inMath = false;
      let mathBuf: string[] = [];
      let paraBuf: string[] = [];
      const flushPara = () => {
        if (paraBuf.length > 0) {
          blocks.push({ kind: 'para', text: paraBuf.join(' ').trim() });
          paraBuf = [];
        }
      };
      for (let i = 0; i < lines.length; i++) {
        const line = lines[i];
        const trimmed = line.trim();
        if (inCode) {
          if (trimmed.startsWith('```')) {
            blocks.push({ kind: 'code', text: codeBuf.join('\n') });
            codeBuf = [];
            inCode = false;
          } else {
            codeBuf.push(line);
          }
          continue;
        }
        if (inMath) {
          if (trimmed.startsWith('$$')) {
            blocks.push({ kind: 'math', text: mathBuf.join('\n') });
            mathBuf = [];
            inMath = false;
          } else {
            mathBuf.push(line);
          }
          continue;
        }
        if (trimmed.startsWith('```')) { flushPara(); inCode = true; continue; }
        if (trimmed === '$$') { flushPara(); inMath = true; continue; }
        if (trimmed.startsWith('$$') && trimmed.endsWith('$$') && trimmed.length > 4) {
          flushPara();
          blocks.push({ kind: 'math', text: trimmed.slice(2, -2).trim() });
          continue;
        }
        if (trimmed.length === 0) { flushPara(); continue; }
        if (trimmed.startsWith('# ')) { flushPara(); blocks.push({ kind: 'h1', text: trimmed.slice(2).trim() }); }
        else if (trimmed.startsWith('## ')) { flushPara(); blocks.push({ kind: 'h2', text: trimmed.slice(3).trim() }); }
        else if (trimmed.startsWith('### ')) { flushPara(); blocks.push({ kind: 'h3', text: trimmed.slice(4).trim() }); }
        else if (trimmed.startsWith('> ')) { flushPara(); blocks.push({ kind: 'quote', text: trimmed.slice(2).trim() }); }
        else if (/^[-*+]\s+/.test(trimmed) || /^\d+\.\s+/.test(trimmed)) {
          flushPara();
          blocks.push({ kind: 'bullet', text: trimmed.replace(/^[-*+]\s+/, '• ') });
        } else {
          paraBuf.push(trimmed.replace(/\*\*([^*]+)\*\*/g, '$1').replace(/__([^_]+)__/g, '$1'));
        }
      }
      if (inCode && codeBuf.length > 0) blocks.push({ kind: 'code', text: codeBuf.join('\n') });
      if (inMath && mathBuf.length > 0) blocks.push({ kind: 'math', text: mathBuf.join('\n') });
      flushPara();
      return blocks;
    }

    if (kind === 'latex') {
      let inMath = false;
      let mathEnd = '';
      let mathBuf: string[] = [];
      let inCode = false;
      let codeBuf: string[] = [];
      let paraBuf: string[] = [];
      const flushPara = () => {
        if (paraBuf.length > 0) {
          const cleaned = this.stripLatexInline(paraBuf.join(' '));
          if (cleaned.length > 0) blocks.push({ kind: 'para', text: cleaned });
          paraBuf = [];
        }
      };
      for (let i = 0; i < lines.length; i++) {
        const line = lines[i];
        const trimmed = line.trim();
        if (inCode) {
          if (trimmed.includes('\\end{verbatim}') || trimmed.includes('\\end{lstlisting}')) {
            blocks.push({ kind: 'code', text: codeBuf.join('\n') });
            codeBuf = [];
            inCode = false;
          } else {
            codeBuf.push(line);
          }
          continue;
        }
        if (inMath) {
          if (trimmed.includes(mathEnd)) {
            const before = trimmed.split(mathEnd)[0].trim();
            if (before.length > 0) mathBuf.push(before);
            blocks.push({ kind: 'math', text: mathBuf.join('\n').trim() });
            mathBuf = [];
            inMath = false;
          } else {
            mathBuf.push(line);
          }
          continue;
        }
        if (trimmed.length === 0 || trimmed.startsWith('%')) { flushPara(); continue; }
        if (trimmed.startsWith('\\begin{verbatim}') || trimmed.startsWith('\\begin{lstlisting}')) {
          flushPara(); inCode = true; continue;
        }
        const envMatch = trimmed.match(/^\\begin\{(equation\*?|align\*?|gather\*?|math)\}/);
        if (envMatch) { flushPara(); inMath = true; mathEnd = `\\end{${envMatch[1]}}`; continue; }
        if (trimmed.startsWith('\\[') || trimmed === '$$') {
          flushPara();
          const endTok = trimmed.startsWith('\\[') ? '\\]' : '$$';
          if (trimmed.length > 4 && trimmed.endsWith(endTok)) {
            blocks.push({ kind: 'math', text: trimmed.slice(2, -2).trim() });
          } else {
            inMath = true;
            mathEnd = endTok;
          }
          continue;
        }
        const titleMatch = trimmed.match(/^\\title\{(.+)\}/);
        if (titleMatch) { flushPara(); blocks.push({ kind: 'h1', text: this.stripLatexInline(titleMatch[1]) }); continue; }
        const authorMatch = trimmed.match(/^\\author\{(.+)\}/);
        if (authorMatch) { flushPara(); blocks.push({ kind: 'meta', text: `Author: ${this.stripLatexInline(authorMatch[1])}` }); continue; }
        const secMatch = trimmed.match(/^\\section\*?\{(.+)\}/);
        if (secMatch) { flushPara(); blocks.push({ kind: 'h1', text: this.stripLatexInline(secMatch[1]) }); continue; }
        const subMatch = trimmed.match(/^\\subsection\*?\{(.+)\}/);
        if (subMatch) { flushPara(); blocks.push({ kind: 'h2', text: this.stripLatexInline(subMatch[1]) }); continue; }
        const subsubMatch = trimmed.match(/^\\subsubsection\*?\{(.+)\}/);
        if (subsubMatch) { flushPara(); blocks.push({ kind: 'h3', text: this.stripLatexInline(subsubMatch[1]) }); continue; }
        if (trimmed.startsWith('\\item')) { flushPara(); blocks.push({ kind: 'bullet', text: `• ${this.stripLatexInline(trimmed.slice(5))}` }); continue; }
        if (/^\\(documentclass|usepackage|begin\{document\}|end\{document\}|maketitle|begin\{itemize\}|end\{itemize\}|begin\{enumerate\}|end\{enumerate\}|date|tableofcontents)/.test(trimmed)) {
          flushPara(); continue;
        }
        paraBuf.push(trimmed);
      }
      if (inMath && mathBuf.length > 0) blocks.push({ kind: 'math', text: mathBuf.join('\n') });
      if (inCode && codeBuf.length > 0) blocks.push({ kind: 'code', text: codeBuf.join('\n') });
      flushPara();
      return blocks;
    }

    return [{ kind: 'code', text: src }];
  }

  private handleContentEdit(nextText: string): void {
    if (this.readOnly || nextText === this.content) {
      return;
    }
    this.content = nextText;
    this.localEditedAtMs = Date.now();
    this.editState = 'dirty';
    this.confirmCloseArmed = false;
    this.statusMessage = '';
    if (this.draftTimer >= 0) {
      clearTimeout(this.draftTimer);
    }
    this.draftTimer = setTimeout(() => {
      this.onDraftSave(nextText);
      this.draftTimer = -1;
    }, 300);
  }

  private performSave(targetPath: string, forceOverwrite: boolean): void {
    if (this.readOnly) {
      return;
    }
    this.editState = 'saving';
    this.statusMessage = '正在校验并保存...';
    const isSamePath = targetPath === this.remotePath;
    try {
      const raw = ohmykitty.sftpSaveFileSafe(
        targetPath,
        this.content,
        isSamePath && this.baseMtime > 0 ? this.baseMtime : undefined,
        isSamePath && this.baseHash.length > 0 ? this.baseHash : undefined,
        forceOverwrite || !isSamePath
      );
      const res = JSON.parse(raw) as SftpSaveSafeResponse;
      if (!res.ok) {
        this.editState = 'save_failed';
        this.statusMessage = res.error ?? '保存失败，本地草稿已安全保留，可点击重试';
        this.onDraftSave(this.content);
        return;
      }
      if (res.conflict) {
        this.editState = 'conflict';
        this.conflictRemoteMtime = res.remoteMtime ?? 0;
        this.conflictRemoteContent = res.remoteContent ?? '';
        this.diffLines = this.computeSimpleDiff(this.conflictRemoteContent, this.content);
        this.showDiffView = false;
        this.showSaveAsInput = false;
        this.statusMessage = '';
        this.onDraftSave(this.content);
        return;
      }
      this.baseMtime = res.newMtime ?? this.baseMtime;
      this.baseHash = res.newHash ?? this.baseHash;
      this.editState = 'saved';
      this.showDiffView = false;
      this.showSaveAsInput = false;
      this.onDraftClear();
      const atomicTag = res.atomic ? '原子写入' : '直接写入';
      this.statusMessage = res.warning && res.warning.length > 0
        ? res.warning
        : `已保存 (${res.bytes ?? 0}B · ${atomicTag})`;
      this.onToast(isSamePath ? `已保存 ${this.remotePath.split('/').pop()}` : `已另存为 ${targetPath}`);
    } catch (_) {
      this.editState = 'save_failed';
      this.statusMessage = '网络异常，本地草稿已保留，可重试保存';
      this.onDraftSave(this.content);
    }
  }

  private handleCloseClick(): void {
    if (this.editState === 'dirty' || this.editState === 'save_failed' || this.editState === 'conflict') {
      if (!this.confirmCloseArmed) {
        this.confirmCloseArmed = true;
        this.onDraftSave(this.content);
        this.statusMessage = '有未保存修改（已存本地草稿），再点一次 ✕ 确认离开';
        if (this.closeTimer >= 0) {
          clearTimeout(this.closeTimer);
        }
        this.closeTimer = setTimeout(() => {
          this.confirmCloseArmed = false;
          this.closeTimer = -1;
        }, 3200);
        return;
      }
      this.onDraftSave(this.content);
    }
    this.onClose();
  }

  private stateBadgeText(): string {
    if (this.readOnly) return '只读预览';
    switch (this.editState) {
      case 'dirty': return '● 未保存';
      case 'saving': return '保存中...';
      case 'saved': return '✓ 已保存';
      case 'save_failed': return '⚠ 保存失败';
      case 'conflict': return '⚠ 远端冲突';
      default: return '已加载';
    }
  }

  private stateBadgeColor(): string {
    if (this.readOnly) return '#F9E2AF';
    switch (this.editState) {
      case 'dirty': return '#F9E2AF';
      case 'saving': return '#89B4FA';
      case 'saved': return '#A6E3A1';
      case 'save_failed':
      case 'conflict': return '#F38BA8';
      default: return '#9399B2';
    }
  }

  build() {
    Column({ space: 8 }) {
      // Header Bar
      Row({ space: 5 }) {
        Column({ space: 1 }) {
          Text(this.remotePath)
            .fontColor('#F9E2AF')
            .fontSize(11)
            .fontFamily('monospace')
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(this.stateBadgeText())
            .fontColor(this.stateBadgeColor())
            .fontSize(10)
            .fontFamily('monospace')
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        if (this.docKind !== 'text') {
          Button(this.editMode ? $r('app.string.sftp_read_mode') : $r('app.string.sftp_edit_mode'), { type: ButtonType.Normal, stateEffect: false })
            .height(26)
            .padding({ left: 8, right: 8 })
            .fontSize(10)
            .fontWeight(FontWeight.Medium)
            .fontColor('#11111B')
            .backgroundColor(this.docKind === 'latex' ? '#CBA6F7' : '#94E2D5')
            .borderRadius(6)
            .onClick(() => {
              if (this.editMode) {
                this.docBlocks = this.parseRichDocBlocks(this.content, this.docKind);
              }
              this.editMode = !this.editMode;
            })
        }

        Button($r('app.string.sftp_open_native'), { type: ButtonType.Normal, stateEffect: false })
          .height(26)
          .padding({ left: 7, right: 7 })
          .fontSize(10)
          .fontColor('#E2E8F8')
          .backgroundColor('#242638')
          .border({ width: 1, color: '#34374E', radius: 6 })
          .onClick(() => this.onOpenNative(this.remotePath))

        if (!this.readOnly) {
          Button(
            this.editState === 'save_failed' ? $r('app.string.sftp_retry_save') : $r('app.string.sftp_save'),
            { type: ButtonType.Normal, stateEffect: false }
          )
            .height(26)
            .padding({ left: 8, right: 8 })
            .fontSize(10)
            .fontWeight(FontWeight.Medium)
            .fontColor('#11111B')
            .backgroundColor(this.editState === 'save_failed' ? '#F9E2AF' : '#A6E3A1')
            .borderRadius(6)
            .onClick(() => this.performSave(this.remotePath, false))
        }

        Button('查找', { type: ButtonType.Normal, stateEffect: false })
          .height(26)
          .padding({ left: 7, right: 7 })
          .fontSize(10)
          .fontColor(this.showFindBar ? '#11111B' : '#F9E2AF')
          .backgroundColor(this.showFindBar ? '#F9E2AF' : '#262218')
          .border({ width: 1, color: '#4D442A', radius: 6 })
          .onClick(() => {
            this.showFindBar = !this.showFindBar;
          })

        Button($r('app.string.sftp_download'), { type: ButtonType.Normal, stateEffect: false })
          .height(26)
          .padding({ left: 8, right: 8 })
          .fontSize(10)
          .fontColor('#11111B')
          .backgroundColor('#89B4FA')
          .borderRadius(6)
          .onClick(() => this.onDownload(this.remotePath))

        Button('✕', { type: ButtonType.Normal, stateEffect: false })
          .height(26)
          .width(26)
          .padding(0)
          .fontSize(11)
          .fontColor(this.confirmCloseArmed ? '#11111B' : '#CDD6F4')
          .backgroundColor(this.confirmCloseArmed ? '#F38BA8' : '#313244')
          .borderRadius(6)
          .onClick(() => this.handleCloseClick())
      }
      .width('100%')

      if (this.showFindBar) {
        Column({ space: 6 }) {
          Row({ space: 6 }) {
            TextInput({ placeholder: '查找内容...', text: this.findQuery })
              .layoutWeight(1)
              .height(30)
              .padding({ left: 8, right: 8, top: 0, bottom: 0 })
              .fontSize(11)
              .fontFamily('monospace')
              .fontColor('#EDF1FF')
              .placeholderColor('#636B87')
              .backgroundColor('#0B0D15')
              .border({ width: 1, color: '#282E45', radius: 7 })
              .onChange((v: string) => { this.findQuery = v; })
            Text(`${this.countFindMatches()} 处 · ${this.totalLineCount()} 行`)
              .fontColor('#8A93B2')
              .fontSize(9)
              .fontFamily('monospace')
          }
          .width('100%')

          if (!this.readOnly) {
            Row({ space: 6 }) {
              TextInput({ placeholder: '替换为...', text: this.replaceQuery })
                .layoutWeight(1)
                .height(30)
                .padding({ left: 8, right: 8, top: 0, bottom: 0 })
                .fontSize(11)
                .fontFamily('monospace')
                .fontColor('#EDF1FF')
                .placeholderColor('#636B87')
                .backgroundColor('#0B0D15')
                .border({ width: 1, color: '#282E45', radius: 7 })
                .onChange((v: string) => { this.replaceQuery = v; })
              Button('替换', { type: ButtonType.Normal, stateEffect: false })
                .height(28)
                .padding({ left: 8, right: 8 })
                .fontSize(10)
                .fontColor('#EDF1FF')
                .backgroundColor('#23283D')
                .borderRadius(7)
                .onClick(() => this.applyFindReplace(false))
              Button('全替', { type: ButtonType.Normal, stateEffect: false })
                .height(28)
                .padding({ left: 8, right: 8 })
                .fontSize(10)
                .fontColor('#11111B')
                .backgroundColor('#FAB387')
                .borderRadius(7)
                .onClick(() => this.applyFindReplace(true))
            }
            .width('100%')
          }
        }
        .width('100%')
        .padding(8)
        .backgroundColor('#141724')
        .border({ width: 1, color: '#262C42', radius: 8 })
      }

      // Error / Target Line Context Banner (Sprint 3B: jumped from terminal error path:line)
      if (this.jumpToLine > 0) {
        Column({ space: 4 }) {
          Row({ space: 6 }) {
            Text(`🎯 已定位到第 ${this.jumpToLine} 行`)
              .fontColor('#FAB387')
              .fontSize(11)
              .fontWeight(FontWeight.Bold)
              .layoutWeight(1)
            Button('问 AI 修复此行', { type: ButtonType.Normal, stateEffect: false })
              .height(22)
              .padding({ left: 8, right: 8 })
              .fontSize(10)
              .fontColor('#11111B')
              .backgroundColor('#CBA6F7')
              .borderRadius(6)
              .onClick(() => {
                const ctxLines = this.getJumpLineContext()
                  .map((it): string => `${it.lineNum}: ${it.text}`)
                  .join('\n');
                this.onAskAiLine(`请帮我分析并修复 ${this.remotePath}:${this.jumpToLine} 附近的问题：\n\`\`\`\n${ctxLines}\n\`\`\`\n`);
              })
          }
          .width('100%')

          ForEach(this.getJumpLineContext(), (it: LineSnippetItem) => {
            Row({ space: 6 }) {
              Text(`${it.lineNum}`)
                .fontColor(it.isTarget ? '#FAB387' : '#6C7086')
                .fontSize(10)
                .fontFamily('monospace')
                .width(34)
                .textAlign(TextAlign.End)
              Text(it.text.length > 0 ? it.text : ' ')
                .fontColor(it.isTarget ? '#FCE8D5' : '#A6ADC8')
                .fontSize(10)
                .fontFamily('monospace')
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .layoutWeight(1)
            }
            .width('100%')
            .padding({ left: 4, right: 4, top: 2, bottom: 2 })
            .backgroundColor(it.isTarget ? '#382520' : Color.Transparent)
            .borderRadius(4)
          }, (it: LineSnippetItem) => `jmp_${it.lineNum}`)
        }
        .width('100%')
        .padding(8)
        .backgroundColor('#1A1826')
        .border({ width: 1, color: '#5A3A2E', radius: 8 })
      }

      // Local Draft Recovery Banner
      if (this.showDraftOffer) {
        Row({ space: 6 }) {
          Text($r('app.string.sftp_draft_found'))
            .fontColor('#94E2D5')
            .fontSize(10)
            .layoutWeight(1)
          Button($r('app.string.sftp_restore_draft'), { type: ButtonType.Normal, stateEffect: false })
            .height(22)
            .padding({ left: 8, right: 8 })
            .fontSize(10)
            .fontColor('#11111B')
            .backgroundColor('#94E2D5')
            .borderRadius(6)
            .onClick(() => {
              this.content = this.recoveredDraft;
              this.editState = 'dirty';
              this.showDraftOffer = false;
              if (this.docKind !== 'text') {
                this.docBlocks = this.parseRichDocBlocks(this.content, this.docKind);
              }
            })
          Button($r('app.string.sftp_discard_draft'), { type: ButtonType.Normal, stateEffect: false })
            .height(22)
            .padding({ left: 8, right: 8 })
            .fontSize(10)
            .fontColor('#CDD6F4')
            .backgroundColor('#242638')
            .borderRadius(6)
            .onClick(() => {
              this.showDraftOffer = false;
              this.onDraftClear();
            })
        }
        .width('100%')
        .padding({ left: 8, right: 8, top: 6, bottom: 6 })
        .backgroundColor('#18292E')
        .border({ width: 1, color: '#94E2D5', radius: 8 })
      }

      // Remote Conflict Resolution Panel (Diff / Save As / Reload / Keep Draft)
      if (this.editState === 'conflict') {
        Column({ space: 7 }) {
          Text($r('app.string.sftp_conflict_title'))
            .fontColor('#F38BA8')
            .fontSize(12)
            .fontWeight(FontWeight.Bold)
            .width('100%')

          Text(`本地编辑时间：${this.formatUnixTime(Math.floor(this.localEditedAtMs / 1000))}  ·  远端修改时间：${this.formatUnixTime(this.conflictRemoteMtime)}`)
            .fontColor('#BAC2DE')
            .fontSize(10)
            .fontFamily('monospace')
            .width('100%')

          Row({ space: 6 }) {
            Button(this.showDiffView ? '隐藏差异' : $r('app.string.sftp_conflict_diff'), { type: ButtonType.Normal, stateEffect: false })
              .height(26)
              .padding({ left: 8, right: 8 })
              .fontSize(10)
              .fontColor('#89B4FA')
              .backgroundColor('#1E263D')
              .border({ width: 1, color: '#3B4E75', radius: 6 })
              .onClick(() => {
                this.showDiffView = !this.showDiffView;
              })

            Button($r('app.string.sftp_conflict_save_as'), { type: ButtonType.Normal, stateEffect: false })
              .height(26)
              .padding({ left: 8, right: 8 })
              .fontSize(10)
              .fontColor('#11111B')
              .backgroundColor('#A6E3A1')
              .borderRadius(6)
              .onClick(() => {
                this.showSaveAsInput = !this.showSaveAsInput;
              })

            Button($r('app.string.sftp_conflict_reload'), { type: ButtonType.Normal, stateEffect: false })
              .height(26)
              .padding({ left: 8, right: 8 })
              .fontSize(10)
              .fontColor('#F9E2AF')
              .backgroundColor('#242638')
              .border({ width: 1, color: '#453C5C', radius: 6 })
              .onClick(() => {
                this.content = this.conflictRemoteContent;
                this.baseMtime = this.conflictRemoteMtime;
                this.editState = 'loaded';
                this.showDiffView = false;
                this.showSaveAsInput = false;
                this.onDraftClear();
                this.onToast('已重新加载远端最新版本');
              })

            Button($r('app.string.sftp_conflict_keep_draft'), { type: ButtonType.Normal, stateEffect: false })
              .height(26)
              .padding({ left: 8, right: 8 })
              .fontSize(10)
              .fontColor('#CDD6F4')
              .backgroundColor('#242638')
              .borderRadius(6)
              .onClick(() => {
                this.onDraftSave(this.content);
                this.editState = 'dirty';
                this.statusMessage = '已保留本地加密草稿';
              })
          }
          .width('100%')

          if (this.showSaveAsInput) {
            Row({ space: 6 }) {
              TextInput({ text: this.saveAsPath })
                .layoutWeight(1)
                .height(30)
                .fontSize(11)
                .fontFamily('monospace')
                .fontColor('#E2E8F8')
                .backgroundColor('#11111B')
                .border({ width: 1, color: '#89B4FA', radius: 6 })
                .onChange((v: string) => { this.saveAsPath = v; })

              Button('保存副本', { type: ButtonType.Normal, stateEffect: false })
                .height(30)
                .padding({ left: 9, right: 9 })
                .fontSize(10)
                .fontColor('#11111B')
                .backgroundColor('#A6E3A1')
                .borderRadius(6)
                .onClick(() => {
                  const p = this.saveAsPath.trim();
                  if (p.length > 0) {
                    this.performSave(p, true);
                  }
                })
            }
            .width('100%')
          }

          if (this.showDiffView) {
            Column({ space: 6 }) {
              Scroll() {
                Column({ space: 2 }) {
                  ForEach(this.diffLines, (dl: DiffLine, idx: number) => {
                    Text(dl.text)
                      .width('100%')
                      .fontSize(10)
                      .fontFamily('monospace')
                      .fontColor(dl.kind === 'add' ? '#A6E3A1' : (dl.kind === 'del' ? '#F38BA8' : '#7F849C'))
                      .backgroundColor(dl.kind === 'add' ? '#182A20' : (dl.kind === 'del' ? '#2D1A22' : Color.Transparent))
                      .padding({ left: 6, right: 6, top: 1, bottom: 1 })
                  }, (dl: DiffLine, idx: number) => `${idx}_${dl.kind}`)
                }
                .width('100%')
              }
              .align(Alignment.TopStart)
              .width('100%')
              .constraintSize({ maxHeight: 120 })
              .backgroundColor('#11111B')
              .border({ width: 1, color: '#2A2C3E', radius: 6 })

              Row() {
                Blank()
                Button('确认强行覆盖远端', { type: ButtonType.Normal, stateEffect: false })
                  .height(24)
                  .padding({ left: 9, right: 9 })
                  .fontSize(10)
                  .fontColor('#11111B')
                  .backgroundColor('#F38BA8')
                  .borderRadius(6)
                  .onClick(() => this.performSave(this.remotePath, true))
              }
              .width('100%')
            }
            .width('100%')
          }
        }
        .width('100%')
        .padding(9)
        .backgroundColor('#2B1A22')
        .border({ width: 1, color: '#F38BA8', radius: 9 })
      }

      if (this.statusMessage.length > 0) {
        Text(this.statusMessage)
          .fontColor(this.editState === 'save_failed' ? '#F38BA8' : '#94E2D5')
          .fontSize(10)
          .width('100%')
      }

      // Body: Markdown/LaTeX Reader OR Monospace Editor
      if (!this.editMode && this.docKind !== 'text') {
        Scroll() {
          Column({ space: 7 }) {
            ForEach(this.docBlocks, (blk: RichDocBlock) => {
              if (blk.kind === 'h1') {
                Text(blk.text).fontColor('#CBA6F7').fontSize(16).fontWeight(FontWeight.Bold).width('100%').padding({ top: 4 })
              } else if (blk.kind === 'h2') {
                Text(blk.text).fontColor('#89B4FA').fontSize(14).fontWeight(FontWeight.Bold).width('100%').padding({ top: 3 })
              } else if (blk.kind === 'h3') {
                Text(blk.text).fontColor('#94E2D5').fontSize(13).fontWeight(FontWeight.Medium).width('100%')
              } else if (blk.kind === 'meta') {
                Text(blk.text).fontColor('#A6ADC8').fontSize(11).fontStyle(FontStyle.Italic).width('100%')
              } else if (blk.kind === 'math') {
                Text(blk.text).fontColor('#F9E2AF').fontSize(12).fontFamily('monospace').width('100%').padding(9).backgroundColor('#161626').border({ width: 1, color: '#453C5C', radius: 7 })
              } else if (blk.kind === 'code') {
                Text(blk.text).fontColor('#A6E3A1').fontSize(11).fontFamily('monospace').width('100%').padding(9).backgroundColor('#11111B').border({ width: 1, color: '#2A2C3E', radius: 7 })
              } else if (blk.kind === 'quote') {
                Text(blk.text).fontColor('#BAC2DE').fontSize(12).fontStyle(FontStyle.Italic).width('100%').padding({ left: 10, top: 4, bottom: 4 }).border({ width: { left: 3 }, color: '#89B4FA' })
              } else if (blk.kind === 'bullet') {
                Text(blk.text).fontColor('#CDD6F4').fontSize(12).width('100%').padding({ left: 8 })
              } else {
                Text(blk.text).fontColor('#CDD6F4').fontSize(12).lineHeight(18).width('100%')
              }
            })
          }
          .width('100%')
          .padding(8)
        }
        .width('100%')
        .height(this.isLandscape ? Math.max(165, this.canvasHeightVp - 130) : 300)
        .backgroundColor('#131420')
        .border({ width: 1, color: '#2A2C3E', radius: 8 })
      } else {
        TextArea({ text: this.content })
          .width('100%')
          .height(this.isLandscape ? Math.max(165, this.canvasHeightVp - 130) : 300)
          .fontSize(11)
          .fontFamily('monospace')
          .fontColor('#CDD6F4')
          .backgroundColor('#11111B')
          .border({ width: 1, color: this.editState === 'dirty' ? '#F9E2AF' : '#313244', radius: 6 })
          .enabled(!this.readOnly)
          .onChange((v: string) => this.handleContentEdit(v))
      }
    }
    .width(this.isLandscape ? '86%' : '94%')
    .constraintSize({ maxWidth: 640 })
    .margin({ top: this.isLandscape ? 12 : 40 })
    .padding(12)
    .backgroundColor('#FA181825')
    .border({ width: 1.5, color: this.editState === 'conflict' ? '#F38BA8' : '#F9E2AF', radius: 12 })
    .shadow({ radius: 24, color: '#AA000000', offsetX: 0, offsetY: 8 })
  }
}
