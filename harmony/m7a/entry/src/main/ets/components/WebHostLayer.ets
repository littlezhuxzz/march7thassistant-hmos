import { webview } from '@kit.ArkWeb';
import { BusinessError } from '@kit.BasicServicesKit';
import { hdsEffect } from '@kit.UIDesignKit';
import { HostConfig } from '../host/HostConfig';
import { HostRuntime } from '../host/HostRuntime';
import { WindowManager } from '../common/WindowManager';
import { m7aErrorMessage } from '../common/ControlClient';
import { AppSymbols, ThemePalette } from '../model/ThemeModels';
import { AppStore, WebOverlayMode } from '../viewmodel/AppStore';

export const LIVE_CONTENT_SIDE_PAD: number = 18;
export const HDS_TITLE_BAR_H: number = 56;

export function hdsChildOffsetTop(winMgr: WindowManager): number {
  return winMgr.topInset + HDS_TITLE_BAR_H;
}

export interface LiveLargeLayout {
  cardX: number;
  cardY: number;
  cardW: number;
  cardH: number;
  cardRadius: number;
  cardPad: number;
  stageX: number;
  stageY: number;
  stageW: number;
  stageH: number;
  webX: number;
  webY: number;
  webW: number;
  webH: number;
  barH: number;
  reservedBottom: number;
}

export interface LiveSmallLayout {
  cardX: number;
  cardY: number;
  cardW: number;
  cardH: number;
  cardRadius: number;
  cardPad: number;
  webX: number;
  webY: number;
  webW: number;
  webH: number;
  reservedTop: number;
}

export const WEB_MIN_DESKTOP_W: number = 1280;

export interface WebRenderTransform {
  layoutW: number;
  layoutH: number;
  posX: number;
  posY: number;
  scale: number;
  radius: number;
}

export function computeFull16x9Slot(winW: number, winH: number): [number, number, number, number] {
  const safeW = Math.max(winW, 320);
  const safeH = Math.max(winH, 240);
  const slotW = Math.min(safeW, safeH * 16 / 9);
  const slotH = slotW * 9 / 16;
  const slotX = (safeW - slotW) / 2;
  const slotY = (safeH - slotH) / 2;
  return [slotX, slotY, slotW, slotH];
}

export function computeScaledWebTransform(
  slotX: number,
  slotY: number,
  slotW: number,
  slotH: number,
  slotRadius: number
): WebRenderTransform {
  const safeSlotW = Math.max(1, slotW);
  const safeSlotH = Math.max(1, slotH);
  const layoutW = Math.max(WEB_MIN_DESKTOP_W, safeSlotW);
  const layoutH = layoutW * 9 / 16;
  const scale = Math.min(safeSlotW / layoutW, safeSlotH / layoutH);
  const radius = slotRadius > 0 && scale > 0 ? slotRadius / scale : 0;
  return {
    layoutW,
    layoutH,
    posX: slotX,
    posY: slotY,
    scale,
    radius
  };
}

export function computeLiveLargeLayout(
  winW: number,
  winH: number,
  topInset: number,
  isWide: boolean,
  railOffset: number
): LiveLargeLayout {
  const safeW = Math.max(winW, 320);
  const safeH = Math.max(winH, 480);
  const availW = Math.max(240, safeW - railOffset);
  const maxCol = isWide ? 960 : 680;
  const cardW = Math.max(240, Math.min(availW, maxCol) - LIVE_CONTENT_SIDE_PAD * 2);
  const cardX = railOffset + (availW - cardW) / 2;
  const cardY = topInset + 58;
  const cardPad = 10;
  const barH = 44;
  const stageW = Math.max(200, cardW - cardPad * 2);
  const maxVideoH = Math.max(160, Math.min(safeH * 0.39, 360));
  const webW = Math.max(200, Math.min(stageW, maxVideoH * 16 / 9));
  const webH = webW * 9 / 16;
  const stageX = cardX + cardPad;
  const stageY = cardY + cardPad;
  const webX = stageX + (stageW - webW) / 2;
  const webY = stageY;
  const cardH = cardPad + webH + 6 + barH + 6;
  return {
    cardX,
    cardY,
    cardW,
    cardH,
    cardRadius: 22,
    cardPad,
    stageX,
    stageY,
    stageW,
    stageH: webH,
    webX,
    webY,
    webW,
    webH,
    barH,
    reservedBottom: cardY + cardH + 8
  };
}

export function computeLiveSmallLayout(
  winW: number,
  topInset: number,
  isWide: boolean,
  railOffset: number
): LiveSmallLayout {
  const safeW = Math.max(winW, 320);
  const availW = Math.max(240, safeW - railOffset);
  const maxCol = isWide ? 960 : 680;
  const cardW = Math.max(240, Math.min(availW, maxCol) - LIVE_CONTENT_SIDE_PAD * 2);
  const cardX = railOffset + (availW - cardW) / 2;
  const cardY = topInset + 62;
  const cardPad = 8;
  const webW = 112;
  const webH = 63;
  const cardH = webH + cardPad * 2;
  return {
    cardX,
    cardY,
    cardW,
    cardH,
    cardRadius: 20,
    cardPad,
    webX: cardX + cardPad,
    webY: cardY + cardPad,
    webW,
    webH,
    reservedTop: cardY + cardH + 12
  };
}

function flowColorsFor(palette: ThemePalette, paused: boolean): [string, string] {
  if (paused) {
    return ['#E6F5C45E', '#B3E89C46'];
  }
  if (palette.isEvernight) {
    return ['#E6E86B74', '#CCC8B8F2'];
  }
  if (palette.isDark) {
    return ['#D9FF8EB8', '#CC9CC0FF'];
  }
  return ['#CCD83878', '#B82E6BC2'];
}

function cardGlassTint(palette: ThemePalette): string {
  if (palette.isEvernight) {
    return '#D6171522';
  }
  if (palette.isDark) {
    return '#D61C1C22';
  }
  return '#DEFFFFFF';
}

function cardGlowShadow(palette: ThemePalette, paused: boolean): string {
  if (paused) {
    return '#33F5C45E';
  }
  if (palette.isEvernight) {
    return '#40E86B74';
  }
  if (palette.isDark) {
    return '#33FF8EB8';
  }
  return '#26D83878';
}

function liveStatusText(store: AppStore): string {
  if (store.pauseActive) return '已暂停';
  if (store.taskState === 'stopping') return '正在退出云游戏';
  if (store.cloudStage === 'queue') return '正在排队';
  if (store.taskState === 'queued') return '等待开始';
  if (store.taskState === 'starting') return '正在准备';
  if (store.entryState === 'game_running' || store.steps.length > 0 || store.cloudStage === 'game') {
    return '正在执行' + (store.taskName.length > 0 ? store.taskName : '任务');
  }
  if (store.entryState === 'game_loading') return '正在进入游戏';
  return '正在执行' + (store.taskName.length > 0 ? store.taskName : '任务');
}

function liveCompactStatusText(store: AppStore): string {
  if (store.pauseActive) return '已暂停';
  if (store.taskState === 'stopping') return '退出云游戏';
  if (store.cloudStage === 'queue') return '正在排队';
  if (store.taskState === 'queued') return '等待开始';
  if (store.taskState === 'starting') return '正在准备';
  if (store.entryState === 'game_running' || store.steps.length > 0 || store.cloudStage === 'game') {
    return store.taskName.length > 0 ? store.taskName : '执行任务';
  }
  if (store.entryState === 'game_loading') return '正在进入游戏';
  return store.taskName.length > 0 ? store.taskName : '执行任务';
}

function loginHeaderHeight(winMgr: WindowManager): number {
  const compactLandscape = winMgr.heightVp < 500;
  return winMgr.topInset + (compactLandscape ? 52 : 90);
}

function liveSubStatusText(store: AppStore): string {
  if (store.pauseActive) return '切走或锁屏已暂停，点按「继续」恢复';
  if (store.cloudStage === 'queue' && store.cloudProgress.length > 0) return store.cloudProgress;
  if (store.latestTaskLog.length > 0) return store.latestTaskLog;
  return '点击缩略图展开实时画面';
}

/**
 * Persistent single ArkWeb layer mounted once at the root Stack of Index.ets.
 * Never uses Visibility.None so WebRTC/JS timers/WebMessagePort stay alive.
 */
@ComponentV2
export struct PersistentWebComponent {
  private controller: webview.WebviewController = new webview.WebviewController();
  private listenerScript: string = '';
  private bridgeScript: string = '';
  private store: AppStore = AppStore.getInstance();
  private winMgr: WindowManager = WindowManager.getInstance();

  aboutToAppear(): void {
    const runtime = HostRuntime.getInstance();
    this.listenerScript = runtime.getListenerScript();
    this.bridgeScript = runtime.getBridgeScript();
  }

  private handleControllerAttached(): void {
    const runtime = HostRuntime.getInstance();
    try {
      const defaultUa = this.controller.getUserAgent();
      const matched = defaultUa.match(/Chrome\/(\d+)/);
      let major = 132;
      if (matched !== null) {
        const parsed = Number(matched[1]);
        if (!Number.isNaN(parsed)) {
          major = parsed;
        }
      }
      const desktopUa = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/' +
        major.toString() + '.0.0.0 Safari/537.36';
      this.controller.setCustomUserAgent(desktopUa);
      runtime.setUserAgent(desktopUa);
    } catch (err) {
      console.error('M7A setCustomUserAgent failed ' + m7aErrorMessage(err as BusinessError));
    }
    runtime.attach(this.controller);
  }

  private loginTopHeight(): number {
    return loginHeaderHeight(this.winMgr);
  }

  private largeLayout(): LiveLargeLayout {
    return computeLiveLargeLayout(
      this.winMgr.widthVp,
      this.winMgr.heightVp,
      this.winMgr.topInset,
      this.winMgr.isWide,
      this.store.contentOffsetLeft
    );
  }

  private smallLayout(): LiveSmallLayout {
    return computeLiveSmallLayout(
      this.winMgr.widthVp,
      this.winMgr.topInset,
      this.winMgr.isWide,
      this.store.contentOffsetLeft
    );
  }

  private webTransform(): WebRenderTransform {
    const mode = this.store.webOverlayMode;
    const safeW = Math.max(this.winMgr.widthVp, 320);
    const safeH = Math.max(this.winMgr.heightVp, 480);
    if (mode === WebOverlayMode.LOGIN) {
      return {
        layoutW: safeW,
        layoutH: Math.max(240, safeH - this.loginTopHeight()),
        posX: 0,
        posY: this.loginTopHeight(),
        scale: 1,
        radius: 0
      };
    }
    if (mode === WebOverlayMode.LIVE_LARGE) {
      const l = this.largeLayout();
      return computeScaledWebTransform(l.webX, l.webY, l.webW, l.webH, 14);
    }
    if (mode === WebOverlayMode.LIVE_SMALL) {
      const s = this.smallLayout();
      return computeScaledWebTransform(s.webX, s.webY, s.webW, s.webH, 12);
    }
    if (mode === WebOverlayMode.LIVE_FULL) {
      const fullH = Math.max(this.winMgr.heightVp, 240);
      const slot = computeFull16x9Slot(safeW, fullH);
      return computeScaledWebTransform(slot[0], slot[1], slot[2], slot[3], 0);
    }
    // HIDDEN: keep a stable desktop 16:9 layout viewport so page load & probes never see a tiny box.
    const layoutW = Math.max(WEB_MIN_DESKTOP_W, safeW);
    return {
      layoutW: layoutW,
      layoutH: layoutW * 9 / 16,
      posX: 0,
      posY: 0,
      scale: 1,
      radius: 0
    };
  }

  private webZIndex(): number {
    const mode = this.store.webOverlayMode;
    if (mode === WebOverlayMode.HIDDEN) {
      return 0;
    }
    if (mode === WebOverlayMode.LOGIN) {
      return 32;
    }
    if (mode === WebOverlayMode.LIVE_FULL) {
      return 42;
    }
    return 24;
  }

  build() {
    Web({ src: HostConfig.TARGET_URL, controller: this.controller })
      .width(this.webTransform().layoutW)
      .height(this.webTransform().layoutH)
      .position({ x: this.webTransform().posX, y: this.webTransform().posY })
      .borderRadius(this.webTransform().radius)
      .clip(this.webTransform().radius > 0)
      .scale({
        x: this.webTransform().scale,
        y: this.webTransform().scale,
        centerX: 0,
        centerY: 0
      })
      .backgroundColor(this.store.palette.background)
      .zIndex(this.webZIndex())
      .hitTestBehavior(this.store.webOverlayMode === WebOverlayMode.LOGIN ? HitTestMode.Default : HitTestMode.None)
      .javaScriptAccess(true)
      .domStorageAccess(true)
      .databaseAccess(true)
      .onlineImageAccess(true)
      .zoomAccess(this.store.webOverlayMode === WebOverlayMode.LOGIN)
      .overviewModeAccess(this.store.webOverlayMode === WebOverlayMode.LOGIN)
      .mediaPlayGestureAccess(false)
      .runJavaScriptOnDocumentStart([
        { script: this.listenerScript, scriptRules: [HostConfig.SCRIPT_RULE] },
        { script: this.bridgeScript, scriptRules: [HostConfig.SCRIPT_RULE] }
      ])
      .onControllerAttached(() => {
        this.handleControllerAttached();
      })
      .onPageBegin((event) => {
        HostRuntime.getInstance().onPageBegin(event.url);
      })
      .onPageEnd((event) => {
        HostRuntime.getInstance().onPageEnd(event.url);
      })
      .onTitleReceive((event) => {
        HostRuntime.getInstance().onTitle(event.title);
      })
      .onErrorReceive((event) => {
        if (event.request.isMainFrame()) {
          HostRuntime.getInstance().onMainFrameError(event.error.getErrorCode(), event.error.getErrorInfo());
        }
      })
      .onRenderExited((event) => {
        HostRuntime.getInstance().onRenderExited(String(event.renderExitReason));
      })
      .onRenderProcessNotResponding(() => {
        HostRuntime.getInstance().onRenderNotResponding();
      })
      .onRenderProcessResponding(() => {
        HostRuntime.getInstance().onRenderResponding();
      })
  }
}

@ComponentV2
export struct WebLoginChrome {
  @Param palette: ThemePalette = ThemePalette.light();
  private store: AppStore = AppStore.getInstance();
  private winMgr: WindowManager = WindowManager.getInstance();

  build() {
    Column() {
      Column() {
        Row({ space: 8 }) {
          Button() {
            SymbolGlyph(AppSymbols.CHEVRON_LEFT)
              .fontSize(20)
              .fontColor([this.palette.onSurface])
          }
          .type(ButtonType.Circle)
          .width(40)
          .height(40)
          .backgroundColor(this.palette.surfaceHigh)
          .onClick(() => {
            this.store.closeWebLogin();
          })

          Text('登录云·星穹铁道')
            .fontSize(19)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.palette.onSurface)
            .layoutWeight(1)

          Button() {
            SymbolGlyph(AppSymbols.REFRESH)
              .fontSize(18)
              .fontColor([this.palette.onSurface])
          }
          .type(ButtonType.Circle)
          .width(40)
          .height(40)
          .backgroundColor(this.palette.surfaceHigh)
          .onClick(() => {
            this.store.refreshOfficialPage();
          })
        }
        .width('100%')
        .height(52)
        .padding({ left: 12, right: 12 })

        if (this.winMgr.heightVp >= 500) {
          Text(this.store.loggedIn
            ? '已检测到登录成功，随时可点左上角返回继续自动化任务。'
            : '请在下方官方页面登录官服米哈游通行证，登录成功后自动返回。')
            .fontSize(12)
            .fontColor(this.store.loggedIn ? this.palette.success : this.palette.onSurfaceVariant)
            .width('100%')
            .padding({ left: 16, right: 16, bottom: 10 })
            .maxLines(2)
        }
      }
      .width('100%')
      .height(loginHeaderHeight(this.winMgr))
      .padding({ top: this.winMgr.topInset })
      .justifyContent(FlexAlign.End)
      .backgroundColor(this.palette.background)
      .border({ width: { bottom: 0.5 }, color: this.palette.divider })

      if (this.store.webNavError.length > 0) {
        Column({ space: 12 }) {
          SymbolGlyph(AppSymbols.WARNING)
            .fontSize(38)
            .fontColor([this.palette.warning])
          Text('官方云游戏页面加载失败')
            .fontSize(17)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.palette.onSurface)
          Text(this.store.webNavError)
            .fontSize(12.5)
            .fontColor(this.palette.onSurfaceVariant)
            .textAlign(TextAlign.Center)
          Text('请检查设备网络、DNS 或代理设置后重试。')
            .fontSize(13)
            .fontColor(this.palette.onSurfaceVariant)
            .textAlign(TextAlign.Center)
          Button('重新加载')
            .height(42)
            .padding({ left: 24, right: 24 })
            .borderRadius(21)
            .backgroundColor(this.palette.primary)
            .fontColor(this.palette.onPrimary)
            .margin({ top: 4 })
            .onClick(() => {
              this.store.refreshOfficialPage();
            })
        }
        .width('100%')
        .layoutWeight(1)
        .padding(28)
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
        .backgroundColor(this.palette.background)
      } else {
        Blank()
      }
    }
    .width('100%')
    .height('100%')
    .hitTestBehavior(HitTestMode.Transparent)
    .zIndex(33)
  }
}

/**
 * Immersive spatial-glass backdrop rendered at zIndex 23 (behind PersistentWebComponent at 24).
 * Uses frosted background blur behind the card (never over moving video pixels) and a subtle
 * HarmonyOS hdsEffect dual-edge flow light ring around the card perimeter.
 */
@ComponentV2
export struct WebLiveCardBackdrop {
  @Param palette: ThemePalette = ThemePalette.light();
  @Param paused: boolean = false;
  @Param dimmed: boolean = false;
  private store: AppStore = AppStore.getInstance();
  private winMgr: WindowManager = WindowManager.getInstance();
  private shaderController: hdsEffect.ShaderEffectController = new hdsEffect.ShaderEffectController();

  @Monitor('palette', 'paused', 'dimmed')
  private onVisualPropsChanged(): void {
    this.syncShaderState();
  }

  private syncShaderState(): void {
    const colors = flowColorsFor(this.palette, this.paused);
    try {
      this.shaderController.setEffectParams({
        firstEdgeFlowLight: {
          startPos: 0,
          endPos: 0.42,
          color: colors[0]
        },
        secondEdgeFlowLight: {
          startPos: 0.5,
          endPos: 0.92,
          color: colors[1]
        }
      });
      if (this.paused || this.dimmed) {
        this.shaderController.pause();
      } else {
        this.shaderController.resume();
      }
    } catch (err) {
      // ignore if effect controller isn't attached yet
    }
  }

  private largeLayout(): LiveLargeLayout {
    return computeLiveLargeLayout(
      this.winMgr.widthVp,
      this.winMgr.heightVp,
      this.winMgr.topInset,
      this.winMgr.isWide,
      this.store.contentOffsetLeft
    );
  }

  private smallLayout(): LiveSmallLayout {
    return computeLiveSmallLayout(
      this.winMgr.widthVp,
      this.winMgr.topInset,
      this.winMgr.isWide,
      this.store.contentOffsetLeft
    );
  }

  private buildFlowEffect(): VisualEffect {
    const colors = flowColorsFor(this.palette, this.paused);
    return new hdsEffect.HdsEffectBuilder()
      .shaderEffect({
        effectType: hdsEffect.EffectType.DUAL_EDGE_FLOW_LIGHT,
        animation: {
          duration: 6500,
          iterations: -1,
          curve: Curve.Linear,
          autoPlay: !this.paused && !this.dimmed,
          expectedFrameRateRange: {
            expected: hdsEffect.FrameRateType.FRAME_RATE_15,
            min: hdsEffect.FrameRateType.FRAME_RATE_15,
            max: hdsEffect.FrameRateType.FRAME_RATE_30
          }
        },
        controller: this.shaderController,
        params: {
          firstEdgeFlowLight: {
            startPos: 0,
            endPos: 0.42,
            color: colors[0]
          },
          secondEdgeFlowLight: {
            startPos: 0.5,
            endPos: 0.92,
            color: colors[1]
          }
        }
      })
      .buildEffect();
  }

  build() {
    if (this.store.webOverlayMode === WebOverlayMode.LIVE_LARGE) {
      Stack({ alignContent: Alignment.TopStart }) {
        // Outer ambient flow-light ring clipped cleanly to card radius
        Column()
          .width('100%')
          .height('100%')
          .borderRadius(this.largeLayout().cardRadius)
          .clip(true)
          .visualEffect(this.buildFlowEffect())
          .onAppear(() => {
            this.syncShaderState();
          })

        // Frosted inner glass body inset 2vp so dual-edge flow light frames the rim cleanly
        Column() {
          Column()
            .width('100%')
            .height('100%')
            .borderRadius(this.largeLayout().cardRadius - 2)
            .backgroundColor(cardGlassTint(this.palette))
            .backgroundBlurStyle(BlurStyle.COMPONENT_THICK, {
              colorMode: this.palette.isDark ? ThemeColorMode.DARK : ThemeColorMode.LIGHT,
              adaptiveColor: AdaptiveColor.DEFAULT
            })
        }
        .width('100%')
        .height('100%')
        .padding(2)

        // Recessed dark rounded cinema stage behind the centered 16:9 Web viewport
        Stack()
          .width(this.largeLayout().stageW)
          .height(this.largeLayout().stageH)
          .position({ x: this.largeLayout().cardPad, y: this.largeLayout().cardPad })
          .borderRadius(14)
          .clip(true)
          .linearGradient({
            direction: GradientDirection.Right,
            colors: this.palette.isEvernight
              ? [['#16111F', 0], ['#08070C', 0.18], ['#08070C', 0.82], ['#1B1120', 1]]
              : (this.palette.isDark
                ? [['#17151D', 0], ['#07070A', 0.18], ['#07070A', 0.82], ['#141822', 1]]
                : [['#1E1A24', 0], ['#0B0B10', 0.18], ['#0B0B10', 0.82], ['#161B26', 1]])
          })
          .border({ width: 0.75, color: this.palette.isDark ? '#24FFFFFF' : '#1F000000' })
      }
      .width(this.largeLayout().cardW)
      .height(this.largeLayout().cardH)
      .position({ x: this.largeLayout().cardX, y: this.largeLayout().cardY })
      .borderRadius(this.largeLayout().cardRadius)
      .border({ width: 0.5, color: this.paused ? '#59F5C45E' : (this.palette.isDark ? '#1FFFFFFF' : '#14000000') })
      .shadow({
        radius: 28,
        color: cardGlowShadow(this.palette, this.paused),
        offsetY: 8
      })
      .hitTestBehavior(HitTestMode.Block)
      .zIndex(23)
    } else if (this.store.webOverlayMode === WebOverlayMode.LIVE_SMALL) {
      Stack() {
        Column()
          .width('100%')
          .height('100%')
          .borderRadius(this.smallLayout().cardRadius)
          .clip(true)
          .visualEffect(this.buildFlowEffect())
          .onAppear(() => {
            this.syncShaderState();
          })

        Column() {
          Column()
            .width('100%')
            .height('100%')
            .borderRadius(this.smallLayout().cardRadius - 2)
            .backgroundColor(cardGlassTint(this.palette))
            .backgroundBlurStyle(BlurStyle.COMPONENT_THICK, {
              colorMode: this.palette.isDark ? ThemeColorMode.DARK : ThemeColorMode.LIGHT,
              adaptiveColor: AdaptiveColor.DEFAULT
            })
        }
        .width('100%')
        .height('100%')
        .padding(2)

        // Subtle dark placeholder bed behind the 112x63 thumbnail
        Stack()
          .width(this.smallLayout().webW)
          .height(this.smallLayout().webH)
          .position({ x: this.smallLayout().cardPad, y: this.smallLayout().cardPad })
          .borderRadius(12)
          .backgroundColor('#0B0A10')
          .border({ width: 0.75, color: this.palette.isDark ? '#26FFFFFF' : '#1F000000' })
      }
      .width(this.smallLayout().cardW)
      .height(this.smallLayout().cardH)
      .position({ x: this.smallLayout().cardX, y: this.smallLayout().cardY })
      .borderRadius(this.smallLayout().cardRadius)
      .border({ width: 0.5, color: this.paused ? '#59F5C45E' : (this.palette.isDark ? '#1FFFFFFF' : '#14000000') })
      .shadow({
        radius: 22,
        color: cardGlowShadow(this.palette, this.paused),
        offsetY: 6
      })
      .hitTestBehavior(HitTestMode.Block)
      .zIndex(23)
    }
  }
}

@ComponentV2
export struct WebLiveChrome {
  @Param palette: ThemePalette = ThemePalette.light();
  @Local touchHintVisible: boolean = false;
  private store: AppStore = AppStore.getInstance();
  private winMgr: WindowManager = WindowManager.getInstance();
  private touchHintTimer: number = -1;

  aboutToDisappear(): void {
    if (this.touchHintTimer >= 0) {
      clearTimeout(this.touchHintTimer);
      this.touchHintTimer = -1;
    }
  }

  private triggerTouchHint(): void {
    this.touchHintVisible = true;
    if (this.touchHintTimer >= 0) {
      clearTimeout(this.touchHintTimer);
    }
    this.touchHintTimer = setTimeout(() => {
      this.touchHintVisible = false;
      this.touchHintTimer = -1;
    }, 2400);
  }

  private largeLayout(): LiveLargeLayout {
    return computeLiveLargeLayout(
      this.winMgr.widthVp,
      this.winMgr.heightVp,
      this.winMgr.topInset,
      this.winMgr.isWide,
      this.store.contentOffsetLeft
    );
  }

  private smallLayout(): LiveSmallLayout {
    return computeLiveSmallLayout(
      this.winMgr.widthVp,
      this.winMgr.topInset,
      this.winMgr.isWide,
      this.store.contentOffsetLeft
    );
  }

  build() {
    if (this.store.webOverlayMode === WebOverlayMode.LIVE_FULL) {
      // Fullscreen black backdrop lives as a sibling in Index.ets at zIndex 40 (below Web at 42)
      Stack({ alignContent: Alignment.Center }) {
        // Non-overlapping 3-band layout: top bar | full-bleed touch shield | bottom pills
        Column() {
          // Top bar overlay
          Row({ space: 8 }) {
            Row({ space: 8 }) {
              if (this.store.pauseActive) {
                SymbolGlyph(AppSymbols.PAUSE)
                  .fontSize(16)
                  .fontColor(['#F5C45E'])
              } else {
                LoadingProgress()
                  .width(16)
                  .height(16)
                  .color('#FFFFFF')
              }
              Column({ space: 2 }) {
                Text(liveStatusText(this.store))
                  .fontSize(13.5)
                  .fontWeight(FontWeight.Medium)
                  .fontColor('#FFFFFF')
                if (this.store.cloudProgress.length > 0 && this.store.cloudStage === 'queue') {
                  Text(this.store.cloudProgress)
                    .fontSize(11)
                    .fontColor('#D9FFFFFF')
                }
              }
              .alignItems(HorizontalAlign.Start)
            }
            .padding({ left: 14, right: 14, top: 8, bottom: 8 })
            .borderRadius(20)
            .backgroundColor('#B8111116')
            .border({ width: 0.75, color: '#2EFFFFFF' })

            Blank()

            Row({ space: 6 }) {
              SymbolGlyph(AppSymbols.DIM).fontSize(16).fontColor(['#FFFFFF'])
              Text('调暗').fontSize(13).fontWeight(FontWeight.Medium).fontColor('#FFFFFF')
            }
            .height(38)
            .padding({ left: 12, right: 12 })
            .borderRadius(19)
            .backgroundColor('#B8111116')
            .border({ width: 0.75, color: '#2EFFFFFF' })
            .onClick(() => {
              if (!this.store.pauseActive && !this.store.windingDown) {
                this.store.setWebDimmed(true);
              }
            })

            Row({ space: 6 }) {
              SymbolGlyph(AppSymbols.EXIT_FULLSCREEN).fontSize(16).fontColor(['#FFFFFF'])
              Text('退出全屏').fontSize(13).fontWeight(FontWeight.Medium).fontColor('#FFFFFF')
            }
            .height(38)
            .padding({ left: 12, right: 12 })
            .borderRadius(19)
            .backgroundColor('#B8111116')
            .border({ width: 0.75, color: '#2EFFFFFF' })
            .onClick(() => {
              this.store.setLiveFullscreen(false);
            })

            Row({ space: 6 }) {
              SymbolGlyph(AppSymbols.STOP).fontSize(16).fontColor(['#FFFFFF'])
              Text('停止').fontSize(13).fontWeight(FontWeight.Medium).fontColor('#FFFFFF')
            }
            .height(38)
            .padding({ left: 12, right: 12 })
            .borderRadius(19)
            .backgroundColor('#E0B3261E')
            .border({ width: 0.75, color: '#33FFFFFF' })
            .onClick(() => {
              if (!this.store.windingDown) {
                this.store.stopTask();
              }
            })
          }
          .width('100%')
          .padding({ left: 16, right: 16, top: Math.max(14, this.winMgr.topInset + 6) })

          // Unobstructed touch shield covering the entire center game area
          Column()
            .width('100%')
            .layoutWeight(1)
            .backgroundColor('#01000000')
            .onClick(() => {
              if (!this.store.pauseActive) {
                this.triggerTouchHint();
              }
            })

          // Bottom-anchored touch hint & latest log pill (natural height, never covers center)
          if (!this.store.pauseActive && (this.touchHintVisible || this.store.latestTaskLog.length > 0)) {
            Column({ space: 8 }) {
              if (this.touchHintVisible) {
                Row() {
                  Text('运行中不能操作游戏画面。想自己玩的话，先点「停止」。')
                    .fontSize(12.5)
                    .fontColor('#FFFFFF')
                    .padding({ left: 14, right: 14, top: 8, bottom: 8 })
                    .borderRadius(16)
                    .backgroundColor('#C4111116')
                    .border({ width: 0.75, color: '#2EFFFFFF' })
                }
                .width('100%')
                .justifyContent(FlexAlign.Center)
              }
              if (this.store.latestTaskLog.length > 0) {
                Row() {
                  Text(this.store.latestTaskLog)
                    .fontSize(11.5)
                    .fontColor('#E6FFFFFF')
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .constraintSize({ maxWidth: '86%' })
                    .padding({ left: 12, right: 12, top: 6, bottom: 6 })
                    .borderRadius(12)
                    .backgroundColor('#B0111116')
                    .border({ width: 0.75, color: '#24FFFFFF' })
                  Blank()
                }
                .width('100%')
              }
            }
            .width('100%')
            .padding({ left: 16, right: 16, bottom: 16 + this.winMgr.bottomInset })
          }
        }
        .width('100%')
        .height('100%')

        if (this.store.pauseActive) {
          Column() {
            Column({ space: 10 }) {
              SymbolGlyph(AppSymbols.PAUSE)
                .fontSize(34)
                .fontColor([this.palette.primary])
              Text('已暂停')
                .fontSize(20)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.palette.onSurface)
              Text('刚才切到了别的应用或锁屏，任务已暂停。看看画面是否正常，再点「继续任务」。')
                .fontSize(13)
                .lineHeight(19)
                .fontColor(this.palette.onSurfaceVariant)
                .textAlign(TextAlign.Center)
              Row({ space: 12 }) {
                Button('停止任务')
                  .height(44)
                  .layoutWeight(1)
                  .backgroundColor(this.palette.surfaceHigh)
                  .fontColor(this.palette.onSurface)
                  .onClick(() => this.store.stopTask())
                Button('继续任务')
                  .height(44)
                  .layoutWeight(1)
                  .backgroundColor(this.palette.primary)
                  .fontColor(this.palette.onPrimary)
                  .onClick(() => this.store.resumeTask())
              }
              .width('100%')
              .margin({ top: 6 })
            }
            .width(340)
            .padding(22)
            .borderRadius(26)
            .backgroundColor(this.palette.card)
            .border({ width: 0.75, color: this.palette.isDark ? '#26FFFFFF' : '#14000000' })
            .shadow({ radius: 24, color: '#55000000', offsetY: 8 })
          }
          .width('100%')
          .height('100%')
          .justifyContent(FlexAlign.Center)
          .alignItems(HorizontalAlign.Center)
          .backgroundColor('#B3000000')
          .backgroundBlurStyle(BlurStyle.Thin, { colorMode: ThemeColorMode.DARK })
        }
      }
      .width('100%')
      .height('100%')
      .zIndex(45)
    } else if (this.store.webOverlayMode === WebOverlayMode.LIVE_LARGE) {
      Column({ space: 6 }) {
        // Touch shield over the recessed video stage + floating touch hint pill inside bottom edge
        Stack({ alignContent: Alignment.Bottom }) {
          Column()
            .width('100%')
            .height('100%')
            .backgroundColor('#01000000')
            .hitTestBehavior(HitTestMode.Block)
            .onClick(() => this.triggerTouchHint())

          if (this.touchHintVisible) {
            Text('运行中不能操作游戏画面。想自己玩的话，先点「停止」。')
              .fontSize(12)
              .fontColor('#FFFFFF')
              .padding({ left: 12, right: 12, top: 6, bottom: 6 })
              .borderRadius(14)
              .backgroundColor('#CC111116')
              .border({ width: 0.75, color: '#2EFFFFFF' })
              .margin({ bottom: 10, left: 12, right: 12 })
          }
        }
        .width('100%')
        .height(this.largeLayout().stageH)
        .borderRadius(14)
        .clip(true)

        // Control strip neatly housed inside the bottom of the glowing glass card
        Row({ space: 8 }) {
          if (this.store.pauseActive) {
            SymbolGlyph(AppSymbols.PAUSE).fontSize(15).fontColor([this.palette.warning])
          } else {
            LoadingProgress().width(15).height(15).color(this.palette.primary)
          }
          Column({ space: 1 }) {
            Text(liveStatusText(this.store))
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette.onSurface)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            if (this.store.cloudStage === 'queue' && this.store.cloudProgress.length > 0) {
              Text(this.store.cloudProgress)
                .fontSize(10.5)
                .fontColor(this.palette.onSurfaceVariant)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            }
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)

          Row({ space: 4 }) {
            SymbolGlyph(AppSymbols.DIM).fontSize(15).fontColor([this.palette.primary])
            Text('调暗').fontSize(12.5).fontWeight(FontWeight.Medium).fontColor(this.palette.primary)
          }
          .height(34)
          .padding({ left: 11, right: 11 })
          .borderRadius(17)
          .backgroundColor(this.palette.surfaceHigh)
          .onClick(() => this.store.setWebDimmed(true))

          Button() {
            SymbolGlyph(AppSymbols.FULLSCREEN).fontSize(17).fontColor([this.palette.onSurface])
          }
          .type(ButtonType.Circle)
          .width(34)
          .height(34)
          .backgroundColor(this.palette.surfaceHigh)
          .onClick(() => this.store.setLiveFullscreen(true))

          Button() {
            SymbolGlyph(AppSymbols.CHEVRON_UP).fontSize(17).fontColor([this.palette.onSurface])
          }
          .type(ButtonType.Circle)
          .width(34)
          .height(34)
          .backgroundColor(this.palette.surfaceHigh)
          .onClick(() => this.store.setLiveShrunk(true))
        }
        .width('100%')
        .height(this.largeLayout().barH)
        .padding({ left: 4, right: 2 })
        .alignItems(VerticalAlign.Center)
      }
      .width(this.largeLayout().cardW)
      .height(this.largeLayout().cardH)
      .padding({
        left: this.largeLayout().cardPad,
        right: this.largeLayout().cardPad,
        top: this.largeLayout().cardPad,
        bottom: 6
      })
      .position({ x: this.largeLayout().cardX, y: this.largeLayout().cardY })
      .zIndex(26)
    } else if (this.store.webOverlayMode === WebOverlayMode.LIVE_SMALL) {
      Row({ space: 12 }) {
        // Click area over thumbnail to expand back to Home
        Blank()
          .width(this.smallLayout().webW)
          .height(this.smallLayout().webH)
          .onClick(() => this.store.expandLiveToHome())

        Column({ space: 3 }) {
          Row({ space: 6 }) {
            if (this.store.pauseActive) {
              SymbolGlyph(AppSymbols.PAUSE).fontSize(14).fontColor([this.palette.warning])
            } else {
              LoadingProgress().width(14).height(14).color(this.palette.primary)
            }
            Text(liveCompactStatusText(this.store))
              .fontSize(13.5)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.palette.onSurface)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          Text(liveSubStatusText(this.store))
            .fontSize(11.5)
            .fontColor(this.palette.onSurfaceVariant)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
        .onClick(() => this.store.expandLiveToHome())

        if (this.store.pauseActive) {
          Button('继续')
            .fontSize(12.5)
            .height(34)
            .backgroundColor(this.palette.primary)
            .fontColor(this.palette.onPrimary)
            .onClick(() => this.store.resumeTask())
        } else {
          Button() {
            SymbolGlyph(AppSymbols.FULLSCREEN).fontSize(16).fontColor([this.palette.onSurface])
          }
          .type(ButtonType.Circle)
          .width(34)
          .height(34)
          .backgroundColor(this.palette.surfaceHigh)
          .onClick(() => this.store.setLiveFullscreen(true))
        }

        Button() {
          SymbolGlyph(AppSymbols.CHEVRON_DOWN).fontSize(16).fontColor([this.palette.onSurface])
        }
        .type(ButtonType.Circle)
        .width(34)
        .height(34)
        .backgroundColor(this.palette.surfaceHigh)
        .onClick(() => this.store.expandLiveToHome())
      }
      .width(this.smallLayout().cardW)
      .height(this.smallLayout().cardH)
      .padding({
        left: this.smallLayout().cardPad,
        right: 12,
        top: this.smallLayout().cardPad,
        bottom: this.smallLayout().cardPad
      })
      .alignItems(VerticalAlign.Center)
      .position({ x: this.smallLayout().cardX, y: this.smallLayout().cardY })
      .zIndex(26)
    }
  }
}

@Builder
export function webDimOverlayBuilder() {
  Stack({ alignContent: Alignment.Center }) {
    Text('任务在继续运行。点按任意位置恢复亮度')
      .fontSize(14)
      .fontColor('#B3FFFFFF')
      .padding({ left: 18, right: 18, top: 10, bottom: 10 })
      .borderRadius(16)
      .backgroundColor('#FF000000')
  }
  .width('100%')
  .height('100%')
  .backgroundColor('#E6000000')
  .zIndex(60)
  .onClick(() => {
    AppStore.getInstance().setWebDimmed(false);
  })
}
