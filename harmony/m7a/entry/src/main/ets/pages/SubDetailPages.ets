import { HdsNavDestination, HdsNavDestinationTitleMode } from '@kit.UIDesignKit';
import { AppSymbols, ThemePalette, Tone, createSheetMaterial, createTitleBarStyle } from '../model/ThemeModels';
import {
  ALL_INSTANCE_TYPES,
  CatalogItem,
  ChallengeMember,
  DEFAULT_DIVERGENT_PRIORITY,
  DIVERGENT_STATIONS,
  StageKind,
  MAX_CHALLENGE_TEAM_SIZE,
  MAX_PLAN_COUNT,
  MAX_PLAN_ITEMS,
  MAX_TEAM,
  PlanItem,
  TECHNIQUE_CHOICES,
  TeamRule,
  TeamSlot,
  challengeModeTitle,
  instanceCost,
  instanceTypeName,
  teamLabel,
  techniqueLabel,
  withTeamMember,
  withTeamTechnique,
  withoutTeamMember
} from '../model/TaskModels';
import { WindowManager } from '../common/WindowManager';
import { computeLiveSmallLayout, hdsChildOffsetTop } from '../components/WebHostLayer';
import { AppStore, WebOverlayMode } from '../viewmodel/AppStore';
import {
  CharacterAvatar,
  NoticeCard,
  PanelCard,
  RowDivider,
  SectionHeader,
  SettingRow,
  SingleChoiceSheet,
  StepperControl,
  StepperRow,
  SwitchRow
} from '../components/ThemeComponents';

@ComponentV2
export struct PowerPlanPage {
  @Local sheetOpen: boolean = false;
  @Local sheetKind: string = ''; // type | name
  @Local draftType: StageKind = StageKind.GOLDEN_CALYX;
  @Local draftName: string = '';
  @Local draftCount: number = 1;
  @Local editingIndex: number = -1;
  private scroller: Scroller = new Scroller();
  private store: AppStore = AppStore.getInstance();
  private winMgr: WindowManager = WindowManager.getInstance();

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

  private totalPowerCost(): number {
    let sum = 0;
    const plan = this.store.config.powerPlan;
    for (let i = 0; i < plan.length; i++) {
      sum += instanceCost(plan[i].type) * plan[i].count;
    }
    return sum;
  }

  private openAdd(): void {
    this.editingIndex = -1;
    this.draftType = this.store.config.instanceType;
    this.draftName = this.store.config.instanceName(this.draftType, this.store.catalog);
    this.draftCount = 1;
    this.sheetKind = 'type';
    this.sheetOpen = true;
  }

  private moveItem(index: number, delta: number): void {
    const target = index + delta;
    const plan = this.store.config.powerPlan.slice();
    if (target < 0 || target >= plan.length) {
      return;
    }
    const tmp = plan[index];
    plan[index] = plan[target];
    plan[target] = tmp;
    this.store.config.powerPlan = plan;
    this.store.notifyConfigChanged();
  }

  private deleteItem(index: number): void {
    const next: PlanItem[] = [];
    for (let i = 0; i < this.store.config.powerPlan.length; i++) {
      if (i !== index) next.push(this.store.config.powerPlan[i]);
    }
    this.store.config.powerPlan = next;
    this.store.notifyConfigChanged();
  }

  @Builder
  private sheetBuilder() {
    if (this.sheetKind === 'type') {
      SingleChoiceSheet({
        title: '选择副本类型',
        items: ALL_INSTANCE_TYPES.map((t: StageKind) => new CatalogItem(t, instanceTypeName(t), '每次 ' + instanceCost(t).toString() + ' 开拓力')),
        selectedId: this.draftType,
        palette: this.palette,
        onSelect: (id: string) => {
          for (let i = 0; i < ALL_INSTANCE_TYPES.length; i++) {
            if (ALL_INSTANCE_TYPES[i] === id) {
              this.draftType = ALL_INSTANCE_TYPES[i];
            }
          }
          this.draftName = this.store.config.instanceName(this.draftType, this.store.catalog);
          this.sheetKind = 'name';
        },
        onClose: () => { this.sheetOpen = false; }
      })
    } else {
      SingleChoiceSheet({
        title: '选择关卡 · ' + instanceTypeName(this.draftType),
        items: this.store.catalog.getInstances(this.draftType),
        selectedId: this.draftName,
        showSearch: true,
        palette: this.palette,
        onSelect: (id: string) => {
          const item = new PlanItem(this.draftType, id, this.draftCount);
          const next = this.store.config.powerPlan.slice();
          if (this.editingIndex >= 0 && this.editingIndex < next.length) {
            next[this.editingIndex] = item;
          } else if (next.length < MAX_PLAN_ITEMS) {
            next.push(item);
          }
          this.store.config.powerPlan = next;
          this.store.notifyConfigChanged();
          this.sheetOpen = false;
        },
        onClose: () => { this.sheetOpen = false; }
      })
    }
  }

  build() {
    HdsNavDestination() {
      Scroll(this.scroller) {
        Column({ space: 10 }) {
          NoticeCard({
            text: this.store.config.powerPlan.length === 0
              ? '还没有计划项。最多可添加 8 项，按从上到下顺序挑战。'
              : ('共 ' + this.store.config.powerPlan.length.toString() + ' 项，预计消耗 ' + this.totalPowerCost().toString() + ' 开拓力。'),
            tone: Tone.NEUTRAL,
            palette: this.palette
          })

          PanelCard({ palette: this.palette, cardPadding: 0 }) {
            SwitchRow({
              title: '完成后保留计划',
              summary: '关闭时每完成一项会从列表移除',
              checked: this.store.config.planKeep,
              rowEnabled: !this.store.taskBusy,
              palette: this.palette,
              onChange: (v: boolean) => { this.store.config.planKeep = v; this.store.notifyConfigChanged(); }
            })
            RowDivider({ palette: this.palette })
            SwitchRow({
              title: '计划完成后继续清体力',
              summary: '按培养目标或默认副本消耗剩余开拓力',
              checked: this.store.config.planContinue,
              rowEnabled: !this.store.taskBusy,
              palette: this.palette,
              onChange: (v: boolean) => { this.store.config.planContinue = v; this.store.notifyConfigChanged(); }
            })
          }

          SectionHeader({
            title: '计划队列',
            note: this.store.config.powerPlan.length.toString() + ' / ' + MAX_PLAN_ITEMS.toString(),
            palette: this.palette
          })

          if (this.store.config.powerPlan.length > 0) {
            PanelCard({ palette: this.palette, cardPadding: 0 }) {
              ForEach(this.store.config.powerPlan, (item: PlanItem, idx: number) => {
                if (idx > 0) {
                  RowDivider({ palette: this.palette })
                }
                Column({ space: 8 }) {
                  Row({ space: 8 }) {
                    Column({ space: 2 }) {
                      Text(instanceTypeName(item.type))
                        .fontSize(12)
                        .fontColor(this.palette.primary)
                      Text(this.store.catalog.instanceLabel(item.type, item.name))
                        .fontSize(15)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(this.palette.onSurface)
                    }
                    .layoutWeight(1)
                    .alignItems(HorizontalAlign.Start)
                    .onClick(() => {
                      if (!this.store.taskBusy) {
                        this.editingIndex = idx;
                        this.draftType = item.type;
                        this.draftName = item.name;
                        this.draftCount = item.count;
                        this.sheetKind = 'type';
                        this.sheetOpen = true;
                      }
                    })

                    Button() {
                      SymbolGlyph(AppSymbols.ARROW_UP).fontSize(15).fontColor([idx > 0 ? this.palette.onSurface : this.palette.outline])
                    }
                    .type(ButtonType.Circle)
                    .width(32)
                    .height(32)
                    .backgroundColor(this.palette.surfaceHigh)
                    .enabled(idx > 0 && !this.store.taskBusy)
                    .onClick(() => this.moveItem(idx, -1))

                    Button() {
                      SymbolGlyph(AppSymbols.TRASH).fontSize(15).fontColor([this.palette.error])
                    }
                    .type(ButtonType.Circle)
                    .width(32)
                    .height(32)
                    .backgroundColor(this.palette.surfaceHigh)
                    .enabled(!this.store.taskBusy)
                    .onClick(() => this.deleteItem(idx))
                  }
                  .width('100%')

                  Row() {
                    Text('次数（预计 ' + (instanceCost(item.type) * item.count).toString() + ' 体力）')
                      .fontSize(12.5)
                      .fontColor(this.palette.onSurfaceVariant)
                      .layoutWeight(1)
                    StepperControl({
                      value: item.count,
                      minVal: 1,
                      maxVal: MAX_PLAN_COUNT,
                      ctrlEnabled: !this.store.taskBusy,
                      palette: this.palette,
                      onChange: (v: number) => {
                        const next = this.store.config.powerPlan.slice();
                        next[idx] = new PlanItem(item.type, item.name, v);
                        this.store.config.powerPlan = next;
                        this.store.notifyConfigChanged();
                      }
                    })
                  }
                  .width('100%')
                }
                .padding({ left: 16, right: 14, top: 12, bottom: 12 })
              }, (item: PlanItem, idx: number) => idx.toString() + '_' + item.type + '_' + item.name)
            }
          }

          Button() {
            Row({ space: 6 }) {
              SymbolGlyph(AppSymbols.PLUS).fontSize(18).fontColor([this.palette.onPrimaryContainer])
              Text('添加计划项').fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.palette.onPrimaryContainer)
            }
          }
          .width('100%')
          .height(50)
          .borderRadius(25)
          .backgroundColor(this.palette.primaryContainer)
          .enabled(!this.store.taskBusy && this.store.config.powerPlan.length < MAX_PLAN_ITEMS)
          .onClick(() => this.openAdd())
        }
        .width('100%')
        .constraintSize({ maxWidth: this.winMgr.isWide ? 840 : 680 })
        .padding({ left: 18, right: 18, top: this.topPadding(), bottom: 24 + this.winMgr.bottomInset })
        .alignSelf(ItemAlign.Center)
      }
      .width('100%')
      .height('100%')
      .clipContent(ContentClipMode.SAFE_AREA)
      .backgroundColor(this.palette.background)
      .scrollBar(BarState.Off)
      .bindSheet(this.sheetOpen, this.sheetBuilder(), {
        detents: [SheetSize.MEDIUM, SheetSize.LARGE],
        showClose: false,
        systemMaterial: createSheetMaterial(),
        onDisappear: () => { this.sheetOpen = false; }
      })
    }
    .titleMode(HdsNavDestinationTitleMode.MINI)
    .bindToScrollable([this.scroller])
    .titleBar({
      avoidLayoutSafeArea: true,
      enableComponentSafeArea: true,
      style: createTitleBarStyle(this.palette),
      content: { title: { mainTitle: '体力计划' } }
    })
    .backgroundColor(this.palette.background)
    .onBackPressed(() => { this.store.goBack(); return true; })
    .onDisAppear(() => { this.store.syncStackDepth(); })
  }
}

@ComponentV2
export struct TeamRulesPage {
  @Local sheetOpen: boolean = false;
  @Local sheetKind: string = ''; // type | name
  @Local draftType: StageKind = StageKind.GOLDEN_CALYX;
  private scroller: Scroller = new Scroller();
  private store: AppStore = AppStore.getInstance();
  private winMgr: WindowManager = WindowManager.getInstance();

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

  @Builder
  private sheetBuilder() {
    if (this.sheetKind === 'type') {
      SingleChoiceSheet({
        title: '选择副本类型',
        items: ALL_INSTANCE_TYPES.map((t: StageKind) => new CatalogItem(t, instanceTypeName(t))),
        selectedId: this.draftType,
        palette: this.palette,
        onSelect: (id: string) => {
          for (let i = 0; i < ALL_INSTANCE_TYPES.length; i++) {
            if (ALL_INSTANCE_TYPES[i] === id) this.draftType = ALL_INSTANCE_TYPES[i];
          }
          this.sheetKind = 'name';
        },
        onClose: () => { this.sheetOpen = false; }
      })
    } else {
      SingleChoiceSheet({
        title: '选择关卡',
        items: this.store.catalog.getInstances(this.draftType),
        selectedId: '',
        showSearch: true,
        palette: this.palette,
        onSelect: (id: string) => {
          const next = this.store.config.teamRules.slice();
          next.push(new TeamRule(id, this.store.config.teamNumber));
          this.store.config.teamRules = next;
          this.store.notifyConfigChanged();
          this.sheetOpen = false;
        },
        onClose: () => { this.sheetOpen = false; }
      })
    }
  }

  build() {
    HdsNavDestination() {
      Scroll(this.scroller) {
        Column({ space: 10 }) {
          NoticeCard({
            text: '当清体力刷到指定副本时，会自动切换到对应的队伍编号；未命中的副本使用默认队伍编号。',
            tone: Tone.NEUTRAL,
            palette: this.palette
          })

          if (this.store.config.teamRules.length > 0) {
            PanelCard({ palette: this.palette, cardPadding: 0 }) {
              ForEach(this.store.config.teamRules, (rule: TeamRule, idx: number) => {
                if (idx > 0) {
                  RowDivider({ palette: this.palette })
                }
                Row({ space: 10 }) {
                  Column({ space: 2 }) {
                    Text(rule.instance)
                      .fontSize(15)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.palette.onSurface)
                    Text('使用队伍 ' + rule.team.toString())
                      .fontSize(12)
                      .fontColor(this.palette.onSurfaceVariant)
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)

                  StepperControl({
                    value: rule.team,
                    minVal: 1,
                    maxVal: MAX_TEAM,
                    ctrlEnabled: !this.store.taskBusy,
                    palette: this.palette,
                    onChange: (v: number) => {
                      const next = this.store.config.teamRules.slice();
                      next[idx] = new TeamRule(rule.instance, v);
                      this.store.config.teamRules = next;
                      this.store.notifyConfigChanged();
                    }
                  })

                  Button() {
                    SymbolGlyph(AppSymbols.TRASH).fontSize(15).fontColor([this.palette.error])
                  }
                  .type(ButtonType.Circle)
                  .width(32)
                  .height(32)
                  .backgroundColor(this.palette.surfaceHigh)
                  .enabled(!this.store.taskBusy)
                  .onClick(() => {
                    const next: TeamRule[] = [];
                    for (let i = 0; i < this.store.config.teamRules.length; i++) {
                      if (i !== idx) next.push(this.store.config.teamRules[i]);
                    }
                    this.store.config.teamRules = next;
                    this.store.notifyConfigChanged();
                  })
                }
                .width('100%')
                .padding({ left: 16, right: 12, top: 10, bottom: 10 })
              }, (rule: TeamRule, idx: number) => idx.toString() + '_' + rule.instance)
            }
          }

          Button() {
            Row({ space: 6 }) {
              SymbolGlyph(AppSymbols.PLUS).fontSize(18).fontColor([this.palette.onPrimaryContainer])
              Text('添加规则').fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.palette.onPrimaryContainer)
            }
          }
          .width('100%')
          .height(50)
          .borderRadius(25)
          .backgroundColor(this.palette.primaryContainer)
          .enabled(!this.store.taskBusy)
          .onClick(() => {
            this.draftType = this.store.config.instanceType;
            this.sheetKind = 'type';
            this.sheetOpen = true;
          })
        }
        .width('100%')
        .constraintSize({ maxWidth: this.winMgr.isWide ? 840 : 680 })
        .padding({ left: 18, right: 18, top: this.topPadding(), bottom: 24 + this.winMgr.bottomInset })
        .alignSelf(ItemAlign.Center)
      }
      .width('100%')
      .height('100%')
      .clipContent(ContentClipMode.SAFE_AREA)
      .backgroundColor(this.palette.background)
      .scrollBar(BarState.Off)
      .bindSheet(this.sheetOpen, this.sheetBuilder(), {
        detents: [SheetSize.MEDIUM, SheetSize.LARGE],
        showClose: false,
        systemMaterial: createSheetMaterial(),
        onDisappear: () => { this.sheetOpen = false; }
      })
    }
    .titleMode(HdsNavDestinationTitleMode.MINI)
    .bindToScrollable([this.scroller])
    .titleBar({
      avoidLayoutSafeArea: true,
      enableComponentSafeArea: true,
      style: createTitleBarStyle(this.palette),
      content: { title: { mainTitle: '指定队伍规则' } }
    })
    .backgroundColor(this.palette.background)
    .onBackPressed(() => { this.store.goBack(); return true; })
    .onDisAppear(() => { this.store.syncStackDepth(); })
  }
}

@ComponentV2
export struct TeamEditorPage {
  @Param rawArg: string = 'MEMORY_ONE';
  @Local sheetOpen: boolean = false;
  @Local sheetKind: string = ''; // member | technique
  @Local editPos: number = 0;
  private scroller: Scroller = new Scroller();
  private store: AppStore = AppStore.getInstance();
  private winMgr: WindowManager = WindowManager.getInstance();

  private get palette(): ThemePalette {
    return this.store.palette;
  }

  private slot(): TeamSlot {
    return TeamSlot.parse(this.rawArg);
  }

  private teamTitle(): string {
    const sl = this.slot();
    if (sl.mode === null) {
      return '回忆一配队';
    }
    return challengeModeTitle(sl.mode) + ' · ' + teamLabel(sl.index);
  }

  private currentTeam(): ChallengeMember[] {
    const _v = this.store.configVersion;
    if (_v < 0) return [];
    return this.store.config.getTeam(this.slot());
  }

  private partnerKeys(): string[] {
    const p = this.slot().partner;
    if (p === null) {
      return [];
    }
    return this.store.config.getTeam(p).map((m: ChallengeMember) => m.key);
  }

  private memberChoices(): CatalogItem[] {
    const cur = this.currentTeam();
    const blocked: string[] = this.partnerKeys();
    const out: CatalogItem[] = [];
    for (let i = 0; i < this.store.catalog.characters.length; i++) {
      const ch = this.store.catalog.characters[i];
      const inCurrent = cur.some((m: ChallengeMember) => m.key === ch.id && cur.indexOf(m) !== this.editPos);
      const inPartner = blocked.indexOf(ch.id) >= 0;
      const detail = inPartner ? '已在另一队使用' : (inCurrent ? '已在本队中' : '');
      out.push(new CatalogItem(ch.id, ch.title, detail, !inPartner && !inCurrent));
    }
    return out;
  }

  private swapWith(otherIndex: number): void {
    const sl = this.slot();
    if (sl.mode === null || otherIndex === sl.index) {
      return;
    }
    const otherSlot = new TeamSlot(sl.mode, otherIndex);
    const a = this.store.config.getTeam(sl).map((m: ChallengeMember) => m.clone());
    const b = this.store.config.getTeam(otherSlot).map((m: ChallengeMember) => m.clone());
    this.store.config.setTeam(sl, b);
    this.store.config.setTeam(otherSlot, a);
    this.store.notifyConfigChanged();
    this.store.showToast('已与' + teamLabel(otherIndex) + '互换');
  }

  private topPadding(): number {
    if (this.store.webOverlayMode === WebOverlayMode.LIVE_SMALL) {
      const raw = computeLiveSmallLayout(this.winMgr.widthVp, this.winMgr.topInset, this.winMgr.isWide, this.store.contentOffsetLeft).reservedTop;
      return Math.max(10, raw - hdsChildOffsetTop(this.winMgr));
    }
    return 10;
  }

  @Builder
  private sheetBuilder() {
    if (this.sheetKind === 'member') {
      SingleChoiceSheet({
        title: this.editPos >= this.currentTeam().length ? '添加角色' : '更换角色',
        items: this.memberChoices(),
        selectedId: this.editPos < this.currentTeam().length ? this.currentTeam()[this.editPos].key : '',
        showSearch: true,
        showAvatars: true,
        palette: this.palette,
        onSelect: (id: string) => {
          const updated = withTeamMember(this.currentTeam(), this.editPos, id);
          this.store.config.setTeam(this.slot(), updated);
          this.store.notifyConfigChanged();
          this.sheetOpen = false;
        },
        onClose: () => { this.sheetOpen = false; }
      })
    } else {
      SingleChoiceSheet({
        title: '秘技释放设置',
        items: TECHNIQUE_CHOICES.map((t: number) => new CatalogItem(t.toString(), techniqueLabel(t))),
        selectedId: this.editPos < this.currentTeam().length ? this.currentTeam()[this.editPos].technique.toString() : '0',
        palette: this.palette,
        onSelect: (id: string) => {
          const t = Number(id);
          if (!Number.isNaN(t)) {
            const updated = withTeamTechnique(this.currentTeam(), this.editPos, t);
            this.store.config.setTeam(this.slot(), updated);
            this.store.notifyConfigChanged();
          }
          this.sheetOpen = false;
        },
        onClose: () => { this.sheetOpen = false; }
      })
    }
  }

  build() {
    HdsNavDestination() {
      Scroll(this.scroller) {
        Column({ space: 10 }) {
          NoticeCard({
            text: '同一模式下队伍一和队伍二不能包含重复角色；设为「秘技 / 开怪」的角色会负责开局进战。',
            tone: Tone.NEUTRAL,
            palette: this.palette
          })

          PanelCard({ palette: this.palette, cardPadding: 0 }) {
            ForEach(this.currentTeam(), (member: ChallengeMember, idx: number) => {
              if (idx > 0) {
                RowDivider({ palette: this.palette })
              }
              Row({ space: 12 }) {
                CharacterAvatar({
                  characterKey: member.key,
                  displayName: this.store.catalog.characterName(member.key),
                  avatarSize: 44,
                  palette: this.palette
                })
                Column({ space: 2 }) {
                  Text(this.store.catalog.characterName(member.key))
                    .fontSize(15.5)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.palette.onSurface)
                  Text(techniqueLabel(member.technique))
                    .fontSize(12.5)
                    .fontColor(this.palette.primary)
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)
                .onClick(() => {
                  if (!this.store.taskBusy) {
                    this.editPos = idx;
                    this.sheetKind = 'member';
                    this.sheetOpen = true;
                  }
                })

                Button('秘技')
                  .fontSize(12.5)
                  .height(32)
                  .backgroundColor(this.palette.surfaceHigh)
                  .fontColor(this.palette.onSurface)
                  .enabled(!this.store.taskBusy)
                  .onClick(() => {
                    this.editPos = idx;
                    this.sheetKind = 'technique';
                    this.sheetOpen = true;
                  })

                if (this.currentTeam().length > 1) {
                  Button() {
                    SymbolGlyph(AppSymbols.TRASH).fontSize(15).fontColor([this.palette.error])
                  }
                  .type(ButtonType.Circle)
                  .width(32)
                  .height(32)
                  .backgroundColor(this.palette.surfaceHigh)
                  .enabled(!this.store.taskBusy)
                  .onClick(() => {
                    this.store.config.setTeam(this.slot(), withoutTeamMember(this.currentTeam(), idx));
                    this.store.notifyConfigChanged();
                  })
                }
              }
              .width('100%')
              .padding({ left: 16, right: 12, top: 10, bottom: 10 })
            }, (m: ChallengeMember, idx: number) => m.key + '_' + m.technique.toString() + '_' + idx.toString())
          }

          if (this.currentTeam().length < MAX_CHALLENGE_TEAM_SIZE) {
            Button() {
              Row({ space: 6 }) {
                SymbolGlyph(AppSymbols.PLUS).fontSize(18).fontColor([this.palette.onPrimaryContainer])
                Text('添加角色（' + this.currentTeam().length.toString() + '/' + MAX_CHALLENGE_TEAM_SIZE.toString() + '）')
                  .fontSize(15)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.palette.onPrimaryContainer)
              }
            }
            .width('100%')
            .height(50)
            .borderRadius(25)
            .backgroundColor(this.palette.primaryContainer)
            .enabled(!this.store.taskBusy)
            .onClick(() => {
              this.editPos = this.currentTeam().length;
              this.sheetKind = 'member';
              this.sheetOpen = true;
            })
          }

          if (this.slot().mode !== null) {
            SectionHeader({ title: '快速互换', palette: this.palette })
            Row({ space: 10 }) {
              ForEach([1, 2, 3].filter((x: number) => x !== this.slot().index), (other: number) => {
                Button() {
                  Row({ space: 6 }) {
                    SymbolGlyph(AppSymbols.SWAP).fontSize(16).fontColor([this.palette.onSurface])
                    Text('与' + teamLabel(other) + '互换').fontSize(13.5).fontColor(this.palette.onSurface)
                  }
                }
                .layoutWeight(1)
                .height(42)
                .backgroundColor(this.palette.surfaceHigh)
                .enabled(!this.store.taskBusy)
                .onClick(() => this.swapWith(other))
              }, (other: number) => other.toString())
            }
            .width('100%')
          }
        }
        .width('100%')
        .constraintSize({ maxWidth: this.winMgr.isWide ? 840 : 680 })
        .padding({ left: 18, right: 18, top: this.topPadding(), bottom: 24 + this.winMgr.bottomInset })
        .alignSelf(ItemAlign.Center)
      }
      .width('100%')
      .height('100%')
      .clipContent(ContentClipMode.SAFE_AREA)
      .backgroundColor(this.palette.background)
      .scrollBar(BarState.Off)
      .bindSheet(this.sheetOpen, this.sheetBuilder(), {
        detents: [SheetSize.MEDIUM, SheetSize.LARGE],
        showClose: false,
        systemMaterial: createSheetMaterial(),
        onDisappear: () => { this.sheetOpen = false; }
      })
    }
    .titleMode(HdsNavDestinationTitleMode.MINI)
    .bindToScrollable([this.scroller])
    .titleBar({
      avoidLayoutSafeArea: true,
      enableComponentSafeArea: true,
      style: createTitleBarStyle(this.palette),
      content: { title: { mainTitle: this.teamTitle() } }
    })
    .backgroundColor(this.palette.background)
    .onBackPressed(() => { this.store.goBack(); return true; })
    .onDisAppear(() => { this.store.syncStackDepth(); })
  }
}

function stationIsDisabled(store: AppStore, name: string): boolean {
  return store.config.divergentStationDisabled.indexOf(name) >= 0;
}

function toggleStationDisabled(store: AppStore, name: string, disabled: boolean): void {
  const list = store.config.divergentStationDisabled.slice();
  const idx = list.indexOf(name);
  if (disabled && idx < 0) {
    list.push(name);
  } else if (!disabled && idx >= 0) {
    list.splice(idx, 1);
  }
  store.config.divergentStationDisabled = list;
  store.notifyConfigChanged();
}

@Builder
export function stationsPageBuilder() {
  HdsNavDestination() {
    Scroll() {
      Column({ space: 12 }) {
        PanelCard({ palette: AppStore.getInstance().palette, cardPadding: 0 }) {
          SwitchRow({
            title: '自定义站点优先级',
            summary: '数字越小越优先选择，勾选右侧「禁用」会尽量避开该站点',
            checked: AppStore.getInstance().config.divergentStationPriorityEnable,
            rowEnabled: !AppStore.getInstance().taskBusy,
            palette: AppStore.getInstance().palette,
            onChange: (v: boolean) => {
              const store = AppStore.getInstance();
              store.config.divergentStationPriorityEnable = v;
              store.notifyConfigChanged();
            }
          })
        }

        PanelCard({ palette: AppStore.getInstance().palette, cardPadding: 0 }) {
          ForEach(DIVERGENT_STATIONS, (station: string, idx: number) => {
            if (idx > 0) {
              RowDivider({ palette: AppStore.getInstance().palette })
            }
            Row({ space: 10 }) {
              Text(station)
                .fontSize(15)
                .fontWeight(FontWeight.Medium)
                .fontColor(stationIsDisabled(AppStore.getInstance(), station)
                  ? AppStore.getInstance().palette.outline
                  : AppStore.getInstance().palette.onSurface)
                .layoutWeight(1)

              StepperControl({
                value: AppStore.getInstance().config.divergentStationPriority[station] ?? DEFAULT_DIVERGENT_PRIORITY[station] ?? 2,
                minVal: 1,
                maxVal: 9,
                ctrlEnabled: !AppStore.getInstance().taskBusy &&
                  AppStore.getInstance().config.divergentStationPriorityEnable &&
                  !stationIsDisabled(AppStore.getInstance(), station),
                palette: AppStore.getInstance().palette,
                onChange: (v: number) => {
                  const store = AppStore.getInstance();
                  store.config.setStationPriority(station, v);
                  store.notifyConfigChanged();
                }
              })

              Row({ space: 2 }) {
                Checkbox({ name: station, group: 'disabledStations' })
                  .select(stationIsDisabled(AppStore.getInstance(), station))
                  .selectedColor(AppStore.getInstance().palette.error)
                  .enabled(!AppStore.getInstance().taskBusy && AppStore.getInstance().config.divergentStationPriorityEnable)
                  .onChange((isChecked: boolean) => {
                    toggleStationDisabled(AppStore.getInstance(), station, isChecked);
                  })
                Text('禁用').fontSize(11.5).fontColor(AppStore.getInstance().palette.onSurfaceVariant)
              }
            }
            .width('100%')
            .padding({ left: 16, right: 12, top: 8, bottom: 8 })
            .opacity(AppStore.getInstance().config.divergentStationPriorityEnable ? 1 : 0.5)
          }, (st: string) => st)
        }

        Button('恢复默认优先级')
          .width('100%')
          .height(46)
          .borderRadius(23)
          .backgroundColor(AppStore.getInstance().palette.surfaceHigh)
          .fontColor(AppStore.getInstance().palette.onSurface)
          .enabled(!AppStore.getInstance().taskBusy)
          .onClick(() => {
            const store = AppStore.getInstance();
            store.config.resetStationPriorities();
            store.notifyConfigChanged();
            store.showToast('已恢复默认站点优先级');
          })
      }
      .width('100%')
      .constraintSize({ maxWidth: 680 })
      .padding({
        left: 16,
        right: 16,
        top: AppStore.getInstance().webOverlayMode === WebOverlayMode.LIVE_SMALL
          ? Math.max(10, computeLiveSmallLayout(
              WindowManager.getInstance().widthVp,
              WindowManager.getInstance().topInset,
              WindowManager.getInstance().isWide,
              AppStore.getInstance().contentOffsetLeft
            ).reservedTop - hdsChildOffsetTop(WindowManager.getInstance()))
          : 10,
        bottom: 24 + WindowManager.getInstance().bottomInset
      })
      .alignSelf(ItemAlign.Center)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(AppStore.getInstance().palette.background)
    .scrollBar(BarState.Off)
  }
  .titleMode(HdsNavDestinationTitleMode.MINI)
  .titleBar({
    avoidLayoutSafeArea: true,
    enableComponentSafeArea: true,
    style: createTitleBarStyle(AppStore.getInstance().palette),
    content: {
      title: { mainTitle: '站点优先级' },
      menu: {
        value: [{
          content: {
            icon: AppSymbols.REFRESH,
            label: '恢复默认',
            isEnabled: !AppStore.getInstance().taskBusy,
            action: () => {
              const store = AppStore.getInstance();
              store.config.resetStationPriorities();
              store.notifyConfigChanged();
              store.showToast('已恢复默认站点优先级');
            }
          }
        }],
        maxCount: 1
      }
    }
  })
  .backgroundColor(AppStore.getInstance().palette.background)
  .onBackPressed(() => { AppStore.getInstance().goBack(); return true; })
  .onDisAppear(() => { AppStore.getInstance().syncStackDepth(); })
}
