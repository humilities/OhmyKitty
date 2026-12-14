import { AbilityConstant, ConfigurationConstant, UIAbility, Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { window } from '@kit.ArkUI';

const DOMAIN = 0x0000;

export default class EntryAbility extends UIAbility {
  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    hilog.info(DOMAIN, 'OhmyKitty', '%{public}s', 'Ability onCreate');
  }

  onDestroy(): void {
    hilog.info(DOMAIN, 'OhmyKitty', '%{public}s', 'Ability onDestroy');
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
        try {
          mainWindow.setWindowBackgroundColor('#1E1E2E');
          mainWindow.setWindowSystemBarProperties({
            statusBarColor: '#1E1E2E',
            statusBarContentColor: '#CDD6F4',
            navigationBarColor: '#1E1E2E',
            navigationBarContentColor: '#CDD6F4',
          });
        } catch (barErr) {
          hilog.error(DOMAIN, 'OhmyKitty', 'Failed to style system bars: %{public}s', JSON.stringify(barErr));
        }
      }
    });

    windowStage.loadContent('pages/Index', (err) => {
      if (err.code) {
        hilog.error(DOMAIN, 'OhmyKitty', 'Failed to load content: %{public}s', JSON.stringify(err));
        return;
      }
      hilog.info(DOMAIN, 'OhmyKitty', 'Succeeded in loading pages/Index.');
    });
  }

  onForeground(): void {
    hilog.info(DOMAIN, 'OhmyKitty', '%{public}s', 'Ability onForeground');
  }

  onBackground(): void {
    hilog.info(DOMAIN, 'OhmyKitty', '%{public}s', 'Ability onBackground');
  }
}
