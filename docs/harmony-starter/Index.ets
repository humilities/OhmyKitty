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
  ProtocolType,
  TmuxConnectMode
} from '../model/HostStore';
import { KeyVault } from '../model/KeyVault';
import { CtrlMode, InputRouter } from '../services/InputRouter';
import { DraftStorageMode, DraftStore } from '../services/DraftStore';
import { AiAlertItem, AiAlertKind, AiNotifier } from '../services/AiNotifier';
import { PastePreview } from '../components/input/PastePreview';
import { CommandEditor, EditorInputMode } from '../components/input/CommandEditor';
import { BroadcastBanner } from '../components/session/BroadcastBanner';
import { EnvironmentBadge } from '../components/session/EnvironmentBadge';
import { ConnectionBanner } from '../components/session/ConnectionBanner';
import { RecoverySheet } from '../components/session/RecoverySheet';
import { OnboardingSheet } from '../components/session/OnboardingSheet';
import { TmuxInspectResponse, TmuxPanel } from '../components/session/TmuxPanel';
import { AiPanel } from '../components/session/AiPanel';
import { AiAlertBanner } from '../components/session/AiAlertBanner';
import { FileBrowser } from '../components/sftp/FileBrowser';
import { FileEditor, SftpDocKind } from '../components/sftp/FileEditor';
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
  kind?: string;
  title?: string;
  body?: string;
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
  path?: string;
}

interface DetectedTargetResponse {
  kind: 'url' | 'path';
  url?: string;
  path?: string;
  resolvedPath?: string;
  line?: number;
  col?: number;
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
  size?: number;
  mtime?: number;
  hash?: string;
  readOnly?: boolean;
  error?: string;
}

interface SftpTransferResponse {
  ok: boolean;
  bytes?: number;
  error?: string;
}

type DrawerTab = 'hosts' | 'ai' | 'tmux' | 'sftp' | 'snippets' | 'forward' | 'style';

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
  @State tmuxMode: TmuxConnectMode = 'none';
  @State tmuxSessionName: string = '';
  @State tmuxProtectDesktop: boolean = true;
  @State tmuxRefreshSeq: number = 0;
  @State aiRefreshSeq: number = 0;
  @State aiNotifyEnabled: boolean = true;
  @State activeAiAlert: AiAlertItem | null = null;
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
  @State editorInitialMode: EditorInputMode = 'prompt';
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

  // SFTP browser & conflict-safe editor state (Sprint 2B)
  @State sftpPath: string = '.';
  @State sftpEntries: SftpEntryInfo[] = [];
  @State sftpBusy: boolean = false;
  @State sftpPreviewPath: string = '';
  @State sftpPreviewContent: string = '';
  @State sftpPreviewMtime: number = 0;
  @State sftpPreviewHash: string = '';
  @State sftpPreviewReadOnly: boolean = false;
  @State sftpPreviewKind: SftpDocKind = 'text';
  @State sftpRecoveredDraft: string = '';
  @State sftpJumpLine: number = 0;
  @State activeCwd: string = '';
  @State pendingPathTarget: DetectedTargetResponse | null = null;
  @State showOnboarding: boolean = false;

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
        this.tmuxProtectDesktop = this.hostStore.getTmuxProtectDesktop();
        this.aiNotifyEnabled = this.hostStore.getAiNotifyEnabled();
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
        if (!this.showRecoverySheet && !this.hostStore.hasSeenOnboarding() && this.savedHosts.length === 0) {
          this.showOnboarding = true;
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
              const kind: AiAlertKind =
                ev.kind === 'waiting_input' ? 'waiting_input' :
                (ev.kind === 'completed' ? 'completed' : 'info');
              if (kind === 'waiting_input' || kind === 'completed') {
                const alertTitle = (ev.title && ev.title.length > 0)
                  ? ev.title
                  : (kind === 'waiting_input' ? 'AI 等待确认' : 'AI 任务已完成');
                const alertBody = (ev.body && ev.body.length > 0) ? ev.body : ev.msg;
                this.triggerAiAlert(kind, alertTitle, alertBody, 'osc99', ev.tabId ?? this.activeTabId);
              } else {
                this.showToast(ev.msg);
              }
            } else if (ev.type === 'split') {
              const mode: SplitDirection =
                ev.mode === 'h' ? 'h' : (ev.mode === 'v' ? 'v' : 'none');
              const ratio = typeof ev.ratio === 'number' ? ev.ratio : 0.5;
              this.updateActiveTabSplit(mode, ratio);
            } else if (ev.type === 'unread' && typeof ev.lines === 'number') {
              this.unreadOutputLines = ev.lines;
            } else if (ev.type === 'cwd' && typeof ev.path === 'string') {
              this.activeCwd = ev.path;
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
                if (!ev.reconnected || proto === 'ssh') {
                  this.handlePostConnectTmux(tid);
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

  private triggerAiAlert(
    kind: AiAlertKind,
    title: string,
    body: string,
    source: 'osc99' | 'heuristic',
    tabId: number
  ): void {
    this.activeAiAlert = {
      id: Date.now(),
      kind: kind,
      title: title,
      body: body,
      source: source,
      tabId: tabId,
    };
    if (this.aiNotifyEnabled) {
      AiNotifier.publish(kind, title, body);
    }
  }

  private async toggleAiNotifications(enabled: boolean): Promise<void> {
    if (enabled) {
      await AiNotifier.requestPermission(this.hostContext);
    }
    this.aiNotifyEnabled = enabled;
    if (this.hostStore) {
      this.hostStore.setAiNotifyEnabled(enabled);
    }
    this.showToast(enabled ? 'AI 等待输入/完成通知已开启' : 'AI 系统通知已关闭');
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

  private async openCommandEditor(
    appendSnippet: string = '',
    modeOverride: EditorInputMode = 'prompt'
  ): Promise<void> {
    const tabId = this.activeTabId;
    const paneIdx = ohmykitty.activePaneIndex();
    this.activePaneIdx = paneIdx;
    this.editorLockedTabId = tabId;
    this.editorLockedPaneIdx = paneIdx;
    this.editorLockedLabel = this.formatPaneTarget(tabId, paneIdx);
    const key = DraftStore.paneKey(tabId, paneIdx);
    const saved = this.draftStore ? await this.draftStore.loadDraft(key) : '';
    if (appendSnippet.length > 0) {
      this.editorInitialText = saved.length > 0 ? `${saved}\n${appendSnippet}` : appendSnippet;
    } else {
      this.editorInitialText = saved;
    }
    this.editorInitialMode = modeOverride;
    this.showConnectBar = false;
    this.hideKeyboard();
    this.showCommandEditor = true;
  }

  private shellQuotePath(rawPath: string): string {
    return `'${rawPath.replace(/'/g, "'\\''")}'`;
  }

  private openTerminalAtDir(dirPath: string): void {
    const clean = dirPath.trim();
    if (!clean) {
      return;
    }
    ohmykitty.sendInput(`cd ${this.shellQuotePath(clean)}\r`);
    this.showConnectBar = false;
    this.pendingPathTarget = null;
    this.showToast(`终端已切换至 ${clean}`);
  }

  private insertPathIntoTerminal(fullPath: string): void {
    const clean = fullPath.trim();
    if (!clean) {
      return;
    }
    const quoted = /[\s"'$`\\()&|;<>]/.test(clean) ? this.shellQuotePath(clean) : clean;
    ohmykitty.sendInput(`${quoted} `);
    this.showConnectBar = false;
    this.pendingPathTarget = null;
    this.showToast('已插入路径到终端');
  }

  private resolveTargetFullPath(target: DetectedTargetResponse): string {
    const resolved = (target.resolvedPath ?? '').trim();
    const raw = (target.path ?? '').trim();
    if (resolved.startsWith('/')) {
      return resolved;
    }
    if (this.activeCwd.startsWith('/')) {
      return this.joinRemotePath(this.activeCwd, resolved || raw);
    }
    if (this.sftpPath.startsWith('/')) {
      return this.joinRemotePath(this.sftpPath, resolved || raw);
    }
    return resolved || raw;
  }

  private async openRemotePathInSftp(fullPath: string, jumpLine: number): Promise<void> {
    this.pendingPathTarget = null;
    if (this.activeConnState !== 'connected') {
      this.showToast('请先连接 SSH/Mosh 主机以预览远端文件');
      return;
    }
    const baseName = fullPath.split('/').pop() ?? fullPath;
    const ext = this.fileExtension(baseName);
    const nativeMime = this.nativePreviewMimeType(ext);
    if (nativeMime.length > 0) {
      this.openNativePreview(fullPath, baseName, nativeMime);
      return;
    }
    this.sftpBusy = true;
    try {
      const raw = ohmykitty.sftpReadFile(fullPath);
      const res = JSON.parse(raw) as SftpReadResponse;
      if (res.ok) {
        const content = res.content ?? '';
        const kind: SftpDocKind =
          (ext === 'md' || ext === 'markdown') ? 'markdown' :
          (ext === 'tex' || ext === 'latex') ? 'latex' : 'text';
        const draftKey = this.sftpDraftKeyFor(fullPath);
        const draft = this.draftStore ? await this.draftStore.loadDraft(draftKey) : '';
        this.sftpPreviewContent = content;
        this.sftpPreviewMtime = res.mtime ?? 0;
        this.sftpPreviewHash = res.hash ?? '';
        this.sftpPreviewReadOnly = res.readOnly === true;
        this.sftpPreviewKind = kind;
        this.sftpRecoveredDraft = draft;
        this.sftpJumpLine = jumpLine;
        this.sftpPreviewPath = fullPath;
        this.sftpBusy = false;
        return;
      }
      // If reading as a file failed, try opening it as a remote directory in SFTP!
      const dirRaw = ohmykitty.sftpListDir(fullPath);
      const dirRes = JSON.parse(dirRaw) as SftpListResponse;
      if (dirRes.ok) {
        this.sftpPath = dirRes.path ?? fullPath;
        this.sftpEntries = dirRes.entries ?? [];
        this.drawerTab = 'sftp';
        this.showConnectBar = true;
      } else {
        this.showToast(`无法打开 ${fullPath}（文件不存在或无权限）`);
      }
    } catch (_) {
      this.showToast('远端路径打开失败');
    }
    this.sftpBusy = false;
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

  private sftpDraftKeyFor(remotePath: string): string {
    const active = this.activeTab();
    const host = active?.lastHost?.host ?? 'local';
    const user = active?.lastHost?.username ?? 'user';
    return DraftStore.sftpKey(host, user, remotePath);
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

  private async openSftpEntry(entry: SftpEntryInfo): Promise<void> {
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
        const draftKey = this.sftpDraftKeyFor(full);
        const draft = this.draftStore ? await this.draftStore.loadDraft(draftKey) : '';
        this.sftpPreviewContent = content;
        this.sftpPreviewMtime = res.mtime ?? 0;
        this.sftpPreviewHash = res.hash ?? '';
        this.sftpPreviewReadOnly = res.readOnly === true;
        this.sftpPreviewKind = kind;
        this.sftpRecoveredDraft = draft;
        this.sftpJumpLine = 0;
        this.sftpPreviewPath = full;
      } else {
        this.statusNotice = res.error ?? 'SFTP 读取失败';
      }
    } catch (_) {
      this.statusNotice = 'SFTP 预览失败';
    }
    this.sftpBusy = false;
  }

  private downloadPreviewFile(pathOverride?: string): void {
    const targetPath = pathOverride ?? this.sftpPreviewPath;
    if (!targetPath || !this.hostContext) {
      return;
    }
    const baseName = targetPath.split('/').pop() ?? 'download.txt';
    const localDest = `${this.hostContext.filesDir}/${baseName}`;
    try {
      const raw = ohmykitty.sftpDownloadFile(targetPath, localDest);
      const res = JSON.parse(raw) as SftpTransferResponse;
      if (res.ok) {
        this.showToast(`已下载 ${baseName} (${res.bytes ?? 0}B)`);
      } else {
        this.statusNotice = res.error ?? '下载失败';
      }
    } catch (_) {
      this.statusNotice = '下载失败';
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

  private handlePostConnectTmux(tabId: number): void {
    const tab = this.tabs.find((t) => t.id === tabId);
    const host = tab?.lastHost;
    if (!host || !host.tmuxMode || host.tmuxMode === 'none') {
      return;
    }
    if (host.tmuxMode === 'ask') {
      if (tabId === this.activeTabId) {
        this.drawerTab = 'tmux';
        this.showConnectBar = true;
        this.tmuxRefreshSeq += 1;
      }
      return;
    }
    // tmuxMode === 'auto': wait briefly for shell startup, then inspect & desktop-safely attach
    setTimeout(() => {
      if (tabId !== this.activeTabId) {
        return;
      }
      try {
        const raw = ohmykitty.tmuxInspect();
        const res = JSON.parse(raw) as TmuxInspectResponse;
        if (!res.ok) {
          return;
        }
        if (!res.available) {
          this.showToast('远端未安装 tmux，已保持普通 Shell');
          return;
        }
        const preferred = (host.tmuxSession ?? '').trim();
        const sessions = res.sessions ?? [];
        let target = preferred;
        if (!target) {
          target = sessions.length > 0 ? sessions[0].name : 'main';
        }
        const exists = sessions.some((s) => s.name === target);
        if (!exists) {
          ohmykitty.tmuxCreateSession(target);
        }
        ohmykitty.tmuxAttachSession(target, false, this.tmuxProtectDesktop, undefined);
        this.showToast(`已自动接入 tmux: ${target}`);
      } catch (_) {
        // ignore transient auto-attach error; user can open tmux tab anytime
      }
    }, 320);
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
      tmuxMode: this.tmuxMode,
      tmuxSession: this.tmuxSessionName.trim() || undefined,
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
    this.tmuxMode = 'none';
    this.tmuxSessionName = '';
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
            // Double-tap a URL (open browser), file/error path:line (preview/jump/AI), or SGR double-click in Neovim!
            TapGesture({ count: 2 })
              .onAction((event: GestureEvent) => {
                const finger = event.fingerList && event.fingerList.length > 0 ? event.fingerList[0] : undefined;
                if (finger) {
                  const xPx = this.getUIContext().vp2px(finger.localX);
                  const yPx = this.getUIContext().vp2px(finger.localY);
                  const rawTarget = ohmykitty.detectTargetAt(xPx, yPx);
                  if (rawTarget.length > 0) {
                    try {
                      const target = JSON.parse(rawTarget) as DetectedTargetResponse;
                      if (target.kind === 'url' && target.url) {
                        this.openExternalUrl(target.url);
                        return;
                      }
                      if (target.kind === 'path' && target.path) {
                        this.pendingPathTarget = target;
                        this.hideKeyboard();
                        return;
                      }
                    } catch (_) {
                      // fallback below
                    }
                  }
                  if (ohmykitty.sendMouseTap(xPx, yPx, true)) {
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

      // Actionable AI Waiting-for-Input / Task-Completed Alert Banner (Sprint 3C)
      if (this.activeAiAlert !== null && !this.showCommandEditor) {
        AiAlertBanner({
          alert: this.activeAiAlert,
          topOffsetVp: this.broadcastActive ? 54 : (this.searchBarVisible ? 84 : 10),
          onOpenPrompt: () => {
            const targetTab = this.activeAiAlert?.tabId ?? this.activeTabId;
            this.activeAiAlert = null;
            if (targetTab !== this.activeTabId) {
              this.onSwitchTab(targetTab);
            }
            this.openCommandEditor('', 'prompt');
          },
          onFocusTab: (tid: number) => {
            this.activeAiAlert = null;
            this.showConnectBar = false;
            if (tid !== this.activeTabId) {
              this.onSwitchTab(tid);
            }
          },
          onDismiss: () => {
            this.activeAiAlert = null;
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

            if (this.activeCwd.length > 0) {
              Button(`📁 ${this.activeCwd.split('/').pop() || '/'}`, {
                type: ButtonType.Normal,
                stateEffect: false
              })
                .height(26)
                .padding({ left: 7, right: 7 })
                .fontSize(10)
                .fontFamily('monospace')
                .fontColor('#94E2D5')
                .backgroundColor('#18292E')
                .border({ width: 1, color: '#2F555D', radius: 7 })
                .onClick(() => {
                  this.drawerTab = 'sftp';
                  this.loadSftpDir(this.activeCwd);
                })
            }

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

            Button($r('app.string.btn_copy'), { type: ButtonType.Normal, stateEffect: false })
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
              Button($r('app.string.btn_disc'), { type: ButtonType.Normal, stateEffect: false })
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

          // ZONE 3: Unified Segmented Control (5 localized tabs, zero white press flash)
          Row({ space: 2 }) {
            Button($r('app.string.tab_hosts'), { type: ButtonType.Normal, stateEffect: false })
              .layoutWeight(1)
              .height(28)
              .padding(0)
              .fontSize(10)
              .fontWeight(this.drawerTab === 'hosts' ? FontWeight.Medium : FontWeight.Normal)
              .fontColor(this.drawerTab === 'hosts' ? '#E2E8F8' : '#7F849C')
              .backgroundColor(this.drawerTab === 'hosts' ? '#2A2D42' : Color.Transparent)
              .borderRadius(8)
              .animation({ duration: 120, curve: Curve.EaseOut })
              .onClick(() => { this.drawerTab = 'hosts'; })

            Button($r('app.string.tab_ai'), { type: ButtonType.Normal, stateEffect: false })
              .layoutWeight(1)
              .height(28)
              .padding(0)
              .fontSize(10)
              .fontWeight(this.drawerTab === 'ai' ? FontWeight.Medium : FontWeight.Normal)
              .fontColor(this.drawerTab === 'ai' ? '#CBA6F7' : '#7F849C')
              .backgroundColor(this.drawerTab === 'ai' ? '#2A223D' : Color.Transparent)
              .borderRadius(8)
              .animation({ duration: 120, curve: Curve.EaseOut })
              .onClick(() => {
                this.drawerTab = 'ai';
                this.aiRefreshSeq += 1;
              })

            Button($r('app.string.tab_tmux'), { type: ButtonType.Normal, stateEffect: false })
              .layoutWeight(1)
              .height(28)
              .padding(0)
              .fontSize(10)
              .fontWeight(this.drawerTab === 'tmux' ? FontWeight.Medium : FontWeight.Normal)
              .fontColor(this.drawerTab === 'tmux' ? '#94E2D5' : '#7F849C')
              .backgroundColor(this.drawerTab === 'tmux' ? '#22363A' : Color.Transparent)
              .borderRadius(8)
              .animation({ duration: 120, curve: Curve.EaseOut })
              .onClick(() => {
                this.drawerTab = 'tmux';
                this.tmuxRefreshSeq += 1;
              })

            Button($r('app.string.tab_sftp'), { type: ButtonType.Normal, stateEffect: false })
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
                const cwd = this.activeCwd || ohmykitty.getActiveCwd();
                if (cwd.length > 0 && cwd !== this.activeCwd) {
                  this.activeCwd = cwd;
                }
                if (cwd.length > 0 && (this.sftpEntries.length === 0 || this.sftpPath === '.')) {
                  this.loadSftpDir(cwd);
                } else if (this.sftpEntries.length === 0) {
                  this.loadSftpDir(this.sftpPath);
                }
              })

            Button($r('app.string.tab_snippets'), { type: ButtonType.Normal, stateEffect: false })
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

            Button($r('app.string.tab_forward'), { type: ButtonType.Normal, stateEffect: false })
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

            Button($r('app.string.tab_style'), { type: ButtonType.Normal, stateEffect: false })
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
                  Button(this.showAddForm ? $r('app.string.btn_saved_list') : $r('app.string.btn_new_host'), { type: ButtonType.Normal })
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
                            if (item.tmuxMode && item.tmuxMode !== 'none') {
                              Text(item.tmuxMode === 'auto' ? '+TMUX' : 'TMUX?')
                                .fontColor('#CBA6F7')
                                .fontSize(9)
                                .fontFamily('monospace')
                                .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                                .backgroundColor('#221E33')
                                .borderRadius(4)
                            }
                          }
                          Text(`${item.username}@${item.host}:${item.port} · ${item.authType === 'key' ? 'Key' : 'Pass'}`)
                            .fontColor('#7F849C')
                            .fontSize(11)
                            .fontFamily('monospace')
                        }
                        .alignItems(HorizontalAlign.Start)
                        .layoutWeight(1)

                        Button($r('app.string.btn_connect'), { type: ButtonType.Normal })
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

                  // Row 1.6: tmux connection mode (None / Auto-Attach / Ask Panel)
                  Row({ space: 2 }) {
                    ForEach(['none', 'auto', 'ask'] as TmuxConnectMode[], (tm: TmuxConnectMode) => {
                      Button(
                        tm === 'none' ? '普通 Shell' : (tm === 'auto' ? '+tmux 自动接入' : '+tmux 弹出选单'),
                        { type: ButtonType.Normal, stateEffect: false }
                      )
                        .layoutWeight(1)
                        .height(26)
                        .padding(0)
                        .fontSize(10)
                        .fontWeight(this.tmuxMode === tm ? FontWeight.Medium : FontWeight.Normal)
                        .fontColor(this.tmuxMode === tm ? '#94E2D5' : '#7F849C')
                        .backgroundColor(this.tmuxMode === tm ? '#22363A' : Color.Transparent)
                        .borderRadius(7)
                        .onClick(() => { this.tmuxMode = tm; })
                    })
                  }
                  .width('100%')
                  .padding(3)
                  .backgroundColor('#11121B')
                  .border({ width: 1, color: '#26283A', radius: 9 })

                  if (this.tmuxMode === 'auto') {
                    TextInput({ placeholder: '默认 tmux 会话名（留空接入首个或新建 main）', text: this.tmuxSessionName })
                      .width('100%')
                      .height(34)
                      .fontSize(12)
                      .fontColor('#E2E8F8')
                      .placeholderColor('#6C7086')
                      .backgroundColor('#161724')
                      .border({ width: 1, color: '#2A2C3E', radius: 9 })
                      .onChange((v) => { this.tmuxSessionName = v; })
                  }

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

          // TAB 2: AI WORKBENCH MVP (Sprint 3C: Sessions + 1-tap Enter + Prompt + Alerts)
          if (this.drawerTab === 'ai') {
            AiPanel({
              isRemoteConnected: this.activeConnState === 'connected',
              hostLabel: this.activeTabLabel(),
              activeCwd: this.activeCwd,
              protectDesktopSize: this.tmuxProtectDesktop,
              notificationsEnabled: this.aiNotifyEnabled,
              refreshTrigger: this.aiRefreshSeq,
              onToggleNotifications: (enabled: boolean) => {
                this.toggleAiNotifications(enabled);
              },
              onEnteredSession: (label: string, readOnly: boolean, openPromptAfter: boolean) => {
                this.showConnectBar = false;
                this.showToast(
                  readOnly ? `只读旁观 ${label}` : `已进入 ${label}`
                );
                if (openPromptAfter) {
                  setTimeout(() => {
                    this.openCommandEditor('', 'prompt');
                  }, 220);
                }
              },
              onOpenPromptOnly: () => {
                this.openCommandEditor('', 'prompt');
              },
              onDetectedWaitingOrDone: (kind: 'waiting_input' | 'completed', title: string, body: string) => {
                this.triggerAiAlert(kind, title, body, 'heuristic', this.activeTabId);
              },
              onCopyHook: (snippet: string) => {
                this.copyTextToClipboard(snippet, '已复制 OSC 99 Hook 命令');
              },
              onToast: (msg: string) => this.showToast(msg),
            })
          }

          // TAB 3: TMUX GRAPHICAL SESSION MANAGER (Sprint 3A)
          if (this.drawerTab === 'tmux') {
            TmuxPanel({
              isRemoteConnected: this.activeConnState === 'connected',
              hostLabel: this.activeTabLabel(),
              protectDesktopSize: this.tmuxProtectDesktop,
              refreshTrigger: this.tmuxRefreshSeq,
              onToggleProtectDesktop: (enabled: boolean) => {
                this.tmuxProtectDesktop = enabled;
                if (this.hostStore) {
                  this.hostStore.setTmuxProtectDesktop(enabled);
                }
                this.showToast(enabled ? '已开启桌面尺寸保护' : '已关闭桌面尺寸保护');
              },
              onAttached: (sessionName: string, readOnly: boolean) => {
                this.showConnectBar = false;
                this.showToast(
                  readOnly
                    ? `已只读观察 tmux: ${sessionName}（不影响桌面端尺寸）`
                    : `已接入 tmux: ${sessionName}`
                );
              },
              onCopyInstallCmd: (cmd: string) => {
                this.copyTextToClipboard(cmd, '已复制 tmux 安装命令');
              },
              onToast: (msg: string) => this.showToast(msg),
            })
          }

          // TAB 3: SFTP REMOTE FILE BROWSER (Modular FileBrowser with OSC 7 & Bidirectional Actions)
          if (this.drawerTab === 'sftp') {
            FileBrowser({
              currentPath: this.sftpPath,
              terminalCwd: this.activeCwd,
              entries: this.sftpEntries,
              busy: this.sftpBusy,
              isRemoteConnected: this.activeConnState === 'connected',
              onNavigate: (path: string) => this.loadSftpDir(path),
              onOpenEntry: (entry: SftpEntryInfo) => {
                this.openSftpEntry(entry);
              },
              onOpenTerminalHere: (dirPath: string) => this.openTerminalAtDir(dirPath),
              onCopyPath: (fullPath: string) => this.copyTextToClipboard(fullPath, '已复制远端完整路径'),
              onInsertToTerminal: (fullPath: string) => this.insertPathIntoTerminal(fullPath),
              onInsertToAiEditor: (fullPath: string) => {
                this.openCommandEditor(`@${fullPath} `, 'prompt');
              },
              onDownloadFile: (fullPath: string) => this.downloadPreviewFile(fullPath),
            })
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
                  Button($r('app.string.btn_open_guide'), { type: ButtonType.Normal, stateEffect: false })
                    .height(24)
                    .padding({ left: 8, right: 8 })
                    .margin({ right: 6 })
                    .fontSize(10)
                    .fontColor('#CBA6F7')
                    .backgroundColor('#242038')
                    .border({ width: 1, color: '#453C5C', radius: 6 })
                    .onClick(() => {
                      this.showConnectBar = false;
                      this.showOnboarding = true;
                    })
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

      // First-Launch Onboarding & Beginner FAQ Guide (Sprint 2B)
      if (this.showOnboarding && !this.showConnectBar) {
        OnboardingSheet({
          isLandscape: this.isLandscape,
          onAddFirstHost: () => {
            this.showOnboarding = false;
            if (this.hostStore) {
              this.hostStore.markOnboardingSeen();
            }
            this.drawerTab = 'hosts';
            this.showAddForm = true;
            this.showConnectBar = true;
          },
          onRunDemo: () => {
            this.showOnboarding = false;
            if (this.hostStore) {
              this.hostStore.markOnboardingSeen();
            }
            ohmykitty.sendInput('fastfetch\r');
          },
          onDismiss: () => {
            this.showOnboarding = false;
            if (this.hostStore) {
              this.hostStore.markOnboardingSeen();
            }
          }
        })
      }

      // Conflict-Safe SFTP File Editor & Markdown/LaTeX Reader (Sprint 2B)
      if (this.sftpPreviewPath.length > 0) {
        FileEditor({
          remotePath: this.sftpPreviewPath,
          initialContent: this.sftpPreviewContent,
          initialMtime: this.sftpPreviewMtime,
          initialHash: this.sftpPreviewHash,
          readOnly: this.sftpPreviewReadOnly,
          docKind: this.sftpPreviewKind,
          recoveredDraft: this.sftpRecoveredDraft,
          jumpToLine: this.sftpJumpLine,
          isLandscape: this.isLandscape,
          canvasHeightVp: this.canvasHeightVp,
          onDraftSave: (text: string) => {
            if (this.draftStore) {
              this.draftStore.saveDraft(this.sftpDraftKeyFor(this.sftpPreviewPath), text);
            }
          },
          onDraftClear: () => {
            if (this.draftStore) {
              this.draftStore.clearDraft(this.sftpDraftKeyFor(this.sftpPreviewPath));
            }
          },
          onDownload: (path: string) => {
            this.downloadPreviewFile(path);
          },
          onOpenNative: (path: string) => {
            const name = path.split('/').pop() ?? 'file.txt';
            this.openNativePreview(path, name, 'text/plain');
          },
          onAskAiLine: (promptText: string) => {
            this.sftpPreviewPath = '';
            this.sftpJumpLine = 0;
            this.openCommandEditor(promptText, 'prompt');
          },
          onToast: (msg: string) => {
            this.showToast(msg);
          },
          onClose: () => {
            this.sftpPreviewPath = '';
            this.sftpPreviewContent = '';
            this.sftpRecoveredDraft = '';
            this.sftpJumpLine = 0;
          }
        })
      }

      // Terminal Path / Compiler Error Line Quick Action Card (Sprint 3B)
      if (this.pendingPathTarget !== null) {
        Column({ space: 10 }) {
          Row({ space: 6 }) {
            Text(
              (this.pendingPathTarget.line ?? 0) > 0
                ? `🎯 检测到报错路径 · 第 ${this.pendingPathTarget.line} 行`
                : '📄 检测到终端文件路径'
            )
              .fontColor((this.pendingPathTarget.line ?? 0) > 0 ? '#FAB387' : '#94E2D5')
              .fontSize(12)
              .fontWeight(FontWeight.Bold)
              .layoutWeight(1)
            Button('✕', { type: ButtonType.Normal, stateEffect: false })
              .width(24)
              .height(24)
              .padding(0)
              .fontSize(11)
              .fontColor('#9399B2')
              .backgroundColor('#242638')
              .borderRadius(6)
              .onClick(() => {
                this.pendingPathTarget = null;
              })
          }
          .width('100%')

          Text(
            `${this.resolveTargetFullPath(this.pendingPathTarget)}${(this.pendingPathTarget.line ?? 0) > 0 ? `:${this.pendingPathTarget.line}` : ''}`
          )
            .fontColor('#E2E8F8')
            .fontSize(11)
            .fontFamily('monospace')
            .width('100%')
            .padding(8)
            .backgroundColor('#11121B')
            .border({ width: 1, color: '#282A3D', radius: 8 })

          Row({ space: 6 }) {
            Button(
              (this.pendingPathTarget.line ?? 0) > 0 ? 'SFTP 定位此行' : 'SFTP 预览/打开',
              { type: ButtonType.Normal, stateEffect: false }
            )
              .layoutWeight(1)
              .height(32)
              .fontSize(11)
              .fontWeight(FontWeight.Medium)
              .fontColor('#11111B')
              .backgroundColor('#89B4FA')
              .borderRadius(8)
              .onClick(() => {
                if (this.pendingPathTarget) {
                  const full = this.resolveTargetFullPath(this.pendingPathTarget);
                  const line = this.pendingPathTarget.line ?? 0;
                  this.openRemotePathInSftp(full, line);
                }
              })

            Button('插入 AI 编辑框', { type: ButtonType.Normal, stateEffect: false })
              .layoutWeight(1)
              .height(32)
              .fontSize(11)
              .fontWeight(FontWeight.Medium)
              .fontColor('#11111B')
              .backgroundColor('#CBA6F7')
              .borderRadius(8)
              .onClick(() => {
                if (this.pendingPathTarget) {
                  const full = this.resolveTargetFullPath(this.pendingPathTarget);
                  const line = this.pendingPathTarget.line ?? 0;
                  const ref = line > 0 ? `${full}:${line}` : full;
                  this.pendingPathTarget = null;
                  this.openCommandEditor(`@${ref} `, 'prompt');
                }
              })
          }
          .width('100%')

          Row({ space: 6 }) {
            Button('复制完整路径', { type: ButtonType.Normal, stateEffect: false })
              .layoutWeight(1)
              .height(28)
              .fontSize(10)
              .fontColor('#CDD6F4')
              .backgroundColor('#242638')
              .borderRadius(7)
              .onClick(() => {
                if (this.pendingPathTarget) {
                  const full = this.resolveTargetFullPath(this.pendingPathTarget);
                  this.pendingPathTarget = null;
                  this.copyTextToClipboard(full, '已复制路径');
                }
              })

            Button('cd 到所在目录', { type: ButtonType.Normal, stateEffect: false })
              .layoutWeight(1)
              .height(28)
              .fontSize(10)
              .fontColor('#94E2D5')
              .backgroundColor('#18292E')
              .border({ width: 1, color: '#2F555D', radius: 7 })
              .onClick(() => {
                if (this.pendingPathTarget) {
                  const full = this.resolveTargetFullPath(this.pendingPathTarget);
                  const dir = full.includes('/') ? this.parentRemotePath(full) : '.';
                  this.openTerminalAtDir(dir);
                }
              })
          }
          .width('100%')
        }
        .width('90%')
        .constraintSize({ maxWidth: 460 })
        .margin({ top: this.isLandscape ? 36 : 90 })
        .padding(12)
        .backgroundColor('#FA181825')
        .border({ width: 1.5, color: '#45475A', radius: 13 })
        .shadow({ radius: 22, color: '#AA000000', offsetX: 0, offsetY: 8 })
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
          initialMode: this.editorInitialMode,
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
