import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { KeyVault } from '../model/KeyVault';

export type DraftStorageMode = 'encrypted' | 'memory' | 'off';

const DRAFT_PREF_NAME = 'ohmykitty_drafts_v1';
const DRAFT_KEY_PREFIX = 'd_';

/**
 * Privacy-first per-pane & per-file draft manager (Sprint 1B, reusable in Sprint 2B SFTP).
 * - Never writes user draft contents to any log.
 * - Supports HUKS hardware AES-256-GCM encrypted persistence, memory-only mode, or off.
 */
export class DraftStore {
  private pref: preferences.Preferences;
  private memCache: Map<string, string> = new Map();
  private mode: DraftStorageMode;

  constructor(context: common.Context, initialMode: DraftStorageMode = 'encrypted') {
    this.pref = preferences.getPreferencesSync(context, { name: DRAFT_PREF_NAME });
    this.mode = initialMode;
  }

  public static paneKey(tabId: number, paneIdx: number): string {
    return `${DRAFT_KEY_PREFIX}pane_${tabId}_${paneIdx}`;
  }

  public static sftpKey(host: string, username: string, remotePath: string): string {
    const safe = `${host}_${username}_${remotePath}`.replace(/[^a-zA-Z0-9._-]/g, '_');
    return `${DRAFT_KEY_PREFIX}sftp_${safe.slice(0, 96)}`;
  }

  public getMode(): DraftStorageMode {
    return this.mode;
  }

  public setMode(nextMode: DraftStorageMode): void {
    this.mode = nextMode;
    if (nextMode === 'off') {
      this.memCache.clear();
      this.clearDiskDrafts();
    } else if (nextMode === 'memory') {
      this.clearDiskDrafts();
    }
  }

  public getMemoryDraft(key: string): string {
    if (this.mode === 'off') {
      return '';
    }
    return this.memCache.get(key) ?? '';
  }

  public async loadDraft(key: string): Promise<string> {
    if (this.mode === 'off') {
      return '';
    }
    const cached = this.memCache.get(key);
    if (cached !== undefined && cached.length > 0) {
      return cached;
    }
    if (this.mode !== 'encrypted') {
      return '';
    }
    try {
      const cipher = this.pref.getSync(key, '') as string;
      if (!cipher) {
        return '';
      }
      const plain = await KeyVault.decryptSecret(cipher);
      if (plain.length > 0) {
        this.memCache.set(key, plain);
      }
      return plain;
    } catch (_) {
      return '';
    }
  }

  public async saveDraft(key: string, content: string): Promise<void> {
    if (this.mode === 'off') {
      return;
    }
    if (!content) {
      this.memCache.delete(key);
      if (this.mode === 'encrypted') {
        try {
          this.pref.deleteSync(key);
          this.pref.flush();
        } catch (_) {
          // ignore
        }
      }
      return;
    }
    this.memCache.set(key, content);
    if (this.mode === 'encrypted') {
      try {
        const cipher = await KeyVault.encryptSecret(content);
        this.pref.putSync(key, cipher);
        this.pref.flush();
      } catch (_) {
        // Keep in-memory draft even if HUKS is temporarily unavailable
      }
    }
  }

  public clearDraft(key: string): void {
    this.memCache.delete(key);
    try {
      this.pref.deleteSync(key);
      this.pref.flush();
    } catch (_) {
      // ignore
    }
  }

  private clearDiskDrafts(): void {
    try {
      this.pref.clearSync();
      this.pref.flush();
    } catch (_) {
      // ignore
    }
  }

  public clearAllDrafts(): void {
    this.memCache.clear();
    this.clearDiskDrafts();
  }
}
