import { common, Want, wantAgent } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { backgroundTaskManager } from '@kit.BackgroundTasksKit';
import { pasteboard } from '@kit.BasicServicesKit';
import { fileUri } from '@kit.CoreFileKit';
import { filePreview } from '@kit.PreviewKit';
import ohmykitty from 'libohmykitty_ohos.so';
import { BiometricAuth } from '../model/BiometricAuth';
import {
  AuthType,
  CommandSnippet,
  HostEnv,
  HostProfile,
  HostStore,
  OrientationMode,
  ProtocolType
} from '../model/HostStore';
import { KeyVault } from '../model/KeyVault';
import { CtrlMode, InputRouter } from '../services/InputRouter';
import { DraftStorageMode, DraftStore } from '../services/DraftStore';
import { PastePreview } from '../components/input/PastePreview';
import { CommandEditor, EditorInputMode } from '../components/input/CommandEditor';
import { BroadcastBanner } from '../components/session/BroadcastBanner';
import { EnvironmentBadge } from '../components/session/EnvironmentBadge';
import { ConnectionBanner } from '../components/session/ConnectionBanner';
import { RecoverySheet } from '../components/session/RecoverySheet';
import { TerminalSearchBar } from '../components/terminal/TerminalSearchBar';
import { NewOutputBadge } from '../components/terminal/NewOutputBadge';
import {
  canAutoReconnect,
  DisconnectReasonCode,
  SavedTabSnapshot,
  SavedWorkspaceSnapshot,
  SessionConnectionState,
  WorkspaceStore
} from '../model/WorkspaceState';

interface VirtualKey {
  label: string;
  bytes?: number[];
  text?: string;
  modifier?: 'ctrl' | 'alt';
  repeatable?: boolean;
}

interface ThemePreset {
  id: string;
  label: string;
  swatch: string;
}

type SplitDirection = 'none' | 'h' | 'v';

interface TabItem {
  id: number;
  label: string;
  lastHost?: HostProfile;
  env?: HostEnv;
  splitMode?: SplitDirection;
  splitRatio?: number;
  connState?: SessionConnectionState;
  reasonCode?: DisconnectReasonCode;
  reasonDetail?: string;
  connectedAtMs?: number;
  protocol?: ProtocolType;
}

interface HostBridgeEvent {
  type: string;
  text?: string;
  msg?: string;
  mode?: string;
  ratio?: number;
  active?: boolean;
  count?: number;
  skippedProd?: number;
  index?: number;
  lines?: number;
  tabId?: number;
  state?: string;
  reason?: string;
  detail?: string;
  protocol?: string;
  reconnected?: boolean;
}

interface GridSizeResponse {
  cols: number;
  rows: number;
}

interface SearchResultResponse {
  total: number;
  current: number;
  error?: string;
}

interface PaneSearchStateResponse {
  active: boolean;
  query: string;
  useRegex: boolean;
  caseSensitive: boolean;
  total: number;
  current: number;
  error?: string;
}

interface HostKeyChallengeInfo {
  host: string;
  port: number;
  keyType: string;
  fingerprint: string;
  changed: boolean;
}

interface SftpEntryInfo {
  name: string;
  isDir: boolean;
  size: number;
}

interface SftpListResponse {
  ok: boolean;
  path?: string;
  entries?: SftpEntryInfo[];
  error?: string;
}

interface SftpReadResponse {
  ok: boolean;
  content?: string;
  error?: string;
}

interface SftpTransferResponse {
  ok: boolean;
  bytes?: number;
  error?: string;
}

type SftpDocKind = 'text' | 'markdown' | 'latex';

interface RichDocBlock {
  kind: 'h1' | 'h2' | 'h3' | 'code' | 'math' | 'quote' | 'bullet' | 'meta' | 'para';
  text: string;
}

type DrawerTab = 'hosts' | 'sftp' | 'snippets' | 'forward' | 'style';

const IME_ANCHOR: string = 'ohmykittyanchor';

@Entry
@Component
struct Index {
  @State ctrlMode: CtrlMode = 'off';
  @State altActive: boolean = false;
  @State keyboardVisible: boolean = false;
  @StorageProp('keyboardHeightPx') @Watch('onKeyboardHeightChange') keyboardHeightPx: number = 0;
  @StorageProp('foregroundSeq') @Watch('onAppForeground') foregroundSeq: number = 0;
  @StorageProp('backgroundSeq') @Watch('onAppBackground') backgroundSeq: number = 0;

  @State showConnectBar: boolean = false;
  @State drawerTab: DrawerTab = 'hosts';
  @State showAddForm: boolean = false;
  @State savedHosts: HostProfile[] = [];
  @State snippets: CommandSnippet[] = [];
  @State statusNotice: string = '';

  // Host form state
  @State aliasName: string = '';
  @State host: string = '';
  @State port: string = '22';
  @State username: string = 'root';
  @State authType: AuthType = 'password';
  @State protocolType: ProtocolType = 'ssh';
  @State hostEnv: HostEnv = 'default';
  @State password: string = '';
  @State privateKeyPem: string = '';

  // Input Safety (Paste Preview), Broadcast & Orientation Preferences (Sprint 1A)
  @State pendingPasteText: string = '';
  @State broadcastActive: boolean = false;
  @State broadcastCount: number = 0;
  @State broadcastSkippedProd: number = 0;
  @State orientationMode: OrientationMode = 'system';

  // Local Multi-line Command & AI Prompt Editor + Encrypted Drafts (Sprint 1B)
  @State showCommandEditor: boolean = false;
  @State editorInitialText: string = '';
  @State editorLockedTabId: number = 1;
  @State editorLockedPaneIdx: number = 0;
  @State editorLockedLabel: string = 'local · Pane 1';
  @State activePaneIdx: number = 0;
  @State draftMode: DraftStorageMode = 'encrypted';

  // Full Scrollback Search & Unread New-Output Badge (Sprint 1C)
  @State searchBarVisible: boolean = false;
  @State searchQuery: string = '';
  @State searchUseRegex: boolean = false;
  @State searchCaseSensitive: boolean = false;
  @State searchTotal: number = 0;
  @State searchCurrent: number = 0;
  @State searchError: string = '';
  @State unreadOutputLines: number = 0;

  // 5-State Connection Lifecycle, Auto-Reconnect & Workspace Recovery (Sprint 2A)
  @State activeConnState: SessionConnectionState = 'local';
  @State activeReasonCode: DisconnectReasonCode = '';
  @State activeReasonDetail: string = '';
  @State activeConnectedAtMs: number = 0;
  @State activeProtocol: ProtocolType = 'ssh';
  @State activeGridCols: number = 80;
  @State activeGridRows: number = 24;
  @State reconnAttempt: number = 0;
  @State reconnCountdownSec: number = 0;
  @State showRecoverySheet: boolean = false;
  @State recoveryTabs: SavedTabSnapshot[] = [];
  @State recoverySavedAt: number = 0;

  // Selection, Split Pane & Toast feedback state
  @State toastText: string = '';
  @State splitMode: SplitDirection = 'none';
  @State splitRatio: number = 0.5;
  @State isDraggingSplit: boolean = false;
  @State canvasWidthVp: number = 780;
  @State canvasHeightVp: number = 360;
  @State isLandscape: boolean = true;

  // SFTP browser state
  @State sftpPath: string = '.';
  @State sftpEntries: SftpEntryInfo[] = [];
  @State sftpBusy: boolean = false;
  @State sftpPreviewPath: string = '';
  @State sftpPreviewContent: string = '';
  @State sftpPreviewKind: SftpDocKind = 'text';
  @State sftpPreviewEditMode: boolean = false;
  @State sftpDocBlocks: RichDocBlock[] = [];

  // Snippet form state
  @State newSnippetLabel: string = '';
  @State newSnippetCmd: string = '';

  // Local Port Forward form state
  @State fwdLocalPort: string = '8080';
  @State fwdRemoteHost: string = '127.0.0.1';
  @State fwdRemotePort: string = '80';

  // Custom kitty.conf importer modal state
  @State showKittyConfModal: boolean = false;
  @State customKittyConf: string = '';

  // Biometric unlock gate for HUKS vault
  @State biometricLock: boolean = false;

  // TOFU host key verification modal state
  @State pendingChallenge: HostKeyChallengeInfo | null = null;

  @State tabs: TabItem[] = [{ id: 1, label: 'local' }];
  @State activeTabId: number = 1;
  @State activeTheme: string = 'catppuccin';
  @State kittyKeyboard: boolean = false;
  @State fontSizePx: number = 36;
  @State dockExpanded: boolean = true;
  @State vimBarActive: boolean = false;

  private readonly themes: ThemePreset[] = [
    { id: 'catppuccin', label: 'Mocha', swatch: '#CBA6F7' },
    { id: 'dracula', label: 'Dracula', swatch: '#FF79C6' },
    { id: 'tokyo-night', label: 'Tokyo', swatch: '#7AA2F7' },
    { id: 'nord', label: 'Nord', swatch: '#88C0D0' },
    { id: 'gruvbox', label: 'Gruvbox', swatch: '#FE8019' },
  ];

  private lastPanY: number = 0;
  private dragStartRatio: number = 0.5;
  private flingTimer: number = -1;
  private flingAccumVp: number = 0;
  private scrollAnchorXPx: number = 0;
  private scrollAnchorYPx: number = 0;
  private isSelecting: boolean = false;
  private toastTimer: number = -1;
  private hostStore?: HostStore;
  private draftStore?: DraftStore;
  private workspaceStore?: WorkspaceStore;
  private hostContext?: common.UIAbilityContext;
  private reconnTimer: number = -1;
  private userManualDisconnect: boolean = false;
  private tofuPollTimer: number = -1;
  private continuousKeepAliveActive: boolean = false;
  private establishedRemoteTabs: Set<number> = new Set();
  private pendingWakeReconnect: boolean = false;
  private wakeReconnectTimer: number = -1;
  private lastCtrlTapMs: number = 0;
  private repeatDelayTimer: number = -1;
  private repeatIntervalTimer: number = -1;
  private didRepeatKey: boolean = false;

  private readonly keys: VirtualKey[] = [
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
    { label: 'BS', bytes: [0x7f], repeatable: true },
    { label: 'RET', bytes: [0x0d] },
  ];

  // Dedicated Neovim / LazyVim quick action strip (toggle via VIM button on dock)
  private readonly vimKeys: VirtualKey[] = [
    { label: 'ESC', bytes: [0x1b] },
    { label: 'Tree', text: '\x1b e' },
    { label: 'Find', text: '\x1b ff' },
    { label: 'Grep', text: '\x1b /' },
    { label: 'Save', text: '\x1b:w\r' },
    { label: 'Quit', text: '\x1b:q\r' },
    { label: 'SaveQ', text: '\x1b:wq\r' },
    { label: 'Undo', text: '\x1bu' },
    { label: 'Redo', bytes: [0x12] },
    { label: 'Win', bytes: [0x17, 0x77] },
    { label: 'BufX', text: '\x1b bd' },
    { label: 'Top', text: '\x1bgg' },
    { label: 'End', text: '\x1bG' },
    { label: 'RET', bytes: [0x0d] },
  ];

  aboutToAppear(): void {
    try {
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
      if (ctx) {
        this.hostContext = ctx;
        this.hostStore = new HostStore(ctx);
        this.savedHosts = this.hostStore.list();
        this.snippets = this.hostStore.listSnippets();
        this.activeTheme = this.hostStore.getTheme();
        this.biometricLock = this.hostStore.getBiometricLock();
        this.customKittyConf = this.hostStore.getCustomKittyConf();
        this.orientationMode = this.hostStore.getOrientationMode();
        this.draftMode = this.hostStore.getDraftPrivacyMode();
        this.draftStore = new DraftStore(ctx, this.draftMode);
        this.workspaceStore = new WorkspaceStore(ctx);
        const savedWs = this.workspaceStore.load();
        if (savedWs && savedWs.tabs.length > 0) {
          const ageMs = Date.now() - savedWs.savedAt;
          const hasInteresting = savedWs.tabs.some((t) => t.wasRemote || t.splitMode !== 'none') || savedWs.tabs.length > 1;
          if (hasInteresting && ageMs < 7 * 24 * 3600 * 1000) {
            this.recoveryTabs = savedWs.tabs;
            this.recoverySavedAt = savedWs.savedAt;
            this.showRecoverySheet = true;
          }
        }
        if (this.activeTheme === 'custom' && this.customKittyConf.length > 0) {
          ohmykitty.applyKittyConf(this.customKittyConf);
        } else {
          ohmykitty.setTheme(this.activeTheme);
        }
      }
    } catch (_) {
      this.savedHosts = [];
    }
    this.startTofuPoller();
  }

  aboutToDisappear(): void {
    if (this.tofuPollTimer >= 0) {
      clearInterval(this.tofuPollTimer);
      this.tofuPollTimer = -1;
    }
    if (this.toastTimer >= 0) {
      clearTimeout(this.toastTimer);
      this.toastTimer = -1;
    }
    if (this.wakeReconnectTimer >= 0) {
      clearTimeout(this.wakeReconnectTimer);
      this.wakeReconnectTimer = -1;
    }
    this.stopReconnectTimer();
    this.stopKeyRepeat();
    this.stopContinuousKeepAlive();
    this.stopScrollFling();
  }

  private stopReconnectTimer(): void {
    if (this.reconnTimer >= 0) {
      clearInterval(this.reconnTimer);
      this.reconnTimer = -1;
    }
    this.reconnCountdownSec = 0;
  }

  private persistWorkspace(): void {
    if (!this.workspaceStore) {
      return;
    }
    const now = Date.now();
    const snapshots: SavedTabSnapshot[] = this.tabs.map((t): SavedTabSnapshot => {
      const isRemote = t.lastHost !== undefined && t.connState !== 'local';
      return {
        label: t.label,
        hostId: t.lastHost?.id,
        hostName: t.lastHost?.name,
        protocol: t.protocol ?? t.lastHost?.protocol ?? 'ssh',
        env: t.env ?? t.lastHost?.env ?? 'default',
        splitMode: t.splitMode ?? 'none',
        splitRatio: t.splitRatio ?? 0.5,
        lastActiveAt: now,
        wasRemote: isRemote,
      };
    });
    const activeIdx = Math.max(0, this.tabs.findIndex((t) => t.id === this.activeTabId));
    const snap: SavedWorkspaceSnapshot = {
      tabs: snapshots,
      activeIndex: activeIdx,
      savedAt: now,
    };
    this.workspaceStore.save(snap);
  }

  private refreshActiveGridSize(): void {
    try {
      const raw = ohmykitty.getActiveGridSize();
      const parsed = JSON.parse(raw) as GridSizeResponse;
      if (parsed.cols > 0 && parsed.rows > 0) {
        this.activeGridCols = parsed.cols;
        this.activeGridRows = parsed.rows;
      }
    } catch (_) {
      // ignore
    }
  }

  private syncActiveTabConnectionUi(): void {
    const active = this.activeTab();
    this.activeConnState = active?.connState ?? 'local';
    this.activeReasonCode = active?.reasonCode ?? '';
    this.activeReasonDetail = active?.reasonDetail ?? '';
    this.activeConnectedAtMs = active?.connectedAtMs ?? 0;
    this.activeProtocol = active?.protocol ?? active?.lastHost?.protocol ?? 'ssh';
    this.refreshActiveGridSize();
  }

  private updateTabConnection(
    tabId: number,
    state: SessionConnectionState,
    reasonCode: DisconnectReasonCode,
    reasonDetail: string,
    protocol?: ProtocolType,
    connectedAtMs?: number
  ): void {
    this.tabs = this.tabs.map((t) => {
      if (t.id === tabId) {
        return {
          id: t.id,
          label: state === 'local' ? 'local' : t.label,
          lastHost: t.lastHost,
          env: state === 'local' ? 'default' : t.env,
          splitMode: t.splitMode,
          splitRatio: t.splitRatio,
          connState: state,
          reasonCode: reasonCode,
          reasonDetail: reasonDetail,
          connectedAtMs: connectedAtMs !== undefined ? connectedAtMs : t.connectedAtMs,
          protocol: protocol ?? t.protocol,
        };
      }
      return t;
    });
    if (tabId === this.activeTabId) {
      this.syncActiveTabConnectionUi();
    }
    this.persistWorkspace();
  }

  private scheduleAutoReconnect(tabId: number): void {
    const tab = this.tabs.find((t) => t.id === tabId);
    if (!tab || !tab.lastHost || this.userManualDisconnect) {
      return;
    }
    const delays = [3, 5, 8, 12, 15];
    if (this.reconnAttempt >= delays.length) {
      this.stopReconnectTimer();
      this.updateTabConnection(tabId, 'disconnected', tab.reasonCode ?? 'network_lost', tab.reasonDetail ?? '');
      return;
    }
    const waitSec = delays[this.reconnAttempt];
    this.reconnAttempt += 1;
    this.reconnCountdownSec = waitSec;
    this.updateTabConnection(tabId, 'reconnecting', tab.reasonCode ?? 'network_lost', tab.reasonDetail ?? '');

    if (this.reconnTimer >= 0) {
      clearInterval(this.reconnTimer);
    }
    this.reconnTimer = setInterval(() => {
      if (this.reconnCountdownSec > 1) {
        this.reconnCountdownSec -= 1;
        return;
      }
      this.stopReconnectTimer();
      const targetTab = this.tabs.find((t) => t.id === tabId);
      if (targetTab && targetTab.lastHost && targetTab.connState === 'reconnecting') {
        this.connectSavedHost(targetTab.lastHost);
      }
    }, 1000);
  }

  private triggerReconnectNow(): void {
    const active = this.activeTab();
    if (!active || !active.lastHost) {
      return;
    }
    this.stopReconnectTimer();
    this.userManualDisconnect = false;
    this.connectSavedHost(active.lastHost);
  }

  private cancelAutoReconnect(): void {
    this.stopReconnectTimer();
    const active = this.activeTab();
    if (active && active.connState === 'reconnecting') {
      this.updateTabConnection(active.id, 'disconnected', active.reasonCode ?? 'network_lost', active.reasonDetail ?? '');
    }
    this.showToast('已取消自动重连');
  }

  private returnActivePaneToLocal(): void {
    this.stopReconnectTimer();
    this.userManualDisconnect = true;
    this.reconnAttempt = 0;
    this.establishedRemoteTabs.delete(this.activeTabId);
    ohmykitty.returnToLocal();
    this.updateTabConnection(this.activeTabId, 'local', '', '');
    this.syncRemoteKeepAlive();
  }

  private restoreSingleSavedTab(saved: SavedTabSnapshot): void {
    this.showRecoverySheet = false;
    if (saved.splitMode !== 'none') {
      ohmykitty.splitPane(saved.splitMode === 'h');
      this.updateActiveTabSplit(saved.splitMode, saved.splitRatio);
      ohmykitty.setSplitRatio(saved.splitRatio);
      ohmykitty.refreshSplitPanes();
    }
    if (saved.wasRemote && saved.hostId) {
      const profile = this.savedHosts.find((h) => h.id === saved.hostId);
      if (profile) {
        this.connectSavedHost(profile);
        return;
      }
      this.showToast('原主机配置已删除，已恢复本地布局');
    }
  }

  private restoreAllSavedTabs(): void {
    const toRestore = this.recoveryTabs.slice();
    this.showRecoverySheet = false;
    if (toRestore.length === 0) {
      return;
    }
    // Restore first tab into current Tab #1, then create additional tabs if any
    for (let i = 0; i < toRestore.length; i++) {
      const st = toRestore[i];
      if (i > 0) {
        this.onCreateTab();
      }
      if (st.splitMode !== 'none') {
        ohmykitty.splitPane(st.splitMode === 'h');
        this.updateActiveTabSplit(st.splitMode, st.splitRatio);
        ohmykitty.setSplitRatio(st.splitRatio);
        ohmykitty.refreshSplitPanes();
      }
      if (st.wasRemote && st.hostId) {
        const profile = this.savedHosts.find((h) => h.id === st.hostId);
        if (profile) {
          this.updateActiveTab(profile.name, profile, profile.env ?? 'default');
          if (i === 0) {
            this.connectSavedHost(profile);
          }
        }
      }
    }
    this.showToast(`已恢复 ${toRestore.length} 个工作区标签`);
  }

  private stopKeyRepeat(): void {
    if (this.repeatDelayTimer >= 0) {
      clearTimeout(this.repeatDelayTimer);
      this.repeatDelayTimer = -1;
    }
    if (this.repeatIntervalTimer >= 0) {
      clearInterval(this.repeatIntervalTimer);
      this.repeatIntervalTimer = -1;
    }
  }

  private startKeyRepeat(bytes: number[]): void {
    this.stopKeyRepeat();
    this.didRepeatKey = false;
    this.repeatDelayTimer = setTimeout(() => {
      this.didRepeatKey = true;
      InputRouter.sendRawBytes(bytes, this.ctrlMode, this.altActive);
      this.repeatIntervalTimer = setInterval(() => {
        InputRouter.sendRawBytes(bytes, this.ctrlMode, this.altActive);
      }, 55);
    }, 380);
  }

  private clearTempModifiers(): void {
    this.ctrlMode = 'off';
    this.altActive = false;
    this.lastCtrlTapMs = 0;
  }

  private onAppBackground(): void {
    if (this.backgroundSeq <= 0) {
      return;
    }
    // Safety rules: immediately stop key auto-repeat, clear modifier locks, disable Broadcast
    this.stopKeyRepeat();
    this.clearTempModifiers();
    this.broadcastActive = false;
    this.broadcastCount = 0;
    this.broadcastSkippedProd = 0;
    this.persistWorkspace();
    ohmykitty.onAppBackground();
  }

  private async startContinuousKeepAlive(): Promise<void> {
    if (this.continuousKeepAliveActive || !this.hostContext) {
      return;
    }
    try {
      const info: wantAgent.WantAgentInfo = {
        wants: [
          {
            bundleName: this.hostContext.abilityInfo.bundleName,
            abilityName: this.hostContext.abilityInfo.name
          }
        ],
        actionType: wantAgent.OperationType.START_ABILITY,
        requestCode: 0,
        actionFlags: [wantAgent.WantAgentFlags.UPDATE_PRESENT_FLAG]
      };
      const agent = await wantAgent.getWantAgent(info);
      await backgroundTaskManager.startBackgroundRunning(
        this.hostContext,
        backgroundTaskManager.BackgroundMode.DATA_TRANSFER,
        agent
      );
      this.continuousKeepAliveActive = true;
    } catch (_) {
      // Device policy may restrict background task; graceful fallback to suspendDelay
    }
  }

  private stopContinuousKeepAlive(): void {
    if (!this.continuousKeepAliveActive || !this.hostContext) {
      return;
    }
    this.continuousKeepAliveActive = false;
    try {
      backgroundTaskManager.stopBackgroundRunning(this.hostContext).catch(() => {});
    } catch (_) {
      // ignore
    }
  }

  private syncRemoteKeepAlive(): void {
    const hasRemote = this.tabs.some((t) => t.label !== 'local' && !t.label.startsWith('tab#'));
    AppStorage.setOrCreate('remoteSessionActive', hasRemote);
    if (hasRemote) {
      this.startContinuousKeepAlive();
    } else {
      this.stopContinuousKeepAlive();
    }
  }

  private onAppForeground(): void {
    if (this.foregroundSeq <= 0) {
      return;
    }
    // Wake active Mosh UDP sockets & probe SSH TCP channels immediately
    ohmykitty.onAppForeground();
    this.pendingWakeReconnect = true;
    if (this.wakeReconnectTimer >= 0) {
      clearTimeout(this.wakeReconnectTimer);
    }
    this.wakeReconnectTimer = setTimeout(() => {
      this.pendingWakeReconnect = false;
      this.wakeReconnectTimer = -1;
    }, 4500);

    // If the active remote session already dropped while sleeping, reconnect cleanly
    const active = this.activeTab();
    if (
      active &&
      active.lastHost &&
      !this.userManualDisconnect &&
      (active.connState === 'disconnected' || active.connState === 'reconnecting')
    ) {
      this.stopReconnectTimer();
      this.pendingWakeReconnect = false;
      this.showToast(`正在恢复连接 ${active.lastHost.name}...`);
      this.connectSavedHost(active.lastHost);
    }
  }

  private scrollStepVp(): number {
    return Math.max(8, this.getUIContext().px2vp(this.fontSizePx * 1.25));
  }

  private stopScrollFling(): void {
    if (this.flingTimer >= 0) {
      clearInterval(this.flingTimer);
      this.flingTimer = -1;
    }
    this.flingAccumVp = 0;
  }

  private startScrollFling(velocityVpPerSec: number): void {
    this.stopScrollFling();
    let vel = velocityVpPerSec;
    if (Math.abs(vel) < 120) {
      return;
    }
    this.flingAccumVp = 0;
    const dtSec = 0.012;
    this.flingTimer = setInterval(() => {
      vel *= 0.90;
      if (Math.abs(vel) < 60) {
        this.stopScrollFling();
        return;
      }
      this.flingAccumVp += vel * dtSec;
      const step = this.scrollStepVp();
      if (Math.abs(this.flingAccumVp) >= step) {
        const lines = Math.trunc(this.flingAccumVp / step);
        ohmykitty.scrollLinesAt(this.scrollAnchorXPx, this.scrollAnchorYPx, lines);
        this.flingAccumVp -= lines * step;
      }
    }, 12);
  }

  private showToast(msg: string): void {
    this.toastText = msg;
    if (this.toastTimer >= 0) {
      clearTimeout(this.toastTimer);
    }
    this.toastTimer = setTimeout(() => {
      this.toastText = '';
      this.toastTimer = -1;
    }, 1800);
  }

  private async copyTextToClipboard(text: string, label: string): Promise<void> {
    if (!text) {
      return;
    }
    try {
      const pb = pasteboard.getSystemPasteboard();
      const data = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text);
      await pb.setData(data);
      this.showToast(label);
    } catch (_) {
      this.showToast('Copy failed');
    }
  }

  private openExternalUrl(url: string): void {
    if (!url || !this.hostContext) {
      return;
    }
    const want: Want = {
      action: 'ohos.want.action.viewData',
      entities: ['entity.system.browsable'],
      uri: url,
    };
    this.hostContext.startAbility(want).then(() => {
      this.showToast(`Opened URL`);
    }).catch(() => {
      this.copyTextToClipboard(url, 'URL copied to clipboard');
    });
  }

  private startTofuPoller(): void {
    if (this.tofuPollTimer >= 0) {
      return;
    }
    this.tofuPollTimer = setInterval(() => {
      // 1. Drain Kitty OSC 52 clipboard / OSC 99 notification / OMK split-sync events
      const evRaw = ohmykitty.pollHostEvents();
      if (evRaw && evRaw.length > 0) {
        try {
          const evs = JSON.parse(evRaw) as HostBridgeEvent[];
          for (const ev of evs) {
            if (ev.type === 'clipboard' && ev.text) {
              this.copyTextToClipboard(ev.text, `OSC 52 · Copied ${ev.text.length} chars`);
            } else if (ev.type === 'notify' && ev.msg) {
              this.showToast(ev.msg);
            } else if (ev.type === 'split') {
              const mode: SplitDirection =
                ev.mode === 'h' ? 'h' : (ev.mode === 'v' ? 'v' : 'none');
              const ratio = typeof ev.ratio === 'number' ? ev.ratio : 0.5;
              this.updateActiveTabSplit(mode, ratio);
            } else if (ev.type === 'unread' && typeof ev.lines === 'number') {
              this.unreadOutputLines = ev.lines;
            } else if (ev.type === 'pane' && typeof ev.index === 'number') {
              this.activePaneIdx = ev.index;
              this.syncActivePaneSearchState();
            } else if (ev.type === 'broadcast') {
              this.broadcastActive = ev.active === true;
              this.broadcastCount = typeof ev.count === 'number' ? ev.count : 0;
              this.broadcastSkippedProd = typeof ev.skippedProd === 'number' ? ev.skippedProd : 0;
              if (this.broadcastActive && this.broadcastSkippedProd > 0) {
                this.showToast(`已自动排除 ${this.broadcastSkippedProd} 个生产环境窗格`);
              }
            } else if (ev.type === 'conn_state' && typeof ev.tabId === 'number') {
              const tid = ev.tabId;
              const st = (ev.state ?? 'local') as SessionConnectionState;
              const reason = (ev.reason ?? '') as DisconnectReasonCode;
              const detail = ev.detail ?? '';
              const proto: ProtocolType = ev.protocol === 'mosh' ? 'mosh' : 'ssh';
              if (st === 'connecting') {
                this.updateTabConnection(tid, 'connecting', '', '', proto);
              } else if (st === 'connected') {
                this.stopReconnectTimer();
                this.reconnAttempt = 0;
                this.establishedRemoteTabs.add(tid);
                this.updateTabConnection(tid, 'connected', '', '', proto, Date.now());
                this.syncRemoteKeepAlive();
                if (ev.reconnected) {
                  this.showToast(proto === 'mosh' ? 'Mosh 已恢复会话' : 'SSH 已重连（新 Shell）');
                }
              } else if (st === 'disconnected') {
                this.updateTabConnection(tid, 'disconnected', reason, detail, proto);
                this.syncRemoteKeepAlive();
                if (!this.userManualDisconnect && (this.pendingWakeReconnect || canAutoReconnect(reason))) {
                  this.pendingWakeReconnect = false;
                  this.scheduleAutoReconnect(tid);
                }
              } else if (st === 'failed') {
                this.stopReconnectTimer();
                this.establishedRemoteTabs.delete(tid);
                this.updateTabConnection(tid, 'failed', reason, detail, proto);
                this.syncRemoteKeepAlive();
              } else if (st === 'local') {
                this.stopReconnectTimer();
                this.establishedRemoteTabs.delete(tid);
                this.updateTabConnection(tid, 'local', '', '', proto);
                this.syncRemoteKeepAlive();
              }
            } else if (ev.type === 'connected') {
              this.establishedRemoteTabs.add(this.activeTabId);
              this.syncRemoteKeepAlive();
            } else if (ev.type === 'disconnected') {
              this.updateTabConnection(this.activeTabId, 'disconnected', 'network_lost', '');
              this.syncRemoteKeepAlive();
            }
          }
        } catch (_) {
          // ignore
        }
      }

      // 2. Poll SSH TOFU host-key challenge
      if (this.pendingChallenge !== null) {
        return;
      }
      const raw = ohmykitty.pollHostKeyChallenge();
      if (raw && raw.length > 0) {
        try {
          this.pendingChallenge = JSON.parse(raw) as HostKeyChallengeInfo;
          this.hideKeyboard();
        } catch (_) {
          // ignore
        }
      }
    }, 250);
  }

  private respondTofu(trust: boolean): void {
    const ch = this.pendingChallenge;
    this.pendingChallenge = null;
    if (trust && ch && this.hostStore) {
      this.hostStore.saveKnownFingerprint(ch.host, ch.port, ch.fingerprint);
    }
    ohmykitty.respondHostKey(trust);
  }

  private activeTab(): TabItem | undefined {
    return this.tabs.find((t) => t.id === this.activeTabId);
  }

  private activeTabLabel(): string {
    const found = this.activeTab();
    return found ? found.label : 'local';
  }

  private formatPaneTarget(tabId: number, paneIdx: number): string {
    const found = this.tabs.find((t) => t.id === tabId);
    const label = found ? found.label : `tab#${tabId}`;
    return `${label} / Pane ${paneIdx + 1}`;
  }

  private async openCommandEditor(): Promise<void> {
    const tabId = this.activeTabId;
    const paneIdx = ohmykitty.activePaneIndex();
    this.activePaneIdx = paneIdx;
    this.editorLockedTabId = tabId;
    this.editorLockedPaneIdx = paneIdx;
    this.editorLockedLabel = this.formatPaneTarget(tabId, paneIdx);
    const key = DraftStore.paneKey(tabId, paneIdx);
    const saved = this.draftStore ? await this.draftStore.loadDraft(key) : '';
    this.editorInitialText = saved;
    this.showConnectBar = false;
    this.hideKeyboard();
    this.showCommandEditor = true;
  }

  private setDraftPrivacy(mode: DraftStorageMode): void {
    this.draftMode = mode;
    if (this.hostStore) {
      this.hostStore.setDraftPrivacyMode(mode);
    }
    if (this.draftStore) {
      this.draftStore.setMode(mode);
    }
    const labels: Record<DraftStorageMode, string> = {
      'encrypted': '草稿策略：HUKS 加密持久化',
      'memory': '草稿策略：仅保存在内存',
      'off': '草稿策略：已关闭自动保存'
    };
    this.showToast(labels[mode]);
  }

  private activeTabEnv(): HostEnv {
    const found = this.activeTab();
    return found?.env ?? 'default';
  }

  private envColor(env?: HostEnv): string {
    if (env === 'prod') return '#F38BA8';
    if (env === 'dev') return '#A6E3A1';
    if (env === 'test') return '#89B4FA';
    return '#7F849C';
  }

  private envTagText(env?: HostEnv): string {
    if (env === 'prod') return 'PROD';
    if (env === 'dev') return 'DEV';
    if (env === 'test') return 'TEST';
    return '';
  }

  private updateActiveTab(label: string, lastHost?: HostProfile, envOverride?: HostEnv): void {
    const nextEnv: HostEnv = envOverride ?? (label === 'local' ? 'default' : (lastHost?.env ?? this.activeTabEnv()));
    this.tabs = this.tabs.map((t) => {
      if (t.id === this.activeTabId) {
        return {
          id: t.id,
          label: label,
          lastHost: lastHost ?? t.lastHost,
          env: nextEnv,
          splitMode: t.splitMode,
          splitRatio: t.splitRatio,
          connState: t.connState,
          reasonCode: t.reasonCode,
          reasonDetail: t.reasonDetail,
          connectedAtMs: t.connectedAtMs,
          protocol: lastHost?.protocol ?? t.protocol,
        };
      }
      return t;
    });
    this.persistWorkspace();
  }

  private syncActiveTabSplit(): void {
    const active = this.activeTab();
    this.splitMode = active?.splitMode ?? 'none';
    this.splitRatio = active?.splitRatio ?? 0.5;
  }

  private updateActiveTabSplit(mode: SplitDirection, ratio: number): void {
    const clamped = Math.min(0.8, Math.max(0.2, ratio));
    this.splitMode = mode;
    this.splitRatio = clamped;
    this.tabs = this.tabs.map((t) => {
      if (t.id === this.activeTabId) {
        return {
          id: t.id,
          label: t.label,
          lastHost: t.lastHost,
          env: t.env,
          splitMode: mode,
          splitRatio: clamped,
          connState: t.connState,
          reasonCode: t.reasonCode,
          reasonDetail: t.reasonDetail,
          connectedAtMs: t.connectedAtMs,
          protocol: t.protocol,
        };
      }
      return t;
    });
    this.persistWorkspace();
  }

  // Zero-alloc live drag update: touches only scalar splitRatio + GPU scissor (120 FPS!)
  private previewSplitRatio(nextRatio: number): void {
    const clamped = Math.min(0.8, Math.max(0.2, Math.round(nextRatio * 1000) / 1000));
    if (clamped !== this.splitRatio) {
      this.splitRatio = clamped;
      ohmykitty.setSplitRatio(clamped);
    }
  }

  // Finalize split drag: persist onto tab state & trigger single clean PTY/prompt reflow
  private commitSplitRatio(): void {
    this.updateActiveTabSplit(this.splitMode, this.splitRatio);
    ohmykitty.refreshSplitPanes();
  }

  private applySplitRatio(nextRatio: number): void {
    const clamped = Math.min(0.8, Math.max(0.2, Math.round(nextRatio * 1000) / 1000));
    this.updateActiveTabSplit(this.splitMode, clamped);
    ohmykitty.setSplitRatio(clamped);
  }

  private syncActivePaneSearchState(): void {
    try {
      const raw = ohmykitty.getPaneSearchState();
      if (!raw) {
        return;
      }
      const st = JSON.parse(raw) as PaneSearchStateResponse;
      this.searchBarVisible = st.active;
      this.searchQuery = st.query ?? '';
      this.searchUseRegex = st.useRegex === true;
      this.searchCaseSensitive = st.caseSensitive === true;
      this.searchTotal = st.total ?? 0;
      this.searchCurrent = st.current ?? 0;
      this.searchError = st.error ?? '';
    } catch (_) {
      // ignore
    }
  }

  private runScrollbackSearch(query: string, useRegex: boolean, caseSensitive: boolean): void {
    this.searchQuery = query;
    this.searchUseRegex = useRegex;
    this.searchCaseSensitive = caseSensitive;
    try {
      const raw = ohmykitty.searchScrollback(query, useRegex, caseSensitive);
      const res = JSON.parse(raw) as SearchResultResponse;
      this.searchTotal = res.total ?? 0;
      this.searchCurrent = res.current ?? 0;
      this.searchError = res.error ?? '';
    } catch (_) {
      this.searchTotal = 0;
      this.searchCurrent = 0;
      this.searchError = '搜索异常';
    }
  }

  private stepScrollbackSearch(forward: boolean): void {
    try {
      const raw = ohmykitty.searchStep(forward);
      const res = JSON.parse(raw) as SearchResultResponse;
      this.searchTotal = res.total ?? 0;
      this.searchCurrent = res.current ?? 0;
    } catch (_) {
      // ignore
    }
  }

  private dismissSearchBar(): void {
    this.searchBarVisible = false;
    this.searchQuery = '';
    this.searchTotal = 0;
    this.searchCurrent = 0;
    this.searchError = '';
    ohmykitty.closeSearch();
  }

  private onCreateTab(): void {
    this.stopKeyRepeat();
    this.clearTempModifiers();
    const newId = ohmykitty.createTab();
    this.tabs = [...this.tabs, { id: newId, label: `tab#${newId}`, env: 'default', splitMode: 'none', splitRatio: 0.5 }];
    this.activeTabId = newId;
    this.syncActiveTabSplit();
    this.syncActiveTabConnectionUi();
    this.syncActivePaneSearchState();
    this.persistWorkspace();
  }

  private onSwitchTab(id: number): void {
    this.stopKeyRepeat();
    this.clearTempModifiers();
    this.activeTabId = id;
    ohmykitty.switchTab(id);
    this.syncActiveTabSplit();
    this.syncActiveTabConnectionUi();
    this.syncActivePaneSearchState();
  }

  private onCloseTab(id: number): void {
    if (this.tabs.length <= 1) {
      return;
    }
    ohmykitty.closeTab(id);
    const remaining = this.tabs.filter((t) => t.id !== id);
    this.tabs = remaining;
    if (this.activeTabId === id && remaining.length > 0) {
      this.activeTabId = remaining[remaining.length - 1].id;
    }
    this.syncActiveTabSplit();
    this.syncActiveTabConnectionUi();
    this.persistWorkspace();
  }

  private formatBytes(size: number): string {
    if (size < 1024) {
      return `${size}B`;
    }
    if (size < 1024 * 1024) {
      return `${(size / 1024).toFixed(1)}K`;
    }
    return `${(size / (1024 * 1024)).toFixed(1)}M`;
  }

  private joinRemotePath(base: string, name: string): string {
    if (base === '/' || base === '') {
      return `/${name}`;
    }
    return base.endsWith('/') ? `${base}${name}` : `${base}/${name}`;
  }

  private parentRemotePath(path: string): string {
    if (!path || path === '/' || path === '.') {
      return '/';
    }
    const clean = path.endsWith('/') ? path.slice(0, -1) : path;
    const idx = clean.lastIndexOf('/');
    if (idx <= 0) {
      return '/';
    }
    return clean.slice(0, idx);
  }

  private loadSftpDir(targetPath: string): void {
    this.sftpBusy = true;
    this.statusNotice = '';
    try {
      const raw = ohmykitty.sftpListDir(targetPath);
      const res = JSON.parse(raw) as SftpListResponse;
      if (res.ok) {
        this.sftpPath = res.path ?? targetPath;
        this.sftpEntries = res.entries ?? [];
      } else {
        this.statusNotice = res.error ?? 'SFTP error';
      }
    } catch (err) {
      this.statusNotice = `SFTP parse error: ${JSON.stringify(err)}`;
    }
    this.sftpBusy = false;
  }

  private fileExtension(name: string): string {
    const idx = name.lastIndexOf('.');
    if (idx < 0 || idx === name.length - 1) {
      return '';
    }
    return name.slice(idx + 1).toLowerCase();
  }

  private nativePreviewMimeType(ext: string): string {
    switch (ext) {
      case 'pdf': return 'application/pdf';
      case 'docx': return 'application/vnd.openxmlformats-officedocument.wordprocessingml.document';
      case 'doc': return 'application/msword';
      case 'xlsx': return 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
      case 'xls': return 'application/vnd.ms-excel';
      case 'pptx': return 'application/vnd.openxmlformats-officedocument.presentationml.presentation';
      case 'ppt': return 'application/vnd.ms-powerpoint';
      case 'csv': return 'text/csv';
      case 'ofd': return 'application/ofd';
      case 'png': return 'image/png';
      case 'jpg':
      case 'jpeg': return 'image/jpeg';
      case 'gif': return 'image/gif';
      case 'webp': return 'image/webp';
      case 'bmp': return 'image/bmp';
      case 'svg': return 'image/svg+xml';
      case 'mp4': return 'video/mp4';
      case 'mkv': return 'video/x-matroska';
      case 'mp3': return 'audio/mpeg';
      case 'wav': return 'audio/wav';
      case 'html':
      case 'htm': return 'text/html';
      default: return '';
    }
  }

  private sftpBadge(entry: SftpEntryInfo): string {
    if (entry.isDir) {
      return '[D]';
    }
    const ext = this.fileExtension(entry.name);
    if (ext === 'pdf') return 'PDF';
    if (ext === 'doc' || ext === 'docx') return 'DOC';
    if (ext === 'xls' || ext === 'xlsx' || ext === 'csv') return 'XLS';
    if (ext === 'ppt' || ext === 'pptx') return 'PPT';
    if (ext === 'md' || ext === 'markdown') return 'MD ';
    if (ext === 'tex' || ext === 'latex' || ext === 'bib') return 'TEX';
    if (ext === 'png' || ext === 'jpg' || ext === 'jpeg' || ext === 'gif' || ext === 'webp' || ext === 'svg') return 'IMG';
    if (ext === 'mp4' || ext === 'mkv' || ext === 'mp3' || ext === 'wav') return 'MED';
    return ' · ';
  }

  private sftpBadgeColor(entry: SftpEntryInfo): string {
    if (entry.isDir) {
      return '#89B4FA';
    }
    const ext = this.fileExtension(entry.name);
    if (ext === 'pdf') return '#F38BA8';
    if (ext === 'doc' || ext === 'docx') return '#89B4FA';
    if (ext === 'xls' || ext === 'xlsx' || ext === 'csv') return '#A6E3A1';
    if (ext === 'ppt' || ext === 'pptx') return '#F9E2AF';
    if (ext === 'md' || ext === 'markdown') return '#94E2D5';
    if (ext === 'tex' || ext === 'latex' || ext === 'bib') return '#CBA6F7';
    if (ext === 'png' || ext === 'jpg' || ext === 'jpeg' || ext === 'gif' || ext === 'webp' || ext === 'svg') return '#FAB387';
    return '#6C7086';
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
        if (trimmed.startsWith('```')) {
          flushPara();
          inCode = true;
          continue;
        }
        if (trimmed === '$$') {
          flushPara();
          inMath = true;
          continue;
        }
        if (trimmed.startsWith('$$') && trimmed.endsWith('$$') && trimmed.length > 4) {
          flushPara();
          blocks.push({ kind: 'math', text: trimmed.slice(2, -2).trim() });
          continue;
        }
        if (trimmed.length === 0) {
          flushPara();
          continue;
        }
        if (trimmed.startsWith('# ')) {
          flushPara();
          blocks.push({ kind: 'h1', text: trimmed.slice(2).trim() });
        } else if (trimmed.startsWith('## ')) {
          flushPara();
          blocks.push({ kind: 'h2', text: trimmed.slice(3).trim() });
        } else if (trimmed.startsWith('### ')) {
          flushPara();
          blocks.push({ kind: 'h3', text: trimmed.slice(4).trim() });
        } else if (trimmed.startsWith('> ')) {
          flushPara();
          blocks.push({ kind: 'quote', text: trimmed.slice(2).trim() });
        } else if (/^[-*+]\s+/.test(trimmed) || /^\d+\.\s+/.test(trimmed)) {
          flushPara();
          blocks.push({ kind: 'bullet', text: trimmed.replace(/^[-*+]\s+/, '• ') });
        } else {
          paraBuf.push(trimmed.replace(/\*\*([^*]+)\*\*/g, '$1').replace(/__([^_]+)__/g, '$1'));
        }
      }
      if (inCode && codeBuf.length > 0) {
        blocks.push({ kind: 'code', text: codeBuf.join('\n') });
      }
      if (inMath && mathBuf.length > 0) {
        blocks.push({ kind: 'math', text: mathBuf.join('\n') });
      }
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
          if (cleaned.length > 0) {
            blocks.push({ kind: 'para', text: cleaned });
          }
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
            if (before.length > 0) {
              mathBuf.push(before);
            }
            blocks.push({ kind: 'math', text: mathBuf.join('\n').trim() });
            mathBuf = [];
            inMath = false;
          } else {
            mathBuf.push(line);
          }
          continue;
        }
        if (trimmed.length === 0 || trimmed.startsWith('%')) {
          flushPara();
          continue;
        }
        if (trimmed.startsWith('\\begin{verbatim}') || trimmed.startsWith('\\begin{lstlisting}')) {
          flushPara();
          inCode = true;
          continue;
        }
        const envMatch = trimmed.match(/^\\begin\{(equation\*?|align\*?|gather\*?|math)\}/);
        if (envMatch) {
          flushPara();
          inMath = true;
          mathEnd = `\\end{${envMatch[1]}}`;
          continue;
        }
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
        if (titleMatch) {
          flushPara();
          blocks.push({ kind: 'h1', text: this.stripLatexInline(titleMatch[1]) });
          continue;
        }
        const authorMatch = trimmed.match(/^\\author\{(.+)\}/);
        if (authorMatch) {
          flushPara();
          blocks.push({ kind: 'meta', text: `Author: ${this.stripLatexInline(authorMatch[1])}` });
          continue;
        }
        const secMatch = trimmed.match(/^\\section\*?\{(.+)\}/);
        if (secMatch) {
          flushPara();
          blocks.push({ kind: 'h1', text: this.stripLatexInline(secMatch[1]) });
          continue;
        }
        const subMatch = trimmed.match(/^\\subsection\*?\{(.+)\}/);
        if (subMatch) {
          flushPara();
          blocks.push({ kind: 'h2', text: this.stripLatexInline(subMatch[1]) });
          continue;
        }
        const subsubMatch = trimmed.match(/^\\subsubsection\*?\{(.+)\}/);
        if (subsubMatch) {
          flushPara();
          blocks.push({ kind: 'h3', text: this.stripLatexInline(subsubMatch[1]) });
          continue;
        }
        if (trimmed.startsWith('\\item')) {
          flushPara();
          blocks.push({ kind: 'bullet', text: `• ${this.stripLatexInline(trimmed.slice(5))}` });
          continue;
        }
        if (/^\\(documentclass|usepackage|begin\{document\}|end\{document\}|maketitle|begin\{itemize\}|end\{itemize\}|begin\{enumerate\}|end\{enumerate\}|date|tableofcontents)/.test(trimmed)) {
          flushPara();
          continue;
        }
        paraBuf.push(trimmed);
      }
      if (inMath && mathBuf.length > 0) {
        blocks.push({ kind: 'math', text: mathBuf.join('\n') });
      }
      if (inCode && codeBuf.length > 0) {
        blocks.push({ kind: 'code', text: codeBuf.join('\n') });
      }
      flushPara();
      return blocks;
    }

    return [{ kind: 'code', text: src }];
  }

  private async openNativePreview(remotePath: string, fileName: string, mimeType: string): Promise<void> {
    if (!this.hostContext) {
      return;
    }
    this.sftpBusy = true;
    this.statusNotice = `Downloading ${fileName} for preview...`;
    const safeName = fileName.replace(/[^a-zA-Z0-9._-]/g, '_');
    const localDest = `${this.hostContext.cacheDir}/sftp_${safeName}`;
    try {
      const raw = ohmykitty.sftpDownloadFile(remotePath, localDest);
      const res = JSON.parse(raw) as SftpTransferResponse;
      if (!res.ok) {
        this.statusNotice = res.error ?? 'Download for preview failed';
        this.sftpBusy = false;
        return;
      }
      const uri = fileUri.getUriFromPath(localDest);
      this.statusNotice = '';
      this.sftpBusy = false;
      try {
        await filePreview.openPreview(this.hostContext, {
          title: fileName,
          uri: uri,
          mimeType: mimeType
        });
      } catch (_) {
        // Fallback to system document/app opener if PreviewKit rejects a specific MIME
        const want: Want = {
          action: 'ohos.want.action.viewData',
          uri: uri,
          type: mimeType
        };
        await this.hostContext.startAbility(want);
      }
    } catch (err) {
      this.statusNotice = `Preview failed: ${JSON.stringify(err)}`;
      this.sftpBusy = false;
    }
  }

  private openSftpEntry(entry: SftpEntryInfo): void {
    const full = this.joinRemotePath(this.sftpPath, entry.name);
    if (entry.isDir) {
      this.loadSftpDir(full);
      return;
    }
    const ext = this.fileExtension(entry.name);
    const nativeMime = this.nativePreviewMimeType(ext);
    if (nativeMime.length > 0) {
      this.openNativePreview(full, entry.name, nativeMime);
      return;
    }
    this.sftpBusy = true;
    try {
      const raw = ohmykitty.sftpReadFile(full);
      const res = JSON.parse(raw) as SftpReadResponse;
      if (res.ok) {
        const content = res.content ?? '';
        const kind: SftpDocKind =
          (ext === 'md' || ext === 'markdown') ? 'markdown' :
          (ext === 'tex' || ext === 'latex') ? 'latex' : 'text';
        this.sftpPreviewPath = full;
        this.sftpPreviewContent = content;
        this.sftpPreviewKind = kind;
        this.sftpPreviewEditMode = kind === 'text';
        this.sftpDocBlocks = kind === 'text' ? [] : this.parseRichDocBlocks(content, kind);
      } else {
        this.statusNotice = res.error ?? 'SFTP read failed';
      }
    } catch (_) {
      this.statusNotice = 'SFTP preview failed';
    }
    this.sftpBusy = false;
  }

  private downloadPreviewFile(): void {
    if (!this.sftpPreviewPath || !this.hostContext) {
      return;
    }
    const baseName = this.sftpPreviewPath.split('/').pop() ?? 'download.txt';
    const localDest = `${this.hostContext.filesDir}/${baseName}`;
    try {
      const raw = ohmykitty.sftpDownloadFile(this.sftpPreviewPath, localDest);
      const res = JSON.parse(raw) as SftpTransferResponse;
      if (res.ok) {
        this.statusNotice = `Saved ${baseName} (${res.bytes ?? 0}B) to sandbox`;
      } else {
        this.statusNotice = res.error ?? 'Download failed';
      }
    } catch (_) {
      this.statusNotice = 'Download failed';
    }
  }

  private savePreviewFileToServer(): void {
    if (!this.sftpPreviewPath) {
      return;
    }
    try {
      const raw = ohmykitty.sftpUploadText(this.sftpPreviewPath, this.sftpPreviewContent);
      const res = JSON.parse(raw) as SftpTransferResponse;
      if (res.ok) {
        this.statusNotice = `Uploaded ${res.bytes ?? 0}B to ${this.sftpPreviewPath}`;
      } else {
        this.statusNotice = res.error ?? 'Upload failed';
      }
    } catch (_) {
      this.statusNotice = 'Upload failed';
    }
  }

  private async pasteFromClipboard(): Promise<void> {
    try {
      const pb = pasteboard.getSystemPasteboard();
      const data = await pb.getData();
      const text = data.getPrimaryText();
      if (!text || text.length === 0) {
        this.showToast('剪贴板为空');
        return;
      }
      if (InputRouter.shouldPreviewPaste(text, this.broadcastActive)) {
        this.pendingPasteText = text;
        this.hideKeyboard();
      } else {
        InputRouter.sendPaste(text, true, false);
      }
    } catch (_) {
      this.statusNotice = 'Clipboard empty or unavailable';
    }
  }

  private async copyScreenToClipboard(): Promise<void> {
    try {
      const text = ohmykitty.copyVisibleText();
      if (text.length > 0) {
        const pb = pasteboard.getSystemPasteboard();
        const data = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text);
        await pb.setData(data);
        this.statusNotice = 'Copied terminal screen to clipboard';
      }
    } catch (_) {
      this.statusNotice = 'Copy failed';
    }
  }

  private usableHeightVp(): number {
    if (this.keyboardHeightPx > 0) {
      const kbVp = this.getUIContext().px2vp(this.keyboardHeightPx);
      return Math.max(160, this.canvasHeightVp - kbVp - 56);
    }
    return this.canvasHeightVp;
  }

  private onKeyboardHeightChange(): void {
    this.keyboardVisible = this.keyboardHeightPx > 0;
    const insetPx = this.keyboardHeightPx > 0
      ? Math.round(this.keyboardHeightPx + this.getUIContext().vp2px(56))
      : 0;
    ohmykitty.setBottomInset(insetPx);
  }

  private dockBottomMarginVp(): number {
    if (this.keyboardHeightPx > 0) {
      return Math.round(this.getUIContext().px2vp(this.keyboardHeightPx)) + 10;
    }
    return 24;
  }

  private hideKeyboard(): void {
    try {
      this.getUIContext().getFocusController().clearFocus();
    } catch (_) {
      // ignore
    }
    this.keyboardVisible = false;
  }

  private showKeyboard(): void {
    try {
      this.getUIContext().getFocusController().requestFocus('ohmykitty_ime');
      this.keyboardVisible = true;
    } catch (_) {
      // ignore
    }
  }

  private toggleKeyboard(): void {
    if (this.keyboardVisible) {
      this.hideKeyboard();
    } else {
      this.showKeyboard();
    }
  }

  private selectTheme(id: string): void {
    this.activeTheme = id;
    ohmykitty.setTheme(id);
    if (this.hostStore) {
      this.hostStore.setTheme(id);
    }
  }

  private applyCustomKittyConf(): void {
    const conf = this.customKittyConf.trim();
    if (!conf) {
      return;
    }
    this.activeTheme = 'custom';
    ohmykitty.applyKittyConf(conf);
    if (this.hostStore) {
      this.hostStore.setCustomKittyConf(conf);
      this.hostStore.setTheme('custom');
    }
    this.showKittyConfModal = false;
    this.statusNotice = 'Applied custom kitty.conf palette';
  }

  private dispatchCommittedText(text: string): void {
    const res = InputRouter.sendText(text, this.ctrlMode, this.altActive, this.kittyKeyboard);
    this.ctrlMode = res.nextCtrlMode;
    this.altActive = res.nextAltActive;
  }

  private handleCtrlTap(): void {
    const now = Date.now();
    if (this.ctrlMode === 'off') {
      this.ctrlMode = 'oneshot';
      this.lastCtrlTapMs = now;
    } else if (this.ctrlMode === 'oneshot') {
      if (now - this.lastCtrlTapMs <= InputRouter.CTRL_DOUBLE_TAP_MS) {
        this.ctrlMode = 'locked';
        this.showToast('CTRL 已锁定（再次点击取消）');
      } else {
        this.ctrlMode = 'off';
      }
      this.lastCtrlTapMs = 0;
    } else {
      this.ctrlMode = 'off';
      this.lastCtrlTapMs = 0;
    }
  }

  private ctrlButtonLabel(): string {
    if (this.ctrlMode === 'locked') {
      return 'CTRL 🔒';
    }
    if (this.ctrlMode === 'oneshot') {
      return 'CTRL ●';
    }
    return 'CTRL';
  }

  private onVirtualKeyClick(key: VirtualKey): void {
    if (key.repeatable && this.didRepeatKey) {
      this.didRepeatKey = false;
      return;
    }
    if (key.modifier === 'ctrl') {
      this.handleCtrlTap();
      return;
    }
    if (key.modifier === 'alt') {
      this.altActive = !this.altActive;
      return;
    }
    if (key.text) {
      InputRouter.sendShortcut(key.text);
      if (this.ctrlMode === 'oneshot') {
        this.ctrlMode = 'off';
      }
      this.altActive = false;
      return;
    }
    if (key.bytes) {
      const res = InputRouter.sendRawBytes(key.bytes, this.ctrlMode, this.altActive);
      this.ctrlMode = res.nextCtrlMode;
      this.altActive = res.nextAltActive;
    }
  }

  private adjustFontSize(delta: number): void {
    this.fontSizePx = Math.min(64, Math.max(16, this.fontSizePx + delta));
    ohmykitty.setFontSize(this.fontSizePx);
  }

  private fitPortrait80Cols(): void {
    const widthPx = this.getUIContext().vp2px(this.canvasWidthVp);
    // JetBrains Mono advance ratio is ~0.60 of fontSizePx; leave ~24px horizontal padding
    const fitted = Math.min(36, Math.max(16, Math.floor((widthPx - 24) / (80 * 0.60))));
    this.fontSizePx = fitted;
    ohmykitty.setFontSize(this.fontSizePx);
    this.showToast(`80-col fit (${fitted}px)`);
  }

  private applyOrientationMode(mode: OrientationMode): void {
    this.orientationMode = mode;
    if (this.hostStore) {
      this.hostStore.setOrientationMode(mode);
    }
    if (!this.hostContext) {
      return;
    }
    let target: window.Orientation = window.Orientation.AUTO_ROTATION_RESTRICTED;
    if (mode === 'landscape') {
      target = window.Orientation.USER_ROTATION_LANDSCAPE;
    } else if (mode === 'portrait') {
      target = window.Orientation.USER_ROTATION_PORTRAIT;
    } else if (mode === 'remember') {
      target = this.isLandscape
        ? window.Orientation.USER_ROTATION_LANDSCAPE
        : window.Orientation.USER_ROTATION_PORTRAIT;
    }
    window.getLastWindow(this.hostContext).then((win: window.Window) => {
      win.setPreferredOrientation(target);
      const labels: Record<OrientationMode, string> = {
        'system': '方向：跟随系统',
        'landscape': '方向：默认横屏',
        'portrait': '方向：默认竖屏',
        'remember': '方向：记住上次'
      };
      this.showToast(labels[mode]);
    }).catch(() => {
      this.showToast('Rotate unavailable');
    });
  }

  private toggleOrientation(): void {
    if (!this.hostContext) {
      return;
    }
    const nextLand = !this.isLandscape;
    window.getLastWindow(this.hostContext).then((win: window.Window) => {
      // Use USER_ROTATION_* so manual flip takes effect immediately while preserving gyroscope auto-rotation!
      win.setPreferredOrientation(
        nextLand ? window.Orientation.USER_ROTATION_LANDSCAPE : window.Orientation.USER_ROTATION_PORTRAIT
      );
      this.isLandscape = nextLand;
      this.showConnectBar = false;
      this.showToast(nextLand ? 'Landscape (Auto-Rotate ON)' : 'Portrait (Auto-Rotate ON)');
    }).catch(() => {
      this.showToast('Rotate unavailable');
    });
  }

  private async connectSavedHost(profile: HostProfile): Promise<void> {
    if (this.biometricLock) {
      this.statusNotice = 'Verifying Face / Fingerprint...';
      const passed = await BiometricAuth.verify(`Unlock SSH key for ${profile.name}`);
      if (!passed) {
        this.statusNotice = 'Biometric verification cancelled';
        return;
      }
    }

    this.statusNotice = 'Unlocking HUKS vault...';
    try {
      const secret = await KeyVault.decryptSecret(profile.encryptedSecret);
      const knownFp = this.hostStore ? this.hostStore.getKnownFingerprint(profile.host, profile.port) : '';
      const useMosh = profile.protocol === 'mosh';
      if (profile.authType === 'key') {
        if (useMosh) {
          ohmykitty.connectMoshWithKey(profile.host, profile.port, profile.username, secret, knownFp || undefined);
        } else {
          ohmykitty.connectSshWithKey(profile.host, profile.port, profile.username, secret, knownFp || undefined);
        }
      } else {
        if (useMosh) {
          ohmykitty.connectMosh(profile.host, profile.port, profile.username, secret, knownFp || undefined);
        } else {
          ohmykitty.connectSsh(profile.host, profile.port, profile.username, secret, knownFp || undefined);
        }
      }
      const env: HostEnv = profile.env ?? 'default';
      this.userManualDisconnect = false;
      this.stopReconnectTimer();
      ohmykitty.setPaneProd(env === 'prod');
      this.updateActiveTab(`${useMosh ? 'mosh:' : ''}${profile.username}@${profile.host}`, profile, env);
      this.updateTabConnection(this.activeTabId, 'connecting', '', '', useMosh ? 'mosh' : 'ssh');
      this.syncRemoteKeepAlive();
      this.statusNotice = '';
      this.showConnectBar = false;
      this.hideKeyboard();
    } catch (err) {
      this.statusNotice = `HUKS decrypt failed: ${JSON.stringify(err)}`;
    }
  }

  private async saveAndConnect(): Promise<void> {
    const h = this.host.trim();
    if (!h) {
      this.statusNotice = 'Please enter Host / IP';
      return;
    }
    const u = this.username.trim() || 'root';
    const p = parseInt(this.port, 10) || 22;
    const rawSecret = this.authType === 'key' ? this.privateKeyPem.trim() : this.password;

    let encrypted = '';
    if (rawSecret.length > 0) {
      try {
        encrypted = await KeyVault.encryptSecret(rawSecret);
      } catch (err) {
        this.statusNotice = `HUKS encrypt failed: ${JSON.stringify(err)}`;
        return;
      }
    }

    const profile: HostProfile = {
      id: `${Date.now()}`,
      name: this.aliasName.trim() || `${u}@${h}`,
      host: h,
      port: p,
      username: u,
      authType: this.authType,
      protocol: this.protocolType,
      env: this.hostEnv,
      encryptedSecret: encrypted,
    };

    if (this.hostStore) {
      this.savedHosts = this.hostStore.upsert(profile);
    }

    const knownFp = this.hostStore ? this.hostStore.getKnownFingerprint(h, p) : '';
    const useMosh = this.protocolType === 'mosh';
    if (this.authType === 'key') {
      if (useMosh) {
        ohmykitty.connectMoshWithKey(h, p, u, rawSecret, knownFp || undefined);
      } else {
        ohmykitty.connectSshWithKey(h, p, u, rawSecret, knownFp || undefined);
      }
    } else {
      if (useMosh) {
        ohmykitty.connectMosh(h, p, u, rawSecret, knownFp || undefined);
      } else {
        ohmykitty.connectSsh(h, p, u, rawSecret, knownFp || undefined);
      }
    }

    this.userManualDisconnect = false;
    this.stopReconnectTimer();
    ohmykitty.setPaneProd(this.hostEnv === 'prod');
    this.updateActiveTab(`${useMosh ? 'mosh:' : ''}${u}@${h}`, profile, this.hostEnv);
    this.updateTabConnection(this.activeTabId, 'connecting', '', '', useMosh ? 'mosh' : 'ssh');
    this.syncRemoteKeepAlive();
    this.aliasName = '';
    this.hostEnv = 'default';
    this.password = '';
    this.privateKeyPem = '';
    this.statusNotice = '';
    this.showAddForm = false;
    this.showConnectBar = false;
    this.hideKeyboard();
  }

  private deleteHost(id: string): void {
    if (this.hostStore) {
      this.savedHosts = this.hostStore.remove(id);
    }
  }

  private startPortForward(): void {
    const lp = parseInt(this.fwdLocalPort, 10);
    const rp = parseInt(this.fwdRemotePort, 10);
    const rh = this.fwdRemoteHost.trim() || '127.0.0.1';
    if (!lp || !rp || lp < 1024 || lp > 65535 || rp < 1 || rp > 65535) {
      this.statusNotice = 'Local port must be 1024-65535, remote port 1-65535';
      return;
    }
    ohmykitty.startLocalForward(lp, rh, rp);
    this.statusNotice = `Requested -L 127.0.0.1:${lp} -> ${rh}:${rp}`;
    this.showConnectBar = false;
  }

  build() {
    Stack({ alignContent: Alignment.Top }) {
      // Synchronous IME proxy using onWillInsert + onWillDelete + SubmitEvent.keepEditableState():
      // Keeps keyboard open on Enter/Send with ZERO flicker, ZERO buffer race, and clean Backspace!
      TextInput({ text: IME_ANCHOR })
        .id('ohmykitty_ime')
        .width(24)
        .height(24)
        .opacity(0.01)
        .focusable(true)
        .enableKeyboardOnFocus(true)
        .enableAutoFill(false)
        .caretColor(Color.Transparent)
        .backgroundColor(Color.Transparent)
        .enterKeyType(EnterKeyType.Send)
        .onFocus(() => {
          this.keyboardVisible = true;
        })
        .onBlur(() => {
          this.keyboardVisible = false;
        })
        .onWillInsert((info: InsertValue) => {
          if (info.insertValue && info.insertValue.length > 0) {
            this.dispatchCommittedText(info.insertValue);
          }
          return false;
        })
        .onWillDelete((info: DeleteValue) => {
          const count = Math.max(1, info.deleteValue ? info.deleteValue.length : 1);
          for (let i = 0; i < count; i++) {
            ohmykitty.sendRawBytes([0x7f]);
          }
          return false;
        })
        .onSubmit((_enterKey: EnterKeyType, event: SubmitEvent) => {
          event.keepEditableState();
          ohmykitty.sendRawBytes([0x0d]);
        })

      // Main 100% Fullscreen Terminal Canvas
      XComponent({
        id: 'ohmykitty_surface',
        type: XComponentType.SURFACE,
        libraryname: 'ohmykitty_ohos'
      })
        .width('100%')
        .height('100%')
        .gesture(
          GestureGroup(GestureMode.Exclusive,
            PinchGesture({ fingers: 2 })
              .onActionUpdate((event: GestureEvent) => {
                const next = Math.min(64, Math.max(16, this.fontSizePx * (event.scale > 1 ? 1.015 : 0.985)));
                this.fontSizePx = next;
                ohmykitty.setFontSize(this.fontSizePx);
              }),
            // Smooth 1:1 vertical scrollback with kinetic momentum fling (works even while typing!)
            PanGesture({ fingers: 1, direction: PanDirection.Vertical, distance: 6 })
              .onActionStart((event: GestureEvent) => {
                this.stopScrollFling();
                this.lastPanY = event.offsetY;
                // Anchor scrolling to the pane under the finger (not the focused input pane)
                const finger = event.fingerList && event.fingerList.length > 0 ? event.fingerList[0] : undefined;
                if (finger) {
                  this.scrollAnchorXPx = this.getUIContext().vp2px(finger.localX);
                  this.scrollAnchorYPx = this.getUIContext().vp2px(finger.localY);
                }
              })
              .onActionUpdate((event: GestureEvent) => {
                const dy = event.offsetY - this.lastPanY;
                const step = this.scrollStepVp();
                if (Math.abs(dy) >= step) {
                  const lines = Math.trunc(dy / step);
                  ohmykitty.scrollLinesAt(this.scrollAnchorXPx, this.scrollAnchorYPx, lines);
                  this.lastPanY += lines * step;
                }
              })
              .onActionEnd((event: GestureEvent) => {
                this.startScrollFling(event.velocityY);
              }),
            // Long-press + drag for GPU free-selection text copy (only starts on actual text)
            GestureGroup(GestureMode.Sequence,
              LongPressGesture({ fingers: 1, duration: 360 })
                .onAction((event: GestureEvent) => {
                  const finger = event.fingerList && event.fingerList.length > 0 ? event.fingerList[0] : undefined;
                  if (finger) {
                    const xPx = this.getUIContext().vp2px(finger.localX);
                    const yPx = this.getUIContext().vp2px(finger.localY);
                    const started = ohmykitty.startSelection(xPx, yPx);
                    this.isSelecting = started;
                    if (started) {
                      this.showToast('Drag to select · release to copy');
                    }
                  }
                })
                .onActionEnd(() => {
                  if (this.isSelecting) {
                    const selected = ohmykitty.finishSelection();
                    this.isSelecting = false;
                    if (selected.length > 0) {
                      this.copyTextToClipboard(selected, `Copied ${selected.length} chars`);
                    }
                  }
                }),
              PanGesture({ fingers: 1, distance: 1 })
                .onActionUpdate((event: GestureEvent) => {
                  if (!this.isSelecting) {
                    return;
                  }
                  const finger = event.fingerList && event.fingerList.length > 0 ? event.fingerList[0] : undefined;
                  if (finger) {
                    const xPx = this.getUIContext().vp2px(finger.localX);
                    const yPx = this.getUIContext().vp2px(finger.localY);
                    ohmykitty.updateSelection(xPx, yPx);
                  }
                })
                .onActionEnd(() => {
                  if (this.isSelecting) {
                    const selected = ohmykitty.finishSelection();
                    this.isSelecting = false;
                    if (selected.length > 0) {
                      this.copyTextToClipboard(selected, `Copied ${selected.length} chars`);
                    }
                  }
                })
            ),
            // Double-tap a URL (http:// or https://) to open in browser, OR send SGR double-click to Neovim!
            TapGesture({ count: 2 })
              .onAction((event: GestureEvent) => {
                const finger = event.fingerList && event.fingerList.length > 0 ? event.fingerList[0] : undefined;
                if (finger) {
                  const xPx = this.getUIContext().vp2px(finger.localX);
                  const yPx = this.getUIContext().vp2px(finger.localY);
                  const url = ohmykitty.detectUrlAt(xPx, yPx);
                  if (url.length > 0) {
                    this.openExternalUrl(url);
                  } else if (ohmykitty.sendMouseTap(xPx, yPx, true)) {
                    // Neovim / TUI consumed the SGR double-click (opens file in Explorer, selects word, etc.)
                  } else {
                    ohmykitty.focusPaneAt(xPx, yPx);
                    this.toggleKeyboard();
                  }
                }
              }),
            TapGesture({ count: 1 })
              .onAction((event: GestureEvent) => {
                this.stopScrollFling();
                if (this.showConnectBar) {
                  this.showConnectBar = false;
                  this.hideKeyboard();
                  return;
                }
                let switchedPane = false;
                const finger = event.fingerList && event.fingerList.length > 0 ? event.fingerList[0] : undefined;
                if (finger) {
                  const xPx = this.getUIContext().vp2px(finger.localX);
                  const yPx = this.getUIContext().vp2px(finger.localY);
                  // When Neovim/TUI enables mouse mode, forward tap as real SGR Left-Click!
                  // Use the dock's KB button to show/hide keyboard so tapping files never flickers IME.
                  if (ohmykitty.sendMouseTap(xPx, yPx, false)) {
                    return;
                  }
                  switchedPane = ohmykitty.focusPaneAt(xPx, yPx);
                }
                if (switchedPane) {
                  this.activePaneIdx = ohmykitty.activePaneIndex();
                  this.stopKeyRepeat();
                  // Tapping another split pane switches focus WITHOUT dismissing keyboard!
                  if (!this.keyboardVisible) {
                    this.showKeyboard();
                  }
                } else {
                  this.toggleKeyboard();
                }
              })
          )
        )

      // Interactive Draggable Split Divider Handle (drag to resize panes, double-tap to reset 50/50)
      // 'v' = Top/Bottom stacked panes (horizontal divider), 'h' = Left/Right side-by-side panes (vertical divider)
      if (this.splitMode === 'v') {
        Stack({ alignContent: Alignment.Center }) {
          Row()
            .width('100%')
            .height(this.isDraggingSplit ? 3 : 2)
            .backgroundColor(this.isDraggingSplit ? '#89B4FA' : '#3B3E54')
          Row()
            .width(48)
            .height(6)
            .borderRadius(3)
            .backgroundColor(this.isDraggingSplit ? '#89B4FA' : '#6C7086')
            .border({ width: 1, color: '#11111B' })
          if (this.isDraggingSplit) {
            Text(`${Math.round(this.splitRatio * 100)}% / ${100 - Math.round(this.splitRatio * 100)}%`)
              .fontColor('#11111B')
              .fontSize(10)
              .fontFamily('monospace')
              .fontWeight(FontWeight.Medium)
              .padding({ left: 8, right: 8, top: 3, bottom: 3 })
              .backgroundColor('#E689B4FA')
              .borderRadius(8)
              .offset({ y: -22 })
          }
        }
        .width('100%')
        .height(30)
        .position({ x: 0, y: Math.round(this.usableHeightVp() * this.splitRatio) })
        .markAnchor({ x: 0, y: 15 })
        .gesture(
          GestureGroup(GestureMode.Exclusive,
            TapGesture({ count: 2 })
              .onAction(() => {
                this.applySplitRatio(0.5);
                ohmykitty.refreshSplitPanes();
                this.showToast('Split reset · 50% / 50%');
              }),
            PanGesture({ fingers: 1, direction: PanDirection.Vertical, distance: 1 })
              .onActionStart(() => {
                this.isDraggingSplit = true;
                this.dragStartRatio = this.splitRatio;
              })
              .onActionUpdate((event: GestureEvent) => {
                const uh = this.usableHeightVp();
                if (uh > 0) {
                  this.previewSplitRatio(this.dragStartRatio + event.offsetY / uh);
                }
              })
              .onActionEnd(() => {
                this.isDraggingSplit = false;
                this.commitSplitRatio();
              })
              .onActionCancel(() => {
                this.isDraggingSplit = false;
                this.commitSplitRatio();
              })
          )
        )
      }

      if (this.splitMode === 'h') {
        Stack({ alignContent: Alignment.Center }) {
          Column()
            .width(this.isDraggingSplit ? 3 : 2)
            .height('100%')
            .backgroundColor(this.isDraggingSplit ? '#89B4FA' : '#3B3E54')
          Column()
            .width(6)
            .height(48)
            .borderRadius(3)
            .backgroundColor(this.isDraggingSplit ? '#89B4FA' : '#6C7086')
            .border({ width: 1, color: '#11111B' })
          if (this.isDraggingSplit) {
            Text(`${Math.round(this.splitRatio * 100)}% / ${100 - Math.round(this.splitRatio * 100)}%`)
              .fontColor('#11111B')
              .fontSize(10)
              .fontFamily('monospace')
              .fontWeight(FontWeight.Medium)
              .padding({ left: 8, right: 8, top: 3, bottom: 3 })
              .backgroundColor('#E689B4FA')
              .borderRadius(8)
              .offset({ y: -38 })
          }
        }
        .width(30)
        .height(this.usableHeightVp())
        .position({ x: Math.round(this.canvasWidthVp * this.splitRatio), y: 0 })
        .markAnchor({ x: 15, y: 0 })
        .gesture(
          GestureGroup(GestureMode.Exclusive,
            TapGesture({ count: 2 })
              .onAction(() => {
                this.applySplitRatio(0.5);
                ohmykitty.refreshSplitPanes();
                this.showToast('Split reset · 50% / 50%');
              }),
            PanGesture({ fingers: 1, direction: PanDirection.Horizontal, distance: 1 })
              .onActionStart(() => {
                this.isDraggingSplit = true;
                this.dragStartRatio = this.splitRatio;
              })
              .onActionUpdate((event: GestureEvent) => {
                if (this.canvasWidthVp > 0) {
                  this.previewSplitRatio(this.dragStartRatio + event.offsetX / this.canvasWidthVp);
                }
              })
              .onActionEnd(() => {
                this.isDraggingSplit = false;
                this.commitSplitRatio();
              })
              .onActionCancel(() => {
                this.isDraggingSplit = false;
                this.commitSplitRatio();
              })
          )
        )
      }

      // Top environment indicator hairline + PROD badge (visible even in immersive fullscreen)
      EnvironmentBadge({ env: this.activeTabEnv() })

      // Prominent top red safety banner while Broadcast mode is active
      if (this.broadcastActive) {
        BroadcastBanner({
          targetCount: this.broadcastCount,
          skippedProdCount: this.broadcastSkippedProd,
          onExit: () => {
            ohmykitty.setBroadcast(false);
          }
        })
      }

      // 5-State Connection Lifecycle & Auto-Reconnect Banner (Sprint 2A)
      if (
        this.activeConnState !== 'local' &&
        this.activeConnState !== 'connected' &&
        !this.showConnectBar &&
        !this.showCommandEditor &&
        !this.showRecoverySheet
      ) {
        ConnectionBanner({
          connState: this.activeConnState,
          hostLabel: this.activeTabLabel(),
          protocol: this.activeProtocol,
          env: this.activeTabEnv(),
          reasonCode: this.activeReasonCode,
          reasonDetail: this.activeReasonDetail,
          attempt: this.reconnAttempt,
          countdownSec: this.reconnCountdownSec,
          connectedAtMs: this.activeConnectedAtMs,
          gridCols: this.activeGridCols,
          gridRows: this.activeGridRows,
          topOffsetVp: this.searchBarVisible ? 84 : (this.broadcastActive ? 54 : 10),
          onReconnectNow: () => this.triggerReconnectNow(),
          onCancelReconnect: () => this.cancelAutoReconnect(),
          onReturnLocal: () => this.returnActivePaneToLocal(),
          onDismiss: () => {
            this.updateTabConnection(this.activeTabId, 'local', '', '');
          }
        })
      }

      // Cold-Start Workspace Recovery Center ("继续上次工作")
      if (this.showRecoverySheet && this.recoveryTabs.length > 0 && !this.showConnectBar) {
        RecoverySheet({
          savedTabs: this.recoveryTabs,
          savedAt: this.recoverySavedAt,
          isLandscape: this.isLandscape,
          onRestoreAll: () => this.restoreAllSavedTabs(),
          onRestoreOne: (saved: SavedTabSnapshot) => this.restoreSingleSavedTab(saved),
          onDismiss: () => {
            this.showRecoverySheet = false;
          }
        })
      }

      // Full Scrollback Search Bar (Sprint 1C: per-pane state, regex, CJK exact GPU highlight)
      if (this.searchBarVisible) {
        TerminalSearchBar({
          query: this.searchQuery,
          useRegex: this.searchUseRegex,
          caseSensitive: this.searchCaseSensitive,
          totalMatches: this.searchTotal,
          currentIndex: this.searchCurrent,
          errorText: this.searchError,
          topOffsetVp: this.broadcastActive ? 54 : 10,
          onSearch: (q: string, rx: boolean, cs: boolean) => {
            this.runScrollbackSearch(q, rx, cs);
          },
          onStep: (forward: boolean) => {
            this.stepScrollbackSearch(forward);
          },
          onClose: () => {
            this.dismissSearchBar();
          }
        })
      }

      // Floating "↓ 还有 N 行新输出" badge when scrolled up reading history on main screen
      if (this.unreadOutputLines > 0 && !this.showConnectBar && !this.showCommandEditor) {
        NewOutputBadge({
          unreadLines: this.unreadOutputLines,
          bottomOffsetVp: this.dockBottomMarginVp() + 50,
          onJumpToBottom: () => {
            ohmykitty.scrollToBottom();
            this.unreadOutputLines = 0;
          }
        })
      }

      // Subtle floating toast pill (selection copy / URL opened feedback)
      if (this.toastText.length > 0) {
        Text(this.toastText)
          .fontColor('#11111B')
          .fontSize(11)
          .fontFamily('monospace')
          .fontWeight(FontWeight.Medium)
          .padding({ left: 12, right: 12, top: 6, bottom: 6 })
          .margin({ top: this.broadcastActive ? 54 : 14 })
          .backgroundColor('#E6A6E3A1')
          .borderRadius(12)
      }

      // Floating Frosted Capsule Dock (responsive for phone, foldable, tablet & landscape)
      if (this.dockExpanded) {
        Row({ space: 5 }) {
          Button(`T${this.activeTabId}`, { type: ButtonType.Normal })
            .height(30)
            .padding({ left: 8, right: 8 })
            .fontSize(11)
            .fontFamily('monospace')
            .fontWeight(FontWeight.Medium)
            .backgroundColor(this.showConnectBar ? '#89B4FA' : '#242536')
            .fontColor(this.showConnectBar ? '#11111B' : '#89B4FA')
            .borderRadius(9)
            .onClick(() => {
              this.showConnectBar = !this.showConnectBar;
              if (this.showConnectBar) {
                this.hideKeyboard();
              }
            })

          Button('KB', { type: ButtonType.Normal, stateEffect: false })
            .height(30)
            .padding({ left: 8, right: 8 })
            .fontSize(11)
            .fontFamily('monospace')
            .fontWeight(FontWeight.Medium)
            .backgroundColor(this.keyboardVisible ? '#A6E3A1' : '#242536')
            .fontColor(this.keyboardVisible ? '#11111B' : '#A6E3A1')
            .borderRadius(9)
            .onClick(() => this.toggleKeyboard())

          Button('VIM', { type: ButtonType.Normal, stateEffect: false })
            .height(30)
            .padding({ left: 7, right: 7 })
            .fontSize(10)
            .fontFamily('monospace')
            .fontWeight(FontWeight.Medium)
            .backgroundColor(this.vimBarActive ? '#CBA6F7' : '#242536')
            .fontColor(this.vimBarActive ? '#11111B' : '#CBA6F7')
            .borderRadius(9)
            .onClick(() => {
              this.vimBarActive = !this.vimBarActive;
              this.showToast(this.vimBarActive ? 'LazyVim / Nvim Quick Bar' : 'Shell Key Bar');
            })

          Button('✎', { type: ButtonType.Normal, stateEffect: false })
            .height(30)
            .width(30)
            .padding(0)
            .fontSize(13)
            .backgroundColor(this.showCommandEditor ? '#94E2D5' : '#242536')
            .fontColor(this.showCommandEditor ? '#11111B' : '#94E2D5')
            .borderRadius(9)
            .onClick(() => {
              if (this.showCommandEditor) {
                this.showCommandEditor = false;
              } else {
                this.openCommandEditor();
              }
            })

          Button('🔍', { type: ButtonType.Normal, stateEffect: false })
            .height(30)
            .width(30)
            .padding(0)
            .fontSize(12)
            .backgroundColor(this.searchBarVisible ? '#F9E2AF' : '#242536')
            .fontColor(this.searchBarVisible ? '#11111B' : '#F9E2AF')
            .borderRadius(9)
            .onClick(() => {
              if (this.searchBarVisible) {
                this.dismissSearchBar();
              } else {
                this.showConnectBar = false;
                this.showCommandEditor = false;
                this.hideKeyboard();
                this.searchBarVisible = true;
              }
            })

          PasteButton({ icon: PasteIconStyle.LINES, buttonType: ButtonType.Normal })
            .height(30)
            .padding({ left: 7, right: 7 })
            .backgroundColor('#242536')
            .iconColor('#F9E2AF')
            .iconSize(14)
            .borderRadius(9)
            .onClick((_event: ClickEvent, result: PasteButtonOnClickResult) => {
              if (result === PasteButtonOnClickResult.SUCCESS) {
                this.pasteFromClipboard();
              }
            })

          Scroll() {
            Row({ space: 5 }) {
              ForEach(this.vimBarActive ? this.vimKeys : this.keys, (k: VirtualKey) => {
                Button(k.modifier === 'ctrl' ? this.ctrlButtonLabel() : k.label, { type: ButtonType.Normal, stateEffect: false })
                  .height(30)
                  .padding({ left: 9, right: 9 })
                  .fontSize(11)
                  .fontFamily('monospace')
                  .fontWeight(FontWeight.Medium)
                  .backgroundColor(
                    k.modifier === 'ctrl' && this.ctrlMode === 'locked'
                      ? '#FAB387'
                      : ((k.modifier === 'ctrl' && this.ctrlMode === 'oneshot') || (k.modifier === 'alt' && this.altActive)
                          ? '#89B4FA'
                          : (this.vimBarActive ? '#26223A' : '#242536'))
                  )
                  .fontColor(
                    (k.modifier === 'ctrl' && this.ctrlMode !== 'off') || (k.modifier === 'alt' && this.altActive)
                      ? '#11111B'
                      : (this.vimBarActive ? '#E2D4FA' : '#CDD6F4')
                  )
                  .borderRadius(9)
                  .onTouch((ev: TouchEvent) => {
                    if (!k.repeatable || !k.bytes) {
                      return;
                    }
                    if (ev.type === TouchType.Down) {
                      this.startKeyRepeat(k.bytes);
                    } else if (ev.type === TouchType.Up || ev.type === TouchType.Cancel) {
                      this.stopKeyRepeat();
                    } else if (ev.type === TouchType.Move) {
                      const t = ev.touches && ev.touches.length > 0 ? ev.touches[0] : undefined;
                      if (t && (t.x < -8 || t.y < -8 || t.x > 58 || t.y > 46)) {
                        this.stopKeyRepeat();
                      }
                    }
                  })
                  .gesture(
                    LongPressGesture({ repeat: false, duration: 500 })
                      .onAction(() => {
                        if (k.modifier === 'ctrl') {
                          this.showToast('单击 Ctrl：单次生效 · 双击：持续锁定');
                        }
                      })
                  )
                  .onClick(() => this.onVirtualKeyClick(k))
              }, (k: VirtualKey) => `${this.vimBarActive ? 'v' : 's'}_${k.label}_${k.modifier === 'ctrl' ? this.ctrlMode : ''}`)
            }
            .padding({ left: 2, right: 4 })
          }
          .scrollable(ScrollDirection.Horizontal)
          .scrollBar(BarState.Off)
          .layoutWeight(1)

          Button('▾', { type: ButtonType.Normal, stateEffect: false })
            .height(30)
            .width(28)
            .padding(0)
            .fontSize(13)
            .backgroundColor('#242536')
            .fontColor('#9399B2')
            .borderRadius(9)
            .onClick(() => {
              this.dockExpanded = false;
            })
        }
        .width('90%')
        .constraintSize({ maxWidth: 680 })
        .height(42)
        .padding({ left: 7, right: 7 })
        .position({ x: '50%', y: '100%' })
        .markAnchor({ x: '50%', y: 42 + this.dockBottomMarginVp() })
        .animation({ duration: 160, curve: Curve.EaseOut })
        .backgroundColor('#E6181825')
        .border({ width: 1, color: '#45475A', radius: 15 })
        .shadow({ radius: 18, color: '#80000000', offsetX: 0, offsetY: 6 })
      } else {
        Button('⌘', { type: ButtonType.Normal })
          .width(40)
          .height(34)
          .fontSize(15)
          .fontColor('#CDD6F4')
          .backgroundColor('#CC181825')
          .border({ width: 1, color: '#45475A', radius: 12 })
          .shadow({ radius: 12, color: '#66000000', offsetX: 0, offsetY: 4 })
          .position({ x: '100%', y: '100%' })
          .markAnchor({ x: 58, y: 34 + this.dockBottomMarginVp() })
          .animation({ duration: 160, curve: Curve.EaseOut })
          .onClick(() => {
            this.dockExpanded = true;
          })
      }

      // Floating Frosted Control Sheet: Cleanly zoned Workspace + Segmented Tabs + Content
      // Scrollable + centered so Landscape mode never collides with the bottom dock
      if (this.showConnectBar) {
        Scroll() {
          Column({ space: this.isLandscape ? 8 : 12 }) {
          // ZONE 1: Header Bar (Session status + quick actions + close)
          Row({ space: 8 }) {
            Row()
              .width(7)
              .height(7)
              .borderRadius(4)
              .backgroundColor(this.activeTabLabel() === 'local' ? '#A6E3A1' : '#89B4FA')
            Text(this.activeTabLabel())
              .fontColor('#E2E8F8')
              .fontSize(13)
              .fontFamily('monospace')
              .fontWeight(FontWeight.Medium)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)

            if (this.activeTab()?.lastHost) {
              Button('Reconn', { type: ButtonType.Normal })
                .height(26)
                .padding({ left: 8, right: 8 })
                .fontSize(10)
                .fontColor('#A6E3A1')
                .backgroundColor('#1E2030')
                .border({ width: 1, color: '#2F3248', radius: 7 })
                .onClick(() => {
                  const last = this.activeTab()?.lastHost;
                  if (last) {
                    this.connectSavedHost(last);
                  }
                })
            }

            Button(this.isLandscape ? 'Port' : 'Land', { type: ButtonType.Normal, stateEffect: false })
              .height(26)
              .padding({ left: 8, right: 8 })
              .fontSize(10)
              .fontColor('#89B4FA')
              .backgroundColor('#1E2030')
              .border({ width: 1, color: '#2F3248', radius: 7 })
              .onClick(() => {
                this.toggleOrientation();
              })

            Button('Copy', { type: ButtonType.Normal, stateEffect: false })
              .height(26)
              .padding({ left: 8, right: 8 })
              .fontSize(10)
              .fontColor('#BAC2DE')
              .backgroundColor('#1E2030')
              .border({ width: 1, color: '#2F3248', radius: 7 })
              .onClick(() => {
                this.copyScreenToClipboard();
              })

            if (this.activeTabLabel() !== 'local' && !this.activeTabLabel().startsWith('tab#')) {
              Button('Disc', { type: ButtonType.Normal, stateEffect: false })
                .height(26)
                .padding({ left: 8, right: 8 })
                .fontSize(10)
                .fontColor('#F38BA8')
                .backgroundColor('#1E2030')
                .border({ width: 1, color: '#2F3248', radius: 7 })
                .onClick(() => {
                  this.userManualDisconnect = true;
                  this.stopReconnectTimer();
                  this.reconnAttempt = 0;
                  this.pendingWakeReconnect = false;
                  this.establishedRemoteTabs.delete(this.activeTabId);
                  ohmykitty.disconnectSsh();
                  this.updateTabConnection(this.activeTabId, 'local', 'user', '');
                  this.syncRemoteKeepAlive();
                })
            }

            Button('✕', { type: ButtonType.Normal, stateEffect: false })
              .width(26)
              .height(26)
              .padding(0)
              .fontSize(12)
              .fontColor('#9399B2')
              .backgroundColor('#1E2030')
              .border({ width: 1, color: '#2F3248', radius: 7 })
              .onClick(() => {
                this.showConnectBar = false;
              })
          }
          .width('100%')

          // ZONE 2: Workspace Card (Tabs + Split Panes cleanly grouped)
          Column({ space: 8 }) {
            Row({ space: 6 }) {
              Text('WORKSPACE')
                .fontColor('#6C7086')
                .fontSize(10)
                .fontFamily('monospace')
                .fontWeight(FontWeight.Medium)
                .letterSpacing(1)
                .layoutWeight(1)

              Button('◫ H', { type: ButtonType.Normal })
                .height(22)
                .padding({ left: 7, right: 7 })
                .fontSize(10)
                .fontFamily('monospace')
                .fontColor(this.splitMode === 'h' ? '#89B4FA' : '#BAC2DE')
                .backgroundColor(this.splitMode === 'h' ? '#24304A' : '#242638')
                .border({ width: 1, color: this.splitMode === 'h' ? '#89B4FA' : '#34374E', radius: 6 })
                .onClick(() => {
                  // Left | Right side-by-side layout (panes arranged horizontally)
                  ohmykitty.splitPane(true);
                  this.updateActiveTabSplit('h', this.splitMode === 'h' ? this.splitRatio : 0.5);
                  this.showConnectBar = false;
                })

              Button('⬓ V', { type: ButtonType.Normal })
                .height(22)
                .padding({ left: 7, right: 7 })
                .fontSize(10)
                .fontFamily('monospace')
                .fontColor(this.splitMode === 'v' ? '#89B4FA' : '#BAC2DE')
                .backgroundColor(this.splitMode === 'v' ? '#24304A' : '#242638')
                .border({ width: 1, color: this.splitMode === 'v' ? '#89B4FA' : '#34374E', radius: 6 })
                .onClick(() => {
                  // Top / Bottom stacked layout (panes arranged vertically)
                  ohmykitty.splitPane(false);
                  this.updateActiveTabSplit('v', this.splitMode === 'v' ? this.splitRatio : 0.5);
                  this.showConnectBar = false;
                })

              if (this.splitMode !== 'none') {
                Button(this.broadcastActive ? '广播 ON' : '广播', { type: ButtonType.Normal, stateEffect: false })
                  .height(22)
                  .padding({ left: 7, right: 7 })
                  .fontSize(10)
                  .fontColor(this.broadcastActive ? '#11111B' : '#F9E2AF')
                  .backgroundColor(this.broadcastActive ? '#F38BA8' : '#242638')
                  .border({ width: 1, color: this.broadcastActive ? '#F38BA8' : '#34374E', radius: 6 })
                  .onClick(() => {
                    ohmykitty.setBroadcast(!this.broadcastActive);
                  })

                Button('Single', { type: ButtonType.Normal })
                  .height(22)
                  .padding({ left: 7, right: 7 })
                  .fontSize(10)
                  .fontFamily('monospace')
                  .fontColor('#F38BA8')
                  .backgroundColor('#2B1F29')
                  .border({ width: 1, color: '#5A3444', radius: 6 })
                  .onClick(() => {
                    ohmykitty.closeSplit();
                    this.updateActiveTabSplit('none', 0.5);
                  })
              }
            }
            .width('100%')

            Scroll() {
              Row({ space: 6 }) {
                ForEach(this.tabs, (tab: TabItem) => {
                  Row({ space: 5 }) {
                    Text(`#${tab.id} ${tab.label}`)
                      .fontSize(11)
                      .fontFamily('monospace')
                      .fontWeight(this.activeTabId === tab.id ? FontWeight.Medium : FontWeight.Normal)
                      .fontColor(this.activeTabId === tab.id ? '#89B4FA' : '#A6ADC8')
                      .onClick(() => this.onSwitchTab(tab.id))
                    if (this.tabs.length > 1) {
                      Text('✕')
                        .fontSize(10)
                        .fontColor('#7F849C')
                        .padding({ left: 2 })
                        .onClick(() => this.onCloseTab(tab.id))
                    }
                  }
                  .height(28)
                  .padding({ left: 10, right: 10 })
                  .backgroundColor(this.activeTabId === tab.id ? '#24304A' : '#161724')
                  .border({
                    width: 1,
                    color: this.activeTabId === tab.id ? '#89B4FA' : '#2A2C3E',
                    radius: 8
                  })
                })

                Button('+ Tab', { type: ButtonType.Normal })
                  .height(28)
                  .padding({ left: 10, right: 10 })
                  .fontSize(11)
                  .fontFamily('monospace')
                  .fontColor('#9399B2')
                  .backgroundColor('#161724')
                  .border({ width: 1, color: '#2F3248', radius: 8 })
                  .onClick(() => this.onCreateTab())
              }
            }
            .scrollable(ScrollDirection.Horizontal)
            .scrollBar(BarState.Off)
            .width('100%')
          }
          .width('100%')
          .padding(10)
          .backgroundColor('#1B1C2A')
          .border({ width: 1, color: '#282A3D', radius: 12 })

          // ZONE 3: Unified Segmented Control (5 crisp tabs, zero white press flash)
          Row({ space: 2 }) {
            Button('Hosts', { type: ButtonType.Normal, stateEffect: false })
              .layoutWeight(1)
              .height(28)
              .padding(0)
              .fontSize(11)
              .fontWeight(this.drawerTab === 'hosts' ? FontWeight.Medium : FontWeight.Normal)
              .fontColor(this.drawerTab === 'hosts' ? '#E2E8F8' : '#7F849C')
              .backgroundColor(this.drawerTab === 'hosts' ? '#2A2D42' : Color.Transparent)
              .borderRadius(8)
              .animation({ duration: 120, curve: Curve.EaseOut })
              .onClick(() => { this.drawerTab = 'hosts'; })

            Button('SFTP', { type: ButtonType.Normal, stateEffect: false })
              .layoutWeight(1)
              .height(28)
              .padding(0)
              .fontSize(11)
              .fontWeight(this.drawerTab === 'sftp' ? FontWeight.Medium : FontWeight.Normal)
              .fontColor(this.drawerTab === 'sftp' ? '#E2E8F8' : '#7F849C')
              .backgroundColor(this.drawerTab === 'sftp' ? '#2A2D42' : Color.Transparent)
              .borderRadius(8)
              .animation({ duration: 120, curve: Curve.EaseOut })
              .onClick(() => {
                this.drawerTab = 'sftp';
                if (this.sftpEntries.length === 0) {
                  this.loadSftpDir(this.sftpPath);
                }
              })

            Button('Snip', { type: ButtonType.Normal, stateEffect: false })
              .layoutWeight(1)
              .height(28)
              .padding(0)
              .fontSize(11)
              .fontWeight(this.drawerTab === 'snippets' ? FontWeight.Medium : FontWeight.Normal)
              .fontColor(this.drawerTab === 'snippets' ? '#E2E8F8' : '#7F849C')
              .backgroundColor(this.drawerTab === 'snippets' ? '#2A2D42' : Color.Transparent)
              .borderRadius(8)
              .animation({ duration: 120, curve: Curve.EaseOut })
              .onClick(() => { this.drawerTab = 'snippets'; })

            Button('Fwd', { type: ButtonType.Normal, stateEffect: false })
              .layoutWeight(1)
              .height(28)
              .padding(0)
              .fontSize(11)
              .fontWeight(this.drawerTab === 'forward' ? FontWeight.Medium : FontWeight.Normal)
              .fontColor(this.drawerTab === 'forward' ? '#E2E8F8' : '#7F849C')
              .backgroundColor(this.drawerTab === 'forward' ? '#2A2D42' : Color.Transparent)
              .borderRadius(8)
              .animation({ duration: 120, curve: Curve.EaseOut })
              .onClick(() => { this.drawerTab = 'forward'; })

            Button('Style', { type: ButtonType.Normal, stateEffect: false })
              .layoutWeight(1)
              .height(28)
              .padding(0)
              .fontSize(11)
              .fontWeight(this.drawerTab === 'style' ? FontWeight.Medium : FontWeight.Normal)
              .fontColor(this.drawerTab === 'style' ? '#E2E8F8' : '#7F849C')
              .backgroundColor(this.drawerTab === 'style' ? '#2A2D42' : Color.Transparent)
              .borderRadius(8)
              .animation({ duration: 120, curve: Curve.EaseOut })
              .onClick(() => { this.drawerTab = 'style'; })
          }
          .width('100%')
          .padding(3)
          .backgroundColor('#11121B')
          .border({ width: 1, color: '#26283A', radius: 11 })

          if (this.statusNotice.length > 0) {
            Text(this.statusNotice)
              .fontColor('#A6E3A1')
              .fontSize(11)
              .width('100%')
              .padding({ left: 4, right: 4 })
          }

          // ZONE 4: Tab Content
          // TAB 1: HOSTS
          if (this.drawerTab === 'hosts') {
            Column({ space: 10 }) {
              if (this.savedHosts.length > 0) {
                Row() {
                  Text('SAVED SERVERS · HUKS')
                    .fontColor('#6C7086')
                    .fontSize(10)
                    .fontFamily('monospace')
                    .letterSpacing(0.8)
                    .layoutWeight(1)
                  Button(this.showAddForm ? 'Saved List' : '+ New Host', { type: ButtonType.Normal })
                    .height(24)
                    .padding({ left: 9, right: 9 })
                    .fontSize(10)
                    .fontWeight(FontWeight.Medium)
                    .fontColor('#89B4FA')
                    .backgroundColor('#24304A')
                    .border({ width: 1, color: '#3B4E75', radius: 6 })
                    .onClick(() => {
                      this.showAddForm = !this.showAddForm;
                    })
                }
                .width('100%')
              }

              if (!this.showAddForm && this.savedHosts.length > 0) {
                Scroll() {
                  Column({ space: 6 }) {
                    ForEach(this.savedHosts, (item: HostProfile) => {
                      Row({ space: 8 }) {
                        Column({ space: 3 }) {
                          Row({ space: 6 }) {
                            Row()
                              .width(7)
                              .height(7)
                              .borderRadius(4)
                              .backgroundColor(this.envColor(item.env))
                            Text(item.name)
                              .fontColor('#E2E8F8')
                              .fontSize(13)
                              .fontWeight(FontWeight.Medium)
                            if (this.envTagText(item.env).length > 0) {
                              Text(this.envTagText(item.env))
                                .fontColor(item.env === 'prod' ? '#11111B' : this.envColor(item.env))
                                .fontSize(9)
                                .fontWeight(FontWeight.Bold)
                                .fontFamily('monospace')
                                .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                                .backgroundColor(item.env === 'prod' ? '#F38BA8' : '#141520')
                                .borderRadius(4)
                            }
                            Text(item.protocol === 'mosh' ? 'MOSH' : 'SSH')
                              .fontColor(item.protocol === 'mosh' ? '#94E2D5' : '#89B4FA')
                              .fontSize(9)
                              .fontFamily('monospace')
                              .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                              .backgroundColor('#141520')
                              .borderRadius(4)
                          }
                          Text(`${item.username}@${item.host}:${item.port} · ${item.authType === 'key' ? 'Key' : 'Pass'}`)
                            .fontColor('#7F849C')
                            .fontSize(11)
                            .fontFamily('monospace')
                        }
                        .alignItems(HorizontalAlign.Start)
                        .layoutWeight(1)

                        Button('Connect', { type: ButtonType.Normal })
                          .height(28)
                          .padding({ left: 11, right: 11 })
                          .fontSize(11)
                          .fontWeight(FontWeight.Medium)
                          .fontColor('#11111B')
                          .backgroundColor('#89B4FA')
                          .borderRadius(7)
                          .onClick(() => {
                            this.connectSavedHost(item);
                          })

                        Button('✕', { type: ButtonType.Normal, stateEffect: false })
                          .height(28)
                          .width(28)
                          .padding(0)
                          .fontSize(11)
                          .fontColor('#9399B2')
                          .backgroundColor('#161724')
                          .border({ width: 1, color: '#2A2C3E', radius: 7 })
                          .onClick(() => this.deleteHost(item.id))
                      }
                      .width('100%')
                      .padding(10)
                      .backgroundColor('#1B1C2A')
                      .border({ width: 1, color: '#282A3D', radius: 10 })
                    })
                  }
                }
                .constraintSize({ maxHeight: 185 })
              }

              if (this.showAddForm || this.savedHosts.length === 0) {
                Column({ space: 9 }) {
                  // Row 1: Protocol & Auth segmented toggles cleanly separated
                  Row({ space: 8 }) {
                    Row({ space: 2 }) {
                      Button('SSH', { type: ButtonType.Normal, stateEffect: false })
                        .layoutWeight(1)
                        .height(26)
                        .padding(0)
                        .fontSize(11)
                        .fontWeight(this.protocolType === 'ssh' ? FontWeight.Medium : FontWeight.Normal)
                        .fontColor(this.protocolType === 'ssh' ? '#E2E8F8' : '#7F849C')
                        .backgroundColor(this.protocolType === 'ssh' ? '#2A2D42' : Color.Transparent)
                        .borderRadius(7)
                        .animation({ duration: 120, curve: Curve.EaseOut })
                        .onClick(() => { this.protocolType = 'ssh'; })

                      Button('Mosh', { type: ButtonType.Normal, stateEffect: false })
                        .layoutWeight(1)
                        .height(26)
                        .padding(0)
                        .fontSize(11)
                        .fontWeight(this.protocolType === 'mosh' ? FontWeight.Medium : FontWeight.Normal)
                        .fontColor(this.protocolType === 'mosh' ? '#94E2D5' : '#7F849C')
                        .backgroundColor(this.protocolType === 'mosh' ? '#22363A' : Color.Transparent)
                        .borderRadius(7)
                        .animation({ duration: 120, curve: Curve.EaseOut })
                        .onClick(() => { this.protocolType = 'mosh'; })
                    }
                    .layoutWeight(1)
                    .padding(3)
                    .backgroundColor('#11121B')
                    .border({ width: 1, color: '#26283A', radius: 9 })

                    Row({ space: 2 }) {
                      Button('Pass', { type: ButtonType.Normal, stateEffect: false })
                        .layoutWeight(1)
                        .height(26)
                        .padding(0)
                        .fontSize(11)
                        .fontWeight(this.authType === 'password' ? FontWeight.Medium : FontWeight.Normal)
                        .fontColor(this.authType === 'password' ? '#E2E8F8' : '#7F849C')
                        .backgroundColor(this.authType === 'password' ? '#2A2D42' : Color.Transparent)
                        .borderRadius(7)
                        .animation({ duration: 120, curve: Curve.EaseOut })
                        .onClick(() => { this.authType = 'password'; })

                      Button('Key', { type: ButtonType.Normal, stateEffect: false })
                        .layoutWeight(1)
                        .height(26)
                        .padding(0)
                        .fontSize(11)
                        .fontWeight(this.authType === 'key' ? FontWeight.Medium : FontWeight.Normal)
                        .fontColor(this.authType === 'key' ? '#E2E8F8' : '#7F849C')
                        .backgroundColor(this.authType === 'key' ? '#2A2D42' : Color.Transparent)
                        .borderRadius(7)
                        .animation({ duration: 120, curve: Curve.EaseOut })
                        .onClick(() => { this.authType = 'key'; })
                    }
                    .layoutWeight(1)
                    .padding(3)
                    .backgroundColor('#11121B')
                    .border({ width: 1, color: '#26283A', radius: 9 })
                  }
                  .width('100%')

                  // Row 1.5: Host Environment Tag (Default / Dev / Test / Prod)
                  Row({ space: 2 }) {
                    ForEach(['default', 'dev', 'test', 'prod'] as HostEnv[], (envOpt: HostEnv) => {
                      Button(
                        envOpt === 'default' ? $r('app.string.env_default') :
                        (envOpt === 'dev' ? $r('app.string.env_dev') :
                        (envOpt === 'test' ? $r('app.string.env_test') : $r('app.string.env_prod'))),
                        { type: ButtonType.Normal, stateEffect: false }
                      )
                        .layoutWeight(1)
                        .height(26)
                        .padding(0)
                        .fontSize(11)
                        .fontWeight(this.hostEnv === envOpt ? FontWeight.Medium : FontWeight.Normal)
                        .fontColor(
                          this.hostEnv === envOpt
                            ? (envOpt === 'prod' ? '#11111B' : this.envColor(envOpt))
                            : '#7F849C'
                        )
                        .backgroundColor(
                          this.hostEnv === envOpt
                            ? (envOpt === 'prod' ? '#F38BA8' : '#26293D')
                            : Color.Transparent
                        )
                        .borderRadius(7)
                        .onClick(() => { this.hostEnv = envOpt; })
                    })
                  }
                  .width('100%')
                  .padding(3)
                  .backgroundColor('#11121B')
                  .border({ width: 1, color: '#26283A', radius: 9 })

                  // Row 2: Alias
                  TextInput({ placeholder: 'Alias (optional, e.g. Prod Server)', text: this.aliasName })
                    .width('100%')
                    .height(36)
                    .fontSize(12)
                    .fontColor('#E2E8F8')
                    .placeholderColor('#6C7086')
                    .backgroundColor('#161724')
                    .border({ width: 1, color: '#2A2C3E', radius: 9 })
                    .onChange((v) => { this.aliasName = v; })

                  // Row 3: Host + Port
                  Row({ space: 8 }) {
                    TextInput({ placeholder: 'Host / IP', text: this.host })
                      .layoutWeight(3)
                      .height(36)
                      .fontSize(13)
                      .fontColor('#E2E8F8')
                      .placeholderColor('#6C7086')
                      .backgroundColor('#161724')
                      .border({ width: 1, color: '#2A2C3E', radius: 9 })
                      .onChange((v) => { this.host = v; })

                    TextInput({ placeholder: '22', text: this.port })
                      .layoutWeight(1)
                      .height(36)
                      .fontSize(13)
                      .fontColor('#E2E8F8')
                      .backgroundColor('#161724')
                      .border({ width: 1, color: '#2A2C3E', radius: 9 })
                      .onChange((v) => { this.port = v; })
                  }

                  // Row 4: Username + Password
                  Row({ space: 8 }) {
                    TextInput({ placeholder: 'User', text: this.username })
                      .layoutWeight(1)
                      .height(36)
                      .fontSize(13)
                      .fontColor('#E2E8F8')
                      .placeholderColor('#6C7086')
                      .backgroundColor('#161724')
                      .border({ width: 1, color: '#2A2C3E', radius: 9 })
                      .onChange((v) => { this.username = v; })

                    if (this.authType === 'password') {
                      TextInput({ placeholder: 'Password', text: this.password })
                        .type(InputType.Password)
                        .layoutWeight(2)
                        .height(36)
                        .fontSize(12)
                        .fontColor('#E2E8F8')
                        .placeholderColor('#6C7086')
                        .backgroundColor('#161724')
                        .border({ width: 1, color: '#2A2C3E', radius: 9 })
                        .onChange((v) => { this.password = v; })
                    }
                  }

                  if (this.authType === 'key') {
                    TextArea({ placeholder: 'Paste OpenSSH / PEM Private Key (HUKS encrypted)...', text: this.privateKeyPem })
                      .width('100%')
                      .height(72)
                      .fontSize(11)
                      .fontFamily('monospace')
                      .fontColor('#E2E8F8')
                      .placeholderColor('#6C7086')
                      .backgroundColor('#161724')
                      .border({ width: 1, color: '#2A2C3E', radius: 9 })
                      .onChange((v) => { this.privateKeyPem = v; })
                  }

                  Button(this.protocolType === 'mosh' ? 'Save & Connect via Mosh' : 'Save to HUKS & Connect', { type: ButtonType.Normal })
                    .width('100%')
                    .height(38)
                    .fontSize(13)
                    .fontWeight(FontWeight.Medium)
                    .backgroundColor('#89B4FA')
                    .fontColor('#11111B')
                    .borderRadius(10)
                    .onClick(() => {
                      this.saveAndConnect();
                    })
                }
                .width('100%')
                .padding(10)
                .backgroundColor('#1B1C2A')
                .border({ width: 1, color: '#282A3D', radius: 12 })
              }
            }
          }

          // TAB 2: SFTP REMOTE FILE BROWSER
          if (this.drawerTab === 'sftp') {
            Column({ space: 8 }) {
              Row({ space: 6 }) {
                Button('..', { type: ButtonType.Normal })
                  .height(28)
                  .padding({ left: 10, right: 10 })
                  .fontSize(11)
                  .fontFamily('monospace')
                  .fontColor('#CDD6F4')
                  .backgroundColor('#161724')
                  .border({ width: 1, color: '#2A2C3E', radius: 7 })
                  .onClick(() => this.loadSftpDir(this.parentRemotePath(this.sftpPath)))

                Text(this.sftpPath)
                  .fontColor('#BAC2DE')
                  .fontSize(11)
                  .fontFamily('monospace')
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .layoutWeight(1)

                Button(this.sftpBusy ? '...' : 'Reload', { type: ButtonType.Normal })
                  .height(28)
                  .padding({ left: 10, right: 10 })
                  .fontSize(11)
                  .fontWeight(FontWeight.Medium)
                  .fontColor('#11111B')
                  .backgroundColor('#89B4FA')
                  .borderRadius(7)
                  .onClick(() => this.loadSftpDir(this.sftpPath))
              }
              .width('100%')

              if (this.sftpEntries.length === 0) {
                Text('Connect SSH or Mosh and tap Reload to browse PDF, DOCX, MD, LaTeX & code.')
                  .fontColor('#6C7086')
                  .fontSize(11)
                  .padding(12)
              } else {
                Scroll() {
                  Column({ space: 4 }) {
                    ForEach(this.sftpEntries, (entry: SftpEntryInfo) => {
                      Row({ space: 8 }) {
                        Text(this.sftpBadge(entry))
                          .fontColor(this.sftpBadgeColor(entry))
                          .fontSize(10)
                          .fontWeight(FontWeight.Bold)
                          .fontFamily('monospace')
                          .width(26)

                        Text(entry.name)
                          .fontColor(entry.isDir ? '#89B4FA' : '#E2E8F8')
                          .fontSize(12)
                          .fontFamily('monospace')
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                          .layoutWeight(1)

                        if (!entry.isDir) {
                          Text(this.formatBytes(entry.size))
                            .fontColor('#6C7086')
                            .fontSize(10)
                            .fontFamily('monospace')
                        }
                      }
                      .width('100%')
                      .padding({ left: 9, right: 9, top: 7, bottom: 7 })
                      .backgroundColor('#161724')
                      .border({ width: 1, color: '#26283A', radius: 7 })
                      .onClick(() => this.openSftpEntry(entry))
                    })
                  }
                }
                .constraintSize({ maxHeight: 210 })
              }
            }
            .width('100%')
            .padding(10)
            .backgroundColor('#1B1C2A')
            .border({ width: 1, color: '#282A3D', radius: 12 })
          }

          // TAB 3: SNIPPETS
          if (this.drawerTab === 'snippets') {
            Column({ space: 8 }) {
              Scroll() {
                Column({ space: 6 }) {
                  ForEach(this.snippets, (s: CommandSnippet) => {
                    Row({ space: 8 }) {
                      Column({ space: 2 }) {
                        Text(s.label)
                          .fontColor('#E2E8F8')
                          .fontSize(12)
                          .fontWeight(FontWeight.Medium)
                        Text(s.command.trim())
                          .fontColor('#7F849C')
                          .fontSize(11)
                          .fontFamily('monospace')
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                      }
                      .alignItems(HorizontalAlign.Start)
                      .layoutWeight(1)

                      Button('Run', { type: ButtonType.Normal })
                        .height(26)
                        .padding({ left: 10, right: 10 })
                        .fontSize(11)
                        .fontWeight(FontWeight.Medium)
                        .fontColor('#11111B')
                        .backgroundColor('#89B4FA')
                        .borderRadius(7)
                        .onClick(() => {
                          ohmykitty.sendInput(s.command);
                          this.showConnectBar = false;
                        })

                      Button('✕', { type: ButtonType.Normal, stateEffect: false })
                        .height(26)
                        .width(26)
                        .padding(0)
                        .fontSize(11)
                        .fontColor('#9399B2')
                        .backgroundColor('#161724')
                        .border({ width: 1, color: '#2A2C3E', radius: 7 })
                        .onClick(() => {
                          if (this.hostStore) {
                            this.snippets = this.hostStore.removeSnippet(s.id);
                          }
                        })
                    }
                    .width('100%')
                    .padding(8)
                    .backgroundColor('#161724')
                    .border({ width: 1, color: '#26283A', radius: 8 })
                  })
                }
              }
              .constraintSize({ maxHeight: 160 })

              Row({ space: 6 }) {
                TextInput({ placeholder: 'Label', text: this.newSnippetLabel })
                  .layoutWeight(1)
                  .height(34)
                  .fontSize(12)
                  .fontColor('#E2E8F8')
                  .placeholderColor('#6C7086')
                  .backgroundColor('#161724')
                  .border({ width: 1, color: '#2A2C3E', radius: 8 })
                  .onChange((v) => { this.newSnippetLabel = v; })

                TextInput({ placeholder: 'Command', text: this.newSnippetCmd })
                  .layoutWeight(2)
                  .height(34)
                  .fontSize(12)
                  .fontColor('#E2E8F8')
                  .placeholderColor('#6C7086')
                  .backgroundColor('#161724')
                  .border({ width: 1, color: '#2A2C3E', radius: 8 })
                  .onChange((v) => { this.newSnippetCmd = v; })

                Button('Add', { type: ButtonType.Normal })
                  .height(34)
                  .padding({ left: 10, right: 10 })
                  .fontSize(11)
                  .fontWeight(FontWeight.Medium)
                  .fontColor('#11111B')
                  .backgroundColor('#89B4FA')
                  .borderRadius(8)
                  .onClick(() => {
                    if (this.newSnippetCmd.trim().length > 0 && this.hostStore) {
                      this.snippets = this.hostStore.addSnippet(this.newSnippetLabel, this.newSnippetCmd);
                      this.newSnippetLabel = '';
                      this.newSnippetCmd = '';
                    }
                  })
              }
            }
            .width('100%')
            .padding(10)
            .backgroundColor('#1B1C2A')
            .border({ width: 1, color: '#282A3D', radius: 12 })
          }

          // TAB 4: SSH LOCAL PORT FORWARDING (-L)
          if (this.drawerTab === 'forward') {
            Column({ space: 10 }) {
              Text('LOCAL PORT FORWARD · -L 127.0.0.1:LOCAL → REMOTE:PORT')
                .fontColor('#6C7086')
                .fontSize(10)
                .fontFamily('monospace')
                .width('100%')

              Row({ space: 6 }) {
                TextInput({ placeholder: 'Local', text: this.fwdLocalPort })
                  .layoutWeight(1)
                  .height(36)
                  .fontSize(12)
                  .fontColor('#E2E8F8')
                  .backgroundColor('#161724')
                  .border({ width: 1, color: '#2A2C3E', radius: 8 })
                  .onChange((v) => { this.fwdLocalPort = v; })

                TextInput({ placeholder: 'Remote Host', text: this.fwdRemoteHost })
                  .layoutWeight(2)
                  .height(36)
                  .fontSize(12)
                  .fontColor('#E2E8F8')
                  .backgroundColor('#161724')
                  .border({ width: 1, color: '#2A2C3E', radius: 8 })
                  .onChange((v) => { this.fwdRemoteHost = v; })

                TextInput({ placeholder: 'Port', text: this.fwdRemotePort })
                  .layoutWeight(1)
                  .height(36)
                  .fontSize(12)
                  .fontColor('#E2E8F8')
                  .backgroundColor('#161724')
                  .border({ width: 1, color: '#2A2C3E', radius: 8 })
                  .onChange((v) => { this.fwdRemotePort = v; })
              }

              Button('Start Local Tunnel', { type: ButtonType.Normal })
                .width('100%')
                .height(36)
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .backgroundColor('#89B4FA')
                .fontColor('#11111B')
                .borderRadius(9)
                .onClick(() => this.startPortForward())
            }
            .width('100%')
            .padding(10)
            .backgroundColor('#1B1C2A')
            .border({ width: 1, color: '#282A3D', radius: 12 })
          }

          // TAB 5: STYLE & TERMINAL PREFERENCES (Font + Themes + Security + Kitty Engine)
          if (this.drawerTab === 'style') {
            Column({ space: 10 }) {
              // Font Size Row (+ 80-col portrait fit preset!)
              Row({ space: 6 }) {
                Text('Font')
                  .fontColor('#CDD6F4')
                  .fontSize(12)
                  .layoutWeight(1)

                Button('80c', { type: ButtonType.Normal, stateEffect: false })
                  .height(28)
                  .padding({ left: 8, right: 8 })
                  .fontSize(10)
                  .fontFamily('monospace')
                  .fontColor('#94E2D5')
                  .backgroundColor('#161724')
                  .border({ width: 1, color: '#2A2C3E', radius: 7 })
                  .onClick(() => this.fitPortrait80Cols())

                Button('A-', { type: ButtonType.Normal, stateEffect: false })
                  .width(32)
                  .height(28)
                  .padding(0)
                  .fontSize(11)
                  .fontColor('#CDD6F4')
                  .backgroundColor('#161724')
                  .border({ width: 1, color: '#2A2C3E', radius: 7 })
                  .onClick(() => this.adjustFontSize(-3))

                Text(`${Math.round(this.fontSizePx)}px`)
                  .fontColor('#89B4FA')
                  .fontSize(11)
                  .fontFamily('monospace')
                  .width(34)
                  .textAlign(TextAlign.Center)

                Button('A+', { type: ButtonType.Normal, stateEffect: false })
                  .width(32)
                  .height(28)
                  .padding(0)
                  .fontSize(11)
                  .fontColor('#CDD6F4')
                  .backgroundColor('#161724')
                  .border({ width: 1, color: '#2A2C3E', radius: 7 })
                  .onClick(() => this.adjustFontSize(3))
              }
              .width('100%')
              .padding({ left: 10, right: 10, top: 8, bottom: 8 })
              .backgroundColor('#1B1C2A')
              .border({ width: 1, color: '#282A3D', radius: 11 })

              // Screen Orientation Policy Card (4 modes: System / Landscape / Portrait / Remember)
              Column({ space: 7 }) {
                Text($r('app.string.orient_title'))
                  .fontColor('#6C7086')
                  .fontSize(10)
                  .fontWeight(FontWeight.Medium)
                  .width('100%')

                Row({ space: 2 }) {
                  ForEach(['system', 'landscape', 'portrait', 'remember'] as OrientationMode[], (m: OrientationMode) => {
                    Button(
                      m === 'system' ? $r('app.string.orient_system') :
                      (m === 'landscape' ? $r('app.string.orient_landscape') :
                      (m === 'portrait' ? $r('app.string.orient_portrait') : $r('app.string.orient_remember'))),
                      { type: ButtonType.Normal, stateEffect: false }
                    )
                      .layoutWeight(1)
                      .height(28)
                      .padding(0)
                      .fontSize(10)
                      .fontWeight(this.orientationMode === m ? FontWeight.Medium : FontWeight.Normal)
                      .fontColor(this.orientationMode === m ? '#E2E8F8' : '#7F849C')
                      .backgroundColor(this.orientationMode === m ? '#2A2D42' : Color.Transparent)
                      .borderRadius(7)
                      .onClick(() => this.applyOrientationMode(m))
                  })
                }
                .width('100%')
                .padding(3)
                .backgroundColor('#11121B')
                .border({ width: 1, color: '#26283A', radius: 9 })
              }
              .width('100%')
              .padding(10)
              .backgroundColor('#1B1C2A')
              .border({ width: 1, color: '#282A3D', radius: 11 })

              // Theme Palette Card (Clean wrapping layout, nothing cut off)
              Column({ space: 8 }) {
                Row() {
                  Text('COLOR THEME')
                    .fontColor('#6C7086')
                    .fontSize(10)
                    .fontFamily('monospace')
                    .letterSpacing(0.8)
                    .layoutWeight(1)

                  Button('kitty.conf', { type: ButtonType.Normal })
                    .height(22)
                    .padding({ left: 8, right: 8 })
                    .fontSize(10)
                    .fontFamily('monospace')
                    .fontColor(this.activeTheme === 'custom' ? '#11111B' : '#BAC2DE')
                    .backgroundColor(this.activeTheme === 'custom' ? '#F5E0DC' : '#242638')
                    .border({ width: 1, color: '#34374E', radius: 6 })
                    .onClick(() => {
                      this.showKittyConfModal = true;
                    })
                }
                .width('100%')

                Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Start }) {
                  ForEach(this.themes, (t: ThemePreset) => {
                    Row({ space: 6 }) {
                      Row()
                        .width(8)
                        .height(8)
                        .borderRadius(4)
                        .backgroundColor(t.swatch)
                      Text(t.label)
                        .fontSize(11)
                        .fontFamily('monospace')
                        .fontColor(this.activeTheme === t.id ? '#E2E8F8' : '#9399B2')
                    }
                    .height(28)
                    .padding({ left: 10, right: 10 })
                    .margin({ right: 6, bottom: 6 })
                    .backgroundColor(this.activeTheme === t.id ? '#24304A' : '#161724')
                    .border({
                      width: 1,
                      color: this.activeTheme === t.id ? '#89B4FA' : '#2A2C3E',
                      radius: 8
                    })
                    .onClick(() => this.selectTheme(t.id))
                  })
                }
                .width('100%')
              }
              .width('100%')
              .padding(10)
              .backgroundColor('#1B1C2A')
              .border({ width: 1, color: '#282A3D', radius: 11 })

              // Draft Privacy Policy Card (Encrypted / Memory-only / Off + Clear All)
              Column({ space: 7 }) {
                Row() {
                  Text($r('app.string.draft_privacy_title'))
                    .fontColor('#6C7086')
                    .fontSize(10)
                    .fontWeight(FontWeight.Medium)
                    .layoutWeight(1)

                  Button($r('app.string.draft_clear_all'), { type: ButtonType.Normal, stateEffect: false })
                    .height(22)
                    .padding({ left: 8, right: 8 })
                    .fontSize(10)
                    .fontColor('#F38BA8')
                    .backgroundColor('#2B1F29')
                    .border({ width: 1, color: '#5A3444', radius: 6 })
                    .onClick(() => {
                      if (this.draftStore) {
                        this.draftStore.clearAllDrafts();
                      }
                      this.showToast('已清除全部输入草稿');
                    })
                }
                .width('100%')

                Row({ space: 2 }) {
                  ForEach(['encrypted', 'memory', 'off'] as DraftStorageMode[], (dm: DraftStorageMode) => {
                    Button(
                      dm === 'encrypted' ? $r('app.string.draft_mode_encrypted') :
                      (dm === 'memory' ? $r('app.string.draft_mode_memory') : $r('app.string.draft_mode_off')),
                      { type: ButtonType.Normal, stateEffect: false }
                    )
                      .layoutWeight(1)
                      .height(28)
                      .padding(0)
                      .fontSize(10)
                      .fontWeight(this.draftMode === dm ? FontWeight.Medium : FontWeight.Normal)
                      .fontColor(this.draftMode === dm ? '#E2E8F8' : '#7F849C')
                      .backgroundColor(this.draftMode === dm ? '#2A2D42' : Color.Transparent)
                      .borderRadius(7)
                      .onClick(() => this.setDraftPrivacy(dm))
                  })
                }
                .width('100%')
                .padding(3)
                .backgroundColor('#11121B')
                .border({ width: 1, color: '#26283A', radius: 9 })
              }
              .width('100%')
              .padding(10)
              .backgroundColor('#1B1C2A')
              .border({ width: 1, color: '#282A3D', radius: 11 })

              // Security & Kitty Engine Card
              Column({ space: 8 }) {
                Row() {
                  Text('HUKS Biometric Lock')
                    .fontColor('#CDD6F4')
                    .fontSize(12)
                    .layoutWeight(1)
                  Button(this.biometricLock ? 'ON' : 'OFF', { type: ButtonType.Normal })
                    .height(24)
                    .padding({ left: 10, right: 10 })
                    .fontSize(10)
                    .fontFamily('monospace')
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.biometricLock ? '#11111B' : '#9399B2')
                    .backgroundColor(this.biometricLock ? '#A6E3A1' : '#161724')
                    .border({ width: 1, color: this.biometricLock ? '#A6E3A1' : '#2A2C3E', radius: 6 })
                    .onClick(() => {
                      this.biometricLock = !this.biometricLock;
                      if (this.hostStore) {
                        this.hostStore.setBiometricLock(this.biometricLock);
                      }
                      this.statusNotice = this.biometricLock
                        ? 'Biometric Lock enabled for HUKS keys'
                        : 'Biometric Lock disabled';
                    })
                }
                .width('100%')

                Row() {
                  Text('Kitty Keyboard (CSI-u)')
                    .fontColor('#CDD6F4')
                    .fontSize(12)
                    .layoutWeight(1)
                  Button(this.kittyKeyboard ? 'ON' : 'OFF', { type: ButtonType.Normal })
                    .height(24)
                    .padding({ left: 10, right: 10 })
                    .fontSize(10)
                    .fontFamily('monospace')
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.kittyKeyboard ? '#11111B' : '#9399B2')
                    .backgroundColor(this.kittyKeyboard ? '#89B4FA' : '#161724')
                    .border({ width: 1, color: this.kittyKeyboard ? '#89B4FA' : '#2A2C3E', radius: 6 })
                    .onClick(() => {
                      this.kittyKeyboard = !this.kittyKeyboard;
                    })
                }
                .width('100%')

                Row() {
                  Text('Kitty Graphics Protocol')
                    .fontColor('#CDD6F4')
                    .fontSize(12)
                    .layoutWeight(1)
                  Button('Img Demo', { type: ButtonType.Normal })
                    .height(24)
                    .padding({ left: 10, right: 10 })
                    .fontSize(10)
                    .fontFamily('monospace')
                    .fontColor('#BAC2DE')
                    .backgroundColor('#242638')
                    .border({ width: 1, color: '#34374E', radius: 6 })
                    .onClick(() => {
                      ohmykitty.demoKittyImage();
                      this.showConnectBar = false;
                    })
                }
                .width('100%')
              }
              .width('100%')
              .padding(10)
              .backgroundColor('#1B1C2A')
              .border({ width: 1, color: '#282A3D', radius: 11 })
            }
          }
        }
        .width('100%')
        }
        .scrollable(ScrollDirection.Vertical)
        .scrollBar(BarState.Off)
        .width(this.isLandscape ? '74%' : '92%')
        .constraintSize({
          maxWidth: this.isLandscape ? 540 : 500,
          maxHeight: this.isLandscape ? Math.max(210, this.canvasHeightVp - 84) : Math.max(380, this.canvasHeightVp - 108)
        })
        .margin({ top: this.isLandscape ? 10 : 14 })
        .padding(this.isLandscape ? 11 : 14)
        .backgroundColor('#F513141F')
        .border({ width: 1, color: '#2D3045', radius: 18 })
        .shadow({ radius: 28, color: '#99000000', offsetX: 0, offsetY: 10 })
      }

      // SFTP Remote File Preview & Quick-Edit Modal (with Markdown & LaTeX Rich Reader)
      if (this.sftpPreviewPath.length > 0) {
        Column({ space: 8 }) {
          Row({ space: 5 }) {
            Text(this.sftpPreviewPath)
              .fontColor('#F9E2AF')
              .fontSize(11)
              .fontFamily('monospace')
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)

            if (this.sftpPreviewKind !== 'text') {
              Button(this.sftpPreviewEditMode ? 'Read' : 'Edit', { type: ButtonType.Normal, stateEffect: false })
                .height(26)
                .padding({ left: 8, right: 8 })
                .fontSize(10)
                .fontWeight(FontWeight.Medium)
                .fontColor('#11111B')
                .backgroundColor(this.sftpPreviewKind === 'latex' ? '#CBA6F7' : '#94E2D5')
                .borderRadius(6)
                .onClick(() => {
                  if (this.sftpPreviewEditMode) {
                    this.sftpDocBlocks = this.parseRichDocBlocks(this.sftpPreviewContent, this.sftpPreviewKind);
                  }
                  this.sftpPreviewEditMode = !this.sftpPreviewEditMode;
                })
            }

            Button('Native', { type: ButtonType.Normal, stateEffect: false })
              .height(26)
              .padding({ left: 7, right: 7 })
              .fontSize(10)
              .fontColor('#E2E8F8')
              .backgroundColor('#242638')
              .border({ width: 1, color: '#34374E', radius: 6 })
              .onClick(() => {
                const name = this.sftpPreviewPath.split('/').pop() ?? 'file.txt';
                this.openNativePreview(this.sftpPreviewPath, name, 'text/plain');
              })

            Button('Save', { type: ButtonType.Normal, stateEffect: false })
              .height(26)
              .padding({ left: 8, right: 8 })
              .fontSize(10)
              .fontColor('#11111B')
              .backgroundColor('#A6E3A1')
              .borderRadius(6)
              .onClick(() => this.savePreviewFileToServer())

            Button('Down', { type: ButtonType.Normal, stateEffect: false })
              .height(26)
              .padding({ left: 8, right: 8 })
              .fontSize(10)
              .fontColor('#11111B')
              .backgroundColor('#89B4FA')
              .borderRadius(6)
              .onClick(() => this.downloadPreviewFile())

            Button('✕', { type: ButtonType.Normal, stateEffect: false })
              .height(26)
              .width(26)
              .fontSize(11)
              .fontColor('#CDD6F4')
              .backgroundColor('#313244')
              .borderRadius(6)
              .onClick(() => {
                this.sftpPreviewPath = '';
                this.sftpPreviewContent = '';
                this.sftpDocBlocks = [];
              })
          }

          if (!this.sftpPreviewEditMode && this.sftpPreviewKind !== 'text') {
            Scroll() {
              Column({ space: 7 }) {
                ForEach(this.sftpDocBlocks, (blk: RichDocBlock) => {
                  if (blk.kind === 'h1') {
                    Text(blk.text)
                      .fontColor('#CBA6F7')
                      .fontSize(16)
                      .fontWeight(FontWeight.Bold)
                      .width('100%')
                      .padding({ top: 4 })
                  } else if (blk.kind === 'h2') {
                    Text(blk.text)
                      .fontColor('#89B4FA')
                      .fontSize(14)
                      .fontWeight(FontWeight.Bold)
                      .width('100%')
                      .padding({ top: 3 })
                  } else if (blk.kind === 'h3') {
                    Text(blk.text)
                      .fontColor('#94E2D5')
                      .fontSize(13)
                      .fontWeight(FontWeight.Medium)
                      .width('100%')
                  } else if (blk.kind === 'meta') {
                    Text(blk.text)
                      .fontColor('#A6ADC8')
                      .fontSize(11)
                      .fontStyle(FontStyle.Italic)
                      .width('100%')
                  } else if (blk.kind === 'math') {
                    Text(blk.text)
                      .fontColor('#F9E2AF')
                      .fontSize(12)
                      .fontFamily('monospace')
                      .width('100%')
                      .padding(9)
                      .backgroundColor('#161626')
                      .border({ width: 1, color: '#453C5C', radius: 7 })
                  } else if (blk.kind === 'code') {
                    Text(blk.text)
                      .fontColor('#A6E3A1')
                      .fontSize(11)
                      .fontFamily('monospace')
                      .width('100%')
                      .padding(9)
                      .backgroundColor('#11111B')
                      .border({ width: 1, color: '#2A2C3E', radius: 7 })
                  } else if (blk.kind === 'quote') {
                    Text(blk.text)
                      .fontColor('#BAC2DE')
                      .fontSize(12)
                      .fontStyle(FontStyle.Italic)
                      .width('100%')
                      .padding({ left: 10, top: 4, bottom: 4 })
                      .border({ width: { left: 3 }, color: '#89B4FA' })
                  } else if (blk.kind === 'bullet') {
                    Text(blk.text)
                      .fontColor('#CDD6F4')
                      .fontSize(12)
                      .width('100%')
                      .padding({ left: 8 })
                  } else {
                    Text(blk.text)
                      .fontColor('#CDD6F4')
                      .fontSize(12)
                      .lineHeight(18)
                      .width('100%')
                  }
                })
              }
              .width('100%')
              .padding(8)
            }
            .width('100%')
            .height(this.isLandscape ? Math.max(180, this.canvasHeightVp - 120) : 320)
            .backgroundColor('#131420')
            .border({ width: 1, color: '#2A2C3E', radius: 8 })
          } else {
            TextArea({ text: this.sftpPreviewContent })
              .width('100%')
              .height(this.isLandscape ? Math.max(180, this.canvasHeightVp - 120) : 320)
              .fontSize(11)
              .fontFamily('monospace')
              .fontColor('#CDD6F4')
              .backgroundColor('#11111B')
              .border({ width: 1, color: '#313244', radius: 6 })
              .onChange((v) => { this.sftpPreviewContent = v; })
          }
        }
        .width(this.isLandscape ? '84%' : '94%')
        .constraintSize({ maxWidth: 620 })
        .margin({ top: this.isLandscape ? 14 : 44 })
        .padding(12)
        .backgroundColor('#FA181825')
        .border({ width: 1.5, color: '#F9E2AF', radius: 12 })
        .shadow({ radius: 24, color: '#AA000000', offsetX: 0, offsetY: 8 })
      }

      // Custom kitty.conf Theme Importer Modal
      if (this.showKittyConfModal) {
        Column({ space: 8 }) {
          Row() {
            Text('Import kitty.conf Palette')
              .fontColor('#F5E0DC')
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .layoutWeight(1)
            Button('✕', { type: ButtonType.Normal })
              .height(24)
              .width(24)
              .fontSize(11)
              .fontColor('#CDD6F4')
              .backgroundColor('#313244')
              .borderRadius(5)
              .onClick(() => { this.showKittyConfModal = false; })
          }

          TextArea({
            placeholder: 'foreground #cdd6f4\nbackground #1e1e2e\ncursor #f5e0dc\ncolor0 #45475a\n...',
            text: this.customKittyConf
          })
            .width('100%')
            .height(160)
            .fontSize(11)
            .fontFamily('monospace')
            .fontColor('#CDD6F4')
            .placeholderColor('#6C7086')
            .backgroundColor('#11111B')
            .border({ width: 1, color: '#313244', radius: 6 })
            .onChange((v) => { this.customKittyConf = v; })

          Button('Apply kitty.conf Theme', { type: ButtonType.Normal })
            .width('100%')
            .height(34)
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor('#11111B')
            .backgroundColor('#F5E0DC')
            .borderRadius(6)
            .onClick(() => this.applyCustomKittyConf())
        }
        .width('90%')
        .constraintSize({ maxWidth: 480 })
        .margin({ top: 70 })
        .padding(12)
        .backgroundColor('#FA181825')
        .border({ width: 1.5, color: '#F5E0DC', radius: 12 })
        .shadow({ radius: 24, color: '#AA000000', offsetX: 0, offsetY: 8 })
      }

      // Local Multi-line Command & AI Prompt Editor (Sprint 1B)
      if (this.showCommandEditor) {
        CommandEditor({
          initialText: this.editorInitialText,
          lockedTabId: this.editorLockedTabId,
          lockedPaneIdx: this.editorLockedPaneIdx,
          lockedTargetLabel: this.editorLockedLabel,
          currentTabId: this.activeTabId,
          currentPaneIdx: this.activePaneIdx,
          currentTargetLabel: this.formatPaneTarget(this.activeTabId, this.activePaneIdx),
          draftMode: this.draftMode,
          isLandscape: this.isLandscape,
          canvasHeightVp: this.canvasHeightVp,
          onDraftChange: (nextText: string) => {
            if (this.draftStore) {
              const key = DraftStore.paneKey(this.editorLockedTabId, this.editorLockedPaneIdx);
              this.draftStore.saveDraft(key, nextText);
            }
          },
          onRelockToCurrent: () => {
            const pIdx = ohmykitty.activePaneIndex();
            this.activePaneIdx = pIdx;
            this.editorLockedTabId = this.activeTabId;
            this.editorLockedPaneIdx = pIdx;
            this.editorLockedLabel = this.formatPaneTarget(this.activeTabId, pIdx);
            this.showToast(`已切换发送目标：${this.editorLockedLabel}`);
          },
          onClose: () => {
            this.showCommandEditor = false;
          },
          onSend: (
            tabId: number,
            paneIdx: number,
            payload: string,
            appendEnter: boolean,
            mode: EditorInputMode
          ): boolean => {
            const useBracketed = mode === 'prompt' || (mode === 'command' && payload.includes('\n'));
            const ok = InputRouter.sendEditorContent(tabId, paneIdx, payload, appendEnter, useBracketed);
            if (ok) {
              if (this.draftStore) {
                this.draftStore.clearDraft(DraftStore.paneKey(tabId, paneIdx));
              }
              this.showCommandEditor = false;
              this.showToast(appendEnter ? `已发送至 ${this.editorLockedLabel}` : `已填入 ${this.editorLockedLabel}`);
            }
            return ok;
          }
        })
      }

      // Safe Paste Preview Modal (Multi-line / Long-text / Trailing-newline / Broadcast guard)
      if (this.pendingPasteText.length > 0) {
        PastePreview({
          initialText: this.pendingPasteText,
          broadcastActive: this.broadcastActive,
          hasSplitPanes: this.splitMode !== 'none',
          isLandscape: this.isLandscape,
          onCancel: () => {
            this.pendingPasteText = '';
          },
          onConfirm: (finalText: string, stripTrailing: boolean, broadcastAll: boolean) => {
            this.pendingPasteText = '';
            InputRouter.sendPaste(finalText, stripTrailing, broadcastAll);
          }
        })
      }

      // SSH TOFU Host Key Verification Security Modal
      if (this.pendingChallenge !== null) {
        Column({ space: 10 }) {
          Text(this.pendingChallenge.changed ? '⚠ HOST KEY CHANGED!' : 'Verify SSH Host Key (TOFU)')
            .fontColor(this.pendingChallenge.changed ? '#F38BA8' : '#F9E2AF')
            .fontSize(14)
            .fontWeight(FontWeight.Bold)
            .width('100%')

          Text(
            this.pendingChallenge.changed
              ? `WARNING: The host key for ${this.pendingChallenge.host}:${this.pendingChallenge.port} has CHANGED! This could indicate a MITM attack.`
              : `First time connecting to ${this.pendingChallenge.host}:${this.pendingChallenge.port}. Verify the server fingerprint:`
          )
            .fontColor('#CDD6F4')
            .fontSize(12)
            .width('100%')

          Text(`${this.pendingChallenge.keyType}\n${this.pendingChallenge.fingerprint}`)
            .fontColor('#94E2D5')
            .fontSize(11)
            .fontFamily('monospace')
            .width('100%')
            .padding(8)
            .backgroundColor('#11111B')
            .border({ width: 1, color: '#313244', radius: 6 })

          Row({ space: 10 }) {
            Button('Reject', { type: ButtonType.Normal })
              .layoutWeight(1)
              .height(34)
              .fontSize(12)
              .fontColor('#CDD6F4')
              .backgroundColor('#313244')
              .borderRadius(6)
              .onClick(() => this.respondTofu(false))

            Button('Trust & Save', { type: ButtonType.Normal })
              .layoutWeight(1)
              .height(34)
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor('#11111B')
              .backgroundColor(this.pendingChallenge.changed ? '#F38BA8' : '#A6E3A1')
              .borderRadius(6)
              .onClick(() => this.respondTofu(true))
          }
        }
        .width('90%')
        .constraintSize({ maxWidth: 480 })
        .margin({ top: 80 })
        .padding(14)
        .backgroundColor('#FA181825')
        .border({ width: 1.5, color: this.pendingChallenge.changed ? '#F38BA8' : '#F9E2AF', radius: 12 })
        .shadow({ radius: 24, color: '#AA000000', offsetX: 0, offsetY: 8 })
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#1E1E2E')
    .onAreaChange((_oldArea: Area, newArea: Area) => {
      const w = Number(newArea.width);
      const h = Number(newArea.height);
      if (w > 0) {
        this.canvasWidthVp = w;
      }
      if (h > 0) {
        this.canvasHeightVp = h;
      }
      if (w > 0 && h > 0) {
        const nextLand = w > h;
        if (nextLand !== this.isLandscape) {
          this.isLandscape = nextLand;
          if (this.hostStore) {
            this.hostStore.setLastLandscape(nextLand);
          }
        }
      }
    })
  }
}
