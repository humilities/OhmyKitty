import { AbilityConstant, ConfigurationConstant, UIAbility, Want, wantAgent } from '@kit.AbilityKit';
import { backgroundTaskManager } from '@kit.BackgroundTasksKit';
import { i18n } from '@kit.LocalizationKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { window } from '@kit.ArkUI';
import { HostStore, OrientationMode } from '../model/HostStore';

const DOMAIN = 0x0000;

export default class EntryAbility extends UIAbility {
  private keyboardListenerAttached: boolean = false;
  private orientationInitialized: boolean = false;
  private mainWindowRef?: window.Window;
  private suspendDelayId: number = -1;
  private continuousRunning: boolean = false;

  private dispatchNotificationWant(want?: Want): void {
    if (!want) {
      return;
    }
    // 1. Handle HarmonyOS System Share Menu (`ohos.want.action.sendData`)
    if (want.action === 'ohos.want.action.sendData') {
      const uris: string[] = [];
      if (typeof want.uri === 'string' && want.uri.length > 0) {
        uris.push(want.uri);
      }
      let sharedText = '';
      if (want.parameters) {
        const params = want.parameters as Record<string, Object>;
        const stream = params['ability.params.stream'];
        if (Array.isArray(stream)) {
          const arr = stream as Object[];
          for (let i = 0; i < arr.length; i++) {
            const u = arr[i];
            if (typeof u === 'string' && u.length > 0 && uris.indexOf(u) < 0) {
              uris.push(u);
            }
          }
        }
        const txtKeys = ['text', 'ohos.extra.param.key.shareAbstract', 'ohos.extra.param.key.content'];
        for (let k = 0; k < txtKeys.length; k++) {
          const val = params[txtKeys[k]];
          if (typeof val === 'string' && val.trim().length > 0) {
            sharedText = val;
            break;
          }
        }
      }
      if (uris.length > 0 || sharedText.length > 0) {
        const sharePayload = JSON.stringify({
          uris: uris,
          text: sharedText,
          receivedAt: Date.now()
        });
        AppStorage.setOrCreate('pendingShareJson', sharePayload);
        const sSeq = AppStorage.get<number>('pendingShareSeq') ?? 0;
        AppStorage.setOrCreate('pendingShareSeq', sSeq + 1);
        return;
      }
    }

    if (!want.parameters) {
      return;
    }
    const params = want.parameters as Record<string, Object>;
    const action = params['omkAction'];
    if (action === 'open_ai_alert') {
      const payload = JSON.stringify({
        alertId: typeof params['alertId'] === 'number' ? params['alertId'] : 0,
        tabId: typeof params['tabId'] === 'number' ? params['tabId'] : -1,
        paneIdx: typeof params['paneIdx'] === 'number' ? params['paneIdx'] : 0,
        hostId: typeof params['hostId'] === 'string' ? params['hostId'] : '',
        hostName: typeof params['hostName'] === 'string' ? params['hostName'] : '',
        kind: typeof params['kind'] === 'string' ? params['kind'] : 'waiting_input'
      });
      AppStorage.setOrCreate('pendingAiJumpJson', payload);
      const seq = AppStorage.get<number>('pendingAiJumpSeq') ?? 0;
      AppStorage.setOrCreate('pendingAiJumpSeq', seq + 1);
      return;
    }

    // 2. Handle HarmonyOS Desktop Service Card router triggers
    if (typeof action === 'string' && (
      action === 'open_home' || action === 'resume_workspace' || action === 'open_ai' || action === 'open_sftp'
    )) {
      AppStorage.setOrCreate('pendingCardAction', action);
      const cSeq = AppStorage.get<number>('pendingCardActionSeq') ?? 0;
      AppStorage.setOrCreate('pendingCardActionSeq', cSeq + 1);
    }
  }

  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    AppStorage.setOrCreate('foregroundSeq', 0);
    AppStorage.setOrCreate('backgroundSeq', 0);
    AppStorage.setOrCreate('remoteSessionActive', false);
    AppStorage.setOrCreate('pendingAiJumpSeq', 0);
    AppStorage.setOrCreate('pendingAiJumpJson', '');
    AppStorage.setOrCreate('pendingShareSeq', 0);
    AppStorage.setOrCreate('pendingShareJson', '');
    AppStorage.setOrCreate('pendingCardActionSeq', 0);
    AppStorage.setOrCreate('pendingCardAction', '');
    this.dispatchNotificationWant(want);
    try {
      const store = new HostStore(this.context);
      const lang = store.getAppLanguage();
      if (lang !== 'system') {
        i18n.System.setAppPreferredLanguage(lang);
      }
    } catch (_) {
      // ignore on devices without preferred language API
    }
    hilog.info(DOMAIN, 'OhmyKitty', '%{public}s', 'Ability onCreate');
  }

  onNewWant(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    this.dispatchNotificationWant(want);
    hilog.info(DOMAIN, 'OhmyKitty', '%{public}s', 'Ability onNewWant');
  }

  onDestroy(): void {
    this.stopContinuousKeepAlive();
    this.releaseBackgroundKeepAlive();
    hilog.info(DOMAIN, 'OhmyKitty', '%{public}s', 'Ability onDestroy');
  }

  private async startContinuousKeepAlive(): Promise<void> {
    if (this.continuousRunning) {
      return;
    }
    try {
      const wantAgentInfo: wantAgent.WantAgentInfo = {
        wants: [
          {
            bundleName: this.context.abilityInfo.bundleName,
            abilityName: this.context.abilityInfo.name
          }
        ],
        actionType: wantAgent.OperationType.START_ABILITY,
        requestCode: 0,
        actionFlags: [wantAgent.WantAgentFlags.UPDATE_PRESENT_FLAG]
      };
      const agent = await wantAgent.getWantAgent(wantAgentInfo);
      await backgroundTaskManager.startBackgroundRunning(
        this.context,
        backgroundTaskManager.BackgroundMode.DATA_TRANSFER,
        agent
      );
      this.continuousRunning = true;
      hilog.info(DOMAIN, 'OhmyKitty', 'Started DATA_TRANSFER continuous background task');
    } catch (err) {
      hilog.warn(DOMAIN, 'OhmyKitty', 'startBackgroundRunning unavailable: %{public}s', JSON.stringify(err));
    }
  }

  private stopContinuousKeepAlive(): void {
    if (!this.continuousRunning) {
      return;
    }
    this.continuousRunning = false;
    try {
      backgroundTaskManager.stopBackgroundRunning(this.context).catch(() => {});
    } catch (_) {
      // ignore
    }
  }

  private requestBackgroundKeepAlive(): void {
    if (this.suspendDelayId >= 0) {
      return;
    }
    try {
      const info = backgroundTaskManager.requestSuspendDelay('OhmyKitty SSH session keep-alive', () => {
        this.releaseBackgroundKeepAlive();
      });
      this.suspendDelayId = info.requestId;
      hilog.info(DOMAIN, 'OhmyKitty', 'Acquired background suspend delay id=%{public}d', this.suspendDelayId);
    } catch (err) {
      hilog.warn(DOMAIN, 'OhmyKitty', 'Background keep-alive unavailable: %{public}s', JSON.stringify(err));
    }
  }

  private releaseBackgroundKeepAlive(): void {
    if (this.suspendDelayId < 0) {
      return;
    }
    try {
      backgroundTaskManager.cancelSuspendDelay(this.suspendDelayId);
    } catch (_) {
      // ignore
    }
    this.suspendDelayId = -1;
  }

  private applyStoredOrientation(mainWindow: window.Window): void {
    try {
      const store = new HostStore(this.context);
      const mode: OrientationMode = store.getOrientationMode();
      // Use true hardware sensor AUTO_ROTATION (not AUTO_ROTATION_RESTRICTED) so
      // turning the phone physically always rotates smoothly even if global portrait lock is ON.
      let target: window.Orientation = window.Orientation.AUTO_ROTATION;
      if (mode === 'landscape') {
        target = window.Orientation.AUTO_ROTATION_LANDSCAPE;
      } else if (mode === 'portrait') {
        target = window.Orientation.PORTRAIT;
      } else if (mode === 'remember') {
        target = store.getLastLandscape()
          ? window.Orientation.USER_ROTATION_LANDSCAPE
          : window.Orientation.USER_ROTATION_PORTRAIT;
      }
      mainWindow.setPreferredOrientation(target);
    } catch (err) {
      hilog.warn(DOMAIN, 'OhmyKitty', 'setPreferredOrientation failed: %{public}s', JSON.stringify(err));
    }
  }

  private applyImmersiveFullscreen(mainWindow: window.Window): void {
    try {
      this.mainWindowRef = mainWindow;
      mainWindow.setWindowBackgroundColor('#1E1E2E');
      mainWindow.setWindowLayoutFullScreen(true);
      if (!this.orientationInitialized) {
        this.orientationInitialized = true;
        this.applyStoredOrientation(mainWindow);
      }
      // Hide both top status bar (clock/battery/signal) and bottom nav bar like Termux
      mainWindow.setWindowSystemBarEnable([]);
      mainWindow.setSpecificSystemBarEnabled('navigationIndicator', false);
      if (!this.keyboardListenerAttached) {
        this.keyboardListenerAttached = true;
        AppStorage.setOrCreate('keyboardHeightPx', 0);
        mainWindow.on('keyboardHeightChange', (heightPx: number) => {
          AppStorage.setOrCreate('keyboardHeightPx', heightPx);
        });
      }
    } catch (err) {
      hilog.error(DOMAIN, 'OhmyKitty', 'Failed to enable immersive fullscreen: %{public}s', JSON.stringify(err));
    }
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    hilog.info(DOMAIN, 'OhmyKitty', '%{public}s', 'Ability onWindowStageCreate');

    try {
      this.context.getApplicationContext().setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_DARK);
    } catch (err) {
      hilog.error(DOMAIN, 'OhmyKitty', 'Failed to set dark colorMode: %{public}s', JSON.stringify(err));
    }

    windowStage.getMainWindow((winErr, mainWindow) => {
      if (!winErr.code && mainWindow) {
        this.applyImmersiveFullscreen(mainWindow);
      }
    });

    windowStage.loadContent('pages/Index', (err) => {
      if (err.code) {
        hilog.error(DOMAIN, 'OhmyKitty', 'Failed to load content: %{public}s', JSON.stringify(err));
        return;
      }
      windowStage.getMainWindow((winErr, mainWindow) => {
        if (!winErr.code && mainWindow) {
          this.applyImmersiveFullscreen(mainWindow);
        }
      });
      hilog.info(DOMAIN, 'OhmyKitty', 'Succeeded in loading pages/Index.');
    });
  }

  onForeground(): void {
    this.releaseBackgroundKeepAlive();
    if (this.mainWindowRef) {
      try {
        this.mainWindowRef.setWindowSystemBarEnable([]);
        this.mainWindowRef.setSpecificSystemBarEnabled('navigationIndicator', false);
        const store = new HostStore(this.context);
        if (store.getOrientationMode() === 'system') {
          this.mainWindowRef.setPreferredOrientation(window.Orientation.AUTO_ROTATION);
        }
      } catch (_) {
        // ignore
      }
    }
    const prev = AppStorage.get<number>('foregroundSeq') ?? 0;
    AppStorage.setOrCreate('foregroundSeq', prev + 1);
    hilog.info(DOMAIN, 'OhmyKitty', '%{public}s', 'Ability onForeground');
  }

  onBackground(): void {
    const bgPrev = AppStorage.get<number>('backgroundSeq') ?? 0;
    AppStorage.setOrCreate('backgroundSeq', bgPrev + 1);
    const hasRemote = AppStorage.get<boolean>('remoteSessionActive') ?? false;
    if (hasRemote) {
      this.startContinuousKeepAlive();
    }
    this.requestBackgroundKeepAlive();
    hilog.info(DOMAIN, 'OhmyKitty', '%{public}s', 'Ability onBackground');
  }
}
