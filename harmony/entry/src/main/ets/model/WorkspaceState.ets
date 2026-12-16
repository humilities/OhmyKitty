import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { HostEnv, ProtocolType } from './HostStore';

export type SessionConnectionState =
  'local' | 'connecting' | 'connected' | 'reconnecting' | 'disconnected' | 'failed';

export type DisconnectReasonCode =
  '' | 'user' | 'network_lost' | 'timeout' | 'remote_closed' |
  'host_key_changed' | 'auth_failed' | 'mosh_unavailable' | 'background_drop';

export interface SavedTabSnapshot {
  label: string;
  hostId?: string;
  hostName?: string;
  protocol?: ProtocolType;
  env?: HostEnv;
  splitMode: 'none' | 'h' | 'v';
  splitRatio: number;
  lastActiveAt: number;
  wasRemote: boolean;
  // UX-1 extended per-tab workspace restoration fields (optional for backward compatibility)
  activePaneIdx?: number;
  sftpPath?: string;
  lastCwd?: string;
  tmuxSession?: string;
}

export interface SavedWorkspaceSnapshot {
  tabs: SavedTabSnapshot[];
  activeIndex: number;
  savedAt: number;
}

export interface TabRuntimeContext {
  sftpPath: string;
  lastCwd: string;
  tmuxSession: string;
  activePaneIdx: number;
}

export interface ClosedTabRecord {
  id: string;
  closedAt: number;
  snapshot: SavedTabSnapshot;
}

export function reasonTitle(code: DisconnectReasonCode): string {
  switch (code) {
    case 'user': return '已主动断开连接';
    case 'network_lost': return '网络连接已中断';
    case 'timeout': return '连接超时';
    case 'remote_closed': return '远端会话已主动关闭';
    case 'host_key_changed': return '主机指纹发生变化或被拒绝';
    case 'auth_failed': return '身份认证失败';
    case 'mosh_unavailable': return 'Mosh 服务不可用';
    case 'background_drop': return '应用切后台/息屏后连接中断';
    default: return '连接已中断';
  }
}

export function reasonAdvice(code: DisconnectReasonCode): string {
  switch (code) {
    case 'auth_failed': return '请核对用户名、密码或 HUKS 私钥，已停止自动重连';
    case 'host_key_changed': return '为防中间人攻击已中止连接，请核验服务器指纹';
    case 'mosh_unavailable': return '请确认服务器已安装 mosh-server 且开放 UDP 60000-61000，或改用 SSH';
    case 'remote_closed': return '远端 Shell 已退出（原画面已保留），可手动重连或返回本地';
    case 'background_drop': return '系统在息屏期间回收了连接，原终端画面已保留';
    case 'timeout': return '目标主机响应超时，请检查网络或防火墙状态';
    case 'network_lost': return '原终端画面已保留，等待网络恢复后可自动重连';
    default: return '原终端画面已保留，可选择立即重连或返回本地终端';
  }
}

export function canAutoReconnect(code: DisconnectReasonCode): boolean {
  return code === 'network_lost' || code === 'timeout' || code === 'background_drop';
}

export function formatRelativeTime(timestampMs: number): string {
  const diffSec = Math.max(0, Math.floor((Date.now() - timestampMs) / 1000));
  if (diffSec < 60) {
    return '刚刚';
  }
  const mins = Math.floor(diffSec / 60);
  if (mins < 60) {
    return `${mins} 分钟前`;
  }
  const hrs = Math.floor(mins / 60);
  if (hrs < 24) {
    return `${hrs} 小时前`;
  }
  const days = Math.floor(hrs / 24);
  return `${days} 天前`;
}

export function formatDuration(startedAtMs: number): string {
  if (startedAtMs <= 0) {
    return '-';
  }
  const totalSec = Math.max(0, Math.floor((Date.now() - startedAtMs) / 1000));
  const hrs = Math.floor(totalSec / 3600);
  const mins = Math.floor((totalSec % 3600) / 60);
  const secs = totalSec % 60;
  if (hrs > 0) {
    return `${hrs}小时${mins}分`;
  }
  if (mins > 0) {
    return `${mins}分${secs}秒`;
  }
  return `${secs}秒`;
}

const WORKSPACE_PREF = 'ohmykitty_workspace_v1';
const WORKSPACE_KEY = 'saved_workspace_json';

export class WorkspaceStore {
  private pref: preferences.Preferences;

  constructor(context: common.Context) {
    this.pref = preferences.getPreferencesSync(context, { name: WORKSPACE_PREF });
  }

  public save(snapshot: SavedWorkspaceSnapshot): void {
    try {
      this.pref.putSync(WORKSPACE_KEY, JSON.stringify(snapshot));
      this.pref.flush();
    } catch (_) {
      // ignore
    }
  }

  public load(): SavedWorkspaceSnapshot | null {
    try {
      const raw = this.pref.getSync(WORKSPACE_KEY, '') as string;
      if (!raw) {
        return null;
      }
      const parsed = JSON.parse(raw) as SavedWorkspaceSnapshot;
      if (!parsed || !Array.isArray(parsed.tabs) || parsed.tabs.length === 0) {
        return null;
      }
      return parsed;
    } catch (_) {
      return null;
    }
  }

  public clear(): void {
    try {
      this.pref.deleteSync(WORKSPACE_KEY);
      this.pref.flush();
    } catch (_) {
      // ignore
    }
  }
}
