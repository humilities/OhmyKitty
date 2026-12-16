import ohmykitty from 'libohmykitty_ohos.so';

export interface GitFileChangeItem {
  path: string;
  code: string;
  section: 'staged' | 'unstaged' | 'untracked';
  added: number;
  deleted: number;
  binary: boolean;
}

interface GitDiffResponse {
  ok: boolean;
  isRepo?: boolean;
  root?: string;
  branch?: string;
  statusLines?: string[];
  files?: GitFileChangeItem[];
  totalAdded?: number;
  totalDeleted?: number;
  statSummary?: string;
  diffText?: string;
  truncated?: boolean;
  error?: string;
}

interface GitSingleFileResponse {
  ok: boolean;
  diffText?: string;
  truncated?: boolean;
  error?: string;
}

interface NumberedDiffLine {
  idx: number;
  oldNum: string;
  newNum: string;
  newLineNo: number;
  hunkIndex: number;
  text: string;
  kind: 'file' | 'hunk' | 'add' | 'del' | 'ctx';
}

/**
 * Sprint 4C + UX-3: File-Level Git Review Workbench & AI Task Baseline Comparison.
 * - Groups changes cleanly into Unstaged / Staged / Untracked with exact +N / -M counts.
 * - Loads per-file diffs on demand (no 90KB whole-repo truncation wall), with real line numbers,
 *   Hunk prev/next jump, wrap/scroll toggle, tap-line-to-edit in SFTP, ask-AI-on-hunk, and reviewed checkmarks.
 * - Supports recording a "Baseline Snapshot" before an AI task to highlight newly modified files afterward.
 */
@Component
export struct GitDiffModal {
  @Prop targetCwd: string = '';
  @Prop isLandscape: boolean = false;
  @Prop canvasHeightVp: number = 400;
  @Prop baselineMapJson: string = '';
  @Prop baselineRecordedAt: number = 0;

  onSaveBaseline: (mapJson: string) => void = () => {};
  onOpenFileAtLine: (fullPath: string, lineNo: number) => void = () => {};
  onCopyText: (text: string, label: string) => void = () => {};
  onAskAiReview: (promptText: string) => void = () => {};
  onClose: () => void = () => {};

  @State busy: boolean = false;
  @State isRepo: boolean = true;
  @State branch: string = '';
  @State repoRoot: string = '';
  @State statusLines: string[] = [];
  @State files: GitFileChangeItem[] = [];
  @State totalAdded: number = 0;
  @State totalDeleted: number = 0;
  @State statSummary: string = '';
  @State errorMsg: string = '';

  // Overview section fold & filters
  @State collapseUnstaged: boolean = false;
  @State collapseStaged: boolean = false;
  @State collapseUntracked: boolean = false;
  @State onlySinceBaseline: boolean = false;
  @State reviewedKeys: string[] = [];

  // Single-file detail view state
  @State selectedFile: GitFileChangeItem | null = null;
  @State fileBusy: boolean = false;
  @State fileDiffLines: NumberedDiffLine[] = [];
  @State fileRawDiff: string = '';
  @State fileTruncated: boolean = false;
  @State wrapLines: boolean = false;
  @State hunkLineIndices: number[] = [];
  @State currentHunkPos: number = 0;
  @State selectedHunkIdx: number = -1;

  private diffScroller: Scroller = new Scroller();

  aboutToAppear(): void {
    this.loadOverview();
  }

  private fileKey(f: GitFileChangeItem): string {
    return `${f.section}:${f.path}`;
  }

  private fileSignature(f: GitFileChangeItem): string {
    return `${f.code}|${f.added}|${f.deleted}|${f.binary ? 1 : 0}`;
  }

  private parseBaselineMap(): Record<string, string> {
    if (!this.baselineMapJson) {
      return {};
    }
    try {
      return JSON.parse(this.baselineMapJson) as Record<string, string>;
    } catch (_) {
      return {};
    }
  }

  private isChangedSinceBaseline(f: GitFileChangeItem): boolean {
    if (!this.baselineMapJson) {
      return false;
    }
    const base = this.parseBaselineMap();
    const prev = base[this.fileKey(f)];
    return prev === undefined || prev !== this.fileSignature(f);
  }

  private recordCurrentAsBaseline(): void {
    const map: Record<string, string> = {};
    for (let i = 0; i < this.files.length; i++) {
      const f = this.files[i];
      map[this.fileKey(f)] = this.fileSignature(f);
    }
    this.onSaveBaseline(JSON.stringify(map));
  }

  private loadOverview(): void {
    this.busy = true;
    this.errorMsg = '';
    try {
      const raw = ohmykitty.gitInspectDiff(this.targetCwd.length > 0 ? this.targetCwd : undefined);
      const res = JSON.parse(raw) as GitDiffResponse;
      if (!res.ok) {
        this.errorMsg = res.error ?? '读取 Git 状态失败';
        this.busy = false;
        return;
      }
      this.isRepo = res.isRepo === true;
      this.branch = res.branch ?? '';
      this.repoRoot = res.root ?? this.targetCwd;
      this.statusLines = res.statusLines ?? [];
      this.files = res.files ?? [];
      this.totalAdded = res.totalAdded ?? 0;
      this.totalDeleted = res.totalDeleted ?? 0;
      this.statSummary = res.statSummary ?? '';
    } catch (_) {
      this.errorMsg = '解析 Git 变更列表失败';
    }
    this.busy = false;
  }

  private openFileDiff(f: GitFileChangeItem): void {
    this.selectedFile = f;
    this.fileBusy = true;
    this.fileDiffLines = [];
    this.fileRawDiff = '';
    this.hunkLineIndices = [];
    this.currentHunkPos = 0;
    this.selectedHunkIdx = -1;
    this.errorMsg = '';

    try {
      const raw = ohmykitty.gitInspectFileDiff(
        this.repoRoot.length > 0 ? this.repoRoot : (this.targetCwd.length > 0 ? this.targetCwd : undefined),
        f.path,
        f.section === 'staged',
        f.section === 'untracked'
      );
      const res = JSON.parse(raw) as GitSingleFileResponse;
      if (!res.ok) {
        this.errorMsg = res.error ?? '读取单文件 Diff 失败';
        this.fileBusy = false;
        return;
      }
      this.fileRawDiff = res.diffText ?? '';
      this.fileTruncated = res.truncated === true;
      this.parseNumberedDiff(this.fileRawDiff);
    } catch (_) {
      this.errorMsg = '解析单文件 Diff 异常';
    }
    this.fileBusy = false;
  }

  private parseNumberedDiff(rawText: string): void {
    const rawLines = rawText.length > 0 ? rawText.split('\n') : [];
    const mapped: NumberedDiffLine[] = [];
    const hunks: number[] = [];
    let oldLine = 0;
    let newLine = 0;
    let hunkId = -1;
    const limit = Math.min(rawLines.length, 900);

    for (let i = 0; i < limit; i++) {
      const line = rawLines[i];
      if (line.startsWith('diff --git ') || line.startsWith('+++ ') || line.startsWith('--- ') || line.startsWith('index ')) {
        mapped.push({ idx: i, oldNum: '', newNum: '', newLineNo: 0, hunkIndex: hunkId, text: line, kind: 'file' });
      } else if (line.startsWith('@@ ')) {
        hunkId += 1;
        hunks.push(i);
        const m = /@@\s+-(\d+)(?:,\d+)?\s+\+(\d+)(?:,\d+)?\s+@@/.exec(line);
        if (m) {
          oldLine = parseInt(m[1], 10);
          newLine = parseInt(m[2], 10);
        }
        mapped.push({ idx: i, oldNum: '@@', newNum: '@@', newLineNo: newLine, hunkIndex: hunkId, text: line, kind: 'hunk' });
      } else if (line.startsWith('+')) {
        const curNew = newLine;
        newLine += 1;
        mapped.push({ idx: i, oldNum: '', newNum: `${curNew}`, newLineNo: curNew, hunkIndex: hunkId, text: line, kind: 'add' });
      } else if (line.startsWith('-')) {
        const curOld = oldLine;
        oldLine += 1;
        mapped.push({ idx: i, oldNum: `${curOld}`, newNum: '', newLineNo: newLine, hunkIndex: hunkId, text: line, kind: 'del' });
      } else {
        const curOld = oldLine;
        const curNew = newLine;
        if (oldLine > 0) {
          oldLine += 1;
        }
        if (newLine > 0) {
          newLine += 1;
        }
        mapped.push({
          idx: i,
          oldNum: curOld > 0 ? `${curOld}` : '',
          newNum: curNew > 0 ? `${curNew}` : '',
          newLineNo: curNew,
          hunkIndex: hunkId,
          text: line,
          kind: 'ctx'
        });
      }
    }
    this.fileDiffLines = mapped;
    this.hunkLineIndices = hunks;
    this.currentHunkPos = 0;
  }

  private jumpHunk(delta: number): void {
    if (this.hunkLineIndices.length === 0) {
      return;
    }
    let next = this.currentHunkPos + delta;
    if (next < 0) {
      next = this.hunkLineIndices.length - 1;
    } else if (next >= this.hunkLineIndices.length) {
      next = 0;
    }
    this.currentHunkPos = next;
    const lineIdx = this.hunkLineIndices[next];
    this.selectedHunkIdx = next;
    // Approximate 18vp per line for smooth jump
    this.diffScroller.scrollTo({ xOffset: 0, yOffset: Math.max(0, lineIdx * 18 - 20), animation: true });
  }

  private extractHunkText(hunkIdx: number): string {
    const lines: string[] = [];
    for (let i = 0; i < this.fileDiffLines.length; i++) {
      const ln = this.fileDiffLines[i];
      if (ln.hunkIndex === hunkIdx) {
        lines.push(ln.text);
      }
    }
    return lines.join('\n').slice(0, 3500);
  }

  private isReviewed(f: GitFileChangeItem): boolean {
    return this.reviewedKeys.includes(this.fileKey(f));
  }

  private toggleReviewed(f: GitFileChangeItem): void {
    const k = this.fileKey(f);
    if (this.reviewedKeys.includes(k)) {
      this.reviewedKeys = this.reviewedKeys.filter((x: string) => x !== k);
    } else {
      this.reviewedKeys = [...this.reviewedKeys, k];
    }
  }

  private filesBySection(section: 'unstaged' | 'staged' | 'untracked'): GitFileChangeItem[] {
    return this.files.filter((f: GitFileChangeItem): boolean => {
      if (f.section !== section) {
        return false;
      }
      if (this.onlySinceBaseline && this.baselineMapJson.length > 0) {
        return this.isChangedSinceBaseline(f);
      }
      return true;
    });
  }

  private changedSinceBaselineCount(): number {
    if (!this.baselineMapJson) {
      return 0;
    }
    let n = 0;
    for (let i = 0; i < this.files.length; i++) {
      if (this.isChangedSinceBaseline(this.files[i])) {
        n += 1;
      }
    }
    return n;
  }

  private fullFilePath(relPath: string): string {
    if (!this.repoRoot || relPath.startsWith('/')) {
      return relPath;
    }
    return this.repoRoot.endsWith('/') ? `${this.repoRoot}${relPath}` : `${this.repoRoot}/${relPath}`;
  }

  private lineColor(kind: 'file' | 'hunk' | 'add' | 'del' | 'ctx'): string {
    if (kind === 'file') return '#CBA6F7';
    if (kind === 'hunk') return '#94E2D5';
    if (kind === 'add') return '#A6E3A1';
    if (kind === 'del') return '#F38BA8';
    return '#BAC2DE';
  }

  private lineBg(kind: 'file' | 'hunk' | 'add' | 'del' | 'ctx', hunkIdx: number): ResourceColor {
    if (kind === 'hunk' && hunkIdx === this.selectedHunkIdx && hunkIdx >= 0) {
      return '#223846';
    }
    if (kind === 'add') return '#162820';
    if (kind === 'del') return '#2C1821';
    if (kind === 'hunk') return '#16252F';
    return Color.Transparent;
  }

  private codeColor(code: string): string {
    if (code === '??' || code === 'A') return '#A6E3A1';
    if (code === 'D') return '#F38BA8';
    if (code === 'R') return '#CBA6F7';
    return '#89B4FA';
  }

  @Builder
  private renderSection(title: string, section: 'unstaged' | 'staged' | 'untracked', collapsed: boolean, onToggle: () => void) {
    if (this.filesBySection(section).length > 0) {
      Column({ space: 5 }) {
        Row({ space: 6 }) {
          Text(`${collapsed ? '▸' : '▾'} ${title} (${this.filesBySection(section).length})`)
            .fontColor('#9EA7C4')
            .fontSize(11)
            .fontWeight(FontWeight.Medium)
            .layoutWeight(1)
        }
        .width('100%')
        .padding({ top: 3, bottom: 2 })
        .onClick(() => onToggle())

        if (!collapsed) {
          ForEach(this.filesBySection(section), (f: GitFileChangeItem) => {
            Row({ space: 7 }) {
              Text(f.code)
                .fontColor(this.codeColor(f.code))
                .fontSize(10)
                .fontFamily('monospace')
                .fontWeight(FontWeight.Bold)
                .width(18)

              Column({ space: 1 }) {
                Row({ space: 5 }) {
                  Text(f.path)
                    .fontColor(this.isReviewed(f) ? '#7A829E' : '#EDF1FF')
                    .fontSize(11)
                    .fontFamily('monospace')
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .layoutWeight(1)
                  if (this.isChangedSinceBaseline(f)) {
                    Text('新变动')
                      .fontColor('#11111B')
                      .fontSize(8)
                      .fontWeight(FontWeight.Bold)
                      .padding({ left: 4, right: 4, top: 1, bottom: 1 })
                      .backgroundColor('#FAB387')
                      .borderRadius(4)
                  }
                }
                .width('100%')
              }
              .layoutWeight(1)

              if (f.binary) {
                Text('BIN')
                  .fontColor('#F9E2AF')
                  .fontSize(9)
                  .fontFamily('monospace')
              } else if (f.added > 0 || f.deleted > 0) {
                Row({ space: 4 }) {
                  if (f.added > 0) {
                    Text(`+${f.added}`)
                      .fontColor('#A6E3A1')
                      .fontSize(10)
                      .fontFamily('monospace')
                  }
                  if (f.deleted > 0) {
                    Text(`-${f.deleted}`)
                      .fontColor('#F38BA8')
                      .fontSize(10)
                      .fontFamily('monospace')
                  }
                }
              }

              Text(this.isReviewed(f) ? '✓' : '○')
                .fontColor(this.isReviewed(f) ? '#A6E3A1' : '#585B70')
                .fontSize(12)
                .padding({ left: 4, right: 2 })
                .onClick(() => this.toggleReviewed(f))
            }
            .width('100%')
            .padding({ left: 9, right: 9, top: 7, bottom: 7 })
            .backgroundColor(this.isReviewed(f) ? '#141722' : '#191C2B')
            .border({ width: 1, color: this.isChangedSinceBaseline(f) ? '#5A3D2E' : '#252A3F', radius: 8 })
            .onClick(() => this.openFileDiff(f))
          }, (f: GitFileChangeItem) => `${f.section}_${f.path}_${f.added}_${f.deleted}_${this.isReviewed(f) ? 1 : 0}`)
        }
      }
      .width('100%')
    }
  }

  build() {
    Column({ space: 8 }) {
      if (this.selectedFile === null) {
        // === OVERVIEW: FILE-LEVEL CHANGE LIST ===
        Row({ space: 6 }) {
          Text('⎇ Git 审查')
            .fontColor('#CBA6F7')
            .fontSize(13)
            .fontWeight(FontWeight.Bold)
          if (this.branch.length > 0) {
            Text(this.branch)
              .fontColor('#94E2D5')
              .fontSize(10)
              .fontFamily('monospace')
              .padding({ left: 6, right: 6, top: 2, bottom: 2 })
              .backgroundColor('#18292E')
              .borderRadius(5)
          }
          Blank()
          if (this.isRepo) {
            Button('📸 记基准', { type: ButtonType.Normal, stateEffect: false })
              .height(26)
              .padding({ left: 8, right: 8 })
              .fontSize(10)
              .fontColor('#F9E2AF')
              .backgroundColor('#252118')
              .border({ width: 1, color: '#4B4229', radius: 7 })
              .onClick(() => this.recordCurrentAsBaseline())
          }
          if (this.isRepo && this.files.length > 0) {
            Button('问 AI', { type: ButtonType.Normal, stateEffect: false })
              .height(26)
              .padding({ left: 8, right: 8 })
              .fontSize(10)
              .fontWeight(FontWeight.Medium)
              .fontColor('#11111B')
              .backgroundColor('#CBA6F7')
              .borderRadius(7)
              .onClick(() => {
                const targetFiles = this.onlySinceBaseline
                  ? this.files.filter((f: GitFileChangeItem) => this.isChangedSinceBaseline(f))
                  : this.files;
                const lines = targetFiles.slice(0, 25).map((f: GitFileChangeItem) =>
                  `${f.code} ${f.path} (+${f.added} -${f.deleted})`
                ).join('\n');
                const scopeNote = this.onlySinceBaseline ? '基准快照之后的新变动' : '全部未提交改动';
                this.onAskAiReview(
                  `请帮我 Review 分支 (${this.branch}) 的${scopeNote}（共 ${targetFiles.length} 个文件，+${this.totalAdded} / -${this.totalDeleted}），重点排查潜在 Bug、安全与边界情况：\n${lines}`
                );
              })
          }
          Button(this.busy ? '...' : $r('app.string.btn_reload'), { type: ButtonType.Normal, stateEffect: false })
            .height(26)
            .padding({ left: 8, right: 8 })
            .fontSize(10)
            .fontColor('#89B4FA')
            .backgroundColor('#1A2236')
            .border({ width: 1, color: '#2E3D61', radius: 7 })
            .onClick(() => this.loadOverview())
          Button('✕', { type: ButtonType.Normal, stateEffect: false })
            .width(26)
            .height(26)
            .padding(0)
            .fontSize(11)
            .fontColor('#CDD6F4')
            .backgroundColor('#1C2032')
            .border({ width: 1, color: '#2E344D', radius: 7 })
            .onClick(() => this.onClose())
        }
        .width('100%')

        // Stats & Baseline filter bar
        if (this.isRepo) {
          Row({ space: 8 }) {
            Text(`${this.files.length} 文件`)
              .fontColor('#BAC2DE')
              .fontSize(10)
              .fontFamily('monospace')
            Text(`+${this.totalAdded}`)
              .fontColor('#A6E3A1')
              .fontSize(10)
              .fontFamily('monospace')
              .fontWeight(FontWeight.Bold)
            Text(`-${this.totalDeleted}`)
              .fontColor('#F38BA8')
              .fontSize(10)
              .fontFamily('monospace')
              .fontWeight(FontWeight.Bold)
            if (this.reviewedKeys.length > 0) {
              Text(`已阅 ${this.reviewedKeys.length}/${this.files.length}`)
                .fontColor('#94E2D5')
                .fontSize(10)
                .fontFamily('monospace')
            }
            Blank()
            if (this.baselineMapJson.length > 0) {
              Button(
                this.onlySinceBaseline
                  ? `仅新变动 (${this.changedSinceBaselineCount()})`
                  : `基准对比 (${this.changedSinceBaselineCount()})`,
                { type: ButtonType.Normal, stateEffect: false }
              )
                .height(22)
                .padding({ left: 7, right: 7 })
                .fontSize(9)
                .fontColor(this.onlySinceBaseline ? '#11111B' : '#FAB387')
                .backgroundColor(this.onlySinceBaseline ? '#FAB387' : '#2A1F1A')
                .border({ width: 1, color: '#52392C', radius: 6 })
                .onClick(() => {
                  this.onlySinceBaseline = !this.onlySinceBaseline;
                })
            }
          }
          .width('100%')
        }

        if (this.errorMsg.length > 0) {
          Text(this.errorMsg)
            .fontColor('#F38BA8')
            .fontSize(11)
            .width('100%')
        } else if (!this.isRepo && !this.busy) {
          Text('当前目录不是 Git 仓库（可在终端 cd 进入项目目录或从项目工作区打开 Git）。')
            .fontColor('#F9E2AF')
            .fontSize(11)
            .padding(10)
            .width('100%')
        } else if (this.files.length === 0 && !this.busy) {
          Text('✓ 工作区干净，暂无未提交的代码改动。')
            .fontColor('#A6E3A1')
            .fontSize(12)
            .padding(14)
            .width('100%')
        } else {
          Scroll() {
            Column({ space: 8 }) {
              this.renderSection('未暂存 · Unstaged', 'unstaged', this.collapseUnstaged, () => {
                this.collapseUnstaged = !this.collapseUnstaged;
              })
              this.renderSection('已暂存 · Staged', 'staged', this.collapseStaged, () => {
                this.collapseStaged = !this.collapseStaged;
              })
              this.renderSection('未追踪 · Untracked', 'untracked', this.collapseUntracked, () => {
                this.collapseUntracked = !this.collapseUntracked;
              })
            }
            .width('100%')
            .padding({ bottom: 6 })
          }
          .align(Alignment.TopStart)
          .width('100%')
          .height(Math.max(160, Math.min(360, this.canvasHeightVp - (this.isLandscape ? 135 : 210))))
          .scrollBar(BarState.Auto)
        }
      } else {
        // === SINGLE-FILE DIFF DETAIL VIEW ===
        Row({ space: 6 }) {
          Button('← 列表', { type: ButtonType.Normal, stateEffect: false })
            .height(26)
            .padding({ left: 8, right: 8 })
            .fontSize(10)
            .fontColor('#89B4FA')
            .backgroundColor('#1A233A')
            .border({ width: 1, color: '#2E4069', radius: 7 })
            .onClick(() => {
              this.selectedFile = null;
            })

          Text(this.selectedFile.path)
            .fontColor('#EDF1FF')
            .fontSize(11)
            .fontFamily('monospace')
            .fontWeight(FontWeight.Medium)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)

          Button(this.isReviewed(this.selectedFile) ? '✓ 已阅' : '标已阅', { type: ButtonType.Normal, stateEffect: false })
            .height(26)
            .padding({ left: 8, right: 8 })
            .fontSize(10)
            .fontColor(this.isReviewed(this.selectedFile) ? '#11111B' : '#A6E3A1')
            .backgroundColor(this.isReviewed(this.selectedFile) ? '#A6E3A1' : '#172920')
            .border({ width: 1, color: '#2B4E3B', radius: 7 })
            .onClick(() => {
              if (this.selectedFile) {
                this.toggleReviewed(this.selectedFile);
              }
            })

          Button('✕', { type: ButtonType.Normal, stateEffect: false })
            .width(26)
            .height(26)
            .padding(0)
            .fontSize(11)
            .fontColor('#CDD6F4')
            .backgroundColor('#1C2032')
            .border({ width: 1, color: '#2E344D', radius: 7 })
            .onClick(() => this.onClose())
        }
        .width('100%')

        // Single-file toolbar: Hunk prev/next, Wrap toggle, Ask AI, Copy
        Row({ space: 6 }) {
          if (this.hunkLineIndices.length > 0) {
            Button('↑ 块', { type: ButtonType.Normal, stateEffect: false })
              .height(24)
              .padding({ left: 7, right: 7 })
              .fontSize(10)
              .fontColor('#94E2D5')
              .backgroundColor('#17262A')
              .border({ width: 1, color: '#2B4A52', radius: 6 })
              .onClick(() => this.jumpHunk(-1))

            Button('↓ 块', { type: ButtonType.Normal, stateEffect: false })
              .height(24)
              .padding({ left: 7, right: 7 })
              .fontSize(10)
              .fontColor('#94E2D5')
              .backgroundColor('#17262A')
              .border({ width: 1, color: '#2B4A52', radius: 6 })
              .onClick(() => this.jumpHunk(1))

            Text(`${this.currentHunkPos + 1}/${this.hunkLineIndices.length}`)
              .fontColor('#7A829E')
              .fontSize(9)
              .fontFamily('monospace')
          }

          Button(this.wrapLines ? '自动换行' : '横向滚动', { type: ButtonType.Normal, stateEffect: false })
            .height(24)
            .padding({ left: 7, right: 7 })
            .fontSize(9)
            .fontColor('#BAC2DE')
            .backgroundColor('#1C2032')
            .border({ width: 1, color: '#2E344D', radius: 6 })
            .onClick(() => {
              this.wrapLines = !this.wrapLines;
            })

          Blank()

          Button('复制', { type: ButtonType.Normal, stateEffect: false })
            .height(24)
            .padding({ left: 7, right: 7 })
            .fontSize(9)
            .fontColor('#89B4FA')
            .backgroundColor('#1A233A')
            .border({ width: 1, color: '#2E4069', radius: 6 })
            .onClick(() => {
              const snippet = this.selectedHunkIdx >= 0
                ? this.extractHunkText(this.selectedHunkIdx)
                : this.fileRawDiff;
              this.onCopyText(snippet, this.selectedHunkIdx >= 0 ? '已复制当前改动块' : '已复制单文件 Diff');
            })

          Button(this.selectedHunkIdx >= 0 ? '问 AI 此块' : '问 AI 此文件', { type: ButtonType.Normal, stateEffect: false })
            .height(24)
            .padding({ left: 8, right: 8 })
            .fontSize(9)
            .fontWeight(FontWeight.Medium)
            .fontColor('#11111B')
            .backgroundColor('#CBA6F7')
            .borderRadius(6)
            .onClick(() => {
              if (!this.selectedFile) {
                return;
              }
              const body = this.selectedHunkIdx >= 0
                ? this.extractHunkText(this.selectedHunkIdx)
                : this.fileRawDiff.slice(0, 4000);
              this.onAskAiReview(
                `请审查文件 ${this.selectedFile.path} 的以下改动，检查是否有潜在问题或可优化点：\n\`\`\`diff\n${body}\n\`\`\``
              );
            })
        }
        .width('100%')

        if (this.fileBusy) {
          Text('正在加载单文件 Diff...')
            .fontColor('#89B4FA')
            .fontSize(11)
            .padding(16)
            .width('100%')
        } else {
          Scroll(this.diffScroller) {
            Scroll() {
              Column({ space: 1 }) {
                ForEach(this.fileDiffLines, (ln: NumberedDiffLine) => {
                  Row({ space: 4 }) {
                    Text(ln.oldNum)
                      .fontColor('#585B70')
                      .fontSize(9)
                      .fontFamily('monospace')
                      .width(26)
                      .textAlign(TextAlign.End)
                    Text(ln.newNum)
                      .fontColor('#7A829E')
                      .fontSize(9)
                      .fontFamily('monospace')
                      .width(26)
                      .textAlign(TextAlign.End)
                      .onClick(() => {
                        if (this.selectedFile && ln.newLineNo > 0) {
                          this.onOpenFileAtLine(this.fullFilePath(this.selectedFile.path), ln.newLineNo);
                        }
                      })
                    Text(ln.text.length > 0 ? ln.text : ' ')
                      .fontColor(this.lineColor(ln.kind))
                      .fontSize(10)
                      .fontFamily('monospace')
                      .constraintSize(this.wrapLines ? { maxWidth: 460 } : {})
                  }
                  .alignItems(VerticalAlign.Top)
                  .padding({ left: 4, right: 8, top: 1, bottom: 1 })
                  .backgroundColor(this.lineBg(ln.kind, ln.hunkIndex))
                  .onClick(() => {
                    if (ln.hunkIndex >= 0) {
                      this.selectedHunkIdx = this.selectedHunkIdx === ln.hunkIndex ? -1 : ln.hunkIndex;
                    }
                  })
                }, (ln: NumberedDiffLine) => `f_${ln.idx}_${this.selectedHunkIdx === ln.hunkIndex ? 1 : 0}`)

                if (this.fileTruncated) {
                  Text('… 单文件 Diff 超过 96 KB 已安全截断，可点击行号在 SFTP 编辑器查看完整文件。')
                    .fontColor('#F9E2AF')
                    .fontSize(10)
                    .padding(6)
                }
              }
              .alignItems(HorizontalAlign.Start)
            }
            .scrollable(this.wrapLines ? ScrollDirection.None : ScrollDirection.Horizontal)
            .scrollBar(BarState.Off)
          }
          .align(Alignment.TopStart)
          .width('100%')
          .height(Math.max(165, Math.min(350, this.canvasHeightVp - (this.isLandscape ? 140 : 215))))
          .backgroundColor('#0B0D15')
          .border({ width: 1, color: '#24293D', radius: 9 })

          Text('提示：点击绿色/新行号直接跳进 SFTP 编辑器该行；点击任意代码块选中后可「问 AI 此块」或「复制」。')
            .fontColor('#6C738F')
            .fontSize(9)
            .width('100%')
        }
      }
    }
    .width('94%')
    .constraintSize({ maxWidth: 640 })
    .margin({ top: this.isLandscape ? 10 : 40 })
    .padding(12)
    .backgroundColor('#F7131522')
    .border({ width: 1, color: '#30354D', radius: 16 })
    .shadow({ radius: 32, color: '#CC000000', offsetX: 0, offsetY: 12 })
  }
}
