import { AbilityConstant, Configuration, ConfigurationConstant, UIAbility, Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { window } from '@kit.ArkUI';
import { deviceInfo } from '@kit.BasicServicesKit';
import { HostRuntime } from '../host/HostRuntime';
import { HostLog } from '../host/HostLog';
import { WindowManager } from '../common/WindowManager';
import { AppStore } from '../viewmodel/AppStore';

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
    AppStore.getInstance().bindContext(this.context);
    hilog.info(DOMAIN, TAG, '%{public}s', 'Ability onCreate');
  }

  onDestroy(): void {
    HostRuntime.getInstance().shutdown();
    hilog.info(DOMAIN, TAG, '%{public}s', 'Ability onDestroy');
  }

  onConfigurationUpdate(newConfig: Configuration): void {
    WindowManager.getInstance().updateSystemColorMode(newConfig.colorMode);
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
        WindowManager.getInstance().init(this.context, win);
        WindowManager.getInstance().applyThemeColorMode(AppStore.getInstance().themeMode);
        if (deviceInfo.deviceType === '2in1') {
          win.maximize().then(() => {
            HostLog.info('window', 'maximize ok');
          }).catch((error: Error) => {
            hilog.warn(DOMAIN, TAG, 'maximize failed: %{public}s', error.message);
            HostLog.warn('window', 'maximize failed: ' + error.message);
          });
        }
        win.setWindowLayoutFullScreen(true).then(() => {
          HostLog.info('window', 'layoutFullScreen=true');
          WindowManager.getInstance().refreshMetrics();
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
      } catch (err2) {
        hilog.warn(DOMAIN, TAG, 'window setup failed: %{public}s', JSON.stringify(err2));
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
    WindowManager.getInstance().refreshMetrics();
    if (this.mainWindow !== null) {
      this.mainWindow.setWindowKeepScreenOn(true).catch((error: Error) => {
        hilog.warn(DOMAIN, TAG, 'setWindowKeepScreenOn failed: %{public}s', error.message);
      });
    }
    AppStore.getInstance().onAppForeground();
  }

  onBackground(): void {
    hilog.info(DOMAIN, TAG, '%{public}s', 'Ability onBackground');
    AppStore.getInstance().onAppBackground();
    HostRuntime.getInstance().onAppBackground();
  }
}
