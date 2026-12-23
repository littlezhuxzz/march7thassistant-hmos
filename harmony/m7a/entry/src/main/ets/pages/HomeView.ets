import { AppSymbols, ThemePalette, Tone, createSheetMaterial } from '../model/ThemeModels';
import {
  HOME_TASKS,
  TaskId,
  TaskPage,
  isStepsIdle,
  plannedSteps,
  taskIdDetail,
  taskIdTitle
} from '../model/TaskModels';
import { ErrorFix, ErrorInfo, errorFixLabel, resolveErrorInfo } from '../model/ErrorCatalog';
import { AppStore, WebOverlayMode } from '../viewmodel/AppStore';
import { WindowManager } from '../common/WindowManager';
import {
  ActionStyle,
  BigActionButton,
  IconBadge,
  NoticeCard,
  PanelCard,
  RowDivider,
  SettingRow,
  StatusPill,
  StepResultList
} from '../components/ThemeComponents';
import { HeroBanner } from '../components/HeroBanner';
import { computeLiveLargeLayout, computeLiveSmallLayout, hdsChildOffsetTop } from '../components/WebHostLayer';

@ComponentV2
export struct HomeView {
  @Param palette: ThemePalette = ThemePalette.light();
  private store: AppStore = AppStore.getInstance();
  private winMgr: WindowManager = WindowManager.getInstance();

  private homeTaskIdle(): boolean {
    const _v = this.store.configVersion;
    return isStepsIdle(plannedSteps(this.store.homeTask, this.store.config)) && _v >= 0;
  }

  private liveLargeReservedBottom(): number {
    const raw = computeLiveLargeLayout(
      this.winMgr.widthVp,
      this.winMgr.heightVp,
      this.winMgr.topInset,
      this.winMgr.isWide,
      this.store.contentOffsetLeft
    ).reservedBottom;
    return Math.max(8, raw - hdsChildOffsetTop(this.winMgr));
  }

  private topLivePadding(): number {
    const mode = this.store.webOverlayMode;
    if (mode === WebOverlayMode.LIVE_LARGE) {
      return 6;
    }
    if (mode === WebOverlayMode.LIVE_SMALL) {
      const raw = computeLiveSmallLayout(
        this.winMgr.widthVp,
        this.winMgr.topInset,
        this.winMgr.isWide,
        this.store.contentOffsetLeft
      ).reservedTop;
      return Math.max(10, raw - hdsChildOffsetTop(this.winMgr));
    }
    return 10;
  }

  private sharesBottomRowWithTabs(): boolean {
    return this.winMgr.isWide && this.winMgr.widthVp >= 820;
  }

  private needsTabBarRightOffset(): boolean {
    return this.sharesBottomRowWithTabs() && this.winMgr.widthVp < 1340;
  }

  private bottomBarSpace(): number {
    if (this.sharesBottomRowWithTabs()) {
      return Math.max(24, this.winMgr.bottomInset + 16);
    }
    return 86 + this.winMgr.bottomInset;
  }

  private transparentBackground(): string {
    const bg = this.palette.background;
    if (bg.length === 7 && bg.charAt(0) === '#') {
      return '#00' + bg.substring(1);
    }
    return '#00000000';
  }

  private maxContentWidth(): number {
    return this.winMgr.isWide ? 960 : 680;
  }

  private currentError(): ErrorInfo | null {
    const s = this.store;
    if (s.taskBusy || s.taskState === 'succeeded' || s.taskState === 'success' || s.taskState === 'idle') {
      return null;
    }
    if (s.taskState === 'stopped' || s.taskState === 'cancelled') {
      return null;
    }
    const code = s.taskErrorCode.length > 0 ? s.taskErrorCode : s.taskResult;
    return resolveErrorInfo(code);
  }

  private handleErrorFix(fix: ErrorFix): void {
    if (fix === ErrorFix.WEB_LOGIN) {
      this.store.openWebLogin();
    } else if (fix === ErrorFix.ENABLE_COMPATIBLE_MODE) {
      this.store.config.cloudCompatibleMode = true;
      this.store.notifyConfigChanged();
      this.store.showToast('已开启兼容模式，可重新开始');
    } else if (fix === ErrorFix.SETTINGS) {
      this.store.openTab(3);
    } else if (fix === ErrorFix.LOGS) {
      this.store.openTab(2);
    }
  }

  private entryStatusText(): string {
    const s = this.store;
    if (!s.controlOnline) return '引擎启动中';
    if (s.taskBusy) return '运行中不可更换';
    if (!s.effectiveLoggedIn) return '还没登录';
    if (s.entryState === 'game_running') return '游戏中';
    if (s.entryState === 'in_queue' || s.entryState === 'game_loading') return '排队/进入中';
    return '可以开始';
  }

  private entryStatusTone(): Tone {
    const s = this.store;
    if (!s.controlOnline || s.taskBusy) return Tone.ACTIVE;
    if (!s.effectiveLoggedIn) return Tone.WARNING;
    return Tone.SUCCESS;
  }

  private walletSummary(): string {
    const s = this.store;
    if (!s.effectiveLoggedIn) {
      return '还没登录，点按打开官方云游戏页面登录';
    }
    const parts: string[] = ['已登录'];
    if (s.freeMinutes >= 0) {
      parts.push('免费 ' + s.freeMinutes.toString() + ' 分钟');
    }
    if (s.paidMinutes > 0) {
      parts.push('星云币 ' + s.paidMinutes.toString() + ' 分钟');
    }
    if (s.playCardActive) {
      parts.push('畅玩卡生效中');
    }
    return parts.join(' · ');
  }

  @Builder
  private runtimeAndAccountCard() {
    PanelCard({ palette: this.palette, cardPadding: 0 }) {
      Column({ space: 10 }) {
        Row({ space: 10 }) {
          IconBadge({ symbol: AppSymbols.WEB, tone: this.entryStatusTone(), palette: this.palette, badgeSize: 40 })
          Column({ space: 2 }) {
            Text('运行方式')
              .fontSize(12)
              .fontColor(this.palette.onSurfaceVariant)
            Text('云游戏网页版')
              .fontSize(16)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.palette.onSurface)
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)
          StatusPill({ label: this.entryStatusText(), tone: this.entryStatusTone(), palette: this.palette })
        }
        .width('100%')

        Row({ space: 8 }) {
          StatusPill({
            label: this.store.bridgeReady ? ('Bridge ' + (this.store.bridgeVersion.length > 0 ? this.store.bridgeVersion : 'OK')) : 'Bridge 初始化中',
            tone: this.store.bridgeReady ? Tone.SUCCESS : Tone.NEUTRAL,
            palette: this.palette
          })
          if (this.store.chromeMajor > 0) {
            StatusPill({
              label: 'Chromium ' + this.store.chromeMajor.toString(),
              tone: Tone.NEUTRAL,
              palette: this.palette
            })
          }
        }
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .padding({ left: 16, right: 16, top: 14, bottom: 12 })
      .hoverEffect(HoverEffect.Highlight)
      .onClick(() => {
        this.store.openWebLogin();
      })

      RowDivider({ palette: this.palette })

      SettingRow({
        title: '云·星穹铁道账号',
        summary: this.walletSummary(),
        icon: AppSymbols.ACCOUNT,
        iconTone: this.store.effectiveLoggedIn ? Tone.SUCCESS : Tone.WARNING,
        trailingText: this.store.effectiveLoggedIn ? '管理' : '去登录',
        palette: this.palette,
        rowEnabled: !this.store.taskBusy,
        onRowClick: () => {
          if (this.store.effectiveLoggedIn) {
            this.store.showAccountSheet = true;
          } else {
            this.store.openWebLogin();
          }
        },
        onTrailingClick: () => {
          if (this.store.effectiveLoggedIn) {
            this.store.showAccountSheet = true;
          } else {
            this.store.openWebLogin();
          }
        }
      })
    }
  }

  @Builder
  private homeTaskCard() {
    PanelCard({
      palette: this.palette,
      cardPadding: 16,
      onCardClick: () => {
        this.store.showHomeTaskSheet = true;
      }
    }) {
      Row({ space: 10 }) {
        IconBadge({ symbol: AppSymbols.ROUTINE, tone: Tone.ACTIVE, palette: this.palette, badgeSize: 40 })
        Column({ space: 2 }) {
          Text('首页任务')
            .fontSize(12)
            .fontColor(this.palette.onSurfaceVariant)
          Text(taskIdTitle(this.store.homeTask))
            .fontSize(16)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.palette.onSurface)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
        StatusPill({ label: '更换', tone: Tone.ACTIVE, palette: this.palette })
      }
      .width('100%')

      Text(taskIdDetail(this.store.homeTask))
        .fontSize(12.5)
        .lineHeight(18)
        .fontColor(this.palette.onSurfaceVariant)
        .margin({ top: 10 })
        .width('100%')
    }
  }

  @Builder
  private latestLogCard() {
    PanelCard({
      palette: this.palette,
      cardPadding: 0,
      onCardClick: () => {
        this.store.openTab(2);
      }
    }) {
      SettingRow({
        title: '最新日志',
        summary: this.store.latestTaskLog.length > 0 ? this.store.latestTaskLog : '暂无运行日志，开始任务后在此实时展示。',
        summaryMaxLines: 2,
        icon: AppSymbols.LOGS,
        iconTone: Tone.NEUTRAL,
        showChevron: true,
        palette: this.palette
      })
    }
  }

  @Builder
  private homeTaskSheetBuilder() {
    HomeTaskPickerSheet({ palette: this.palette })
  }

  build() {
    Column() {
      // Reserve fixed top space for LIVE_LARGE so scrolled cards never enter behind the live game card
      if (this.store.webOverlayMode === WebOverlayMode.LIVE_LARGE) {
        Blank()
          .width('100%')
          .height(this.liveLargeReservedBottom())
      }

      Stack({ alignContent: Alignment.Top }) {
        Scroll(this.store.homeScroller) {
          Column({ space: 14 }) {
            // Hero spatial stage with Chibi artwork & PhaseBar
            HeroBanner({ palette: this.palette, idle: this.homeTaskIdle() })

          // Config save error notice
          if (this.store.configSaveFailed) {
            NoticeCard({
              text: this.store.saveMessage.length > 0 ? this.store.saveMessage : '设置同步失败，请稍后重试',
              tone: Tone.ERROR,
              palette: this.palette
            })
          }

          // Error card
          if (this.currentError() !== null) {
            PanelCard({ palette: this.palette }) {
              Row({ space: 10 }) {
                IconBadge({
                  symbol: this.currentError()!.tone === Tone.WARNING ? AppSymbols.WARNING : AppSymbols.ERROR_CIRCLE,
                  tone: this.currentError()!.tone,
                  palette: this.palette
                })
                Column({ space: 2 }) {
                  Text(this.currentError()!.title)
                    .fontSize(15.5)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(this.palette.onSurface)
                  Text('错误码：' + this.currentError()!.code)
                    .fontSize(11.5)
                    .fontColor(this.palette.onSurfaceVariant)
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)
              }
              .width('100%')

              Text(this.currentError()!.advice)
                .fontSize(13)
                .lineHeight(19)
                .fontColor(this.palette.onSurfaceVariant)
                .margin({ top: 10 })
                .width('100%')

              if (this.currentError()!.fix !== ErrorFix.NONE) {
                Row() {
                  Blank()
                  Button(errorFixLabel(this.currentError()!.fix))
                    .fontSize(13.5)
                    .height(36)
                    .backgroundColor(this.palette.primaryContainer)
                    .fontColor(this.palette.onPrimaryContainer)
                    .onClick(() => {
                      const err = this.currentError();
                      if (err !== null) {
                        this.handleErrorFix(err.fix);
                      }
                    })
                }
                .width('100%')
                .margin({ top: 10 })
              }
            }
          }

          // Result card when finished or running with steps
          if (this.store.steps.length > 0) {
            PanelCard({ palette: this.palette }) {
              Row() {
                Text('本轮结果 · ' + (this.store.taskName.length > 0 ? this.store.taskName : '任务'))
                  .fontSize(15.5)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(this.palette.onSurface)
                  .layoutWeight(1)
                if (this.store.elapsedSeconds > 0) {
                  Text(this.store.elapsedSeconds.toString() + ' 秒')
                    .fontSize(12)
                    .fontColor(this.palette.onSurfaceVariant)
                }
              }
              .width('100%')
              .margin({ bottom: 8 })

              StepResultList({
                steps: this.store.steps,
                running: this.store.taskBusy,
                palette: this.palette
              })
            }
          }

          // Responsive Bento Dashboard: 2 columns on wide, stacked on compact
          if (this.winMgr.isWide) {
            Row({ space: 14 }) {
              Column() {
                this.runtimeAndAccountCard()
              }
              .layoutWeight(1)

              Column({ space: 14 }) {
                this.homeTaskCard()
                this.latestLogCard()
              }
              .layoutWeight(1)
            }
            .width('100%')
            .alignItems(VerticalAlign.Top)
          } else {
            this.homeTaskCard()
            this.runtimeAndAccountCard()
            this.latestLogCard()
          }

          if (!this.store.taskBusy) {
            NoticeCard({
              text: '网页版会消耗云·星穹铁道时长，人多时可能需要排队。运行期间请保持小助手在前台亮屏；切走或锁屏后会自动暂停，离开超过 3 分钟将自动结束并退出串流。',
              tone: Tone.NEUTRAL,
              palette: this.palette
            })
          }
        }
        .width('100%')
        .constraintSize({ maxWidth: this.maxContentWidth() })
        .padding({ left: 18, right: 18, top: this.topLivePadding(), bottom: 20 })
        .alignSelf(ItemAlign.Center)
      }
      .width('100%')
      .height('100%')
      .clipContent(ContentClipMode.SAFE_AREA)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
      .align(Alignment.Top)

        if (this.store.webOverlayMode === WebOverlayMode.LIVE_LARGE) {
          Row()
            .width('100%')
            .height(14)
            .linearGradient({
              direction: GradientDirection.Bottom,
              colors: [[this.palette.background, 0], [this.transparentBackground(), 1]]
            })
            .hitTestBehavior(HitTestMode.None)
        }
      }
      .layoutWeight(1)
      .width('100%')
      .clip(this.store.webOverlayMode === WebOverlayMode.LIVE_LARGE)

      // Pinned bottom primary action bar
      Column() {
        Column() {
          if (this.store.pauseActive) {
            Row({ space: 12 }) {
              BigActionButton({
                label: '停止任务',
                styleType: ActionStyle.STOP,
                compact: true,
                icon: AppSymbols.STOP,
                palette: this.palette,
                onAction: () => {
                  this.store.stopTask();
                }
              })
                .layoutWeight(1)

              BigActionButton({
                label: '继续任务',
                styleType: ActionStyle.START,
                compact: true,
                icon: AppSymbols.PLAY,
                palette: this.palette,
                onAction: () => {
                  this.store.resumeTask();
                }
              })
                .layoutWeight(1)
            }
            .width('100%')
          } else if (this.store.taskBusy) {
            BigActionButton({
              label: this.store.windingDown ? '正在退出云游戏' : '停止',
              styleType: ActionStyle.STOP,
              btnEnabled: !this.store.windingDown,
              loading: this.store.windingDown,
              icon: AppSymbols.STOP,
              palette: this.palette,
              onAction: () => {
                this.store.stopTask();
              }
            })
          } else if (!this.store.controlOnline || this.store.serviceState === 'starting') {
            BigActionButton({
              label: '正在启动任务引擎',
              styleType: ActionStyle.PLAIN,
              btnEnabled: false,
              loading: true,
              palette: this.palette
            })
          } else if (!this.store.effectiveLoggedIn) {
            BigActionButton({
              label: '登录云·星穹铁道',
              styleType: ActionStyle.START,
              icon: AppSymbols.ACCOUNT,
              palette: this.palette,
              onAction: () => {
                this.store.openWebLogin();
              }
            })
          } else if (this.homeTaskIdle()) {
            BigActionButton({
              label: '去打开要做的事',
              styleType: ActionStyle.PLAIN,
              icon: AppSymbols.TASKS,
              palette: this.palette,
              onAction: () => {
                this.store.openTaskPage(this.store.homeTask === TaskId.MAIN ? TaskPage.MAIN :
                  (this.store.homeTask === TaskId.DAILY ? TaskPage.DAILY :
                    (this.store.homeTask === TaskId.POWER ? TaskPage.POWER : TaskPage.ROUTINE)));
              }
            })
          } else {
            BigActionButton({
              label: '开始' + taskIdTitle(this.store.homeTask),
              styleType: ActionStyle.START,
              btnEnabled: this.store.canStart && !this.store.actionBusy,
              loading: this.store.actionBusy,
              icon: AppSymbols.PLAY,
              palette: this.palette,
              onAction: () => {
                this.store.startTask(this.store.homeTask, false);
              }
            })
          }
        }
        .width('100%')
        .constraintSize({ maxWidth: this.sharesBottomRowWithTabs() ? 600 : (this.winMgr.isWide ? 560 : 680) })
      }
      .width('100%')
      .alignItems(HorizontalAlign.Center)
      .padding({
        left: 18,
        right: this.needsTabBarRightOffset() ? 380 : 18,
        top: 8,
        bottom: this.bottomBarSpace()
      })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.palette.background)
    .bindSheet(this.store.showHomeTaskSheet, this.homeTaskSheetBuilder(), {
      detents: [SheetSize.MEDIUM],
      showClose: true,
      systemMaterial: createSheetMaterial(),
      onDisappear: () => { this.store.showHomeTaskSheet = false; }
    })
  }
}

@ComponentV2
export struct HomeTaskPickerSheet {
  @Param palette: ThemePalette = ThemePalette.light();
  private store: AppStore = AppStore.getInstance();

  build() {
    Column({ space: 12 }) {
      Row() {
        Column({ space: 2 }) {
          Text('首页任务')
            .fontSize(18)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.palette.onSurface)
          Text('首页的大按钮每次跑这一项。周常和专项在「任务」页单独开始。')
            .fontSize(12)
            .fontColor(this.palette.onSurfaceVariant)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
      }
      .width('100%')
      .padding({ left: 20, right: 64, top: 20 })

      Column({ space: 6 }) {
        ForEach(HOME_TASKS, (task: TaskId) => {
          Row({ space: 12 }) {
            Radio({ value: task, group: 'homeTask' })
              .checked(this.store.homeTask === task)
              .onChange((isChecked: boolean) => {
                if (isChecked) {
                  this.store.setHomeTask(task);
                }
              })
            Column({ space: 2 }) {
              Text(taskIdTitle(task))
                .fontSize(15.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.palette.onSurface)
              Text(taskIdDetail(task))
                .fontSize(12.5)
                .fontColor(this.palette.onSurfaceVariant)
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)
          }
          .width('100%')
          .padding({ left: 16, right: 20, top: 10, bottom: 10 })
          .borderRadius(16)
          .backgroundColor(this.store.homeTask === task ? this.palette.primaryContainer : Color.Transparent)
          .hoverEffect(HoverEffect.Highlight)
          .onClick(() => {
            this.store.setHomeTask(task);
          })
        }, (task: TaskId) => task)
      }
      .padding({ left: 12, right: 12 })

      Row() {
        Blank()
        Button('查看设置')
          .height(38)
          .backgroundColor(this.palette.surfaceHigh)
          .fontColor(this.palette.primary)
          .onClick(() => {
            this.store.showHomeTaskSheet = false;
            const target = this.store.homeTask === TaskId.MAIN ? TaskPage.MAIN :
              (this.store.homeTask === TaskId.DAILY ? TaskPage.DAILY :
                (this.store.homeTask === TaskId.POWER ? TaskPage.POWER : TaskPage.ROUTINE));
            this.store.openTaskPage(target);
          })
      }
      .width('100%')
      .padding({ left: 20, right: 20, bottom: 20 })
    }
    .width('100%')
    .backgroundColor(Color.Transparent)
  }
}
