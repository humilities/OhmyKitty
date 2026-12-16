import ohmykitty from 'libohmykitty_ohos.so';

interface GitDiffResponse {
  ok: boolean;
  isRepo?: boolean;
  root?: string;
  branch?: string;
  statusLines?: string[];
  statSummary?: string;
  diffText?: string;
  truncated?: boolean;
  error?: string;
}

interface DiffViewLine {
  idx: number;
  text: string;
  kind: 'file' | 'hunk' | 'add' | 'del' | 'ctx';
}

/**
 * Sprint 4C: Remote Git Status & Colorized Unified Diff Review Modal.
 * Designed for reviewing changes made by remote AI CLI Agents (Claude Code / Codex / Gemini)
 * directly from mobile, with 1-tap "问 AI 审查 Diff" jump into CommandEditor.
 */
@Component
export struct GitDiffModal {
  @Prop targetCwd: string = '';
  @Prop isLandscape: boolean = false;
  @Prop canvasHeightVp: number = 400;

  onAskAiReview: (promptText: string) => void = () => {};
  onClose: () => void = () => {};

  @State busy: boolean = false;
  @State isRepo: boolean = true;
  @State branch: string = '';
  @State repoRoot: string = '';
  @State statusLines: string[] = [];
  @State statSummary: string = '';
  @State diffLines: DiffViewLine[] = [];
  @State truncated: boolean = false;
  @State errorMsg: string = '';
  @State rawDiffText: string = '';

  aboutToAppear(): void {
    this.loadDiff();
  }

  private loadDiff(): void {
    this.busy = true;
    this.errorMsg = '';
    try {
      const raw = ohmykitty.gitInspectDiff(this.targetCwd.length > 0 ? this.targetCwd : undefined);
      const res = JSON.parse(raw) as GitDiffResponse;
      if (!res.ok) {
        this.errorMsg = res.error ?? '读取 Git Diff 失败';
        this.busy = false;
        return;
      }
      this.isRepo = res.isRepo === true;
      this.branch = res.branch ?? '';
      this.repoRoot = res.root ?? this.targetCwd;
      this.statusLines = res.statusLines ?? [];
      this.statSummary = res.statSummary ?? '';
      this.truncated = res.truncated === true;
      this.rawDiffText = res.diffText ?? '';
      const rawLines = this.rawDiffText.length > 0 ? this.rawDiffText.split('\n') : [];
      const mapped: DiffViewLine[] = [];
      const limit = Math.min(rawLines.length, 450);
      for (let i = 0; i < limit; i++) {
        const line = rawLines[i];
        let kind: 'file' | 'hunk' | 'add' | 'del' | 'ctx' = 'ctx';
        if (line.startsWith('diff --git ') || line.startsWith('+++ ') || line.startsWith('--- ')) {
          kind = 'file';
        } else if (line.startsWith('@@ ')) {
          kind = 'hunk';
        } else if (line.startsWith('+')) {
          kind = 'add';
        } else if (line.startsWith('-')) {
          kind = 'del';
        }
        mapped.push({ idx: i, text: line, kind: kind });
      }
      this.diffLines = mapped;
    } catch (_) {
      this.errorMsg = '解析 Git Diff 失败';
    }
    this.busy = false;
  }

  private lineColor(kind: 'file' | 'hunk' | 'add' | 'del' | 'ctx'): string {
    if (kind === 'file') return '#CBA6F7';
    if (kind === 'hunk') return '#94E2D5';
    if (kind === 'add') return '#A6E3A1';
    if (kind === 'del') return '#F38BA8';
    return '#BAC2DE';
  }

  private lineBg(kind: 'file' | 'hunk' | 'add' | 'del' | 'ctx'): ResourceColor {
    if (kind === 'add') return '#1B2D24';
    if (kind === 'del') return '#2E1C24';
    if (kind === 'hunk') return '#182830';
    return Color.Transparent;
  }

  build() {
    Column({ space: 8 }) {
      // Header bar
      Row({ space: 6 }) {
        Text('⎇ Git Diff 审查')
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
        if (this.isRepo && this.statusLines.length > 0) {
          Button('问 AI 审查', { type: ButtonType.Normal, stateEffect: false })
            .height(26)
            .padding({ left: 8, right: 8 })
            .fontSize(10)
            .fontColor('#11111B')
            .backgroundColor('#CBA6F7')
            .borderRadius(6)
            .onClick(() => {
              const files = this.statusLines.slice(0, 15).join('\n');
              this.onAskAiReview(`请帮我 Review 当前分支 (${this.branch}) 的未提交改动，重点检查潜在 Bug 与边界情况：\n${files}\n${this.statSummary}`);
            })
        }
        Button(this.busy ? '...' : $r('app.string.btn_reload'), {
          type: ButtonType.Normal,
          stateEffect: false
        })
          .height(26)
          .padding({ left: 8, right: 8 })
          .fontSize(10)
          .fontColor('#89B4FA')
          .backgroundColor('#1E2030')
          .border({ width: 1, color: '#2F3248', radius: 6 })
          .onClick(() => this.loadDiff())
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

      if (this.repoRoot.length > 0) {
        Text(`📁 ${this.repoRoot}${this.statSummary.length > 0 ? `  ·  ${this.statSummary}` : ''}`)
          .fontColor('#7F849C')
          .fontSize(10)
          .fontFamily('monospace')
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
      }

      if (this.errorMsg.length > 0) {
        Text(this.errorMsg)
          .fontColor('#F38BA8')
          .fontSize(11)
          .width('100%')
      } else if (!this.isRepo && !this.busy) {
        Text('当前目录不是 Git 仓库（可在终端 cd 进入项目目录或从 AI 会话卡片点击 Git Diff）。')
          .fontColor('#F9E2AF')
          .fontSize(11)
          .padding(10)
          .width('100%')
      } else if (this.statusLines.length === 0 && this.diffLines.length === 0 && !this.busy) {
        Text('✓ 工作区干净，暂无未提交的代码改动。')
          .fontColor('#A6E3A1')
          .fontSize(12)
          .padding(12)
          .width('100%')
      } else {
        // Changed files pill list
        if (this.statusLines.length > 0) {
          Scroll() {
            Row({ space: 5 }) {
              ForEach(this.statusLines, (st: string) => {
                Text(st.trim())
                  .fontColor(st.trim().startsWith('??') ? '#F9E2AF' : (st.trim().startsWith('D') ? '#F38BA8' : '#89B4FA'))
                  .fontSize(10)
                  .fontFamily('monospace')
                  .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                  .backgroundColor('#141520')
                  .border({ width: 1, color: '#26283A', radius: 5 })
              }, (st: string) => st)
            }
          }
          .scrollable(ScrollDirection.Horizontal)
          .scrollBar(BarState.Off)
          .width('100%')
        }

        // Colorized unified diff body
        Scroll() {
          Column({ space: 1 }) {
            if (this.diffLines.length === 0) {
              Text('仅有未追踪（Untracked）新文件，尚无已追踪文件 Diff。')
                .fontColor('#9399B2')
                .fontSize(11)
                .padding(8)
            } else {
              ForEach(this.diffLines, (ln: DiffViewLine) => {
                Text(ln.text.length > 0 ? ln.text : ' ')
                  .fontColor(this.lineColor(ln.kind))
                  .fontSize(10)
                  .fontFamily('monospace')
                  .width('100%')
                  .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                  .backgroundColor(this.lineBg(ln.kind))
              }, (ln: DiffViewLine) => `gd_${ln.idx}`)
            }
            if (this.truncated) {
              Text('… Diff 超过 90KB 已安全截断，建议在终端运行 git diff --stat 查看全量。')
                .fontColor('#F9E2AF')
                .fontSize(10)
                .padding(6)
            }
          }
          .alignItems(HorizontalAlign.Start)
          .width('100%')
        }
        .width('100%')
        .height(Math.max(150, Math.min(340, this.canvasHeightVp - (this.isLandscape ? 145 : 220))))
        .backgroundColor('#11121B')
        .border({ width: 1, color: '#282A3D', radius: 8 })
      }
    }
    .width('94%')
    .constraintSize({ maxWidth: 620 })
    .margin({ top: this.isLandscape ? 12 : 44 })
    .padding(11)
    .backgroundColor('#FA181825')
    .border({ width: 1.3, color: '#45475A', radius: 13 })
    .shadow({ radius: 24, color: '#AA000000', offsetX: 0, offsetY: 8 })
  }
}
