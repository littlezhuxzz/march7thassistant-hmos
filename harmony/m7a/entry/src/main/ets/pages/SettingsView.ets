import { AppSymbols, HeroArtAssets, ThemeMode, ThemePalette, Tone, createSheetMaterial } from '../model/ThemeModels';
import { CatalogItem, QUEUE_CHOICES, cloudQueueLabel } from '../model/TaskModels';
import { HostRuntime } from '../host/HostRuntime';
import { AppStore, WebOverlayMode } from '../viewmodel/AppStore';
import { WindowManager } from '../common/WindowManager';
import { computeLiveSmallLayout, hdsChildOffsetTop } from '../components/WebHostLayer';
import {
  PanelCard,
  RowDivider,
  SectionHeader,
  SegmentedBar,
  SettingRow,
  SingleChoiceSheet,
  SwitchRow
} from '../components/ThemeComponents';

@ComponentV2
export struct SettingsView {
  @Param palette: ThemePalette = ThemePalette.light();
  private store: AppStore = AppStore.getInstance();
  private winMgr: WindowManager = WindowManager.getInstance();

  aboutToAppear(): void {
    this.store.refreshConsoleLogSize();
  }

  private topPadding(): number {
    if (this.store.webOverlayMode === WebOverlayMode.LIVE_SMALL) {
      const raw = computeLiveSmallLayout(this.winMgr.widthVp, this.winMgr.topInset, this.winMgr.isWide, this.store.contentOffsetLeft).reservedTop;
      return Math.max(10, raw - hdsChildOffsetTop(this.winMgr));
    }
    return 10;
  }

  private bottomPadding(): number {
    return 104 + this.winMgr.bottomInset;
  }

  private themeOptions(): string[] {
    if (this.store.evernightUnlocked) {
      return ['跟随系统', '浅色', '深色', '长夜'];
    }
    return ['跟随系统', '浅色', '深色'];
  }

  private themeIndex(): number {
    if (this.store.themeMode === ThemeMode.LIGHT) return 1;
    if (this.store.themeMode === ThemeMode.DARK) return 2;
    if (this.store.themeMode === ThemeMode.EVERNIGHT && this.store.evernightUnlocked) return 3;
    return 0;
  }

  private selectThemeIndex(idx: number): void {
    if (idx === 1) this.store.setThemeMode(ThemeMode.LIGHT);
    else if (idx === 2) this.store.setThemeMode(ThemeMode.DARK);
    else if (idx === 3 && this.store.evernightUnlocked) this.store.setThemeMode(ThemeMode.EVERNIGHT);
    else this.store.setThemeMode(ThemeMode.SYSTEM);
  }

  private arkWebSummary(): string {
    const _v = this.store.bridgeVersion;
    const chrome = this.store.chromeMajor > 0 ? ('Chromium ' + this.store.chromeMajor.toString()) : 'ArkWeb';
    const br = this.store.bridgeReady ? ('Bridge ' + (_v.length > 0 ? _v : '就绪')) : 'Bridge 未就绪';
    const mode = this.store.bridgeMode === 'document-start' ? '文档起点注入' :
      (this.store.bridgeMode === 'page-end' ? '页面后注入' : '等待页面');
    return chrome + ' · ' + br + ' · ' + mode;
  }

  private queueItems(): CatalogItem[] {
    const out: CatalogItem[] = [];
    for (let i = 0; i < QUEUE_CHOICES.length; i++) {
      const m = QUEUE_CHOICES[i];
      out.push(new CatalogItem(m.toString(), cloudQueueLabel(m), m === 0 ? '一直等到进入游戏' : '超过后自动停止本轮'));
    }
    return out;
  }

  private ocrOptions(): string[] {
    return this.winMgr.isWide
      ? ['PP-OCR NPU', '系统 OCR', 'ONNX CPU']
      : ['PP-OCR', '系统 OCR', 'ONNX CPU'];
  }

  private ocrIndex(): number {
    if (this.store.ocrEngine === 'core_vision') return 1;
    if (this.store.ocrEngine === 'onnx_cpu') return 2;
    return 0;
  }

  private selectOcrIndex(idx: number): void {
    if (idx === 1) this.store.setOcrEngine('core_vision');
    else if (idx === 2) this.store.setOcrEngine('onnx_cpu');
    else this.store.setOcrEngine('mslite_npu');
  }

  private ocrSummary(): string {
    if (this.store.ocrSwitching) {
      return '正在切换并初始化 OCR 引擎…';
    }
    if (this.store.ocrEngine === 'mslite_npu') {
      if (this.store.activeOcrEngine === 'onnx_cpu') {
        return 'MindSpore Lite NPU 暂不可用，已自动回退至 RapidOCR（ONNX CPU）。';
      }
      if (this.store.activeOcrEngine === 'mslite_cpu' || this.store.activeOcrEngine === 'mslite_hybrid') {
        return 'PP-OCRv4 已加载（' + this.store.activeOcrEngine + '），部分或全部模型运行在 MindSpore CPU。';
      }
      const dev = this.store.ocrNpuDevice.length > 0 ? ('（' + this.store.ocrNpuDevice + '）') : '';
      return 'PP-OCRv4 整图运行在麒麟 NPU' + dev + '，保留置信度与单行识别，与 ONNX 逐字一致。';
    }
    if (this.store.ocrEngine === 'core_vision') {
      if (this.store.activeOcrEngine === 'onnx_cpu') {
        return '已选择系统 OCR，但服务暂不可用，已自动回退至 RapidOCR（ONNX CPU）。';
      }
      return '使用华为系统 OCR（Core Vision Kit）；孤立数字或异常时自动回退 ONNX CPU。';
    }
    return '使用内置 RapidOCR（PP-OCRv4 · ONNX CPU），兼容性最稳但耗时较高。';
  }

  private runtimeSummary(): string {
    let ocrLabel = 'RapidOCR（ONNX CPU）';
    if (this.store.activeOcrEngine === 'mslite_npu') {
      ocrLabel = 'PP-OCRv4（MindSpore Lite NPU）';
    } else if (this.store.activeOcrEngine === 'mslite_hybrid' || this.store.activeOcrEngine === 'mslite_cpu') {
      ocrLabel = 'PP-OCRv4（' + this.store.activeOcrEngine + '）';
    } else if (this.store.activeOcrEngine === 'core_vision_kit') {
      ocrLabel = 'Core Vision Kit（系统 OCR）';
    } else if (this.store.activeOcrEngine === 'onnx_cpu') {
      ocrLabel = 'RapidOCR（ONNX CPU）';
    } else if (this.store.ocrEngine === 'mslite_npu') {
      ocrLabel = 'PP-OCRv4 NPU（待就绪）';
    } else if (this.store.ocrEngine === 'core_vision') {
      ocrLabel = 'Core Vision Kit（待就绪）';
    }
    return '内嵌 CPython 3.12 + ' + ocrLabel + '\n控制端口 17892 · 宿主端口 17891';
  }

  private consoleLogSummary(): string {
    return '当前 ' + AppStore.formatBytes(this.store.consoleLogBytes) +
      ' · 仅清理底层 py-console.log（不影响「日志」页任务记录）。';
  }

  build() {
    Scroll(this.store.settingsScroller) {
      Column({ space: 10 }) {
        // Cloud game options
        SectionHeader({ title: '云游戏', palette: this.palette })
        PanelCard({ palette: this.palette, cardPadding: 0 }) {
          SwitchRow({
            title: '使用付费时长',
            summary: '排队走快速通道，免费时长用完时继续使用星云币时长。',
            icon: AppSymbols.TICKET,
            checked: this.store.config.cloudPaidTime,
            rowEnabled: !this.store.taskBusy,
            palette: this.palette,
            onChange: (val: boolean) => {
              if (val) {
                this.store.requestConfirm(
                  '确定要允许使用付费时长吗？',
                  '打开后，免费云游戏时长不足或排队时，云·星穹铁道可能会消耗你的星云币时长。',
                  () => {
                    this.store.config.cloudPaidTime = true;
                    this.store.notifyConfigChanged();
                  }
                );
              } else {
                this.store.config.cloudPaidTime = false;
                this.store.notifyConfigChanged();
              }
            }
          })
          RowDivider({ palette: this.palette })
          SettingRow({
            title: '最长排队时间',
            valueText: cloudQueueLabel(this.store.config.cloudQueueMinutes),
            summary: this.store.config.cloudQueueMinutes === 0
              ? '不限排队时间，会一直等到进入游戏'
              : '排队超过此时长将自动停止本轮',
            icon: AppSymbols.CLOCK,
            rowEnabled: !this.store.taskBusy,
            showChevron: true,
            palette: this.palette,
            onRowClick: () => {
              this.store.showQueueSheet = true;
            }
          })
          RowDivider({ palette: this.palette })
          SwitchRow({
            title: '允许使用移动数据',
            summary: '关闭时用流量会停止本轮；打开后照常用流量游玩。',
            icon: AppSymbols.WIFI,
            checked: this.store.config.cloudMobileData,
            rowEnabled: !this.store.taskBusy,
            palette: this.palette,
            onChange: (val: boolean) => {
              this.store.config.cloudMobileData = val;
              this.store.notifyConfigChanged();
            }
          })
        }

        // Web host section
        SectionHeader({ title: '网页版', palette: this.palette })
        PanelCard({ palette: this.palette, cardPadding: 0 }) {
          SettingRow({
            title: 'ArkWeb 内核与桥接',
            summary: this.arkWebSummary(),
            icon: AppSymbols.WEB,
            iconTone: this.store.bridgeReady ? Tone.SUCCESS : Tone.WARNING,
            trailingText: '重新检查',
            palette: this.palette,
            rowEnabled: !this.store.taskBusy,
            onTrailingClick: () => {
              HostRuntime.getInstance().recheckBridge();
              this.store.refreshHostDiagnostics();
              this.store.pollStatus();
              this.store.showToast('正在重新检查网页桥接…');
            }
          })
          RowDivider({ palette: this.palette })
          SettingRow({
            title: '云·星穹铁道账号',
            summary: this.store.effectiveLoggedIn ? '已登录，可退出或更换账号' : '还没登录，点按打开官方页面登录',
            icon: AppSymbols.ACCOUNT,
            iconTone: this.store.effectiveLoggedIn ? Tone.SUCCESS : Tone.WARNING,
            trailingText: this.store.effectiveLoggedIn ? '退出/换号' : '去登录',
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
          RowDivider({ palette: this.palette })
          SettingRow({
            title: '打开官方云游戏页面',
            summary: '查看登录态、排队情况或手动操作',
            icon: AppSymbols.DISPLAY,
            iconTone: Tone.ACTIVE,
            showChevron: true,
            palette: this.palette,
            rowEnabled: !this.store.taskBusy,
            onRowClick: () => {
              this.store.openWebLogin();
            }
          })
          RowDivider({ palette: this.palette })
          SwitchRow({
            title: '兼容模式',
            summary: '强制使用兼容性更好的视频解码（H.264），减少卡顿、黑屏和加载失败。建议保持开启。',
            icon: AppSymbols.SHIELD,
            checked: this.store.config.cloudCompatibleMode,
            rowEnabled: !this.store.taskBusy,
            palette: this.palette,
            onChange: (val: boolean) => {
              if (val) {
                this.store.config.cloudCompatibleMode = true;
                this.store.notifyConfigChanged();
              } else {
                this.store.requestConfirm(
                  '确定要关闭兼容模式吗？',
                  '关闭后云·星穹铁道会改用默认解码方式，部分设备可能出现掉帧或黑屏。建议保持开启。',
                  () => {
                    this.store.config.cloudCompatibleMode = false;
                    this.store.notifyConfigChanged();
                  }
                );
              }
            }
          })
        }

        // Recognition engine section
        SectionHeader({ title: '识别引擎', palette: this.palette })
        PanelCard({ palette: this.palette }) {
          Row({ space: 12 }) {
            SymbolGlyph(AppSymbols.SPARKLE)
              .fontSize(20)
              .fontColor([this.palette.primary])
            Text('OCR 推理后端')
              .fontSize(15.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette.onSurface)
          }
          .margin({ bottom: 12 })

          SegmentedBar({
            options: this.ocrOptions(),
            selectedIndex: this.ocrIndex(),
            barEnabled: !this.store.taskBusy && !this.store.ocrSwitching,
            palette: this.palette,
            onSelect: (idx: number) => this.selectOcrIndex(idx)
          })

          Text(this.ocrSummary())
            .fontSize(12.5)
            .fontColor(this.palette.onSurfaceVariant)
            .lineHeight(18)
            .margin({ top: 10 })
        }

        // Appearance section
        SectionHeader({ title: '外观', palette: this.palette })
        PanelCard({ palette: this.palette }) {
          Row({ space: 12 }) {
            SymbolGlyph(AppSymbols.PAINTBRUSH)
              .fontSize(20)
              .fontColor([this.palette.primary])
            Text('主题模式')
              .fontSize(15.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette.onSurface)
          }
          .margin({ bottom: 12 })

          SegmentedBar({
            options: this.themeOptions(),
            selectedIndex: this.themeIndex(),
            palette: this.palette,
            onSelect: (idx: number) => this.selectThemeIndex(idx)
          })
        }

        // Storage & maintenance section
        SectionHeader({ title: '存储与维护', palette: this.palette })
        PanelCard({ palette: this.palette, cardPadding: 0 }) {
          SettingRow({
            title: '清除底层控制台日志',
            summary: this.consoleLogSummary(),
            icon: AppSymbols.TRASH,
            iconTone: this.store.consoleLogBytes >= 100 * 1024 * 1024 ? Tone.WARNING : Tone.NEUTRAL,
            trailingText: this.store.consoleLogBytes > 0 ? '清除' : '已空',
            palette: this.palette,
            rowEnabled: true,
            onTrailingClick: () => {
              this.store.refreshConsoleLogSize();
              if (this.store.consoleLogBytes <= 0) {
                this.store.showToast('py-console.log 当前为空');
                return;
              }
              this.store.requestConfirm(
                '清除 py-console.log？',
                '当前占用 ' + AppStore.formatBytes(this.store.consoleLogBytes) +
                  '。清除后会立即释放空间，不影响任务配置、登录态和「日志」页记录。',
                () => {
                  this.store.clearConsoleLog();
                }
              );
            }
          })
        }

        // About section
        SectionHeader({ title: '关于', palette: this.palette })
        PanelCard({ palette: this.palette, cardPadding: 0 }) {
          Row({ space: 14 }) {
            Image(HeroArtAssets.brandLogo(this.palette.isEvernight))
              .width(50)
              .height(50)
              .borderRadius(14)
              .onClick(() => {
                this.store.handleLogoTap();
              })
            Column({ space: 3 }) {
              Text(this.palette.isEvernight ? '长夜月小助手' : '三月七小助手')
                .fontSize(16)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.palette.onSurface)
              Text('版本 2.2.0 · HarmonyOS 7 Spatial UI (API 26)')
                .fontSize(12.5)
                .fontColor(this.palette.onSurfaceVariant)
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)
          }
          .width('100%')
          .padding(16)

          RowDivider({ palette: this.palette })
          SettingRow({
            title: '运行引擎',
            summary: this.runtimeSummary(),
            icon: AppSymbols.INFO,
            iconTone: Tone.NEUTRAL,
            palette: this.palette
          })
          RowDivider({ palette: this.palette })
          SettingRow({
            title: '免责声明与开源许可',
            summary: '基于 moesnow/March7thAssistant（GPL-3.0）移植。仅限个人学习交流使用，自动化云游戏存在账号风险。',
            icon: AppSymbols.QUESTION,
            iconTone: Tone.NEUTRAL,
            palette: this.palette
          })
        }
      }
      .width('100%')
      .constraintSize({ maxWidth: this.winMgr.isWide ? 840 : 680 })
      .padding({ left: 18, right: 18, top: this.topPadding(), bottom: this.bottomPadding() })
      .alignSelf(ItemAlign.Center)
    }
    .width('100%')
    .height('100%')
    .clipContent(ContentClipMode.SAFE_AREA)
    .backgroundColor(this.palette.background)
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Spring)
    .align(Alignment.Top)
    .bindSheet(this.store.showQueueSheet, this.queueSheetBuilder(), {
      detents: [SheetSize.MEDIUM],
      showClose: false,
      systemMaterial: createSheetMaterial(),
      onDisappear: () => {
        this.store.showQueueSheet = false;
      }
    })
  }

  @Builder
  private queueSheetBuilder() {
    SingleChoiceSheet({
      title: '最长排队时间',
      items: this.queueItems(),
      selectedId: this.store.config.cloudQueueMinutes.toString(),
      palette: this.palette,
      onSelect: (id: string) => {
        const val = Number(id);
        if (!Number.isNaN(val)) {
          this.store.config.cloudQueueMinutes = val;
          this.store.notifyConfigChanged();
        }
        this.store.showQueueSheet = false;
      },
      onClose: () => {
        this.store.showQueueSheet = false;
      }
    })
  }
}
