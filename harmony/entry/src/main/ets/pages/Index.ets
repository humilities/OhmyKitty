import { common, Want, wantAgent } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { backgroundTaskManager } from '@kit.BackgroundTasksKit';
import { pasteboard } from '@kit.BasicServicesKit';
import { fileIo, fileUri, picker } from '@kit.CoreFileKit';
import { i18n } from '@kit.LocalizationKit';
import { filePreview } from '@kit.PreviewKit';
import ohmykitty from 'libohmykitty_ohos.so';
import { BiometricAuth } from '../model/BiometricAuth';
import {
  AiNotifyFilterMode,
  AppLanguageMode,
  CommandSnippet,
  HandednessMode,
  HostEnv,
  HostProfile,
  HostStore,
  KnownHostEntry,
  LaunchPageMode,
  LeaderKeyId,
  NvimPresetId,
  OrientationMode,
  ProtocolType
} from '../model/HostStore';
import {
  ProjectEntryAction,
  ProjectStore,
  ProjectWorkspace,
  RecentFileRecord,
  TimelineEvent,
  TimelineEventKind
} from '../model/ProjectStore';
import { PromptTemplate, PromptTemplateStore } from '../model/PromptTemplateStore';
import { KeyVault } from '../model/KeyVault';
import { CtrlMode, InputRouter } from '../services/InputRouter';
import { DraftMeta, DraftMetaInput, DraftStorageMode, DraftStore } from '../services/DraftStore';
import { AiAlertItem, AiAlertKind, AiNotificationTarget, AiNotifier } from '../services/AiNotifier';
import { KeyboardPresets, KeyboardScene, VirtualKey } from '../services/KeyboardPresets';
import { DeviceLayout, ResponsiveLayoutMetrics } from '../services/DeviceLayout';
import { PastePreview } from '../components/input/PastePreview';
import { CommandEditor, EditorInputMode } from '../components/input/CommandEditor';
import { CursorTrackpad } from '../components/input/CursorTrackpad';
import { BroadcastBanner } from '../components/session/BroadcastBanner';
import { EnvironmentBadge } from '../components/session/EnvironmentBadge';
import { ConnectionBanner } from '../components/session/ConnectionBanner';
import { RecoverySheet } from '../components/session/RecoverySheet';
import { OnboardingSheet } from '../components/session/OnboardingSheet';
import { PrivacyConsentModal } from '../components/session/PrivacyConsentModal';
import { TmuxInspectResponse, TmuxPanel } from '../components/session/TmuxPanel';
import { AiPanel } from '../components/session/AiPanel';
import { AiAlertBanner } from '../components/session/AiAlertBanner';
import { AiAlertCenterModal } from '../components/session/AiAlertCenterModal';
import { DraftCenterModal } from '../components/session/DraftCenterModal';
import { GitDiffModal } from '../components/session/GitDiffModal';
import { PromptLibraryModal } from '../components/session/PromptLibraryModal';
import { ReadingModeModal } from '../components/session/ReadingModeModal';
import { TaskTimelineModal } from '../components/session/TaskTimelineModal';
import { TransferCenterModal } from '../components/session/TransferCenterModal';
import { CommandBlocksModal } from '../components/session/CommandBlocksModal';
import { TerminalSnapshotModal } from '../components/session/TerminalSnapshotModal';
import { HostManagerPanel } from '../components/session/HostManagerPanel';
import { CommandPalette, PaletteAction, SearchTabEntry } from '../components/session/CommandPalette';
import { HomeActiveTabSummary, HomeDashboard } from '../components/session/HomeDashboard';
import { ProjectFormModal } from '../components/session/ProjectFormModal';
import { PortForwardPanel } from '../components/session/PortForwardPanel';
import { ServerMonitorModal } from '../components/session/ServerMonitorModal';
import { SnippetsPanel } from '../components/session/SnippetsPanel';
import { FontTestModal } from '../components/session/FontTestModal';
import { DiagnosticsModal } from '../components/session/DiagnosticsModal';
import { BackupRestoreModal } from '../components/session/BackupRestoreModal';
import { IncomingSharePayload, ShareReceiveModal } from '../components/session/ShareReceiveModal';
import { FileBrowser } from '../components/sftp/FileBrowser';
import { FileEditor, SftpDocKind } from '../components/sftp/FileEditor';
import { TerminalSearchBar } from '../components/terminal/TerminalSearchBar';
import { NewOutputBadge } from '../components/terminal/NewOutputBadge';
import {
  canAutoReconnect,
  ClosedTabRecord,
  DisconnectReasonCode,
  SavedTabSnapshot,
  SavedWorkspaceSnapshot,
  SessionConnectionState,
  TabRuntimeContext,
  WorkspaceStore
} from '../model/WorkspaceState';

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

interface AuthPromptField {
  text: string;
  echo: boolean;
}

interface AuthPromptInfo {
  host: string;
  title: string;
  body: string;
  prompts: AuthPromptField[];
}

interface HostBridgeEvent {
  type: string;
  text?: string;
  msg?: string;
  kind?: string;
  title?: string;
  body?: string;
  host?: string;
  udpPort?: number;
  prompts?: AuthPromptField[];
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
  hostKeyAlg?: string;
  kex?: string;
  cipher?: string;
  postQuantum?: boolean;
  jumpHops?: number;
  fingerprint?: string;
}

interface ConnectionCryptoState {
  protocol: string;
  hostKeyAlg: string;
  kex: string;
  cipher: string;
  postQuantum: boolean;
  jumpHops: number;
  fingerprint: string;
}

interface DetectedTargetResponse {
  kind: 'url' | 'dev_url' | 'path' | 'ip_port' | 'git_commit' | 'color_hex' | 'json';
  url?: string;
  ip?: string;
  port?: number;
  path?: string;
  resolvedPath?: string;
  line?: number;
  col?: number;
  sha?: string;
  hex?: string;
  raw?: string;
}

interface SearchFilterResponse {
  ok: boolean;
  lines?: string[];
  error?: string;
}

interface SftpOpResponse {
  ok: boolean;
  bytes?: number;
  error?: string;
}

interface ForwardStartResult {
  ok: boolean;
  id?: number;
  localPort?: number;
  remoteHost?: string;
  remotePort?: number;
  error?: string;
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

interface PendingProjectLaunch {
  project: ProjectWorkspace;
  action: ProjectEntryAction;
}

interface MoshBlockedInfo {
  tabId: number;
  host: string;
  udpPort: number;
}

@Entry
@Component
struct Index {
  @State ctrlMode: CtrlMode = 'off';
  @State altActive: boolean = false;
  @State keyboardVisible: boolean = false;
  @StorageProp('keyboardHeightPx') @Watch('onKeyboardHeightChange') keyboardHeightPx: number = 0;
  @StorageProp('foregroundSeq') @Watch('onAppForeground') foregroundSeq: number = 0;
  @StorageProp('backgroundSeq') @Watch('onAppBackground') backgroundSeq: number = 0;
  @StorageProp('pendingAiJumpSeq') @Watch('onPendingAiJump') pendingAiJumpSeq: number = 0;
  @StorageProp('pendingShareSeq') @Watch('onPendingShare') pendingShareSeq: number = 0;
  @StorageProp('pendingCardActionSeq') @Watch('onPendingCardAction') pendingCardActionSeq: number = 0;

  @State showConnectBar: boolean = false;
  @State showCommandPalette: boolean = false;
  @State drawerTab: DrawerTab = 'hosts';
  @State showAddForm: boolean = false;
  @State savedHosts: HostProfile[] = [];
  @State snippets: CommandSnippet[] = [];
  @State statusNotice: string = '';

  // Session panels & notification state
  @State tmuxProtectDesktop: boolean = true;
  @State tmuxRefreshSeq: number = 0;
  @State aiRefreshSeq: number = 0;
  @State fwdRefreshSeq: number = 0;
  @State aiNotifyEnabled: boolean = true;
  @State activeAiAlert: AiAlertItem | null = null;
  @State aiAlertList: AiAlertItem[] = [];
  @State showAiAlertCenter: boolean = false;
  @State draftList: DraftMeta[] = [];
  @State showDraftCenter: boolean = false;
  @State showHomeDashboard: boolean = false;
  @State launchPageMode: LaunchPageMode = 'home';
  @State projects: ProjectWorkspace[] = [];
  @State recentFiles: RecentFileRecord[] = [];
  @State showProjectForm: boolean = false;
  @State editingProject: ProjectWorkspace | null = null;
  @State promptTemplates: PromptTemplate[] = [];
  @State timelineEvents: TimelineEvent[] = [];
  @State showPromptLibrary: boolean = false;
  @State showReadingMode: boolean = false;
  @State showTimelineModal: boolean = false;
  @State showTransferCenter: boolean = false;
  @State showCommandBlocks: boolean = false;
  @State showSnapshotModal: boolean = false;
  @State snapshotInitialText: string = '';
  @State moshBlockedBanner: MoshBlockedInfo | null = null;
  @State activeCryptoInfo: ConnectionCryptoState | null = null;
  @State showCryptoModal: boolean = false;
  @State showBackupModal: boolean = false;
  @State showPrivacyConsent: boolean = false;
  @State privacyReadOnly: boolean = false;
  @State foldHoverEnabled: boolean = false;
  @State incomingShare: IncomingSharePayload | null = null;
  @State handednessMode: HandednessMode = 'center';
  @State autoSceneDetect: boolean = true;
  @State sftpBookmarks: string[] = [];
  @State aiNotifyFilter: AiNotifyFilterMode = 'all';
  @State aiNotifyHideBody: boolean = false;
  @State aiMutedHosts: string[] = [];
  @State gitBaselineMapJson: string = '';
  @State gitBaselineRecordedAt: number = 0;
  @State appLanguage: AppLanguageMode = 'system';

  // Input Safety (Paste Preview), Broadcast & Orientation Preferences (Sprint 1A)
  @State pendingPasteText: string = '';
  @State broadcastActive: boolean = false;
  @State broadcastCount: number = 0;
  @State broadcastSkippedProd: number = 0;
  @State orientationMode: OrientationMode = 'system';

  // Local Multi-line Command & AI Prompt Editor + Encrypted Drafts (Sprint 1B)
  @State showCommandEditor: boolean = false;
  @State editorReturnDrawerTab: DrawerTab | '' = '';
  @State modalReturnDrawerTab: DrawerTab | '' = '';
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
  @State recoveryActiveIndex: number = 0;
  @State recentlyClosedTabs: ClosedTabRecord[] = [];
  @State undoClosedRecord: ClosedTabRecord | null = null;
  @State focusFlashLabel: string = '';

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
  @State pendingDevUrl: DetectedTargetResponse | null = null;
  @State pendingEntityTarget: DetectedTargetResponse | null = null;
  @State lastSelectedText: string = '';
  @State showServerMonitor: boolean = false;
  @State showFontTestModal: boolean = false;
  @State showDiagnosticsModal: boolean = false;
  @State safeTopPx: number = 0;
  @State safeSidePx: number = 0;
  @State showFilteredLogs: boolean = false;
  @State filteredLogLines: string[] = [];
  @State filteredLogQuery: string = '';
  @State showOnboarding: boolean = false;

  // Custom kitty.conf importer modal state
  @State showKittyConfModal: boolean = false;
  @State customKittyConf: string = '';

  // Biometric unlock gate for HUKS vault
  @State biometricLock: boolean = false;

  // TOFU host key verification & 2FA / OTP keyboard-interactive modal state
  @State pendingChallenge: HostKeyChallengeInfo | null = null;
  @State pendingAuthPrompt: AuthPromptInfo | null = null;
  @State authPromptValues: string[] = [];
  @State knownHosts: KnownHostEntry[] = [];
  @State showKnownHostsModal: boolean = false;

  @State tabs: TabItem[] = [{ id: 1, label: 'local' }];
  @State activeTabId: number = 1;
  @State activeTheme: string = 'catppuccin';
  @State kittyKeyboard: boolean = false;
  @State fontSizePx: number = 36;
  @State dockExpanded: boolean = true;
  @State keyboardScene: KeyboardScene = 'shell';
  @State nvimPreset: NvimPresetId = 'lazyvim';
  @State nvimLeader: LeaderKeyId = ' ';
  @State showTrackpad: boolean = false;
  @State showGitDiffModal: boolean = false;
  @State gitDiffCwd: string = '';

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
  private tabRuntimeMap: Map<number, TabRuntimeContext> = new Map();
  private pendingProjectMap: Map<number, PendingProjectLaunch> = new Map();
  private undoToastTimer: number = -1;
  private focusFlashTimer: number = -1;
  private scrollAnchorYPx: number = 0;
  private isSelecting: boolean = false;
  private toastTimer: number = -1;
  private hostStore?: HostStore;
  private projectStore?: ProjectStore;
  private promptTplStore?: PromptTemplateStore;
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

  aboutToAppear(): void {
    try {
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
      if (ctx) {
        this.hostContext = ctx;
        this.hostStore = new HostStore(ctx);
        this.savedHosts = this.hostStore.list();
        this.snippets = this.hostStore.listSnippets();
        this.knownHosts = this.hostStore.listKnownHosts();
        this.activeTheme = this.hostStore.getTheme();
        this.biometricLock = this.hostStore.getBiometricLock();
        this.customKittyConf = this.hostStore.getCustomKittyConf();
        this.orientationMode = this.hostStore.getOrientationMode();
        this.draftMode = this.hostStore.getDraftPrivacyMode();
        this.tmuxProtectDesktop = this.hostStore.getTmuxProtectDesktop();
        this.aiNotifyEnabled = this.hostStore.getAiNotifyEnabled();
        this.appLanguage = this.hostStore.getAppLanguage();
        this.nvimPreset = this.hostStore.getNvimPreset();
        this.nvimLeader = this.hostStore.getNvimLeader();
        this.safeTopPx = this.hostStore.getSafePadTopPx();
        this.safeSidePx = this.hostStore.getSafePadSidePx();
        if (this.safeTopPx > 0 || this.safeSidePx > 0) {
          ohmykitty.setSafePadding(this.safeTopPx, this.safeSidePx, this.safeSidePx);
        }
        this.draftStore = new DraftStore(ctx, this.draftMode);
        this.draftList = this.draftStore.listDrafts();
        this.projectStore = new ProjectStore(ctx);
        this.projects = this.projectStore.listProjects();
        this.recentFiles = this.projectStore.listRecentFiles();
        this.timelineEvents = this.projectStore.listTimeline();
        this.promptTplStore = new PromptTemplateStore(ctx);
        this.promptTemplates = this.promptTplStore.listTemplates();
        this.aiNotifyFilter = this.hostStore.getAiNotifyFilter();
        this.aiNotifyHideBody = this.hostStore.getAiNotifyHideBody();
        this.aiMutedHosts = this.hostStore.getMutedAiHosts();
        this.handednessMode = this.hostStore.getHandednessMode();
        this.autoSceneDetect = this.hostStore.getAutoSceneDetect();
        this.sftpBookmarks = this.hostStore.listSftpBookmarks('default');
        this.launchPageMode = this.hostStore.getLaunchPage();
        this.workspaceStore = new WorkspaceStore(ctx);
        const savedWs = this.workspaceStore.load();
        if (savedWs && savedWs.tabs.length > 0) {
          const ageMs = Date.now() - savedWs.savedAt;
          const hasInteresting = savedWs.tabs.some((t) => t.wasRemote || t.splitMode !== 'none') || savedWs.tabs.length > 1;
          if (hasInteresting && ageMs < 7 * 24 * 3600 * 1000) {
            this.recoveryTabs = savedWs.tabs;
            this.recoverySavedAt = savedWs.savedAt;
            this.recoveryActiveIndex = Math.max(0, Math.min(savedWs.activeIndex ?? 0, savedWs.tabs.length - 1));
          }
        }
        // Apply user's preferred Launch Page cleanly (UX-2)
        if (this.launchPageMode === 'home') {
          this.showHomeDashboard = true;
        } else if (this.launchPageMode === 'last_workspace') {
          if (this.recoveryTabs.length > 0) {
            this.showRecoverySheet = true;
          }
        } else if (this.launchPageMode === 'hosts') {
          this.drawerTab = 'hosts';
          this.showConnectBar = true;
        } else if (this.launchPageMode === 'ai') {
          this.drawerTab = 'ai';
          this.showConnectBar = true;
        } else if (this.recoveryTabs.length > 0) {
          this.showRecoverySheet = true;
        }
        if (!this.hostStore.hasAcceptedPrivacy()) {
          this.privacyReadOnly = false;
          this.showPrivacyConsent = true;
        } else if (!this.hostStore.hasSeenOnboarding()) {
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
    this.consumePendingAiJumpIfAny();
    this.consumePendingShareIfAny();
    this.consumePendingCardActionIfAny();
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
    if (this.undoToastTimer >= 0) {
      clearTimeout(this.undoToastTimer);
      this.undoToastTimer = -1;
    }
    if (this.focusFlashTimer >= 0) {
      clearTimeout(this.focusFlashTimer);
      this.focusFlashTimer = -1;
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

  private getOrInitTabRuntime(tabId: number): TabRuntimeContext {
    const existing = this.tabRuntimeMap.get(tabId);
    if (existing) {
      return existing;
    }
    const fresh: TabRuntimeContext = {
      sftpPath: '.',
      lastCwd: '',
      tmuxSession: '',
      activePaneIdx: 0,
    };
    this.tabRuntimeMap.set(tabId, fresh);
    return fresh;
  }

  private saveCurrentTabRuntime(): void {
    const rt = this.getOrInitTabRuntime(this.activeTabId);
    rt.sftpPath = this.sftpPath;
    rt.lastCwd = this.activeCwd;
    rt.activePaneIdx = this.activePaneIdx;
  }

  private restoreTabRuntime(tabId: number): void {
    const rt = this.getOrInitTabRuntime(tabId);
    this.sftpPath = rt.sftpPath || '.';
    this.activeCwd = rt.lastCwd || '';
    this.activePaneIdx = rt.activePaneIdx;
  }

  private refreshDraftList(): void {
    this.draftList = this.draftStore ? this.draftStore.listDrafts() : [];
  }

  private triggerFocusFlash(): void {
    const tab = this.activeTab();
    const label = tab ? tab.label : 'local';
    const paneNum = ohmykitty.activePaneIndex() + 1;
    this.activePaneIdx = paneNum - 1;
    this.focusFlashLabel = `当前焦点 · #${this.activeTabDisplayNum()} ${label}${this.splitMode !== 'none' ? ` · Pane ${paneNum}` : ''}`;
    if (this.focusFlashTimer >= 0) {
      clearTimeout(this.focusFlashTimer);
    }
    this.focusFlashTimer = setTimeout(() => {
      this.focusFlashLabel = '';
      this.focusFlashTimer = -1;
    }, 1800);
  }

  private buildSavedTabSnapshot(t: TabItem, now: number): SavedTabSnapshot {
    const isRemote = t.lastHost !== undefined && t.connState !== 'local';
    const rt = this.tabRuntimeMap.get(t.id);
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
      activePaneIdx: rt ? rt.activePaneIdx : (t.id === this.activeTabId ? this.activePaneIdx : 0),
      sftpPath: rt ? rt.sftpPath : (t.id === this.activeTabId ? this.sftpPath : '.'),
      lastCwd: rt ? rt.lastCwd : (t.id === this.activeTabId ? this.activeCwd : ''),
      tmuxSession: rt ? rt.tmuxSession : '',
    };
  }

  private persistWorkspace(): void {
    if (!this.workspaceStore) {
      return;
    }
    this.saveCurrentTabRuntime();
    const now = Date.now();
    const snapshots: SavedTabSnapshot[] = this.tabs.map((t): SavedTabSnapshot => this.buildSavedTabSnapshot(t, now));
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
        this.connectSavedHost(targetTab.lastHost, targetTab.id);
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
    this.connectSavedHost(active.lastHost, active.id);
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

  private async restoreSingleSavedTab(saved: SavedTabSnapshot): Promise<void> {
    this.showRecoverySheet = false;
    const tid = this.activeTabId;
    const rt = this.getOrInitTabRuntime(tid);
    rt.sftpPath = saved.sftpPath || '.';
    rt.lastCwd = saved.lastCwd || '';
    rt.tmuxSession = saved.tmuxSession || '';
    rt.activePaneIdx = saved.activePaneIdx ?? 0;
    this.restoreTabRuntime(tid);

    if (saved.splitMode !== 'none') {
      ohmykitty.splitPane(saved.splitMode === 'h');
      this.updateActiveTabSplit(saved.splitMode, saved.splitRatio);
      ohmykitty.setSplitRatio(saved.splitRatio);
      ohmykitty.refreshSplitPanes();
    }
    if (saved.wasRemote && saved.hostId) {
      const profile = this.savedHosts.find((h) => h.id === saved.hostId);
      if (profile) {
        await this.connectSavedHost(profile, tid);
        return;
      }
      this.showToast('原主机配置已删除，已恢复本地布局');
    }
  }

  private async restoreAllSavedTabs(connectRemotes: boolean = true): Promise<void> {
    const toRestore = this.recoveryTabs.slice();
    const targetActiveIdx = Math.max(0, Math.min(this.recoveryActiveIndex, Math.max(0, toRestore.length - 1)));
    this.showRecoverySheet = false;
    if (toRestore.length === 0) {
      return;
    }

    // Step 1: Create every tab & split layout synchronously, recording exact tabId -> SavedTabSnapshot mapping
    const createdTabIds: number[] = [];
    const remoteTargets: Array<[number, HostProfile]> = [];
    let missingHosts = 0;

    for (let i = 0; i < toRestore.length; i++) {
      const st = toRestore[i];
      if (i > 0) {
        this.onCreateTab();
      }
      const tid = this.activeTabId;
      createdTabIds.push(tid);

      const rt = this.getOrInitTabRuntime(tid);
      rt.sftpPath = st.sftpPath || '.';
      rt.lastCwd = st.lastCwd || '';
      rt.tmuxSession = st.tmuxSession || '';
      rt.activePaneIdx = st.activePaneIdx ?? 0;

      if (st.splitMode !== 'none') {
        ohmykitty.splitPane(st.splitMode === 'h');
        this.updateActiveTabSplit(st.splitMode, st.splitRatio);
        ohmykitty.setSplitRatio(st.splitRatio);
        ohmykitty.refreshSplitPanes();
      }

      if (st.wasRemote && st.hostId) {
        const profile = this.savedHosts.find((h) => h.id === st.hostId);
        if (profile) {
          this.updateTabById(tid, profile.name, profile, profile.env ?? 'default');
          if (connectRemotes) {
            remoteTargets.push([tid, profile]);
          }
        } else {
          missingHosts += 1;
        }
      }
    }

    // Step 2: Verify biometric lock at most ONCE for the entire workspace restore batch
    let connectedCount = 0;
    if (connectRemotes && remoteTargets.length > 0) {
      if (this.biometricLock) {
        const passed = await BiometricAuth.verify(`恢复工作区并解锁 ${remoteTargets.length} 台主机`);
        if (!passed) {
          this.showToast(`✓ 已恢复 ${toRestore.length} 个标签布局（生物认证已取消）`);
          if (createdTabIds[targetActiveIdx] !== undefined) {
            this.onSwitchTab(createdTabIds[targetActiveIdx]);
          }
          return;
        }
      }
      for (let j = 0; j < remoteTargets.length; j++) {
        const pair = remoteTargets[j];
        const ok = await this.connectSavedHost(pair[1], pair[0], true);
        if (ok) {
          connectedCount += 1;
        }
      }
    }

    // Step 3: Return focus strictly to the user's last active tab
    const finalTabId = createdTabIds[targetActiveIdx] ?? createdTabIds[0];
    if (finalTabId !== undefined) {
      this.onSwitchTab(finalTabId);
    }

    const parts: string[] = [`✓ 已恢复 ${toRestore.length} 个标签`];
    if (connectRemotes && connectedCount > 0) {
      parts.push(`✓ 已发起 ${connectedCount} 台主机连接`);
    }
    if (missingHosts > 0) {
      parts.push(`⚠ ${missingHosts} 台原主机配置已删除`);
    }
    this.showToast(parts.join(' · '));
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

    // Briefly highlight active tab & pane when returning from another app (UX-1)
    if (!this.hasOpenModal()) {
      this.triggerFocusFlash();
    }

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
      this.connectSavedHost(active.lastHost, active.id);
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
            } else if (ev.type === 'mosh_udp_blocked') {
              this.moshBlockedBanner = {
                tabId: ev.tabId ?? this.activeTabId,
                host: ev.host ?? this.activeTabLabel(),
                udpPort: ev.udpPort ?? 60001
              };
            } else if (ev.type === 'crypto_negotiated') {
              this.activeCryptoInfo = {
                protocol: ev.protocol ?? 'SSHv2',
                hostKeyAlg: ev.hostKeyAlg ?? 'ssh-ed25519',
                kex: ev.kex ?? 'mlkem768x25519-sha256',
                cipher: ev.cipher ?? 'chacha20-poly1305',
                postQuantum: ev.postQuantum === true,
                jumpHops: ev.jumpHops ?? 0,
                fingerprint: ev.fingerprint ?? ''
              };
            } else if (ev.type === 'auth_prompt' && Array.isArray(ev.prompts)) {
              const fields: AuthPromptField[] = ev.prompts;
              this.pendingAuthPrompt = {
                host: ev.host ?? '',
                title: ev.title ?? 'SSH 二次验证 (2FA / OTP)',
                body: ev.body ?? '',
                prompts: fields
              };
              this.authPromptValues = fields.map((): string => '');
              this.showConnectBar = false;
              this.hideKeyboard();
            } else if (ev.type === 'cwd' && typeof ev.path === 'string') {
              this.activeCwd = ev.path;
              const rt = this.getOrInitTabRuntime(this.activeTabId);
              rt.lastCwd = ev.path;
            } else if (ev.type === 'pane' && typeof ev.index === 'number') {
              this.activePaneIdx = ev.index;
              const rt = this.getOrInitTabRuntime(this.activeTabId);
              rt.activePaneIdx = ev.index;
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
                if (this.moshBlockedBanner && this.moshBlockedBanner.tabId === tid) {
                  this.moshBlockedBanner = null;
                }
                this.refreshSftpBookmarks();
                this.updateTabConnection(tid, 'connected', '', '', proto, Date.now());
                this.syncRemoteKeepAlive();
                if (ev.reconnected) {
                  this.showToast(proto === 'mosh' ? 'Mosh 已恢复会话' : 'SSH 已重连（新 Shell）');
                }
                const handledProject = this.runPendingProjectAction(tid);
                if (!handledProject && (!ev.reconnected || proto === 'ssh')) {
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
      this.knownHosts = this.hostStore.listKnownHosts();
    }
    ohmykitty.respondHostKey(trust);
  }

  private unreadAiAlertCount(): number {
    let n = 0;
    for (let i = 0; i < this.aiAlertList.length; i++) {
      if (!this.aiAlertList[i].read) {
        n += 1;
      }
    }
    return n;
  }

  private syncActiveAiAlertFromQueue(): void {
    for (let i = 0; i < this.aiAlertList.length; i++) {
      if (!this.aiAlertList[i].read) {
        this.activeAiAlert = this.aiAlertList[i];
        return;
      }
    }
    this.activeAiAlert = null;
  }

  private triggerAiAlert(
    kind: AiAlertKind,
    title: string,
    body: string,
    source: 'osc99' | 'heuristic',
    tabId: number
  ): void {
    const targetTab = this.tabs.find((t: TabItem) => t.id === tabId) ?? this.activeTab();
    const hostId = targetTab?.lastHost?.id ?? '';
    const hostName = targetTab?.lastHost?.name ?? targetTab?.label ?? 'local';
    const paneIdx = tabId === this.activeTabId ? ohmykitty.activePaneIndex() : 0;
    const now = Date.now();

    // Merge duplicate alert from same tab/kind/title within 20s instead of flooding queue
    let merged: AiAlertItem | null = null;
    const nextList: AiAlertItem[] = [];
    for (let i = 0; i < this.aiAlertList.length; i++) {
      const existing = this.aiAlertList[i];
      if (
        merged === null &&
        existing.tabId === tabId &&
        existing.kind === kind &&
        existing.title === title &&
        now - existing.createdAt < 20000
      ) {
        merged = {
          id: existing.id,
          kind: kind,
          title: title,
          body: body.length > 0 ? body : existing.body,
          source: source,
          tabId: tabId,
          paneIdx: paneIdx,
          hostId: hostId,
          hostName: hostName,
          createdAt: now,
          read: false,
          repeatCount: existing.repeatCount + 1
        };
      } else {
        nextList.push(existing);
      }
    }

    const item: AiAlertItem = merged ?? {
      id: now + Math.floor(Math.random() * 1000),
      kind: kind,
      title: title,
      body: body,
      source: source,
      tabId: tabId,
      paneIdx: paneIdx,
      hostId: hostId,
      hostName: hostName,
      createdAt: now,
      read: false,
      repeatCount: 1
    };

    const updated = [item, ...nextList].slice(0, 40);
    this.aiAlertList = updated;
    this.activeAiAlert = item;

    if (this.aiNotifyEnabled) {
      const isMuted = hostName.length > 0 && this.aiMutedHosts.includes(hostName);
      const passesFilter =
        this.aiNotifyFilter === 'all' ||
        (this.aiNotifyFilter === 'waiting_only' && kind === 'waiting_input') ||
        (this.aiNotifyFilter === 'completed_only' && kind === 'completed');
      if (!isMuted && passesFilter) {
        const target: AiNotificationTarget = {
          alertId: item.id,
          tabId: tabId,
          paneIdx: paneIdx,
          hostId: hostId,
          hostName: hostName,
          kind: kind
        };
        AiNotifier.publish(kind, title, body, this.hostContext, target, this.aiNotifyHideBody);
      }
    }
    this.logTimeline('ai_alert', `${title || (kind === 'waiting_input' ? 'AI 等待输入' : 'AI 任务完成')}`, body);
  }

  private logTimeline(kind: TimelineEventKind, summary: string, detail: string = ''): void {
    if (!this.projectStore) {
      return;
    }
    const active = this.activeTab();
    const hostName = active?.lastHost?.name ?? active?.label ?? 'local';
    const matchingProj = this.projects.find((p: ProjectWorkspace) => p.hostId === active?.lastHost?.id);
    this.timelineEvents = this.projectStore.appendTimeline(
      kind,
      hostName,
      matchingProj ? matchingProj.name : '',
      summary,
      detail
    );
  }

  private markAiAlertRead(alertId: number): void {
    this.aiAlertList = this.aiAlertList.map((a: AiAlertItem): AiAlertItem => {
      if (a.id === alertId) {
        return {
          id: a.id,
          kind: a.kind,
          title: a.title,
          body: a.body,
          source: a.source,
          tabId: a.tabId,
          paneIdx: a.paneIdx,
          hostId: a.hostId,
          hostName: a.hostName,
          createdAt: a.createdAt,
          read: true,
          repeatCount: a.repeatCount
        };
      }
      return a;
    });
    this.syncActiveAiAlertFromQueue();
  }

  private markAllAiAlertsRead(): void {
    this.aiAlertList = this.aiAlertList.map((a: AiAlertItem): AiAlertItem => ({
      id: a.id,
      kind: a.kind,
      title: a.title,
      body: a.body,
      source: a.source,
      tabId: a.tabId,
      paneIdx: a.paneIdx,
      hostId: a.hostId,
      hostName: a.hostName,
      createdAt: a.createdAt,
      read: true,
      repeatCount: a.repeatCount
    }));
    this.activeAiAlert = null;
  }

  private async jumpToAiAlert(item: AiAlertItem, openPrompt: boolean): Promise<void> {
    this.markAiAlertRead(item.id);
    this.showAiAlertCenter = false;
    this.showConnectBar = false;
    this.showRecoverySheet = false;

    const existingTab = this.tabs.find((t: TabItem) => t.id === item.tabId);
    if (existingTab) {
      if (existingTab.id !== this.activeTabId) {
        this.onSwitchTab(existingTab.id);
      }
      this.triggerFocusFlash();
      if (openPrompt) {
        this.openCommandEditor('', 'prompt');
      }
      return;
    }

    // Cold-start / closed-tab fallback: reconnect the originating host profile if available
    if (item.hostId.length > 0) {
      const profile = this.savedHosts.find((h: HostProfile) => h.id === item.hostId);
      if (profile) {
        this.showToast(`正在重连 ${profile.name} 以继续 AI 会话...`);
        await this.connectSavedHost(profile);
        if (openPrompt) {
          this.openCommandEditor('', 'prompt');
        }
        return;
      }
    }
    this.showToast('原 AI 会话标签已关闭，可从主机列表重新连接');
  }

  private onPendingAiJump(): void {
    if (this.pendingAiJumpSeq <= 0) {
      return;
    }
    this.consumePendingAiJumpIfAny();
  }

  private onPendingShare(): void {
    if (this.pendingShareSeq <= 0) {
      return;
    }
    this.consumePendingShareIfAny();
  }

  private consumePendingShareIfAny(): void {
    const raw = AppStorage.get<string>('pendingShareJson') ?? '';
    if (!raw) {
      return;
    }
    AppStorage.setOrCreate('pendingShareJson', '');
    try {
      const parsed = JSON.parse(raw) as IncomingSharePayload;
      if ((parsed.uris && parsed.uris.length > 0) || (parsed.text && parsed.text.length > 0)) {
        this.showHomeDashboard = false;
        this.showConnectBar = false;
        this.hideKeyboard();
        this.incomingShare = parsed;
      }
    } catch (_) {
      // ignore malformed share payload
    }
  }

  private onPendingCardAction(): void {
    if (this.pendingCardActionSeq <= 0) {
      return;
    }
    this.consumePendingCardActionIfAny();
  }

  private consumePendingCardActionIfAny(): void {
    const act = AppStorage.get<string>('pendingCardAction') ?? '';
    if (!act) {
      return;
    }
    AppStorage.setOrCreate('pendingCardAction', '');
    if (act === 'open_home') {
      this.showConnectBar = false;
      this.showHomeDashboard = true;
    } else if (act === 'open_ai') {
      this.showHomeDashboard = false;
      this.drawerTab = 'ai';
      this.showConnectBar = true;
      this.aiRefreshSeq += 1;
    } else if (act === 'open_sftp') {
      this.showHomeDashboard = false;
      this.drawerTab = 'sftp';
      this.showConnectBar = true;
    } else if (act === 'resume_workspace') {
      this.showHomeDashboard = false;
      if (this.recoveryTabs.length > 0) {
        this.showRecoverySheet = true;
      } else if (this.projects.length > 0) {
        this.openProjectWorkspace(this.projects[0], 'terminal');
      } else if (this.savedHosts.length > 0) {
        this.connectSavedHost(this.savedHosts[0]);
      }
    }
  }

  private async uploadSharedUris(uris: string[]): Promise<void> {
    if (!this.hostContext || uris.length === 0) {
      return;
    }
    const baseDir = this.activeCwd && this.activeCwd.length > 0 ? this.activeCwd : '.ohmykitty_uploads';
    let started = 0;
    for (let i = 0; i < uris.length; i++) {
      try {
        const u = uris[i];
        const decodedTail = decodeURIComponent(u.split('/').pop() ?? `shared_${Date.now()}_${i}`);
        const baseName = decodedTail.replace(/[\\/:*?"<>|]/g, '_');
        const localCache = `${this.hostContext.cacheDir}/shared_${Date.now()}_${i}_${baseName}`;
        const src = fileIo.openSync(u, fileIo.OpenMode.READ_ONLY);
        const dst = fileIo.openSync(
          localCache,
          fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC
        );
        try {
          await fileIo.copyFile(src.fd, dst.fd);
        } finally {
          fileIo.closeSync(src);
          fileIo.closeSync(dst);
        }
        const remoteDest = this.joinRemotePath(baseDir, baseName);
        const raw = ohmykitty.sftpStartTransfer('upload', localCache, remoteDest, 0);
        const res = JSON.parse(raw) as SftpOpResponse;
        if (res.ok) {
          started += 1;
        }
      } catch (_) {
        // continue remaining files
      }
    }
    this.incomingShare = null;
    if (started > 0) {
      this.logTimeline('upload', `从系统分享上传 ${started} 个文件`, baseDir);
      this.showTransferCenter = true;
      this.showToast(`已启动 ${started} 个系统分享文件上传`);
    } else {
      this.showToast('分享文件上传失败，请检查文件权限或连接状态');
    }
  }

  private toggleFoldHoverMode(): void {
    this.foldHoverEnabled = !this.foldHoverEnabled;
    if (this.foldHoverEnabled) {
      this.hideKeyboard();
      this.showConnectBar = false;
      const hoverBottomPx = Math.round(vp2px(Math.max(220, (this.canvasHeightVp || 760) * 0.44)));
      ohmykitty.setBottomInset(hoverBottomPx);
      this.showToast('已开启折叠屏悬停触控模式（上屏终端 / 下屏触控板）');
    } else {
      ohmykitty.setBottomInset(0);
      this.showToast('已关闭折叠屏悬停触控模式');
    }
  }

  private consumePendingAiJumpIfAny(): void {
    const raw = AppStorage.get<string>('pendingAiJumpJson') ?? '';
    if (!raw) {
      return;
    }
    AppStorage.setOrCreate('pendingAiJumpJson', '');
    try {
      const target = JSON.parse(raw) as AiNotificationTarget;
      const found = this.aiAlertList.find((a: AiAlertItem) => a.id === target.alertId);
      const item: AiAlertItem = found ?? {
        id: target.alertId || Date.now(),
        kind: target.kind || 'waiting_input',
        title: target.kind === 'waiting_input' ? 'AI 等待输入' : 'AI 任务完成',
        body: '',
        source: 'osc99',
        tabId: target.tabId,
        paneIdx: target.paneIdx ?? 0,
        hostId: target.hostId ?? '',
        hostName: target.hostName ?? '',
        createdAt: Date.now(),
        read: false,
        repeatCount: 1
      };
      this.jumpToAiAlert(item, target.kind === 'waiting_input');
    } catch (_) {
      // ignore malformed notification payload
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

  private tabDisplayNum(tabId: number): number {
    const idx = this.tabs.findIndex((t) => t.id === tabId);
    return idx >= 0 ? idx + 1 : 1;
  }

  private activeTabDisplayNum(): number {
    return this.tabDisplayNum(this.activeTabId);
  }

  private activeTabLabel(): string {
    const found = this.activeTab();
    return found ? found.label : 'local';
  }

  private formatPaneTarget(tabId: number, paneIdx: number): string {
    const found = this.tabs.find((t) => t.id === tabId);
    const label = found ? found.label : `tab#${this.tabDisplayNum(tabId)}`;
    return `${label} / Pane ${paneIdx + 1}`;
  }

  private captureT1ReturnIfOpen(explicitTab: DrawerTab | '' = ''): void {
    if (explicitTab !== '') {
      this.modalReturnDrawerTab = explicitTab;
    } else if (this.showConnectBar) {
      this.modalReturnDrawerTab = this.drawerTab;
    }
  }

  private drawerTabReturnLabel(): string {
    const tab = this.modalReturnDrawerTab !== '' ? this.modalReturnDrawerTab : this.editorReturnDrawerTab;
    switch (tab) {
      case 'hosts': return '返回主机';
      case 'ai': return '返回 AI';
      case 'tmux': return '返回 tmux';
      case 'sftp': return '返回文件';
      case 'snippets': return '返回片段';
      case 'forward': return '返回转发';
      case 'style': return '返回设置';
      default: return '';
    }
  }

  private restoreT1DrawerIfNeeded(): void {
    const target = this.modalReturnDrawerTab !== '' ? this.modalReturnDrawerTab : this.editorReturnDrawerTab;
    if (target === '') {
      return;
    }
    this.modalReturnDrawerTab = '';
    this.editorReturnDrawerTab = '';
    this.drawerTab = target;
    this.showConnectBar = true;
    if (target === 'ai') {
      this.aiRefreshSeq += 1;
    } else if (target === 'tmux') {
      this.tmuxRefreshSeq += 1;
    } else if (target === 'forward') {
      this.fwdRefreshSeq += 1;
    }
  }

  private async openCommandEditor(
    appendSnippet: string = '',
    modeOverride: EditorInputMode = 'prompt',
    returnToTab: DrawerTab | '' = ''
  ): Promise<void> {
    this.captureT1ReturnIfOpen(returnToTab);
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
    this.editorReturnDrawerTab = this.modalReturnDrawerTab;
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
        this.recordRecentSftpFile(fullPath);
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

  private updateTabById(tabId: number, label: string, lastHost?: HostProfile, envOverride?: HostEnv): void {
    const existing = this.tabs.find((t: TabItem) => t.id === tabId);
    const nextEnv: HostEnv = envOverride ?? (label === 'local' ? 'default' : (lastHost?.env ?? existing?.env ?? 'default'));
    this.tabs = this.tabs.map((t) => {
      if (t.id === tabId) {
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

  private updateActiveTab(label: string, lastHost?: HostProfile, envOverride?: HostEnv): void {
    this.updateTabById(this.activeTabId, label, lastHost, envOverride);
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

  private jumpToLatestError(): void {
    const errRegex = '(error|panic|fatal|exception|failed|traceback)';
    this.runScrollbackSearch(errRegex, true, false);
    if (this.searchTotal === 0) {
      this.showToast('回滚缓冲中未检测到错误日志');
    } else {
      this.showToast(`已定位最新错误（共 ${this.searchTotal} 处）`);
    }
  }

  private openFilteredLogView(query: string, useRegex: boolean, caseSensitive: boolean): void {
    try {
      const raw = ohmykitty.searchFilterLines(query, useRegex, caseSensitive);
      const res = JSON.parse(raw) as SearchFilterResponse;
      if (!res.ok) {
        this.showToast(res.error ?? '过滤日志失败');
        return;
      }
      this.filteredLogLines = Array.isArray(res.lines) ? res.lines : [];
      this.filteredLogQuery = query;
      this.showFilteredLogs = true;
      this.hideKeyboard();
    } catch (_) {
      this.showToast('过滤日志异常');
    }
  }

  private openServerMonitor(): void {
    if (this.activeConnState !== 'connected') {
      this.showToast('请先连接 SSH 或 Mosh 主机后再查看服务器状态');
      return;
    }
    this.captureT1ReturnIfOpen();
    this.showConnectBar = false;
    this.showCommandPalette = false;
    this.hideKeyboard();
    this.showServerMonitor = true;
  }

  private layoutMetrics(): ResponsiveLayoutMetrics {
    return DeviceLayout.metricsFor(this.canvasWidthVp, this.canvasHeightVp, this.foldHoverEnabled);
  }

  private applySafePadding(topPx: number, sidePx: number): void {
    this.safeTopPx = topPx;
    this.safeSidePx = sidePx;
    ohmykitty.setSafePadding(topPx, sidePx, sidePx);
    if (this.hostStore) {
      this.hostStore.setSafePadding(topPx, sidePx);
    }
    this.showToast(`安全边距：顶 ${topPx}px · 左右 ${sidePx}px`);
  }

  private swapActiveSplitPanes(): void {
    if (ohmykitty.swapSplitPanes()) {
      this.activePaneIdx = ohmykitty.activePaneIndex();
      this.showToast('已交换分屏窗格位置');
    } else {
      this.showToast('请先开启分屏后再交换窗格');
    }
  }

  private prettyJson(raw: string): string {
    try {
      return JSON.stringify(JSON.parse(raw), null, 2);
    } catch (_) {
      return raw;
    }
  }

  private sendSelectedToOtherPane(text: string): void {
    const targetPane = this.activePaneIdx === 0 ? 1 : 0;
    const ok = InputRouter.sendEditorContent(this.activeTabId, targetPane, text, false, true);
    this.lastSelectedText = '';
    this.showToast(ok ? `已发送到窗格 #${targetPane + 1}` : '目标窗格不可用');
  }

  private onCreateTab(): void {
    this.saveCurrentTabRuntime();
    this.stopKeyRepeat();
    this.clearTempModifiers();
    const newId = ohmykitty.createTab();
    const nextNum = this.tabs.length + 1;
    this.tabs = [...this.tabs, { id: newId, label: `tab#${nextNum}`, env: 'default', splitMode: 'none', splitRatio: 0.5 }];
    this.activeTabId = newId;
    this.restoreTabRuntime(newId);
    this.syncActiveTabSplit();
    this.syncActiveTabConnectionUi();
    this.syncActivePaneSearchState();
    this.persistWorkspace();
  }

  private onSwitchTab(id: number): void {
    if (id === this.activeTabId) {
      return;
    }
    this.saveCurrentTabRuntime();
    this.stopKeyRepeat();
    this.clearTempModifiers();
    this.activeTabId = id;
    ohmykitty.switchTab(id);
    this.restoreTabRuntime(id);
    this.syncActiveTabSplit();
    this.syncActiveTabConnectionUi();
    this.syncActivePaneSearchState();
  }

  private onCloseTab(id: number): void {
    if (this.tabs.length <= 1) {
      return;
    }
    this.saveCurrentTabRuntime();
    const closingTab = this.tabs.find((t: TabItem) => t.id === id);
    if (closingTab) {
      const now = Date.now();
      const rec: ClosedTabRecord = {
        id: `closed_${now}_${id}`,
        closedAt: now,
        snapshot: this.buildSavedTabSnapshot(closingTab, now)
      };
      this.recentlyClosedTabs = [rec, ...this.recentlyClosedTabs].slice(0, 8);
      this.undoClosedRecord = rec;
      if (this.undoToastTimer >= 0) {
        clearTimeout(this.undoToastTimer);
      }
      this.undoToastTimer = setTimeout(() => {
        this.undoClosedRecord = null;
        this.undoToastTimer = -1;
      }, 5500);
    }

    ohmykitty.closeTab(id);
    this.tabRuntimeMap.delete(id);
    const remaining: TabItem[] = this.tabs
      .filter((t: TabItem): boolean => t.id !== id)
      .map((t: TabItem, idx: number): TabItem => {
        const nextLabel = /^tab#\d+$/.test(t.label) ? `tab#${idx + 1}` : t.label;
        return {
          id: t.id,
          label: nextLabel,
          lastHost: t.lastHost,
          env: t.env,
          splitMode: t.splitMode,
          splitRatio: t.splitRatio,
          connState: t.connState,
          reasonCode: t.reasonCode,
          reasonDetail: t.reasonDetail,
          connectedAtMs: t.connectedAtMs,
          protocol: t.protocol,
        };
      });
    this.tabs = remaining;
    if (this.activeTabId === id && remaining.length > 0) {
      this.activeTabId = remaining[remaining.length - 1].id;
      ohmykitty.switchTab(this.activeTabId);
    }
    this.restoreTabRuntime(this.activeTabId);
    this.syncActiveTabSplit();
    this.syncActiveTabConnectionUi();
    this.syncActivePaneSearchState();
    this.persistWorkspace();
  }

  private async restoreClosedTab(rec: ClosedTabRecord): Promise<void> {
    if (this.undoClosedRecord && this.undoClosedRecord.id === rec.id) {
      this.undoClosedRecord = null;
    }
    this.recentlyClosedTabs = this.recentlyClosedTabs.filter((r: ClosedTabRecord) => r.id !== rec.id);
    this.onCreateTab();
    const tid = this.activeTabId;
    const snap = rec.snapshot;
    const rt = this.getOrInitTabRuntime(tid);
    rt.sftpPath = snap.sftpPath || '.';
    rt.lastCwd = snap.lastCwd || '';
    rt.tmuxSession = snap.tmuxSession || '';
    rt.activePaneIdx = snap.activePaneIdx ?? 0;
    this.restoreTabRuntime(tid);

    if (snap.splitMode !== 'none') {
      ohmykitty.splitPane(snap.splitMode === 'h');
      this.updateActiveTabSplit(snap.splitMode, snap.splitRatio);
      ohmykitty.setSplitRatio(snap.splitRatio);
      ohmykitty.refreshSplitPanes();
    }
    if (snap.wasRemote && snap.hostId) {
      const profile = this.savedHosts.find((h: HostProfile) => h.id === snap.hostId);
      if (profile) {
        this.showToast(`已恢复标签并重连 ${profile.name}`);
        await this.connectSavedHost(profile, tid);
        return;
      }
    }
    this.showToast(`已恢复标签 ${snap.hostName || snap.label}`);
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
        const rt = this.getOrInitTabRuntime(this.activeTabId);
        rt.sftpPath = this.sftpPath;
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
    const port = active?.lastHost?.port ?? 22;
    const user = active?.lastHost?.username ?? 'user';
    const hostId = active?.lastHost?.id ?? '';
    return DraftStore.sftpKey(host, user, remotePath, port, hostId);
  }

  private sftpDraftMetaFor(remotePath: string): DraftMetaInput {
    const active = this.activeTab();
    const h = active?.lastHost;
    return {
      kind: 'sftp',
      hostLabel: h ? `${h.name} (${h.host}:${h.port})` : 'local',
      hostKey: h ? `${h.id}_${h.host}:${h.port}` : 'local',
      targetLabel: remotePath
    };
  }

  private promptDraftMetaFor(tabId: number, paneIdx: number): DraftMetaInput {
    const tab = this.tabs.find((t: TabItem) => t.id === tabId) ?? this.activeTab();
    const h = tab?.lastHost;
    return {
      kind: 'prompt',
      hostLabel: h ? `${h.name} (${h.host}:${h.port})` : (tab?.label ?? 'local'),
      hostKey: h ? `${h.id}_${h.host}:${h.port}` : 'local',
      targetLabel: `${tab?.label ?? 'local'} / Pane ${paneIdx + 1}`
    };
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

  private async createSftpItem(fullPath: string, isDir: boolean): Promise<void> {
    this.sftpBusy = true;
    try {
      const raw = isDir ? ohmykitty.sftpMkdir(fullPath) : ohmykitty.sftpCreateFile(fullPath);
      const res = JSON.parse(raw) as SftpOpResponse;
      if (res.ok) {
        this.showToast(isDir ? '已新建目录' : '已新建文件');
        this.loadSftpDir(this.sftpPath);
      } else {
        this.statusNotice = res.error ?? '创建失败';
      }
    } catch (_) {
      this.statusNotice = '创建失败';
    }
    this.sftpBusy = false;
  }

  private async renameSftpItem(oldPath: string, newPath: string): Promise<void> {
    this.sftpBusy = true;
    try {
      const raw = ohmykitty.sftpRename(oldPath, newPath);
      const res = JSON.parse(raw) as SftpOpResponse;
      if (res.ok) {
        this.showToast('重命名成功');
        this.loadSftpDir(this.sftpPath);
      } else {
        this.statusNotice = res.error ?? '重命名失败';
      }
    } catch (_) {
      this.statusNotice = '重命名失败';
    }
    this.sftpBusy = false;
  }

  private async deleteSftpItem(fullPath: string, isDir: boolean): Promise<void> {
    this.sftpBusy = true;
    try {
      const raw = ohmykitty.sftpDelete(fullPath, isDir);
      const res = JSON.parse(raw) as SftpOpResponse;
      if (res.ok) {
        this.showToast('已删除');
        this.loadSftpDir(this.sftpPath);
      } else {
        this.statusNotice = res.error ?? '删除失败';
      }
    } catch (_) {
      this.statusNotice = '删除失败';
    }
    this.sftpBusy = false;
  }

  private refreshSftpBookmarks(): void {
    if (!this.hostStore) {
      return;
    }
    const hid = this.activeTab()?.lastHost?.id ?? 'default';
    this.sftpBookmarks = this.hostStore.listSftpBookmarks(hid);
  }

  private setHandedness(mode: HandednessMode): void {
    this.handednessMode = mode;
    if (this.hostStore) {
      this.hostStore.setHandednessMode(mode);
    }
    const label = mode === 'left' ? '左手单手靠左' : (mode === 'right' ? '右手单手靠右' : '默认居中');
    this.showToast(`悬浮工具栏已设为：${label}`);
  }

  private async fallbackMoshToSsh(): Promise<void> {
    const info = this.moshBlockedBanner;
    this.moshBlockedBanner = null;
    const tid = info ? info.tabId : this.activeTabId;
    const tab = this.tabs.find((t: TabItem) => t.id === tid) ?? this.activeTab();
    const orig = tab?.lastHost;
    if (!orig) {
      this.showToast('未找到原主机配置');
      return;
    }
    const sshProfile: HostProfile = {
      id: orig.id,
      name: orig.name,
      host: orig.host,
      port: orig.port,
      username: orig.username,
      authType: orig.authType,
      protocol: 'ssh',
      env: orig.env,
      group: orig.group,
      pinned: orig.pinned,
      jumpHostId: orig.jumpHostId,
      tmuxMode: orig.tmuxMode,
      tmuxSession: orig.tmuxSession,
      encryptedSecret: orig.encryptedSecret
    };
    this.showToast(`正在无缝切回 SSH 连接 ${orig.name}...`);
    await this.connectSavedHost(sshProfile, tid);
  }

  private async pickAndUploadLocalFile(targetDir: string): Promise<void> {
    if (!this.hostContext) {
      return;
    }
    try {
      const docPicker = new picker.DocumentViewPicker(this.hostContext);
      const opts = new picker.DocumentSelectOptions();
      opts.maxSelectNumber = 10;
      const uris = await docPicker.select(opts);
      if (!uris || uris.length === 0) {
        return;
      }
      let started = 0;
      const baseDir = targetDir === '.' ? '' : targetDir;
      for (let i = 0; i < uris.length; i++) {
        const pickedUri = uris[i];
        const decodedTail = decodeURIComponent(pickedUri.split('/').pop() ?? `upload_${Date.now()}_${i}`);
        const baseName = decodedTail.replace(/[\\/:*?"<>|]/g, '_');
        const localCache = `${this.hostContext.cacheDir}/upload_${Date.now()}_${i}_${baseName}`;
        const srcFile = fileIo.openSync(pickedUri, fileIo.OpenMode.READ_ONLY);
        const dstFile = fileIo.openSync(
          localCache,
          fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC
        );
        try {
          await fileIo.copyFile(srcFile.fd, dstFile.fd);
        } finally {
          fileIo.closeSync(srcFile);
          fileIo.closeSync(dstFile);
        }
        const remoteDest = this.joinRemotePath(baseDir, baseName);
        const raw = ohmykitty.sftpStartTransfer('upload', localCache, remoteDest, 0);
        const res = JSON.parse(raw) as SftpOpResponse;
        if (res.ok) {
          started += 1;
        }
      }
      if (started > 0) {
        this.logTimeline('upload', `启动 ${started} 个批量文件上传任务`, targetDir);
        this.captureT1ReturnIfOpen();
        this.showConnectBar = false;
        this.showTransferCenter = true;
        this.showToast(`已启动 ${started} 个分块异步上传任务`);
      } else {
        this.showToast('未启动任何上传任务，请确认 SSH/Mosh 已连接');
      }
    } catch (err) {
      this.statusNotice = `本地文件选择/上传失败: ${JSON.stringify(err)}`;
    }
  }

  private async pickAndUploadImageForAi(targetDir: string): Promise<void> {
    if (!this.hostContext) {
      return;
    }
    if (this.activeConnState !== 'connected') {
      this.showToast('请先连接 SSH 或 Mosh 主机后再传图给 AI');
      return;
    }
    try {
      const docPicker = new picker.DocumentViewPicker(this.hostContext);
      const opts = new picker.DocumentSelectOptions();
      opts.maxSelectNumber = 1;
      opts.fileSuffixFilters = ['.png', '.jpg', '.jpeg', '.webp', '.gif'];
      const uris = await docPicker.select(opts);
      if (!uris || uris.length === 0) {
        return;
      }
      const pickedUri = uris[0];
      const decodedTail = decodeURIComponent(pickedUri.split('/').pop() ?? `shot_${Date.now()}.png`);
      const safeName = `${Date.now()}_${decodedTail.replace(/[\\/:*?"<>|\s]/g, '_')}`;
      const localCache = `${this.hostContext.cacheDir}/ai_img_${safeName}`;
      this.showToast(`正在上传图片 ${decodedTail}...`);

      const srcFile = fileIo.openSync(pickedUri, fileIo.OpenMode.READ_ONLY);
      const dstFile = fileIo.openSync(
        localCache,
        fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC
      );
      try {
        fileIo.copyFileSync(srcFile.fd, dstFile.fd);
      } finally {
        fileIo.closeSync(srcFile);
        fileIo.closeSync(dstFile);
      }

      const baseDir = (targetDir && targetDir !== '.') ? targetDir : (this.activeCwd || '.');
      const uploadDir = baseDir === '.' ? '.ohmykitty_uploads' : this.joinRemotePath(baseDir, '.ohmykitty_uploads');
      ohmykitty.sftpMkdir(uploadDir);
      const remoteImgPath = this.joinRemotePath(uploadDir, safeName);
      const raw = ohmykitty.sftpUploadFile(localCache, remoteImgPath);
      try {
        fileIo.unlinkSync(localCache);
      } catch (_) {
        // ignore
      }
      const res = JSON.parse(raw) as SftpOpResponse;
      if (res.ok) {
        this.captureT1ReturnIfOpen();
        this.showConnectBar = false;
        this.showToast(`图片已上传 (${this.formatBytes(res.bytes ?? 0)})，已填入 AI Prompt`);
        this.openCommandEditor(`请查看截图 @${remoteImgPath} `, 'prompt');
      } else {
        this.showToast(res.error ?? '上传图片失败');
      }
    } catch (_) {
      this.showToast('已取消选择或上传图片失败');
    }
  }

  private openGitDiffReview(cwd: string): void {
    if (this.activeConnState !== 'connected') {
      this.showToast('请先连接 SSH 或 Mosh 主机后再查看 Git Diff');
      return;
    }
    this.captureT1ReturnIfOpen();
    this.gitDiffCwd = cwd || this.activeCwd;
    this.showConnectBar = false;
    this.showCommandPalette = false;
    this.hideKeyboard();
    this.showGitDiffModal = true;
  }

  private startDevServerPreview(port: number, urlPath: string, openBrowser: boolean): void {
    this.pendingDevUrl = null;
    if (this.activeConnState !== 'connected') {
      this.showToast('请先连接 SSH 或 Mosh 主机');
      return;
    }
    try {
      const raw = ohmykitty.startLocalForward(port, '127.0.0.1', port);
      const res = JSON.parse(raw) as ForwardStartResult;
      if (!res.ok || !res.localPort) {
        this.showToast(res.error ?? '创建转发隧道失败');
        return;
      }
      const previewUrl = `http://127.0.0.1:${res.localPort}${urlPath.startsWith('/') ? urlPath : '/'}`;
      this.fwdRefreshSeq += 1;
      if (openBrowser) {
        this.showToast(`隧道已通 :${res.localPort} → 远端 :${port}，正在打开浏览器`);
        this.openExternalUrl(previewUrl);
      } else {
        this.copyTextToClipboard(previewUrl, `隧道已创建并复制：${previewUrl}`);
      }
    } catch (_) {
      this.showToast('创建开发预览隧道失败');
    }
  }

  private applyAppLanguage(lang: AppLanguageMode): void {
    this.appLanguage = lang;
    if (this.hostStore) {
      this.hostStore.setAppLanguage(lang);
    }
    try {
      if (lang === 'system') {
        i18n.System.setAppPreferredLanguage('default');
      } else {
        i18n.System.setAppPreferredLanguage(lang);
      }
      this.showToast(lang === 'system' ? '已切回跟随系统语言' : '已切换界面语言');
    } catch (_) {
      this.showToast('语言偏好已保存，重启后完全生效');
    }
  }

  private setLaunchPage(mode: LaunchPageMode): void {
    this.launchPageMode = mode;
    if (this.hostStore) {
      this.hostStore.setLaunchPage(mode);
    }
    const labels: Record<LaunchPageMode, string> = {
      'home': '启动页已设为：首页（3 秒续工作）',
      'last_workspace': '启动页已设为：上次工作区',
      'hosts': '启动页已设为：主机列表',
      'ai': '启动页已设为：AI 工作台',
      'terminal': '启动页已设为：直接进入终端'
    };
    this.showToast(labels[mode]);
  }

  private recordRecentSftpFile(remotePath: string): void {
    if (!this.projectStore || !remotePath) {
      return;
    }
    const active = this.activeTab();
    const hostId = active?.lastHost?.id ?? '';
    const hostName = active?.lastHost?.name ?? active?.label ?? 'local';
    this.recentFiles = this.projectStore.recordRecentFile(hostId, hostName, remotePath);
  }

  private buildHomeActiveTabs(): HomeActiveTabSummary[] {
    return this.tabs.map((t: TabItem): HomeActiveTabSummary => ({
      id: t.id,
      label: t.label,
      hostName: t.lastHost?.name ?? t.label,
      connState: t.connState ?? 'local',
      env: t.env ?? 'default'
    }));
  }

  private buildSearchTabEntries(): SearchTabEntry[] {
    return this.tabs.map((t: TabItem, idx: number): SearchTabEntry => ({
      id: t.id,
      displayNum: idx + 1,
      label: t.label,
      hostName: t.lastHost?.name ?? ''
    }));
  }

  private executeProjectEntryAction(project: ProjectWorkspace, action: ProjectEntryAction): void {
    const dir = project.workDir.trim();
    const rt = this.getOrInitTabRuntime(this.activeTabId);
    if (dir.length > 0) {
      rt.lastCwd = dir;
      rt.sftpPath = dir;
      this.activeCwd = dir;
      this.sftpPath = dir;
    }
    if (project.tmuxSession.length > 0) {
      rt.tmuxSession = project.tmuxSession;
    }

    if (project.splitMode !== 'none' && this.splitMode === 'none') {
      ohmykitty.splitPane(project.splitMode === 'h');
      this.updateActiveTabSplit(project.splitMode, 0.5);
      ohmykitty.refreshSplitPanes();
    }

    if (action === 'sftp') {
      this.drawerTab = 'sftp';
      this.showConnectBar = true;
      this.loadSftpDir(dir || '.');
      return;
    }
    if (action === 'git') {
      this.openGitDiffReview(dir || this.activeCwd);
      return;
    }
    if (action === 'ai') {
      this.drawerTab = 'ai';
      this.showConnectBar = true;
      this.aiRefreshSeq += 1;
      return;
    }
    if (action === 'preview' && project.devPort > 0) {
      this.startDevServerPreview(project.devPort, '/', true);
      return;
    }

    // Default 'terminal': navigate into project dir or attach configured tmux session
    setTimeout(() => {
      if (project.tmuxSession.length > 0) {
        const safeSess = this.shellQuotePath(project.tmuxSession);
        const cdCmd = dir.length > 0 ? ` -c ${this.shellQuotePath(dir)}` : '';
        const flag = this.tmuxProtectDesktop ? ' -f window-size=latest' : '';
        ohmykitty.sendInput(
          `tmux has-session -t ${safeSess} 2>/dev/null && tmux attach-session -t ${safeSess} || tmux new-session -s ${safeSess}${cdCmd}${flag}\r`
        );
      } else if (dir.length > 0 && dir !== '~') {
        const cdArg = dir.startsWith('~/') ? `"$HOME/${dir.slice(2).replace(/"/g, '\\"')}"` : this.shellQuotePath(dir);
        ohmykitty.sendInput(`cd ${cdArg}\r`);
      }
    }, 500);
  }

  private runPendingProjectAction(tabId: number): boolean {
    const pending = this.pendingProjectMap.get(tabId);
    if (!pending) {
      return false;
    }
    this.pendingProjectMap.delete(tabId);
    if (tabId === this.activeTabId) {
      this.executeProjectEntryAction(pending.project, pending.action);
    }
    return true;
  }

  private async openProjectWorkspace(project: ProjectWorkspace, action: ProjectEntryAction): Promise<void> {
    this.showHomeDashboard = false;
    this.showCommandPalette = false;
    this.showConnectBar = false;
    if (this.projectStore) {
      this.projects = this.projectStore.touchProjectOpened(project.id);
    }
    const host = this.savedHosts.find((h: HostProfile) => h.id === project.hostId);
    if (!host) {
      this.showToast(`项目「${project.name}」绑定的主机已被删除，请重新编辑绑定`);
      this.editingProject = project;
      this.showProjectForm = true;
      return;
    }

    // Reuse an already-connected tab on this host if present!
    const liveTab = this.tabs.find(
      (t: TabItem) => t.lastHost?.id === host.id && t.connState === 'connected'
    );
    if (liveTab) {
      if (liveTab.id !== this.activeTabId) {
        this.onSwitchTab(liveTab.id);
      }
      this.executeProjectEntryAction(project, action);
      this.showToast(`已切换项目：${project.name}`);
      return;
    }

    // If current tab is busy with another remote host, open a fresh tab for this project
    const active = this.activeTab();
    if (active && active.connState === 'connected' && active.lastHost?.id !== host.id) {
      this.onCreateTab();
    }
    const targetTabId = this.activeTabId;
    this.pendingProjectMap.set(targetTabId, { project: project, action: action });
    this.showToast(`正在打开项目 ${project.name} (${host.name})...`);
    const ok = await this.connectSavedHost(host, targetTabId);
    if (!ok) {
      this.pendingProjectMap.delete(targetTabId);
    }
  }

  private async openRecentFileFromHome(rec: RecentFileRecord): Promise<void> {
    this.showHomeDashboard = false;
    this.showCommandPalette = false;
    const liveTab = this.tabs.find(
      (t: TabItem) => (rec.hostId.length > 0 && t.lastHost?.id === rec.hostId && t.connState === 'connected')
    );
    if (liveTab) {
      if (liveTab.id !== this.activeTabId) {
        this.onSwitchTab(liveTab.id);
      }
      const parentDir = this.parentRemotePath(rec.remotePath);
      this.drawerTab = 'sftp';
      this.showConnectBar = true;
      this.loadSftpDir(parentDir);
      this.openRemotePathInSftp(rec.remotePath, 0);
      return;
    }
    const host = this.savedHosts.find((h: HostProfile) => h.id === rec.hostId);
    if (host) {
      this.showToast(`正在连接 ${host.name}，连接后可从 SFTP 打开 ${rec.remotePath}`);
      await this.connectSavedHost(host);
      const rt = this.getOrInitTabRuntime(this.activeTabId);
      rt.sftpPath = this.parentRemotePath(rec.remotePath);
      this.sftpPath = rt.sftpPath;
    } else {
      this.showToast('请先连接目标主机后再打开该远端文件');
    }
  }

  private executePaletteAction(act: PaletteAction): void {
    this.showCommandPalette = false;
    if (act.kind === 'project') {
      const proj = this.projects.find((p: ProjectWorkspace) => p.id === act.payload);
      if (proj) {
        this.openProjectWorkspace(proj, 'terminal');
      }
      return;
    }
    if (act.kind === 'tab') {
      const tid = parseInt(act.payload, 10);
      if (!isNaN(tid) && this.tabs.some((t: TabItem) => t.id === tid)) {
        this.showHomeDashboard = false;
        this.onSwitchTab(tid);
        this.triggerFocusFlash();
      }
      return;
    }
    if (act.kind === 'recent_file') {
      const rec = this.recentFiles.find((r: RecentFileRecord) => r.id === act.payload);
      if (rec) {
        this.openRecentFileFromHome(rec);
      }
      return;
    }
    if (act.kind === 'draft') {
      this.refreshDraftList();
      this.showHomeDashboard = false;
      this.showConnectBar = false;
      this.showDraftCenter = true;
      return;
    }
    if (act.kind === 'setting') {
      this.showHomeDashboard = false;
      if (act.payload === 'open_known_hosts') {
        if (this.hostStore) {
          this.knownHosts = this.hostStore.listKnownHosts();
        }
        this.showConnectBar = false;
        this.showKnownHostsModal = true;
      } else if (act.payload === 'open_kitty_conf') {
        this.showConnectBar = false;
        this.showKittyConfModal = true;
      } else {
        this.drawerTab = 'style';
        this.showConnectBar = true;
      }
      return;
    }
    if (act.kind === 'host') {
      const found = this.savedHosts.find((h) => h.id === act.payload);
      if (found) {
        this.showHomeDashboard = false;
        this.connectSavedHost(found);
      }
      return;
    }
    if (act.kind === 'snippet') {
      if (/\{\{\s*[a-zA-Z0-9_\u4e00-\u9fa5-]+(?:=[^}]*)?\s*\}\}/.test(act.payload)) {
        this.drawerTab = 'snippets';
        this.showConnectBar = true;
        this.showToast('请在「片段」页填写参数后执行');
        return;
      }
      ohmykitty.sendInput(act.payload);
      this.showToast(`已执行：${act.title}`);
      return;
    }
    if (act.kind === 'theme') {
      this.selectTheme(act.payload);
      this.showToast(`已切换主题：${act.payload}`);
      return;
    }
    switch (act.payload) {
      case 'open_home':
        this.showConnectBar = false;
        this.hideKeyboard();
        this.refreshDraftList();
        this.showHomeDashboard = true;
        break;
      case 'create_project':
        this.showConnectBar = false;
        this.showHomeDashboard = false;
        this.hideKeyboard();
        this.editingProject = null;
        this.showProjectForm = true;
        break;
      case 'open_ai':
        this.drawerTab = 'ai';
        this.showConnectBar = true;
        this.aiRefreshSeq += 1;
        break;
      case 'open_tmux':
        this.drawerTab = 'tmux';
        this.showConnectBar = true;
        this.tmuxRefreshSeq += 1;
        break;
      case 'open_sftp':
        this.drawerTab = 'sftp';
        this.showConnectBar = true;
        this.loadSftpDir(this.activeCwd || this.sftpPath);
        break;
      case 'open_forward':
        this.drawerTab = 'forward';
        this.showConnectBar = true;
        this.fwdRefreshSeq += 1;
        break;
      case 'open_server_monitor':
        this.openServerMonitor();
        break;
      case 'open_font_test':
        this.showConnectBar = false;
        this.hideKeyboard();
        this.showFontTestModal = true;
        break;
      case 'open_diagnostics':
        this.showConnectBar = false;
        this.hideKeyboard();
        this.showDiagnosticsModal = true;
        break;
      case 'swap_split_panes':
        this.swapActiveSplitPanes();
        break;
      case 'open_editor':
        this.openCommandEditor('', 'prompt');
        break;
      case 'open_prompt_library':
        this.showHomeDashboard = false;
        this.showConnectBar = false;
        this.hideKeyboard();
        this.showPromptLibrary = true;
        break;
      case 'open_reading_mode':
        this.showHomeDashboard = false;
        this.showConnectBar = false;
        this.hideKeyboard();
        this.showReadingMode = true;
        break;
      case 'open_timeline':
        this.showHomeDashboard = false;
        this.showConnectBar = false;
        this.hideKeyboard();
        this.showTimelineModal = true;
        break;
      case 'open_command_blocks':
        this.showHomeDashboard = false;
        this.showConnectBar = false;
        this.hideKeyboard();
        this.showCommandBlocks = true;
        break;
      case 'open_snapshot':
        this.showHomeDashboard = false;
        this.showConnectBar = false;
        this.hideKeyboard();
        this.snapshotInitialText = this.lastSelectedText;
        this.showSnapshotModal = true;
        break;
      case 'open_transfer_center':
        this.showHomeDashboard = false;
        this.showConnectBar = false;
        this.hideKeyboard();
        this.showTransferCenter = true;
        break;
      case 'open_backup':
        this.showHomeDashboard = false;
        this.showConnectBar = false;
        this.hideKeyboard();
        this.showBackupModal = true;
        break;
      case 'toggle_fold_hover':
        this.toggleFoldHoverMode();
        break;
      case 'show_crypto_info':
        if (this.activeCryptoInfo) {
          this.showCryptoModal = true;
        } else {
          this.showToast('当前为本地终端，连接 SSH/Mosh 后可查看后量子加密详情');
        }
        break;
      case 'open_feature_guide':
        this.showHomeDashboard = false;
        this.showConnectBar = false;
        this.hideKeyboard();
        this.showOnboarding = true;
        break;
      case 'open_git_diff':
        this.openGitDiffReview(this.activeCwd);
        break;
      case 'upload_image_ai':
        this.pickAndUploadImageForAi(this.activeCwd);
        break;
      case 'open_trackpad':
        this.showTrackpad = true;
        this.hideKeyboard();
        break;
      case 'open_search':
        this.showConnectBar = false;
        this.showCommandEditor = false;
        this.hideKeyboard();
        this.searchBarVisible = true;
        break;
      case 'split_h':
        ohmykitty.splitPane(true);
        this.updateActiveTabSplit('h', this.splitMode === 'h' ? this.splitRatio : 0.5);
        break;
      case 'split_v':
        ohmykitty.splitPane(false);
        this.updateActiveTabSplit('v', this.splitMode === 'v' ? this.splitRatio : 0.5);
        break;
      case 'toggle_orientation':
        this.toggleOrientation();
        break;
      case 'open_ai_alerts':
        this.showConnectBar = false;
        this.hideKeyboard();
        this.showAiAlertCenter = true;
        break;
      case 'open_draft_center':
        this.refreshDraftList();
        this.showConnectBar = false;
        this.hideKeyboard();
        this.showDraftCenter = true;
        break;
      case 'open_guide':
        this.showOnboarding = true;
        break;
      default:
        break;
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
      this.recordRecentSftpFile(full);
      this.openNativePreview(full, entry.name, nativeMime);
      return;
    }
    this.sftpBusy = true;
    try {
      const raw = ohmykitty.sftpReadFile(full);
      const res = JSON.parse(raw) as SftpReadResponse;
      if (res.ok) {
        this.recordRecentSftpFile(full);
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
        this.captureT1ReturnIfOpen();
        this.showConnectBar = false;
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
    // Use true hardware gyroscope AUTO_ROTATION so physical rotation works even if system portrait lock is on!
    let target: window.Orientation = window.Orientation.AUTO_ROTATION;
    if (mode === 'landscape') {
      target = window.Orientation.AUTO_ROTATION_LANDSCAPE;
    } else if (mode === 'portrait') {
      target = window.Orientation.PORTRAIT;
    } else if (mode === 'remember') {
      target = this.isLandscape
        ? window.Orientation.USER_ROTATION_LANDSCAPE
        : window.Orientation.USER_ROTATION_PORTRAIT;
    }
    window.getLastWindow(this.hostContext).then((win: window.Window) => {
      win.setPreferredOrientation(target);
      const labels: Record<OrientationMode, string> = {
        'system': '方向：陀螺仪自适应（全向旋转）',
        'landscape': '方向：横屏自适应',
        'portrait': '方向：锁定竖屏',
        'remember': '方向：记住上次'
      };
      this.showToast(labels[mode]);
    }).catch(() => {
      this.showToast('旋转方向切换不可用');
    });
  }

  private toggleOrientation(): void {
    if (!this.hostContext) {
      return;
    }
    const nextLand = !this.isLandscape;
    window.getLastWindow(this.hostContext).then((win: window.Window) => {
      win.setPreferredOrientation(
        nextLand ? window.Orientation.USER_ROTATION_LANDSCAPE : window.Orientation.USER_ROTATION_PORTRAIT
      );
      this.isLandscape = nextLand;
      this.showConnectBar = false;
      this.showToast(nextLand ? '已切至横屏（旋转手机可自动适配）' : '已切至竖屏（旋转手机可自动适配）');
    }).catch(() => {
      this.showToast('旋转方向切换不可用');
    });
  }

  private hasDismissiblePanel(): boolean {
    return (
      this.showConnectBar ||
      this.showCommandEditor ||
      this.showCommandPalette ||
      this.showFontTestModal ||
      this.showDiagnosticsModal ||
      this.showServerMonitor ||
      this.showKnownHostsModal ||
      this.showAiAlertCenter ||
      this.showDraftCenter ||
      this.showProjectForm ||
      this.showPromptLibrary ||
      this.showReadingMode ||
      this.showTimelineModal ||
      this.showTransferCenter ||
      this.showCommandBlocks ||
      this.showSnapshotModal ||
      this.showBackupModal ||
      (this.showPrivacyConsent && this.privacyReadOnly) ||
      this.showCryptoModal ||
      this.incomingShare !== null ||
      this.showGitDiffModal ||
      this.showFilteredLogs ||
      this.showKittyConfModal ||
      this.showOnboarding ||
      this.showTrackpad ||
      this.pendingPasteText.length > 0 ||
      this.pendingPathTarget !== null ||
      this.pendingDevUrl !== null ||
      this.pendingEntityTarget !== null
    );
  }

  private dismissActivePanels(): boolean {
    const hadAny = this.hasDismissiblePanel() || this.lastSelectedText.length > 0;
    if (!hadAny) {
      return false;
    }
    this.showConnectBar = false;
    this.showCommandEditor = false;
    this.editorReturnDrawerTab = '';
    this.modalReturnDrawerTab = '';
    this.showCommandPalette = false;
    this.showFontTestModal = false;
    this.showDiagnosticsModal = false;
    this.showServerMonitor = false;
    this.showKnownHostsModal = false;
    this.showAiAlertCenter = false;
    this.showDraftCenter = false;
    this.showProjectForm = false;
    this.editingProject = null;
    this.showPromptLibrary = false;
    this.showReadingMode = false;
    this.showTimelineModal = false;
    this.showTransferCenter = false;
    this.showCommandBlocks = false;
    this.showSnapshotModal = false;
    this.showBackupModal = false;
    if (this.privacyReadOnly) {
      this.showPrivacyConsent = false;
      this.privacyReadOnly = false;
    }
    this.showCryptoModal = false;
    this.incomingShare = null;
    this.showGitDiffModal = false;
    this.showFilteredLogs = false;
    this.showKittyConfModal = false;
    this.showOnboarding = false;
    this.showTrackpad = false;
    this.pendingPasteText = '';
    this.pendingPathTarget = null;
    this.pendingDevUrl = null;
    this.pendingEntityTarget = null;
    this.lastSelectedText = '';
    return true;
  }

  private hasOpenModal(): boolean {
    return (
      this.showHomeDashboard ||
      this.showConnectBar ||
      this.showCommandEditor ||
      this.showCommandPalette ||
      this.showFontTestModal ||
      this.showDiagnosticsModal ||
      this.showServerMonitor ||
      this.showKnownHostsModal ||
      this.showAiAlertCenter ||
      this.showDraftCenter ||
      this.showProjectForm ||
      this.showPromptLibrary ||
      this.showReadingMode ||
      this.showTimelineModal ||
      this.showTransferCenter ||
      this.showCommandBlocks ||
      this.showSnapshotModal ||
      this.showBackupModal ||
      this.showPrivacyConsent ||
      this.showCryptoModal ||
      this.incomingShare !== null ||
      this.showGitDiffModal ||
      this.showFilteredLogs ||
      this.showKittyConfModal ||
      this.showOnboarding ||
      this.sftpPreviewPath.length > 0 ||
      this.pendingPasteText.length > 0 ||
      this.pendingChallenge !== null ||
      this.pendingAuthPrompt !== null
    );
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

  private async dispatchSshOrMoshConnect(profile: HostProfile, secret: string): Promise<void> {
    this.activeCryptoInfo = null;
    const knownFp = this.hostStore ? this.hostStore.getKnownFingerprint(profile.host, profile.port) : '';
    const useMosh = profile.protocol === 'mosh';
    if (!useMosh && profile.jumpHostId) {
      // Sprint 5C: Walk multi-hop ProxyJump chain (up to 5 hops with cycle detection)
      const chain: HostProfile[] = [profile];
      const visited: Set<string> = new Set<string>([profile.id]);
      let cur: HostProfile = profile;
      while (cur.jumpHostId && chain.length < 6) {
        if (visited.has(cur.jumpHostId)) {
          break;
        }
        const nextJump = this.savedHosts.find((h) => h.id === cur.jumpHostId);
        if (!nextJump) {
          break;
        }
        visited.add(nextJump.id);
        chain.unshift(nextJump); // outermost hop first, target last
        cur = nextJump;
      }
      if (chain.length >= 2) {
        const encodedHops: string[] = [];
        for (let i = 0; i < chain.length; i++) {
          const hop = chain[i];
          const hopSec = i === chain.length - 1
            ? secret
            : (hop.encryptedSecret.length > 0 ? await KeyVault.decryptSecret(hop.encryptedSecret) : '');
          const hopFp = this.hostStore ? this.hostStore.getKnownFingerprint(hop.host, hop.port) : '';
          encodedHops.push(
            `${hop.host}\x1f${hop.port}\x1f${hop.username}\x1f${hop.authType === 'key' ? '1' : '0'}\x1f${hopFp}\x1f${hopSec}`
          );
        }
        ohmykitty.connectSshWithJumps(encodedHops);
        return;
      }
    }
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
  }

  private async connectSavedHost(
    profile: HostProfile,
    targetTabId?: number,
    skipBiometric: boolean = false
  ): Promise<boolean> {
    const tid = targetTabId !== undefined ? targetTabId : this.activeTabId;
    if (this.biometricLock && !skipBiometric) {
      this.statusNotice = '正在验证面容 / 指纹...';
      const passed = await BiometricAuth.verify(`解锁 ${profile.name} 的 SSH 凭据`);
      if (!passed) {
        this.statusNotice = '生物识别验证已取消';
        return false;
      }
    }

    this.statusNotice = '正在解密 HUKS 凭据...';
    try {
      const secret = profile.encryptedSecret.length > 0
        ? await KeyVault.decryptSecret(profile.encryptedSecret)
        : '';
      // Always bind native Rust connect call explicitly to targetTabId even across async await!
      if (!this.tabs.some((t: TabItem) => t.id === tid)) {
        this.statusNotice = '';
        return false;
      }
      if (this.activeTabId !== tid) {
        this.activeTabId = tid;
        ohmykitty.switchTab(tid);
      }
      const useMosh = profile.protocol === 'mosh';
      await this.dispatchSshOrMoshConnect(profile, secret);
      const env: HostEnv = profile.env ?? 'default';
      this.userManualDisconnect = false;
      this.stopReconnectTimer();
      ohmykitty.setPaneProd(env === 'prod');
      this.updateTabById(tid, `${useMosh ? 'mosh:' : ''}${profile.username}@${profile.host}`, profile, env);
      this.updateTabConnection(tid, 'connecting', '', '', useMosh ? 'mosh' : 'ssh');
      this.syncRemoteKeepAlive();
      this.logTimeline('connect', `连接 ${profile.name}`, `${useMosh ? 'MOSH' : 'SSH'} · ${profile.username}@${profile.host}`);
      this.statusNotice = '';
      this.showConnectBar = false;
      this.hideKeyboard();
      return true;
    } catch (err) {
      this.statusNotice = `HUKS 解密失败: ${JSON.stringify(err)}`;
      return false;
    }
  }

  private async handleSaveHostProfile(
    profile: HostProfile,
    connectNow: boolean,
    rawSecretOverride: string
  ): Promise<void> {
    if (this.hostStore) {
      this.savedHosts = this.hostStore.upsert(profile);
    }
    this.showAddForm = false;
    if (!connectNow) {
      this.showToast(`已保存主机：${profile.name}`);
      return;
    }
    // If user left password/key blank during edit, connect via HUKS decrypt of stored secret!
    if (rawSecretOverride.length === 0 && profile.encryptedSecret.length > 0) {
      await this.connectSavedHost(profile);
      return;
    }
    const useMosh = profile.protocol === 'mosh';
    try {
      await this.dispatchSshOrMoshConnect(profile, rawSecretOverride);
    } catch (err) {
      this.statusNotice = `连接初始化失败: ${JSON.stringify(err)}`;
      return;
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
  }

  private deleteHost(id: string): void {
    if (this.hostStore) {
      this.savedHosts = this.hostStore.remove(id);
      this.showToast('已删除主机配置');
    }
  }

  private toggleHostPin(id: string): void {
    if (this.hostStore) {
      this.savedHosts = this.hostStore.toggleHostPin(id);
    }
  }

  private importHostsFromConfig(profiles: HostProfile[]): void {
    if (this.hostStore) {
      this.savedHosts = this.hostStore.upsertMany(profiles);
    }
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
                      this.lastSelectedText = selected;
                      this.copyTextToClipboard(selected, `已复制 ${selected.length} 字符（可点下方操作栏）`);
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
                      this.lastSelectedText = selected;
                      this.copyTextToClipboard(selected, `已复制 ${selected.length} 字符（可点下方操作栏）`);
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
                      if (target.kind === 'dev_url' && target.url && target.port) {
                        this.pendingDevUrl = target;
                        this.hideKeyboard();
                        return;
                      }
                      if (target.kind === 'url' && target.url) {
                        this.openExternalUrl(target.url);
                        return;
                      }
                      if (target.kind === 'path' && target.path) {
                        this.pendingPathTarget = target;
                        this.hideKeyboard();
                        return;
                      }
                      if (
                        target.kind === 'ip_port' ||
                        target.kind === 'git_commit' ||
                        target.kind === 'color_hex' ||
                        target.kind === 'json'
                      ) {
                        this.pendingEntityTarget = target;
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
                if (this.dismissActivePanels()) {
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

      // Actionable AI Waiting-for-Input / Task-Completed Alert Banner (Sprint 3C + UX-1 Queue)
      if (this.activeAiAlert !== null && !this.showCommandEditor && !this.showAiAlertCenter) {
        AiAlertBanner({
          alert: this.activeAiAlert,
          unreadCount: this.unreadAiAlertCount(),
          topOffsetVp: this.broadcastActive ? 54 : (this.searchBarVisible ? 84 : 10),
          onOpenPrompt: () => {
            if (this.activeAiAlert) {
              this.jumpToAiAlert(this.activeAiAlert, true);
            }
          },
          onFocusTab: (_tid: number) => {
            if (this.activeAiAlert) {
              this.jumpToAiAlert(this.activeAiAlert, false);
            }
          },
          onOpenCenter: () => {
            this.showConnectBar = false;
            this.hideKeyboard();
            this.showAiAlertCenter = true;
          },
          onDismiss: () => {
            if (this.activeAiAlert) {
              this.markAiAlertRead(this.activeAiAlert.id);
            } else {
              this.activeAiAlert = null;
            }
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
          onRestoreAll: () => {
            this.restoreAllSavedTabs(true);
          },
          onRestoreLayoutOnly: () => {
            this.restoreAllSavedTabs(false);
          },
          onRestoreOne: (saved: SavedTabSnapshot) => {
            this.restoreSingleSavedTab(saved);
          },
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
          onJumpLatestError: () => {
            this.jumpToLatestError();
          },
          onOpenFilterView: (q: string, rx: boolean, cs: boolean) => {
            this.openFilteredLogView(q, rx, cs);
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

      // UX-1: Foreground Return Active-Focus Flash Pill
      if (this.focusFlashLabel.length > 0 && this.toastText.length === 0 && !this.hasOpenModal()) {
        Text(this.focusFlashLabel)
          .fontColor('#EDF1FF')
          .fontSize(10)
          .fontFamily('monospace')
          .padding({ left: 11, right: 11, top: 5, bottom: 5 })
          .margin({ top: this.broadcastActive ? 54 : 14 })
          .backgroundColor('#E6181B2C')
          .border({ width: 1, color: '#89B4FA', radius: 11 })
      }

      // UX-1: Recently Closed Tab Undo Bar
      if (this.undoClosedRecord !== null && !this.hasOpenModal()) {
        Row({ space: 10 }) {
          Text(`已关闭 ${this.undoClosedRecord.snapshot.hostName || this.undoClosedRecord.snapshot.label}`)
            .fontColor('#EDF1FF')
            .fontSize(11)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Button('撤销', { type: ButtonType.Normal, stateEffect: false })
            .height(24)
            .padding({ left: 10, right: 10 })
            .fontSize(10)
            .fontWeight(FontWeight.Bold)
            .fontColor('#11111B')
            .backgroundColor('#89B4FA')
            .borderRadius(7)
            .onClick(() => {
              if (this.undoClosedRecord) {
                this.restoreClosedTab(this.undoClosedRecord);
              }
            })
        }
        .padding({ left: 12, right: 8, top: 6, bottom: 6 })
        .backgroundColor('#F0161928')
        .border({ width: 1, color: '#384166', radius: 12 })
        .shadow({ radius: 18, color: '#99000000', offsetX: 0, offsetY: 6 })
        .position({ x: '50%', y: '100%' })
        .translate({ x: '-50%', y: -(this.dockBottomMarginVp() + 86) })
      }

      // Floating Frosted Capsule Dock (spacious 4-button core + hairline divider + scrollable keycaps; auto-hides behind modals)
      if (!this.hasOpenModal()) {
        if (this.dockExpanded) {
          Row({ space: 6 }) {
            Button(`T${this.activeTabDisplayNum()}`, { type: ButtonType.Normal, stateEffect: false })
              .height(32)
              .padding({ left: 9, right: 9 })
              .fontSize(11)
              .fontFamily('monospace')
              .fontWeight(FontWeight.Medium)
              .backgroundColor(this.showConnectBar ? '#89B4FA' : '#1E2133')
              .fontColor(this.showConnectBar ? '#0E1018' : '#89B4FA')
              .border({ width: 1, color: this.showConnectBar ? '#89B4FA' : '#2E334B', radius: 10 })
              .onClick(() => {
                this.showConnectBar = !this.showConnectBar;
                if (this.showConnectBar) {
                  this.hideKeyboard();
                }
              })

            Button('KB', { type: ButtonType.Normal, stateEffect: false })
              .height(32)
              .padding({ left: 9, right: 9 })
              .fontSize(11)
              .fontFamily('monospace')
              .fontWeight(FontWeight.Medium)
              .backgroundColor(this.keyboardVisible ? '#A6E3A1' : '#1E2133')
              .fontColor(this.keyboardVisible ? '#0E1018' : '#A6E3A1')
              .border({ width: 1, color: this.keyboardVisible ? '#A6E3A1' : '#2E334B', radius: 10 })
              .onClick(() => this.toggleKeyboard())

            Button('✎', { type: ButtonType.Normal, stateEffect: false })
              .height(32)
              .width(32)
              .padding(0)
              .fontSize(13)
              .backgroundColor(this.showCommandEditor ? '#94E2D5' : '#1E2133')
              .fontColor(this.showCommandEditor ? '#0E1018' : '#94E2D5')
              .border({ width: 1, color: this.showCommandEditor ? '#94E2D5' : '#2E334B', radius: 10 })
              .onClick(() => {
                if (this.showCommandEditor) {
                  this.showCommandEditor = false;
                } else {
                  this.openCommandEditor();
                }
              })

            Button('⌘', { type: ButtonType.Normal, stateEffect: false })
              .height(32)
              .width(32)
              .padding(0)
              .fontSize(13)
              .fontWeight(FontWeight.Bold)
              .backgroundColor(this.showCommandPalette ? '#B4BEFE' : '#1E2133')
              .fontColor(this.showCommandPalette ? '#0E1018' : '#B4BEFE')
              .border({ width: 1, color: this.showCommandPalette ? '#B4BEFE' : '#2E334B', radius: 10 })
              .onClick(() => {
                this.showCommandPalette = !this.showCommandPalette;
                if (this.showCommandPalette) {
                  this.showConnectBar = false;
                  this.showCommandEditor = false;
                  this.hideKeyboard();
                }
              })

            // Clean hairline divider between core tools and scrollable terminal keycaps
            Row()
              .width(1)
              .height(18)
              .backgroundColor('#2E334B')

            Scroll() {
              Row({ space: 6 }) {
                Button(KeyboardPresets.sceneBadge(this.keyboardScene), { type: ButtonType.Normal, stateEffect: false })
                  .height(32)
                  .padding({ left: 9, right: 9 })
                  .fontSize(10)
                  .fontFamily('monospace')
                  .fontWeight(FontWeight.Medium)
                  .backgroundColor(this.keyboardScene === 'shell' ? '#1E2133' : KeyboardPresets.sceneAccent(this.keyboardScene))
                  .fontColor(this.keyboardScene === 'shell' ? '#9CC2FF' : '#0E1018')
                  .border({ width: 1, color: this.keyboardScene === 'shell' ? '#2E334B' : KeyboardPresets.sceneAccent(this.keyboardScene), radius: 10 })
                  .onClick(() => {
                    this.keyboardScene = KeyboardPresets.nextScene(this.keyboardScene);
                    this.showToast(KeyboardPresets.sceneTitle(this.keyboardScene, this.nvimPreset));
                  })

                PasteButton({ icon: PasteIconStyle.LINES, buttonType: ButtonType.Normal })
                  .height(32)
                  .padding({ left: 8, right: 8 })
                  .backgroundColor('#1E2133')
                  .iconColor('#F9E2AF')
                  .iconSize(13)
                  .borderWidth(1)
                  .borderColor('#2E334B')
                  .borderRadius(10)
                  .onClick((_event: ClickEvent, result: PasteButtonOnClickResult) => {
                    if (result === PasteButtonOnClickResult.SUCCESS) {
                      this.pasteFromClipboard();
                    }
                  })

                ForEach(
                  KeyboardPresets.keysForScene(
                    this.keyboardScene,
                    this.nvimPreset,
                    this.nvimLeader,
                    this.kittyKeyboard
                  ),
                  (k: VirtualKey) => {
                    Button(k.modifier === 'ctrl' ? this.ctrlButtonLabel() : k.label, { type: ButtonType.Normal, stateEffect: false })
                      .height(32)
                      .padding({ left: 10, right: 10 })
                      .fontSize(11)
                      .fontFamily('monospace')
                      .fontWeight(FontWeight.Medium)
                      .backgroundColor(
                        k.modifier === 'ctrl' && this.ctrlMode === 'locked'
                          ? '#FAB387'
                          : ((k.modifier === 'ctrl' && this.ctrlMode === 'oneshot') || (k.modifier === 'alt' && this.altActive)
                              ? '#89B4FA'
                              : (this.keyboardScene === 'vim' ? '#242038' :
                                (this.keyboardScene === 'ai' ? '#29201D' :
                                (this.keyboardScene === 'code' ? '#1B2923' : '#1E2133'))))
                      )
                      .fontColor(
                        (k.modifier === 'ctrl' && this.ctrlMode !== 'off') || (k.modifier === 'alt' && this.altActive)
                          ? '#0E1018'
                          : (this.keyboardScene === 'vim' ? '#E2D4FA' :
                            (this.keyboardScene === 'ai' ? '#FCE2CC' :
                            (this.keyboardScene === 'code' ? '#C9F2D4' : '#DCE3F8')))
                      )
                      .border({ width: 1, color: '#2B3047', radius: 10 })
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
                  },
                  (k: VirtualKey) => `${this.keyboardScene}_${this.nvimPreset}_${k.label}_${k.modifier === 'ctrl' ? this.ctrlMode : ''}`
                )
              }
              .padding({ left: 2, right: 4 })
            }
            .scrollable(ScrollDirection.Horizontal)
            .scrollBar(BarState.Off)
            .layoutWeight(1)

            Button('▾', { type: ButtonType.Normal, stateEffect: false })
              .height(32)
              .width(28)
              .padding(0)
              .fontSize(12)
              .backgroundColor('#1E2133')
              .fontColor('#8A93B0')
              .border({ width: 1, color: '#2B3047', radius: 10 })
              .onClick(() => {
                this.dockExpanded = false;
              })
          }
          .width(this.layoutMetrics().dockWidthPercent)
          .constraintSize({ maxWidth: this.layoutMetrics().dockMaxWidthVp })
          .height(46)
          .padding({ left: 8, right: 8 })
          .position({ x: '50%', y: '100%' })
          .markAnchor({ x: '50%', y: 46 + this.dockBottomMarginVp() })
          .animation({ duration: 160, curve: Curve.EaseOut })
          .backgroundColor('#EB131520')
          .border({ width: 1, color: '#343952', radius: 18 })
          .shadow({ radius: 24, color: '#99000000', offsetX: 0, offsetY: 8 })
        } else {
          Button('⌨', { type: ButtonType.Normal, stateEffect: false })
            .width(44)
            .height(36)
            .fontSize(15)
            .fontColor('#DCE3F8')
            .backgroundColor('#D9131520')
            .border({ width: 1, color: '#343952', radius: 13 })
            .shadow({ radius: 16, color: '#77000000', offsetX: 0, offsetY: 5 })
            .position({
              x: this.handednessMode === 'left' ? '0%' : '100%',
              y: '100%'
            })
            .markAnchor({
              x: this.handednessMode === 'left' ? -14 : 58,
              y: 36 + this.dockBottomMarginVp()
            })
            .animation({ duration: 160, curve: Curve.EaseOut })
            .onClick(() => {
              this.dockExpanded = true;
            })
        }
      }

      // Universal click-outside dismiss scrim: tapping outside ANY open panel closes it without summoning keyboard!
      if (this.hasDismissiblePanel()) {
        Row()
          .width('100%')
          .height('100%')
          .backgroundColor(this.showTrackpad ? Color.Transparent : '#55000000')
          .onClick(() => {
            this.dismissActivePanels();
            this.hideKeyboard();
          })
      }

      // Flagship Obsidian Glass T1 Control Sheet:
      // Sticky Header + Sticky Recessed Segmented Tabs + Top-Aligned Scrollable Body (ZERO top clipping!)
      if (this.showConnectBar) {
        Column({ space: this.isLandscape ? 8 : 10 }) {
          // ZONE 1 (STICKY): Crisp Session Header Bar — NEVER clips or scrolls away
          Row({ space: 6 }) {
            Row()
              .width(7)
              .height(7)
              .borderRadius(4)
              .backgroundColor(
                this.activeConnState === 'connected'
                  ? '#A6E3A1'
                  : (this.activeTabLabel() === 'local' ? '#89B4FA' : '#F9E2AF')
              )

            Text(this.activeTabLabel())
              .fontColor('#EEF2FF')
              .fontSize(13)
              .fontFamily('monospace')
              .fontWeight(FontWeight.Bold)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)

            if (this.activeConnState === 'connected' && this.activeCryptoInfo) {
              Button(
                this.activeCryptoInfo.protocol.includes('Mosh') ? 'OCB3' : 'PQ',
                { type: ButtonType.Normal, stateEffect: false }
              )
                .height(24)
                .padding({ left: 7, right: 7 })
                .fontSize(9.5)
                .fontFamily('monospace')
                .fontWeight(FontWeight.Bold)
                .fontColor('#A6E3A1')
                .backgroundColor('#15271F')
                .border({ width: 1, color: '#2D5C43', radius: 7 })
                .onClick(() => {
                  this.captureT1ReturnIfOpen();
                  this.showConnectBar = false;
                  this.showCryptoModal = true;
                })
            }

            Button('首页', { type: ButtonType.Normal, stateEffect: false })
              .height(25)
              .padding({ left: 8, right: 8 })
              .fontSize(10)
              .fontColor('#9CC2FF')
              .backgroundColor('#171D30')
              .border({ width: 1, color: '#2B3859', radius: 7 })
              .onClick(() => {
                this.captureT1ReturnIfOpen();
                this.showConnectBar = false;
                this.hideKeyboard();
                this.refreshDraftList();
                this.showHomeDashboard = true;
              })

            if (this.activeConnState === 'connected') {
              Button('监控', { type: ButtonType.Normal, stateEffect: false })
                .height(25)
                .padding({ left: 8, right: 8 })
                .fontSize(10)
                .fontColor('#94E2D5')
                .backgroundColor('#152429')
                .border({ width: 1, color: '#2A4A52', radius: 7 })
                .onClick(() => this.openServerMonitor())
            }

            if (this.activeTab()?.lastHost) {
              Button($r('app.string.btn_reconn'), { type: ButtonType.Normal, stateEffect: false })
                .height(25)
                .padding({ left: 8, right: 8 })
                .fontSize(10)
                .fontColor('#A6E3A1')
                .backgroundColor('#1A1D2D')
                .border({ width: 1, color: '#2D324A', radius: 7 })
                .onClick(() => {
                  const last = this.activeTab()?.lastHost;
                  if (last) {
                    this.connectSavedHost(last);
                  }
                })
            }

            Button(this.isLandscape ? '竖屏' : '横屏', { type: ButtonType.Normal, stateEffect: false })
              .height(25)
              .padding({ left: 8, right: 8 })
              .fontSize(10)
              .fontColor('#BAC2DE')
              .backgroundColor('#1A1D2D')
              .border({ width: 1, color: '#2D324A', radius: 7 })
              .onClick(() => {
                this.toggleOrientation();
              })

            if (this.activeTabLabel() !== 'local' && !this.activeTabLabel().startsWith('tab#')) {
              Button($r('app.string.btn_disc'), { type: ButtonType.Normal, stateEffect: false })
                .height(25)
                .padding({ left: 8, right: 8 })
                .fontSize(10)
                .fontColor('#F38BA8')
                .backgroundColor('#231822')
                .border({ width: 1, color: '#452A38', radius: 7 })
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
              .height(25)
              .padding(0)
              .fontSize(11)
              .fontColor('#9399B2')
              .backgroundColor('#1A1D2D')
              .border({ width: 1, color: '#2D324A', radius: 7 })
              .onClick(() => {
                this.showConnectBar = false;
              })
          }
          .width('100%')
          .padding({ bottom: 6 })
          .border({ width: { bottom: 1 }, color: '#22263A' })

          // ZONE 2 (STICKY): Recessed Segmented Tab Bar — always reachable, zero scroll loss
          Scroll() {
            Row({ space: 3 }) {
              Button($r('app.string.tab_hosts'), { type: ButtonType.Normal, stateEffect: false })
                .height(28)
                .padding({ left: 12, right: 12 })
                .fontSize(11)
                .fontWeight(this.drawerTab === 'hosts' ? FontWeight.Bold : FontWeight.Normal)
                .fontColor(this.drawerTab === 'hosts' ? '#EEF2FF' : '#7C839E')
                .backgroundColor(this.drawerTab === 'hosts' ? '#252940' : Color.Transparent)
                .border({
                  width: this.drawerTab === 'hosts' ? 1 : 0,
                  color: '#3B4266',
                  radius: 8
                })
                .animation({ duration: 120, curve: Curve.EaseOut })
                .onClick(() => { this.drawerTab = 'hosts'; })

              Button($r('app.string.tab_ai'), { type: ButtonType.Normal, stateEffect: false })
                .height(28)
                .padding({ left: 12, right: 12 })
                .fontSize(11)
                .fontWeight(this.drawerTab === 'ai' ? FontWeight.Bold : FontWeight.Normal)
                .fontColor(this.drawerTab === 'ai' ? '#D6B8FF' : '#7C839E')
                .backgroundColor(this.drawerTab === 'ai' ? '#292140' : Color.Transparent)
                .border({
                  width: this.drawerTab === 'ai' ? 1 : 0,
                  color: '#4E3D7A',
                  radius: 8
                })
                .animation({ duration: 120, curve: Curve.EaseOut })
                .onClick(() => {
                  this.drawerTab = 'ai';
                  this.aiRefreshSeq += 1;
                })

              Button($r('app.string.tab_tmux'), { type: ButtonType.Normal, stateEffect: false })
                .height(28)
                .padding({ left: 12, right: 12 })
                .fontSize(11)
                .fontWeight(this.drawerTab === 'tmux' ? FontWeight.Bold : FontWeight.Normal)
                .fontColor(this.drawerTab === 'tmux' ? '#94E2D5' : '#7C839E')
                .backgroundColor(this.drawerTab === 'tmux' ? '#1B3036' : Color.Transparent)
                .border({
                  width: this.drawerTab === 'tmux' ? 1 : 0,
                  color: '#325A63',
                  radius: 8
                })
                .animation({ duration: 120, curve: Curve.EaseOut })
                .onClick(() => {
                  this.drawerTab = 'tmux';
                  this.tmuxRefreshSeq += 1;
                })

              Button($r('app.string.tab_sftp'), { type: ButtonType.Normal, stateEffect: false })
                .height(28)
                .padding({ left: 12, right: 12 })
                .fontSize(11)
                .fontWeight(this.drawerTab === 'sftp' ? FontWeight.Bold : FontWeight.Normal)
                .fontColor(this.drawerTab === 'sftp' ? '#EEF2FF' : '#7C839E')
                .backgroundColor(this.drawerTab === 'sftp' ? '#252940' : Color.Transparent)
                .border({
                  width: this.drawerTab === 'sftp' ? 1 : 0,
                  color: '#3B4266',
                  radius: 8
                })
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
                .height(28)
                .padding({ left: 12, right: 12 })
                .fontSize(11)
                .fontWeight(this.drawerTab === 'snippets' ? FontWeight.Bold : FontWeight.Normal)
                .fontColor(this.drawerTab === 'snippets' ? '#EEF2FF' : '#7C839E')
                .backgroundColor(this.drawerTab === 'snippets' ? '#252940' : Color.Transparent)
                .border({
                  width: this.drawerTab === 'snippets' ? 1 : 0,
                  color: '#3B4266',
                  radius: 8
                })
                .animation({ duration: 120, curve: Curve.EaseOut })
                .onClick(() => { this.drawerTab = 'snippets'; })

              Button($r('app.string.tab_forward'), { type: ButtonType.Normal, stateEffect: false })
                .height(28)
                .padding({ left: 12, right: 12 })
                .fontSize(11)
                .fontWeight(this.drawerTab === 'forward' ? FontWeight.Bold : FontWeight.Normal)
                .fontColor(this.drawerTab === 'forward' ? '#EEF2FF' : '#7C839E')
                .backgroundColor(this.drawerTab === 'forward' ? '#252940' : Color.Transparent)
                .border({
                  width: this.drawerTab === 'forward' ? 1 : 0,
                  color: '#3B4266',
                  radius: 8
                })
                .animation({ duration: 120, curve: Curve.EaseOut })
                .onClick(() => {
                  this.drawerTab = 'forward';
                  this.fwdRefreshSeq += 1;
                })

              Button($r('app.string.tab_style'), { type: ButtonType.Normal, stateEffect: false })
                .height(28)
                .padding({ left: 12, right: 12 })
                .fontSize(11)
                .fontWeight(this.drawerTab === 'style' ? FontWeight.Bold : FontWeight.Normal)
                .fontColor(this.drawerTab === 'style' ? '#EEF2FF' : '#7C839E')
                .backgroundColor(this.drawerTab === 'style' ? '#252940' : Color.Transparent)
                .border({
                  width: this.drawerTab === 'style' ? 1 : 0,
                  color: '#3B4266',
                  radius: 8
                })
                .animation({ duration: 120, curve: Curve.EaseOut })
                .onClick(() => { this.drawerTab = 'style'; })
            }
            .padding({ left: 2, right: 2 })
          }
          .scrollable(ScrollDirection.Horizontal)
          .scrollBar(BarState.Off)
          .width('100%')
          .padding(3)
          .backgroundColor('#0F111B')
          .border({ width: 1, color: '#23273B', radius: 10 })

          // ZONE 3 (SCROLLABLE, TOP-ALIGNED): Compact Workspace Strip + Active Tab Content
          Scroll() {
            Column({ space: 9 }) {
              // Compact Workspace Strip (Tabs + Split controls)
              Column({ space: 7 }) {
                Row({ space: 6 }) {
                  Text('工作区')
                    .fontColor('#6F7691')
                    .fontSize(10)
                    .fontWeight(FontWeight.Medium)
                  if (this.activeCwd.length > 0) {
                    Text(this.activeCwd.split('/').pop() || '/')
                      .fontColor('#94E2D5')
                      .fontSize(9.5)
                      .fontFamily('monospace')
                      .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                      .backgroundColor('#152429')
                      .border({ width: 1, color: '#27464F', radius: 5 })
                      .onClick(() => {
                        this.drawerTab = 'sftp';
                        this.loadSftpDir(this.activeCwd);
                      })
                  }
                  Blank()

                  Button('◫ H', { type: ButtonType.Normal, stateEffect: false })
                    .height(22)
                    .padding({ left: 7, right: 7 })
                    .fontSize(10)
                    .fontFamily('monospace')
                    .fontColor(this.splitMode === 'h' ? '#9CC2FF' : '#9AA2BE')
                    .backgroundColor(this.splitMode === 'h' ? '#1E2A45' : '#1A1D2D')
                    .border({ width: 1, color: this.splitMode === 'h' ? '#5882CC' : '#2C3047', radius: 6 })
                    .onClick(() => {
                      ohmykitty.splitPane(true);
                      this.updateActiveTabSplit('h', this.splitMode === 'h' ? this.splitRatio : 0.5);
                      this.showConnectBar = false;
                    })

                  Button('⬓ V', { type: ButtonType.Normal, stateEffect: false })
                    .height(22)
                    .padding({ left: 7, right: 7 })
                    .fontSize(10)
                    .fontFamily('monospace')
                    .fontColor(this.splitMode === 'v' ? '#9CC2FF' : '#9AA2BE')
                    .backgroundColor(this.splitMode === 'v' ? '#1E2A45' : '#1A1D2D')
                    .border({ width: 1, color: this.splitMode === 'v' ? '#5882CC' : '#2C3047', radius: 6 })
                    .onClick(() => {
                      ohmykitty.splitPane(false);
                      this.updateActiveTabSplit('v', this.splitMode === 'v' ? this.splitRatio : 0.5);
                      this.showConnectBar = false;
                    })

                  if (this.splitMode !== 'none') {
                    Button('⇄', { type: ButtonType.Normal, stateEffect: false })
                      .height(22)
                      .padding({ left: 7, right: 7 })
                      .fontSize(10)
                      .fontColor('#94E2D5')
                      .backgroundColor('#162429')
                      .border({ width: 1, color: '#2B4D55', radius: 6 })
                      .onClick(() => {
                        this.swapActiveSplitPanes();
                      })

                    Button(this.broadcastActive ? '广播 ON' : '广播', { type: ButtonType.Normal, stateEffect: false })
                      .height(22)
                      .padding({ left: 7, right: 7 })
                      .fontSize(10)
                      .fontColor(this.broadcastActive ? '#11111B' : '#F9E2AF')
                      .backgroundColor(this.broadcastActive ? '#F38BA8' : '#1A1D2D')
                      .border({ width: 1, color: this.broadcastActive ? '#F38BA8' : '#2C3047', radius: 6 })
                      .onClick(() => {
                        ohmykitty.setBroadcast(!this.broadcastActive);
                      })

                    Button('单窗', { type: ButtonType.Normal, stateEffect: false })
                      .height(22)
                      .padding({ left: 7, right: 7 })
                      .fontSize(10)
                      .fontColor('#F38BA8')
                      .backgroundColor('#231822')
                      .border({ width: 1, color: '#452A38', radius: 6 })
                      .onClick(() => {
                        ohmykitty.closeSplit();
                        this.updateActiveTabSplit('none', 0.5);
                      })
                  }
                }
                .width('100%')

                Scroll() {
                  Row({ space: 6 }) {
                    ForEach(this.tabs, (tab: TabItem, idx: number) => {
                      Row({ space: 5 }) {
                        Text(`#${idx + 1} ${tab.label}`)
                          .fontSize(11)
                          .fontFamily('monospace')
                          .fontWeight(this.activeTabId === tab.id ? FontWeight.Medium : FontWeight.Normal)
                          .fontColor(this.activeTabId === tab.id ? '#9CC2FF' : '#9AA2BE')
                          .onClick(() => this.onSwitchTab(tab.id))
                        if (this.tabs.length > 1) {
                          Text('✕')
                            .fontSize(10)
                            .fontColor('#787F99')
                            .padding({ left: 2 })
                            .onClick(() => this.onCloseTab(tab.id))
                        }
                      }
                      .height(27)
                      .padding({ left: 10, right: 10 })
                      .backgroundColor(this.activeTabId === tab.id ? '#1C263E' : '#131522')
                      .border({
                        width: 1,
                        color: this.activeTabId === tab.id ? '#4E74B8' : '#25293E',
                        radius: 8
                      })
                    }, (tab: TabItem, idx: number) => `${tab.id}_${idx}_${tab.label}_${this.activeTabId === tab.id}`)

                    Button('+ 标签', { type: ButtonType.Normal, stateEffect: false })
                      .height(27)
                      .padding({ left: 10, right: 10 })
                      .fontSize(11)
                      .fontFamily('monospace')
                      .fontColor('#8C94B0')
                      .backgroundColor('#131522')
                      .border({ width: 1, color: '#2A2F46', radius: 8 })
                      .onClick(() => this.onCreateTab())

                    if (this.recentlyClosedTabs.length > 0) {
                      Button(`↺ 恢复 (${this.recentlyClosedTabs.length})`, { type: ButtonType.Normal, stateEffect: false })
                        .height(27)
                        .padding({ left: 9, right: 9 })
                        .fontSize(10)
                        .fontFamily('monospace')
                        .fontColor('#F9E2AF')
                        .backgroundColor('#211D16')
                        .border({ width: 1, color: '#453B27', radius: 8 })
                        .onClick(() => {
                          const latest = this.recentlyClosedTabs[0];
                          if (latest) {
                            this.restoreClosedTab(latest);
                          }
                        })
                    }
                  }
                }
                .scrollable(ScrollDirection.Horizontal)
                .scrollBar(BarState.Off)
                .width('100%')
              }
              .width('100%')
              .padding(9)
              .backgroundColor('#161826')
              .border({ width: 1, color: '#25293E', radius: 11 })

          if (this.statusNotice.length > 0) {
            Text(this.statusNotice)
              .fontColor('#A6E3A1')
              .fontSize(11)
              .width('100%')
              .padding({ left: 4, right: 4 })
          }

          // ZONE 4: Tab Content
          // TAB 1: HOSTS (Modular HostManagerPanel with Edit Host + HUKS preservation)
          if (this.drawerTab === 'hosts') {
            HostManagerPanel({
              savedHosts: this.savedHosts,
              forceAddForm: this.showAddForm,
              onConnectHost: (item: HostProfile) => this.connectSavedHost(item),
              onSaveHost: (profile: HostProfile, connectNow: boolean, rawSecretOverride: string) => {
                this.handleSaveHostProfile(profile, connectNow, rawSecretOverride);
              },
              onDeleteHost: (id: string) => this.deleteHost(id),
              onTogglePin: (id: string) => this.toggleHostPin(id),
              onImportHosts: (profiles: HostProfile[]) => this.importHostsFromConfig(profiles),
              onStatusMessage: (msg: string) => {
                this.statusNotice = msg;
              }
            })
          }

          // TAB 2: AI WORKBENCH MVP (Sprint 3C: Sessions + 1-tap Enter + Prompt + Alerts)
          if (this.drawerTab === 'ai') {
            AiPanel({
              isRemoteConnected: this.activeConnState === 'connected',
              hostLabel: this.activeTabLabel(),
              activeCwd: this.activeCwd,
              protectDesktopSize: this.tmuxProtectDesktop,
              notificationsEnabled: this.aiNotifyEnabled,
              unreadAlertCount: this.unreadAiAlertCount(),
              refreshTrigger: this.aiRefreshSeq,
              onToggleNotifications: (enabled: boolean) => {
                this.toggleAiNotifications(enabled);
              },
              onOpenPromptLibrary: () => {
                this.captureT1ReturnIfOpen('ai');
                this.showConnectBar = false;
                this.hideKeyboard();
                this.showPromptLibrary = true;
              },
              onOpenReadingMode: () => {
                this.captureT1ReturnIfOpen('ai');
                this.showConnectBar = false;
                this.hideKeyboard();
                this.showReadingMode = true;
              },
              onOpenTimeline: () => {
                this.captureT1ReturnIfOpen('ai');
                this.showConnectBar = false;
                this.hideKeyboard();
                this.showTimelineModal = true;
              },
              onOpenAlertCenter: () => {
                this.captureT1ReturnIfOpen('ai');
                this.showConnectBar = false;
                this.hideKeyboard();
                this.showAiAlertCenter = true;
              },
              onEnteredSession: (label: string, readOnly: boolean, openPromptAfter: boolean) => {
                this.logTimeline('ai_launch', readOnly ? `旁观 ${label}` : `进入 ${label}`, this.activeCwd);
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
                this.openCommandEditor('', 'prompt', 'ai');
              },
              onOpenGitDiff: (cwd: string) => {
                this.openGitDiffReview(cwd);
              },
              onUploadImageToAi: (cwd: string) => {
                this.pickAndUploadImageForAi(cwd);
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
              bookmarks: this.sftpBookmarks,
              busy: this.sftpBusy,
              isRemoteConnected: this.activeConnState === 'connected',
              onNavigate: (path: string) => this.loadSftpDir(path),
              onToggleBookmark: (dirPath: string) => {
                if (this.hostStore) {
                  const hid = this.activeTab()?.lastHost?.id ?? 'default';
                  this.sftpBookmarks = this.hostStore.toggleSftpBookmark(hid, dirPath);
                  this.showToast(this.sftpBookmarks.includes(dirPath) ? '已收藏目录' : '已取消收藏');
                }
              },
              onOpenTransferCenter: () => {
                this.captureT1ReturnIfOpen('sftp');
                this.showConnectBar = false;
                this.hideKeyboard();
                this.showTransferCenter = true;
              },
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
              onCreateItem: (fullPath: string, isDir: boolean) => {
                this.createSftpItem(fullPath, isDir);
              },
              onRenameItem: (oldPath: string, newPath: string) => {
                this.renameSftpItem(oldPath, newPath);
              },
              onDeleteItem: (fullPath: string, isDir: boolean) => {
                this.deleteSftpItem(fullPath, isDir);
              },
              onUploadLocalFile: (targetDir: string) => {
                this.pickAndUploadLocalFile(targetDir);
              },
            })
          }

          // TAB 4: SNIPPETS (Sprint 4D: Parameterized Templates {{var=default}})
          if (this.drawerTab === 'snippets') {
            SnippetsPanel({
              snippets: this.snippets,
              onRunCommand: (cmd: string, appendEnter: boolean) => {
                const payload = appendEnter ? (cmd.endsWith('\r') ? cmd : `${cmd}\r`) : cmd.replace(/[\r\n]+$/g, '');
                ohmykitty.sendInput(payload);
                this.showConnectBar = false;
              },
              onAddSnippet: (label: string, cmd: string) => {
                if (this.hostStore) {
                  this.snippets = this.hostStore.addSnippet(label, cmd);
                  this.showToast('已保存命令片段');
                }
              },
              onRemoveSnippet: (id: string) => {
                if (this.hostStore) {
                  this.snippets = this.hostStore.removeSnippet(id);
                }
              },
              onStatusMessage: (msg: string) => {
                this.statusNotice = msg;
              }
            })
          }

          // TAB 5: SSH/MOSH LOCAL PORT FORWARDING (-L) WITH ACTIVE TUNNEL LIST & STOP (Sprint 4B)
          if (this.drawerTab === 'forward') {
            PortForwardPanel({
              isRemoteConnected: this.activeConnState === 'connected',
              refreshTrigger: this.fwdRefreshSeq,
              onOpenBrowserUrl: (url: string) => {
                this.openExternalUrl(url);
              },
              onCopyText: (text: string, msg: string) => this.copyTextToClipboard(text, msg),
              onToast: (msg: string) => this.showToast(msg),
            })
          }

          // TAB 6: STYLE & TERMINAL PREFERENCES (Font + Language + Orientation + Themes + Security)
          if (this.drawerTab === 'style') {
            Column({ space: 10 }) {
              // Font Size Row (+ 80-col portrait fit preset!)
              Row({ space: 6 }) {
                Text($r('app.string.settings_font'))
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

              // Language Switcher Card (System / 简体中文 / 繁體中文 / English)
              Column({ space: 7 }) {
                Text($r('app.string.lang_title'))
                  .fontColor('#6C7086')
                  .fontSize(10)
                  .fontWeight(FontWeight.Medium)
                  .width('100%')

                Row({ space: 2 }) {
                  ForEach(['system', 'zh-Hans', 'zh-Hant', 'en-Latn'] as AppLanguageMode[], (lg: AppLanguageMode) => {
                    Button(
                      lg === 'system' ? $r('app.string.lang_system') :
                      (lg === 'zh-Hans' ? '简体中文' : (lg === 'zh-Hant' ? '繁體中文' : 'English')),
                      { type: ButtonType.Normal, stateEffect: false }
                    )
                      .layoutWeight(1)
                      .height(28)
                      .padding(0)
                      .fontSize(10)
                      .fontWeight(this.appLanguage === lg ? FontWeight.Medium : FontWeight.Normal)
                      .fontColor(this.appLanguage === lg ? '#E2E8F8' : '#7F849C')
                      .backgroundColor(this.appLanguage === lg ? '#2A2D42' : Color.Transparent)
                      .borderRadius(7)
                      .onClick(() => this.applyAppLanguage(lg))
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
                  Text($r('app.string.settings_theme'))
                    .fontColor('#6C7086')
                    .fontSize(10)
                    .fontWeight(FontWeight.Medium)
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
                      this.captureT1ReturnIfOpen('style');
                      this.showConnectBar = false;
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

              // Neovim Distro Preset & Custom Leader Key Card (Sprint 4C)
              Column({ space: 7 }) {
                Text('Neovim / Vim 快捷键预设与 Leader Key')
                  .fontColor('#6C7086')
                  .fontSize(10)
                  .fontWeight(FontWeight.Medium)
                  .width('100%')

                Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Start }) {
                  ForEach(
                    ['lazyvim', 'nvim_default', 'vim', 'astronvim', 'nvchad'] as NvimPresetId[],
                    (np: NvimPresetId) => {
                      Button(KeyboardPresets.nvimPresetLabel(np), { type: ButtonType.Normal, stateEffect: false })
                        .height(26)
                        .padding({ left: 9, right: 9 })
                        .margin({ right: 5, bottom: 5 })
                        .fontSize(10)
                        .fontColor(this.nvimPreset === np ? '#11111B' : '#BAC2DE')
                        .backgroundColor(this.nvimPreset === np ? '#CBA6F7' : '#161724')
                        .border({ width: 1, color: this.nvimPreset === np ? '#CBA6F7' : '#2A2C3E', radius: 7 })
                        .onClick(() => {
                          this.nvimPreset = np;
                          if (this.hostStore) {
                            this.hostStore.setNvimPreset(np);
                          }
                          this.showToast(`已切换编辑器预设：${KeyboardPresets.nvimPresetLabel(np)}`);
                        })
                    }
                  )
                }
                .width('100%')

                Row({ space: 6 }) {
                  Text('Leader:')
                    .fontColor('#9399B2')
                    .fontSize(10)
                  ForEach([' ', ',', '\\'] as LeaderKeyId[], (lk: LeaderKeyId) => {
                    Button(KeyboardPresets.leaderLabel(lk), { type: ButtonType.Normal, stateEffect: false })
                      .layoutWeight(1)
                      .height(26)
                      .padding(0)
                      .fontSize(10)
                      .fontFamily('monospace')
                      .fontColor(this.nvimLeader === lk ? '#11111B' : '#94E2D5')
                      .backgroundColor(this.nvimLeader === lk ? '#94E2D5' : '#161724')
                      .border({ width: 1, color: this.nvimLeader === lk ? '#94E2D5' : '#2A2C3E', radius: 6 })
                      .onClick(() => {
                        this.nvimLeader = lk;
                        if (this.hostStore) {
                          this.hostStore.setNvimLeader(lk);
                        }
                        this.showToast(`Leader Key 已设为 ${KeyboardPresets.leaderLabel(lk)}`);
                      })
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
                  Text($r('app.string.settings_biometric'))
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
                        ? '已开启 HUKS 生物识别锁'
                        : '已关闭生物识别锁';
                    })
                }
                .width('100%')

                Row() {
                  Text($r('app.string.settings_kitty_kb'))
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
                  Text($r('app.string.settings_kitty_gfx'))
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
                Row({ space: 6 }) {
                  Button('字体对齐与边距', { type: ButtonType.Normal, stateEffect: false })
                    .layoutWeight(1)
                    .height(28)
                    .fontSize(10)
                    .fontColor('#CBA6F7')
                    .backgroundColor('#242038')
                    .border({ width: 1, color: '#453C5C', radius: 7 })
                    .onClick(() => {
                      this.captureT1ReturnIfOpen('style');
                      this.showConnectBar = false;
                      this.showFontTestModal = true;
                    })
                  Button('GPU 诊断与自检', { type: ButtonType.Normal, stateEffect: false })
                    .layoutWeight(1)
                    .height(28)
                    .fontSize(10)
                    .fontColor('#94E2D5')
                    .backgroundColor('#18292E')
                    .border({ width: 1, color: '#2F555D', radius: 7 })
                    .onClick(() => {
                      this.captureT1ReturnIfOpen('style');
                      this.showConnectBar = false;
                      this.showDiagnosticsModal = true;
                    })
                }
                .width('100%')

                Row({ space: 6 }) {
                  Button('换机备份 / 脱敏诊断', { type: ButtonType.Normal, stateEffect: false })
                    .layoutWeight(1)
                    .height(28)
                    .fontSize(10)
                    .fontColor('#A6E3A1')
                    .backgroundColor('#16261C')
                    .border({ width: 1, color: '#2E5238', radius: 7 })
                    .onClick(() => {
                      this.captureT1ReturnIfOpen('style');
                      this.showConnectBar = false;
                      this.showBackupModal = true;
                    })
                  Button(this.foldHoverEnabled ? '悬停触控 ON' : '悬停触控模式', { type: ButtonType.Normal, stateEffect: false })
                    .layoutWeight(1)
                    .height(28)
                    .fontSize(10)
                    .fontColor(this.foldHoverEnabled ? '#11111B' : '#F9E2AF')
                    .backgroundColor(this.foldHoverEnabled ? '#F9E2AF' : '#252118')
                    .border({ width: 1, color: '#564C32', radius: 7 })
                    .onClick(() => {
                      this.toggleFoldHoverMode();
                    })
                }
                .width('100%')

                Text('单手操作与智能工具栏')
                  .fontColor('#9EA7C4')
                  .fontSize(10)
                  .width('100%')

                Row({ space: 6 }) {
                  ForEach([
                    ['left', '左手'],
                    ['center', '居中'],
                    ['right', '右手']
                  ], (pair: string[]) => {
                    Button(pair[1], { type: ButtonType.Normal, stateEffect: false })
                      .height(26)
                      .padding({ left: 9, right: 9 })
                      .fontSize(10)
                      .fontColor(this.handednessMode === pair[0] ? '#11111B' : '#BAC2DE')
                      .backgroundColor(this.handednessMode === pair[0] ? '#94E2D5' : '#161826')
                      .border({ width: 1, color: this.handednessMode === pair[0] ? '#94E2D5' : '#2C324A', radius: 7 })
                      .onClick(() => this.setHandedness(pair[0] as HandednessMode))
                  }, (pair: string[]) => pair[0])

                  Blank()

                  Button(this.autoSceneDetect ? '自动场景 ON' : '自动场景 OFF', {
                    type: ButtonType.Normal,
                    stateEffect: false
                  })
                    .height(26)
                    .padding({ left: 9, right: 9 })
                    .fontSize(10)
                    .fontColor(this.autoSceneDetect ? '#A6E3A1' : '#7F849C')
                    .backgroundColor(this.autoSceneDetect ? '#172920' : '#161826')
                    .border({ width: 1, color: this.autoSceneDetect ? '#2B4E3B' : '#2C324A', radius: 7 })
                    .onClick(() => {
                      this.autoSceneDetect = !this.autoSceneDetect;
                      if (this.hostStore) {
                        this.hostStore.setAutoSceneDetect(this.autoSceneDetect);
                      }
                    })
                }
                .width('100%')

                Text('启动默认页面')
                  .fontColor('#9EA7C4')
                  .fontSize(10)
                  .width('100%')

                Scroll() {
                  Row({ space: 5 }) {
                    ForEach([
                      ['home', '首页'],
                      ['last_workspace', '上次工作区'],
                      ['hosts', '主机'],
                      ['ai', 'AI'],
                      ['terminal', '直接终端']
                    ], (pair: string[]) => {
                      Button(pair[1], { type: ButtonType.Normal, stateEffect: false })
                        .height(26)
                        .padding({ left: 8, right: 8 })
                        .fontSize(10)
                        .fontColor(this.launchPageMode === pair[0] ? '#11111B' : '#BAC2DE')
                        .backgroundColor(this.launchPageMode === pair[0] ? '#89B4FA' : '#161826')
                        .border({ width: 1, color: this.launchPageMode === pair[0] ? '#89B4FA' : '#2C324A', radius: 7 })
                        .onClick(() => this.setLaunchPage(pair[0] as LaunchPageMode))
                    }, (pair: string[]) => pair[0])
                  }
                }
                .scrollable(ScrollDirection.Horizontal)
                .scrollBar(BarState.Off)
                .width('100%')

                Row({ space: 6 }) {
                  Button(`草稿中心 (${this.draftList.length})`, {
                    type: ButtonType.Normal,
                    stateEffect: false
                  })
                    .layoutWeight(1)
                    .height(28)
                    .fontSize(10)
                    .fontColor('#89B4FA')
                    .backgroundColor('#1A233A')
                    .border({ width: 1, color: '#2E4069', radius: 7 })
                    .onClick(() => {
                      this.captureT1ReturnIfOpen('style');
                      this.refreshDraftList();
                      this.showConnectBar = false;
                      this.showDraftCenter = true;
                    })

                  Button(`AI 消息 (${this.aiAlertList.length})`, {
                    type: ButtonType.Normal,
                    stateEffect: false
                  })
                    .layoutWeight(1)
                    .height(28)
                    .fontSize(10)
                    .fontColor('#FAB387')
                    .backgroundColor('#2A1F1A')
                    .border({ width: 1, color: '#52392C', radius: 7 })
                    .onClick(() => {
                      this.captureT1ReturnIfOpen('style');
                      this.showConnectBar = false;
                      this.showAiAlertCenter = true;
                    })
                }
                .width('100%')

                Button(`已信任主机指纹 known_hosts (${this.knownHosts.length})`, {
                  type: ButtonType.Normal,
                  stateEffect: false
                })
                  .width('100%')
                  .height(28)
                  .fontSize(10)
                  .fontColor('#F9E2AF')
                  .backgroundColor('#242019')
                  .border({ width: 1, color: '#4A4028', radius: 7 })
                  .onClick(() => {
                    this.captureT1ReturnIfOpen('style');
                    if (this.hostStore) {
                      this.knownHosts = this.hostStore.listKnownHosts();
                    }
                    this.showConnectBar = false;
                    this.showKnownHostsModal = true;
                  })

                Button('OhmyKitty v1.0 功能说明（同终端 man ohmykitty）', {
                  type: ButtonType.Normal,
                  stateEffect: false
                })
                  .width('100%')
                  .height(28)
                  .fontSize(10)
                  .fontColor('#D6B8FF')
                  .backgroundColor('#221B36')
                  .border({ width: 1, color: '#45356B', radius: 7 })
                  .onClick(() => {
                    this.captureT1ReturnIfOpen('style');
                    this.showConnectBar = false;
                    this.showOnboarding = true;
                  })

                Button('隐私政策与系统权限声明', {
                  type: ButtonType.Normal,
                  stateEffect: false
                })
                  .width('100%')
                  .height(28)
                  .fontSize(10)
                  .fontColor('#A6E3A1')
                  .backgroundColor('#15261D')
                  .border({ width: 1, color: '#2D5940', radius: 7 })
                  .onClick(() => {
                    this.captureT1ReturnIfOpen('style');
                    this.showConnectBar = false;
                    this.privacyReadOnly = true;
                    this.showPrivacyConsent = true;
                  })

                Text(`当前设备形态：${this.layoutMetrics().label} (${Math.round(this.canvasWidthVp)}×${Math.round(this.canvasHeightVp)} vp)`)
                  .fontColor('#6C7086')
                  .fontSize(9)
                  .fontFamily('monospace')
                  .width('100%')
              }
              .width('100%')
              .padding(10)
              .backgroundColor('#161826')
              .border({ width: 1, color: '#25293E', radius: 11 })
            }
          }
            }
            .width('100%')
            .padding({ bottom: 6 })
          }
          .align(Alignment.TopStart)
          .scrollable(ScrollDirection.Vertical)
          .scrollBar(BarState.Off)
          .width('100%')
          .constraintSize({
            maxHeight: this.isLandscape
              ? Math.max(150, this.canvasHeightVp - 155)
              : Math.max(280, this.canvasHeightVp - 205)
          })
        }
        .width(this.layoutMetrics().drawerWidthPercent)
        .constraintSize({
          maxWidth: this.layoutMetrics().drawerMaxWidthVp
        })
        .margin({ top: this.isLandscape ? 10 : 18 })
        .padding({ left: 13, right: 13, top: 11, bottom: 11 })
        .backgroundColor('#F8121420')
        .border({ width: 1, color: '#2F354F', radius: 18 })
        .shadow({ radius: 34, color: '#CC000000', offsetX: 0, offsetY: 12 })
      }

      // AppGallery-Compliant First-Launch Privacy Consent Modal (Blocks before any network/permission action)
      if (this.showPrivacyConsent) {
        PrivacyConsentModal({
          isLandscape: this.isLandscape,
          readOnlyMode: this.privacyReadOnly,
          onOpenPolicyUrl: (url: string) => {
            this.openExternalUrl(url);
          },
          onAccept: () => {
            this.showPrivacyConsent = false;
            this.privacyReadOnly = false;
            if (this.hostStore) {
              this.hostStore.acceptPrivacyConsent();
              if (!this.hostStore.hasSeenOnboarding()) {
                this.showOnboarding = true;
              }
            }
          },
          onDeclineAndExit: () => {
            try {
              this.hostContext?.terminateSelf();
            } catch (_) {
              // ignore
            }
          },
          onClose: () => {
            this.showPrivacyConsent = false;
            this.privacyReadOnly = false;
            this.restoreT1DrawerIfNeeded();
          }
        })
      }

      // First-Launch Interactive v1.0 Feature Guide (Mirrors `man ohmykitty`)
      if (this.showOnboarding && !this.showPrivacyConsent && !this.showConnectBar) {
        OnboardingSheet({
          isLandscape: this.isLandscape,
          onAddFirstHost: () => {
            this.showOnboarding = false;
            this.showHomeDashboard = false;
            this.modalReturnDrawerTab = '';
            if (this.hostStore) {
              this.hostStore.markOnboardingSeen();
            }
            this.drawerTab = 'hosts';
            this.showAddForm = true;
            this.showConnectBar = true;
          },
          onRunManManual: () => {
            this.showOnboarding = false;
            this.showHomeDashboard = false;
            this.modalReturnDrawerTab = '';
            if (this.hostStore) {
              this.hostStore.markOnboardingSeen();
            }
            ohmykitty.sendInput('man ohmykitty\r');
          },
          onRunDemo: () => {
            this.showOnboarding = false;
            this.showHomeDashboard = false;
            this.modalReturnDrawerTab = '';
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
            this.restoreT1DrawerIfNeeded();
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
              this.draftStore.saveDraft(
                this.sftpDraftKeyFor(this.sftpPreviewPath),
                text,
                this.sftpDraftMetaFor(this.sftpPreviewPath)
              ).then(() => {
                this.refreshDraftList();
              });
            }
          },
          onDraftClear: () => {
            if (this.draftStore) {
              this.draftStore.clearDraft(this.sftpDraftKeyFor(this.sftpPreviewPath));
              this.refreshDraftList();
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
            this.restoreT1DrawerIfNeeded();
          }
        })
      }

      // Precision 4-Way Cursor Trackpad Overlay (Sprint 4C)
      if (this.showTrackpad && !this.showConnectBar && !this.showCommandEditor) {
        CursorTrackpad({
          bottomOffsetVp: this.dockBottomMarginVp() + 48,
          onClose: () => {
            this.showTrackpad = false;
          }
        })
      }

      // Remote Git Diff Review Modal (Sprint 4C)
      if (this.showGitDiffModal) {
        GitDiffModal({
          targetCwd: this.gitDiffCwd,
          isLandscape: this.isLandscape,
          canvasHeightVp: this.canvasHeightVp,
          baselineMapJson: this.gitBaselineMapJson,
          baselineRecordedAt: this.gitBaselineRecordedAt,
          onSaveBaseline: (mapJson: string) => {
            this.gitBaselineMapJson = mapJson;
            this.gitBaselineRecordedAt = Date.now();
            this.logTimeline('git_review', '记录 Git 变更基准快照', this.gitDiffCwd || this.activeCwd);
            this.showToast('已记录当前 Git 状态为基准快照');
          },
          onOpenFileAtLine: (fullPath: string, lineNo: number) => {
            this.showGitDiffModal = false;
            this.openRemotePathInSftp(fullPath, lineNo);
          },
          onCopyText: (text: string, label: string) => {
            this.copyTextToClipboard(text, label);
          },
          onAskAiReview: (promptText: string) => {
            this.showGitDiffModal = false;
            this.logTimeline('git_review', '发送 Git Diff 审查给 AI', this.gitDiffCwd || this.activeCwd);
            this.openCommandEditor(promptText, 'prompt');
          },
          onClose: () => {
            this.showGitDiffModal = false;
            this.restoreT1DrawerIfNeeded();
          }
        })
      }

      // UX-2: 3-Second "Continue Work" Mobile Home Dashboard
      if (this.showHomeDashboard && !this.showPrivacyConsent && !this.showOnboarding && !this.showCommandPalette && !this.showProjectForm && !this.showDraftCenter && !this.showAiAlertCenter) {
        HomeDashboard({
          projects: this.projects,
          hosts: this.savedHosts,
          activeTabs: this.buildHomeActiveTabs(),
          recoveryTabs: this.recoveryTabs,
          recoverySavedAt: this.recoverySavedAt,
          aiAlerts: this.aiAlertList,
          recentFiles: this.recentFiles,
          draftCount: this.draftList.length,
          isLandscape: this.isLandscape,
          onOpenSearch: () => {
            this.hideKeyboard();
            this.refreshDraftList();
            this.showCommandPalette = true;
          },
          onOpenSettings: () => {
            this.showHomeDashboard = false;
            this.drawerTab = 'style';
            this.showConnectBar = true;
          },
          onEnterTerminal: () => {
            this.showHomeDashboard = false;
            if (this.modalReturnDrawerTab !== '') {
              this.restoreT1DrawerIfNeeded();
            } else {
              this.triggerFocusFlash();
            }
          },
          onResumeWorkspace: () => {
            this.modalReturnDrawerTab = '';
            this.showHomeDashboard = false;
            this.restoreAllSavedTabs(true);
          },
          onFocusTab: (tid: number) => {
            this.modalReturnDrawerTab = '';
            this.showHomeDashboard = false;
            this.onSwitchTab(tid);
            this.triggerFocusFlash();
          },
          onOpenAiAlerts: () => {
            this.showAiAlertCenter = true;
          },
          onJumpAiAlert: (item: AiAlertItem) => {
            this.showHomeDashboard = false;
            this.jumpToAiAlert(item, item.kind === 'waiting_input');
          },
          onOpenProject: (proj: ProjectWorkspace, act: ProjectEntryAction) => {
            this.openProjectWorkspace(proj, act);
          },
          onCreateProject: () => {
            this.editingProject = null;
            this.showProjectForm = true;
          },
          onEditProject: (proj: ProjectWorkspace) => {
            this.editingProject = proj;
            this.showProjectForm = true;
          },
          onConnectHost: (host: HostProfile) => {
            this.modalReturnDrawerTab = '';
            this.showHomeDashboard = false;
            this.connectSavedHost(host);
          },
          onOpenHostsPanel: () => {
            this.showHomeDashboard = false;
            this.drawerTab = 'hosts';
            this.showConnectBar = true;
          },
          onOpenRecentFile: (rec: RecentFileRecord) => {
            this.openRecentFileFromHome(rec);
          },
          onOpenDraftCenter: () => {
            this.refreshDraftList();
            this.showDraftCenter = true;
          }
        })
      }

      // UX-2: Project Workspace Create / Edit Modal
      if (this.showProjectForm) {
        ProjectFormModal({
          hosts: this.savedHosts,
          editingProject: this.editingProject,
          defaultHostId: this.activeTab()?.lastHost?.id ?? '',
          defaultWorkDir: this.activeCwd || this.sftpPath || '~/',
          isLandscape: this.isLandscape,
          onSave: (project: ProjectWorkspace) => {
            if (this.projectStore) {
              this.projects = this.projectStore.upsertProject(project);
            }
            this.showProjectForm = false;
            this.editingProject = null;
            this.showToast(`已保存项目工作区：${project.name}`);
          },
          onDelete: (id: string) => {
            if (this.projectStore) {
              this.projects = this.projectStore.removeProject(id);
            }
            this.showProjectForm = false;
            this.editingProject = null;
            this.showToast('已删除项目工作区');
          },
          onClose: () => {
            this.showProjectForm = false;
            this.editingProject = null;
          }
        })
      }

      // Global Command Palette / Unified Global Search Overlay (Sprint 4A + UX-2)
      if (this.showCommandPalette) {
        CommandPalette({
          projects: this.projects,
          hosts: this.savedHosts,
          snippets: this.snippets,
          openTabs: this.buildSearchTabEntries(),
          recentFiles: this.recentFiles,
          drafts: this.draftList,
          aiAlerts: this.aiAlertList,
          activeCwd: this.activeCwd,
          isLandscape: this.isLandscape,
          onExecute: (act: PaletteAction) => this.executePaletteAction(act),
          onClose: () => {
            this.showCommandPalette = false;
          }
        })
      }

      // Long-Press Selection Floating Action Bar (Sprint 4D)
      if (this.lastSelectedText.length > 0 && !this.showConnectBar && !this.showCommandEditor) {
        Row({ space: 6 }) {
          Button('🔍 搜索选中', { type: ButtonType.Normal, stateEffect: false })
            .height(28)
            .padding({ left: 9, right: 9 })
            .fontSize(10)
            .fontColor('#11111B')
            .backgroundColor('#F9E2AF')
            .borderRadius(8)
            .onClick(() => {
              const firstLine = this.lastSelectedText.split(/\r?\n/)[0].trim();
              this.lastSelectedText = '';
              this.searchBarVisible = true;
              this.runScrollbackSearch(firstLine, false, false);
            })

          Button('✨ 发往 AI 框', { type: ButtonType.Normal, stateEffect: false })
            .height(28)
            .padding({ left: 9, right: 9 })
            .fontSize(10)
            .fontColor('#11111B')
            .backgroundColor('#CBA6F7')
            .borderRadius(8)
            .onClick(() => {
              const sel = this.lastSelectedText;
              this.lastSelectedText = '';
              this.openCommandEditor(`请分析以下终端输出：\n\`\`\`\n${sel}\n\`\`\`\n`, 'prompt');
            })

          if (this.splitMode !== 'none') {
            Button('⇄ 发他窗格', { type: ButtonType.Normal, stateEffect: false })
              .height(28)
              .padding({ left: 9, right: 9 })
              .fontSize(10)
              .fontColor('#11111B')
              .backgroundColor('#94E2D5')
              .borderRadius(8)
              .onClick(() => this.sendSelectedToOtherPane(this.lastSelectedText))
          }

          Button('✕', { type: ButtonType.Normal, stateEffect: false })
            .width(26)
            .height(28)
            .padding(0)
            .fontSize(11)
            .fontColor('#9399B2')
            .backgroundColor('#242638')
            .borderRadius(8)
            .onClick(() => {
              this.lastSelectedText = '';
            })
        }
        .padding({ left: 8, right: 8, top: 6, bottom: 6 })
        .backgroundColor('#F2161724')
        .border({ width: 1, color: '#CBA6F7', radius: 12 })
        .shadow({ radius: 18, color: '#88000000', offsetX: 0, offsetY: 6 })
        .position({ x: '50%', y: '100%' })
        .markAnchor({ x: '50%', y: 46 + this.dockBottomMarginVp() + 48 })
      }

      // Remote Server Monitor Modal (Sprint 4D)
      if (this.showServerMonitor) {
        ServerMonitorModal({
          isLandscape: this.isLandscape,
          hostLabel: this.activeTabLabel(),
          onClose: () => {
            this.showServerMonitor = false;
            this.restoreT1DrawerIfNeeded();
          }
        })
          .margin({ top: this.isLandscape ? 16 : 64 })
      }

      // Font Alignment, Missing-Glyph & Safe Padding Calibration Modal (Sprint 4E)
      if (this.showFontTestModal) {
        FontTestModal({
          fontSizePx: this.fontSizePx,
          safeTopPx: this.safeTopPx,
          safeSidePx: this.safeSidePx,
          formFactorLabel: this.layoutMetrics().label,
          isLandscape: this.isLandscape,
          onChangeFontSize: (nextPx: number) => {
            this.fontSizePx = nextPx;
            ohmykitty.setFontSize(nextPx);
          },
          onFit80Cols: () => this.fitPortrait80Cols(),
          onChangeSafePadding: (topPx: number, sidePx: number) => this.applySafePadding(topPx, sidePx),
          onRunTerminalBenchmark: () => {
            this.showFontTestModal = false;
            this.showToast('已渲染字体对齐与真彩色测试图');
          },
          onClose: () => {
            this.showFontTestModal = false;
            this.restoreT1DrawerIfNeeded();
          }
        })
          .margin({ top: this.isLandscape ? 14 : 60 })
      }

      // Live GPU Performance Diagnostics & Regression Self-Check Modal (Sprint 4E)
      if (this.showDiagnosticsModal) {
        DiagnosticsModal({
          formFactorLabel: this.layoutMetrics().label,
          isLandscape: this.isLandscape,
          onCopyReport: (reportText: string) => {
            this.copyTextToClipboard(reportText, '已复制真机诊断报告');
          },
          onClose: () => {
            this.showDiagnosticsModal = false;
            this.restoreT1DrawerIfNeeded();
          }
        })
          .margin({ top: this.isLandscape ? 14 : 60 })
      }

      // Scrollback Filtered Log Lines Modal (Sprint 4D)
      if (this.showFilteredLogs) {
        Column({ space: 8 }) {
          Row({ space: 6 }) {
            Text(`日志过滤视图 · 匹配 ${this.filteredLogLines.length} 行`)
              .fontColor('#94E2D5')
              .fontSize(12)
              .fontWeight(FontWeight.Bold)
              .layoutWeight(1)
            Button('复制全部', { type: ButtonType.Normal, stateEffect: false })
              .height(26)
              .padding({ left: 9, right: 9 })
              .fontSize(10)
              .fontColor('#11111B')
              .backgroundColor('#A6E3A1')
              .borderRadius(7)
              .onClick(() => {
                if (this.filteredLogLines.length > 0) {
                  this.copyTextToClipboard(
                    this.filteredLogLines.join('\n'),
                    `已复制 ${this.filteredLogLines.length} 行过滤日志`
                  );
                }
              })
            Button('发 AI 分析', { type: ButtonType.Normal, stateEffect: false })
              .height(26)
              .padding({ left: 9, right: 9 })
              .fontSize(10)
              .fontColor('#11111B')
              .backgroundColor('#CBA6F7')
              .borderRadius(7)
              .onClick(() => {
                const snippet = this.filteredLogLines.slice(-40).join('\n');
                this.showFilteredLogs = false;
                this.openCommandEditor(`以下是过滤关键词 "${this.filteredLogQuery}" 后的日志，请帮我排查问题：\n\`\`\`\n${snippet}\n\`\`\`\n`, 'prompt');
              })
            Button('✕', { type: ButtonType.Normal, stateEffect: false })
              .width(26)
              .height(26)
              .padding(0)
              .fontSize(11)
              .fontColor('#9399B2')
              .backgroundColor('#242638')
              .borderRadius(7)
              .onClick(() => {
                this.showFilteredLogs = false;
              })
          }
          .width('100%')

          if (this.filteredLogLines.length === 0) {
            Text('未匹配到任何日志行')
              .fontColor('#7F849C')
              .fontSize(11)
              .padding({ top: 16, bottom: 16 })
          } else {
            Scroll() {
              Column({ space: 4 }) {
                ForEach(this.filteredLogLines, (line: string, idx: number) => {
                  Text(line)
                    .width('100%')
                    .fontColor('#E2E8F8')
                    .fontSize(10)
                    .fontFamily('monospace')
                    .padding({ left: 6, right: 6, top: 4, bottom: 4 })
                    .backgroundColor(idx % 2 === 0 ? '#11121B' : '#161724')
                    .borderRadius(5)
                }, (line: string, idx: number) => `flog_${idx}_${line.length}`)
              }
            }
            .align(Alignment.TopStart)
            .constraintSize({ maxHeight: this.isLandscape ? 210 : 360 })
          }
        }
        .width('92%')
        .constraintSize({ maxWidth: 560 })
        .margin({ top: this.isLandscape ? 16 : 64 })
        .padding(12)
        .backgroundColor('#FA141520')
        .border({ width: 1.2, color: '#94E2D5', radius: 14 })
        .shadow({ radius: 24, color: '#AA000000', offsetX: 0, offsetY: 8 })
      }

      // Extended Entity Action Card (IP:Port / Git Commit SHA / #RRGGBB Color / Inline JSON) (Sprint 4D)
      if (this.pendingEntityTarget !== null) {
        Column({ space: 10 }) {
          Row({ space: 6 }) {
            Text(
              this.pendingEntityTarget.kind === 'ip_port'
                ? '🌐 检测到 IP / 端口'
                : (this.pendingEntityTarget.kind === 'git_commit'
                  ? '🔀 检测到 Git Commit'
                  : (this.pendingEntityTarget.kind === 'color_hex'
                    ? '🎨 检测到色值预览'
                    : '🧩 检测到内联 JSON'))
            )
              .fontColor('#89B4FA')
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
                this.pendingEntityTarget = null;
              })
          }
          .width('100%')

          if (this.pendingEntityTarget.kind === 'color_hex') {
            Row({ space: 10 }) {
              Row()
                .width(44)
                .height(44)
                .borderRadius(10)
                .backgroundColor(this.pendingEntityTarget.hex ?? '#FFFFFF')
                .border({ width: 1.5, color: '#45475A' })
              Column({ space: 3 }) {
                Text(this.pendingEntityTarget.hex ?? '')
                  .fontColor('#E2E8F8')
                  .fontSize(15)
                  .fontFamily('monospace')
                  .fontWeight(FontWeight.Bold)
                Text('实景色块预览')
                  .fontColor('#7F849C')
                  .fontSize(10)
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)
            }
            .width('100%')
            .padding(8)
            .backgroundColor('#11121B')
            .border({ width: 1, color: '#282A3D', radius: 9 })

            Button('复制色值', { type: ButtonType.Normal, stateEffect: false })
              .width('100%')
              .height(32)
              .fontSize(11)
              .fontWeight(FontWeight.Medium)
              .fontColor('#11111B')
              .backgroundColor('#89B4FA')
              .borderRadius(8)
              .onClick(() => {
                const hex = this.pendingEntityTarget?.hex ?? '';
                this.pendingEntityTarget = null;
                this.copyTextToClipboard(hex, `已复制色值 ${hex}`);
              })
          } else if (this.pendingEntityTarget.kind === 'json') {
            Scroll() {
              Text(this.prettyJson(this.pendingEntityTarget.raw ?? ''))
                .width('100%')
                .fontColor('#A6E3A1')
                .fontSize(10)
                .fontFamily('monospace')
            }
            .align(Alignment.TopStart)
            .constraintSize({ maxHeight: this.isLandscape ? 160 : 260 })
            .width('100%')
            .padding(9)
            .backgroundColor('#11121B')
            .border({ width: 1, color: '#282A3D', radius: 9 })

            Row({ space: 8 }) {
              Button('复制格式化 JSON', { type: ButtonType.Normal, stateEffect: false })
                .layoutWeight(1)
                .height(32)
                .fontSize(11)
                .fontWeight(FontWeight.Medium)
                .fontColor('#11111B')
                .backgroundColor('#A6E3A1')
                .borderRadius(8)
                .onClick(() => {
                  const formatted = this.prettyJson(this.pendingEntityTarget?.raw ?? '');
                  this.pendingEntityTarget = null;
                  this.copyTextToClipboard(formatted, '已复制格式化 JSON');
                })
              Button('发往 AI 解析', { type: ButtonType.Normal, stateEffect: false })
                .layoutWeight(1)
                .height(32)
                .fontSize(11)
                .fontColor('#11111B')
                .backgroundColor('#CBA6F7')
                .borderRadius(8)
                .onClick(() => {
                  const formatted = this.prettyJson(this.pendingEntityTarget?.raw ?? '');
                  this.pendingEntityTarget = null;
                  this.openCommandEditor(`请解析这段 JSON 数据：\n\`\`\`json\n${formatted}\n\`\`\`\n`, 'prompt');
                })
            }
            .width('100%')
          } else if (this.pendingEntityTarget.kind === 'git_commit') {
            Text(this.pendingEntityTarget.sha ?? '')
              .width('100%')
              .fontColor('#F9E2AF')
              .fontSize(13)
              .fontFamily('monospace')
              .padding(9)
              .backgroundColor('#11121B')
              .border({ width: 1, color: '#282A3D', radius: 8 })

            Row({ space: 6 }) {
              Button('运行 git show', { type: ButtonType.Normal, stateEffect: false })
                .layoutWeight(1)
                .height(32)
                .fontSize(11)
                .fontWeight(FontWeight.Medium)
                .fontColor('#11111B')
                .backgroundColor('#F9E2AF')
                .borderRadius(8)
                .onClick(() => {
                  const sha = this.pendingEntityTarget?.sha ?? '';
                  this.pendingEntityTarget = null;
                  if (sha) {
                    ohmykitty.sendInput(`git show --stat ${sha}\r`);
                  }
                })
              Button('复制 SHA', { type: ButtonType.Normal, stateEffect: false })
                .layoutWeight(1)
                .height(32)
                .fontSize(11)
                .fontColor('#CDD6F4')
                .backgroundColor('#242638')
                .borderRadius(8)
                .onClick(() => {
                  const sha = this.pendingEntityTarget?.sha ?? '';
                  this.pendingEntityTarget = null;
                  this.copyTextToClipboard(sha, `已复制 Commit ${sha}`);
                })
            }
            .width('100%')
          } else if (this.pendingEntityTarget.kind === 'ip_port') {
            Text(
              (this.pendingEntityTarget.port ?? 0) > 0
                ? `${this.pendingEntityTarget.ip}:${this.pendingEntityTarget.port}`
                : (this.pendingEntityTarget.ip ?? '')
            )
              .width('100%')
              .fontColor('#94E2D5')
              .fontSize(13)
              .fontFamily('monospace')
              .padding(9)
              .backgroundColor('#11121B')
              .border({ width: 1, color: '#282A3D', radius: 8 })

            Row({ space: 6 }) {
              Button('复制地址', { type: ButtonType.Normal, stateEffect: false })
                .layoutWeight(1)
                .height(32)
                .fontSize(11)
                .fontWeight(FontWeight.Medium)
                .fontColor('#11111B')
                .backgroundColor('#89B4FA')
                .borderRadius(8)
                .onClick(() => {
                  const ip = this.pendingEntityTarget?.ip ?? '';
                  const port = this.pendingEntityTarget?.port ?? 0;
                  const full = port > 0 ? `${ip}:${port}` : ip;
                  this.pendingEntityTarget = null;
                  this.copyTextToClipboard(full, `已复制 ${full}`);
                })
              if ((this.pendingEntityTarget.port ?? 0) > 0) {
                Button('转发到本地', { type: ButtonType.Normal, stateEffect: false })
                  .layoutWeight(1)
                  .height(32)
                  .fontSize(11)
                  .fontWeight(FontWeight.Medium)
                  .fontColor('#11111B')
                  .backgroundColor('#94E2D5')
                  .borderRadius(8)
                  .onClick(() => {
                    const ip = this.pendingEntityTarget?.ip ?? '127.0.0.1';
                    const port = this.pendingEntityTarget?.port ?? 0;
                    this.pendingEntityTarget = null;
                    if (port > 0 && this.activeConnState === 'connected') {
                      const raw = ohmykitty.startLocalForward(port, ip, port);
                      try {
                        const res = JSON.parse(raw) as ForwardStartResult;
                        if (res.ok && res.localPort) {
                          this.fwdRefreshSeq += 1;
                          this.showToast(`已转发 127.0.0.1:${res.localPort} → ${ip}:${port}`);
                        } else {
                          this.showToast(res.error ?? '转发失败');
                        }
                      } catch (_) {
                        this.showToast('转发失败');
                      }
                    } else {
                      this.showToast('请先连接远端 SSH 主机');
                    }
                  })
              }
            }
            .width('100%')
          }
        }
        .width('90%')
        .constraintSize({ maxWidth: 460 })
        .margin({ top: this.isLandscape ? 30 : 86 })
        .padding(12)
        .backgroundColor('#FA181825')
        .border({ width: 1.5, color: '#89B4FA', radius: 13 })
        .shadow({ radius: 22, color: '#AA000000', offsetX: 0, offsetY: 8 })
      }

      // Remote localhost:PORT Dev Server 1-Tap Preview Card (Sprint 4B)
      if (this.pendingDevUrl !== null && this.pendingDevUrl.port) {
        Column({ space: 10 }) {
          Row({ space: 6 }) {
            Text(`🌐 远程开发服务预览 · 端口 :${this.pendingDevUrl.port}`)
              .fontColor('#94E2D5')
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
                this.pendingDevUrl = null;
              })
          }
          .width('100%')

          Text(this.pendingDevUrl.url ?? '')
            .fontColor('#E2E8F8')
            .fontSize(11)
            .fontFamily('monospace')
            .width('100%')
            .padding(8)
            .backgroundColor('#11121B')
            .border({ width: 1, color: '#282A3D', radius: 8 })

          Text('将自动创建仅本机可访问的 SSH -L 转发隧道（若端口冲突自动分配空闲端口），并在手机浏览器打开预览。')
            .fontColor('#A6ADC8')
            .fontSize(10)
            .width('100%')

          Row({ space: 6 }) {
            Button('一键转发并预览', { type: ButtonType.Normal, stateEffect: false })
              .layoutWeight(1)
              .height(34)
              .fontSize(11)
              .fontWeight(FontWeight.Medium)
              .fontColor('#11111B')
              .backgroundColor('#94E2D5')
              .borderRadius(8)
              .onClick(() => {
                if (this.pendingDevUrl && this.pendingDevUrl.port) {
                  this.startDevServerPreview(
                    this.pendingDevUrl.port,
                    this.pendingDevUrl.path ?? '/',
                    true
                  );
                }
              })

            Button('仅建隧道', { type: ButtonType.Normal, stateEffect: false })
              .height(34)
              .padding({ left: 10, right: 10 })
              .fontSize(11)
              .fontColor('#89B4FA')
              .backgroundColor('#1E263D')
              .border({ width: 1, color: '#3B4E75', radius: 8 })
              .onClick(() => {
                if (this.pendingDevUrl && this.pendingDevUrl.port) {
                  this.startDevServerPreview(
                    this.pendingDevUrl.port,
                    this.pendingDevUrl.path ?? '/',
                    false
                  );
                }
              })

            Button('复制', { type: ButtonType.Normal, stateEffect: false })
              .height(34)
              .padding({ left: 10, right: 10 })
              .fontSize(11)
              .fontColor('#CDD6F4')
              .backgroundColor('#242638')
              .borderRadius(8)
              .onClick(() => {
                const u = this.pendingDevUrl?.url ?? '';
                this.pendingDevUrl = null;
                this.copyTextToClipboard(u, '已复制地址');
              })
          }
          .width('100%')
        }
        .width('90%')
        .constraintSize({ maxWidth: 460 })
        .margin({ top: this.isLandscape ? 36 : 90 })
        .padding(12)
        .backgroundColor('#FA181825')
        .border({ width: 1.5, color: '#94E2D5', radius: 13 })
        .shadow({ radius: 22, color: '#AA000000', offsetX: 0, offsetY: 8 })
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

      // Custom kitty.conf Theme Importer Modal (Obsidian Glass)
      if (this.showKittyConfModal) {
        Column({ space: 10 }) {
          Row({ space: 8 }) {
            Text('导入 kitty.conf 配色方案')
              .fontColor('#EEF2FF')
              .fontSize(13.5)
              .fontWeight(FontWeight.Bold)
              .layoutWeight(1)
            Button('返回', { type: ButtonType.Normal, stateEffect: false })
              .height(26)
              .padding({ left: 10, right: 10 })
              .fontSize(11)
              .fontColor('#BAC2DE')
              .backgroundColor('#1A1D2D')
              .border({ width: 1, color: '#2D324A', radius: 7 })
              .onClick(() => {
                this.showKittyConfModal = false;
                this.restoreT1DrawerIfNeeded();
              })
          }
          .width('100%')

          TextArea({
            placeholder: 'foreground #cdd6f4\nbackground #1e1e2e\ncursor #f5e0dc\ncolor0 #45475a\n...',
            text: this.customKittyConf
          })
            .width('100%')
            .height(this.isLandscape ? 115 : 170)
            .fontSize(11)
            .fontFamily('monospace')
            .fontColor('#CDD6F4')
            .placeholderColor('#6C7086')
            .backgroundColor('#0F111B')
            .border({ width: 1, color: '#282C42', radius: 10 })
            .onChange((v) => { this.customKittyConf = v; })

          Button('应用 kitty.conf 配色', { type: ButtonType.Normal, stateEffect: false })
            .width('100%')
            .height(35)
            .fontSize(12)
            .fontWeight(FontWeight.Bold)
            .fontColor('#11111B')
            .backgroundColor('#CBA6F7')
            .borderRadius(9)
            .onClick(() => {
              this.applyCustomKittyConf();
              this.restoreT1DrawerIfNeeded();
            })
        }
        .width('90%')
        .constraintSize({ maxWidth: 480 })
        .margin({ top: this.isLandscape ? 14 : 64 })
        .padding(14)
        .backgroundColor('#F8121420')
        .border({ width: 1, color: '#2F354F', radius: 16 })
        .shadow({ radius: 28, color: '#CC000000', offsetX: 0, offsetY: 10 })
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
          returnLabel: this.drawerTabReturnLabel(),
          onDraftChange: (nextText: string) => {
            if (this.draftStore) {
              const key = DraftStore.paneKey(this.editorLockedTabId, this.editorLockedPaneIdx);
              this.draftStore.saveDraft(
                key,
                nextText,
                this.promptDraftMetaFor(this.editorLockedTabId, this.editorLockedPaneIdx)
              ).then(() => {
                this.refreshDraftList();
              });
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
            this.restoreT1DrawerIfNeeded();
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
                this.refreshDraftList();
              }
              this.editorReturnDrawerTab = '';
              this.modalReturnDrawerTab = '';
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

      // UX-1 + UX-3: AI Message Center Modal (Multi-alert Queue, Filter & Lock-screen Privacy)
      if (this.showAiAlertCenter) {
        AiAlertCenterModal({
          alerts: this.aiAlertList,
          notifyFilter: this.aiNotifyFilter,
          hideBodyOnLockScreen: this.aiNotifyHideBody,
          mutedHosts: this.aiMutedHosts,
          isLandscape: this.isLandscape,
          onJumpAlert: (item: AiAlertItem, openPrompt: boolean) => {
            this.jumpToAiAlert(item, openPrompt);
          },
          onChangeFilter: (mode: AiNotifyFilterMode) => {
            this.aiNotifyFilter = mode;
            if (this.hostStore) {
              this.hostStore.setAiNotifyFilter(mode);
            }
          },
          onToggleHideBody: (hide: boolean) => {
            this.aiNotifyHideBody = hide;
            if (this.hostStore) {
              this.hostStore.setAiNotifyHideBody(hide);
            }
            this.showToast(hide ? '已开启锁屏隐藏 AI 通知正文' : '已关闭锁屏隐藏通知正文');
          },
          onToggleMuteHost: (hostName: string) => {
            if (this.hostStore) {
              this.aiMutedHosts = this.hostStore.toggleMuteAiHost(hostName);
              const muted = this.aiMutedHosts.includes(hostName);
              this.showToast(muted ? `已静音 ${hostName} 的系统通知` : `已恢复 ${hostName} 的系统通知`);
            }
          },
          onMarkAllRead: () => {
            this.markAllAiAlertsRead();
          },
          onClearAll: () => {
            this.aiAlertList = [];
            this.activeAiAlert = null;
          },
          onClose: () => {
            this.showAiAlertCenter = false;
            this.restoreT1DrawerIfNeeded();
          }
        })
      }

      // UX-3: Prompt Template Library Modal
      if (this.showPromptLibrary) {
        PromptLibraryModal({
          templates: this.promptTemplates,
          isRemoteConnected: this.activeConnState === 'connected',
          activeCwd: this.activeCwd,
          selectedTerminalText: this.lastSelectedText,
          isLandscape: this.isLandscape,
          onFillEditor: (assembled: string) => {
            this.showPromptLibrary = false;
            this.openCommandEditor(assembled, 'prompt');
          },
          onSendNow: (assembled: string) => {
            this.showPromptLibrary = false;
            this.modalReturnDrawerTab = '';
            const ok = InputRouter.sendEditorContent(
              this.activeTabId,
              ohmykitty.activePaneIndex(),
              assembled,
              true,
              true
            );
            if (ok) {
              this.logTimeline('prompt', '使用模板发送 AI Prompt', assembled.slice(0, 60));
              this.showToast('已发送模板 Prompt');
            }
          },
          onSaveCustom: (tpl: PromptTemplate) => {
            if (this.promptTplStore) {
              this.promptTemplates = this.promptTplStore.saveCustomTemplate(tpl);
              this.showToast(`已保存模板：${tpl.name}`);
            }
          },
          onDeleteCustom: (id: string) => {
            if (this.promptTplStore) {
              this.promptTemplates = this.promptTplStore.removeCustomTemplate(id);
              this.showToast('已删除自定义模板');
            }
          },
          onClose: () => {
            this.showPromptLibrary = false;
            this.restoreT1DrawerIfNeeded();
          }
        })
      }

      // UX-3: Native AI Markdown Reading Mode Modal
      if (this.showReadingMode) {
        ReadingModeModal({
          isLandscape: this.isLandscape,
          canvasHeightVp: this.canvasHeightVp,
          onCopyText: (text: string, label: string) => {
            this.copyTextToClipboard(text, label);
          },
          onSendToAiEditor: (text: string) => {
            this.showReadingMode = false;
            this.openCommandEditor(text, 'prompt');
          },
          onClose: () => {
            this.showReadingMode = false;
            this.restoreT1DrawerIfNeeded();
          }
        })
      }

      // Sprint 5B: Mosh UDP 3-Second Firewall Fallback Banner (1-tap seamless SSH switch)
      if (this.moshBlockedBanner !== null && !this.hasOpenModal()) {
        Row({ space: 8 }) {
          Column({ space: 2 }) {
            Text(`⚠ Mosh UDP :${this.moshBlockedBanner.udpPort} 3 秒无回包`)
              .fontColor('#F9E2AF')
              .fontSize(11)
              .fontWeight(FontWeight.Bold)
            Text('当前网络防火墙可能拦截了 UDP 60000-61000，建议一键无缝切回 SSH。')
              .fontColor('#CDD6F4')
              .fontSize(10)
              .maxLines(2)
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)

          Button('切回 SSH', { type: ButtonType.Normal, stateEffect: false })
            .height(28)
            .padding({ left: 10, right: 10 })
            .fontSize(10)
            .fontWeight(FontWeight.Bold)
            .fontColor('#11111B')
            .backgroundColor('#A6E3A1')
            .borderRadius(7)
            .onClick(() => this.fallbackMoshToSsh())

          Button('✕', { type: ButtonType.Normal, stateEffect: false })
            .width(24)
            .height(24)
            .padding(0)
            .fontSize(10)
            .fontColor('#9EA7C4')
            .backgroundColor('#232638')
            .borderRadius(6)
            .onClick(() => {
              this.moshBlockedBanner = null;
            })
        }
        .width('92%')
        .constraintSize({ maxWidth: 540 })
        .margin({ top: this.broadcastActive ? 54 : 12 })
        .padding({ left: 11, right: 10, top: 8, bottom: 8 })
        .backgroundColor('#F4262016')
        .border({ width: 1.2, color: '#F9E2AF', radius: 12 })
        .shadow({ radius: 18, color: '#AA000000', offsetX: 0, offsetY: 6 })
      }

      // UX-4: Unified Chunked Async File Transfer Center Modal
      if (this.showTransferCenter) {
        TransferCenterModal({
          isLandscape: this.isLandscape,
          onLocateRemoteDir: (remoteDir: string) => {
            this.showTransferCenter = false;
            this.drawerTab = 'sftp';
            this.showConnectBar = true;
            this.loadSftpDir(remoteDir);
          },
          onUploadMore: () => {
            this.pickAndUploadLocalFile(this.sftpPath || '.');
          },
          onToast: (msg: string) => this.showToast(msg),
          onClose: () => {
            this.showTransferCenter = false;
            this.restoreT1DrawerIfNeeded();
          }
        })
      }

      // UX-4: Warp-Style Command Blocks Modal
      if (this.showCommandBlocks) {
        CommandBlocksModal({
          isLandscape: this.isLandscape,
          canvasHeightVp: this.canvasHeightVp,
          onCopyText: (text: string, label: string) => this.copyTextToClipboard(text, label),
          onSendToAi: (text: string) => {
            this.showCommandBlocks = false;
            this.openCommandEditor(text, 'prompt');
          },
          onOpenSnapshot: (text: string) => {
            this.showCommandBlocks = false;
            this.snapshotInitialText = text;
            this.showSnapshotModal = true;
          },
          onSaveAsSnippet: (command: string) => {
            if (this.hostStore) {
              this.snippets = this.hostStore.addSnippet(command.slice(0, 24), `${command}\r`);
              this.showToast('已收藏到常用片段');
            }
          },
          onClose: () => {
            this.showCommandBlocks = false;
            this.restoreT1DrawerIfNeeded();
          }
        })
      }

      // UX-4: Carbon-Style Terminal Snapshot & Redacted Share Modal
      if (this.showSnapshotModal) {
        TerminalSnapshotModal({
          initialText: this.snapshotInitialText,
          hostLabel: this.activeTabLabel(),
          isLandscape: this.isLandscape,
          onCopyText: (text: string, label: string) => this.copyTextToClipboard(text, label),
          onClose: () => {
            this.showSnapshotModal = false;
            this.snapshotInitialText = '';
            this.restoreT1DrawerIfNeeded();
          }
        })
      }

      // UX-5: Portable Backup / Restore & Sanitized Diagnostics Modal
      if (this.showBackupModal) {
        BackupRestoreModal({
          hostStore: this.hostStore,
          projectStore: this.projectStore,
          promptStore: this.promptTplStore,
          perfJson: ohmykitty.getPerfStats(),
          cryptoJson: ohmykitty.getConnectionCryptoInfo(),
          formFactorLabel: this.foldHoverEnabled ? '折叠悬停触控模式' : this.layoutMetrics().label,
          tabCount: this.tabs.length,
          isLandscape: this.isLandscape,
          onCopyText: (text: string, msg: string) => this.copyTextToClipboard(text, msg),
          onRestored: () => {
            if (this.hostStore) {
              this.savedHosts = this.hostStore.list();
              this.snippets = this.hostStore.listSnippets();
            }
            if (this.projectStore) {
              this.projects = this.projectStore.listProjects();
            }
            if (this.promptTplStore) {
              this.promptTemplates = this.promptTplStore.listTemplates();
            }
            this.showToast('配置已合并恢复！');
          },
          onClose: () => {
            this.showBackupModal = false;
            this.restoreT1DrawerIfNeeded();
          }
        })
      }

      // UX-5: System Share Menu Receiver Modal
      if (this.incomingShare !== null) {
        ShareReceiveModal({
          payload: this.incomingShare,
          isRemoteConnected: this.activeConnState === 'connected',
          activeCwd: this.activeCwd,
          onUploadUris: (uris: string[]) => {
            this.uploadSharedUris(uris);
          },
          onSendToAiPrompt: (text: string) => {
            this.incomingShare = null;
            this.openCommandEditor(text, 'prompt');
          },
          onSendToEditor: (text: string) => {
            this.incomingShare = null;
            this.openCommandEditor(text, 'command');
          },
          onSaveAsSnippet: (text: string) => {
            if (this.hostStore) {
              this.snippets = this.hostStore.addSnippet(text.slice(0, 24), `${text}\r`);
              this.showToast('已保存系统分享内容到常用片段');
            }
            this.incomingShare = null;
          },
          onClose: () => {
            this.incomingShare = null;
          }
        })
      }

      // Sprint 5C: Negotiated Cryptography & Post-Quantum KEX Details Modal (Obsidian Glass)
      if (this.showCryptoModal && this.activeCryptoInfo !== null) {
        Column({ space: 10 }) {
          Row({ space: 8 }) {
            Row()
              .width(8)
              .height(8)
              .borderRadius(4)
              .backgroundColor('#A6E3A1')
            Text('传输加密与后量子安全详情')
              .fontColor('#EEF2FF')
              .fontSize(13.5)
              .fontWeight(FontWeight.Bold)
              .layoutWeight(1)
            Button('返回', { type: ButtonType.Normal, stateEffect: false })
              .height(26)
              .padding({ left: 10, right: 10 })
              .fontSize(11)
              .fontColor('#BAC2DE')
              .backgroundColor('#1A1D2D')
              .border({ width: 1, color: '#2D324A', radius: 7 })
              .onClick(() => {
                this.showCryptoModal = false;
                this.restoreT1DrawerIfNeeded();
              })
          }
          .width('100%')

          Column({ space: 6 }) {
            Text(`协议栈: ${this.activeCryptoInfo.protocol}`)
              .fontColor('#EEF2FF')
              .fontSize(11.5)
              .fontFamily('monospace')
              .width('100%')
            Text(`密钥交换 (KEX): ${this.activeCryptoInfo.kex}`)
              .fontColor('#94E2D5')
              .fontSize(11)
              .fontFamily('monospace')
              .width('100%')
            Text(`对称加密: ${this.activeCryptoInfo.cipher}`)
              .fontColor('#9CC2FF')
              .fontSize(11)
              .fontFamily('monospace')
              .width('100%')
            Text(`主机公钥: ${this.activeCryptoInfo.hostKeyAlg} · 跳板数: ${this.activeCryptoInfo.jumpHops}`)
              .fontColor('#D6B8FF')
              .fontSize(11)
              .fontFamily('monospace')
              .width('100%')
            if (this.activeCryptoInfo.fingerprint.length > 0) {
              Text(`指纹: ${this.activeCryptoInfo.fingerprint}`)
                .fontColor('#8C94B0')
                .fontSize(10)
                .fontFamily('monospace')
                .width('100%')
            }
          }
          .width('100%')
          .padding(10)
          .backgroundColor('#0F111B')
          .border({ width: 1, color: '#24283D', radius: 10 })
        }
        .width('90%')
        .constraintSize({ maxWidth: 440 })
        .margin({ top: this.isLandscape ? 14 : 64 })
        .padding(14)
        .backgroundColor('#F8121420')
        .border({ width: 1, color: '#2F5E41', radius: 16 })
        .shadow({ radius: 28, color: '#CC000000', offsetY: 10 })
      }

      // UX-5: Foldable Hover Lower-Half Ergonomic Touchpad & Quick Keys Deck
      if (this.foldHoverEnabled && !this.hasOpenModal() && !this.keyboardVisible) {
        Column({ space: 8 }) {
          Row({ space: 6 }) {
            Text('📱 折叠悬停触控区 · 上半屏终端 / 下半屏精准操控')
              .fontColor('#94E2D5')
              .fontSize(10)
              .fontWeight(FontWeight.Medium)
              .layoutWeight(1)
            Button('唤起键盘', { type: ButtonType.Normal, stateEffect: false })
              .height(24)
              .padding({ left: 8, right: 8 })
              .fontSize(10)
              .fontColor('#89B4FA')
              .backgroundColor('#1A2236')
              .borderRadius(6)
              .onClick(() => this.showKeyboard())
            Button('退出悬停', { type: ButtonType.Normal, stateEffect: false })
              .height(24)
              .padding({ left: 8, right: 8 })
              .fontSize(10)
              .fontColor('#F38BA8')
              .backgroundColor('#2B1F29')
              .borderRadius(6)
              .onClick(() => this.toggleFoldHoverMode())
          }
          .width('100%')

          CursorTrackpad({
            bottomOffsetVp: 8,
            onClose: () => this.toggleFoldHoverMode()
          })
        }
        .width('94%')
        .padding(10)
        .backgroundColor('#EA12131E')
        .border({ width: 1, color: '#2F555D', radius: 14 })
        .position({ x: '3%', y: '56%' })
      }

      // UX-3: Project Task Timeline Modal
      if (this.showTimelineModal) {
        TaskTimelineModal({
          events: this.timelineEvents,
          isLandscape: this.isLandscape,
          onClearTimeline: () => {
            if (this.projectStore) {
              this.projectStore.clearTimeline();
              this.timelineEvents = [];
              this.showToast('已清空项目任务时间线');
            }
          },
          onClose: () => {
            this.showTimelineModal = false;
            this.restoreT1DrawerIfNeeded();
          }
        })
      }

      // UX-1: Unified Draft Center Modal (HUKS Encrypted Prompts & SFTP Drafts)
      if (this.showDraftCenter) {
        DraftCenterModal({
          drafts: this.draftList,
          isLandscape: this.isLandscape,
          onLoadPreview: async (key: string): Promise<string> => {
            return this.draftStore ? await this.draftStore.loadDraft(key) : '';
          },
          onRestoreDraft: (meta: DraftMeta, content: string) => {
            this.showDraftCenter = false;
            if (content.length === 0) {
              this.showToast('草稿内容为空');
              return;
            }
            this.openCommandEditor(content, meta.kind === 'prompt' ? 'prompt' : 'raw');
          },
          onCopyDraft: (meta: DraftMeta, content: string) => {
            if (content.length === 0) {
              this.showToast('草稿内容为空');
              return;
            }
            this.copyTextToClipboard(content, `已复制草稿：${meta.targetLabel}`);
          },
          onDeleteDraft: (key: string) => {
            if (this.draftStore) {
              this.draftStore.clearDraft(key);
              this.refreshDraftList();
              this.showToast('已删除草稿');
            }
          },
          onPruneStale: () => {
            if (this.draftStore) {
              const removed = this.draftStore.pruneStaleDrafts(7 * 24 * 3600 * 1000);
              this.refreshDraftList();
              this.showToast(removed > 0 ? `已清理 ${removed} 条 7 天前过期草稿` : '没有 7 天前的过期草稿');
            }
          },
          onClearAll: () => {
            if (this.draftStore) {
              this.draftStore.clearAllDrafts();
              this.refreshDraftList();
              this.showToast('已清空全部草稿');
            }
          },
          onClose: () => {
            this.showDraftCenter = false;
            this.restoreT1DrawerIfNeeded();
          }
        })
      }

      // Trusted Host Fingerprints (known_hosts) Manager Modal (Sprint 5A)
      if (this.showKnownHostsModal) {
        Column({ space: 10 }) {
          Row({ space: 8 }) {
            Text(`已信任主机指纹 (${this.knownHosts.length})`)
              .fontColor('#E2E8F8')
              .fontSize(14)
              .fontWeight(FontWeight.Bold)
              .layoutWeight(1)
            Button('✕', { type: ButtonType.Normal, stateEffect: false })
              .width(28)
              .height(28)
              .padding(0)
              .fontSize(12)
              .fontColor('#9399B2')
              .backgroundColor('#1C2032')
              .border({ width: 1, color: '#2E344D', radius: 8 })
              .onClick(() => {
                this.showKnownHostsModal = false;
                this.restoreT1DrawerIfNeeded();
              })
          }
          .width('100%')

          if (this.knownHosts.length === 0) {
            Text('暂无已保存的主机指纹。首次连接 SSH/Mosh 或跳板机确认 TOFU 后会自动记录在此。')
              .fontColor('#7F849C')
              .fontSize(11)
              .padding({ top: 14, bottom: 14 })
          } else {
            Scroll() {
              Column({ space: 6 }) {
                ForEach(this.knownHosts, (kh: KnownHostEntry) => {
                  Row({ space: 8 }) {
                    Column({ space: 2 }) {
                      Text(kh.hostKey)
                        .fontColor('#89B4FA')
                        .fontSize(12)
                        .fontFamily('monospace')
                        .fontWeight(FontWeight.Medium)
                      Text(kh.fingerprint)
                        .fontColor('#9399B2')
                        .fontSize(9)
                        .fontFamily('monospace')
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                    }
                    .alignItems(HorizontalAlign.Start)
                    .layoutWeight(1)

                    Button('撤销', { type: ButtonType.Normal, stateEffect: false })
                      .height(26)
                      .padding({ left: 9, right: 9 })
                      .fontSize(10)
                      .fontColor('#F38BA8')
                      .backgroundColor('#261A23')
                      .border({ width: 1, color: '#4A2B3A', radius: 7 })
                      .onClick(() => {
                        if (this.hostStore) {
                          this.knownHosts = this.hostStore.removeKnownHost(kh.hostKey);
                          this.showToast(`已撤销 ${kh.hostKey} 指纹`);
                        }
                      })
                  }
                  .width('100%')
                  .padding(9)
                  .backgroundColor('#191C2B')
                  .border({ width: 1, color: '#262B40', radius: 10 })
                }, (kh: KnownHostEntry) => `${kh.hostKey}_${kh.fingerprint}`)
              }
            }
            .align(Alignment.TopStart)
            .constraintSize({ maxHeight: this.isLandscape ? 200 : 320 })
          }
        }
        .width('92%')
        .constraintSize({ maxWidth: 480 })
        .margin({ top: this.isLandscape ? 16 : 64 })
        .padding(15)
        .backgroundColor('#F7131522')
        .border({ width: 1, color: '#30354D', radius: 18 })
        .shadow({ radius: 32, color: '#CC000000', offsetX: 0, offsetY: 12 })
      }

      // SSH keyboard-interactive (2FA / OTP) Authentication Modal (Sprint 5A)
      if (this.pendingAuthPrompt !== null) {
        Column({ space: 10 }) {
          Text(this.pendingAuthPrompt.title.length > 0 ? this.pendingAuthPrompt.title : 'SSH 二次验证 (2FA / OTP)')
            .fontColor('#F9E2AF')
            .fontSize(14)
            .fontWeight(FontWeight.Bold)
            .width('100%')

          if (this.pendingAuthPrompt.host.length > 0 || this.pendingAuthPrompt.body.length > 0) {
            Text(
              this.pendingAuthPrompt.body.length > 0
                ? `${this.pendingAuthPrompt.host} · ${this.pendingAuthPrompt.body}`
                : `主机：${this.pendingAuthPrompt.host}`
            )
              .fontColor('#A6ADC8')
              .fontSize(11)
              .width('100%')
          }

          ForEach(this.pendingAuthPrompt.prompts, (pf: AuthPromptField, idx: number) => {
            Column({ space: 4 }) {
              Text(pf.text || 'Verification code:')
                .fontColor('#CDD6F4')
                .fontSize(11)
                .fontFamily('monospace')
                .width('100%')
              TextInput({ placeholder: '输入验证码 / 动态口令', text: this.authPromptValues[idx] ?? '' })
                .type(pf.echo ? InputType.Normal : InputType.Password)
                .width('100%')
                .height(38)
                .padding({ left: 10, right: 10, top: 0, bottom: 0 })
                .fontSize(13)
                .fontFamily('monospace')
                .fontColor('#EDF1FF')
                .placeholderColor('#636B87')
                .backgroundColor('#0B0D15')
                .border({ width: 1, color: '#2E344D', radius: 10 })
                .onChange((v: string) => {
                  const next = this.authPromptValues.slice();
                  next[idx] = v;
                  this.authPromptValues = next;
                })
            }
            .width('100%')
          }, (pf: AuthPromptField, idx: number) => `ap_${idx}_${pf.text}`)

          Row({ space: 8 }) {
            Button('取消', { type: ButtonType.Normal, stateEffect: false })
              .layoutWeight(1)
              .height(34)
              .fontSize(12)
              .fontColor('#CBD5EC')
              .backgroundColor('#1C2032')
              .border({ width: 1, color: '#2E344D', radius: 9 })
              .onClick(() => {
                this.pendingAuthPrompt = null;
                this.authPromptValues = [];
                ohmykitty.respondAuthPrompt(undefined);
              })

            Button('提交验证', { type: ButtonType.Normal, stateEffect: false })
              .layoutWeight(1)
              .height(34)
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor('#0E1018')
              .backgroundColor('#A6E3A1')
              .borderRadius(9)
              .onClick(() => {
                const answers = this.authPromptValues.slice();
                this.pendingAuthPrompt = null;
                this.authPromptValues = [];
                ohmykitty.respondAuthPrompt(answers);
              })
          }
          .width('100%')
        }
        .width('92%')
        .constraintSize({ maxWidth: 460 })
        .margin({ top: this.isLandscape ? 16 : 72 })
        .padding(15)
        .backgroundColor('#F7131522')
        .border({ width: 1, color: '#30354D', radius: 18 })
        .shadow({ radius: 32, color: '#CC000000', offsetX: 0, offsetY: 12 })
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
