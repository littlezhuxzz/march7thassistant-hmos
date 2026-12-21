import { AbilityConstant, ConfigurationConstant, UIAbility, Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { window } from '@kit.ArkUI';
import { HostRuntime } from '../host/HostRuntime';
import { HostLog } from '../host/HostLog';

const DOMAIN = 0x0000;
const TAG = 'M7AHostAbility';

export default class EntryAbility extends UIAbility {
  private mainWindow: window.Window | null = null;

  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    try {
      this.context.getApplicationContext().setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET);
    } catch (err) {
      hilog.warn(DOMAIN, TAG, 'setColorMode failed: %{public}s', JSON.stringify(err));
    }
    HostRuntime.getInstance().init(this.context);
    hilog.info(DOMAIN, TAG, '%{public}s', 'Ability onCreate');
  }

  onDestroy(): void {
    HostRuntime.getInstance().shutdown();
    hilog.info(DOMAIN, TAG, '%{public}s', 'Ability onDestroy');
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    hilog.info(DOMAIN, TAG, '%{public}s', 'Ability onWindowStageCreate');
    windowStage.loadContent('pages/Index', (err) => {
      if (err.code) {
        hilog.error(DOMAIN, TAG, 'Failed to load the content. Cause: %{public}s', JSON.stringify(err));
        return;
      }
      hilog.info(DOMAIN, TAG, '%{public}s', 'Succeeded in loading the content.');
      try {
        const win: window.Window = windowStage.getMainWindowSync();
        this.mainWindow = win;
        win.maximize().then(() => {
          HostLog.info('window', 'maximize ok');
        }).catch((error: Error) => {
          hilog.warn(DOMAIN, TAG, 'maximize failed: %{public}s', error.message);
          HostLog.warn('window', 'maximize failed: ' + error.message);
        });
        win.setWindowLayoutFullScreen(true).then(() => {
          HostLog.info('window', 'layoutFullScreen=true');
        }).catch((error: Error) => {
          hilog.warn(DOMAIN, TAG, 'setWindowLayoutFullScreen failed: %{public}s', error.message);
          HostLog.warn('window', 'layoutFullScreen failed: ' + error.message);
        });
        win.setWindowKeepScreenOn(true).then(() => {
          HostLog.info('window', 'keepScreenOn=true');
        }).catch((error: Error) => {
          hilog.warn(DOMAIN, TAG, 'setWindowKeepScreenOn failed: %{public}s', error.message);
          HostLog.warn('window', 'keepScreenOn failed: ' + error.message);
        });
      } catch (err) {
        hilog.warn(DOMAIN, TAG, 'window setup failed: %{public}s', JSON.stringify(err));
      }
    });
  }

  onWindowStageDestroy(): void {
    this.mainWindow = null;
    hilog.info(DOMAIN, TAG, '%{public}s', 'Ability onWindowStageDestroy');
  }

  onForeground(): void {
    hilog.info(DOMAIN, TAG, '%{public}s', 'Ability onForeground');
    HostRuntime.getInstance().onAppForeground();
    if (this.mainWindow !== null) {
      this.mainWindow.setWindowKeepScreenOn(true).catch((error: Error) => {
        hilog.warn(DOMAIN, TAG, 'setWindowKeepScreenOn failed: %{public}s', error.message);
      });
    }
  }

  onBackground(): void {
    hilog.info(DOMAIN, TAG, '%{public}s', 'Ability onBackground');
    HostRuntime.getInstance().onAppBackground();
  }
}
