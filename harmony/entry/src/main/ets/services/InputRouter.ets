import ohmykitty from 'libohmykitty_ohos.so';

export type CtrlMode = 'off' | 'oneshot' | 'locked';
export type InputSourceKind = 'ime' | 'virtualKey' | 'control' | 'paste' | 'editor' | 'snippet' | 'vim';

export interface ModifierDispatchResult {
  nextCtrlMode: CtrlMode;
  nextAltActive: boolean;
}

/**
 * Unified terminal input routing layer (Sprint 0 + Sprint 1A).
 * All input sources (IME, virtual keys, paste, snippets, Vim bar, future CommandEditor)
 * flow through here so modifier states, Bracketed Paste, and Broadcast safety stay consistent.
 */
export class InputRouter {
  public static readonly LONG_PASTE_THRESHOLD: number = 160;
  public static readonly CTRL_DOUBLE_TAP_MS: number = 320;

  public static shouldPreviewPaste(text: string, broadcastActive: boolean): boolean {
    if (!text) {
      return false;
    }
    if (broadcastActive) {
      return true;
    }
    if (text.includes('\n') || text.includes('\r')) {
      return true;
    }
    return text.length > InputRouter.LONG_PASTE_THRESHOLD;
  }

  public static countLines(text: string): number {
    if (!text) {
      return 0;
    }
    return text.replace(/\r\n/g, '\n').replace(/\r/g, '\n').split('\n').length;
  }

  public static stripTrailingNewlines(text: string): string {
    return text.replace(/[\r\n]+$/g, '');
  }

  public static sendText(
    text: string,
    ctrlMode: CtrlMode,
    altActive: boolean,
    kittyKeyboard: boolean
  ): ModifierDispatchResult {
    if (!text) {
      return { nextCtrlMode: ctrlMode, nextAltActive: altActive };
    }
    let nextCtrl: CtrlMode = ctrlMode;
    let nextAlt: boolean = altActive;

    if (ctrlMode !== 'off' && text.length === 1) {
      const code = text.toLowerCase().charCodeAt(0);
      if (code >= 97 && code <= 122) {
        if (kittyKeyboard) {
          ohmykitty.sendInput(`\x1b[${code};5u`);
        } else {
          ohmykitty.sendRawBytes([code - 96]);
        }
        if (ctrlMode === 'oneshot') {
          nextCtrl = 'off';
        }
        return { nextCtrlMode: nextCtrl, nextAltActive: nextAlt };
      }
    }

    if (altActive) {
      if (kittyKeyboard && text.length === 1) {
        ohmykitty.sendInput(`\x1b[${text.charCodeAt(0)};3u`);
        nextAlt = false;
        return { nextCtrlMode: nextCtrl, nextAltActive: nextAlt };
      }
      ohmykitty.sendRawBytes([0x1b]);
      nextAlt = false;
    }

    ohmykitty.sendInput(text);
    if (ctrlMode === 'oneshot') {
      nextCtrl = 'off';
    }
    return { nextCtrlMode: nextCtrl, nextAltActive: nextAlt };
  }

  public static sendRawBytes(
    bytes: number[],
    ctrlMode: CtrlMode,
    altActive: boolean
  ): ModifierDispatchResult {
    let nextCtrl: CtrlMode = ctrlMode;
    let nextAlt: boolean = altActive;

    if (altActive && bytes.length > 0 && bytes[0] !== 0x1b) {
      ohmykitty.sendRawBytes([0x1b, ...bytes]);
      nextAlt = false;
    } else {
      ohmykitty.sendRawBytes(bytes);
    }

    if (ctrlMode === 'oneshot') {
      nextCtrl = 'off';
    }
    return { nextCtrlMode: nextCtrl, nextAltActive: nextAlt };
  }

  public static sendShortcut(text: string): void {
    if (text && text.length > 0) {
      ohmykitty.sendInput(text);
    }
  }

  public static sendPaste(text: string, stripTrailing: boolean, broadcastAll: boolean): void {
    const payload = stripTrailing ? InputRouter.stripTrailingNewlines(text) : text;
    if (!payload) {
      return;
    }
    ohmykitty.sendPaste(payload, broadcastAll);
  }

  public static sendEditorContent(
    tabId: number,
    paneIdx: number,
    text: string,
    appendEnter: boolean,
    useBracketed: boolean
  ): boolean {
    if (!text) {
      return false;
    }
    return ohmykitty.sendEditorPayload(tabId, paneIdx, text, appendEnter, useBracketed);
  }
}
