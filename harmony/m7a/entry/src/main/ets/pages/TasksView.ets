import { AppSymbols, ThemePalette, Tone } from '../model/ThemeModels';
import {
  ALL_CHALLENGE_MODES,
  Cycle,
  StampKeys,
  TaskId,
  TaskPage,
  challengeModeStamp,
  cwDifficultyLabel,
  cwTypeLabel,
  dailyBrief,
  divergentTypeLabel,
  isDue,
  mainBrief,
  plannedSteps,
  powerBrief,
  stepsBrief,
  taskPageContains,
  taskPageIcon,
  taskPageTitle,
  unknowableBrief
} from '../model/TaskModels';
import { AppStore, WebOverlayMode } from '../viewmodel/AppStore';
import { WindowManager } from '../common/WindowManager';
import { computeLiveSmallLayout, hdsChildOffsetTop } from '../components/WebHostLayer';
import {
  IconBadge,
  ModeTag,
  NoticeCard,
  PanelCard,
  RowDivider,
  SectionHeader,
  StatusPill
} from '../components/ThemeComponents';

@ComponentV2
export struct TasksView {
  @Param palette: ThemePalette = ThemePalette.light();
  private store: AppStore = AppStore.getInstance();
  private winMgr: WindowManager = WindowManager.getInstance();

  private commonPages(): TaskPage[] {
    return [TaskPage.ROUTINE, TaskPage.MAIN, TaskPage.DAILY, TaskPage.POWER, TaskPage.REDEEM];
  }

  private weeklyPages(): TaskPage[] {
    return [TaskPage.CURRENCY_WARS, TaskPage.DIVERGENT, TaskPage.CHALLENGE];
  }

  private specialPages(): TaskPage[] {
    return [TaskPage.UNKNOWABLE, TaskPage.DREAMLAND];
  }

  private pairList(pages: TaskPage[]): TaskPage[][] {
    const rows: TaskPage[][] = [];
    for (let i = 0; i < pages.length; i += 2) {
      if (i + 1 < pages.length) {
        rows.push([pages[i], pages[i + 1]]);
      } else {
        rows.push([pages[i]]);
      }
    }
    return rows;
  }

  private briefFor(page: TaskPage): string {
    const _v = this.store.configVersion;
    const _cv = this.store.catalogVersion;
    const cfg = this.store.config;
    const cat = this.store.catalog;
    if (_v < 0 || _cv < 0) return '';
    switch (page) {
      case TaskPage.ROUTINE:
        return stepsBrief(plannedSteps(TaskId.ROUTINE, cfg));
      case TaskPage.MAIN:
        return mainBrief(cfg);
      case TaskPage.DAILY:
        return dailyBrief(cfg);
      case TaskPage.POWER:
        return powerBrief(cfg, cat);
      case TaskPage.REDEEM:
        return cfg.redemptionCodes.length === 0
          ? '获取直播和活动的兑换码，一键兑换'
          : ('一键兑换列表里的 ' + cfg.redemptionCodes.length.toString() + ' 个兑换码');
      case TaskPage.CURRENCY_WARS:
        return cwTypeLabel(cfg.currencyWarsType) + ' · ' + cwDifficultyLabel(cfg.currencyWarsDifficulty);
      case TaskPage.DIVERGENT:
        return divergentTypeLabel(cfg.weeklyDivergentType) + ' · 难度 ' + cfg.weeklyDivergentLevel.toString();
      case TaskPage.CHALLENGE:
        return '混沌回忆、虚构叙事、末日幻影';
      case TaskPage.UNKNOWABLE:
        return unknowableBrief(cfg);
      case TaskPage.DREAMLAND:
        return '推剧情、打无尽，做完自动领奖';
      default:
        return '';
    }
  }

  private statusLabel(page: TaskPage): string {
    const cfg = this.store.config;
    if (page === TaskPage.DAILY && !isDue(Cycle.DAY, this.store.stampMillis(StampKeys.DAILY))) {
      return '今日已完成';
    }
    if (page === TaskPage.REDEEM && cfg.redemptionCodes.length > 0) {
      return cfg.redemptionCodes.length.toString() + ' 个待兑换';
    }
    if (page === TaskPage.CURRENCY_WARS && !isDue(Cycle.WEEK, this.store.stampMillis(StampKeys.CURRENCY_WARS))) {
      return '本周已完成';
    }
    if (page === TaskPage.DIVERGENT && !isDue(Cycle.WEEK, this.store.stampMillis(StampKeys.DIVERGENT))) {
      return '本周已完成';
    }
    if (page === TaskPage.CHALLENGE) {
      let done = 0;
      for (let i = 0; i < ALL_CHALLENGE_MODES.length; i++) {
        if (!isDue(Cycle.WEEK, this.store.stampMillis(challengeModeStamp(ALL_CHALLENGE_MODES[i])))) {
          done += 1;
        }
      }
      if (done === ALL_CHALLENGE_MODES.length) return '本周已完成';
      if (done > 0) return '本周已完成 ' + done.toString() + '/' + ALL_CHALLENGE_MODES.length.toString();
    }
    return '';
  }

  private statusTone(page: TaskPage): Tone {
    if (page === TaskPage.REDEEM) {
      return Tone.ACTIVE;
    }
    return Tone.SUCCESS;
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

  @Builder
  private taskRowItem(page: TaskPage) {
    Row({ space: 12 }) {
      IconBadge({ symbol: taskPageIcon(page), tone: Tone.ACTIVE, palette: this.palette })
      Column({ space: 3 }) {
        Row({ space: 6 }) {
          Text(taskPageTitle(page))
            .fontSize(15.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette.onSurface)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          if (page === TaskPage.ROUTINE) {
            ModeTag({ label: '推荐', primary: true, palette: this.palette })
          }
          if (taskPageContains(page, this.store.homeTask)) {
            ModeTag({ label: '首页', primary: false, palette: this.palette })
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        Text(this.briefFor(page))
          .fontSize(12)
          .lineHeight(17)
          .fontColor(this.palette.onSurfaceVariant)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      if (this.statusLabel(page).length > 0) {
        StatusPill({
          label: this.statusLabel(page),
          tone: this.statusTone(page),
          palette: this.palette
        })
      }
      SymbolGlyph(AppSymbols.CHEVRON_RIGHT)
        .fontSize(16)
        .fontColor([this.palette.outline])
    }
    .width('100%')
    .constraintSize({ minHeight: 72 })
    .padding({ left: 16, right: 14, top: 12, bottom: 12 })
    .hoverEffect(HoverEffect.Highlight)
    .onClick(() => {
      this.store.openTaskPage(page);
    })
  }

  @Builder
  private taskBentoTile(page: TaskPage) {
    PanelCard({
      palette: this.palette,
      cardPadding: 16,
      onCardClick: () => {
        this.store.openTaskPage(page);
      }
    }) {
      Row({ space: 10 }) {
        IconBadge({ symbol: taskPageIcon(page), tone: Tone.ACTIVE, palette: this.palette, badgeSize: 40 })
        Blank()
        if (this.statusLabel(page).length > 0) {
          StatusPill({
            label: this.statusLabel(page),
            tone: this.statusTone(page),
            palette: this.palette
          })
        } else {
          SymbolGlyph(AppSymbols.CHEVRON_RIGHT)
            .fontSize(16)
            .fontColor([this.palette.outline])
        }
      }
      .width('100%')
      .margin({ bottom: 12 })

      Row({ space: 6 }) {
        Text(taskPageTitle(page))
          .fontSize(16)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.palette.onSurface)
          .maxLines(1)
        if (page === TaskPage.ROUTINE) {
          ModeTag({ label: '推荐', primary: true, palette: this.palette })
        }
        if (taskPageContains(page, this.store.homeTask)) {
          ModeTag({ label: '首页', primary: false, palette: this.palette })
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Text(this.briefFor(page))
        .fontSize(12.5)
        .lineHeight(18)
        .fontColor(this.palette.onSurfaceVariant)
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .margin({ top: 4 })
        .width('100%')
    }
  }

  @Builder
  private taskSection(pages: TaskPage[]) {
    if (this.winMgr.isWide) {
      Column({ space: 12 }) {
        ForEach(this.pairList(pages), (pair: TaskPage[], rowIdx: number) => {
          Row({ space: 12 }) {
            Column() {
              this.taskBentoTile(pair[0])
            }
            .layoutWeight(1)

            if (pair.length > 1) {
              Column() {
                this.taskBentoTile(pair[1])
              }
              .layoutWeight(1)
            } else {
              Blank()
                .layoutWeight(1)
            }
          }
          .width('100%')
        }, (pair: TaskPage[]) => pair.join('_'))
      }
      .width('100%')
    } else {
      PanelCard({ palette: this.palette, cardPadding: 0 }) {
        ForEach(pages, (page: TaskPage, idx: number) => {
          if (idx > 0) {
            RowDivider({ palette: this.palette })
          }
          this.taskRowItem(page)
        }, (page: TaskPage) => page)
      }
    }
  }

  build() {
    Scroll(this.store.tasksScroller) {
      Column({ space: 10 }) {
        if (this.store.taskBusy) {
          NoticeCard({
            text: '任务运行期间不能更换任务或修改选项。',
            tone: Tone.WARNING,
            palette: this.palette
          })
        }

        SectionHeader({ title: '常用', palette: this.palette })
        this.taskSection(this.commonPages())

        SectionHeader({ title: '每周', note: '周一 4:00 刷新', palette: this.palette })
        this.taskSection(this.weeklyPages())

        SectionHeader({ title: '专项', note: '奖励领完就不用再跑', palette: this.palette })
        this.taskSection(this.specialPages())
      }
      .width('100%')
      .constraintSize({ maxWidth: this.winMgr.isWide ? 960 : 680 })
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
  }
}
