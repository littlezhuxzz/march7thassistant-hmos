import { pasteboard } from '@kit.BasicServicesKit';
import { AppSymbols, HeroArtAssets, ThemePalette, Tone } from '../model/ThemeModels';
import { COMMON_WEB_ERRORS, resolveErrorInfo } from '../model/ErrorCatalog';
import { M7AControlLog } from '../common/ControlClient';
import { AppStore, WebOverlayMode } from '../viewmodel/AppStore';
import { WindowManager } from '../common/WindowManager';
import { computeLiveSmallLayout, hdsChildOffsetTop } from '../components/WebHostLayer';
import {
  NoticeCard,
  PanelCard,
  SegmentedBar,
  StatusPill
} from '../components/ThemeComponents';

@ComponentV2
export struct LogsView {
  @Param palette: ThemePalette = ThemePalette.light();
  @Local sectionIndex: number = 0; // 0 = logs, 1 = help
  @Local levelFilter: string = 'ALL'; // ALL | INFO | WARNING | ERROR
  @Local searchQuery: string = '';
  @Local showDebug: boolean = false;
  @Local expandedFaq: string = '';
  @Local followBottom: boolean = true;
  private scroller: ListScroller = new ListScroller();
  private clockDate: Date = new Date();
  private store: AppStore = AppStore.getInstance();
  private winMgr: WindowManager = WindowManager.getInstance();

  aboutToAppear(): void {
    this.store.copyLogsListener = () => {
      this.copyLogs();
    };
    this.store.refreshFullLogs();
  }

  aboutToDisappear(): void {
    this.store.copyLogsListener = null;
  }

  private topPadding(): number {
    if (this.store.webOverlayMode === WebOverlayMode.LIVE_SMALL) {
      const raw = computeLiveSmallLayout(this.winMgr.widthVp, this.winMgr.topInset, this.winMgr.isWide, this.store.contentOffsetLeft).reservedTop;
      return Math.max(10, raw - hdsChildOffsetTop(this.winMgr));
    }
    return 10;
  }

  private bottomPadding(): number {
    return 100 + this.winMgr.bottomInset;
  }

  private baseLogs(): M7AControlLog[] {
    const out: M7AControlLog[] = [];
    const list = this.store.logs;
    for (let i = 0; i < list.length; i++) {
      const lv = (list[i].level ?? 'INFO').toUpperCase();
      if (!this.showDebug && lv === 'DEBUG') {
        continue;
      }
      out.push(list[i]);
    }
    return out;
  }

  private countLevel(target: string): number {
    const list = this.baseLogs();
    if (target === 'ALL') return list.length;
    let cnt = 0;
    for (let i = 0; i < list.length; i++) {
      if ((list[i].level ?? 'INFO').toUpperCase() === target) {
        cnt += 1;
      }
    }
    return cnt;
  }

  private filteredLogs(): M7AControlLog[] {
    const list = this.baseLogs();
    const q = this.searchQuery.trim().toLowerCase();
    const out: M7AControlLog[] = [];
    for (let i = 0; i < list.length; i++) {
      const item = list[i];
      const lv = (item.level ?? 'INFO').toUpperCase();
      if (this.levelFilter !== 'ALL' && lv !== this.levelFilter) {
        continue;
      }
      const text = (item.text ?? '').toLowerCase();
      if (q.length > 0 && text.indexOf(q) < 0) {
        continue;
      }
      out.push(item);
    }
    return out;
  }

  private formatClock(ms: number | undefined): string {
    if (ms === undefined || ms <= 0) {
      return '应用';
    }
    this.clockDate.setTime(ms);
    const hh = this.clockDate.getHours().toString().padStart(2, '0');
    const mm = this.clockDate.getMinutes().toString().padStart(2, '0');
    const ss = this.clockDate.getSeconds().toString().padStart(2, '0');
    return hh + ':' + mm + ':' + ss;
  }

  private logTextColor(level: string | undefined): string {
    const lv = (level ?? 'INFO').toUpperCase();
    if (lv === 'ERROR') return this.palette.error;
    if (lv === 'WARNING') return this.palette.warning;
    if (lv === 'DEBUG') return this.palette.outline;
    return this.palette.onSurface;
  }

  private copyLogs(): void {
    const items = this.filteredLogs();
    const lines: string[] = [];
    for (let i = 0; i < items.length; i++) {
      const it = items[i];
      lines.push('[' + this.formatClock(it.time_ms) + '] [' + (it.level ?? 'INFO') + '] ' + (it.text ?? ''));
    }
    const text = lines.join('\n');
    try {
      const data = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text);
      pasteboard.getSystemPasteboard().setDataSync(data);
      this.store.showToast('已复制 ' + items.length.toString() + ' 条日志');
    } catch (err) {
      this.store.showToast('复制日志失败');
    }
  }

  @Builder
  private levelChip(label: string, key: string, tone: Tone) {
    Row({ space: 5 }) {
      Text(label)
        .fontSize(12.5)
        .fontWeight(this.levelFilter === key ? FontWeight.Bold : FontWeight.Medium)
        .fontColor(this.levelFilter === key ? this.palette.toneColors(tone).content : this.palette.onSurfaceVariant)
      Text(this.countLevel(key).toString())
        .fontSize(11.5)
        .fontColor(this.levelFilter === key ? this.palette.toneColors(tone).accent : this.palette.outline)
    }
    .height(32)
    .padding({ left: 12, right: 12 })
    .borderRadius(16)
    .backgroundColor(this.levelFilter === key ? this.palette.toneColors(tone).container : this.palette.surfaceHigh)
    .hoverEffect(HoverEffect.Highlight)
    .onClick(() => {
      this.levelFilter = key;
    })
  }

  build() {
    Column({ space: 10 }) {
      SegmentedBar({
        options: ['运行日志', '常见问题'],
        selectedIndex: this.sectionIndex,
        palette: this.palette,
        onSelect: (idx: number) => {
          this.sectionIndex = idx;
        }
      })

      if (this.sectionIndex === 0) {
        // Error shortcut banner if last run failed
        if (!this.store.taskBusy && this.store.taskErrorCode.length > 0 && resolveErrorInfo(this.store.taskErrorCode) !== null) {
          NoticeCard({
            text: resolveErrorInfo(this.store.taskErrorCode)!.title,
            tone: resolveErrorInfo(this.store.taskErrorCode)!.tone,
            palette: this.palette,
            actionLabel: '处理办法',
            onAction: () => {
              this.expandedFaq = this.store.taskErrorCode;
              this.sectionIndex = 1;
            }
          })
        }

        // Level filter chips + debug toggle
        Row({ space: 8 }) {
          Scroll() {
            Row({ space: 8 }) {
              this.levelChip('全部', 'ALL', Tone.ACTIVE)
              this.levelChip('信息', 'INFO', Tone.ACTIVE)
              this.levelChip('警告', 'WARNING', Tone.WARNING)
              this.levelChip('错误', 'ERROR', Tone.ERROR)
            }
            .padding({ right: 4 })
          }
          .scrollable(ScrollDirection.Horizontal)
          .scrollBar(BarState.Off)
          .align(Alignment.Start)
          .layoutWeight(1)

          Text('调试')
            .fontSize(12.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.showDebug ? this.palette.onPrimaryContainer : this.palette.onSurfaceVariant)
            .height(32)
            .padding({ left: 12, right: 12 })
            .borderRadius(16)
            .backgroundColor(this.showDebug ? this.palette.primaryContainer : this.palette.surfaceHigh)
            .hoverEffect(HoverEffect.Highlight)
            .onClick(() => {
              this.showDebug = !this.showDebug;
            })
        }
        .width('100%')

        // Native HarmonyOS 7 Search component with visible card surface
        Search({ value: this.searchQuery, placeholder: '搜索日志内容' })
          .width('100%')
          .height(42)
          .borderRadius(21)
          .backgroundColor(this.palette.card)
          .border({ width: 0.5, color: this.palette.isDark ? '#24FFFFFF' : '#14000000' })
          .fontColor(this.palette.onSurface)
          .placeholderColor(this.palette.outline)
          .onChange((val: string) => {
            this.searchQuery = val;
          })

        // Log list card (borderless spatial surface)
        Stack({ alignContent: Alignment.BottomEnd }) {
          if (this.filteredLogs().length === 0) {
            Column({ space: 10 }) {
              Image(HeroArtAssets.chibiOk(this.palette.isEvernight))
                .width(140)
                .height(140)
                .objectFit(ImageFit.Contain)
              Text(this.store.logs.length === 0 ? '还没有日志' : '没有符合条件的日志')
                .fontSize(16)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.palette.onSurface)
              Text(this.store.logs.length === 0 ? '开始一次任务后，这里会实时显示每一步。' : '换一个级别，或清除搜索词。')
                .fontSize(13)
                .fontColor(this.palette.onSurfaceVariant)
            }
            .width('100%')
            .height('100%')
            .justifyContent(FlexAlign.Center)
            .alignItems(HorizontalAlign.Center)
          } else {
            List({ scroller: this.scroller, space: 2 }) {
              ForEach(this.filteredLogs(), (entry: M7AControlLog, idx: number) => {
                ListItem() {
                  if (entry.heading === true) {
                    Column({ space: 6 }) {
                      Divider().strokeWidth(0.5).color(this.palette.divider)
                      Text(entry.text ?? '')
                        .fontSize(13)
                        .fontWeight(FontWeight.Bold)
                        .fontColor(this.palette.primary)
                    }
                    .width('100%')
                    .padding({ left: 14, right: 14, top: 8, bottom: 4 })
                    .alignItems(HorizontalAlign.Start)
                  } else {
                    Row({ space: 10 }) {
                      Text(this.formatClock(entry.time_ms))
                        .fontSize(11.5)
                        .fontColor((entry.level ?? 'INFO') === 'INFO'
                          ? this.palette.onSurfaceVariant
                          : this.logTextColor(entry.level))
                        .width(56)
                        .flexShrink(0)
                      Text((entry.text ?? '').replace(/\n/g, ' '))
                        .fontSize(12.5)
                        .lineHeight(18)
                        .fontColor(this.logTextColor(entry.level))
                        .layoutWeight(1)
                    }
                    .width('100%')
                    .padding({ left: 14, right: 14, top: 5, bottom: 5 })
                    .alignItems(VerticalAlign.Top)
                  }
                }
              }, (entry: M7AControlLog, idx: number) => (entry.seq !== undefined ? entry.seq.toString() : idx.toString()) + '_' + idx.toString())

              ListItem() {
                Text('共 ' + this.store.totalLogCount.toString() + ' 条记录（显示最近 ' + this.filteredLogs().length.toString() + ' 条）')
                  .fontSize(11.5)
                  .fontColor(this.palette.onSurfaceVariant)
                  .width('100%')
                  .textAlign(TextAlign.Center)
                  .padding({ top: 12, bottom: 14 })
              }
            }
            .width('100%')
            .height('100%')
            .padding({ top: 6, bottom: 6 })
            .scrollBar(BarState.Auto)
            .edgeEffect(EdgeEffect.Spring)
            .onScrollIndex((_start: number, end: number) => {
              this.followBottom = end >= this.filteredLogs().length - 2;
            })
          }

          if (!this.followBottom && this.filteredLogs().length > 8) {
            Button() {
              SymbolGlyph(AppSymbols.ARROW_DOWN)
                .fontSize(18)
                .fontColor([this.palette.onPrimary])
            }
            .type(ButtonType.Circle)
            .width(42)
            .height(42)
            .backgroundColor(this.palette.primary)
            .margin({ right: 14, bottom: 14 })
            .shadow({ radius: 10, color: '#33000000', offsetY: 2 })
            .onClick(() => {
              this.followBottom = true;
              this.scroller.scrollToIndex(this.filteredLogs().length);
            })
          }
        }
        .width('100%')
        .layoutWeight(1)
        .backgroundColor(this.palette.card)
        .borderRadius(20)
        .shadow(this.palette.isDark
          ? { radius: 0, color: Color.Transparent }
          : { radius: 14, color: '#0A000000', offsetY: 2 })
        .clip(true)
      } else {
        // FAQ list
        Scroll() {
          Column({ space: 10 }) {
            Text('点开对应的问题，按步骤处理后重新开始。')
              .fontSize(13)
              .fontColor(this.palette.onSurfaceVariant)
              .padding({ left: 4, right: 4 })
              .width('100%')

            ForEach(COMMON_WEB_ERRORS, (code: string) => {
              if (resolveErrorInfo(code) !== null) {
                PanelCard({
                  palette: this.palette,
                  onCardClick: () => {
                    this.expandedFaq = this.expandedFaq === code ? '' : code;
                  }
                }) {
                  Row({ space: 8 }) {
                    Column({ space: 4 }) {
                      if (this.store.taskErrorCode === code) {
                        StatusPill({ label: '本次遇到的问题', tone: resolveErrorInfo(code)!.tone, palette: this.palette })
                      }
                      Text(resolveErrorInfo(code)!.title)
                        .fontSize(15)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(this.palette.onSurface)
                    }
                    .layoutWeight(1)
                    .alignItems(HorizontalAlign.Start)

                    SymbolGlyph(this.expandedFaq === code ? AppSymbols.CHEVRON_UP : AppSymbols.CHEVRON_DOWN)
                      .fontSize(16)
                      .fontColor([this.palette.outline])
                  }
                  .width('100%')

                  if (this.expandedFaq === code) {
                    Text(resolveErrorInfo(code)!.advice)
                      .fontSize(13)
                      .lineHeight(19)
                      .fontColor(this.palette.onSurfaceVariant)
                      .margin({ top: 10 })
                      .width('100%')
                    Text('错误码：' + code)
                      .fontSize(11)
                      .fontColor(this.palette.outline)
                      .margin({ top: 6 })
                  }
                }
              }
            }, (code: string) => code)
          }
          .width('100%')
          .padding({ bottom: 12 })
        }
        .layoutWeight(1)
        .width('100%')
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
      }
    }
    .width('100%')
    .height('100%')
    .constraintSize({ maxWidth: this.winMgr.isWide ? 960 : 680 })
    .padding({ left: 18, right: 18, top: this.topPadding(), bottom: this.bottomPadding() })
    .alignSelf(ItemAlign.Center)
    .backgroundColor(this.palette.background)
  }
}
