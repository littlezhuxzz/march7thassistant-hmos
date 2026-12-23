import { common, ConfigurationConstant } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { deviceInfo } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { ThemeMode } from '../model/ThemeModels';

const DOMAIN = 0x0000;
const TAG = 'M7AWindow';

@ObservedV2
export class WindowManager {
  private static shared: WindowManager | null = null;
  private mainWindow: window.Window | null = null;
  private appContext: common.UIAbilityContext | null = null;
  private listenersBound: boolean = false;
  private isPhone: boolean = deviceInfo.deviceType === 'phone';
  private landscapeLocked: boolean = false;

  @Trace topInset: number = 0;
  @Trace bottomInset: number = 0;
  @Trace widthVp: number = 800;
  @Trace heightVp: number = 600;
  @Trace isWide: boolean = true;
  @Trace systemDark: boolean = false;
  @Trace isDimmed: boolean = false;
  @Trace isFullscreen: boolean = false;

  static getInstance(): WindowManager {
    if (WindowManager.shared === null) {
      WindowManager.shared = new WindowManager();
    }
    return WindowManager.shared;
  }

  init(context: common.UIAbilityContext, win: window.Window): void {
    this.appContext = context;
    this.mainWindow = win;
    const cm = context.config.colorMode;
    this.systemDark = cm === ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
    this.refreshMetrics();
    this.bindListeners();
  }

  private bindListeners(): void {
    if (this.listenersBound || this.mainWindow === null) {
      return;
    }
    this.listenersBound = true;
    try {
      this.mainWindow.on('avoidAreaChange', () => {
        this.refreshAvoidAreas();
      });
      this.mainWindow.on('windowSizeChange', (size: window.Size) => {
        this.updateSizeFromPx(size.width, size.height);
      });
    } catch (err) {
      hilog.warn(DOMAIN, TAG, 'bindListeners failed: %{public}s', String(err));
    }
  }

  refreshMetrics(): void {
    if (this.mainWindow === null) {
      return;
    }
    try {
      const props = this.mainWindow.getWindowProperties();
      const rect = props.windowRect;
      this.updateSizeFromPx(rect.width, rect.height);
    } catch (err) {
      hilog.warn(DOMAIN, TAG, 'getWindowProperties failed: %{public}s', String(err));
    }
    this.refreshAvoidAreas();
  }

  private updateSizeFromPx(widthPx: number, heightPx: number): void {
    if (this.mainWindow === null || widthPx <= 0 || heightPx <= 0) {
      return;
    }
    try {
      const uiCtx = this.mainWindow.getUIContext();
      const w = uiCtx.px2vp(widthPx);
      const h = uiCtx.px2vp(heightPx);
      this.widthVp = w;
      this.heightVp = h;
      this.isWide = w >= 600;
    } catch (err) {
      hilog.warn(DOMAIN, TAG, 'px2vp size failed: %{public}s', String(err));
    }
  }

  private refreshAvoidAreas(): void {
    if (this.mainWindow === null) {
      return;
    }
    try {
      const uiCtx = this.mainWindow.getUIContext();
      const sysArea = this.mainWindow.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM);
      const navArea = this.mainWindow.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR);
      const top = uiCtx.px2vp(sysArea.topRect.height);
      const bottom = Math.max(uiCtx.px2vp(sysArea.bottomRect.height), uiCtx.px2vp(navArea.bottomRect.height));
      this.topInset = top > 0 ? top : 0;
      this.bottomInset = bottom > 0 ? bottom : 0;
    } catch (err) {
      hilog.warn(DOMAIN, TAG, 'refreshAvoidAreas failed: %{public}s', String(err));
    }
  }

  updateSystemColorMode(colorMode: ConfigurationConstant.ColorMode | undefined): void {
    if (colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK) {
      this.systemDark = true;
    } else if (colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT) {
      this.systemDark = false;
    }
  }

  applyThemeColorMode(mode: ThemeMode): void {
    if (this.appContext === null) {
      return;
    }
    try {
      let target = ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET;
      if (mode === ThemeMode.LIGHT) {
        target = ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT;
      } else if (mode === ThemeMode.DARK || mode === ThemeMode.EVERNIGHT) {
        target = ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
      }
      this.appContext.getApplicationContext().setColorMode(target);
    } catch (err) {
      hilog.warn(DOMAIN, TAG, 'applyThemeColorMode failed: %{public}s', String(err));
    }
  }

  setDimmed(dimmed: boolean): void {
    this.isDimmed = dimmed;
    if (this.mainWindow === null) {
      return;
    }
    try {
      const value = dimmed ? 0.01 : -1;
      this.mainWindow.setWindowBrightness(value).catch((err: Error) => {
        hilog.warn(DOMAIN, TAG, 'setWindowBrightness failed: %{public}s', err.message);
      });
    } catch (err) {
      hilog.warn(DOMAIN, TAG, 'setWindowBrightness throw: %{public}s', String(err));
    }
  }

  setKeepScreenOn(on: boolean): void {
    if (this.mainWindow === null) {
      return;
    }
    this.mainWindow.setWindowKeepScreenOn(on).catch((err: Error) => {
      hilog.warn(DOMAIN, TAG, 'setWindowKeepScreenOn failed: %{public}s', err.message);
    });
  }

  setFullscreenLandscape(full: boolean): void {
    this.isFullscreen = full;
    if (this.mainWindow === null) {
      return;
    }
    try {
      if (full) {
        this.mainWindow.setWindowSystemBarEnable([]).catch((err: Error) => {
          hilog.warn(DOMAIN, TAG, 'hide system bars failed: %{public}s', err.message);
        });
        if (this.isPhone) {
          this.landscapeLocked = true;
          this.mainWindow.setPreferredOrientation(window.Orientation.AUTO_ROTATION_LANDSCAPE).catch((err: Error) => {
            hilog.warn(DOMAIN, TAG, 'setPreferredOrientation landscape failed: %{public}s', err.message);
          });
        }
      } else {
        this.mainWindow.setWindowSystemBarEnable(['status', 'navigation']).catch((err: Error) => {
          hilog.warn(DOMAIN, TAG, 'show system bars failed: %{public}s', err.message);
        });
        if (this.isPhone && this.landscapeLocked) {
          this.landscapeLocked = false;
          this.mainWindow.setPreferredOrientation(window.Orientation.UNSPECIFIED).catch((err: Error) => {
            hilog.warn(DOMAIN, TAG, 'setPreferredOrientation restore failed: %{public}s', err.message);
          });
        }
      }
    } catch (err) {
      hilog.warn(DOMAIN, TAG, 'setFullscreenLandscape failed: %{public}s', String(err));
    }
  }

  setLandscapeForLogin(active: boolean): void {
    if (!this.isPhone || this.mainWindow === null) {
      return;
    }
    try {
      const target = active
        ? window.Orientation.AUTO_ROTATION_LANDSCAPE
        : (this.landscapeLocked ? window.Orientation.AUTO_ROTATION_LANDSCAPE : window.Orientation.UNSPECIFIED);
      this.mainWindow.setPreferredOrientation(target).catch((err: Error) => {
        hilog.warn(DOMAIN, TAG, 'setLandscapeForLogin failed: %{public}s', err.message);
      });
    } catch (err) {
      hilog.warn(DOMAIN, TAG, 'setLandscapeForLogin throw: %{public}s', String(err));
    }
  }
}
