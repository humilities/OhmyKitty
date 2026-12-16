import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { KeyVault } from '../model/KeyVault';

export type DraftStorageMode = 'encrypted' | 'memory' | 'off';
export type DraftKind = 'prompt' | 'sftp';

export interface DraftMeta {
  key: string;
  kind: DraftKind;
  hostLabel: string;
  hostKey: string;
  targetLabel: string;
  updatedAt: number;
  charCount: number;
}

export interface DraftMetaInput {
  kind: DraftKind;
  hostLabel: string;
  hostKey: string;
  targetLabel: string;
}

const DRAFT_PREF_NAME = 'ohmykitty_drafts_v1';
const DRAFT_KEY_PREFIX = 'd_';
const DRAFT_META_INDEX_KEY = 'draft_meta_index_v2';

/**
 * Privacy-first per-pane & per-file draft manager (Sprint 1B + UX-1 collision-free upgrade).
 * - Never writes user draft contents to any log.
 * - Supports HUKS hardware AES-256-GCM encrypted persistence, memory-only mode, or off.
 * - Uses deterministic 64-bit FNV-1a hashing over full canonical (hostId, host:port, user, path)
 *   so same-host different-port, CJK paths, and deep paths NEVER collide and stay well within
 *   ArkData's 80-byte key length limit.
 */
export class DraftStore {
  private pref: preferences.Preferences;
  private memCache: Map<string, string> = new Map();
  private metaMap: Map<string, DraftMeta> = new Map();
  private mode: DraftStorageMode;

  constructor(context: common.Context, initialMode: DraftStorageMode = 'encrypted') {
    this.pref = preferences.getPreferencesSync(context, { name: DRAFT_PREF_NAME });
    this.mode = initialMode;
    this.loadMetaIndex();
  }

  private static normalizeRemotePath(raw: string): string {
    let p = raw.trim().replace(/\\/g, '/');
    while (p.includes('//')) {
      p = p.replace('//', '/');
    }
    if (p.length > 1 && p.endsWith('/')) {
      p = p.slice(0, -1);
    }
    return p || '/';
  }

  /**
   * Dual-seed 32-bit FNV-1a → 16-char hex digest (64 bits) for UTF-16 strings.
   * Zero external crypto dependency, synchronous, and handles arbitrary CJK/Unicode cleanly.
   */
  private static hash64Hex(input: string): string {
    let h1: number = 0x811c9dc5;
    let h2: number = 0x050c5d1f;
    for (let i = 0; i < input.length; i++) {
      const c = input.charCodeAt(i);
      h1 ^= (c & 0xff);
      h1 = Math.imul(h1, 0x01000193) >>> 0;
      h1 ^= ((c >>> 8) & 0xff);
      h1 = Math.imul(h1, 0x01000193) >>> 0;

      h2 ^= ((c >>> 8) & 0xff) ^ (i & 0xff);
      h2 = Math.imul(h2, 0x01000193) >>> 0;
      h2 ^= (c & 0xff);
      h2 = Math.imul(h2, 0x01000193) >>> 0;
    }
    const p1 = (h1 >>> 0).toString(16).padStart(8, '0');
    const p2 = (h2 >>> 0).toString(16).padStart(8, '0');
    return `${p1}${p2}`;
  }

  public static paneKey(tabId: number, paneIdx: number): string {
    return `${DRAFT_KEY_PREFIX}pane_${tabId}_${paneIdx}`;
  }

  public static sftpKey(
    host: string,
    username: string,
    remotePath: string,
    port: number = 22,
    hostId: string = ''
  ): string {
    const normPath = DraftStore.normalizeRemotePath(remotePath);
    const canonical = `v2|${hostId}|${host.trim().toLowerCase()}:${port}|${username.trim()}|${normPath}`;
    const digest = DraftStore.hash64Hex(canonical);
    const safeHost = host.replace(/[^a-zA-Z0-9.-]/g, '_').slice(0, 18);
    return `${DRAFT_KEY_PREFIX}s2_${safeHost}_${port}_${digest}`;
  }

  private loadMetaIndex(): void {
    this.metaMap.clear();
    if (this.mode !== 'encrypted') {
      return;
    }
    try {
      const raw = this.pref.getSync(DRAFT_META_INDEX_KEY, '') as string;
      if (!raw) {
        return;
      }
      const arr = JSON.parse(raw) as DraftMeta[];
      if (Array.isArray(arr)) {
        for (let i = 0; i < arr.length; i++) {
          const item = arr[i];
          if (item && item.key) {
            this.metaMap.set(item.key, item);
          }
        }
      }
    } catch (_) {
      // ignore corrupted index
    }
  }

  private persistMetaIndex(): void {
    if (this.mode !== 'encrypted') {
      return;
    }
    try {
      const list = this.listDrafts();
      this.pref.putSync(DRAFT_META_INDEX_KEY, JSON.stringify(list));
      this.pref.flush();
    } catch (_) {
      // ignore
    }
  }

  public getMode(): DraftStorageMode {
    return this.mode;
  }

  public setMode(nextMode: DraftStorageMode): void {
    this.mode = nextMode;
    if (nextMode === 'off') {
      this.memCache.clear();
      this.metaMap.clear();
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

  public listDrafts(): DraftMeta[] {
    if (this.mode === 'off') {
      return [];
    }
    const items: DraftMeta[] = [];
    this.metaMap.forEach((v: DraftMeta) => {
      items.push(v);
    });
    items.sort((a: DraftMeta, b: DraftMeta) => b.updatedAt - a.updatedAt);
    return items;
  }

  public countDrafts(): number {
    if (this.mode === 'off') {
      return 0;
    }
    return this.metaMap.size;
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

  public async saveDraft(key: string, content: string, meta?: DraftMetaInput): Promise<void> {
    if (this.mode === 'off') {
      return;
    }
    if (!content) {
      this.clearDraft(key);
      return;
    }
    this.memCache.set(key, content);
    const prev = this.metaMap.get(key);
    const nextMeta: DraftMeta = {
      key: key,
      kind: meta ? meta.kind : (prev ? prev.kind : (key.includes('_s2_') || key.includes('_sftp_') ? 'sftp' : 'prompt')),
      hostLabel: meta ? meta.hostLabel : (prev ? prev.hostLabel : 'local'),
      hostKey: meta ? meta.hostKey : (prev ? prev.hostKey : 'local'),
      targetLabel: meta ? meta.targetLabel : (prev ? prev.targetLabel : key),
      updatedAt: Date.now(),
      charCount: content.length,
    };
    this.metaMap.set(key, nextMeta);

    if (this.mode === 'encrypted') {
      try {
        const cipher = await KeyVault.encryptSecret(content);
        this.pref.putSync(key, cipher);
        this.persistMetaIndex();
      } catch (_) {
        // Keep in-memory draft even if HUKS is temporarily unavailable
      }
    }
  }

  public clearDraft(key: string): void {
    this.memCache.delete(key);
    const hadMeta = this.metaMap.delete(key);
    try {
      this.pref.deleteSync(key);
      if (hadMeta) {
        this.persistMetaIndex();
      } else {
        this.pref.flush();
      }
    } catch (_) {
      // ignore
    }
  }

  public pruneStaleDrafts(maxAgeMs: number): number {
    const cutoff = Date.now() - maxAgeMs;
    const toRemove: string[] = [];
    this.metaMap.forEach((m: DraftMeta, k: string) => {
      if (m.updatedAt < cutoff) {
        toRemove.push(k);
      }
    });
    for (let i = 0; i < toRemove.length; i++) {
      this.memCache.delete(toRemove[i]);
      this.metaMap.delete(toRemove[i]);
      try {
        this.pref.deleteSync(toRemove[i]);
      } catch (_) {
        // ignore
      }
    }
    if (toRemove.length > 0) {
      this.persistMetaIndex();
    }
    return toRemove.length;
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
    this.metaMap.clear();
    this.clearDiskDrafts();
  }
}
