import { AbilityConstant, ConfigurationConstant, UIAbility, Want } from '@kit.AbilityKit';
import { backgroundTaskManager } from '@kit.BackgroundTasksKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { window } from '@kit.ArkUI';

const DOMAIN = 0x0000;

export default class EntryAbility extends UIAbility {
  private keyboardListenerAttached: boolean = false;
  private suspendDelayId: number = -1;

  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    hilog.info(DOMAIN, 'OhmyKitty', '%{public}s', 'Ability onCreate');
  }

  onDestroy(): void {
    this.releaseBackgroundKeepAlive();
    hilog.info(DOMAIN, 'OhmyKitty', '%{public}s', 'Ability onDestroy');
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

  private applyImmersiveFullscreen(mainWindow: window.Window): void {
    try {
      mainWindow.setWindowBackgroundColor('#1E1E2E');
      mainWindow.setWindowLayoutFullScreen(true);
      // Prefer Landscape on startup for full-width terminal & Neovim experience
      mainWindow.setPreferredOrientation(window.Orientation.LANDSCAPE);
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
    hilog.info(DOMAIN, 'OhmyKitty', '%{public}s', 'Ability onForeground');
  }

  onBackground(): void {
    this.requestBackgroundKeepAlive();
    hilog.info(DOMAIN, 'OhmyKitty', '%{public}s', 'Ability onBackground');
  }
}
