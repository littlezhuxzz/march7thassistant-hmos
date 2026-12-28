import { AppSymbols, HeroArtAssets, ThemePalette, Tone } from '../model/ThemeModels';
import { AppStore } from '../viewmodel/AppStore';
import { WindowManager } from '../common/WindowManager';
import { StatusPill } from './ThemeComponents';

@ComponentV2
export struct HeroBanner {
  @Param palette: ThemePalette = ThemePalette.light();
  @Param idle: boolean = false;
  @Local bounceScale: number = 1;
  private store: AppStore = AppStore.getInstance();
  private winMgr: WindowManager = WindowManager.getInstance();

  private pillLabel(): string {
    const s = this.store;
    if (!s.controlOnline || s.serviceState === 'starting') return '启动中';
    if (s.pauseActive) return '已暂停';
    if (s.taskState === 'stopping') return '处理中';
    if (s.taskBusy) return '运行中';
    if (!s.effectiveLoggedIn) return '待登录';
    if (s.taskState === 'succeeded' || s.taskState === 'success') return '已完成';
    if (s.taskState === 'handoff') return '等你处理';
    if (s.taskState === 'failed' || s.taskState === 'login_required' || s.taskState === 'error') return '未完成';
    if (s.taskState === 'stopped' || s.taskState === 'cancelled') return '已停止';
    if (this.idle) return '待设置';
    return '就绪';
  }

  private pillTone(): Tone {
    const s = this.store;
    if (!s.controlOnline || s.serviceState === 'starting') return Tone.ACTIVE;
    if (s.pauseActive || !s.effectiveLoggedIn || this.idle) return Tone.WARNING;
    if (s.taskBusy) return Tone.ACTIVE;
    if (s.taskState === 'handoff') return Tone.WARNING;
    if (s.taskState === 'failed' || s.taskState === 'login_required' || s.taskState === 'error') return Tone.ERROR;
    if (s.taskState === 'stopped' || s.taskState === 'cancelled') return Tone.NEUTRAL;
    return Tone.SUCCESS;
  }

  private headlineTitle(): string {
    const s = this.store;
    if (!s.controlOnline) {
      return s.engineMessage.length > 0 ? s.engineMessage : '正在启动任务引擎';
    }
    if (s.serviceState === 'starting') return '正在准备运行环境';
    if (s.pauseActive) return '任务已暂停';
    if (s.taskState === 'stopping') return '正在退出云游戏';
    if (s.taskBusy) {
      if (s.taskState === 'queued') return '等待登录/开始';
      if (s.cloudStage === 'queue') return '正在排队';
      if (s.entryState === 'game_running' || s.steps.length > 0 || s.cloudStage === 'game') {
        return '正在执行' + (s.taskName.length > 0 ? s.taskName : '任务');
      }
      if (s.entryState === 'game_loading') return '正在进入游戏';
      return '正在执行' + (s.taskName.length > 0 ? s.taskName : '任务');
    }
    if (!s.effectiveLoggedIn) return '先登录云·星穹铁道';
    if (s.taskState === 'succeeded' || s.taskState === 'success') {
      return (s.taskName.length > 0 ? s.taskName : '任务') + '已完成';
    }
    if (s.taskState === 'handoff') return '需要你手动处理';
    if (s.taskState === 'failed' || s.taskState === 'login_required' || s.taskState === 'error') {
      return '这次没有完成';
    }
    if (s.taskState === 'stopped' || s.taskState === 'cancelled') return '已停止';
    if (this.idle) return '还需完成设置';
    return '准备就绪';
  }

  private headlineDetail(): string {
    const s = this.store;
    if (!s.controlOnline || s.serviceState === 'starting') {
      return '正在加载内嵌 Python 3.12 与 OCR 模型，通常只要几秒。';
    }
    if (s.pauseActive) {
      return '看看上方画面是否正常，再点「继续任务」。暂停超过 3 分钟会自动停止本轮。';
    }
    if (s.taskState === 'stopping') {
      return '正在释放输入并断开云游戏串流，马上就好。';
    }
    if (s.taskBusy) {
      if (s.cloudStage === 'queue') {
        return s.cloudProgress.length > 0 ? s.cloudProgress : '正在等待云游戏分配资源，请保持前台亮屏。';
      }
      if (s.taskState === 'running') {
        return '运行期间请留在小助手里、保持亮屏；切走或锁屏会暂停。';
      }
      return '正在打开云游戏并等待画面就绪，请保持前台亮屏。';
    }
    if (!s.effectiveLoggedIn) {
      return '用官服的米哈游通行证登录一次，小助手会记住登录状态，以后直接开始就行。';
    }
    if (s.taskState === 'succeeded' || s.taskState === 'success') {
      return s.taskSummary.length > 0 ? s.taskSummary : '运行详情请查看日志。';
    }
    if (s.taskState === 'handoff') {
      return s.taskMessage.length > 0 ? s.taskMessage : '按下方提示处理完，再回来开始就会接着做。';
    }
    if (s.taskState === 'failed' || s.taskState === 'login_required' || s.taskState === 'error') {
      return '请查看下方提示或日志，确认原因后再试。';
    }
    if (s.taskState === 'stopped' || s.taskState === 'cancelled') {
      return '本轮已停止，可以重新开始。';
    }
    if (this.idle) {
      return '当前首页任务没有可执行的步骤。请到「任务」页打开要做的事。';
    }
    return '开始后页面上方会显示云游戏画面，点「全屏」可横屏查看。运行期间请保持前台亮屏。';
  }

  private mascotImage(): Resource {
    const s = this.store;
    const ev = this.palette.isEvernight;
    if (s.mascotDizzy) {
      return HeroArtAssets.chibiDizzy();
    }
    if (!s.controlOnline || s.serviceState === 'starting' || s.taskBusy) {
      return HeroArtAssets.chibiTyping(ev);
    }
    if (!s.effectiveLoggedIn || this.idle) {
      return HeroArtAssets.overviewOk(ev);
    }
    if (s.taskState === 'succeeded' || s.taskState === 'success') {
      return HeroArtAssets.chibiWave(ev);
    }
    if (s.taskState === 'handoff') {
      return HeroArtAssets.overviewOk(ev);
    }
    if (s.taskState === 'failed' || s.taskState === 'login_required' || s.taskState === 'error') {
      return HeroArtAssets.chibiLost(ev);
    }
    return HeroArtAssets.chibiFull(ev);
  }

  private activePhaseIndex(): number {
    const s = this.store;
    if (s.taskState === 'stopping') return 3;
    if (s.taskState === 'running') {
      if (s.entryState === 'game_running' || s.steps.length > 0) return 2;
      return 1;
    }
    return 0;
  }

  private triggerBounce(): void {
    this.store.handleMascotTap();
    this.bounceScale = 1.09;
    setTimeout(() => {
      this.bounceScale = 0.96;
      setTimeout(() => {
        this.bounceScale = 1;
      }, 120);
    }, 100);
  }

  build() {
    Column({ space: 0 }) {
      Stack({ alignContent: Alignment.BottomEnd }) {
        // Left copy column
        Column({ space: 8 }) {
          Row({ space: 8 }) {
            StatusPill({
              label: this.pillLabel(),
              tone: this.pillTone(),
              palette: this.palette,
              containerOverride: this.palette.pillSurface
            })
            if (this.palette.isEvernight && !this.store.shortcutUsed) {
              Row({ space: 4 }) {
                SymbolGlyph(AppSymbols.PALETTE)
                  .fontSize(12)
                  .fontColor([this.palette.primary])
                Text('界面主题')
                  .fontSize(11)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.palette.primary)
              }
              .padding({ left: 8, right: 8, top: 4, bottom: 4 })
              .borderRadius(12)
              .backgroundColor(this.palette.pillSurface)
              .onClick(() => {
                this.store.useThemeShortcut();
              })
            }
          }

          Text(this.headlineTitle())
            .fontSize(this.winMgr.isWide ? 22 : 19)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.palette.onSurface)
            .width('100%')

          Text(this.headlineDetail())
            .fontSize(13)
            .lineHeight(19)
            .fontColor(this.palette.onSurfaceVariant)
            .width('100%')
        }
        .width('100%')
        .padding({ left: 18, right: this.winMgr.isWide ? 132 : 114, top: 18, bottom: 18 })
        .alignItems(HorizontalAlign.Start)

        // Right mascot illustration
        Image(this.mascotImage())
          .width(this.winMgr.isWide ? 128 : 112)
          .height(this.winMgr.isWide ? 148 : 136)
          .objectFit(ImageFit.Contain)
          .objectRepeat(ImageRepeat.NoRepeat)
          .margin({ right: 6, bottom: 0 })
          .scale({ x: this.bounceScale, y: this.bounceScale })
          .animation({ duration: 160, curve: Curve.EaseOut })
          .onClick(() => {
            this.triggerBounce();
          })

        // Easter egg dizzy hint bubble
        if (this.store.tapHintText.length > 0) {
          Text(this.store.tapHintText)
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor('#FFFFFF')
            .padding({ left: 12, right: 12, top: 6, bottom: 6 })
            .borderRadius(14)
            .backgroundColor('#CC17131A')
            .margin({ right: 16, bottom: 112 })
        }
      }
      .width('100%')
      .constraintSize({ minHeight: 160 })

      // 4-step PhaseBar when running
      if (this.store.taskBusy) {
        Row({ space: 6 }) {
          ForEach(['准备', '启动游戏', '执行任务', '收尾'], (phaseName: string, idx: number) => {
            Column({ space: 4 }) {
              Row()
                .width('100%')
                .height(4)
                .borderRadius(2)
                .backgroundColor(idx <= this.activePhaseIndex()
                  ? (this.store.pauseActive ? this.palette.warning : this.palette.primary)
                  : '#338A747D')
              Text(phaseName)
                .fontSize(11)
                .fontWeight(idx === this.activePhaseIndex() ? FontWeight.Bold : FontWeight.Regular)
                .fontColor(idx <= this.activePhaseIndex() ? this.palette.onSurface : this.palette.onSurfaceVariant)
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Center)
          }, (phaseName: string) => phaseName)
        }
        .width('100%')
        .padding({ left: 20, right: 20, bottom: 16, top: 2 })
      }
    }
    .width('100%')
    .borderRadius(24)
    .clip(true)
    .linearGradient({
      angle: 135,
      colors: [[this.palette.heroStart, 0], [this.palette.heroEnd, 1]]
    })
    .border({ width: 0.75, color: this.palette.isDark ? '#20FFFFFF' : '#4DFFFFFF' })
    .shadow(this.palette.isDark
      ? { radius: 0, color: Color.Transparent }
      : { radius: 18, color: '#10000000', offsetY: 4 })
  }
}
