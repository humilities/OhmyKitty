import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';

export type AuthType = 'password' | 'key';
export type ProtocolType = 'ssh' | 'mosh';
export type HostEnv = 'default' | 'dev' | 'test' | 'prod';
export type OrientationMode = 'system' | 'landscape' | 'portrait' | 'remember';
export type DraftPrivacyMode = 'encrypted' | 'memory' | 'off';
export type TmuxConnectMode = 'none' | 'auto' | 'ask';
export type AppLanguageMode = 'system' | 'zh-Hans' | 'zh-Hant' | 'en-Latn';
export type NvimPresetId = 'lazyvim' | 'nvim_default' | 'vim' | 'astronvim' | 'nvchad';
export type LeaderKeyId = ' ' | ',' | '\\';
export type AiNotifyFilterMode = 'all' | 'waiting_only' | 'completed_only';
export type HandednessMode = 'center' | 'left' | 'right';
export type LaunchPageMode = 'home' | 'last_workspace' | 'hosts' | 'ai' | 'terminal';

export interface HostProfile {
  id: string;
  name: string;
  host: string;
  port: number;
  username: string;
  authType: AuthType;
  protocol?: ProtocolType;
  env?: HostEnv;
  group?: string;
  pinned?: boolean;
  jumpHostId?: string;
  tmuxMode?: TmuxConnectMode;
  tmuxSession?: string;
  encryptedSecret: string;
}

export interface CommandSnippet {
  id: string;
  label: string;
  command: string;
}

export interface KnownHostEntry {
  hostKey: string;
  fingerprint: string;
}

const PREF_NAME = 'ohmykitty_hosts_v1';
const HOSTS_KEY = 'saved_hosts_json';
const THEME_KEY = 'active_theme_name';
const KNOWN_HOSTS_KEY = 'known_hosts_json';
const SNIPPETS_KEY = 'snippets_json';
const BIOMETRIC_KEY = 'biometric_lock_enabled';
const KITTY_CONF_KEY = 'custom_kitty_conf';
const ORIENTATION_MODE_KEY = 'orientation_mode';
const LAST_LANDSCAPE_KEY = 'last_landscape_state';
const DRAFT_PRIVACY_KEY = 'draft_privacy_mode';
const ONBOARDING_SEEN_KEY = 'onboarding_seen_v1_0';
const PRIVACY_ACCEPTED_KEY = 'privacy_consent_accepted_v1_0';
const TMUX_PROTECT_DESKTOP_KEY = 'tmux_protect_desktop_size';
const AI_NOTIFY_ENABLED_KEY = 'ai_notify_enabled';
const APP_LANGUAGE_KEY = 'app_language_mode';
const NVIM_PRESET_KEY = 'nvim_preset_id';
const NVIM_LEADER_KEY = 'nvim_leader_key';
const SAFE_PAD_TOP_KEY = 'safe_pad_top_px';
const SAFE_PAD_SIDE_KEY = 'safe_pad_side_px';
const LAUNCH_PAGE_KEY = 'launch_page_mode_v1';
const AI_NOTIFY_FILTER_KEY = 'ai_notify_filter_mode_v1';
const AI_NOTIFY_HIDE_BODY_KEY = 'ai_notify_hide_body_v1';
const AI_MUTED_HOSTS_KEY = 'ai_muted_hosts_json_v1';
const HANDEDNESS_KEY = 'dock_handedness_mode_v1';
const AUTO_SCENE_KEY = 'auto_keyboard_scene_v1';
const SFTP_BOOKMARKS_KEY = 'sftp_bookmarks_map_v1';

const DEFAULT_SNIPPETS: CommandSnippet[] = [
  { id: 's1', label: 'ls -la', command: 'ls -la\r' },
  { id: 's2', label: 'htop', command: 'htop\r' },
  { id: 's3', label: 'tmux a', command: 'tmux attach || tmux\r' },
  { id: 's4', label: 'docker ps', command: 'docker ps\r' },
  { id: 's5', label: 'git status', command: 'git status\r' },
  { id: 's6', label: 'df -h', command: 'df -h\r' },
  { id: 's7', label: '查容器日志', command: 'docker logs --tail {{lines=200}} {{container}}\r' },
  { id: 's8', label: '全文搜索代码', command: 'grep -rn "{{keyword}}" {{path=.}}\r' },
];

export class HostStore {
  private pref: preferences.Preferences;

  constructor(context: common.Context) {
    this.pref = preferences.getPreferencesSync(context, { name: PREF_NAME });
  }

  public list(): HostProfile[] {
    try {
      const raw = this.pref.getSync(HOSTS_KEY, '[]') as string;
      const parsed = JSON.parse(raw) as HostProfile[];
      return Array.isArray(parsed) ? parsed : [];
    } catch (_) {
      return [];
    }
  }

  public saveAll(hosts: HostProfile[]): void {
    this.pref.putSync(HOSTS_KEY, JSON.stringify(hosts));
    this.pref.flush();
  }

  public upsert(profile: HostProfile): HostProfile[] {
    const hosts = this.list();
    const idx = hosts.findIndex((h) => h.id === profile.id);
    if (idx >= 0) {
      hosts[idx] = profile;
    } else {
      hosts.unshift(profile);
    }
    this.saveAll(hosts);
    return hosts;
  }

  public remove(id: string): HostProfile[] {
    const hosts = this.list().filter((h) => h.id !== id);
    this.saveAll(hosts);
    return hosts;
  }

  public toggleHostPin(id: string): HostProfile[] {
    const hosts = this.list();
    for (let i = 0; i < hosts.length; i++) {
      if (hosts[i].id === id) {
        hosts[i].pinned = !hosts[i].pinned;
        break;
      }
    }
    this.saveAll(hosts);
    return hosts;
  }

  public upsertMany(profiles: HostProfile[]): HostProfile[] {
    let hosts = this.list();
    for (let i = profiles.length - 1; i >= 0; i--) {
      const p = profiles[i];
      const idx = hosts.findIndex((h) => h.id === p.id || (h.name === p.name && h.host === p.host));
      if (idx >= 0) {
        hosts[idx] = p;
      } else {
        hosts.unshift(p);
      }
    }
    this.saveAll(hosts);
    return hosts;
  }

  public getTheme(): string {
    try {
      return this.pref.getSync(THEME_KEY, 'catppuccin') as string;
    } catch (_) {
      return 'catppuccin';
    }
  }

  public setTheme(name: string): void {
    this.pref.putSync(THEME_KEY, name);
    this.pref.flush();
  }

  private loadKnownHostsMap(): Record<string, string> {
    try {
      const raw = this.pref.getSync(KNOWN_HOSTS_KEY, '{}') as string;
      return JSON.parse(raw) as Record<string, string>;
    } catch (_) {
      return {};
    }
  }

  public getKnownFingerprint(host: string, port: number): string {
    const map = this.loadKnownHostsMap();
    const key = `${host}:${port}`;
    return map[key] ?? '';
  }

  public saveKnownFingerprint(host: string, port: number, fingerprint: string): void {
    const map = this.loadKnownHostsMap();
    map[`${host}:${port}`] = fingerprint;
    this.pref.putSync(KNOWN_HOSTS_KEY, JSON.stringify(map));
    this.pref.flush();
  }

  public listKnownHosts(): KnownHostEntry[] {
    const map = this.loadKnownHostsMap();
    const out: KnownHostEntry[] = [];
    for (const key of Object.keys(map)) {
      out.push({ hostKey: key, fingerprint: map[key] });
    }
    return out;
  }

  public removeKnownHost(hostKey: string): KnownHostEntry[] {
    const map = this.loadKnownHostsMap();
    const next: Record<string, string> = {};
    for (const k of Object.keys(map)) {
      if (k !== hostKey) {
        next[k] = map[k];
      }
    }
    this.pref.putSync(KNOWN_HOSTS_KEY, JSON.stringify(next));
    this.pref.flush();
    return this.listKnownHosts();
  }

  public listSnippets(): CommandSnippet[] {
    try {
      const raw = this.pref.getSync(SNIPPETS_KEY, '') as string;
      if (!raw) {
        return DEFAULT_SNIPPETS.slice();
      }
      const parsed = JSON.parse(raw) as CommandSnippet[];
      return Array.isArray(parsed) && parsed.length > 0 ? parsed : DEFAULT_SNIPPETS.slice();
    } catch (_) {
      return DEFAULT_SNIPPETS.slice();
    }
  }

  public addSnippet(label: string, command: string): CommandSnippet[] {
    const list = this.listSnippets();
    list.unshift({
      id: `s_${Date.now()}`,
      label: label.trim() || command.trim(),
      command: command.endsWith('\r') ? command : `${command}\r`,
    });
    this.pref.putSync(SNIPPETS_KEY, JSON.stringify(list));
    this.pref.flush();
    return list;
  }

  public removeSnippet(id: string): CommandSnippet[] {
    const list = this.listSnippets().filter((s) => s.id !== id);
    this.pref.putSync(SNIPPETS_KEY, JSON.stringify(list));
    this.pref.flush();
    return list;
  }

  public getBiometricLock(): boolean {
    try {
      return this.pref.getSync(BIOMETRIC_KEY, false) as boolean;
    } catch (_) {
      return false;
    }
  }

  public setBiometricLock(enabled: boolean): void {
    this.pref.putSync(BIOMETRIC_KEY, enabled);
    this.pref.flush();
  }

  public getCustomKittyConf(): string {
    try {
      return this.pref.getSync(KITTY_CONF_KEY, '') as string;
    } catch (_) {
      return '';
    }
  }

  public setCustomKittyConf(conf: string): void {
    this.pref.putSync(KITTY_CONF_KEY, conf);
    this.pref.flush();
  }

  public getOrientationMode(): OrientationMode {
    try {
      const raw = this.pref.getSync(ORIENTATION_MODE_KEY, 'system') as string;
      if (raw === 'system' || raw === 'landscape' || raw === 'portrait' || raw === 'remember') {
        return raw;
      }
      return 'system';
    } catch (_) {
      return 'system';
    }
  }

  public setOrientationMode(mode: OrientationMode): void {
    try {
      this.pref.putSync(ORIENTATION_MODE_KEY, mode);
      this.pref.flush();
    } catch (_) {
      // ignore
    }
  }

  public getLastLandscape(): boolean {
    try {
      return this.pref.getSync(LAST_LANDSCAPE_KEY, true) as boolean;
    } catch (_) {
      return true;
    }
  }

  public setLastLandscape(isLandscape: boolean): void {
    try {
      this.pref.putSync(LAST_LANDSCAPE_KEY, isLandscape);
      this.pref.flush();
    } catch (_) {
      // ignore
    }
  }

  public getDraftPrivacyMode(): DraftPrivacyMode {
    try {
      const raw = this.pref.getSync(DRAFT_PRIVACY_KEY, 'encrypted') as string;
      if (raw === 'encrypted' || raw === 'memory' || raw === 'off') {
        return raw;
      }
      return 'encrypted';
    } catch (_) {
      return 'encrypted';
    }
  }

  public setDraftPrivacyMode(mode: DraftPrivacyMode): void {
    try {
      this.pref.putSync(DRAFT_PRIVACY_KEY, mode);
      this.pref.flush();
    } catch (_) {
      // ignore
    }
  }

  public hasSeenOnboarding(): boolean {
    try {
      return this.pref.getSync(ONBOARDING_SEEN_KEY, false) as boolean;
    } catch (_) {
      return false;
    }
  }

  public markOnboardingSeen(): void {
    try {
      this.pref.putSync(ONBOARDING_SEEN_KEY, true);
      this.pref.flush();
    } catch (_) {
      // ignore
    }
  }

  public hasAcceptedPrivacy(): boolean {
    try {
      return this.pref.getSync(PRIVACY_ACCEPTED_KEY, false) as boolean;
    } catch (_) {
      return false;
    }
  }

  public acceptPrivacyConsent(): void {
    try {
      this.pref.putSync(PRIVACY_ACCEPTED_KEY, true);
      this.pref.flush();
    } catch (_) {
      // ignore
    }
  }

  public getTmuxProtectDesktop(): boolean {
    try {
      return this.pref.getSync(TMUX_PROTECT_DESKTOP_KEY, true) as boolean;
    } catch (_) {
      return true;
    }
  }

  public setTmuxProtectDesktop(enabled: boolean): void {
    try {
      this.pref.putSync(TMUX_PROTECT_DESKTOP_KEY, enabled);
      this.pref.flush();
    } catch (_) {
      // ignore
    }
  }

  public getAiNotifyEnabled(): boolean {
    try {
      return this.pref.getSync(AI_NOTIFY_ENABLED_KEY, true) as boolean;
    } catch (_) {
      return true;
    }
  }

  public setAiNotifyEnabled(enabled: boolean): void {
    try {
      this.pref.putSync(AI_NOTIFY_ENABLED_KEY, enabled);
      this.pref.flush();
    } catch (_) {
      // ignore
    }
  }

  public getAppLanguage(): AppLanguageMode {
    try {
      const raw = this.pref.getSync(APP_LANGUAGE_KEY, 'system') as string;
      if (raw === 'system' || raw === 'zh-Hans' || raw === 'zh-Hant' || raw === 'en-Latn') {
        return raw;
      }
      return 'system';
    } catch (_) {
      return 'system';
    }
  }

  public setAppLanguage(lang: AppLanguageMode): void {
    try {
      this.pref.putSync(APP_LANGUAGE_KEY, lang);
      this.pref.flush();
    } catch (_) {
      // ignore
    }
  }

  public getNvimPreset(): NvimPresetId {
    try {
      const raw = this.pref.getSync(NVIM_PRESET_KEY, 'lazyvim') as string;
      if (
        raw === 'lazyvim' ||
        raw === 'nvim_default' ||
        raw === 'vim' ||
        raw === 'astronvim' ||
        raw === 'nvchad'
      ) {
        return raw;
      }
      return 'lazyvim';
    } catch (_) {
      return 'lazyvim';
    }
  }

  public setNvimPreset(preset: NvimPresetId): void {
    try {
      this.pref.putSync(NVIM_PRESET_KEY, preset);
      this.pref.flush();
    } catch (_) {
      // ignore
    }
  }

  public getNvimLeader(): LeaderKeyId {
    try {
      const raw = this.pref.getSync(NVIM_LEADER_KEY, ' ') as string;
      if (raw === ' ' || raw === ',' || raw === '\\') {
        return raw;
      }
      return ' ';
    } catch (_) {
      return ' ';
    }
  }

  public setNvimLeader(leader: LeaderKeyId): void {
    try {
      this.pref.putSync(NVIM_LEADER_KEY, leader);
      this.pref.flush();
    } catch (_) {
      // ignore
    }
  }

  public getSafePadTopPx(): number {
    try {
      const val = this.pref.getSync(SAFE_PAD_TOP_KEY, 0) as number;
      return Math.max(0, Math.min(240, Math.round(val)));
    } catch (_) {
      return 0;
    }
  }

  public getSafePadSidePx(): number {
    try {
      const val = this.pref.getSync(SAFE_PAD_SIDE_KEY, 0) as number;
      return Math.max(0, Math.min(240, Math.round(val)));
    } catch (_) {
      return 0;
    }
  }

  public setSafePadding(topPx: number, sidePx: number): void {
    try {
      this.pref.putSync(SAFE_PAD_TOP_KEY, Math.max(0, Math.min(240, Math.round(topPx))));
      this.pref.putSync(SAFE_PAD_SIDE_KEY, Math.max(0, Math.min(240, Math.round(sidePx))));
      this.pref.flush();
    } catch (_) {
      // ignore
    }
  }

  public getLaunchPage(): LaunchPageMode {
    try {
      const raw = this.pref.getSync(LAUNCH_PAGE_KEY, 'home') as string;
      if (
        raw === 'home' ||
        raw === 'last_workspace' ||
        raw === 'hosts' ||
        raw === 'ai' ||
        raw === 'terminal'
      ) {
        return raw;
      }
      return 'home';
    } catch (_) {
      return 'home';
    }
  }

  public setLaunchPage(mode: LaunchPageMode): void {
    try {
      this.pref.putSync(LAUNCH_PAGE_KEY, mode);
      this.pref.flush();
    } catch (_) {
      // ignore
    }
  }

  public getAiNotifyFilter(): AiNotifyFilterMode {
    try {
      const raw = this.pref.getSync(AI_NOTIFY_FILTER_KEY, 'all') as string;
      if (raw === 'all' || raw === 'waiting_only' || raw === 'completed_only') {
        return raw;
      }
      return 'all';
    } catch (_) {
      return 'all';
    }
  }

  public setAiNotifyFilter(mode: AiNotifyFilterMode): void {
    try {
      this.pref.putSync(AI_NOTIFY_FILTER_KEY, mode);
      this.pref.flush();
    } catch (_) {
      // ignore
    }
  }

  public getAiNotifyHideBody(): boolean {
    try {
      return this.pref.getSync(AI_NOTIFY_HIDE_BODY_KEY, false) as boolean;
    } catch (_) {
      return false;
    }
  }

  public setAiNotifyHideBody(hide: boolean): void {
    try {
      this.pref.putSync(AI_NOTIFY_HIDE_BODY_KEY, hide);
      this.pref.flush();
    } catch (_) {
      // ignore
    }
  }

  public getMutedAiHosts(): string[] {
    try {
      const raw = this.pref.getSync(AI_MUTED_HOSTS_KEY, '[]') as string;
      const arr = JSON.parse(raw) as string[];
      return Array.isArray(arr) ? arr : [];
    } catch (_) {
      return [];
    }
  }

  public toggleMuteAiHost(hostKey: string): string[] {
    const clean = hostKey.trim();
    if (!clean) {
      return this.getMutedAiHosts();
    }
    const cur = this.getMutedAiHosts();
    const next = cur.includes(clean)
      ? cur.filter((k: string) => k !== clean)
      : [...cur, clean];
    try {
      this.pref.putSync(AI_MUTED_HOSTS_KEY, JSON.stringify(next));
      this.pref.flush();
    } catch (_) {
      // ignore
    }
    return next;
  }

  public getHandednessMode(): HandednessMode {
    try {
      const raw = this.pref.getSync(HANDEDNESS_KEY, 'center') as string;
      if (raw === 'left' || raw === 'right' || raw === 'center') {
        return raw;
      }
      return 'center';
    } catch (_) {
      return 'center';
    }
  }

  public setHandednessMode(mode: HandednessMode): void {
    try {
      this.pref.putSync(HANDEDNESS_KEY, mode);
      this.pref.flush();
    } catch (_) {
      // ignore
    }
  }

  public getAutoSceneDetect(): boolean {
    try {
      return this.pref.getSync(AUTO_SCENE_KEY, true) as boolean;
    } catch (_) {
      return true;
    }
  }

  public setAutoSceneDetect(enabled: boolean): void {
    try {
      this.pref.putSync(AUTO_SCENE_KEY, enabled);
      this.pref.flush();
    } catch (_) {
      // ignore
    }
  }

  public listSftpBookmarks(hostId: string): string[] {
    const key = hostId.trim() || 'default';
    try {
      const raw = this.pref.getSync(SFTP_BOOKMARKS_KEY, '{}') as string;
      const map = JSON.parse(raw) as Record<string, string[]>;
      const arr = map[key];
      return Array.isArray(arr) ? arr : [];
    } catch (_) {
      return [];
    }
  }

  public toggleSftpBookmark(hostId: string, dirPath: string): string[] {
    const key = hostId.trim() || 'default';
    const clean = dirPath.trim();
    if (!clean || clean === '.') {
      return this.listSftpBookmarks(key);
    }
    try {
      const raw = this.pref.getSync(SFTP_BOOKMARKS_KEY, '{}') as string;
      const map = JSON.parse(raw) as Record<string, string[]>;
      const cur = Array.isArray(map[key]) ? map[key] : [];
      const next = cur.includes(clean)
        ? cur.filter((p: string) => p !== clean)
        : [clean, ...cur].slice(0, 12);
      map[key] = next;
      this.pref.putSync(SFTP_BOOKMARKS_KEY, JSON.stringify(map));
      this.pref.flush();
      return next;
    } catch (_) {
      return [];
    }
  }
}
