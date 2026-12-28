import { AppSymbols } from './ThemeModels';

export enum TaskId {
  MAIN = 'MAIN',
  ROUTINE = 'ROUTINE',
  DAILY = 'DAILY',
  POWER = 'POWER',
  REDEEM = 'REDEEM',
  CURRENCY_WARS = 'CURRENCY_WARS',
  CURRENCY_WARS_LOOP = 'CURRENCY_WARS_LOOP',
  DIVERGENT = 'DIVERGENT',
  DIVERGENT_LOOP = 'DIVERGENT_LOOP',
  FORGOTTEN_HALL = 'FORGOTTEN_HALL',
  PURE_FICTION = 'PURE_FICTION',
  APOCALYPTIC = 'APOCALYPTIC',
  UNKNOWABLE = 'UNKNOWABLE',
  DREAMLAND = 'DREAMLAND'
}

export enum TaskPage {
  ROUTINE = 'ROUTINE',
  MAIN = 'MAIN',
  DAILY = 'DAILY',
  POWER = 'POWER',
  REDEEM = 'REDEEM',
  CURRENCY_WARS = 'CURRENCY_WARS',
  DIVERGENT = 'DIVERGENT',
  CHALLENGE = 'CHALLENGE',
  UNKNOWABLE = 'UNKNOWABLE',
  DREAMLAND = 'DREAMLAND',
  REWARDS = 'REWARDS',
  ACTIVITY = 'ACTIVITY',
  ASSETS = 'ASSETS'
}

export enum TaskGroup {
  COMMON = 'COMMON',
  WEEKLY = 'WEEKLY',
  SPECIAL = 'SPECIAL'
}

export enum StageKind {
  GOLDEN_CALYX = 'GOLDEN_CALYX',
  CRIMSON_CALYX = 'CRIMSON_CALYX',
  STAGNANT_SHADOW = 'STAGNANT_SHADOW',
  CAVERN = 'CAVERN',
  ORNAMENT = 'ORNAMENT',
  ECHO = 'ECHO'
}

export const ALL_INSTANCE_TYPES: StageKind[] = [
  StageKind.GOLDEN_CALYX,
  StageKind.CRIMSON_CALYX,
  StageKind.STAGNANT_SHADOW,
  StageKind.CAVERN,
  StageKind.ORNAMENT,
  StageKind.ECHO
];

export const DEFAULT_INSTANCE_TYPES: StageKind[] = [
  StageKind.GOLDEN_CALYX,
  StageKind.CRIMSON_CALYX,
  StageKind.STAGNANT_SHADOW,
  StageKind.CAVERN,
  StageKind.ORNAMENT
];

export const GARDEN_OF_PLENTY_TYPES: StageKind[] = [
  StageKind.GOLDEN_CALYX,
  StageKind.CRIMSON_CALYX
];

export enum StepId {
  REDEMPTION = 'REDEMPTION',
  RELIC_CLEANUP = 'RELIC_CLEANUP',
  BUILD_TARGET = 'BUILD_TARGET',
  ACTIVITY = 'ACTIVITY',
  ECHO = 'ECHO',
  POWER = 'POWER',
  RESIN = 'RESIN',
  EMBER = 'EMBER',
  CURRENCY_WARS = 'CURRENCY_WARS',
  DIVERGENT = 'DIVERGENT',
  FORGOTTEN_HALL = 'FORGOTTEN_HALL',
  PURE_FICTION = 'PURE_FICTION',
  APOCALYPTIC = 'APOCALYPTIC',
  REWARDS = 'REWARDS',
  DAILY = 'DAILY',
  UNKNOWABLE = 'UNKNOWABLE',
  DREAMLAND = 'DREAMLAND'
}

export enum StepStatus {
  PENDING = 'PENDING',
  RUNNING = 'RUNNING',
  DONE = 'DONE',
  HANDOFF = 'HANDOFF',
  FAILED = 'FAILED',
  STOPPED = 'STOPPED',
  DISABLED = 'DISABLED'
}

export enum Cycle {
  DAY = 'DAY',
  WEEK = 'WEEK',
  MONTH = 'MONTH'
}

export enum ChallengeMode {
  FORGOTTEN_HALL = 'FORGOTTEN_HALL',
  PURE_FICTION = 'PURE_FICTION',
  APOCALYPTIC = 'APOCALYPTIC'
}

export const ALL_CHALLENGE_MODES: ChallengeMode[] = [
  ChallengeMode.FORGOTTEN_HALL,
  ChallengeMode.PURE_FICTION,
  ChallengeMode.APOCALYPTIC
];

export class StampKeys {
  static readonly DAILY: string = 'last_run_timestamp';
  static readonly ECHO: string = 'echo_of_war_timestamp';
  static readonly RELIC: string = 'weekly_relic_cleanup_timestamp';
  static readonly RESIN: string = 'asset_self_molding_resin_timestamp';
  static readonly EMBER_SPECIAL: string = 'asset_ember_special_pass_timestamp';
  static readonly EMBER_REGULAR: string = 'asset_ember_regular_pass_timestamp';
  static readonly EMBER_DESTINY: string = 'asset_ember_tracks_of_destiny_timestamp';
  static readonly CURRENCY_WARS: string = 'currencywars_timestamp';
  static readonly DIVERGENT: string = 'weekly_divergent_timestamp';
  static readonly FORGOTTEN_HALL: string = 'forgottenhall_timestamp';
  static readonly PURE_FICTION: string = 'purefiction_timestamp';
  static readonly APOCALYPTIC: string = 'apocalyptic_timestamp';
}

export const HOME_TASKS: TaskId[] = [
  TaskId.ROUTINE,
  TaskId.MAIN,
  TaskId.DAILY,
  TaskId.POWER
];

export const DIVERGENT_STATIONS: string[] = [
  '战斗', '精英', '事件', '奖励', '异常', '铸造', '空白', '商店', '财富'
];

export const DEFAULT_DIVERGENT_PRIORITY: Record<string, number> = {
  '战斗': 1,
  '精英': 1,
  '事件': 2,
  '奖励': 2,
  '异常': 2,
  '铸造': 2,
  '空白': 3,
  '商店': 3,
  '财富': 3
};

export const TECHNIQUE_CHOICES: number[] = [-1, 0, 1, 2];

export const QUEUE_CHOICES: number[] = [10, 20, 30, 45, 60, 90, 120, 0];

export const MAX_PLAN_ITEMS: number = 8;
export const MAX_PLAN_COUNT: number = 999;
export const MAX_SUPPORTS: number = 6;
export const MAX_TEAM: number = 12;
export const MAX_SCROLL_TIMES: number = 10;
export const MAX_ORNAMENT_DAYS: number = 7;
export const MAX_CODES: number = 20;
export const MAX_CODE_LENGTH: number = 32;
export const MAX_USED_CODES: number = 200;
export const MAX_QUEUE_MINUTES: number = 120;
export const DEFAULT_TIME_LIMIT_MINUTES: number = 240;
export const MAX_TIME_LIMIT_MINUTES: number = 1440;
export const MAX_DIVERGENT_LEVEL: number = 6;
export const MAX_CHALLENGE_TEAM_SIZE: number = 4;
export const MAX_UNKNOWABLE_DIFFICULTY: number = 6;
export const MAX_UNKNOWABLE_TEAM: number = 19;
export const MAX_UNKNOWABLE_REWRITE_LIMIT: number = 999;
export const MAX_UNKNOWABLE_COUNT: number = 99;
export const MAX_UNKNOWABLE_RESTARTS: number = 20;
export const REFRESH_HOUR: number = 4;
export const PAUSE_AUTO_STOP_MS: number = 3 * 60 * 1000;

@ObservedV2
export class ChallengeMember {
  @Trace key: string = '';
  @Trace technique: number = 0;

  constructor(key: string, technique: number = 0) {
    this.key = key;
    this.technique = technique;
  }

  clone(): ChallengeMember {
    return new ChallengeMember(this.key, this.technique);
  }
}

@ObservedV2
export class PlanItem {
  @Trace type: StageKind = StageKind.GOLDEN_CALYX;
  @Trace name: string = '';
  @Trace count: number = 1;

  constructor(type: StageKind, name: string, count: number) {
    this.type = type;
    this.name = name;
    this.count = count;
  }

  clone(): PlanItem {
    return new PlanItem(this.type, this.name, this.count);
  }
}

@ObservedV2
export class SupportEntry {
  @Trace key: string = '';
  @Trace owner: string = '';

  constructor(key: string, owner: string = '') {
    this.key = key;
    this.owner = owner;
  }

  clone(): SupportEntry {
    return new SupportEntry(this.key, this.owner);
  }
}

@ObservedV2
export class TeamRule {
  @Trace instance: string = '';
  @Trace team: number = 1;

  constructor(instance: string, team: number) {
    this.instance = instance;
    this.team = team;
  }

  clone(): TeamRule {
    return new TeamRule(this.instance, this.team);
  }
}

export class CatalogItem {
  id: string = '';
  title: string = '';
  detail: string = '';
  enabled: boolean = true;

  constructor(id: string, title: string, detail: string = '', enabled: boolean = true) {
    this.id = id;
    this.title = title;
    this.detail = detail;
    this.enabled = enabled;
  }
}

export class GameCatalog {
  instances: Map<StageKind, CatalogItem[]> = new Map<StageKind, CatalogItem[]>();
  characters: CatalogItem[] = [];

  getInstances(type: StageKind): CatalogItem[] {
    return this.instances.get(type) ?? [];
  }

  characterName(key: string): string {
    for (let i = 0; i < this.characters.length; i++) {
      if (this.characters[i].id === key) {
        return this.characters[i].title;
      }
    }
    return key;
  }

  instanceLabel(type: StageKind, name: string): string {
    if (type !== StageKind.CRIMSON_CALYX) {
      return name;
    }
    const items = this.getInstances(type);
    for (let i = 0; i < items.length; i++) {
      if (items[i].id === name && items[i].detail.length > 0) {
        return name + ' · ' + items[i].detail;
      }
    }
    return name;
  }

  static empty(): GameCatalog {
    return new GameCatalog();
  }
}

export class StepResult {
  step: StepId | null = null;
  name: string = '';
  status: StepStatus = StepStatus.PENDING;
  detail: string = '';
  startDay: number = 0;

  constructor(step: StepId | null, name: string, status: StepStatus, detail: string = '', startDay: number = 0) {
    this.step = step;
    this.name = name;
    this.status = status;
    this.detail = detail;
    this.startDay = startDay;
  }

  get listed(): boolean {
    return this.status !== StepStatus.DISABLED || this.startDay > 0;
  }
}

export class TeamSlot {
  mode: ChallengeMode | null = null;
  index: number = 1;

  constructor(mode: ChallengeMode | null, index: number) {
    this.mode = mode;
    this.index = index;
  }

  get key(): string {
    return this.mode === null ? 'MEMORY_ONE' : (this.mode + '.' + this.index.toString());
  }

  get partner(): TeamSlot | null {
    if (this.mode === null) {
      return null;
    }
    if (this.index === 1) {
      return new TeamSlot(this.mode, 2);
    }
    if (this.index === 2) {
      return new TeamSlot(this.mode, 1);
    }
    return null;
  }

  get example(): ChallengeMember[] {
    if (this.mode === null) {
      return defaultMemoryOneTeam();
    }
    if (this.index === 1) {
      return defaultChallengeTeam1();
    }
    if (this.index === 2) {
      return defaultChallengeTeam2();
    }
    return defaultChallengeTeam3();
  }

  static parse(raw: string): TeamSlot {
    if (raw === 'MEMORY_ONE' || raw.length === 0) {
      return new TeamSlot(null, 1);
    }
    const parts = raw.split('.');
    if (parts.length !== 2) {
      return new TeamSlot(null, 1);
    }
    let mode: ChallengeMode | null = null;
    for (let i = 0; i < ALL_CHALLENGE_MODES.length; i++) {
      if (ALL_CHALLENGE_MODES[i] === parts[0]) {
        mode = ALL_CHALLENGE_MODES[i];
      }
    }
    const idx = Number(parts[1]);
    if (mode === null || Number.isNaN(idx) || idx < 1 || idx > 3) {
      return new TeamSlot(null, 1);
    }
    return new TeamSlot(mode, Math.floor(idx));
  }
}

export function defaultMemoryOneTeam(): ChallengeMember[] {
  return [
    new ChallengeMember('DanHeng', -1),
    new ChallengeMember('Natasha', 0),
    new ChallengeMember('March7th', 0),
    new ChallengeMember('Asta', 0)
  ];
}

export function defaultChallengeTeam1(): ChallengeMember[] {
  return [
    new ChallengeMember('Asta', -1),
    new ChallengeMember('JingYuan', 1),
    new ChallengeMember('Tingyun', 2),
    new ChallengeMember('Huohuo', 1)
  ];
}

export function defaultChallengeTeam2(): ChallengeMember[] {
  return [
    new ChallengeMember('FuXuan', 1),
    new ChallengeMember('Bronya', 1),
    new ChallengeMember('Pela', -1),
    new ChallengeMember('Qingque', 1)
  ];
}

export function defaultChallengeTeam3(): ChallengeMember[] {
  return [new ChallengeMember('DanHeng', -1)];
}

export function instanceTypeName(type: StageKind): string {
  switch (type) {
    case StageKind.GOLDEN_CALYX: return '拟造花萼（金）';
    case StageKind.CRIMSON_CALYX: return '拟造花萼（赤）';
    case StageKind.STAGNANT_SHADOW: return '凝滞虚影';
    case StageKind.CAVERN: return '侵蚀隧洞';
    case StageKind.ORNAMENT: return '饰品提取';
    case StageKind.ECHO: return '历战余响';
  }
}

export function instanceTypeOf(typeName: string): StageKind | null {
  for (let i = 0; i < ALL_INSTANCE_TYPES.length; i++) {
    if (instanceTypeName(ALL_INSTANCE_TYPES[i]) === typeName) {
      return ALL_INSTANCE_TYPES[i];
    }
  }
  return null;
}

export function instanceCost(type: StageKind): number {
  switch (type) {
    case StageKind.GOLDEN_CALYX:
    case StageKind.CRIMSON_CALYX: return 10;
    case StageKind.STAGNANT_SHADOW:
    case StageKind.ECHO: return 30;
    case StageKind.CAVERN:
    case StageKind.ORNAMENT: return 40;
  }
}

export function instanceFixedCost(type: StageKind): number {
  if (type === StageKind.ORNAMENT || type === StageKind.ECHO) {
    return 0;
  }
  return instanceCost(type);
}

export function instanceMaxBatch(type: StageKind): number {
  switch (type) {
    case StageKind.GOLDEN_CALYX:
    case StageKind.CRIMSON_CALYX: return 24;
    case StageKind.STAGNANT_SHADOW: return 8;
    case StageKind.CAVERN:
    case StageKind.ORNAMENT: return 6;
    case StageKind.ECHO: return 3;
  }
}

export function taskIdTitle(task: TaskId): string {
  switch (task) {
    case TaskId.MAIN: return '完整运行';
    case TaskId.ROUTINE: return '日常';
    case TaskId.DAILY: return '每日实训';
    case TaskId.POWER: return '清体力';
    case TaskId.REDEEM: return '兑换码';
    case TaskId.CURRENCY_WARS: return '货币战争';
    case TaskId.CURRENCY_WARS_LOOP: return '货币战争循环';
    case TaskId.DIVERGENT: return '差分宇宙';
    case TaskId.DIVERGENT_LOOP: return '差分宇宙循环';
    case TaskId.FORGOTTEN_HALL: return '混沌回忆';
    case TaskId.PURE_FICTION: return '虚构叙事';
    case TaskId.APOCALYPTIC: return '末日幻影';
    case TaskId.UNKNOWABLE: return '模拟宇宙·不可知域';
    case TaskId.DREAMLAND: return '二相乐园游梦记';
  }
}

export function taskIdDetail(task: TaskId): string {
  switch (task) {
    case TaskId.MAIN: return '日常，再加上已加入的周常、月常';
    case TaskId.DAILY: return '只做每日实训';
    case TaskId.POWER: return '只清体力';
    default: return '每天做：清体力、领取奖励、每日实训等';
  }
}

export function taskPageTitle(page: TaskPage): string {
  switch (page) {
    case TaskPage.ROUTINE: return '日常';
    case TaskPage.MAIN: return '完整运行';
    case TaskPage.DAILY: return '每日实训';
    case TaskPage.POWER: return '清体力';
    case TaskPage.REDEEM: return '兑换码';
    case TaskPage.CURRENCY_WARS: return '货币战争';
    case TaskPage.DIVERGENT: return '差分宇宙';
    case TaskPage.CHALLENGE: return '逐光捡金';
    case TaskPage.UNKNOWABLE: return '模拟宇宙·不可知域';
    case TaskPage.DREAMLAND: return '二相乐园游梦记';
    case TaskPage.REWARDS: return '领取奖励';
    case TaskPage.ACTIVITY: return '活动';
    case TaskPage.ASSETS: return '资产管理';
  }
}

export function taskPageIcon(page: TaskPage): Resource {
  switch (page) {
    case TaskPage.ROUTINE: return AppSymbols.ROUTINE;
    case TaskPage.MAIN: return AppSymbols.FULL_RUN;
    case TaskPage.DAILY: return AppSymbols.CALENDAR;
    case TaskPage.POWER: return AppSymbols.BOLT;
    case TaskPage.REDEEM: return AppSymbols.TICKET;
    case TaskPage.CURRENCY_WARS: return AppSymbols.COINS;
    case TaskPage.DIVERGENT: return AppSymbols.PLANET;
    case TaskPage.CHALLENGE: return AppSymbols.TROPHY;
    case TaskPage.UNKNOWABLE: return AppSymbols.WAND;
    case TaskPage.DREAMLAND: return AppSymbols.STAR;
    case TaskPage.REWARDS: return AppSymbols.GIFT;
    case TaskPage.ACTIVITY: return AppSymbols.SPARKLE;
    case TaskPage.ASSETS: return AppSymbols.BAG;
  }
}

export function taskIdPage(task: TaskId): TaskPage {
  switch (task) {
    case TaskId.MAIN: return TaskPage.MAIN;
    case TaskId.ROUTINE: return TaskPage.ROUTINE;
    case TaskId.DAILY: return TaskPage.DAILY;
    case TaskId.POWER: return TaskPage.POWER;
    case TaskId.REDEEM: return TaskPage.REDEEM;
    case TaskId.CURRENCY_WARS:
    case TaskId.CURRENCY_WARS_LOOP: return TaskPage.CURRENCY_WARS;
    case TaskId.DIVERGENT:
    case TaskId.DIVERGENT_LOOP: return TaskPage.DIVERGENT;
    case TaskId.FORGOTTEN_HALL:
    case TaskId.PURE_FICTION:
    case TaskId.APOCALYPTIC: return TaskPage.CHALLENGE;
    case TaskId.UNKNOWABLE: return TaskPage.UNKNOWABLE;
    case TaskId.DREAMLAND: return TaskPage.DREAMLAND;
  }
}

export function taskPageContains(page: TaskPage, task: TaskId): boolean {
  return taskIdPage(task) === page;
}

export function stepIdTitle(id: StepId): string {
  switch (id) {
    case StepId.REDEMPTION: return '兑换码';
    case StepId.RELIC_CLEANUP: return '每周遗器清理';
    case StepId.BUILD_TARGET: return '读取培养目标';
    case StepId.ACTIVITY: return '活动';
    case StepId.ECHO: return '历战余响';
    case StepId.POWER: return '清体力';
    case StepId.RESIN: return '合成自塑尘脂';
    case StepId.EMBER: return '余烬兑换';
    case StepId.CURRENCY_WARS: return '货币战争';
    case StepId.DIVERGENT: return '差分宇宙';
    case StepId.FORGOTTEN_HALL: return '混沌回忆';
    case StepId.PURE_FICTION: return '虚构叙事';
    case StepId.APOCALYPTIC: return '末日幻影';
    case StepId.REWARDS: return '领取奖励';
    case StepId.DAILY: return '每日实训';
    case StepId.UNKNOWABLE: return '模拟宇宙·不可知域';
    case StepId.DREAMLAND: return '二相乐园游梦记';
  }
}

export function stepIdOfPythonName(name: string): StepId | null {
  switch (name) {
    case '兑换码': return StepId.REDEMPTION;
    case '每周遗器清理': return StepId.RELIC_CLEANUP;
    case '培养目标':
    case '读取培养目标': return StepId.BUILD_TARGET;
    case '活动': return StepId.ACTIVITY;
    case '历战余响': return StepId.ECHO;
    case '清体力': return StepId.POWER;
    case '合成自塑尘脂': return StepId.RESIN;
    case '余烬兑换': return StepId.EMBER;
    case '货币战争':
    case '货币战争积分奖励': return StepId.CURRENCY_WARS;
    case '差分宇宙':
    case '差分宇宙积分奖励': return StepId.DIVERGENT;
    case '混沌回忆': return StepId.FORGOTTEN_HALL;
    case '虚构叙事': return StepId.PURE_FICTION;
    case '末日幻影': return StepId.APOCALYPTIC;
    case '日常领奖':
    case '领取奖励': return StepId.REWARDS;
    case '每日实训': return StepId.DAILY;
    case '模拟宇宙·不可知域': return StepId.UNKNOWABLE;
    case '二相乐园游梦记': return StepId.DREAMLAND;
    default: return null;
  }
}

export function challengeModeTitle(mode: ChallengeMode): string {
  switch (mode) {
    case ChallengeMode.FORGOTTEN_HALL: return '混沌回忆';
    case ChallengeMode.PURE_FICTION: return '虚构叙事';
    case ChallengeMode.APOCALYPTIC: return '末日幻影';
  }
}

export function challengeModeMaxLevel(mode: ChallengeMode): number {
  return mode === ChallengeMode.FORGOTTEN_HALL ? 12 : 4;
}

export function challengeModeStamp(mode: ChallengeMode): string {
  switch (mode) {
    case ChallengeMode.FORGOTTEN_HALL: return StampKeys.FORGOTTEN_HALL;
    case ChallengeMode.PURE_FICTION: return StampKeys.PURE_FICTION;
    case ChallengeMode.APOCALYPTIC: return StampKeys.APOCALYPTIC;
  }
}

export function challengeModeTask(mode: ChallengeMode): TaskId {
  switch (mode) {
    case ChallengeMode.FORGOTTEN_HALL: return TaskId.FORGOTTEN_HALL;
    case ChallengeMode.PURE_FICTION: return TaskId.PURE_FICTION;
    case ChallengeMode.APOCALYPTIC: return TaskId.APOCALYPTIC;
  }
}

export function teamLabel(index: number): string {
  if (index === 1) {
    return '队伍一';
  }
  if (index === 2) {
    return '队伍二';
  }
  return '队伍三';
}

export function techniqueLabel(technique: number): string {
  if (technique === -1) {
    return '秘技 / 开怪';
  }
  if (technique === 0) {
    return '无操作';
  }
  return '秘技 ' + technique.toString() + ' 次';
}

export function techniqueBadge(technique: number): string {
  if (technique === -1) {
    return '开';
  }
  if (technique > 0) {
    return '×' + technique.toString();
  }
  return '';
}

export function weekdayLabel(day: number): string {
  const names = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];
  const idx = day - 1;
  if (idx >= 0 && idx < names.length) {
    return names[idx];
  }
  return '周一';
}

export function todayIsoWeekday(): number {
  const jsDay = new Date().getDay(); // 0=Sun..6=Sat
  return jsDay === 0 ? 7 : jsDay;
}

export function minutesLabel(minutes: number): string {
  return minutes === 0 ? '不限时' : (minutes.toString() + ' 分钟');
}

export function cloudQueueLabel(minutes: number): string {
  return minutes === 0 ? '无限制' : (minutes.toString() + ' 分钟');
}

export function buildTargetSchemeLabel(val: string): string {
  return val === 'drop' ? '掉落物识别' : '副本名称识别';
}

export function cwTypeLabel(val: string): string {
  return val === 'normal' ? '标准博弈' : '超频博弈';
}

export function cwDifficultyLabel(val: string): string {
  switch (val) {
    case 'current': return '当前职级';
    case 'highest': return '最高职级';
    case 'promotion_cap': return '晋升点封顶档';
    default: return '最低职级';
  }
}

export function cwStrategyLabel(val: string): string {
  switch (val) {
    case 's2_anaxa_high': return '连击那刻夏';
    case 's2_anaxa_a820': return '那刻夏（A820）';
    default: return '默认';
  }
}

export function cwInvestmentLabel(val: string): string {
  return val === 'catalog' ? '图鉴优先' : '策略优先';
}

export function cwUnfinishedLabel(val: string): string {
  return val === 'resume' ? '继续进度' : '结算后重新开局';
}

export function divergentTypeLabel(val: string): string {
  return val === 'normal' ? '常规演算' : '周期演算';
}

export function unknowableModeLabel(val: string): string {
  return val === '庸众集' ? '庸众集' : '分形档案';
}

export class CwPreset {
  id: string;
  title: string;
  detail: string;
  type: string;
  difficulty: string;
  strategy: string;
  fast: boolean;

  constructor(id: string, title: string, detail: string, type: string, difficulty: string, strategy: string, fast: boolean) {
    this.id = id;
    this.title = title;
    this.detail = detail;
    this.type = type;
    this.difficulty = difficulty;
    this.strategy = strategy;
    this.fast = fast;
  }

  matches(cfg: TaskConfig): boolean {
    return cfg.currencyWarsType === this.type &&
      cfg.currencyWarsDifficulty === this.difficulty &&
      cfg.currencyWarsStrategy === this.strategy &&
      cfg.currencyWarsFastMode === this.fast;
  }

  applyTo(cfg: TaskConfig): void {
    cfg.currencyWarsType = this.type;
    cfg.currencyWarsDifficulty = this.difficulty;
    cfg.currencyWarsStrategy = this.strategy;
    cfg.currencyWarsFastMode = this.fast;
  }
}

export const CW_PRESETS: CwPreset[] = [
  new CwPreset('WEEKLY', '刷周积分', '超频博弈、最低职级、默认策略，开启速通模式', 'overclock', 'lowest', 'default', true),
  new CwPreset('PROMOTION', '刷晋升点', '超频博弈、晋升点封顶档、连击那刻夏', 'overclock', 'promotion_cap', 's2_anaxa_high', false),
  new CwPreset('RANK', '冲职级', '标准博弈、最高职级、连击那刻夏', 'normal', 'highest', 's2_anaxa_high', false)
];

export function isDue(cycle: Cycle, lastMillis: number): boolean {
  if (lastMillis <= 0) {
    return true;
  }
  const now = new Date();
  const last = new Date(lastMillis);
  const next = new Date(last.getFullYear(), last.getMonth(), last.getDate(), REFRESH_HOUR, 0, 0, 0);
  if (cycle === Cycle.DAY) {
    if (last.getHours() >= REFRESH_HOUR) {
      next.setDate(next.getDate() + 1);
    }
  } else if (cycle === Cycle.WEEK) {
    const jsDay = last.getDay();
    const weekday = jsDay === 0 ? 6 : jsDay - 1; // 0=Mon..6=Sun
    if (!(weekday === 0 && last.getHours() < REFRESH_HOUR)) {
      const addDays = weekday === 0 ? 7 : 7 - weekday;
      next.setDate(next.getDate() + addDays);
    }
  } else {
    if (!(last.getDate() === 1 && last.getHours() < REFRESH_HOUR)) {
      next.setMonth(next.getMonth() + 1);
      next.setDate(1);
    } else {
      next.setDate(1);
    }
  }
  return now.getTime() >= next.getTime();
}

export function formatRecordTime(millis: number): string {
  if (millis <= 0) {
    return '还没有记录';
  }
  const d = new Date(millis);
  const now = new Date();
  const hh = d.getHours().toString().padStart(2, '0');
  const mm = d.getMinutes().toString().padStart(2, '0');
  const clock = hh + ':' + mm;
  const sameDay = d.getFullYear() === now.getFullYear() && d.getMonth() === now.getMonth() && d.getDate() === now.getDate();
  if (sameDay) {
    return '今天 ' + clock;
  }
  const yesterday = new Date(now.getFullYear(), now.getMonth(), now.getDate() - 1);
  if (d.getFullYear() === yesterday.getFullYear() && d.getMonth() === yesterday.getMonth() && d.getDate() === yesterday.getDate()) {
    return '昨天 ' + clock;
  }
  if (d.getFullYear() === now.getFullYear()) {
    return (d.getMonth() + 1).toString() + '月' + d.getDate().toString() + '日 ' + clock;
  }
  return d.getFullYear().toString() + '年' + (d.getMonth() + 1).toString() + '月' + d.getDate().toString() + '日 ' + clock;
}

export function parseRedemptionCodes(text: string): string[] {
  const tokens = text.split(/[\s,，、;；]+/);
  const result: string[] = [];
  for (let i = 0; i < tokens.length; i++) {
    const cleaned = tokens[i].replace(/[^A-Za-z0-9\u4e00-\u9fff]/g, '');
    if (cleaned.length > 0 && cleaned.length <= MAX_CODE_LENGTH && result.indexOf(cleaned) < 0) {
      result.push(cleaned);
      if (result.length >= MAX_CODES) {
        break;
      }
    }
  }
  return result;
}

export function encodeMembers(team: ChallengeMember[]): Array<Array<string | number>> {
  const out: Array<Array<string | number>> = [];
  for (let i = 0; i < team.length; i++) {
    out.push([team[i].key, team[i].technique]);
  }
  return out;
}

export function decodeMembers(raw: Object | null | undefined, fallback: ChallengeMember[]): ChallengeMember[] {
  if (!Array.isArray(raw)) {
    return fallback;
  }
  const out: ChallengeMember[] = [];
  const seen: string[] = [];
  for (let i = 0; i < raw.length; i++) {
    const row = raw[i] as Object[];
    if (Array.isArray(row) && row.length === 2 && typeof row[0] === 'string') {
      const k = row[0] as string;
      const tech = Number(row[1]);
      if (k.length > 0 && !Number.isNaN(tech) && tech >= -1 && tech <= 10 && seen.indexOf(k) < 0) {
        seen.push(k);
        out.push(new ChallengeMember(k, Math.floor(tech)));
        if (out.length >= MAX_CHALLENGE_TEAM_SIZE) {
          break;
        }
      }
    }
  }
  return out.length > 0 ? out : fallback;
}

export function membersEqual(a: ChallengeMember[], b: ChallengeMember[]): boolean {
  if (a.length !== b.length) {
    return false;
  }
  for (let i = 0; i < a.length; i++) {
    if (a[i].key !== b[i].key || a[i].technique !== b[i].technique) {
      return false;
    }
  }
  return true;
}

export function withTeamMember(team: ChallengeMember[], position: number, key: string): ChallengeMember[] {
  if (key.length === 0) {
    return team;
  }
  for (let i = 0; i < team.length; i++) {
    if (team[i].key === key) {
      return team;
    }
  }
  const out: ChallengeMember[] = [];
  for (let i = 0; i < team.length; i++) {
    if (i === position) {
      out.push(new ChallengeMember(key, team[i].technique));
    } else {
      out.push(team[i].clone());
    }
  }
  if (position >= team.length && out.length < MAX_CHALLENGE_TEAM_SIZE) {
    out.push(new ChallengeMember(key, 0));
  }
  return out;
}

export function withoutTeamMember(team: ChallengeMember[], position: number): ChallengeMember[] {
  if (team.length <= 1 || position < 0 || position >= team.length) {
    return team;
  }
  const out: ChallengeMember[] = [];
  for (let i = 0; i < team.length; i++) {
    if (i !== position) {
      out.push(team[i].clone());
    }
  }
  return out;
}

export function withTeamTechnique(team: ChallengeMember[], position: number, technique: number): ChallengeMember[] {
  const out: ChallengeMember[] = [];
  for (let i = 0; i < team.length; i++) {
    if (i === position) {
      out.push(new ChallengeMember(team[i].key, technique));
    } else if (technique === -1 && team[i].technique === -1) {
      out.push(new ChallengeMember(team[i].key, 0));
    } else {
      out.push(team[i].clone());
    }
  }
  return out;
}

@ObservedV2
export class TaskConfig {
  // Cloud game
  @Trace cloudPaidTime: boolean = false;
  @Trace cloudQueueMinutes: number = 0;
  @Trace cloudMobileData: boolean = false;
  @Trace cloudCompatibleMode: boolean = true;

  // Power
  @Trace powerEnable: boolean = true;
  @Trace powerPlan: PlanItem[] = [];
  @Trace planKeep: boolean = false;
  @Trace planContinue: boolean = true;
  @Trace instanceType: StageKind = StageKind.GOLDEN_CALYX;
  @Trace instanceNames: Record<string, string> = {
    'GOLDEN_CALYX': '回忆之蕾',
    'CRIMSON_CALYX': '收容舱段',
    'STAGNANT_SHADOW': '',
    'CAVERN': '睿治之径',
    'ORNAMENT': '永恒笑剧',
    'ECHO': '毁灭的开端'
  };
  @Trace buildTarget: boolean = false;
  @Trace buildTargetScheme: string = 'instance';
  @Trace ornamentDays: number = 1;
  @Trace targetFallback: boolean = false;
  @Trace reserve: boolean = false;
  @Trace fuel: boolean = false;
  @Trace preferFuelTickets: boolean = false;
  @Trace teamEnable: boolean = false;
  @Trace teamNumber: number = 6;
  @Trace teamRules: TeamRule[] = [];
  @Trace borrowEnable: boolean = false;
  @Trace borrowAlways: boolean = false;
  @Trace supports: SupportEntry[] = [];
  @Trace borrowScrollTimes: number = MAX_SCROLL_TIMES;
  @Trace echoEnable: boolean = false;
  @Trace echoStartDay: number = 1;
  @Trace teleportFirst: boolean = false;
  @Trace relicCleanup: boolean = false;
  @Trace relicWeeklyEnable: boolean = false;
  @Trace relicWeeklySmartDiscard: boolean = false;
  @Trace relicWeeklyDay: number = 1;
  @Trace challengeCounts: Record<string, number> = {
    'GOLDEN_CALYX': 24,
    'CRIMSON_CALYX': 24,
    'STAGNANT_SHADOW': 8,
    'CAVERN': 6,
    'ORNAMENT': 6,
    'ECHO': 3
  };
  @Trace autoBattle: boolean = true;

  // Rewards & Daily
  @Trace rewardEnable: boolean = true;
  @Trace dispatch: boolean = true;
  @Trace mail: boolean = true;
  @Trace assist: boolean = true;
  @Trace quest: boolean = true;
  @Trace srpass: boolean = true;
  @Trace redemption: boolean = true;
  @Trace redemptionCodes: string[] = [];
  @Trace usedCodes: string[] = [];
  @Trace message: boolean = false;
  @Trace achievement: boolean = false;
  @Trace dailyEnable: boolean = true;
  @Trace synthesis: boolean = true;
  @Trace memoryOneEnable: boolean = false;
  @Trace memoryOneTeam: ChallengeMember[] = defaultMemoryOneTeam();

  // Activity & Assets
  @Trace activityEnable: boolean = true;
  @Trace activityDailyCheckin: boolean = true;
  @Trace activityGardenOfPlenty: boolean = false;
  @Trace activityGardenOfPlentyType: StageKind = StageKind.GOLDEN_CALYX;
  @Trace activityRealmOfTheStrange: boolean = false;
  @Trace activityPlanarFissure: boolean = false;
  @Trace assetManagerEnable: boolean = false;
  @Trace assetResinEnable: boolean = false;
  @Trace assetEmberSpecialPass: boolean = false;
  @Trace assetEmberRegularPass: boolean = false;
  @Trace assetEmberTracksOfDestiny: boolean = false;

  // Currency Wars
  @Trace currencyWarsEnable: boolean = false;
  @Trace currencyWarsType: string = 'overclock';
  @Trace currencyWarsTimeLimit: number = DEFAULT_TIME_LIMIT_MINUTES;
  @Trace currencyWarsDifficulty: string = 'lowest';
  @Trace currencyWarsUnfinished: string = 'restart';
  @Trace currencyWarsBonusEnable: boolean = false;
  @Trace currencyWarsFastMode: boolean = false;
  @Trace currencyWarsInmatchGuide: boolean = false;
  @Trace currencyWarsStrategy: string = 'default';
  @Trace currencyWarsInvestment: string = 'strategy';
  @Trace currencyWarsTrailblazerName: string = '';

  // Divergent Universe
  @Trace weeklyDivergentEnable: boolean = false;
  @Trace weeklyDivergentType: string = 'cycle';
  @Trace weeklyDivergentLevel: number = 5;
  @Trace weeklyDivergentBonusEnable: boolean = false;
  @Trace divergentAutoSave: boolean = true;
  @Trace divergentStationPriorityEnable: boolean = false;
  @Trace divergentStationPriority: Record<string, number> = {
    '战斗': 1, '精英': 1, '事件': 2, '奖励': 2, '异常': 2,
    '铸造': 2, '空白': 3, '商店': 3, '财富': 3
  };
  @Trace divergentStationDisabled: string[] = [];

  // Challenges
  @Trace forgottenHallEnable: boolean = false;
  @Trace forgottenHallStellar: boolean = false;
  @Trace forgottenHallLevelStart: number = 10;
  @Trace forgottenHallLevelEnd: number = 12;
  @Trace forgottenHallTeam1: ChallengeMember[] = defaultChallengeTeam1();
  @Trace forgottenHallTeam2: ChallengeMember[] = defaultChallengeTeam2();
  @Trace forgottenHallTeam3: ChallengeMember[] = defaultChallengeTeam3();

  @Trace pureFictionEnable: boolean = false;
  @Trace pureFictionStellar: boolean = false;
  @Trace pureFictionLevelStart: number = 3;
  @Trace pureFictionLevelEnd: number = 4;
  @Trace pureFictionTeam1: ChallengeMember[] = defaultChallengeTeam1();
  @Trace pureFictionTeam2: ChallengeMember[] = defaultChallengeTeam2();
  @Trace pureFictionTeam3: ChallengeMember[] = defaultChallengeTeam3();

  @Trace apocalypticEnable: boolean = false;
  @Trace apocalypticStellar: boolean = false;
  @Trace apocalypticLevelStart: number = 3;
  @Trace apocalypticLevelEnd: number = 4;
  @Trace apocalypticTeam1: ChallengeMember[] = defaultChallengeTeam1();
  @Trace apocalypticTeam2: ChallengeMember[] = defaultChallengeTeam2();
  @Trace apocalypticTeam3: ChallengeMember[] = defaultChallengeTeam3();

  // Unknowable Domain
  @Trace unknowableMode: string = '分形档案';
  @Trace unknowableTendency: string = '终结技';
  @Trace unknowableDifficulty: number = 0;
  @Trace unknowableTeamNumber: number = 1;
  @Trace unknowableFourthPlane: boolean = false;
  @Trace unknowableWorkbench: boolean = true;
  @Trace unknowableRewriteLimit: number = 20;
  @Trace unknowableCount: number = 1;
  @Trace unknowableRetryDefeat: boolean = true;
  @Trace unknowableTimeLimit: number = DEFAULT_TIME_LIMIT_MINUTES;
  @Trace unknowableMaxRestarts: number = 3;

  setInstanceName(type: StageKind, name: string): void {
    const next: Record<string, string> = {};
    const keys = Object.keys(this.instanceNames);
    for (let i = 0; i < keys.length; i++) {
      next[keys[i]] = this.instanceNames[keys[i]];
    }
    next[type] = name;
    this.instanceNames = next;
  }

  setChallengeCount(type: StageKind, count: number): void {
    const next: Record<string, number> = {};
    const keys = Object.keys(this.challengeCounts);
    for (let i = 0; i < keys.length; i++) {
      next[keys[i]] = this.challengeCounts[keys[i]];
    }
    next[type] = count;
    this.challengeCounts = next;
  }

  setStationPriority(station: string, prio: number): void {
    const next: Record<string, number> = {};
    const keys = Object.keys(this.divergentStationPriority);
    for (let i = 0; i < keys.length; i++) {
      next[keys[i]] = this.divergentStationPriority[keys[i]];
    }
    next[station] = prio;
    this.divergentStationPriority = next;
  }

  resetStationPriorities(): void {
    const next: Record<string, number> = {};
    const keys = Object.keys(DEFAULT_DIVERGENT_PRIORITY);
    for (let i = 0; i < keys.length; i++) {
      next[keys[i]] = DEFAULT_DIVERGENT_PRIORITY[keys[i]];
    }
    this.divergentStationPriority = next;
    this.divergentStationDisabled = [];
  }

  instanceName(type: StageKind, catalog: GameCatalog): string {
    const stored = this.instanceNames[type] ?? '';
    const items = catalog.getInstances(type);
    for (let i = 0; i < items.length; i++) {
      if (items[i].id === stored) {
        return stored;
      }
    }
    if (items.length > 0) {
      return items[0].id;
    }
    return stored;
  }

  challengeCount(type: StageKind): number {
    const v = this.challengeCounts[type];
    if (v !== undefined && v >= 1 && v <= instanceMaxBatch(type)) {
      return v;
    }
    return instanceMaxBatch(type);
  }

  challengeEnabled(mode: ChallengeMode): boolean {
    if (mode === ChallengeMode.FORGOTTEN_HALL) return this.forgottenHallEnable;
    if (mode === ChallengeMode.PURE_FICTION) return this.pureFictionEnable;
    return this.apocalypticEnable;
  }

  setChallengeEnabled(mode: ChallengeMode, value: boolean): void {
    if (mode === ChallengeMode.FORGOTTEN_HALL) this.forgottenHallEnable = value;
    else if (mode === ChallengeMode.PURE_FICTION) this.pureFictionEnable = value;
    else this.apocalypticEnable = value;
  }

  challengeStellar(mode: ChallengeMode): boolean {
    if (mode === ChallengeMode.FORGOTTEN_HALL) return this.forgottenHallStellar;
    if (mode === ChallengeMode.PURE_FICTION) return this.pureFictionStellar;
    return this.apocalypticStellar;
  }

  setChallengeStellar(mode: ChallengeMode, value: boolean): void {
    if (mode === ChallengeMode.FORGOTTEN_HALL) this.forgottenHallStellar = value;
    else if (mode === ChallengeMode.PURE_FICTION) this.pureFictionStellar = value;
    else this.apocalypticStellar = value;
  }

  challengeLevelStart(mode: ChallengeMode): number {
    if (mode === ChallengeMode.FORGOTTEN_HALL) return this.forgottenHallLevelStart;
    if (mode === ChallengeMode.PURE_FICTION) return this.pureFictionLevelStart;
    return this.apocalypticLevelStart;
  }

  challengeLevelEnd(mode: ChallengeMode): number {
    if (mode === ChallengeMode.FORGOTTEN_HALL) return this.forgottenHallLevelEnd;
    if (mode === ChallengeMode.PURE_FICTION) return this.pureFictionLevelEnd;
    return this.apocalypticLevelEnd;
  }

  setChallengeLevels(mode: ChallengeMode, start: number, end: number): void {
    if (mode === ChallengeMode.FORGOTTEN_HALL) {
      this.forgottenHallLevelStart = start;
      this.forgottenHallLevelEnd = end;
    } else if (mode === ChallengeMode.PURE_FICTION) {
      this.pureFictionLevelStart = start;
      this.pureFictionLevelEnd = end;
    } else {
      this.apocalypticLevelStart = start;
      this.apocalypticLevelEnd = end;
    }
  }

  getTeam(slot: TeamSlot): ChallengeMember[] {
    if (slot.mode === null) return this.memoryOneTeam;
    if (slot.mode === ChallengeMode.FORGOTTEN_HALL) {
      if (slot.index === 1) return this.forgottenHallTeam1;
      if (slot.index === 2) return this.forgottenHallTeam2;
      return this.forgottenHallTeam3;
    }
    if (slot.mode === ChallengeMode.PURE_FICTION) {
      if (slot.index === 1) return this.pureFictionTeam1;
      if (slot.index === 2) return this.pureFictionTeam2;
      return this.pureFictionTeam3;
    }
    if (slot.index === 1) return this.apocalypticTeam1;
    if (slot.index === 2) return this.apocalypticTeam2;
    return this.apocalypticTeam3;
  }

  setTeam(slot: TeamSlot, team: ChallengeMember[]): void {
    if (slot.mode === null) {
      this.memoryOneTeam = team;
      return;
    }
    if (slot.mode === ChallengeMode.FORGOTTEN_HALL) {
      if (slot.index === 1) this.forgottenHallTeam1 = team;
      else if (slot.index === 2) this.forgottenHallTeam2 = team;
      else this.forgottenHallTeam3 = team;
      return;
    }
    if (slot.mode === ChallengeMode.PURE_FICTION) {
      if (slot.index === 1) this.pureFictionTeam1 = team;
      else if (slot.index === 2) this.pureFictionTeam2 = team;
      else this.pureFictionTeam3 = team;
      return;
    }
    if (slot.index === 1) this.apocalypticTeam1 = team;
    else if (slot.index === 2) this.apocalypticTeam2 = team;
    else this.apocalypticTeam3 = team;
  }

  usedCodesForCn(): string[] {
    const out: string[] = [];
    for (let i = 0; i < this.usedCodes.length; i++) {
      if (!this.usedCodes[i].startsWith('global:')) {
        out.push(this.usedCodes[i]);
      }
    }
    return out;
  }

  clearCnUsedCodes(): void {
    const out: string[] = [];
    for (let i = 0; i < this.usedCodes.length; i++) {
      if (this.usedCodes[i].startsWith('global:')) {
        out.push(this.usedCodes[i]);
      }
    }
    this.usedCodes = out;
  }

  mergeFetchedCodes(fetched: string[]): number {
    const existingSet: Record<string, boolean> = {};
    for (let i = 0; i < this.redemptionCodes.length; i++) {
      existingSet[this.redemptionCodes[i]] = true;
    }
    const usedSet: Record<string, boolean> = {};
    for (let i = 0; i < this.usedCodes.length; i++) {
      usedSet[this.usedCodes[i]] = true;
    }
    const merged: string[] = [];
    for (let i = 0; i < this.redemptionCodes.length; i++) {
      if (!usedSet[this.redemptionCodes[i]]) {
        merged.push(this.redemptionCodes[i]);
      }
    }
    let added = 0;
    for (let i = 0; i < fetched.length; i++) {
      const code = fetched[i];
      if (!usedSet[code] && !existingSet[code] && merged.indexOf(code) < 0 && merged.length < MAX_CODES) {
        merged.push(code);
        added += 1;
      }
    }
    this.redemptionCodes = merged;
    return added;
  }

  toPythonSettings(catalog: GameCatalog): Record<string, Object> {
    const instNames: Record<string, string> = {};
    const counts: Record<string, number> = {};
    for (let i = 0; i < ALL_INSTANCE_TYPES.length; i++) {
      const t = ALL_INSTANCE_TYPES[i];
      const tn = instanceTypeName(t);
      instNames[tn] = this.instanceName(t, catalog);
      counts[tn] = this.challengeCount(t);
    }
    const planArr: Array<Array<string | number>> = [];
    for (let i = 0; i < this.powerPlan.length; i++) {
      planArr.push([instanceTypeName(this.powerPlan[i].type), this.powerPlan[i].name, this.powerPlan[i].count]);
    }
    const rulesArr: Array<Record<string, Object>> = [];
    for (let i = 0; i < this.teamRules.length; i++) {
      rulesArr.push({ 'instance_name': this.teamRules[i].instance, 'team_number': this.teamRules[i].team });
    }
    const supportsArr: Array<string[]> = [];
    for (let i = 0; i < this.supports.length; i++) {
      supportsArr.push([this.supports[i].key, this.supports[i].owner]);
    }
    const prio: Record<string, number> = {};
    for (let i = 0; i < DIVERGENT_STATIONS.length; i++) {
      const s = DIVERGENT_STATIONS[i];
      prio[s] = this.divergentStationPriority[s] ?? DEFAULT_DIVERGENT_PRIORITY[s] ?? 2;
    }

    const out: Record<string, Object> = {};
    out['power_enable'] = this.powerEnable;
    out['power_plan'] = planArr;
    out['power_plan_keep'] = this.planKeep;
    out['power_plan_continue'] = this.planContinue;
    out['instance_type'] = instanceTypeName(this.instanceType);
    out['instance_names'] = instNames;
    out['use_reserved_trailblaze_power'] = this.reserve;
    out['use_fuel'] = this.fuel;
    out['prefer_fuel_tickets'] = this.preferFuelTickets;
    out['build_target_enable'] = this.buildTarget;
    out['build_target_scheme'] = this.buildTargetScheme;
    out['build_target_ornament_weekly_count'] = this.ornamentDays;
    out['build_target_use_user_instance_when_only_erosion_and_ornament'] = this.targetFallback;
    out['instance_team_enable'] = this.teamEnable;
    out['instance_team_number'] = this.teamNumber.toString();
    out['instance_teams'] = rulesArr;
    out['borrow_enable'] = this.borrowEnable && this.supports.length > 0;
    out['borrow_character_enable'] = this.borrowAlways;
    out['borrow_friends'] = supportsArr;
    out['borrow_scroll_times'] = this.borrowScrollTimes;
    out['echo_of_war_enable'] = this.echoEnable;
    out['echo_of_war_start_day_of_week'] = this.echoStartDay;
    out['tp_before_instance'] = this.teleportFirst;
    out['relic_bag_cleanup_enable'] = this.relicCleanup;
    out['break_down_level_four_relicset'] = this.relicWeeklyEnable;
    out['weekly_relic_smart_discard_enable'] = this.relicWeeklySmartDiscard;
    out['weekly_relic_cleanup_day_of_week'] = this.relicWeeklyDay;
    out['instance_names_challenge_count'] = counts;
    out['auto_battle_detect_enable'] = this.autoBattle;
    out['reward_enable'] = this.rewardEnable;
    out['reward_dispatch_enable'] = this.dispatch;
    out['reward_mail_enable'] = this.mail;
    out['reward_assist_enable'] = this.assist;
    out['reward_quest_enable'] = this.quest;
    out['reward_srpass_enable'] = this.srpass;
    out['reward_redemption_code_enable'] = this.redemption;
    out['reward_message_enable'] = this.message;
    out['reward_achievement_enable'] = this.achievement;
    out['redemption_code'] = this.redemptionCodes.slice();
    out['already_used_codes'] = this.usedCodes.slice();
    out['daily_enable'] = this.dailyEnable;
    out['daily_material_enable'] = this.synthesis;
    out['daily_memory_one_enable'] = this.memoryOneEnable;
    out['daily_memory_one_team'] = encodeMembers(this.memoryOneTeam);
    out['adb_game_client'] = 'cn';
    out['cloud_game_use_paid_time'] = this.cloudPaidTime;
    out['cloud_game_max_queue_time'] = this.cloudQueueMinutes;
    out['cloud_game_use_mobile_data'] = this.cloudMobileData;
    out['cloud_game_compatible_mode'] = this.cloudCompatibleMode;
    out['activity_enable'] = this.activityEnable;
    out['activity_dailycheckin_enable'] = this.activityDailyCheckin;
    out['activity_gardenofplenty_enable'] = this.activityGardenOfPlenty;
    out['activity_gardenofplenty_instance_type'] = instanceTypeName(this.activityGardenOfPlentyType);
    out['activity_realmofthestrange_enable'] = this.activityRealmOfTheStrange;
    out['activity_planarfissure_enable'] = this.activityPlanarFissure;
    out['asset_manager_enable'] = this.assetManagerEnable;
    out['asset_self_molding_resin_enable'] = this.assetResinEnable;
    out['asset_ember_special_pass_enable'] = this.assetEmberSpecialPass;
    out['asset_ember_regular_pass_enable'] = this.assetEmberRegularPass;
    out['asset_ember_tracks_of_destiny_enable'] = this.assetEmberTracksOfDestiny;
    out['currencywars_enable'] = this.currencyWarsEnable;
    out['currencywars_type'] = this.currencyWarsType;
    out['currencywars_time_limit'] = this.currencyWarsTimeLimit;
    out['currencywars_rank_difficulty'] = this.currencyWarsDifficulty;
    out['currencywars_unfinished_match'] = this.currencyWarsUnfinished;
    out['currencywars_bonus_enable'] = this.currencyWarsBonusEnable;
    out['currencywars_fast_mode'] = this.currencyWarsFastMode;
    out['currencywars_inmatch_guide'] = this.currencyWarsInmatchGuide;
    out['currencywars_strategy'] = this.currencyWarsStrategy;
    out['currencywars_investment_priority'] = this.currencyWarsInvestment;
    out['currencywars_remembrance_trailblazer_name'] = this.currencyWarsTrailblazerName;
    out['weekly_divergent_enable'] = this.weeklyDivergentEnable;
    out['weekly_divergent_type'] = this.weeklyDivergentType;
    out['weekly_divergent_level'] = this.weeklyDivergentLevel;
    out['weekly_divergent_bonus_enable'] = this.weeklyDivergentBonusEnable;
    out['divergent_auto_save_enable'] = this.divergentAutoSave;
    out['divergent_station_priority_enable'] = this.divergentStationPriorityEnable;
    out['divergent_station_priority'] = prio;
    out['divergent_station_disabled'] = this.divergentStationDisabled.slice();
    out['forgottenhall_enable'] = this.forgottenHallEnable;
    out['forgottenhall_stellar_enable'] = this.forgottenHallStellar;
    out['forgottenhall_level'] = [this.forgottenHallLevelStart, this.forgottenHallLevelEnd];
    out['forgottenhall_team1'] = encodeMembers(this.forgottenHallTeam1);
    out['forgottenhall_team2'] = encodeMembers(this.forgottenHallTeam2);
    out['forgottenhall_team3'] = encodeMembers(this.forgottenHallTeam3);
    out['purefiction_enable'] = this.pureFictionEnable;
    out['purefiction_stellar_enable'] = this.pureFictionStellar;
    out['purefiction_level'] = [this.pureFictionLevelStart, this.pureFictionLevelEnd];
    out['purefiction_team1'] = encodeMembers(this.pureFictionTeam1);
    out['purefiction_team2'] = encodeMembers(this.pureFictionTeam2);
    out['purefiction_team3'] = encodeMembers(this.pureFictionTeam3);
    out['apocalyptic_enable'] = this.apocalypticEnable;
    out['apocalyptic_stellar_enable'] = this.apocalypticStellar;
    out['apocalyptic_level'] = [this.apocalypticLevelStart, this.apocalypticLevelEnd];
    out['apocalyptic_team1'] = encodeMembers(this.apocalypticTeam1);
    out['apocalyptic_team2'] = encodeMembers(this.apocalypticTeam2);
    out['apocalyptic_team3'] = encodeMembers(this.apocalypticTeam3);
    out['unknowable_mode'] = this.unknowableMode;
    out['unknowable_tendency'] = this.unknowableTendency;
    out['unknowable_difficulty'] = this.unknowableDifficulty;
    out['unknowable_team_number'] = this.unknowableTeamNumber;
    out['unknowable_fourth_plane'] = this.unknowableFourthPlane;
    out['unknowable_workbench'] = this.unknowableWorkbench;
    out['unknowable_rewrite_limit'] = this.unknowableRewriteLimit;
    out['unknowable_count'] = this.unknowableCount;
    out['unknowable_retry_defeat'] = this.unknowableRetryDefeat;
    out['unknowable_time_limit'] = this.unknowableTimeLimit;
    out['unknowable_max_restarts'] = this.unknowableMaxRestarts;
    return out;
  }

  applyPythonSettings(raw: Record<string, Object | null | undefined>): void {
    const b = (k: string, fb: boolean): boolean => {
      const v = raw[k];
      return typeof v === 'boolean' ? v : fb;
    };
    const n = (k: string, min: number, max: number, fb: number): number => {
      const v = raw[k];
      if (typeof v === 'number' && Number.isFinite(v)) {
        const iv = Math.floor(v);
        if (iv >= min && iv <= max) return iv;
      }
      if (typeof v === 'string') {
        const parsed = Number(v);
        if (!Number.isNaN(parsed) && parsed >= min && parsed <= max) return Math.floor(parsed);
      }
      return fb;
    };
    const s = (k: string, fb: string): string => {
      const v = raw[k];
      return typeof v === 'string' && v.length > 0 ? v : fb;
    };

    this.powerEnable = b('power_enable', this.powerEnable);
    this.planKeep = b('power_plan_keep', this.planKeep);
    this.planContinue = b('power_plan_continue', this.planContinue);
    const planRaw = raw['power_plan'];
    if (Array.isArray(planRaw)) {
      const parsedPlan: PlanItem[] = [];
      for (let i = 0; i < planRaw.length; i++) {
        const row = planRaw[i] as Object[];
        if (Array.isArray(row) && row.length === 3 && typeof row[0] === 'string' && typeof row[1] === 'string') {
          const t = instanceTypeOf(row[0] as string);
          const nm = row[1] as string;
          const cnt = Number(row[2]);
          if (t !== null && nm.length > 0 && nm !== '无' && !Number.isNaN(cnt) && cnt >= 1 && cnt <= MAX_PLAN_COUNT) {
            parsedPlan.push(new PlanItem(t, nm, Math.floor(cnt)));
          }
        }
      }
      this.powerPlan = parsedPlan.slice(0, MAX_PLAN_ITEMS);
    }
    const instTypeRaw = raw['instance_type'];
    if (typeof instTypeRaw === 'string') {
      const it = instanceTypeOf(instTypeRaw);
      if (it !== null && it !== StageKind.ECHO) {
        this.instanceType = it;
      }
    }
    const instNamesRaw = raw['instance_names'];
    if (instNamesRaw !== undefined && instNamesRaw !== null && typeof instNamesRaw === 'object' && !Array.isArray(instNamesRaw)) {
      const dict = instNamesRaw as Record<string, Object>;
      const nextNames: Record<string, string> = {};
      const oldKeys = Object.keys(this.instanceNames);
      for (let i = 0; i < oldKeys.length; i++) {
        nextNames[oldKeys[i]] = this.instanceNames[oldKeys[i]];
      }
      for (let i = 0; i < ALL_INSTANCE_TYPES.length; i++) {
        const t = ALL_INSTANCE_TYPES[i];
        const v = dict[instanceTypeName(t)];
        if (typeof v === 'string' && v.length > 0 && v !== '无') {
          nextNames[t] = v;
        }
      }
      this.instanceNames = nextNames;
    }
    this.reserve = b('use_reserved_trailblaze_power', this.reserve);
    this.fuel = b('use_fuel', this.fuel);
    this.preferFuelTickets = b('prefer_fuel_tickets', this.preferFuelTickets);
    this.buildTarget = b('build_target_enable', this.buildTarget);
    this.buildTargetScheme = s('build_target_scheme', this.buildTargetScheme);
    this.ornamentDays = n('build_target_ornament_weekly_count', 0, MAX_ORNAMENT_DAYS, this.ornamentDays);
    this.targetFallback = b('build_target_use_user_instance_when_only_erosion_and_ornament', this.targetFallback);
    this.teamEnable = b('instance_team_enable', this.teamEnable);
    this.teamNumber = n('instance_team_number', 1, MAX_TEAM, this.teamNumber);
    const rulesRaw = raw['instance_teams'];
    if (Array.isArray(rulesRaw)) {
      const parsedRules: TeamRule[] = [];
      for (let i = 0; i < rulesRaw.length; i++) {
        const r = rulesRaw[i] as Record<string, Object>;
        if (r !== null && typeof r === 'object') {
          const nm = r['instance_name'];
          const tm = Number(r['team_number']);
          if (typeof nm === 'string' && nm.length > 0 && !Number.isNaN(tm) && tm >= 1 && tm <= MAX_TEAM) {
            parsedRules.push(new TeamRule(nm, Math.floor(tm)));
          }
        }
      }
      this.teamRules = parsedRules;
    }
    this.borrowEnable = b('borrow_enable', this.borrowEnable);
    this.borrowAlways = b('borrow_character_enable', this.borrowAlways);
    const supRaw = raw['borrow_friends'];
    if (Array.isArray(supRaw)) {
      const parsedSup: SupportEntry[] = [];
      for (let i = 0; i < supRaw.length; i++) {
        const row = supRaw[i] as Object[];
        if (Array.isArray(row) && row.length >= 2 && typeof row[0] === 'string') {
          parsedSup.push(new SupportEntry(row[0] as string, typeof row[1] === 'string' ? row[1] as string : ''));
        }
      }
      this.supports = parsedSup.slice(0, MAX_SUPPORTS);
    }
    this.borrowScrollTimes = n('borrow_scroll_times', 1, MAX_SCROLL_TIMES, this.borrowScrollTimes);
    this.echoEnable = b('echo_of_war_enable', this.echoEnable);
    this.echoStartDay = n('echo_of_war_start_day_of_week', 1, 7, this.echoStartDay);
    this.teleportFirst = b('tp_before_instance', this.teleportFirst);
    this.relicCleanup = b('relic_bag_cleanup_enable', this.relicCleanup);
    this.relicWeeklyEnable = b('break_down_level_four_relicset', this.relicWeeklyEnable);
    this.relicWeeklySmartDiscard = b('weekly_relic_smart_discard_enable', this.relicWeeklySmartDiscard);
    this.relicWeeklyDay = n('weekly_relic_cleanup_day_of_week', 1, 7, this.relicWeeklyDay);
    const cntRaw = raw['instance_names_challenge_count'];
    if (cntRaw !== undefined && cntRaw !== null && typeof cntRaw === 'object' && !Array.isArray(cntRaw)) {
      const dict = cntRaw as Record<string, Object>;
      const nextCounts: Record<string, number> = {};
      const oldKeys = Object.keys(this.challengeCounts);
      for (let i = 0; i < oldKeys.length; i++) {
        nextCounts[oldKeys[i]] = this.challengeCounts[oldKeys[i]];
      }
      for (let i = 0; i < ALL_INSTANCE_TYPES.length; i++) {
        const t = ALL_INSTANCE_TYPES[i];
        const v = Number(dict[instanceTypeName(t)]);
        if (!Number.isNaN(v) && v >= 1 && v <= instanceMaxBatch(t)) {
          nextCounts[t] = Math.floor(v);
        }
      }
      this.challengeCounts = nextCounts;
    }
    this.autoBattle = b('auto_battle_detect_enable', this.autoBattle);
    this.rewardEnable = b('reward_enable', this.rewardEnable);
    this.dispatch = b('reward_dispatch_enable', this.dispatch);
    this.mail = b('reward_mail_enable', this.mail);
    this.assist = b('reward_assist_enable', this.assist);
    this.quest = b('reward_quest_enable', this.quest);
    this.srpass = b('reward_srpass_enable', this.srpass);
    this.redemption = b('reward_redemption_code_enable', this.redemption);
    this.message = b('reward_message_enable', this.message);
    this.achievement = b('reward_achievement_enable', this.achievement);
    const rcRaw = raw['redemption_code'];
    if (Array.isArray(rcRaw)) {
      this.redemptionCodes = parseRedemptionCodes(rcRaw.map((x: Object) => String(x)).join('\n'));
    }
    const ucRaw = raw['already_used_codes'];
    if (Array.isArray(ucRaw)) {
      const parsedUsed: string[] = [];
      for (let i = 0; i < ucRaw.length; i++) {
        if (typeof ucRaw[i] === 'string' && (ucRaw[i] as string).length > 0 && parsedUsed.indexOf(ucRaw[i] as string) < 0) {
          parsedUsed.push(ucRaw[i] as string);
        }
      }
      this.usedCodes = parsedUsed.slice(-MAX_USED_CODES);
    }
    this.dailyEnable = b('daily_enable', this.dailyEnable);
    this.synthesis = b('daily_material_enable', this.synthesis);
    this.memoryOneEnable = b('daily_memory_one_enable', this.memoryOneEnable);
    this.memoryOneTeam = decodeMembers(raw['daily_memory_one_team'], this.memoryOneTeam);

    this.cloudPaidTime = b('cloud_game_use_paid_time', this.cloudPaidTime);
    this.cloudQueueMinutes = n('cloud_game_max_queue_time', 0, MAX_QUEUE_MINUTES, this.cloudQueueMinutes);
    this.cloudMobileData = b('cloud_game_use_mobile_data', this.cloudMobileData);
    this.cloudCompatibleMode = b('cloud_game_compatible_mode', this.cloudCompatibleMode);

    this.activityEnable = b('activity_enable', this.activityEnable);
    this.activityDailyCheckin = b('activity_dailycheckin_enable', this.activityDailyCheckin);
    this.activityGardenOfPlenty = b('activity_gardenofplenty_enable', this.activityGardenOfPlenty);
    const gType = raw['activity_gardenofplenty_instance_type'];
    if (typeof gType === 'string') {
      const parsedG = instanceTypeOf(gType);
      if (parsedG === StageKind.GOLDEN_CALYX || parsedG === StageKind.CRIMSON_CALYX) {
        this.activityGardenOfPlentyType = parsedG;
      }
    }
    this.activityRealmOfTheStrange = b('activity_realmofthestrange_enable', this.activityRealmOfTheStrange);
    this.activityPlanarFissure = b('activity_planarfissure_enable', this.activityPlanarFissure);
    this.assetManagerEnable = b('asset_manager_enable', this.assetManagerEnable);
    this.assetResinEnable = b('asset_self_molding_resin_enable', this.assetResinEnable);
    this.assetEmberSpecialPass = b('asset_ember_special_pass_enable', this.assetEmberSpecialPass);
    this.assetEmberRegularPass = b('asset_ember_regular_pass_enable', this.assetEmberRegularPass);
    this.assetEmberTracksOfDestiny = b('asset_ember_tracks_of_destiny_enable', this.assetEmberTracksOfDestiny);

    this.currencyWarsEnable = b('currencywars_enable', this.currencyWarsEnable);
    this.currencyWarsType = s('currencywars_type', this.currencyWarsType);
    this.currencyWarsTimeLimit = n('currencywars_time_limit', 0, MAX_TIME_LIMIT_MINUTES, this.currencyWarsTimeLimit);
    this.currencyWarsDifficulty = s('currencywars_rank_difficulty', this.currencyWarsDifficulty);
    this.currencyWarsUnfinished = s('currencywars_unfinished_match', this.currencyWarsUnfinished);
    this.currencyWarsBonusEnable = b('currencywars_bonus_enable', this.currencyWarsBonusEnable);
    this.currencyWarsFastMode = b('currencywars_fast_mode', this.currencyWarsFastMode);
    this.currencyWarsInmatchGuide = b('currencywars_inmatch_guide', this.currencyWarsInmatchGuide);
    this.currencyWarsStrategy = s('currencywars_strategy', this.currencyWarsStrategy);
    this.currencyWarsInvestment = s('currencywars_investment_priority', this.currencyWarsInvestment);
    this.currencyWarsTrailblazerName = typeof raw['currencywars_remembrance_trailblazer_name'] === 'string'
      ? raw['currencywars_remembrance_trailblazer_name'] as string : this.currencyWarsTrailblazerName;

    this.weeklyDivergentEnable = b('weekly_divergent_enable', this.weeklyDivergentEnable);
    this.weeklyDivergentType = s('weekly_divergent_type', this.weeklyDivergentType);
    this.weeklyDivergentLevel = n('weekly_divergent_level', 1, MAX_DIVERGENT_LEVEL, this.weeklyDivergentLevel);
    this.weeklyDivergentBonusEnable = b('weekly_divergent_bonus_enable', this.weeklyDivergentBonusEnable);
    this.divergentAutoSave = b('divergent_auto_save_enable', this.divergentAutoSave);
    this.divergentStationPriorityEnable = b('divergent_station_priority_enable', this.divergentStationPriorityEnable);
    const prioRaw = raw['divergent_station_priority'];
    if (prioRaw !== undefined && prioRaw !== null && typeof prioRaw === 'object' && !Array.isArray(prioRaw)) {
      const dict = prioRaw as Record<string, Object>;
      const nextPrio: Record<string, number> = {};
      const oldKeys = Object.keys(this.divergentStationPriority);
      for (let i = 0; i < oldKeys.length; i++) {
        nextPrio[oldKeys[i]] = this.divergentStationPriority[oldKeys[i]];
      }
      for (let i = 0; i < DIVERGENT_STATIONS.length; i++) {
        const st = DIVERGENT_STATIONS[i];
        const v = Number(dict[st]);
        if (!Number.isNaN(v) && v >= 1 && v <= DIVERGENT_STATIONS.length) {
          nextPrio[st] = Math.floor(v);
        }
      }
      this.divergentStationPriority = nextPrio;
    }
    const disRaw = raw['divergent_station_disabled'];
    if (Array.isArray(disRaw)) {
      const parsedDis: string[] = [];
      for (let i = 0; i < disRaw.length; i++) {
        const st = disRaw[i] as string;
        if (typeof st === 'string' && DIVERGENT_STATIONS.indexOf(st) >= 0 && parsedDis.indexOf(st) < 0) {
          parsedDis.push(st);
        }
      }
      this.divergentStationDisabled = parsedDis;
    }

    this.forgottenHallEnable = b('forgottenhall_enable', this.forgottenHallEnable);
    this.forgottenHallStellar = b('forgottenhall_stellar_enable', this.forgottenHallStellar);
    const fhLv = raw['forgottenhall_level'];
    if (Array.isArray(fhLv) && fhLv.length >= 2) {
      const a = Number(fhLv[0]);
      const z = Number(fhLv[1]);
      if (!Number.isNaN(a) && !Number.isNaN(z) && a >= 1 && z >= a && z <= 12) {
        this.forgottenHallLevelStart = Math.floor(a);
        this.forgottenHallLevelEnd = Math.floor(z);
      }
    }
    this.forgottenHallTeam1 = decodeMembers(raw['forgottenhall_team1'], this.forgottenHallTeam1);
    this.forgottenHallTeam2 = decodeMembers(raw['forgottenhall_team2'], this.forgottenHallTeam2);
    this.forgottenHallTeam3 = decodeMembers(raw['forgottenhall_team3'], this.forgottenHallTeam3);

    this.pureFictionEnable = b('purefiction_enable', this.pureFictionEnable);
    this.pureFictionStellar = b('purefiction_stellar_enable', this.pureFictionStellar);
    const pfLv = raw['purefiction_level'];
    if (Array.isArray(pfLv) && pfLv.length >= 2) {
      const a = Number(pfLv[0]);
      const z = Number(pfLv[1]);
      if (!Number.isNaN(a) && !Number.isNaN(z) && a >= 1 && z >= a && z <= 4) {
        this.pureFictionLevelStart = Math.floor(a);
        this.pureFictionLevelEnd = Math.floor(z);
      }
    }
    this.pureFictionTeam1 = decodeMembers(raw['purefiction_team1'], this.pureFictionTeam1);
    this.pureFictionTeam2 = decodeMembers(raw['purefiction_team2'], this.pureFictionTeam2);
    this.pureFictionTeam3 = decodeMembers(raw['purefiction_team3'], this.pureFictionTeam3);

    this.apocalypticEnable = b('apocalyptic_enable', this.apocalypticEnable);
    this.apocalypticStellar = b('apocalyptic_stellar_enable', this.apocalypticStellar);
    const apLv = raw['apocalyptic_level'];
    if (Array.isArray(apLv) && apLv.length >= 2) {
      const a = Number(apLv[0]);
      const z = Number(apLv[1]);
      if (!Number.isNaN(a) && !Number.isNaN(z) && a >= 1 && z >= a && z <= 4) {
        this.apocalypticLevelStart = Math.floor(a);
        this.apocalypticLevelEnd = Math.floor(z);
      }
    }
    this.apocalypticTeam1 = decodeMembers(raw['apocalyptic_team1'], this.apocalypticTeam1);
    this.apocalypticTeam2 = decodeMembers(raw['apocalyptic_team2'], this.apocalypticTeam2);
    this.apocalypticTeam3 = decodeMembers(raw['apocalyptic_team3'], this.apocalypticTeam3);

    this.unknowableMode = s('unknowable_mode', this.unknowableMode);
    this.unknowableTendency = s('unknowable_tendency', this.unknowableTendency);
    this.unknowableDifficulty = n('unknowable_difficulty', 0, MAX_UNKNOWABLE_DIFFICULTY, this.unknowableDifficulty);
    this.unknowableTeamNumber = n('unknowable_team_number', 1, MAX_UNKNOWABLE_TEAM, this.unknowableTeamNumber);
    this.unknowableFourthPlane = b('unknowable_fourth_plane', this.unknowableFourthPlane);
    this.unknowableWorkbench = b('unknowable_workbench', this.unknowableWorkbench);
    this.unknowableRewriteLimit = n('unknowable_rewrite_limit', 0, MAX_UNKNOWABLE_REWRITE_LIMIT, this.unknowableRewriteLimit);
    this.unknowableCount = n('unknowable_count', 1, MAX_UNKNOWABLE_COUNT, this.unknowableCount);
    this.unknowableRetryDefeat = b('unknowable_retry_defeat', this.unknowableRetryDefeat);
    this.unknowableTimeLimit = n('unknowable_time_limit', 0, MAX_TIME_LIMIT_MINUTES, this.unknowableTimeLimit);
    this.unknowableMaxRestarts = n('unknowable_max_restarts', 0, MAX_UNKNOWABLE_RESTARTS, this.unknowableMaxRestarts);
  }
}

export function plannedSteps(task: TaskId, config: TaskConfig, today: number = todayIsoWeekday()): StepResult[] {
  const mk = (id: StepId, enabled: boolean, startDay: number = 0): StepResult => {
    const status = (enabled && startDay === 0) ? StepStatus.PENDING : StepStatus.DISABLED;
    return new StepResult(id, stepIdTitle(id), status, '', startDay);
  };
  const daily = config.dailyEnable || (config.rewardEnable && config.quest);
  const activity = config.activityEnable && (
    config.activityDailyCheckin || config.activityGardenOfPlenty ||
    config.activityRealmOfTheStrange || config.activityPlanarFissure
  );
  const rewards = config.rewardEnable && (
    config.dispatch || config.mail || config.assist ||
    config.srpass || config.message || config.achievement
  );
  const echo = config.powerEnable && config.echoEnable;
  const relicWeekly = config.powerEnable && config.relicWeeklyEnable;

  if (task === TaskId.MAIN) {
    const resin = config.assetManagerEnable && config.assetResinEnable;
    const ember = config.assetManagerEnable && (
      config.assetEmberSpecialPass || config.assetEmberRegularPass || config.assetEmberTracksOfDestiny
    );
    return [
      mk(StepId.REDEMPTION, config.rewardEnable && config.redemption),
      mk(StepId.RELIC_CLEANUP, relicWeekly, (relicWeekly && today < config.relicWeeklyDay) ? config.relicWeeklyDay : 0),
      mk(StepId.BUILD_TARGET, config.powerEnable && config.buildTarget),
      mk(StepId.ACTIVITY, activity),
      mk(StepId.ECHO, echo, (echo && today < config.echoStartDay) ? config.echoStartDay : 0),
      mk(StepId.POWER, config.powerEnable),
      mk(StepId.RESIN, resin),
      mk(StepId.EMBER, ember),
      mk(StepId.CURRENCY_WARS, config.currencyWarsEnable),
      mk(StepId.DIVERGENT, config.weeklyDivergentEnable),
      mk(StepId.FORGOTTEN_HALL, config.forgottenHallEnable),
      mk(StepId.PURE_FICTION, config.pureFictionEnable),
      mk(StepId.APOCALYPTIC, config.apocalypticEnable),
      mk(StepId.REWARDS, rewards),
      mk(StepId.DAILY, daily)
    ];
  }
  if (task === TaskId.ROUTINE) {
    return [
      mk(StepId.REDEMPTION, config.rewardEnable && config.redemption),
      mk(StepId.RELIC_CLEANUP, relicWeekly, (relicWeekly && today < config.relicWeeklyDay) ? config.relicWeeklyDay : 0),
      mk(StepId.BUILD_TARGET, config.powerEnable && config.buildTarget),
      mk(StepId.ACTIVITY, activity),
      mk(StepId.ECHO, echo, (echo && today < config.echoStartDay) ? config.echoStartDay : 0),
      mk(StepId.POWER, config.powerEnable),
      mk(StepId.REWARDS, rewards),
      mk(StepId.DAILY, daily)
    ];
  }
  if (task === TaskId.DAILY) return [mk(StepId.DAILY, daily)];
  if (task === TaskId.POWER) return [mk(StepId.POWER, true)];
  if (task === TaskId.REDEEM) return [mk(StepId.REDEMPTION, config.redemptionCodes.length > 0)];
  if (task === TaskId.CURRENCY_WARS || task === TaskId.CURRENCY_WARS_LOOP) return [mk(StepId.CURRENCY_WARS, true)];
  if (task === TaskId.DIVERGENT || task === TaskId.DIVERGENT_LOOP) return [mk(StepId.DIVERGENT, true)];
  if (task === TaskId.FORGOTTEN_HALL) return [mk(StepId.FORGOTTEN_HALL, true)];
  if (task === TaskId.PURE_FICTION) return [mk(StepId.PURE_FICTION, true)];
  if (task === TaskId.APOCALYPTIC) return [mk(StepId.APOCALYPTIC, true)];
  if (task === TaskId.DREAMLAND) return [mk(StepId.DREAMLAND, true)];
  return [mk(StepId.UNKNOWABLE, true)];
}

export function isStepsIdle(steps: StepResult[]): boolean {
  for (let i = 0; i < steps.length; i++) {
    if (steps[i].status === StepStatus.PENDING) {
      return false;
    }
  }
  return true;
}

export function planSizeText(plan: PlanItem[]): string {
  let total = 0;
  for (let i = 0; i < plan.length; i++) {
    total += plan[i].count;
  }
  return plan.length.toString() + ' 项，共 ' + total.toString() + ' 次';
}

export function stepsBrief(steps: StepResult[]): string {
  const names: string[] = [];
  for (let i = 0; i < steps.length; i++) {
    if (steps[i].status === StepStatus.PENDING) {
      names.push(steps[i].name);
    }
  }
  if (names.length === 0) {
    return '现在什么都不会做，点开打开要做的事';
  }
  return '一次做完：' + names.join('、');
}

export function mainExtras(config: TaskConfig): string[] {
  const steps = plannedSteps(TaskId.MAIN, config);
  const extraIds: StepId[] = [
    StepId.CURRENCY_WARS, StepId.DIVERGENT, StepId.FORGOTTEN_HALL,
    StepId.PURE_FICTION, StepId.APOCALYPTIC, StepId.RESIN, StepId.EMBER
  ];
  const names: string[] = [];
  for (let i = 0; i < steps.length; i++) {
    if (steps[i].status === StepStatus.PENDING && steps[i].step !== null && extraIds.indexOf(steps[i].step as StepId) >= 0) {
      names.push(steps[i].name);
    }
  }
  return names;
}

export function mainBrief(config: TaskConfig): string {
  const extras = mainExtras(config);
  if (extras.length === 0) {
    return '现在和日常一样，还没加入周常、月常';
  }
  return '日常，再加上' + extras.join('、');
}

export function dailyBrief(config: TaskConfig): string {
  if (config.dailyEnable && config.rewardEnable && config.quest) {
    return '补做还没完成的实训任务，领取活跃度和礼盒';
  }
  if (config.dailyEnable) {
    return '补做还没完成的实训任务，不领取奖励';
  }
  if (config.rewardEnable && config.quest) {
    return '只领取已经完成的实训奖励';
  }
  return '现在什么都不会做';
}

export function dailySummary(config: TaskConfig): string {
  if (config.dailyEnable && config.memoryOneEnable) {
    return '通过「回忆一」补做实训任务';
  }
  if (config.dailyEnable && config.synthesis) {
    return '补做实训任务，合成材料';
  }
  if (config.dailyEnable) {
    return '补做实训任务';
  }
  return '不补做实训任务';
}

export function powerBrief(config: TaskConfig, catalog: GameCatalog): string {
  const name = catalog.instanceLabel(config.instanceType, config.instanceName(config.instanceType, catalog));
  const plan = config.powerPlan;
  let main = '';
  if (plan.length === 0 && config.buildTarget) {
    main = '按培养目标刷到开拓力不够，读不到时刷「' + name + '」';
  } else if (plan.length === 0) {
    main = '一直刷「' + name + '」，直到开拓力不够再打一次';
  } else if (config.planContinue && config.buildTarget) {
    main = '先打体力计划（' + planSizeText(plan) + '），再按培养目标刷到开拓力不够';
  } else if (config.planContinue) {
    main = '先打体力计划（' + planSizeText(plan) + '），再刷「' + name + '」到开拓力不够';
  } else {
    main = '只打体力计划（' + planSizeText(plan) + '）';
  }
  if (config.reserve && config.fuel) {
    return main + '。会使用后备开拓力和燃料';
  }
  if (config.reserve) {
    return main + '。会使用后备开拓力';
  }
  if (config.fuel) {
    return main + '。会使用燃料';
  }
  return main;
}

export function powerSummary(config: TaskConfig, catalog: GameCatalog): string {
  const name = catalog.instanceLabel(config.instanceType, config.instanceName(config.instanceType, catalog));
  if (config.buildTarget) {
    return '按培养目标刷，读不到时刷「' + name + '」';
  }
  return instanceTypeName(config.instanceType) + ' · ' + name;
}

export function rewardsSummary(config: TaskConfig): string {
  if (!config.rewardEnable) {
    return '不领取奖励';
  }
  const list: string[] = [];
  if (config.dispatch) list.push('委托');
  if (config.mail) list.push('邮件');
  if (config.assist) list.push('支援');
  if (config.quest) list.push('每日实训');
  if (config.srpass) list.push('无名勋礼');
  if (config.redemption) list.push('兑换码');
  if (config.achievement) list.push('成就');
  if (config.message) list.push('短信');
  return list.length > 0 ? list.join('、') : '没有打开任何奖励';
}

export function activitySummary(config: TaskConfig): string {
  if (!config.activityEnable) {
    return '不检查活动';
  }
  const list: string[] = [];
  if (config.activityDailyCheckin) list.push('每日签到');
  if (config.activityGardenOfPlenty) list.push('花藏繁生');
  if (config.activityRealmOfTheStrange) list.push('异器盈界');
  if (config.activityPlanarFissure) list.push('位面分裂');
  return list.length > 0 ? list.join('、') : '没有打开任何活动';
}

export function assetsSummary(config: TaskConfig): string {
  if (!config.assetManagerEnable) {
    return '不做资产管理';
  }
  const list: string[] = [];
  if (config.assetResinEnable) list.push('自塑尘脂');
  if (config.assetEmberSpecialPass) list.push('星轨专票');
  if (config.assetEmberRegularPass) list.push('星轨通票');
  if (config.assetEmberTracksOfDestiny) list.push('命运的足迹');
  return list.length > 0 ? list.join('、') : '还没有打开要做的项目';
}

export function unknowableBrief(config: TaskConfig): string {
  if (config.unknowableMode === '庸众集') {
    return '庸众集 · 按顺序挑战六关';
  }
  return '分形档案 · 难题 ' + config.unknowableDifficulty.toString() + ' · 通关 ' + config.unknowableCount.toString() + ' 次';
}
