import { pasteboard } from '@kit.BasicServicesKit';
import { DraftStorageMode } from '../../services/DraftStore';
import { InputRouter } from '../../services/InputRouter';

export type EditorInputMode = 'command' | 'prompt' | 'raw';

@Component
export struct CommandEditor {
  @Prop initialText: string = '';
  @Prop initialMode: EditorInputMode = 'prompt';
  @Prop lockedTabId: number = 1;
  @Prop lockedPaneIdx: number = 0;
  @Prop lockedTargetLabel: string = 'local · Pane 1';
  @Prop currentTabId: number = 1;
  @Prop currentPaneIdx: number = 0;
  @Prop currentTargetLabel: string = 'local · Pane 1';
  @Prop draftMode: DraftStorageMode = 'encrypted';
  @Prop isLandscape: boolean = false;
  @Prop canvasHeightVp: number = 400;

  @State text: string = '';
  @State editorMode: EditorInputMode = 'prompt';
  @State fullScreen: boolean = false;
  @State confirmClearArmed: boolean = false;
  @State draftSavedHint: boolean = false;
  @State targetWarning: string = '';

  private undoStack: string[] = [];
  private redoStack: string[] = [];
  private saveDebounceTimer: number = -1;
  private clearConfirmTimer: number = -1;
  private suppressHistoryPush: boolean = false;

  onDraftChange: (nextText: string) => void = () => {};
  onRelockToCurrent: () => void = () => {};
  onClose: () => void = () => {};
  onSend: (
    tabId: number,
    paneIdx: number,
    payload: string,
    appendEnter: boolean,
    mode: EditorInputMode
  ) => boolean = () => false;

  aboutToAppear(): void {
    this.text = this.initialText;
    this.editorMode = this.initialMode;
    this.undoStack = [];
    this.redoStack = [];
    this.draftSavedHint = this.initialText.length > 0 && this.draftMode !== 'off';
  }

  aboutToDisappear(): void {
    if (this.saveDebounceTimer >= 0) {
      clearTimeout(this.saveDebounceTimer);
      this.saveDebounceTimer = -1;
    }
    if (this.clearConfirmTimer >= 0) {
      clearTimeout(this.clearConfirmTimer);
      this.clearConfirmTimer = -1;
    }
  }

  private targetChanged(): boolean {
    return this.lockedTabId !== this.currentTabId || this.lockedPaneIdx !== this.currentPaneIdx;
  }

  private applyTextChange(nextValue: string): void {
    if (nextValue === this.text) {
      return;
    }
    if (!this.suppressHistoryPush) {
      if (this.undoStack.length === 0 || this.undoStack[this.undoStack.length - 1] !== this.text) {
        this.undoStack.push(this.text);
        if (this.undoStack.length > 40) {
          this.undoStack.shift();
        }
      }
      this.redoStack = [];
    }
    this.text = nextValue;
    this.confirmClearArmed = false;
    this.targetWarning = '';
    this.scheduleDraftSave(nextValue);
  }

  private scheduleDraftSave(val: string): void {
    if (this.saveDebounceTimer >= 0) {
      clearTimeout(this.saveDebounceTimer);
    }
    this.draftSavedHint = false;
    this.saveDebounceTimer = setTimeout(() => {
      this.onDraftChange(val);
      this.draftSavedHint = val.length > 0 && this.draftMode !== 'off';
      this.saveDebounceTimer = -1;
    }, 220);
  }

  private performUndo(): void {
    if (this.undoStack.length === 0) {
      return;
    }
    const prev = this.undoStack.pop()!;
    this.redoStack.push(this.text);
    this.suppressHistoryPush = true;
    this.text = prev;
    this.suppressHistoryPush = false;
    this.scheduleDraftSave(prev);
  }

  private performRedo(): void {
    if (this.redoStack.length === 0) {
      return;
    }
    const next = this.redoStack.pop()!;
    this.undoStack.push(this.text);
    this.suppressHistoryPush = true;
    this.text = next;
    this.suppressHistoryPush = false;
    this.scheduleDraftSave(next);
  }

  private handleClearClick(): void {
    if (!this.text) {
      return;
    }
    if (!this.confirmClearArmed) {
      this.confirmClearArmed = true;
      if (this.clearConfirmTimer >= 0) {
        clearTimeout(this.clearConfirmTimer);
      }
      this.clearConfirmTimer = setTimeout(() => {
        this.confirmClearArmed = false;
        this.clearConfirmTimer = -1;
      }, 2800);
      return;
    }
    this.confirmClearArmed = false;
    this.applyTextChange('');
  }

  private async pasteIntoEditor(): Promise<void> {
    try {
      const pb = pasteboard.getSystemPasteboard();
      const data = await pb.getData();
      const clip = data.getPrimaryText();
      if (clip && clip.length > 0) {
        this.applyTextChange(this.text + clip);
      }
    } catch (_) {
      // ignore
    }
  }

  private triggerSend(appendEnter: boolean): void {
    if (!this.text || this.text.length === 0) {
      return;
    }
    // Flush draft synchronously before dispatching
    if (this.saveDebounceTimer >= 0) {
      clearTimeout(this.saveDebounceTimer);
      this.saveDebounceTimer = -1;
    }
    if (this.targetChanged()) {
      this.targetWarning = `当前已切至 ${this.currentTargetLabel}，请点击上方切换目标或确认仍发往 ${this.lockedTargetLabel}`;
      return;
    }
    const ok = this.onSend(
      this.lockedTabId,
      this.lockedPaneIdx,
      this.text,
      appendEnter,
      this.editorMode
    );
    if (!ok) {
      this.targetWarning = '原目标窗格已关闭或断开，草稿已保留，请切换到有效窗格后再发送';
      this.onDraftChange(this.text);
    }
  }

  private draftStatusLabel(): ResourceStr {
    if (this.draftMode === 'off') {
      return $r('app.string.editor_draft_off');
    }
    if (!this.draftSavedHint) {
      return '';
    }
    if (this.draftMode === 'memory') {
      return $r('app.string.editor_draft_memory');
    }
    return $r('app.string.editor_draft_encrypted');
  }

  private editorBodyHeightVp(): number {
    if (this.fullScreen) {
      return Math.max(180, this.canvasHeightVp - 188);
    }
    return this.isLandscape ? Math.max(105, Math.round(this.canvasHeightVp * 0.36)) : 195;
  }

  build() {
    Column({ space: 8 }) {
      // Row 1: Locked send target header + fullscreen toggle + close
      Row({ space: 6 }) {
        Row({ space: 5 }) {
          Row()
            .width(7)
            .height(7)
            .borderRadius(4)
            .backgroundColor(this.targetChanged() ? '#F9E2AF' : '#A6E3A1')

          Text(`发送至：${this.lockedTargetLabel}`)
            .fontColor(this.targetChanged() ? '#F9E2AF' : '#E2E8F8')
            .fontSize(11)
            .fontFamily('monospace')
            .fontWeight(FontWeight.Medium)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
        }
        .layoutWeight(1)

        Button(this.fullScreen ? '🗗' : '⛶', { type: ButtonType.Normal, stateEffect: false })
          .width(26)
          .height(26)
          .padding(0)
          .fontSize(12)
          .fontColor('#BAC2DE')
          .backgroundColor('#242638')
          .border({ width: 1, color: '#34374E', radius: 7 })
          .onClick(() => {
            this.fullScreen = !this.fullScreen;
          })

        Button('✕', { type: ButtonType.Normal, stateEffect: false })
          .width(26)
          .height(26)
          .padding(0)
          .fontSize(12)
          .fontColor('#CDD6F4')
          .backgroundColor('#242638')
          .border({ width: 1, color: '#34374E', radius: 7 })
          .onClick(() => {
            this.onDraftChange(this.text);
            this.onClose();
          })
      }
      .width('100%')

      // Target mismatch guard banner (T05)
      if (this.targetChanged() || this.targetWarning.length > 0) {
        Row({ space: 6 }) {
          Text(
            this.targetWarning.length > 0
              ? this.targetWarning
              : `⚠ 焦点已切至 ${this.currentTargetLabel}`
          )
            .fontColor('#F9E2AF')
            .fontSize(10)
            .layoutWeight(1)

          Button($r('app.string.editor_switch_target'), { type: ButtonType.Normal, stateEffect: false })
            .height(22)
            .padding({ left: 8, right: 8 })
            .fontSize(10)
            .fontColor('#11111B')
            .backgroundColor('#F9E2AF')
            .borderRadius(6)
            .onClick(() => {
              this.targetWarning = '';
              this.onRelockToCurrent();
            })
        }
        .width('100%')
        .padding({ left: 8, right: 8, top: 5, bottom: 5 })
        .backgroundColor('#2B251B')
        .border({ width: 1, color: '#F9E2AF', radius: 8 })
      }

      // Row 2: 3 Input Modes (Command / Prompt / Raw Text)
      Row({ space: 2 }) {
        ForEach(['command', 'prompt', 'raw'] as EditorInputMode[], (m: EditorInputMode) => {
          Button(
            m === 'command' ? $r('app.string.editor_mode_cmd') :
            (m === 'prompt' ? $r('app.string.editor_mode_prompt') : $r('app.string.editor_mode_raw')),
            { type: ButtonType.Normal, stateEffect: false }
          )
            .layoutWeight(1)
            .height(25)
            .padding(0)
            .fontSize(10)
            .fontWeight(this.editorMode === m ? FontWeight.Medium : FontWeight.Normal)
            .fontColor(this.editorMode === m ? '#E2E8F8' : '#7F849C')
            .backgroundColor(this.editorMode === m ? '#2A2D42' : Color.Transparent)
            .borderRadius(6)
            .onClick(() => {
              this.editorMode = m;
            })
        })
      }
      .width('100%')
      .padding(2)
      .backgroundColor('#11121B')
      .border({ width: 1, color: '#26283A', radius: 8 })

      // Native TextArea (supports Chinese IME, voice-to-text, multi-line cursor, 5000+ chars)
      TextArea({
        placeholder: this.editorMode === 'prompt'
          ? '输入多行 AI 提示词（支持中文、语音输入、草稿自动加密保存）...'
          : (this.editorMode === 'command'
              ? '编辑复杂 Shell 命令（发送前绝不误触回车）...'
              : '输入原始文本（保留原格式）...'),
        text: this.text
      })
        .width('100%')
        .height(this.editorBodyHeightVp())
        .fontSize(12)
        .fontFamily('monospace')
        .fontColor('#E2E8F8')
        .placeholderColor('#6C7086')
        .backgroundColor('#11111B')
        .border({ width: 1, color: '#313244', radius: 9 })
        .onChange((val: string) => {
          this.applyTextChange(val);
        })

      // Live stats + encrypted draft badge
      Row() {
        Text(`${this.text.length} 字 · ${InputRouter.countLines(this.text)} 行`)
          .fontColor('#9399B2')
          .fontSize(10)
          .fontFamily('monospace')
          .layoutWeight(1)

        Text(this.draftStatusLabel())
          .fontColor(this.draftMode === 'off' ? '#6C7086' : '#94E2D5')
          .fontSize(10)
      }
      .width('100%')
      .padding({ left: 2, right: 2 })

      // Bottom action bar: Undo / Redo / Clear / Paste / Fill-Only / Send+Enter
      Row({ space: 5 }) {
        Button($r('app.string.editor_undo'), { type: ButtonType.Normal, stateEffect: false })
          .height(30)
          .padding({ left: 8, right: 8 })
          .fontSize(10)
          .fontColor(this.undoStack.length > 0 ? '#CDD6F4' : '#585B70')
          .backgroundColor('#242638')
          .borderRadius(7)
          .onClick(() => this.performUndo())

        Button($r('app.string.editor_redo'), { type: ButtonType.Normal, stateEffect: false })
          .height(30)
          .padding({ left: 8, right: 8 })
          .fontSize(10)
          .fontColor(this.redoStack.length > 0 ? '#CDD6F4' : '#585B70')
          .backgroundColor('#242638')
          .borderRadius(7)
          .onClick(() => this.performRedo())

        Button(
          this.confirmClearArmed ? $r('app.string.editor_clear_confirm') : $r('app.string.editor_clear'),
          { type: ButtonType.Normal, stateEffect: false }
        )
          .height(30)
          .padding({ left: 8, right: 8 })
          .fontSize(10)
          .fontColor(this.confirmClearArmed ? '#11111B' : '#F38BA8')
          .backgroundColor(this.confirmClearArmed ? '#F38BA8' : '#242638')
          .borderRadius(7)
          .onClick(() => this.handleClearClick())

        PasteButton({ icon: PasteIconStyle.LINES, buttonType: ButtonType.Normal })
          .height(30)
          .padding({ left: 7, right: 7 })
          .backgroundColor('#242638')
          .iconColor('#F9E2AF')
          .iconSize(13)
          .borderRadius(7)
          .onClick((_ev: ClickEvent, res: PasteButtonOnClickResult) => {
            if (res === PasteButtonOnClickResult.SUCCESS) {
              this.pasteIntoEditor();
            }
          })

        Blank()

        Button($r('app.string.editor_fill_only'), { type: ButtonType.Normal, stateEffect: false })
          .height(30)
          .padding({ left: 9, right: 9 })
          .fontSize(11)
          .fontColor('#89B4FA')
          .backgroundColor('#1E263D')
          .border({ width: 1, color: '#3B4E75', radius: 7 })
          .onClick(() => this.triggerSend(false))

        Button($r('app.string.editor_send_enter'), { type: ButtonType.Normal, stateEffect: false })
          .height(30)
          .padding({ left: 10, right: 10 })
          .fontSize(11)
          .fontWeight(FontWeight.Medium)
          .fontColor('#11111B')
          .backgroundColor('#A6E3A1')
          .borderRadius(7)
          .onClick(() => this.triggerSend(true))
      }
      .width('100%')
    }
    .width(this.fullScreen ? '96%' : (this.isLandscape ? '86%' : '94%'))
    .constraintSize({ maxWidth: this.fullScreen ? 760 : 580 })
    .margin({ top: this.fullScreen ? 8 : (this.isLandscape ? 12 : 44) })
    .padding(12)
    .backgroundColor('#FA161724')
    .border({ width: 1.5, color: '#89B4FA', radius: 14 })
    .shadow({ radius: 28, color: '#BB000000', offsetX: 0, offsetY: 10 })
  }
}
