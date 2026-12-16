import { NvimPresetId, LeaderKeyId } from '../model/HostStore';

export type KeyboardScene = 'shell' | 'code' | 'vim' | 'ai';

export interface VirtualKey {
  label: string;
  bytes?: number[];
  text?: string;
  modifier?: 'ctrl' | 'alt';
  repeatable?: boolean;
}

/**
 * Sprint 4C: 4 Scene-Aware Virtual Keyboard Presets + Multi-Neovim Distro & Custom Leader Support.
 *
 * - `shell`: classic Unix shell navigation & pipe symbols
 * - `code`:  brackets, quotes, operators `{ } [ ] ( ) = ; : < > " ' \``
 * - `vim`:   dynamically builds key sequences for LazyVim / Nvim Default / Vim / AstroNvim / NvChad + custom Leader
 * - `ai`:    Claude Code / Codex / Gemini CLI optimized (Shift+Enter newline, @file, /cmd, #note, !shell, ^R, y/n)
 */
export class KeyboardPresets {
  public static nextScene(cur: KeyboardScene): KeyboardScene {
    if (cur === 'shell') return 'code';
    if (cur === 'code') return 'vim';
    if (cur === 'vim') return 'ai';
    return 'shell';
  }

  public static sceneBadge(scene: KeyboardScene): string {
    if (scene === 'code') return 'CODE';
    if (scene === 'vim') return 'VIM';
    if (scene === 'ai') return 'AI';
    return 'SH';
  }

  public static sceneAccent(scene: KeyboardScene): string {
    if (scene === 'code') return '#A6E3A1';
    if (scene === 'vim') return '#CBA6F7';
    if (scene === 'ai') return '#FAB387';
    return '#89B4FA';
  }

  public static sceneTitle(scene: KeyboardScene, nvimPreset: NvimPresetId): string {
    if (scene === 'code') return '编程符号栏 · { } [ ] ( ) = ;';
    if (scene === 'vim') return `编辑器栏 · ${KeyboardPresets.nvimPresetLabel(nvimPreset)}`;
    if (scene === 'ai') return 'AI 编程栏 · Shift+Enter / @ / # !';
    return 'Shell 常用键栏';
  }

  public static nvimPresetLabel(preset: NvimPresetId): string {
    if (preset === 'lazyvim') return 'LazyVim';
    if (preset === 'nvim_default') return 'Nvim 默认';
    if (preset === 'vim') return '原生 Vim';
    if (preset === 'astronvim') return 'AstroNvim';
    return 'NvChad';
  }

  public static leaderLabel(leader: LeaderKeyId): string {
    if (leader === ' ') return 'Space';
    if (leader === ',') return ', (逗号)';
    return '\\ (反斜杠)';
  }

  public static keysForScene(
    scene: KeyboardScene,
    nvimPreset: NvimPresetId,
    leader: LeaderKeyId,
    kittyKeyboard: boolean
  ): VirtualKey[] {
    if (scene === 'code') {
      return [
        { label: 'ESC', bytes: [0x1b] },
        { label: 'TAB', bytes: [0x09] },
        { label: 'CTRL', modifier: 'ctrl' },
        { label: 'ALT', modifier: 'alt' },
        { label: '{', text: '{' },
        { label: '}', text: '}' },
        { label: '[', text: '[' },
        { label: ']', text: ']' },
        { label: '(', text: '(' },
        { label: ')', text: ')' },
        { label: '=', text: '=' },
        { label: ';', text: ';' },
        { label: ':', text: ':' },
        { label: '<', text: '<' },
        { label: '>', text: '>' },
        { label: '"', text: '"' },
        { label: "'", text: "'" },
        { label: '`', text: '`' },
        { label: '_', text: '_' },
        { label: '↑', bytes: [0x1b, 0x5b, 0x41], repeatable: true },
        { label: '↓', bytes: [0x1b, 0x5b, 0x42], repeatable: true },
        { label: '←', bytes: [0x1b, 0x5b, 0x44], repeatable: true },
        { label: '→', bytes: [0x1b, 0x5b, 0x43], repeatable: true },
        { label: 'BS', bytes: [0x7f], repeatable: true },
        { label: 'RET', bytes: [0x0d] },
      ];
    }

    if (scene === 'ai') {
      // Shift+Enter: Kitty CSI-u `\x1b[13;2u` if CSI-u active, else Alt+Enter `\x1b\r` (works in Claude/Codex/Gemini!)
      const shiftEnterSeq = kittyKeyboard ? '\x1b[13;2u' : '\x1b\r';
      return [
        { label: 'ESC', bytes: [0x1b] },
        { label: 'TAB', bytes: [0x09] },
        { label: 'S-RET', text: shiftEnterSeq },
        { label: '@', text: '@' },
        { label: '/', text: '/' },
        { label: '#', text: '#' },
        { label: '!', text: '!' },
        { label: 'y', text: 'y\r' },
        { label: 'n', text: 'n\r' },
        { label: '↑', bytes: [0x1b, 0x5b, 0x41], repeatable: true },
        { label: '↓', bytes: [0x1b, 0x5b, 0x42], repeatable: true },
        { label: '^C', bytes: [0x03] },
        { label: '^R', bytes: [0x12] },
        { label: '^L', bytes: [0x0c] },
        { label: 'CTRL', modifier: 'ctrl' },
        { label: 'BS', bytes: [0x7f], repeatable: true },
        { label: 'RET', bytes: [0x0d] },
      ];
    }

    if (scene === 'vim') {
      return KeyboardPresets.buildVimKeys(nvimPreset, leader);
    }

    // Default: Shell mode
    return [
      { label: 'ESC', bytes: [0x1b] },
      { label: 'TAB', bytes: [0x09] },
      { label: 'CTRL', modifier: 'ctrl' },
      { label: 'ALT', modifier: 'alt' },
      { label: '^C', bytes: [0x03] },
      { label: '^D', bytes: [0x04] },
      { label: '^L', bytes: [0x0c] },
      { label: '↑', bytes: [0x1b, 0x5b, 0x41], repeatable: true },
      { label: '↓', bytes: [0x1b, 0x5b, 0x42], repeatable: true },
      { label: '←', bytes: [0x1b, 0x5b, 0x44], repeatable: true },
      { label: '→', bytes: [0x1b, 0x5b, 0x43], repeatable: true },
      { label: '|', bytes: [0x7c] },
      { label: '/', bytes: [0x2f] },
      { label: '-', bytes: [0x2d] },
      { label: '~', bytes: [0x7e] },
      { label: '&', text: '&' },
      { label: '$', text: '$' },
      { label: '_', text: '_' },
      { label: '..', text: '..' },
      { label: 'BS', bytes: [0x7f], repeatable: true },
      { label: 'RET', bytes: [0x0d] },
    ];
  }

  private static buildVimKeys(preset: NvimPresetId, leader: LeaderKeyId): VirtualKey[] {
    const l = leader;
    if (preset === 'nvim_default' || preset === 'vim') {
      return [
        { label: 'ESC', bytes: [0x1b] },
        { label: ':w', text: '\x1b:w\r' },
        { label: ':q', text: '\x1b:q\r' },
        { label: ':wq', text: '\x1b:wq\r' },
        { label: '/', text: '\x1b/' },
        { label: 'n', text: 'n' },
        { label: 'N', text: 'N' },
        { label: 'u', text: '\x1bu' },
        { label: 'Redo', bytes: [0x12] },
        { label: 'dd', text: '\x1bdd' },
        { label: 'yy', text: '\x1byy' },
        { label: 'p', text: '\x1bp' },
        { label: 'gg', text: '\x1bgg' },
        { label: 'G', text: '\x1bG' },
        { label: 'i', text: 'i' },
        { label: 'v', text: 'v' },
        { label: ':', text: '\x1b:' },
        { label: 'RET', bytes: [0x0d] },
      ];
    }

    if (preset === 'astronvim') {
      return [
        { label: 'ESC', bytes: [0x1b] },
        { label: 'Tree', text: `\x1b${l}e` },
        { label: 'Find', text: `\x1b${l}ff` },
        { label: 'Grep', text: `\x1b${l}fw` },
        { label: 'BufX', text: `\x1b${l}c` },
        { label: 'Save', text: '\x1b:w\r' },
        { label: 'Quit', text: '\x1b:q\r' },
        { label: 'Undo', text: '\x1bu' },
        { label: 'Redo', bytes: [0x12] },
        { label: 'Win', bytes: [0x17, 0x77] },
        { label: 'Top', text: '\x1bgg' },
        { label: 'End', text: '\x1bG' },
        { label: 'RET', bytes: [0x0d] },
      ];
    }

    if (preset === 'nvchad') {
      return [
        { label: 'ESC', bytes: [0x1b] },
        { label: 'Tree', bytes: [0x0e] },
        { label: 'Find', text: `\x1b${l}ff` },
        { label: 'Grep', text: `\x1b${l}fw` },
        { label: 'BufX', text: `\x1b${l}x` },
        { label: 'Save', text: '\x1b:w\r' },
        { label: 'Quit', text: '\x1b:q\r' },
        { label: 'Undo', text: '\x1bu' },
        { label: 'Redo', bytes: [0x12] },
        { label: 'Win', bytes: [0x17, 0x77] },
        { label: 'Top', text: '\x1bgg' },
        { label: 'End', text: '\x1bG' },
        { label: 'RET', bytes: [0x0d] },
      ];
    }

    // LazyVim default
    return [
      { label: 'ESC', bytes: [0x1b] },
      { label: 'Tree', text: `\x1b${l}e` },
      { label: 'Find', text: `\x1b${l}ff` },
      { label: 'Grep', text: `\x1b${l}/` },
      { label: 'Save', text: '\x1b:w\r' },
      { label: 'Quit', text: '\x1b:q\r' },
      { label: 'SaveQ', text: '\x1b:wq\r' },
      { label: 'Undo', text: '\x1bu' },
      { label: 'Redo', bytes: [0x12] },
      { label: 'Win', bytes: [0x17, 0x77] },
      { label: 'BufX', text: `\x1b${l}bd` },
      { label: 'Top', text: '\x1bgg' },
      { label: 'End', text: '\x1bG' },
      { label: 'RET', bytes: [0x0d] },
    ];
  }
}
