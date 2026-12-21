import { SymbolGlyphModifier } from '@kit.ArkUI';
import {
  HdsNavigation,
  HdsNavigationMenuContentOptions,
  HdsNavigationMenuItemOptions,
  HdsNavigationTitleMode,
  HdsTabs,
  HdsTabsController,
  hdsMaterial
} from '@kit.UIDesignKit';
import { AppSymbols, ThemePalette, createSheetMaterial, createTitleBarStyle } from '../model/ThemeModels';
import { taskIdTitle } from '../model/TaskModels';
import { WindowManager } from '../common/WindowManager';
import { HostRuntime } from '../host/HostRuntime';
import { AppStore, NavRouteName, NavRouteParam, WebOverlayMode } from '../viewmodel/AppStore';
import { PersistentWebComponent, WebLiveCardBackdrop, WebLiveChrome, WebLoginChrome, webDimOverlayBuilder } from '../components/WebHostLayer';
import { HomeView } from './HomeView';
import { TasksView } from './TasksView';
import { LogsView } from './LogsView';
import { SettingsView } from './SettingsView';
import { TaskDetailPage } from './TaskDetailPages';
import { PowerPlanPage, TeamEditorPage, TeamRulesPage, stationsPageBuilder } from './SubDetailPages';

interface TabItemSpec {
  index: number;
  label: string;
  icon: Resource;
  activeIcon: Resource;
}

const TAB_ITEMS: TabItemSpec[] = [
  { index: 0, label: '首页', icon: AppSymbols.HOME, activeIcon: AppSymbols.HOME_FILL },
  { index: 1, label: '任务', icon: AppSymbols.TASKS, activeIcon: AppSymbols.TASKS_FILL },
  { index: 2, label: '日志', icon: AppSymbols.LOGS, activeIcon: AppSymbols.LOGS_FILL },
  { index: 3, label: '设置', icon: AppSymbols.SETTINGS, activeIcon: AppSymbols.SETTINGS_FILL }
];

@Entry
@ComponentV2
struct Index {
  private store: AppStore = AppStore.getInstance();
  private winMgr: WindowManager = WindowManager.getInstance();
  private tabsController: HdsTabsController = new HdsTabsController();

  aboutToAppear(): void {
    this.store.bindUIContext(this.getUIContext());
    this.store.tabSyncListener = (idx: number) => {
      this.tabsController.changeIndex(idx);
    };
    this.store.start();
  }

  aboutToDisappear(): void {
    this.store.tabSyncListener = null;
    this.store.stop();
  }

  onBackPress(): boolean {
    return this.store.handleBackPress();
  }

  private get palette(): ThemePalette {
    return this.store.palette;
  }

  private buildTabBarStyle(spec: TabItemSpec): BottomTabBarStyle {
    return new BottomTabBarStyle({
      normal: new SymbolGlyphModifier(spec.icon).fontSize(22).fontColor([this.palette.onSurfaceVariant]),
      selected: new SymbolGlyphModifier(spec.activeIcon).fontSize(22).fontColor([this.palette.primary])
    }, spec.label)
      .labelStyle({
        selectedColor: this.palette.primary,
        unselectedColor: this.palette.onSurfaceVariant
      });
  }

  private tabMainTitle(): string {
    if (this.store.currentTab === 0) {
      return this.palette.isEvernight ? '长夜月小助手' : '三月七小助手';
    }
    if (this.store.currentTab === 1) {
      return '任务';
    }
    if (this.store.currentTab === 2) {
      return '日志';
    }
    return '设置';
  }

  private tabSubTitle(): string {
    if (this.store.currentTab === 0) {
      return this.store.bridgeReady ? ('Bridge ' + (this.store.bridgeVersion.length > 0 ? this.store.bridgeVersion : 'OK')) : '云游戏网页版';
    }
    if (this.store.currentTab === 1) {
      return '点开看步骤、改配置或直接开始';
    }
    if (this.store.currentTab === 2) {
      return this.store.totalLogCount > 0 ? ('共 ' + this.store.totalLogCount.toString() + ' 条记录') : '实时运行记录';
    }
    return 'HarmonyOS 7 · API 26';
  }

  private tabMenuOptions(): HdsNavigationMenuContentOptions {
    const items: HdsNavigationMenuItemOptions[] = [];
    if (this.store.currentTab === 0) {
      items.push({
        content: {
          icon: AppSymbols.WEB,
          label: '官方页面',
          isEnabled: true,
          action: () => {
            this.store.openWebLogin();
          }
        }
      });
      items.push({
        content: {
          icon: AppSymbols.ACCOUNT,
          label: this.store.effectiveLoggedIn ? '账号管理' : '去登录',
          isEnabled: !this.store.taskBusy,
          action: () => {
            if (this.store.effectiveLoggedIn) {
              this.store.showAccountSheet = true;
            } else {
              this.store.openWebLogin();
            }
          }
        }
      });
    } else if (this.store.currentTab === 1) {
      items.push({
        content: {
          icon: AppSymbols.WEB,
          label: '官方页面',
          isEnabled: true,
          action: () => {
            this.store.openWebLogin();
          }
        }
      });
    } else if (this.store.currentTab === 2) {
      items.push({
        content: {
          icon: AppSymbols.REFRESH,
          label: '刷新',
          isEnabled: true,
          action: () => {
            this.store.refreshFullLogs();
            this.store.showToast('已刷新日志');
          }
        }
      });
      items.push({
        content: {
          icon: AppSymbols.COPY,
          label: '复制',
          isEnabled: this.store.logs.length > 0,
          action: () => {
            if (this.store.copyLogsListener !== null) {
              this.store.copyLogsListener();
            }
          }
        }
      });
    } else {
      items.push({
        content: {
          icon: AppSymbols.REFRESH,
          label: '检查桥接',
          isEnabled: !this.store.taskBusy,
          action: () => {
            HostRuntime.getInstance().recheckBridge();
            this.store.refreshHostDiagnostics();
            this.store.pollStatus();
            this.store.showToast('正在重新检查网页桥接…');
          }
        }
      });
    }
    return { value: items, maxCount: 2 };
  }

  @Builder
  private routeBuilder(name: string, param: Object) {
    if (name === NavRouteName.TASK_PAGE) {
      TaskDetailPage({ rawArg: (param as NavRouteParam).arg })
    } else if (name === NavRouteName.POWER_PLAN) {
      PowerPlanPage()
    } else if (name === NavRouteName.TEAM_RULES) {
      TeamRulesPage()
    } else if (name === NavRouteName.TEAM_EDITOR) {
      TeamEditorPage({ rawArg: (param as NavRouteParam).arg })
    } else if (name === NavRouteName.STATIONS) {
      stationsPageBuilder()
    }
  }

  @Builder
  private tabContent(index: number) {
    if (index === 0) {
      HomeView({ palette: this.palette })
    } else if (index === 1) {
      TasksView({ palette: this.palette })
    } else if (index === 2) {
      LogsView({ palette: this.palette })
    } else {
      SettingsView({ palette: this.palette })
    }
  }

  @Builder
  private wideFloatingTabBar() {
    HdsTabs({ barPosition: BarPosition.End, index: this.store.currentTab, controller: this.tabsController }) {
      ForEach(TAB_ITEMS, (spec: TabItemSpec) => {
        TabContent() {
          Column()
            .width('100%')
            .height('100%')
            .hitTestBehavior(HitTestMode.None)
        }
        .tabBar(this.buildTabBarStyle(spec))
      }, (spec: TabItemSpec) => spec.index.toString() + '_' + (this.palette.isEvernight ? 'e' : (this.palette.isDark ? 'd' : 'l')))
    }
    .width(348)
    .height(86)
    .vertical(false)
    .scrollable(false)
    .barOverlap(true)
    .backgroundColor(Color.Transparent)
    .barFloatingStyle({
      barWidth: { smallWidth: 320, mediumWidth: 320, largeWidth: 320 },
      barSideMargin: 14,
      barBottomMargin: 12,
      gradientMask: {
        maskColor: Color.Transparent,
        maskHeight: 1
      },
      systemMaterialEffect: {
        materialType: hdsMaterial.MaterialType.ADAPTIVE,
        materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE
      }
    })
    .margin({ right: 16, bottom: Math.max(8, this.winMgr.bottomInset) })
    .onChange((index: number) => {
      this.store.currentTab = index;
    })
  }

  @Builder
  private compactMiniBarBuilder() {
    Row({ space: 10 }) {
      if (this.store.pauseActive) {
        SymbolGlyph(AppSymbols.PAUSE).fontSize(16).fontColor([this.palette.warning])
      } else {
        LoadingProgress().width(16).height(16).color(this.palette.primary)
      }
      Text(this.store.pauseActive
        ? '任务已暂停'
        : ('运行中 · ' + (this.store.taskName.length > 0 ? this.store.taskName : taskIdTitle(this.store.homeTask))))
        .fontSize(13)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.palette.onSurface)
        .layoutWeight(1)
        .maxLines(1)
      Text(this.store.pauseActive ? '继续' : '查看')
        .fontSize(12.5)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.palette.primary)
        .onClick(() => {
          if (this.store.pauseActive) {
            this.store.resumeTask();
          } else {
            this.store.expandLiveToHome();
          }
        })
    }
    .width('100%')
    .height('100%')
    .padding({ left: 16, right: 16 })
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  private accountSheetBuilder() {
    Column({ space: 12 }) {
      Text('云·星穹铁道账号')
        .fontSize(18)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.palette.onSurface)
        .width('100%')
      Text('清除当前网页登录态后，需要重新扫码或输入验证码登录。正在运行任务时请先停止。')
        .fontSize(13)
        .lineHeight(19)
        .fontColor(this.palette.onSurfaceVariant)
        .width('100%')

      Button('更换账号（清除并重新登录）')
        .width('100%')
        .height(46)
        .borderRadius(23)
        .backgroundColor(this.palette.primary)
        .fontColor(this.palette.onPrimary)
        .onClick(() => this.store.logoutWebAccount(true))

      Button('仅退出登录')
        .width('100%')
        .height(46)
        .borderRadius(23)
        .backgroundColor(this.palette.errorContainer)
        .fontColor(this.palette.onErrorContainer)
        .onClick(() => this.store.logoutWebAccount(false))

      Button('取消')
        .width('100%')
        .height(44)
        .borderRadius(22)
        .backgroundColor(this.palette.surfaceHigh)
        .fontColor(this.palette.onSurface)
        .onClick(() => { this.store.showAccountSheet = false; })
    }
    .width('100%')
    .padding(22)
    .backgroundColor(Color.Transparent)
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      // Layer 0: Persistent ArkWeb host (never Visibility.None)
      PersistentWebComponent()

      // Layer 10: HarmonyOS 7 Spatial UI shell (floating glass bottom bar on both wide & compact screens)
      HdsNavigation(this.store.pathStack) {
        if (this.winMgr.isWide) {
          Stack({ alignContent: Alignment.BottomEnd }) {
            Stack() {
              if (this.store.currentTab === 0) {
                HomeView({ palette: this.palette })
              } else if (this.store.currentTab === 1) {
                TasksView({ palette: this.palette })
              } else if (this.store.currentTab === 2) {
                LogsView({ palette: this.palette })
              } else {
                SettingsView({ palette: this.palette })
              }
            }
            .width('100%')
            .height('100%')
            .backgroundColor(this.palette.background)

            this.wideFloatingTabBar()
          }
          .width('100%')
          .height('100%')
        } else {
          HdsTabs({ barPosition: BarPosition.End, index: this.store.currentTab, controller: this.tabsController }) {
            ForEach(TAB_ITEMS, (spec: TabItemSpec) => {
              TabContent() {
                this.tabContent(spec.index)
              }
              .tabBar(this.buildTabBarStyle(spec))
            }, (spec: TabItemSpec) => spec.index.toString() + '_' + (this.palette.isEvernight ? 'e' : (this.palette.isDark ? 'd' : 'l')))
          }
          .width('100%')
          .height('100%')
          .vertical(false)
          .scrollable(false)
          .barOverlap(true)
          .barFloatingStyle({
            barBottomMargin: Math.max(12, this.winMgr.bottomInset),
            adaptToHandedness: true,
            systemMaterialEffect: {
              materialType: hdsMaterial.MaterialType.ADAPTIVE,
              materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE
            },
            miniBar: this.store.taskBusy ? {
              miniBarBuilder: () => {
                this.compactMiniBarBuilder()
              }
            } : undefined
          })
          .onChange((index: number) => {
            this.store.currentTab = index;
          })
        }
      }
      .width('100%')
      .height('100%')
      .hideBackButton(true)
      .titleMode(HdsNavigationTitleMode.MINI)
      .mode(NavigationMode.Stack)
      .bindToScrollable([this.store.homeScroller, this.store.tasksScroller, this.store.settingsScroller])
      .titleBar({
        style: createTitleBarStyle(this.palette),
        content: {
          title: {
            mainTitle: this.tabMainTitle(),
            subTitle: this.tabSubTitle()
          },
          menu: this.tabMenuOptions()
        }
      })
      .navDestination(this.routeBuilder)
      .backgroundColor(this.palette.background)
      .zIndex(10)

      // Layer 23: Immersive glass card backdrop behind PersistentWebComponent (zIndex 24)
      if (this.store.webOverlayMode === WebOverlayMode.LIVE_LARGE ||
        this.store.webOverlayMode === WebOverlayMode.LIVE_SMALL) {
        WebLiveCardBackdrop({
          palette: this.palette,
          paused: this.store.pauseActive,
          dimmed: this.store.webDimmed
        })
      }

      // Layer 33: WebLogin header chrome (Web itself sits at zIndex 32)
      if (this.store.webOverlayMode === WebOverlayMode.LOGIN) {
        WebLoginChrome({ palette: this.palette })
      }

      // Layer 40: Fullscreen black backdrop strictly BELOW PersistentWebComponent (zIndex 42)
      if (this.store.webOverlayMode === WebOverlayMode.LIVE_FULL) {
        Column()
          .width('100%')
          .height('100%')
          .backgroundColor('#000000')
          .zIndex(40)
      }

      // Layer 26 / 45: WebLive overlay chrome
      if (this.store.webOverlayMode === WebOverlayMode.LIVE_LARGE ||
        this.store.webOverlayMode === WebOverlayMode.LIVE_SMALL ||
        this.store.webOverlayMode === WebOverlayMode.LIVE_FULL) {
        WebLiveChrome({ palette: this.palette })
      }

      // Layer 60: Dimmed power-saving screen overlay
      if (this.store.webDimmed) {
        webDimOverlayBuilder()
      }

      // Fallback toast pill when UIContext isn't bound yet
      if (this.store.toastText.length > 0) {
        Column() {
          Blank()
          Text(this.store.toastText)
            .fontSize(13.5)
            .fontColor(this.palette.inverseOnSurface)
            .padding({ left: 18, right: 18, top: 10, bottom: 10 })
            .borderRadius(22)
            .backgroundColor(this.palette.inverseSurface)
            .shadow({ radius: 12, color: '#33000000', offsetY: 4 })
            .margin({ bottom: 96 + this.winMgr.bottomInset })
        }
        .width('100%')
        .height('100%')
        .hitTestBehavior(HitTestMode.None)
        .alignItems(HorizontalAlign.Center)
        .zIndex(80)
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.palette.background)
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
    .bindSheet(this.store.showAccountSheet, this.accountSheetBuilder(), {
      detents: [SheetSize.FIT_CONTENT],
      showClose: false,
      systemMaterial: createSheetMaterial(),
      onDisappear: () => { this.store.showAccountSheet = false; }
    })
  }
}
