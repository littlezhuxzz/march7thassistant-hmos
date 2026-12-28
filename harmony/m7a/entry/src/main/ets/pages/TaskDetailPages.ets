import { HdsNavDestination, HdsNavDestinationTitleMode, HdsNavigationMenuContentOptions, HdsNavigationMenuItemOptions } from '@kit.UIDesignKit';
import { AppSymbols, ThemePalette, Tone, createSheetMaterial, createTitleBarStyle } from '../model/ThemeModels';
import {
  ALL_CHALLENGE_MODES,
  ALL_INSTANCE_TYPES,
  CW_PRESETS,
  CwPreset,
  CatalogItem,
  ChallengeMode,
  Cycle,
  DEFAULT_INSTANCE_TYPES,
  DEFAULT_TIME_LIMIT_MINUTES,
  GARDEN_OF_PLENTY_TYPES,
  HOME_TASKS,
  StageKind,
  MAX_DIVERGENT_LEVEL,
  MAX_ORNAMENT_DAYS,
  MAX_SCROLL_TIMES,
  MAX_SUPPORTS,
  MAX_TEAM,
  MAX_TIME_LIMIT_MINUTES,
  MAX_UNKNOWABLE_COUNT,
  MAX_UNKNOWABLE_DIFFICULTY,
  MAX_UNKNOWABLE_RESTARTS,
  MAX_UNKNOWABLE_REWRITE_LIMIT,
  MAX_UNKNOWABLE_TEAM,
  StampKeys,
  SupportEntry,
  TaskId,
  TaskPage,
  TeamSlot,
  buildTargetSchemeLabel,
  challengeModeMaxLevel,
  challengeModeStamp,
  challengeModeTask,
  challengeModeTitle,
  cwDifficultyLabel,
  cwInvestmentLabel,
  cwStrategyLabel,
  cwTypeLabel,
  cwUnfinishedLabel,
  dailyBrief,
  dailySummary,
  defaultChallengeTeam1,
  defaultChallengeTeam2,
  defaultChallengeTeam3,
  defaultMemoryOneTeam,
  divergentTypeLabel,
  formatRecordTime,
  instanceMaxBatch,
  instanceTypeName,
  isDue,
  isStepsIdle,
  mainBrief,
  membersEqual,
  minutesLabel,
  parseRedemptionCodes,
  planSizeText,
  plannedSteps,
  powerBrief,
  powerSummary,
  rewardsSummary,
  activitySummary,
  assetsSummary,
  stepsBrief,
  taskIdTitle,
  taskPageTitle,
  teamLabel,
  unknowableBrief,
  unknowableModeLabel,
  weekdayLabel
} from '../model/TaskModels';
import { fetchLatestRedemptionCodes } from '../common/RedemptionFetcher';
import { WindowManager } from '../common/WindowManager';
import { computeLiveSmallLayout, hdsChildOffsetTop } from '../components/WebHostLayer';
import { AppStore, NavRouteName, WebOverlayMode } from '../viewmodel/AppStore';
import {
  ActionStyle,
  BigActionButton,
  CharacterAvatar,
  ExpandableGroup,
  IconBadge,
  MultiChoiceSheet,
  NoticeCard,
  PanelCard,
  RowDivider,
  SectionHeader,
  SegmentedBar,
  SettingRow,
  SingleChoiceSheet,
  StatusPill,
  StepResultList,
  StepperRow,
  SwitchRow,
  TeamPreviewRow
} from '../components/ThemeComponents';

const UNKNOWABLE_TENDENCIES: string[] = ['追击', '终结技', '击破', '持续伤害'];

@ComponentV2
export struct TaskDetailPage {
  @Param rawArg: string = '';
  @Local selectedMode: ChallengeMode = ChallengeMode.FORGOTTEN_HALL;
  @Local sheetOpen: boolean = false;
  @Local sheetKind: string = '';
  @Local selectedCountType: StageKind = StageKind.GOLDEN_CALYX;
  @Local editingSupportIndex: number = -1;
  @Local ownerDraft: string = '';
  @Local codesDraft: string = '';
  @Local fetchingCodes: boolean = false;
  @Local fetchNotice: string = '';
  private store: AppStore = AppStore.getInstance();
  private winMgr: WindowManager = WindowManager.getInstance();
  private scroller: Scroller = new Scroller();

  aboutToAppear(): void {
    const parts = this.rawArg.split('.');
    if (parts.length >= 2) {
      for (let i = 0; i < ALL_CHALLENGE_MODES.length; i++) {
        if (ALL_CHALLENGE_MODES[i] === parts[1]) {
          this.selectedMode = ALL_CHALLENGE_MODES[i];
        }
      }
    }
  }

  private resolvePage(): TaskPage {
    const head = this.rawArg.split('.')[0];
    const pages: TaskPage[] = [
      TaskPage.ROUTINE, TaskPage.MAIN, TaskPage.DAILY, TaskPage.POWER,
      TaskPage.REDEEM, TaskPage.CURRENCY_WARS, TaskPage.DIVERGENT,
      TaskPage.CHALLENGE, TaskPage.UNKNOWABLE, TaskPage.DREAMLAND, TaskPage.REWARDS,
      TaskPage.ACTIVITY, TaskPage.ASSETS
    ];
    for (let i = 0; i < pages.length; i++) {
      if (pages[i] === head) {
        return pages[i];
      }
    }
    return TaskPage.ROUTINE;
  }

  private get palette(): ThemePalette {
    return this.store.palette;
  }

  private topPadding(): number {
    if (this.store.webOverlayMode === WebOverlayMode.LIVE_SMALL) {
      const raw = computeLiveSmallLayout(this.winMgr.widthVp, this.winMgr.topInset, this.winMgr.isWide, this.store.contentOffsetLeft).reservedTop;
      return Math.max(10, raw - hdsChildOffsetTop(this.winMgr));
    }
    return 10;
  }

  private detailMenuOptions(): HdsNavigationMenuContentOptions {
    const page = this.resolvePage();
    const items: HdsNavigationMenuItemOptions[] = [];
    const primary = this.primaryTaskOf(page);
    if (primary !== null && this.canPinToHome(primary)) {
      items.push({
        content: {
          icon: this.store.homeTask === primary ? AppSymbols.CHECK_CIRCLE : AppSymbols.HOME,
          label: this.store.homeTask === primary ? '已设为首页' : '设为首页',
          isEnabled: true,
          action: () => {
            if (this.store.homeTask !== primary) {
              this.store.setHomeTask(primary);
              this.store.showToast('已将「' + taskIdTitle(primary) + '」设为首页任务');
            }
          }
        }
      });
    } else if (page === TaskPage.REDEEM) {
      items.push({
        content: {
          icon: AppSymbols.DOWNLOAD,
          label: '获取最新',
          isEnabled: this.editable() && !this.fetchingCodes,
          action: () => {
            this.handleFetchCodes();
          }
        }
      });
    }
    return { value: items, maxCount: 2 };
  }

  private bottomPadding(): number {
    return 18 + this.winMgr.bottomInset;
  }

  private editable(): boolean {
    return !this.store.taskBusy;
  }

  private openSheet(kind: string): void {
    this.sheetKind = kind;
    this.sheetOpen = true;
  }

  private closeSheet(): void {
    this.sheetOpen = false;
    this.sheetKind = '';
  }

  private primaryTaskOf(page: TaskPage): TaskId | null {
    switch (page) {
      case TaskPage.ROUTINE: return TaskId.ROUTINE;
      case TaskPage.MAIN: return TaskId.MAIN;
      case TaskPage.DAILY: return TaskId.DAILY;
      case TaskPage.POWER: return TaskId.POWER;
      case TaskPage.REDEEM: return TaskId.REDEEM;
      case TaskPage.CURRENCY_WARS: return TaskId.CURRENCY_WARS;
      case TaskPage.DIVERGENT: return TaskId.DIVERGENT;
      case TaskPage.CHALLENGE: return challengeModeTask(this.selectedMode);
      case TaskPage.UNKNOWABLE: return TaskId.UNKNOWABLE;
      case TaskPage.DREAMLAND: return TaskId.DREAMLAND;
      default: return null;
    }
  }

  private loopTaskOf(page: TaskPage): TaskId | null {
    if (page === TaskPage.CURRENCY_WARS) return TaskId.CURRENCY_WARS_LOOP;
    if (page === TaskPage.DIVERGENT) return TaskId.DIVERGENT_LOOP;
    return null;
  }

  private canPinToHome(task: TaskId): boolean {
    return HOME_TASKS.indexOf(task) >= 0;
  }

  private async handleFetchCodes(): Promise<void> {
    if (this.fetchingCodes) {
      return;
    }
    this.fetchingCodes = true;
    this.fetchNotice = '';
    const outcome = await fetchLatestRedemptionCodes(this.store.filesDir);
    this.fetchingCodes = false;
    if (outcome.ok) {
      const added = this.store.config.mergeFetchedCodes(outcome.codes);
      this.store.notifyConfigChanged();
      if (outcome.bundled) {
        this.fetchNotice = added > 0
          ? ('网络不可达，已从内置清单补充 ' + added.toString() + ' 个兑换码')
          : '网络不可达，内置清单没有新的可用兑换码';
      } else {
        this.fetchNotice = added > 0
          ? ('已获取并新增 ' + added.toString() + ' 个兑换码')
          : '已经是最新，没有新的可用兑换码';
      }
      this.store.showToast(this.fetchNotice);
    } else {
      this.fetchNotice = '获取失败：' + outcome.error;
      this.store.showToast('获取兑换码失败');
    }
  }

  private sheetTitle(): string {
    switch (this.sheetKind) {
      case 'instanceType': return '选择副本类型';
      case 'instanceName': return instanceTypeName(this.store.config.instanceType);
      case 'echoInstance': return '选择历战余响关卡';
      case 'echoDay': return '历战余响开始日';
      case 'relicDay': return '每周遗器清理日';
      case 'buildScheme': return '培养目标识别方式';
      case 'supportsMulti': return '选择支援角色';
      case 'supportOwner': return '填写好友备注名';
      case 'challengeCountType': return '选择单次挑战次数';
      case 'gardenType': return '花藏繁生目标类型';
      case 'cwType': return '货币战争模式';
      case 'cwDiff': return '货币战争职级难度';
      case 'cwStrategy': return '货币战争策略';
      case 'cwInvest': return '货币战争投资倾向';
      case 'cwUnfinished': return '未完成对局处理';
      case 'divType': return '差分宇宙模式';
      case 'challengeRange': return challengeModeTitle(this.selectedMode) + '关卡范围';
      case 'unkMode': return '不可知域模式';
      case 'unkTendency': return '不可知域倾向';
      case 'redeemEdit': return '编辑兑换码';
      case 'redeemUsed': return '已使用的国服兑换码';
      default: return '';
    }
  }

  private singleItems(): CatalogItem[] {
    const cfg = this.store.config;
    const cat = this.store.catalog;
    if (this.sheetKind === 'instanceType') {
      return DEFAULT_INSTANCE_TYPES.map((t: StageKind) => new CatalogItem(t, instanceTypeName(t)));
    }
    if (this.sheetKind === 'instanceName') {
      return cat.getInstances(cfg.instanceType);
    }
    if (this.sheetKind === 'echoInstance') {
      return cat.getInstances(StageKind.ECHO);
    }
    if (this.sheetKind === 'echoDay' || this.sheetKind === 'relicDay') {
      const days: CatalogItem[] = [];
      for (let d = 1; d <= 7; d++) {
        days.push(new CatalogItem(d.toString(), weekdayLabel(d), d === 1 ? '周一刷新后即可执行' : '每周' + weekdayLabel(d) + '起执行'));
      }
      return days;
    }
    if (this.sheetKind === 'buildScheme') {
      return [
        new CatalogItem('instance', '副本名称识别', '通过培养目标界面显示的副本名称匹配'),
        new CatalogItem('drop', '掉落物识别', '通过材料掉落物图标辅助识别')
      ];
    }
    if (this.sheetKind === 'gardenType') {
      return GARDEN_OF_PLENTY_TYPES.map((t: StageKind) => new CatalogItem(t, instanceTypeName(t)));
    }
    if (this.sheetKind === 'cwType') {
      return [
        new CatalogItem('overclock', '超频博弈', '单局节奏更快，适合刷周积分和晋升点'),
        new CatalogItem('normal', '标准博弈', '完整对局流程，适合冲刺最高职级')
      ];
    }
    if (this.sheetKind === 'cwDiff') {
      return [
        new CatalogItem('lowest', '最低职级', '稳妥通关，适合挂机刷周积分'),
        new CatalogItem('promotion_cap', '晋升点封顶档', '兼顾晋升点收益与稳定性'),
        new CatalogItem('current', '当前职级', '按当前职级匹配挑战'),
        new CatalogItem('highest', '最高职级', '挑战已解锁的最高职级')
      ];
    }
    if (this.sheetKind === 'cwStrategy') {
      return [
        new CatalogItem('default', '默认', '通用策略'),
        new CatalogItem('s2_anaxa_high', '连击那刻夏', '适合晋升点与高职级'),
        new CatalogItem('s2_anaxa_a820', '那刻夏（A820）', '进阶变体策略')
      ];
    }
    if (this.sheetKind === 'cwInvest') {
      return [
        new CatalogItem('strategy', '策略优先', '优先保证通关阵容成型'),
        new CatalogItem('catalog', '图鉴优先', '优先收集尚未解锁的图鉴项')
      ];
    }
    if (this.sheetKind === 'cwUnfinished') {
      return [
        new CatalogItem('restart', '结算后重新开局', '发现未完成对局时先结算再开始新局'),
        new CatalogItem('resume', '继续进度', '接着上次未完成的进度继续')
      ];
    }
    if (this.sheetKind === 'divType') {
      return [
        new CatalogItem('cycle', '周期演算', '适合每周积分与固定周常'),
        new CatalogItem('normal', '常规演算', '常规挑战模式')
      ];
    }
    if (this.sheetKind === 'unkMode') {
      return [
        new CatalogItem('分形档案', '分形档案', '可自定义难题等级与挑战次数'),
        new CatalogItem('庸众集', '庸众集', '按顺序挑战六关')
      ];
    }
    if (this.sheetKind === 'unkTendency') {
      return UNKNOWABLE_TENDENCIES.map((t: string) => new CatalogItem(t, t));
    }
    if (this.sheetKind === 'challengeRange') {
      const maxLv = challengeModeMaxLevel(this.selectedMode);
      const out: CatalogItem[] = [];
      for (let start = 1; start <= maxLv; start++) {
        out.push(new CatalogItem(
          start.toString() + '-' + maxLv.toString(),
          '第 ' + start.toString() + ' 关 – 第 ' + maxLv.toString() + ' 关',
          start === maxLv ? '只打最后一关' : ('共 ' + (maxLv - start + 1).toString() + ' 关')
        ));
      }
      return out;
    }
    return [];
  }

  private singleSelectedId(): string {
    const cfg = this.store.config;
    const cat = this.store.catalog;
    switch (this.sheetKind) {
      case 'instanceType': return cfg.instanceType;
      case 'instanceName': return cfg.instanceName(cfg.instanceType, cat);
      case 'echoInstance': return cfg.instanceName(StageKind.ECHO, cat);
      case 'echoDay': return cfg.echoStartDay.toString();
      case 'relicDay': return cfg.relicWeeklyDay.toString();
      case 'buildScheme': return cfg.buildTargetScheme;
      case 'gardenType': return cfg.activityGardenOfPlentyType;
      case 'cwType': return cfg.currencyWarsType;
      case 'cwDiff': return cfg.currencyWarsDifficulty;
      case 'cwStrategy': return cfg.currencyWarsStrategy;
      case 'cwInvest': return cfg.currencyWarsInvestment;
      case 'cwUnfinished': return cfg.currencyWarsUnfinished;
      case 'divType': return cfg.weeklyDivergentType;
      case 'unkMode': return cfg.unknowableMode;
      case 'unkTendency': return cfg.unknowableTendency;
      case 'challengeRange':
        return cfg.challengeLevelStart(this.selectedMode).toString() + '-' + cfg.challengeLevelEnd(this.selectedMode).toString();
      default: return '';
    }
  }

  private handleSingleSelect(id: string): void {
    const cfg = this.store.config;
    if (this.sheetKind === 'instanceType') {
      for (let i = 0; i < DEFAULT_INSTANCE_TYPES.length; i++) {
        if (DEFAULT_INSTANCE_TYPES[i] === id) {
          cfg.instanceType = DEFAULT_INSTANCE_TYPES[i];
        }
      }
    } else if (this.sheetKind === 'instanceName') {
      cfg.setInstanceName(cfg.instanceType, id);
    } else if (this.sheetKind === 'echoInstance') {
      cfg.setInstanceName(StageKind.ECHO, id);
    } else if (this.sheetKind === 'echoDay') {
      cfg.echoStartDay = Math.max(1, Math.min(7, Number(id) || 1));
    } else if (this.sheetKind === 'relicDay') {
      cfg.relicWeeklyDay = Math.max(1, Math.min(7, Number(id) || 1));
    } else if (this.sheetKind === 'buildScheme') {
      cfg.buildTargetScheme = id;
    } else if (this.sheetKind === 'gardenType') {
      cfg.activityGardenOfPlentyType = id === StageKind.CRIMSON_CALYX ? StageKind.CRIMSON_CALYX : StageKind.GOLDEN_CALYX;
    } else if (this.sheetKind === 'cwType') {
      cfg.currencyWarsType = id;
    } else if (this.sheetKind === 'cwDiff') {
      cfg.currencyWarsDifficulty = id;
    } else if (this.sheetKind === 'cwStrategy') {
      cfg.currencyWarsStrategy = id;
    } else if (this.sheetKind === 'cwInvest') {
      cfg.currencyWarsInvestment = id;
    } else if (this.sheetKind === 'cwUnfinished') {
      cfg.currencyWarsUnfinished = id;
    } else if (this.sheetKind === 'divType') {
      cfg.weeklyDivergentType = id;
    } else if (this.sheetKind === 'unkMode') {
      cfg.unknowableMode = id;
    } else if (this.sheetKind === 'unkTendency') {
      cfg.unknowableTendency = id;
    } else if (this.sheetKind === 'challengeRange') {
      const parts = id.split('-');
      if (parts.length === 2) {
        const a = Number(parts[0]) || 1;
        const z = Number(parts[1]) || challengeModeMaxLevel(this.selectedMode);
        cfg.setChallengeLevels(this.selectedMode, a, z);
      }
    }
    this.store.notifyConfigChanged();
    this.closeSheet();
  }

  private isChallengeExample(mode: ChallengeMode, index: number): boolean {
    const team = this.store.config.getTeam(new TeamSlot(mode, index));
    if (index === 1) return membersEqual(team, defaultChallengeTeam1());
    if (index === 2) return membersEqual(team, defaultChallengeTeam2());
    return membersEqual(team, defaultChallengeTeam3());
  }

  private confirmToggleOn(title: string, body: string, applyFn: () => void): void {
    this.store.requestConfirm(title, body, () => {
      applyFn();
      this.store.notifyConfigChanged();
    });
  }

  // ------------------------------------------------------------------
  // Individual TaskPage body builders
  // ------------------------------------------------------------------

  @Builder
  private partToggleRow(
    title: string,
    summary: string,
    icon: Resource,
    checked: boolean,
    targetPage: TaskPage,
    onToggle: (v: boolean) => void,
    pill: string = ''
  ) {
    Row({ space: 10 }) {
      IconBadge({ symbol: icon, tone: checked ? Tone.ACTIVE : Tone.NEUTRAL, palette: this.palette, badgeSize: 38 })
      Column({ space: 2 }) {
        Row({ space: 6 }) {
          Text(title)
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette.onSurface)
          if (pill.length > 0) {
            StatusPill({ label: pill, tone: Tone.SUCCESS, palette: this.palette })
          }
        }
        Text(summary)
          .fontSize(12)
          .fontColor(this.palette.onSurfaceVariant)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
      .onClick(() => this.store.openTaskPage(targetPage))

      Row({ space: 6 }) {
        Toggle({ type: ToggleType.Switch, isOn: checked })
          .selectedColor(this.palette.primary)
          .enabled(this.editable())
          .onChange((isOn: boolean) => {
            if (isOn !== checked) {
              onToggle(isOn);
              this.store.notifyConfigChanged();
            }
          })

        SymbolGlyph(AppSymbols.CHEVRON_RIGHT)
          .fontSize(15)
          .fontColor([this.palette.outline])
          .padding({ left: 2, top: 8, bottom: 8 })
          .onClick(() => this.store.openTaskPage(targetPage))
      }
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .constraintSize({ minHeight: 66 })
    .padding({ left: 16, right: 16, top: 10, bottom: 10 })
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  private buildRoutineBody() {
    NoticeCard({
      text: stepsBrief(plannedSteps(TaskId.ROUTINE, this.store.config)),
      tone: Tone.NEUTRAL,
      palette: this.palette
    })

    SectionHeader({ title: '包含的内容', note: '点文字进入详细设置', palette: this.palette })
    PanelCard({ palette: this.palette, cardPadding: 0 }) {
      this.partToggleRow('领取奖励', rewardsSummary(this.store.config), AppSymbols.GIFT,
        this.store.config.rewardEnable, TaskPage.REWARDS, (v: boolean) => { this.store.config.rewardEnable = v; })
      RowDivider({ palette: this.palette })
      this.partToggleRow('清体力', powerSummary(this.store.config, this.store.catalog), AppSymbols.BOLT,
        this.store.config.powerEnable, TaskPage.POWER, (v: boolean) => { this.store.config.powerEnable = v; })
      RowDivider({ palette: this.palette })
      this.partToggleRow('每日实训', dailySummary(this.store.config), AppSymbols.CALENDAR,
        this.store.config.dailyEnable, TaskPage.DAILY, (v: boolean) => { this.store.config.dailyEnable = v; },
        !isDue(Cycle.DAY, this.store.stampMillis(StampKeys.DAILY)) ? '今日已完成' : '')
      RowDivider({ palette: this.palette })
      this.partToggleRow('活动', activitySummary(this.store.config), AppSymbols.SPARKLE,
        this.store.config.activityEnable, TaskPage.ACTIVITY, (v: boolean) => { this.store.config.activityEnable = v; })
    }

    SectionHeader({ title: '执行顺序', palette: this.palette })
    PanelCard({ palette: this.palette }) {
      StepResultList({ steps: plannedSteps(TaskId.ROUTINE, this.store.config), palette: this.palette })
    }
  }

  @Builder
  private buildMainBody() {
    NoticeCard({
      text: mainBrief(this.store.config),
      tone: Tone.NEUTRAL,
      palette: this.palette
    })

    SectionHeader({ title: '日常', palette: this.palette })
    PanelCard({ palette: this.palette, cardPadding: 0 }) {
      this.partToggleRow('领取奖励', rewardsSummary(this.store.config), AppSymbols.GIFT,
        this.store.config.rewardEnable, TaskPage.REWARDS, (v: boolean) => { this.store.config.rewardEnable = v; })
      RowDivider({ palette: this.palette })
      this.partToggleRow('清体力', powerSummary(this.store.config, this.store.catalog), AppSymbols.BOLT,
        this.store.config.powerEnable, TaskPage.POWER, (v: boolean) => { this.store.config.powerEnable = v; })
      RowDivider({ palette: this.palette })
      this.partToggleRow('每日实训', dailySummary(this.store.config), AppSymbols.CALENDAR,
        this.store.config.dailyEnable, TaskPage.DAILY, (v: boolean) => { this.store.config.dailyEnable = v; },
        !isDue(Cycle.DAY, this.store.stampMillis(StampKeys.DAILY)) ? '今日已完成' : '')
      RowDivider({ palette: this.palette })
      this.partToggleRow('活动', activitySummary(this.store.config), AppSymbols.SPARKLE,
        this.store.config.activityEnable, TaskPage.ACTIVITY, (v: boolean) => { this.store.config.activityEnable = v; })
    }

    SectionHeader({ title: '周常', note: '周一 4:00 刷新', palette: this.palette })
    PanelCard({ palette: this.palette, cardPadding: 0 }) {
      this.partToggleRow('货币战争',
        cwTypeLabel(this.store.config.currencyWarsType) + ' · ' + cwDifficultyLabel(this.store.config.currencyWarsDifficulty),
        AppSymbols.COINS, this.store.config.currencyWarsEnable, TaskPage.CURRENCY_WARS,
        (v: boolean) => { this.store.config.currencyWarsEnable = v; },
        !isDue(Cycle.WEEK, this.store.stampMillis(StampKeys.CURRENCY_WARS)) ? '本周已完成' : '')
      RowDivider({ palette: this.palette })
      this.partToggleRow('差分宇宙',
        divergentTypeLabel(this.store.config.weeklyDivergentType) + ' · 难度 ' + this.store.config.weeklyDivergentLevel.toString(),
        AppSymbols.PLANET, this.store.config.weeklyDivergentEnable, TaskPage.DIVERGENT,
        (v: boolean) => { this.store.config.weeklyDivergentEnable = v; },
        !isDue(Cycle.WEEK, this.store.stampMillis(StampKeys.DIVERGENT)) ? '本周已完成' : '')
      RowDivider({ palette: this.palette })
      this.partToggleRow('混沌回忆', '逐光捡金', AppSymbols.TROPHY,
        this.store.config.forgottenHallEnable, TaskPage.CHALLENGE,
        (v: boolean) => { this.store.config.forgottenHallEnable = v; },
        !isDue(Cycle.WEEK, this.store.stampMillis(StampKeys.FORGOTTEN_HALL)) ? '本周已完成' : '')
      RowDivider({ palette: this.palette })
      this.partToggleRow('虚构叙事', '逐光捡金', AppSymbols.TROPHY,
        this.store.config.pureFictionEnable, TaskPage.CHALLENGE,
        (v: boolean) => { this.store.config.pureFictionEnable = v; },
        !isDue(Cycle.WEEK, this.store.stampMillis(StampKeys.PURE_FICTION)) ? '本周已完成' : '')
      RowDivider({ palette: this.palette })
      this.partToggleRow('末日幻影', '逐光捡金', AppSymbols.TROPHY,
        this.store.config.apocalypticEnable, TaskPage.CHALLENGE,
        (v: boolean) => { this.store.config.apocalypticEnable = v; },
        !isDue(Cycle.WEEK, this.store.stampMillis(StampKeys.APOCALYPTIC)) ? '本周已完成' : '')
    }

    SectionHeader({ title: '月常', note: '每月 1 日 4:00 刷新', palette: this.palette })
    PanelCard({ palette: this.palette, cardPadding: 0 }) {
      this.partToggleRow('资产管理', assetsSummary(this.store.config), AppSymbols.BAG,
        this.store.config.assetManagerEnable, TaskPage.ASSETS,
        (v: boolean) => { this.store.config.assetManagerEnable = v; })
    }

    SectionHeader({ title: '执行顺序', palette: this.palette })
    PanelCard({ palette: this.palette }) {
      StepResultList({ steps: plannedSteps(TaskId.MAIN, this.store.config), palette: this.palette })
    }
  }

  @Builder
  private buildDailyBody() {
    NoticeCard({ text: dailyBrief(this.store.config), tone: Tone.NEUTRAL, palette: this.palette })
    PanelCard({ palette: this.palette, cardPadding: 0 }) {
      SettingRow({
        title: '上次完成',
        summary: formatRecordTime(this.store.stampMillis(StampKeys.DAILY)),
        icon: AppSymbols.CLOCK,
        iconTone: !isDue(Cycle.DAY, this.store.stampMillis(StampKeys.DAILY)) ? Tone.SUCCESS : Tone.NEUTRAL,
        palette: this.palette
      })
      RowDivider({ palette: this.palette })
      SwitchRow({
        title: '补做每日实训',
        summary: '活跃度未满 500 时，自动补做日常小任务',
        checked: this.store.config.dailyEnable,
        rowEnabled: this.editable(),
        palette: this.palette,
        onChange: (v: boolean) => {
          this.store.config.dailyEnable = v;
          this.store.notifyConfigChanged();
        }
      })
      RowDivider({ palette: this.palette })
      SwitchRow({
        title: '合成材料',
        summary: '通过万能合成机完成「合成消耗品/材料」实训',
        checked: this.store.config.synthesis,
        rowEnabled: this.editable() && this.store.config.dailyEnable,
        palette: this.palette,
        onChange: (v: boolean) => {
          this.store.config.synthesis = v;
          this.store.notifyConfigChanged();
        }
      })
      RowDivider({ palette: this.palette })
      SwitchRow({
        title: '用「回忆一」补做',
        summary: '需要完成指定战斗/击破任务时进入混沌回忆一',
        checked: this.store.config.memoryOneEnable,
        rowEnabled: this.editable() && this.store.config.dailyEnable,
        palette: this.palette,
        onChange: (v: boolean) => {
          this.store.config.memoryOneEnable = v;
          this.store.notifyConfigChanged();
        }
      })
      if (this.store.config.memoryOneEnable) {
        RowDivider({ palette: this.palette })
        SettingRow({
          title: '回忆一配队',
          summary: membersEqual(this.store.config.memoryOneTeam, defaultMemoryOneTeam())
            ? '当前为示例队伍，请点按改成自己的角色'
            : ('共 ' + this.store.config.memoryOneTeam.length.toString() + ' 名角色，点按编辑'),
          showChevron: true,
          rowEnabled: this.editable(),
          palette: this.palette,
          onRowClick: () => this.store.pushRoute(NavRouteName.TEAM_EDITOR, 'MEMORY_ONE')
        }) {
          TeamPreviewRow({ team: this.store.config.memoryOneTeam, palette: this.palette })
        }
      }
    }
  }

  @Builder
  private buildPowerBody() {
    NoticeCard({
      text: powerBrief(this.store.config, this.store.catalog),
      tone: Tone.NEUTRAL,
      palette: this.palette
    })

    SectionHeader({ title: '主流程', palette: this.palette })
    PanelCard({ palette: this.palette, cardPadding: 0 }) {
      SwitchRow({
        title: '启用清体力',
        summary: '在日常与完整运行中自动消耗开拓力',
        checked: this.store.config.powerEnable,
        rowEnabled: this.editable(),
        palette: this.palette,
        onChange: (v: boolean) => {
          this.store.config.powerEnable = v;
          this.store.notifyConfigChanged();
        }
      })
      RowDivider({ palette: this.palette })
      SettingRow({
        title: '体力计划',
        valueText: this.store.config.powerPlan.length === 0 ? '未添加' : planSizeText(this.store.config.powerPlan),
        summary: '按顺序最多排队 8 个副本，刷完后再执行培养目标或默认副本',
        icon: AppSymbols.TASKS,
        showChevron: true,
        rowEnabled: this.editable(),
        palette: this.palette,
        onRowClick: () => this.store.pushRoute(NavRouteName.POWER_PLAN)
      })
    }

    SectionHeader({ title: '培养目标与默认副本', palette: this.palette })
    PanelCard({ palette: this.palette, cardPadding: 0 }) {
      SwitchRow({
        title: '按培养目标刷副本',
        summary: '自动识别游戏内「培养目标」推荐的材料副本',
        checked: this.store.config.buildTarget,
        rowEnabled: this.editable(),
        palette: this.palette,
        onChange: (v: boolean) => {
          this.store.config.buildTarget = v;
          this.store.notifyConfigChanged();
        }
      })
      if (this.store.config.buildTarget) {
        RowDivider({ palette: this.palette })
        SettingRow({
          title: '识别方式',
          valueText: buildTargetSchemeLabel(this.store.config.buildTargetScheme),
          showChevron: true,
          rowEnabled: this.editable(),
          palette: this.palette,
          onRowClick: () => this.openSheet('buildScheme')
        })
        RowDivider({ palette: this.palette })
        SwitchRow({
          title: '仅剩隧洞/饰品时改刷默认副本',
          summary: '培养目标只剩下遗器类时回退到下方指定副本',
          checked: this.store.config.targetFallback,
          rowEnabled: this.editable(),
          palette: this.palette,
          onChange: (v: boolean) => {
            this.store.config.targetFallback = v;
            this.store.notifyConfigChanged();
          }
        })
        RowDivider({ palette: this.palette })
        StepperRow({
          title: '每周刷饰品天数',
          summary: '设为 0 则不优先安排饰品提取',
          value: this.store.config.ornamentDays,
          minVal: 0,
          maxVal: MAX_ORNAMENT_DAYS,
          rowEnabled: this.editable(),
          palette: this.palette,
          onChange: (v: number) => {
            this.store.config.ornamentDays = v;
            this.store.notifyConfigChanged();
          }
        })
      }
      RowDivider({ palette: this.palette })
      SettingRow({
        title: '默认副本类型',
        valueText: instanceTypeName(this.store.config.instanceType),
        showChevron: true,
        rowEnabled: this.editable(),
        palette: this.palette,
        onRowClick: () => this.openSheet('instanceType')
      })
      RowDivider({ palette: this.palette })
      SettingRow({
        title: '默认副本关卡',
        valueText: this.store.catalog.instanceLabel(
          this.store.config.instanceType,
          this.store.config.instanceName(this.store.config.instanceType, this.store.catalog)
        ),
        showChevron: true,
        rowEnabled: this.editable(),
        palette: this.palette,
        onRowClick: () => this.openSheet('instanceName')
      })
    }

    SectionHeader({ title: '补充体力', palette: this.palette })
    PanelCard({ palette: this.palette, cardPadding: 0 }) {
      SwitchRow({
        title: '使用后备开拓力',
        summary: '开拓力不足时自动从后备开拓力补充',
        checked: this.store.config.reserve,
        rowEnabled: this.editable(),
        palette: this.palette,
        onChange: (v: boolean) => {
          this.store.config.reserve = v;
          this.store.notifyConfigChanged();
        }
      })
      RowDivider({ palette: this.palette })
      SwitchRow({
        title: '使用燃料',
        summary: '开拓力不足时消耗背包中的燃料',
        checked: this.store.config.fuel,
        rowEnabled: this.editable(),
        palette: this.palette,
        onChange: (v: boolean) => {
          if (v) {
            this.confirmToggleOn('确定要允许使用燃料吗？', '开启后清体力时可能会消耗背包内的燃料，请确认确实需要。', () => {
              this.store.config.fuel = true;
            });
          } else {
            this.store.config.fuel = false;
            this.store.notifyConfigChanged();
          }
        }
      })
      if (this.store.config.fuel) {
        RowDivider({ palette: this.palette })
        SwitchRow({
          title: '优先使用沉浸器/助燃券',
          summary: '在支持使用券的副本优先消耗券',
          checked: this.store.config.preferFuelTickets,
          rowEnabled: this.editable(),
          palette: this.palette,
          onChange: (v: boolean) => {
            this.store.config.preferFuelTickets = v;
            this.store.notifyConfigChanged();
          }
        })
      }
    }

    SectionHeader({ title: '每周顺便做', note: '周一 4:00 刷新', palette: this.palette })
    PanelCard({ palette: this.palette, cardPadding: 0 }) {
      SwitchRow({
        title: '历战余响',
        summary: '上次完成：' + formatRecordTime(this.store.stampMillis(StampKeys.ECHO)),
        checked: this.store.config.echoEnable,
        rowEnabled: this.editable(),
        palette: this.palette,
        onChange: (v: boolean) => {
          this.store.config.echoEnable = v;
          this.store.notifyConfigChanged();
        }
      })
      if (this.store.config.echoEnable) {
        RowDivider({ palette: this.palette })
        SettingRow({
          title: '历战余响关卡',
          valueText: this.store.config.instanceName(StageKind.ECHO, this.store.catalog),
          showChevron: true,
          rowEnabled: this.editable(),
          palette: this.palette,
          onRowClick: () => this.openSheet('echoInstance')
        })
        RowDivider({ palette: this.palette })
        SettingRow({
          title: '开始执行日',
          valueText: weekdayLabel(this.store.config.echoStartDay),
          showChevron: true,
          rowEnabled: this.editable(),
          palette: this.palette,
          onRowClick: () => this.openSheet('echoDay')
        })
      }
      RowDivider({ palette: this.palette })
      SwitchRow({
        title: '每周遗器清理',
        summary: '上次完成：' + formatRecordTime(this.store.stampMillis(StampKeys.RELIC)),
        checked: this.store.config.relicWeeklyEnable,
        rowEnabled: this.editable(),
        palette: this.palette,
        onChange: (v: boolean) => {
          if (v) {
            this.confirmToggleOn('确定要启用每周遗器清理吗？', '该功能会自动分解未锁定的低星遗器，建议先在游戏内锁好要留的遗器。', () => {
              this.store.config.relicWeeklyEnable = true;
            });
          } else {
            this.store.config.relicWeeklyEnable = false;
            this.store.notifyConfigChanged();
          }
        }
      })
      if (this.store.config.relicWeeklyEnable) {
        RowDivider({ palette: this.palette })
        SettingRow({
          title: '清理执行日',
          valueText: weekdayLabel(this.store.config.relicWeeklyDay),
          showChevron: true,
          rowEnabled: this.editable(),
          palette: this.palette,
          onRowClick: () => this.openSheet('relicDay')
        })
        RowDivider({ palette: this.palette })
        SwitchRow({
          title: '智能弃置五星遗器',
          summary: '按预设规则自动标记不理想副词条的五星遗器',
          checked: this.store.config.relicWeeklySmartDiscard,
          rowEnabled: this.editable(),
          palette: this.palette,
          onChange: (v: boolean) => {
            if (v) {
              this.confirmToggleOn('确定开启智能弃置五星遗器吗？', '智能弃置会影响未锁定的五星遗器，请谨慎确认。', () => {
                this.store.config.relicWeeklySmartDiscard = true;
              });
            } else {
              this.store.config.relicWeeklySmartDiscard = false;
              this.store.notifyConfigChanged();
            }
          }
        })
      }
    }

    ExpandableGroup({
      title: '更多清体力设置',
      summary: '指定队伍、好友支援、挑战次数、自动战斗与背包清理',
      icon: AppSymbols.SLIDERS,
      palette: this.palette
    }) {
      SwitchRow({
        title: '进副本前切换队伍',
        checked: this.store.config.teamEnable,
        rowEnabled: this.editable(),
        palette: this.palette,
        onChange: (v: boolean) => {
          this.store.config.teamEnable = v;
          this.store.notifyConfigChanged();
        }
      })
      if (this.store.config.teamEnable) {
        RowDivider({ palette: this.palette })
        StepperRow({
          title: '默认队伍编号',
          value: this.store.config.teamNumber,
          minVal: 1,
          maxVal: MAX_TEAM,
          rowEnabled: this.editable(),
          palette: this.palette,
          onChange: (v: number) => {
            this.store.config.teamNumber = v;
            this.store.notifyConfigChanged();
          }
        })
        RowDivider({ palette: this.palette })
        SettingRow({
          title: '指定队伍规则',
          valueText: this.store.config.teamRules.length === 0 ? '未设置' : (this.store.config.teamRules.length.toString() + ' 条规则'),
          summary: '为特定副本单独指定使用的队伍编号',
          showChevron: true,
          rowEnabled: this.editable(),
          palette: this.palette,
          onRowClick: () => this.store.pushRoute(NavRouteName.TEAM_RULES)
        })
      }
      RowDivider({ palette: this.palette })
      SwitchRow({
        title: '使用好友支援角色',
        summary: '选满支援后会自动从好友列表借人',
        checked: this.store.config.borrowEnable,
        rowEnabled: this.editable(),
        palette: this.palette,
        onChange: (v: boolean) => {
          this.store.config.borrowEnable = v;
          this.store.notifyConfigChanged();
        }
      })
      if (this.store.config.borrowEnable) {
        RowDivider({ palette: this.palette })
        SettingRow({
          title: '支援角色列表',
          valueText: this.store.config.supports.length === 0
            ? '未选择角色'
            : ('已选 ' + this.store.config.supports.length.toString() + ' / ' + MAX_SUPPORTS.toString()),
          showChevron: true,
          rowEnabled: this.editable(),
          palette: this.palette,
          onRowClick: () => this.openSheet('supportsMulti')
        })
        ForEach(this.store.config.supports, (sup: SupportEntry, idx: number) => {
          Row({ space: 10 }) {
            CharacterAvatar({
              characterKey: sup.key,
              displayName: this.store.catalog.characterName(sup.key),
              avatarSize: 32,
              palette: this.palette
            })
            Column({ space: 1 }) {
              Text(this.store.catalog.characterName(sup.key))
                .fontSize(14)
                .fontColor(this.palette.onSurface)
              Text(sup.owner.length > 0 ? ('好友：' + sup.owner) : '点按可填好友备注名')
                .fontSize(11.5)
                .fontColor(this.palette.onSurfaceVariant)
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)
            .onClick(() => {
              this.editingSupportIndex = idx;
              this.ownerDraft = sup.owner;
              this.openSheet('supportOwner');
            })
            Button() {
              SymbolGlyph(AppSymbols.TRASH).fontSize(15).fontColor([this.palette.error])
            }
            .type(ButtonType.Circle)
            .width(32)
            .height(32)
            .backgroundColor(Color.Transparent)
            .onClick(() => {
              const next: SupportEntry[] = [];
              for (let i = 0; i < this.store.config.supports.length; i++) {
                if (i !== idx) next.push(this.store.config.supports[i]);
              }
              this.store.config.supports = next;
              this.store.notifyConfigChanged();
            })
          }
          .width('100%')
          .padding({ left: 20, right: 12, top: 6, bottom: 6 })
        }, (sup: SupportEntry, idx: number) => sup.key + '_' + idx.toString())
        RowDivider({ palette: this.palette })
        SwitchRow({
          title: '每次都重新选支援',
          summary: '关闭时仅在队伍需要时借用',
          checked: this.store.config.borrowAlways,
          rowEnabled: this.editable(),
          palette: this.palette,
          onChange: (v: boolean) => {
            this.store.config.borrowAlways = v;
            this.store.notifyConfigChanged();
          }
        })
        RowDivider({ palette: this.palette })
        StepperRow({
          title: '支援列表最大翻页次数',
          value: this.store.config.borrowScrollTimes,
          minVal: 1,
          maxVal: MAX_SCROLL_TIMES,
          rowEnabled: this.editable(),
          palette: this.palette,
          onChange: (v: number) => {
            this.store.config.borrowScrollTimes = v;
            this.store.notifyConfigChanged();
          }
        })
      }
      RowDivider({ palette: this.palette })
      SwitchRow({
        title: '进副本前先传送',
        summary: '避免从特殊地图直接打开书本导致识别偏差',
        checked: this.store.config.teleportFirst,
        rowEnabled: this.editable(),
        palette: this.palette,
        onChange: (v: boolean) => {
          this.store.config.teleportFirst = v;
          this.store.notifyConfigChanged();
        }
      })
      RowDivider({ palette: this.palette })
      SwitchRow({
        title: '遗器背包满时自动清理',
        checked: this.store.config.relicCleanup,
        rowEnabled: this.editable(),
        palette: this.palette,
        onChange: (v: boolean) => {
          if (v) {
            this.confirmToggleOn('确定启用背包满自动清理吗？', '触发时会分解未锁定的四星及以下遗器。', () => {
              this.store.config.relicCleanup = true;
            });
          } else {
            this.store.config.relicCleanup = false;
            this.store.notifyConfigChanged();
          }
        }
      })
      RowDivider({ palette: this.palette })
      SettingRow({
        title: '各类型单次挑战次数',
        summary: '按副本类型设置一次连刷上限',
        showChevron: true,
        rowEnabled: this.editable(),
        palette: this.palette,
        onRowClick: () => this.openSheet('challengeCountType')
      })
      RowDivider({ palette: this.palette })
      SwitchRow({
        title: '检测并开启自动战斗',
        summary: '进入战斗后确保自动战斗处于开启状态',
        checked: this.store.config.autoBattle,
        rowEnabled: this.editable(),
        palette: this.palette,
        onChange: (v: boolean) => {
          this.store.config.autoBattle = v;
          this.store.notifyConfigChanged();
        }
      })
    }
  }

  @Builder
  private buildRedeemBody() {
    NoticeCard({
      text: this.store.config.redemptionCodes.length === 0
        ? '点击「获取最新兑换码」从官方列表更新，或手动粘贴兑换码。'
        : ('待兑换 ' + this.store.config.redemptionCodes.length.toString() + ' 个兑换码，运行后会自动跳过已使用过的码。'),
      tone: Tone.NEUTRAL,
      palette: this.palette
    })

    if (this.fetchNotice.length > 0) {
      NoticeCard({ text: this.fetchNotice, tone: Tone.ACTIVE, palette: this.palette })
    }

    PanelCard({ palette: this.palette, cardPadding: 0 }) {
      SettingRow({
        title: this.fetchingCodes ? '正在获取最新兑换码…' : '获取最新兑换码',
        summary: '自动过滤过期项和国际服兑换码，并排除已兑换记录',
        icon: AppSymbols.DOWNLOAD,
        rowEnabled: this.editable() && !this.fetchingCodes,
        palette: this.palette,
        onRowClick: () => {
          this.handleFetchCodes();
        }
      })
      RowDivider({ palette: this.palette })
      SettingRow({
        title: '编辑待兑换列表',
        valueText: this.store.config.redemptionCodes.length === 0
          ? '空'
          : (this.store.config.redemptionCodes.length.toString() + ' 个'),
        summary: this.store.config.redemptionCodes.length === 0
          ? '支持换行、逗号或空格分隔'
          : this.store.config.redemptionCodes.join('、'),
        summaryMaxLines: 4,
        showChevron: true,
        rowEnabled: this.editable(),
        palette: this.palette,
        onRowClick: () => {
          this.codesDraft = this.store.config.redemptionCodes.join('\n');
          this.openSheet('redeemEdit');
        }
      })
      RowDivider({ palette: this.palette })
      SettingRow({
        title: '已使用记录（国服）',
        valueText: this.store.config.usedCodesForCn().length.toString() + ' 个',
        summary: '可查看或清空已使用列表',
        showChevron: true,
        rowEnabled: this.editable(),
        palette: this.palette,
        onRowClick: () => this.openSheet('redeemUsed')
      })
    }
  }

  @Builder
  private buildCurrencyWarsBody() {
    PanelCard({ palette: this.palette, cardPadding: 0 }) {
      SwitchRow({
        title: '加入完整运行',
        summary: '每周运行「完整运行」时顺便刷货币战争',
        checked: this.store.config.currencyWarsEnable,
        rowEnabled: this.editable(),
        palette: this.palette,
        onChange: (v: boolean) => {
          this.store.config.currencyWarsEnable = v;
          this.store.notifyConfigChanged();
        }
      })
    }

    SectionHeader({ title: '快捷预设', palette: this.palette })
    Row({ space: 8 }) {
      ForEach(CW_PRESETS, (preset: CwPreset) => {
        Column({ space: 4 }) {
          Text(preset.title)
            .fontSize(13.5)
            .fontWeight(FontWeight.Bold)
            .fontColor(preset.matches(this.store.config) ? this.palette.onPrimaryContainer : this.palette.onSurface)
          Text(preset.detail)
            .fontSize(11)
            .lineHeight(15)
            .fontColor(preset.matches(this.store.config) ? this.palette.onPrimaryContainer : this.palette.onSurfaceVariant)
            .maxLines(2)
        }
        .layoutWeight(1)
        .padding(12)
        .alignItems(HorizontalAlign.Start)
        .borderRadius(16)
        .backgroundColor(preset.matches(this.store.config) ? this.palette.primaryContainer : this.palette.card)
        .border({ width: 1, color: preset.matches(this.store.config) ? this.palette.primary : this.palette.outlineVariant })
        .onClick(() => {
          if (this.editable()) {
            preset.applyTo(this.store.config);
            this.store.notifyConfigChanged();
            this.store.showToast('已套用「' + preset.title + '」');
          }
        })
      }, (preset: CwPreset) => preset.id)
    }
    .width('100%')

    SectionHeader({ title: '对局选项', palette: this.palette })
    PanelCard({ palette: this.palette, cardPadding: 0 }) {
      SettingRow({
        title: '玩法模式',
        valueText: cwTypeLabel(this.store.config.currencyWarsType),
        showChevron: true,
        rowEnabled: this.editable(),
        palette: this.palette,
        onRowClick: () => this.openSheet('cwType')
      })
      RowDivider({ palette: this.palette })
      SettingRow({
        title: '职级难度',
        valueText: cwDifficultyLabel(this.store.config.currencyWarsDifficulty),
        showChevron: true,
        rowEnabled: this.editable(),
        palette: this.palette,
        onRowClick: () => this.openSheet('cwDiff')
      })
      RowDivider({ palette: this.palette })
      SettingRow({
        title: '阵容策略',
        valueText: cwStrategyLabel(this.store.config.currencyWarsStrategy),
        showChevron: true,
        rowEnabled: this.editable(),
        palette: this.palette,
        onRowClick: () => this.openSheet('cwStrategy')
      })
      RowDivider({ palette: this.palette })
      SettingRow({
        title: '投资倾向',
        valueText: cwInvestmentLabel(this.store.config.currencyWarsInvestment),
        showChevron: true,
        rowEnabled: this.editable(),
        palette: this.palette,
        onRowClick: () => this.openSheet('cwInvest')
      })
      RowDivider({ palette: this.palette })
      SettingRow({
        title: '发现未完成对局',
        valueText: cwUnfinishedLabel(this.store.config.currencyWarsUnfinished),
        showChevron: true,
        rowEnabled: this.editable(),
        palette: this.palette,
        onRowClick: () => this.openSheet('cwUnfinished')
      })
      RowDivider({ palette: this.palette })
      SwitchRow({
        title: '局内引导开关',
        checked: this.store.config.currencyWarsInmatchGuide,
        rowEnabled: this.editable(),
        palette: this.palette,
        onChange: (v: boolean) => {
          this.store.config.currencyWarsInmatchGuide = v;
          this.store.notifyConfigChanged();
        }
      })
      RowDivider({ palette: this.palette })
      SwitchRow({
        title: '领取积分奖励',
        checked: this.store.config.currencyWarsBonusEnable,
        rowEnabled: this.editable(),
        palette: this.palette,
        onChange: (v: boolean) => {
          this.store.config.currencyWarsBonusEnable = v;
          this.store.notifyConfigChanged();
        }
      })
    }

    ExpandableGroup({
      title: '进阶设置',
      summary: '速通模式、限时上限（' + minutesLabel(this.store.config.currencyWarsTimeLimit) + '）',
      icon: AppSymbols.SLIDERS,
      palette: this.palette
    }) {
      SwitchRow({
        title: '速通模式',
        summary: '适合快速刷周积分',
        checked: this.store.config.currencyWarsFastMode,
        rowEnabled: this.editable(),
        palette: this.palette,
        onChange: (v: boolean) => {
          this.store.config.currencyWarsFastMode = v;
          this.store.notifyConfigChanged();
        }
      })
      RowDivider({ palette: this.palette })
      StepperRow({
        title: '循环运行限时（分钟）',
        summary: '0 表示不限时，默认 ' + DEFAULT_TIME_LIMIT_MINUTES.toString() + ' 分钟',
        value: this.store.config.currencyWarsTimeLimit,
        minVal: 0,
        maxVal: MAX_TIME_LIMIT_MINUTES,
        rowEnabled: this.editable(),
        palette: this.palette,
        onChange: (v: number) => {
          this.store.config.currencyWarsTimeLimit = v;
          this.store.notifyConfigChanged();
        }
      })
    }
  }

  @Builder
  private buildDivergentBody() {
    PanelCard({ palette: this.palette, cardPadding: 0 }) {
      SwitchRow({
        title: '加入完整运行',
        summary: '每周运行「完整运行」时顺便完成差分宇宙',
        checked: this.store.config.weeklyDivergentEnable,
        rowEnabled: this.editable(),
        palette: this.palette,
        onChange: (v: boolean) => {
          this.store.config.weeklyDivergentEnable = v;
          this.store.notifyConfigChanged();
        }
      })
      RowDivider({ palette: this.palette })
      SettingRow({
        title: '演算模式',
        valueText: divergentTypeLabel(this.store.config.weeklyDivergentType),
        showChevron: true,
        rowEnabled: this.editable(),
        palette: this.palette,
        onRowClick: () => this.openSheet('divType')
      })
      RowDivider({ palette: this.palette })
      StepperRow({
        title: '挑战难度',
        value: this.store.config.weeklyDivergentLevel,
        minVal: 1,
        maxVal: MAX_DIVERGENT_LEVEL,
        rowEnabled: this.editable(),
        palette: this.palette,
        onChange: (v: number) => {
          this.store.config.weeklyDivergentLevel = v;
          this.store.notifyConfigChanged();
        }
      })
      RowDivider({ palette: this.palette })
      SwitchRow({
        title: '自动领取积分奖励',
        checked: this.store.config.weeklyDivergentBonusEnable,
        rowEnabled: this.editable(),
        palette: this.palette,
        onChange: (v: boolean) => {
          this.store.config.weeklyDivergentBonusEnable = v;
          this.store.notifyConfigChanged();
        }
      })
      RowDivider({ palette: this.palette })
      SwitchRow({
        title: '自动保存位面饰品提取存档',
        checked: this.store.config.divergentAutoSave,
        rowEnabled: this.editable(),
        palette: this.palette,
        onChange: (v: boolean) => {
          this.store.config.divergentAutoSave = v;
          this.store.notifyConfigChanged();
        }
      })
      RowDivider({ palette: this.palette })
      SettingRow({
        title: '站点优先级',
        valueText: this.store.config.divergentStationPriorityEnable ? '已自定义' : '使用默认规则',
        summary: '配置战斗、精英、事件、商店等 9 类站点的权重或禁用项',
        showChevron: true,
        rowEnabled: this.editable(),
        palette: this.palette,
        onRowClick: () => this.store.pushRoute(NavRouteName.STATIONS)
      })
    }
  }

  @Builder
  private buildChallengeBody() {
    SegmentedBar({
      options: ['混沌回忆', '虚构叙事', '末日幻影'],
      selectedIndex: ALL_CHALLENGE_MODES.indexOf(this.selectedMode),
      palette: this.palette,
      onSelect: (idx: number) => {
        this.selectedMode = ALL_CHALLENGE_MODES[idx];
      }
    })

    PanelCard({ palette: this.palette, cardPadding: 0 }) {
      SettingRow({
        title: '上次完成',
        summary: formatRecordTime(this.store.stampMillis(challengeModeStamp(this.selectedMode))),
        icon: AppSymbols.CLOCK,
        iconTone: !isDue(Cycle.WEEK, this.store.stampMillis(challengeModeStamp(this.selectedMode))) ? Tone.SUCCESS : Tone.NEUTRAL,
        palette: this.palette
      })
      RowDivider({ palette: this.palette })
      SwitchRow({
        title: '加入完整运行',
        checked: this.store.config.challengeEnabled(this.selectedMode),
        rowEnabled: this.editable(),
        palette: this.palette,
        onChange: (v: boolean) => {
          this.store.config.setChallengeEnabled(this.selectedMode, v);
          this.store.notifyConfigChanged();
        }
      })
      RowDivider({ palette: this.palette })
      SettingRow({
        title: '挑战关卡范围',
        valueText: '第 ' + this.store.config.challengeLevelStart(this.selectedMode).toString() +
          ' 关 – 第 ' + this.store.config.challengeLevelEnd(this.selectedMode).toString() + ' 关',
        showChevron: true,
        rowEnabled: this.editable(),
        palette: this.palette,
        onRowClick: () => this.openSheet('challengeRange')
      })
      RowDivider({ palette: this.palette })
      SwitchRow({
        title: '自动领取星琼奖励',
        checked: this.store.config.challengeStellar(this.selectedMode),
        rowEnabled: this.editable(),
        palette: this.palette,
        onChange: (v: boolean) => {
          this.store.config.setChallengeStellar(this.selectedMode, v);
          this.store.notifyConfigChanged();
        }
      })
    }

    if (this.isChallengeExample(this.selectedMode, 1) || this.isChallengeExample(this.selectedMode, 2)) {
      NoticeCard({
        text: '当前仍使用示例配队。正式运行前请点按下方队伍一/队伍二改成你自己的角色。',
        tone: Tone.WARNING,
        palette: this.palette
      })
    }

    SectionHeader({ title: '配队方案', note: '点按编辑角色和秘技', palette: this.palette })
    PanelCard({ palette: this.palette, cardPadding: 0 }) {
      ForEach([1, 2, 3], (idx: number) => {
        if (idx > 1) {
          RowDivider({ palette: this.palette })
        }
        SettingRow({
          title: teamLabel(idx),
          summary: this.isChallengeExample(this.selectedMode, idx) ? '示例配队 · 点按修改' : '已自定义 · 点按修改',
          showChevron: true,
          rowEnabled: this.editable(),
          palette: this.palette,
          onRowClick: () => this.store.pushRoute(NavRouteName.TEAM_EDITOR, this.selectedMode + '.' + idx.toString())
        }) {
          TeamPreviewRow({
            team: this.store.config.getTeam(new TeamSlot(this.selectedMode, idx)),
            palette: this.palette
          })
        }
      }, (idx: number) => this.selectedMode + '_' + idx.toString())
    }
  }

  @Builder
  private buildDreamlandBody() {
    NoticeCard({ text: '自动推完 10 关剧情，打到无尽第 3 波，看完趣闻和帖子，最后领取全部奖励。', tone: Tone.NEUTRAL, palette: this.palette })
    if (this.store.taskState === 'handoff' && this.store.taskId === 'DREAMLAND' && this.store.taskMessage.length > 0) {
      NoticeCard({ text: this.store.taskMessage, tone: Tone.WARNING, palette: this.palette })
    }

    SectionHeader({ title: '运行前须知', palette: this.palette })
    PanelCard({ palette: this.palette, cardPadding: 0 }) {
      SettingRow({
        title: '先解锁「深潜探索」里的「二维市区」',
        palette: this.palette
      })
      RowDivider({ palette: this.palette })
      SettingRow({
        title: '打完 3-4 会停一次',
        summary: '尾声「回旋」要自己跑图找艾莲。小助手里点不了游戏画面，请去手机游戏、电脑或云·星穹铁道 App 里跑完，再回来继续。',
        palette: this.palette
      })
      RowDivider({ palette: this.palette })
      SettingRow({
        title: '中途停了没关系',
        summary: '再开始会接着做，打过的关不重打。',
        palette: this.palette
      })
      RowDivider({ palette: this.palette })
      SettingRow({
        title: '要跑比较久',
        summary: '期间留在小助手里、别锁屏，会用掉云游戏时长。',
        palette: this.palette
      })
      RowDivider({ palette: this.palette })
      SettingRow({
        title: '对手机性能要求比较高',
        summary: '配置低的手机可能会遇到异常。',
        palette: this.palette
      })
    }

    PanelCard({ palette: this.palette, cardPadding: 0 }) {
      SettingRow({
        title: '剧情会自动跳过',
        summary: '想看剧情，先用手机游戏或电脑打完 10 关，再来这里跑无尽、领奖。',
        palette: this.palette
      })
    }

    NoticeCard({ text: '限时活动：2027 年 2 月 1 日 03:59（北京时间）结束。', tone: Tone.NEUTRAL, palette: this.palette })
  }

  @Builder
  private buildUnknowableBody() {
    NoticeCard({ text: unknowableBrief(this.store.config), tone: Tone.NEUTRAL, palette: this.palette })
    if (this.store.taskState === 'handoff' && this.store.taskId === 'UNKNOWABLE' && this.store.taskMessage.length > 0) {
      NoticeCard({ text: this.store.taskMessage, tone: Tone.WARNING, palette: this.palette })
    }
    PanelCard({ palette: this.palette, cardPadding: 0 }) {
      SettingRow({
        title: '挑战模式',
        valueText: unknowableModeLabel(this.store.config.unknowableMode),
        showChevron: true,
        rowEnabled: this.editable(),
        palette: this.palette,
        onRowClick: () => this.openSheet('unkMode')
      })
      RowDivider({ palette: this.palette })
      SettingRow({
        title: '构筑倾向',
        valueText: this.store.config.unknowableTendency,
        showChevron: true,
        rowEnabled: this.editable(),
        palette: this.palette,
        onRowClick: () => this.openSheet('unkTendency')
      })
      RowDivider({ palette: this.palette })
      StepperRow({
        title: '出战队伍编号',
        value: this.store.config.unknowableTeamNumber,
        minVal: 1,
        maxVal: MAX_UNKNOWABLE_TEAM,
        rowEnabled: this.editable(),
        palette: this.palette,
        onChange: (v: number) => {
          this.store.config.unknowableTeamNumber = v;
          this.store.notifyConfigChanged();
        }
      })
      RowDivider({ palette: this.palette })
      SwitchRow({
        title: '启用整备台操作',
        checked: this.store.config.unknowableWorkbench,
        rowEnabled: this.editable(),
        palette: this.palette,
        onChange: (v: boolean) => {
          this.store.config.unknowableWorkbench = v;
          this.store.notifyConfigChanged();
        }
      })
      if (this.store.config.unknowableWorkbench) {
        RowDivider({ palette: this.palette })
        StepperRow({
          title: '权杖改写上限',
          value: this.store.config.unknowableRewriteLimit,
          minVal: 0,
          maxVal: MAX_UNKNOWABLE_REWRITE_LIMIT,
          rowEnabled: this.editable(),
          palette: this.palette,
          onChange: (v: number) => {
            this.store.config.unknowableRewriteLimit = v;
            this.store.notifyConfigChanged();
          }
        })
      }
      if (this.store.config.unknowableMode === '分形档案') {
        RowDivider({ palette: this.palette })
        StepperRow({
          title: '难题等级',
          value: this.store.config.unknowableDifficulty,
          minVal: 0,
          maxVal: MAX_UNKNOWABLE_DIFFICULTY,
          rowEnabled: this.editable(),
          palette: this.palette,
          onChange: (v: number) => {
            this.store.config.unknowableDifficulty = v;
            this.store.notifyConfigChanged();
          }
        })
        RowDivider({ palette: this.palette })
        StepperRow({
          title: '目标通关次数',
          value: this.store.config.unknowableCount,
          minVal: 1,
          maxVal: MAX_UNKNOWABLE_COUNT,
          rowEnabled: this.editable(),
          palette: this.palette,
          onChange: (v: number) => {
            this.store.config.unknowableCount = v;
            this.store.notifyConfigChanged();
          }
        })
        RowDivider({ palette: this.palette })
        SwitchRow({
          title: '挑战第四位面',
          checked: this.store.config.unknowableFourthPlane,
          rowEnabled: this.editable(),
          palette: this.palette,
          onChange: (v: boolean) => {
            this.store.config.unknowableFourthPlane = v;
            this.store.notifyConfigChanged();
          }
        })
        RowDivider({ palette: this.palette })
        SwitchRow({
          title: '战败后自动重开',
          checked: this.store.config.unknowableRetryDefeat,
          rowEnabled: this.editable(),
          palette: this.palette,
          onChange: (v: boolean) => {
            this.store.config.unknowableRetryDefeat = v;
            this.store.notifyConfigChanged();
          }
        })
      }
    }

    ExpandableGroup({
      title: '进阶设置',
      summary: '限时 ' + minutesLabel(this.store.config.unknowableTimeLimit) + ' · 最多重开 ' + this.store.config.unknowableMaxRestarts.toString() + ' 次',
      icon: AppSymbols.SLIDERS,
      palette: this.palette
    }) {
      StepperRow({
        title: '运行限时（分钟）',
        summary: '0 表示不限时',
        value: this.store.config.unknowableTimeLimit,
        minVal: 0,
        maxVal: MAX_TIME_LIMIT_MINUTES,
        rowEnabled: this.editable(),
        palette: this.palette,
        onChange: (v: number) => {
          this.store.config.unknowableTimeLimit = v;
          this.store.notifyConfigChanged();
        }
      })
      RowDivider({ palette: this.palette })
      StepperRow({
        title: '异常重开上限',
        value: this.store.config.unknowableMaxRestarts,
        minVal: 0,
        maxVal: MAX_UNKNOWABLE_RESTARTS,
        rowEnabled: this.editable(),
        palette: this.palette,
        onChange: (v: number) => {
          this.store.config.unknowableMaxRestarts = v;
          this.store.notifyConfigChanged();
        }
      })
    }
  }

  @Builder
  private buildRewardsBody() {
    PanelCard({ palette: this.palette, cardPadding: 0 }) {
      SwitchRow({
        title: '启用领取奖励',
        checked: this.store.config.rewardEnable,
        rowEnabled: this.editable(),
        palette: this.palette,
        onChange: (v: boolean) => { this.store.config.rewardEnable = v; this.store.notifyConfigChanged(); }
      })
      RowDivider({ palette: this.palette })
      SwitchRow({
        title: '委托奖励',
        checked: this.store.config.dispatch,
        rowEnabled: this.editable() && this.store.config.rewardEnable,
        palette: this.palette,
        onChange: (v: boolean) => { this.store.config.dispatch = v; this.store.notifyConfigChanged(); }
      })
      RowDivider({ palette: this.palette })
      SwitchRow({
        title: '邮件',
        checked: this.store.config.mail,
        rowEnabled: this.editable() && this.store.config.rewardEnable,
        palette: this.palette,
        onChange: (v: boolean) => { this.store.config.mail = v; this.store.notifyConfigChanged(); }
      })
      RowDivider({ palette: this.palette })
      SwitchRow({
        title: '支援信用点',
        checked: this.store.config.assist,
        rowEnabled: this.editable() && this.store.config.rewardEnable,
        palette: this.palette,
        onChange: (v: boolean) => { this.store.config.assist = v; this.store.notifyConfigChanged(); }
      })
      RowDivider({ palette: this.palette })
      SwitchRow({
        title: '每日实训活跃度与礼盒',
        checked: this.store.config.quest,
        rowEnabled: this.editable() && this.store.config.rewardEnable,
        palette: this.palette,
        onChange: (v: boolean) => { this.store.config.quest = v; this.store.notifyConfigChanged(); }
      })
      RowDivider({ palette: this.palette })
      SwitchRow({
        title: '无名勋礼',
        checked: this.store.config.srpass,
        rowEnabled: this.editable() && this.store.config.rewardEnable,
        palette: this.palette,
        onChange: (v: boolean) => { this.store.config.srpass = v; this.store.notifyConfigChanged(); }
      })
      RowDivider({ palette: this.palette })
      SwitchRow({
        title: '自动使用兑换码',
        summary: '当前待兑换 ' + this.store.config.redemptionCodes.length.toString() + ' 个',
        checked: this.store.config.redemption,
        rowEnabled: this.editable() && this.store.config.rewardEnable,
        palette: this.palette,
        onChange: (v: boolean) => { this.store.config.redemption = v; this.store.notifyConfigChanged(); }
      })
      RowDivider({ palette: this.palette })
      SwitchRow({
        title: '领取成就奖励',
        checked: this.store.config.achievement,
        rowEnabled: this.editable() && this.store.config.rewardEnable,
        palette: this.palette,
        onChange: (v: boolean) => { this.store.config.achievement = v; this.store.notifyConfigChanged(); }
      })
      RowDivider({ palette: this.palette })
      SwitchRow({
        title: '领取短信奖励',
        checked: this.store.config.message,
        rowEnabled: this.editable() && this.store.config.rewardEnable,
        palette: this.palette,
        onChange: (v: boolean) => { this.store.config.message = v; this.store.notifyConfigChanged(); }
      })
    }
  }

  @Builder
  private buildActivityBody() {
    PanelCard({ palette: this.palette, cardPadding: 0 }) {
      SwitchRow({
        title: '启用活动检查',
        checked: this.store.config.activityEnable,
        rowEnabled: this.editable(),
        palette: this.palette,
        onChange: (v: boolean) => { this.store.config.activityEnable = v; this.store.notifyConfigChanged(); }
      })
      RowDivider({ palette: this.palette })
      SwitchRow({
        title: '巡星之礼（每日签到）',
        checked: this.store.config.activityDailyCheckin,
        rowEnabled: this.editable() && this.store.config.activityEnable,
        palette: this.palette,
        onChange: (v: boolean) => { this.store.config.activityDailyCheckin = v; this.store.notifyConfigChanged(); }
      })
      RowDivider({ palette: this.palette })
      SwitchRow({
        title: '花藏繁生（双倍花萼）',
        checked: this.store.config.activityGardenOfPlenty,
        rowEnabled: this.editable() && this.store.config.activityEnable,
        palette: this.palette,
        onChange: (v: boolean) => { this.store.config.activityGardenOfPlenty = v; this.store.notifyConfigChanged(); }
      })
      if (this.store.config.activityGardenOfPlenty) {
        RowDivider({ palette: this.palette })
        SettingRow({
          title: '花藏繁生副本类型',
          valueText: instanceTypeName(this.store.config.activityGardenOfPlentyType),
          showChevron: true,
          rowEnabled: this.editable() && this.store.config.activityEnable,
          palette: this.palette,
          onRowClick: () => this.openSheet('gardenType')
        })
      }
      RowDivider({ palette: this.palette })
      SwitchRow({
        title: '异器盈界（双倍遗器）',
        checked: this.store.config.activityRealmOfTheStrange,
        rowEnabled: this.editable() && this.store.config.activityEnable,
        palette: this.palette,
        onChange: (v: boolean) => { this.store.config.activityRealmOfTheStrange = v; this.store.notifyConfigChanged(); }
      })
      RowDivider({ palette: this.palette })
      SwitchRow({
        title: '位面分裂（双倍饰品）',
        checked: this.store.config.activityPlanarFissure,
        rowEnabled: this.editable() && this.store.config.activityEnable,
        palette: this.palette,
        onChange: (v: boolean) => { this.store.config.activityPlanarFissure = v; this.store.notifyConfigChanged(); }
      })
    }
  }

  @Builder
  private buildAssetsBody() {
    NoticeCard({ text: '每月 1 日 4:00 刷新，开启后会在「完整运行」中顺便完成。', tone: Tone.NEUTRAL, palette: this.palette })
    PanelCard({ palette: this.palette, cardPadding: 0 }) {
      SwitchRow({
        title: '启用资产管理',
        checked: this.store.config.assetManagerEnable,
        rowEnabled: this.editable(),
        palette: this.palette,
        onChange: (v: boolean) => { this.store.config.assetManagerEnable = v; this.store.notifyConfigChanged(); }
      })
      RowDivider({ palette: this.palette })
      SwitchRow({
        title: '合成自塑尘脂',
        summary: '本月：' + (!isDue(Cycle.MONTH, this.store.stampMillis(StampKeys.RESIN)) ? '已完成' : '待执行'),
        checked: this.store.config.assetResinEnable,
        rowEnabled: this.editable() && this.store.config.assetManagerEnable,
        palette: this.palette,
        onChange: (v: boolean) => { this.store.config.assetResinEnable = v; this.store.notifyConfigChanged(); }
      })
      RowDivider({ palette: this.palette })
      SwitchRow({
        title: '余烬兑换 · 星轨专票',
        summary: '本月：' + (!isDue(Cycle.MONTH, this.store.stampMillis(StampKeys.EMBER_SPECIAL)) ? '已完成' : '待执行'),
        checked: this.store.config.assetEmberSpecialPass,
        rowEnabled: this.editable() && this.store.config.assetManagerEnable,
        palette: this.palette,
        onChange: (v: boolean) => { this.store.config.assetEmberSpecialPass = v; this.store.notifyConfigChanged(); }
      })
      RowDivider({ palette: this.palette })
      SwitchRow({
        title: '余烬兑换 · 星轨通票',
        summary: '本月：' + (!isDue(Cycle.MONTH, this.store.stampMillis(StampKeys.EMBER_REGULAR)) ? '已完成' : '待执行'),
        checked: this.store.config.assetEmberRegularPass,
        rowEnabled: this.editable() && this.store.config.assetManagerEnable,
        palette: this.palette,
        onChange: (v: boolean) => { this.store.config.assetEmberRegularPass = v; this.store.notifyConfigChanged(); }
      })
      RowDivider({ palette: this.palette })
      SwitchRow({
        title: '余烬兑换 · 命运的足迹',
        summary: '本月：' + (!isDue(Cycle.MONTH, this.store.stampMillis(StampKeys.EMBER_DESTINY)) ? '已完成' : '待执行'),
        checked: this.store.config.assetEmberTracksOfDestiny,
        rowEnabled: this.editable() && this.store.config.assetManagerEnable,
        palette: this.palette,
        onChange: (v: boolean) => { this.store.config.assetEmberTracksOfDestiny = v; this.store.notifyConfigChanged(); }
      })
    }
  }

  @Builder
  private sheetBuilder() {
    if (this.sheetKind === 'supportsMulti') {
      MultiChoiceSheet({
        title: '选择支援角色',
        items: this.store.catalog.characters,
        initialSelected: this.store.config.supports.map((s: SupportEntry) => s.key),
        maxCount: MAX_SUPPORTS,
        palette: this.palette,
        onConfirm: (keys: string[]) => {
          const oldMap: Record<string, string> = {};
          for (let i = 0; i < this.store.config.supports.length; i++) {
            oldMap[this.store.config.supports[i].key] = this.store.config.supports[i].owner;
          }
          const next: SupportEntry[] = [];
          for (let i = 0; i < keys.length; i++) {
            next.push(new SupportEntry(keys[i], oldMap[keys[i]] ?? ''));
          }
          this.store.config.supports = next;
          this.store.notifyConfigChanged();
          this.closeSheet();
        },
        onClose: () => this.closeSheet()
      })
    } else if (this.sheetKind === 'supportOwner') {
      Column({ space: 14 }) {
        Text('好友备注名')
          .fontSize(18)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.palette.onSurface)
          .width('100%')
        TextInput({ placeholder: '可选：填好友昵称以优先匹配', text: this.ownerDraft })
          .width('100%')
          .height(48)
          .backgroundColor(this.palette.surfaceHigh)
          .fontColor(this.palette.onSurface)
          .onChange((v: string) => { this.ownerDraft = v; })
        Row({ space: 10 }) {
          Button('取消')
            .layoutWeight(1)
            .height(44)
            .backgroundColor(this.palette.surfaceHigh)
            .fontColor(this.palette.onSurface)
            .onClick(() => this.closeSheet())
          Button('保存')
            .layoutWeight(1)
            .height(44)
            .backgroundColor(this.palette.primary)
            .fontColor(this.palette.onPrimary)
            .onClick(() => {
              if (this.editingSupportIndex >= 0 && this.editingSupportIndex < this.store.config.supports.length) {
                const updated = this.store.config.supports.slice();
                updated[this.editingSupportIndex] = new SupportEntry(updated[this.editingSupportIndex].key, this.ownerDraft.trim());
                this.store.config.supports = updated;
                this.store.notifyConfigChanged();
              }
              this.closeSheet();
            })
        }
        .width('100%')
      }
      .padding(20)
      .backgroundColor(Color.Transparent)
    } else if (this.sheetKind === 'challengeCountType') {
      Column({ space: 10 }) {
        Text('各类型单次挑战次数')
          .fontSize(18)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.palette.onSurface)
          .width('100%')
          .padding({ left: 20, right: 20, top: 18 })
        Scroll() {
          Column() {
            ForEach(ALL_INSTANCE_TYPES, (t: StageKind, idx: number) => {
              if (idx > 0) {
                RowDivider({ palette: this.palette })
              }
              StepperRow({
                title: instanceTypeName(t),
                value: this.store.config.challengeCount(t),
                minVal: 1,
                maxVal: instanceMaxBatch(t),
                palette: this.palette,
                onChange: (v: number) => {
                  this.store.config.setChallengeCount(t, v);
                  this.store.notifyConfigChanged();
                }
              })
            }, (t: StageKind) => t)
          }
        }
        .layoutWeight(1)
        .width('100%')
      }
      .width('100%')
      .height('100%')
      .backgroundColor(Color.Transparent)
    } else if (this.sheetKind === 'redeemEdit') {
      Column({ space: 12 }) {
        Text('编辑兑换码')
          .fontSize(18)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.palette.onSurface)
          .width('100%')
        Text('每行一个，或用空格/逗号分隔，最多保留 20 个。')
          .fontSize(12.5)
          .fontColor(this.palette.onSurfaceVariant)
          .width('100%')
        TextArea({ placeholder: '在这里粘贴兑换码', text: this.codesDraft })
          .width('100%')
          .height(180)
          .backgroundColor(this.palette.surfaceHigh)
          .fontColor(this.palette.onSurface)
          .onChange((v: string) => { this.codesDraft = v; })
        Row({ space: 10 }) {
          Button('清空')
            .height(44)
            .backgroundColor(this.palette.surfaceHigh)
            .fontColor(this.palette.error)
            .onClick(() => { this.codesDraft = ''; })
          Button('取消')
            .layoutWeight(1)
            .height(44)
            .backgroundColor(this.palette.surfaceHigh)
            .fontColor(this.palette.onSurface)
            .onClick(() => this.closeSheet())
          Button('保存')
            .layoutWeight(1)
            .height(44)
            .backgroundColor(this.palette.primary)
            .fontColor(this.palette.onPrimary)
            .onClick(() => {
              this.store.config.redemptionCodes = parseRedemptionCodes(this.codesDraft);
              this.store.notifyConfigChanged();
              this.closeSheet();
            })
        }
        .width('100%')
      }
      .padding(20)
      .backgroundColor(Color.Transparent)
    } else if (this.sheetKind === 'redeemUsed') {
      Column({ space: 10 }) {
        Row() {
          Text('已使用的国服兑换码')
            .fontSize(18)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.palette.onSurface)
            .layoutWeight(1)
          if (this.store.config.usedCodesForCn().length > 0) {
            Button('清空')
              .fontSize(13)
              .height(32)
              .backgroundColor(this.palette.errorContainer)
              .fontColor(this.palette.onErrorContainer)
              .onClick(() => {
                this.store.config.clearCnUsedCodes();
                this.store.notifyConfigChanged();
                this.closeSheet();
                this.store.showToast('已清空国服已使用记录');
              })
          }
        }
        .width('100%')
        .padding({ left: 20, right: 16, top: 18 })

        if (this.store.config.usedCodesForCn().length === 0) {
          Text('还没有已使用记录。')
            .fontSize(14)
            .fontColor(this.palette.onSurfaceVariant)
            .padding(20)
        } else {
          List() {
            ForEach(this.store.config.usedCodesForCn(), (code: string) => {
              ListItem() {
                Text(code)
                  .fontSize(14.5)
                  .fontColor(this.palette.onSurface)
                  .padding({ left: 20, right: 20, top: 12, bottom: 12 })
                  .width('100%')
              }
            }, (code: string) => code)
          }
          .layoutWeight(1)
          .width('100%')
        }
      }
      .width('100%')
      .height('100%')
      .backgroundColor(Color.Transparent)
    } else {
      SingleChoiceSheet({
        title: this.sheetTitle(),
        items: this.singleItems(),
        selectedId: this.singleSelectedId(),
        showSearch: this.sheetKind === 'instanceName' || this.sheetKind === 'echoInstance',
        palette: this.palette,
        onSelect: (id: string) => this.handleSingleSelect(id),
        onClose: () => this.closeSheet()
      })
    }
  }

  build() {
    HdsNavDestination() {
      Column() {
        Scroll(this.scroller) {
          Column({ space: 10 }) {
            if (!this.editable()) {
              NoticeCard({ text: '任务运行期间不能修改选项。', tone: Tone.WARNING, palette: this.palette })
            }

            if (this.resolvePage() === TaskPage.ROUTINE) {
              this.buildRoutineBody()
            } else if (this.resolvePage() === TaskPage.MAIN) {
              this.buildMainBody()
            } else if (this.resolvePage() === TaskPage.DAILY) {
              this.buildDailyBody()
            } else if (this.resolvePage() === TaskPage.POWER) {
              this.buildPowerBody()
            } else if (this.resolvePage() === TaskPage.REDEEM) {
              this.buildRedeemBody()
            } else if (this.resolvePage() === TaskPage.CURRENCY_WARS) {
              this.buildCurrencyWarsBody()
            } else if (this.resolvePage() === TaskPage.DIVERGENT) {
              this.buildDivergentBody()
            } else if (this.resolvePage() === TaskPage.CHALLENGE) {
              this.buildChallengeBody()
            } else if (this.resolvePage() === TaskPage.UNKNOWABLE) {
              this.buildUnknowableBody()
            } else if (this.resolvePage() === TaskPage.DREAMLAND) {
              this.buildDreamlandBody()
            } else if (this.resolvePage() === TaskPage.REWARDS) {
              this.buildRewardsBody()
            } else if (this.resolvePage() === TaskPage.ACTIVITY) {
              this.buildActivityBody()
            } else if (this.resolvePage() === TaskPage.ASSETS) {
              this.buildAssetsBody()
            }
          }
          .width('100%')
          .constraintSize({ maxWidth: this.winMgr.isWide ? 840 : 680 })
          .padding({ left: 18, right: 18, top: this.topPadding(), bottom: 20 })
          .alignSelf(ItemAlign.Center)
        }
        .layoutWeight(1)
        .width('100%')
        .clipContent(ContentClipMode.SAFE_AREA)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
        .align(Alignment.Top)

        if (this.primaryTaskOf(this.resolvePage()) !== null) {
          Column({ space: 8 }) {
            if (this.canPinToHome(this.primaryTaskOf(this.resolvePage())!)) {
              Row() {
                Row({ space: 6 }) {
                  SymbolGlyph(this.store.homeTask === this.primaryTaskOf(this.resolvePage()) ? AppSymbols.CHECK_CIRCLE : AppSymbols.HOME)
                    .fontSize(15)
                    .fontColor([this.store.homeTask === this.primaryTaskOf(this.resolvePage()) ? this.palette.success : this.palette.primary])
                  Text(this.store.homeTask === this.primaryTaskOf(this.resolvePage()) ? '已设为首页任务' : '设为首页任务')
                    .fontSize(13)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.store.homeTask === this.primaryTaskOf(this.resolvePage()) ? this.palette.success : this.palette.primary)
                }
                .padding({ left: 12, right: 12, top: 6, bottom: 6 })
                .borderRadius(16)
                .backgroundColor(this.store.homeTask === this.primaryTaskOf(this.resolvePage())
                  ? this.palette.successContainer
                  : this.palette.primaryContainer)
                .onClick(() => {
                  const t = this.primaryTaskOf(this.resolvePage());
                  if (t !== null && this.store.homeTask !== t) {
                    this.store.setHomeTask(t);
                    this.store.showToast('已将「' + taskIdTitle(t) + '」设为首页任务');
                  }
                })
              }
              .width('100%')
              .justifyContent(FlexAlign.Center)
            }

            if (this.loopTaskOf(this.resolvePage()) !== null) {
              Row({ space: 12 }) {
                BigActionButton({
                  label: '循环运行',
                  styleType: ActionStyle.PLAIN,
                  compact: true,
                  btnEnabled: this.editable(),
                  icon: AppSymbols.REPEAT,
                  palette: this.palette,
                  onAction: () => {
                    const loopTask = this.loopTaskOf(this.resolvePage());
                    if (loopTask !== null) {
                      this.store.startTask(loopTask, false);
                    }
                  }
                })
                .layoutWeight(1)

                BigActionButton({
                  label: '运行一次',
                  styleType: ActionStyle.START,
                  compact: true,
                  btnEnabled: this.editable(),
                  icon: AppSymbols.PLAY,
                  palette: this.palette,
                  onAction: () => {
                    const t = this.primaryTaskOf(this.resolvePage());
                    if (t !== null) {
                      this.store.startTask(t, false);
                    }
                  }
                })
                .layoutWeight(1)
              }
              .width('100%')
            } else {
              BigActionButton({
                label: '开始' + taskIdTitle(this.primaryTaskOf(this.resolvePage())!),
                styleType: ActionStyle.START,
                btnEnabled: this.editable() && !isStepsIdle(plannedSteps(this.primaryTaskOf(this.resolvePage())!, this.store.config)),
                icon: AppSymbols.PLAY,
                palette: this.palette,
                onAction: () => {
                  const t = this.primaryTaskOf(this.resolvePage());
                  if (t !== null) {
                    this.store.startTask(t, false);
                  }
                }
              })
            }
          }
          .width('100%')
          .constraintSize({ maxWidth: 680 })
          .padding({ left: 16, right: 16, top: 8, bottom: this.bottomPadding() })
          .alignSelf(ItemAlign.Center)
          .backgroundColor(this.palette.background)
        }
      }
      .width('100%')
      .height('100%')
      .backgroundColor(this.palette.background)
      .bindSheet(this.sheetOpen, this.sheetBuilder(), {
        detents: [SheetSize.MEDIUM, SheetSize.LARGE],
        showClose: this.sheetKind === 'challengeCountType' || this.sheetKind === 'redeemUsed',
        systemMaterial: createSheetMaterial(),
        onDisappear: () => {
          this.sheetOpen = false;
          this.sheetKind = '';
        }
      })
    }
    .titleMode(HdsNavDestinationTitleMode.MINI)
    .bindToScrollable([this.scroller])
    .titleBar({
      avoidLayoutSafeArea: true,
      enableComponentSafeArea: true,
      style: createTitleBarStyle(this.palette),
      content: {
        title: {
          mainTitle: taskPageTitle(this.resolvePage())
        },
        menu: this.detailMenuOptions()
      }
    })
    .backgroundColor(this.palette.background)
    .onBackPressed(() => {
      this.store.goBack();
      return true;
    })
    .onDisAppear(() => {
      this.store.syncStackDepth();
    })
  }
}
