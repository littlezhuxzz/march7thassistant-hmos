import {
  ColorMetrics,
  LengthMetrics,
  SegmentButtonV2ItemOptions,
  SegmentButtonV2Items,
  SubHeaderV2,
  SubHeaderV2Title,
  TabSegmentButtonV2,
  TextModifier
} from '@kit.ArkUI';
import { AppSymbols, ThemePalette, Tone } from '../model/ThemeModels';
import {
  CatalogItem,
  ChallengeMember,
  StepResult,
  StepStatus,
  techniqueBadge,
  weekdayLabel
} from '../model/TaskModels';
import { AppStore } from '../viewmodel/AppStore';

@ComponentV2
export struct PanelCard {
  @Param palette: ThemePalette = ThemePalette.light();
  @Param cardPadding: number = 16;
  @Param cardRadius: number = 20;
  @BuilderParam content: () => void = defaultEmptyBuilder;
  @Event onCardClick?: () => void = undefined;

  build() {
    Column() {
      this.content()
    }
    .width('100%')
    .padding(this.cardPadding)
    .alignItems(HorizontalAlign.Start)
    .backgroundColor(this.palette.card)
    .borderRadius(this.cardRadius)
    .border(this.palette.isEvernight
      ? { width: 0.5, color: this.palette.outlineVariant }
      : { width: 0, color: Color.Transparent })
    .shadow(this.palette.isDark
      ? { radius: 0, color: Color.Transparent }
      : { radius: 14, color: '#0A000000', offsetY: 2 })
    .hoverEffect(this.onCardClick !== undefined ? HoverEffect.Highlight : HoverEffect.None)
    .stateStyles({
      pressed: {
        .scale({ x: this.onCardClick !== undefined ? 0.988 : 1, y: this.onCardClick !== undefined ? 0.988 : 1 })
      },
      normal: {
        .scale({ x: 1, y: 1 })
      }
    })
    .animation({ duration: 120, curve: Curve.EaseOut })
    .onClick(() => {
      if (this.onCardClick !== undefined) {
        this.onCardClick();
      }
    })
  }
}

@Builder
function defaultEmptyBuilder() {
}

@ComponentV2
export struct IconBadge {
  @Param symbol: Resource = AppSymbols.INFO;
  @Param tone: Tone = Tone.ACTIVE;
  @Param palette: ThemePalette = ThemePalette.light();
  @Param badgeSize: number = 40;

  build() {
    Stack({ alignContent: Alignment.Center }) {
      SymbolGlyph(this.symbol)
        .fontSize(Math.round(this.badgeSize * 0.54))
        .fontColor([this.tone === Tone.NEUTRAL
          ? this.palette.toneColors(this.tone).content
          : this.palette.toneColors(this.tone).accent])
    }
    .width(this.badgeSize)
    .height(this.badgeSize)
    .borderRadius(this.badgeSize / 2)
    .backgroundColor(this.palette.toneColors(this.tone).container)
    .flexShrink(0)
  }
}

@ComponentV2
export struct StatusPill {
  @Param label: string = '';
  @Param tone: Tone = Tone.NEUTRAL;
  @Param palette: ThemePalette = ThemePalette.light();
  @Param containerOverride: string = '';
  @Param icon?: Resource = undefined;
  @Event onPillClick?: () => void = undefined;

  build() {
    Row({ space: 5 }) {
      if (this.icon !== undefined) {
        SymbolGlyph(this.icon)
          .fontSize(13)
          .fontColor([this.palette.toneColors(this.tone).accent])
      } else {
        Circle({ width: 7, height: 7 })
          .fill(this.palette.toneColors(this.tone).accent)
      }
      Text(this.label)
        .fontSize(12)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.containerOverride.length > 0
          ? (this.palette.isEvernight ? this.palette.toneColors(this.tone).accent : this.palette.onSurface)
          : this.palette.toneColors(this.tone).content)
        .maxLines(1)
    }
    .padding({ left: 10, right: 10, top: 4, bottom: 4 })
    .borderRadius(14)
    .backgroundColor(this.containerOverride.length > 0
      ? this.containerOverride
      : this.palette.toneColors(this.tone).container)
    .onClick(() => {
      if (this.onPillClick !== undefined) {
        this.onPillClick();
      }
    })
  }
}

@ComponentV2
export struct ModeTag {
  @Param label: string = '';
  @Param primary: boolean = false;
  @Param palette: ThemePalette = ThemePalette.light();

  build() {
    Text(this.label)
      .fontSize(11)
      .fontWeight(FontWeight.Medium)
      .fontColor(this.primary ? this.palette.onPrimaryContainer : this.palette.onSurfaceVariant)
      .padding({ left: 8, right: 8, top: 2, bottom: 2 })
      .borderRadius(10)
      .backgroundColor(this.primary ? this.palette.primaryContainer : this.palette.surfaceHighest)
      .maxLines(1)
  }
}

@ComponentV2
export struct SectionHeader {
  @Param title: string = '';
  @Param note: string = '';
  @Param palette: ThemePalette = ThemePalette.light();

  build() {
    Row() {
      SubHeaderV2({
        title: new SubHeaderV2Title({
          secondaryTitle: this.title,
          secondaryTitleModifier: new TextModifier()
            .fontColor(this.palette.onSurfaceVariant)
            .fontSize(13.5)
            .fontWeight(FontWeight.Medium)
        })
      })
        .layoutWeight(1)
        .margin({ left: -12 })
      if (this.note.length > 0) {
        Text(this.note)
          .fontSize(12)
          .fontColor(this.palette.onSurfaceVariant)
          .padding({ right: 4, top: 8 })
      }
    }
    .width('100%')
    .alignItems(VerticalAlign.Bottom)
  }
}

@ComponentV2
export struct RowDivider {
  @Param palette: ThemePalette = ThemePalette.light();
  @Param indent: number = 56;

  build() {
    Divider()
      .strokeWidth(0.5)
      .color(this.palette.divider)
      .margin({ left: this.indent, right: 16 })
  }
}

@ComponentV2
export struct NoticeCard {
  @Param text: string = '';
  @Param tone: Tone = Tone.NEUTRAL;
  @Param palette: ThemePalette = ThemePalette.light();
  @Param icon?: Resource = undefined;
  @Param actionLabel: string = '';
  @Event onAction?: () => void = undefined;

  private resolvedIcon(): Resource {
    if (this.icon !== undefined) {
      return this.icon;
    }
    if (this.tone === Tone.WARNING) return AppSymbols.WARNING;
    if (this.tone === Tone.ERROR) return AppSymbols.ERROR_CIRCLE;
    if (this.tone === Tone.SUCCESS) return AppSymbols.CHECK_CIRCLE;
    return AppSymbols.INFO;
  }

  private accentColor(): string {
    if (this.palette.isEvernight && this.tone === Tone.NEUTRAL) {
      return this.palette.secondary;
    }
    return this.palette.toneColors(this.tone).accent;
  }

  build() {
    Row({ space: 10 }) {
      SymbolGlyph(this.resolvedIcon())
        .fontSize(18)
        .fontColor([this.accentColor()])
        .margin({ top: 1 })
      Column({ space: 4 }) {
        Text(this.text)
          .fontSize(12.5)
          .lineHeight(18)
          .fontColor(this.palette.toneColors(this.tone).content)
          .width('100%')
        if (this.actionLabel.length > 0 && this.onAction !== undefined) {
          Row() {
            Blank()
            Text(this.actionLabel)
              .fontSize(12.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette.primary)
              .padding({ left: 8, right: 4, top: 4, bottom: 2 })
              .onClick(() => {
                if (this.onAction !== undefined) {
                  this.onAction();
                }
              })
          }
          .width('100%')
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .padding(12)
    .alignItems(VerticalAlign.Top)
    .borderRadius(16)
    .backgroundColor(this.palette.toneColors(this.tone).container)
  }
}

@ComponentV2
export struct SettingRow {
  @Param title: string = '';
  @Param valueText: string = '';
  @Param summary: string = '';
  @Param summaryMaxLines: number = 4;
  @Param palette: ThemePalette = ThemePalette.light();
  @Param icon?: Resource = undefined;
  @Param iconTone: Tone = Tone.ACTIVE;
  @Param rowEnabled: boolean = true;
  @Param showChevron: boolean = false;
  @Param trailingText: string = '';
  @Param badgeText: string = '';
  @Param badgePrimary: boolean = false;
  @Event onRowClick?: () => void = undefined;
  @Event onTrailingClick?: () => void = undefined;
  @BuilderParam media: () => void = defaultEmptyBuilder;

  build() {
    Row({ space: 12 }) {
      if (this.icon !== undefined) {
        IconBadge({ symbol: this.icon, tone: this.iconTone, palette: this.palette })
      }
      Column({ space: 2 }) {
        Row({ space: 6 }) {
          Text(this.title)
            .fontSize(15.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette.onSurface)
            .layoutWeight(this.badgeText.length > 0 ? 0 : 1)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          if (this.badgeText.length > 0) {
            ModeTag({ label: this.badgeText, primary: this.badgePrimary, palette: this.palette })
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        this.media()

        if (this.valueText.length > 0) {
          Text(this.valueText)
            .fontSize(13.5)
            .fontColor(this.palette.primary)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
        }
        if (this.summary.length > 0) {
          Text(this.summary)
            .fontSize(12)
            .lineHeight(17)
            .fontColor(this.palette.onSurfaceVariant)
            .maxLines(this.summaryMaxLines)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      if (this.trailingText.length > 0) {
        Text(this.trailingText)
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette.primary)
          .padding({ left: 8, right: 4, top: 6, bottom: 6 })
          .onClick(() => {
            if (this.rowEnabled && this.onTrailingClick !== undefined) {
              this.onTrailingClick();
            } else if (this.rowEnabled && this.onRowClick !== undefined) {
              this.onRowClick();
            }
          })
      } else if (this.showChevron || this.onRowClick !== undefined) {
        SymbolGlyph(AppSymbols.CHEVRON_RIGHT)
          .fontSize(16)
          .fontColor([this.palette.outline])
      }
    }
    .width('100%')
    .constraintSize({ minHeight: 56 })
    .padding({ left: 16, right: 16, top: 10, bottom: 10 })
    .alignItems(VerticalAlign.Center)
    .opacity(this.rowEnabled ? 1 : 0.5)
    .hoverEffect(this.onRowClick !== undefined ? HoverEffect.Highlight : HoverEffect.None)
    .onClick(() => {
      if (this.rowEnabled && this.onRowClick !== undefined) {
        this.onRowClick();
      }
    })
  }
}

@ComponentV2
export struct SwitchRow {
  @Param title: string = '';
  @Param summary: string = '';
  @Param checked: boolean = false;
  @Param rowEnabled: boolean = true;
  @Param palette: ThemePalette = ThemePalette.light();
  @Param icon?: Resource = undefined;
  @Event onChange: (val: boolean) => void = () => {};

  build() {
    Row({ space: 12 }) {
      if (this.icon !== undefined) {
        IconBadge({ symbol: this.icon, tone: this.checked ? Tone.ACTIVE : Tone.NEUTRAL, palette: this.palette })
      }
      Column({ space: 2 }) {
        Text(this.title)
          .fontSize(15.5)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette.onSurface)
          .width('100%')
        if (this.summary.length > 0) {
          Text(this.summary)
            .fontSize(12)
            .lineHeight(17)
            .fontColor(this.palette.onSurfaceVariant)
            .width('100%')
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      Toggle({ type: ToggleType.Switch, isOn: this.checked })
        .selectedColor(this.palette.primary)
        .switchPointColor('#FFFFFF')
        .enabled(this.rowEnabled)
        .onChange((isOn: boolean) => {
          if (isOn !== this.checked) {
            this.onChange(isOn);
          }
        })
    }
    .width('100%')
    .constraintSize({ minHeight: 56 })
    .padding({ left: 16, right: 16, top: 10, bottom: 10 })
    .alignItems(VerticalAlign.Center)
    .opacity(this.rowEnabled ? 1 : 0.5)
    .hoverEffect(HoverEffect.Highlight)
    .onClick(() => {
      if (this.rowEnabled) {
        this.onChange(!this.checked);
      }
    })
  }
}

@ComponentV2
export struct StepperControl {
  @Param value: number = 0;
  @Param minVal: number = 0;
  @Param maxVal: number = 100;
  @Param ctrlEnabled: boolean = true;
  @Param palette: ThemePalette = ThemePalette.light();
  @Event onChange: (val: number) => void = () => {};

  build() {
    Row({ space: 4 }) {
      Button() {
        SymbolGlyph(AppSymbols.MINUS)
          .fontSize(15)
          .fontColor([this.ctrlEnabled && this.value > this.minVal ? this.palette.onSurface : this.palette.outline])
      }
      .type(ButtonType.Circle)
      .width(34)
      .height(34)
      .backgroundColor(this.palette.surfaceHigh)
      .enabled(this.ctrlEnabled && this.value > this.minVal)
      .onClick(() => {
        if (this.value > this.minVal) {
          this.onChange(this.value - 1);
        }
      })

      Text(this.value.toString())
        .fontSize(14.5)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.ctrlEnabled ? this.palette.onSurface : this.palette.onSurfaceVariant)
        .textAlign(TextAlign.Center)
        .constraintSize({ minWidth: 38 })
        .padding({ left: 6, right: 6, top: 5, bottom: 5 })
        .borderRadius(10)
        .border({ width: 1, color: this.ctrlEnabled ? this.palette.outline : this.palette.outlineVariant })

      Button() {
        SymbolGlyph(AppSymbols.PLUS)
          .fontSize(15)
          .fontColor([this.ctrlEnabled && this.value < this.maxVal ? this.palette.onSurface : this.palette.outline])
      }
      .type(ButtonType.Circle)
      .width(34)
      .height(34)
      .backgroundColor(this.palette.surfaceHigh)
      .enabled(this.ctrlEnabled && this.value < this.maxVal)
      .onClick(() => {
        if (this.value < this.maxVal) {
          this.onChange(this.value + 1);
        }
      })
    }
    .alignItems(VerticalAlign.Center)
  }
}

@ComponentV2
export struct StepperRow {
  @Param title: string = '';
  @Param summary: string = '';
  @Param value: number = 0;
  @Param minVal: number = 0;
  @Param maxVal: number = 100;
  @Param rowEnabled: boolean = true;
  @Param palette: ThemePalette = ThemePalette.light();
  @Event onChange: (val: number) => void = () => {};

  build() {
    Row({ space: 10 }) {
      Column({ space: 2 }) {
        Text(this.title)
          .fontSize(15.5)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette.onSurface)
          .width('100%')
        Text((this.summary.length > 0 ? this.summary + '\n' : '') + '可选 ' + this.minVal.toString() + '–' + this.maxVal.toString())
          .fontSize(12)
          .lineHeight(17)
          .fontColor(this.palette.onSurfaceVariant)
          .width('100%')
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      StepperControl({
        value: this.value,
        minVal: this.minVal,
        maxVal: this.maxVal,
        ctrlEnabled: this.rowEnabled,
        palette: this.palette,
        onChange: (v: number) => this.onChange(v)
      })
    }
    .width('100%')
    .constraintSize({ minHeight: 62 })
    .padding({ left: 16, right: 12, top: 10, bottom: 10 })
    .alignItems(VerticalAlign.Center)
    .opacity(this.rowEnabled ? 1 : 0.5)
  }
}

@ComponentV2
export struct ExpandableGroup {
  @Param title: string = '';
  @Param summary: string = '';
  @Param icon: Resource = AppSymbols.SETTINGS;
  @Param palette: ThemePalette = ThemePalette.light();
  @Local expanded: boolean = false;
  @BuilderParam content: () => void = defaultEmptyBuilder;

  build() {
    Column() {
      Row({ space: 12 }) {
        IconBadge({ symbol: this.icon, tone: Tone.ACTIVE, palette: this.palette })
        Column({ space: 2 }) {
          Text(this.title)
            .fontSize(15.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette.onSurface)
          if (this.summary.length > 0) {
            Text(this.summary)
              .fontSize(12)
              .fontColor(this.palette.onSurfaceVariant)
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        SymbolGlyph(this.expanded ? AppSymbols.CHEVRON_UP : AppSymbols.CHEVRON_DOWN)
          .fontSize(16)
          .fontColor([this.palette.onSurfaceVariant])
      }
      .width('100%')
      .constraintSize({ minHeight: 68 })
      .padding({ left: 16, right: 16, top: 12, bottom: 12 })
      .onClick(() => {
        this.expanded = !this.expanded;
      })

      if (this.expanded) {
        Divider()
          .strokeWidth(0.5)
          .color(this.palette.divider)
        Column() {
          this.content()
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
      }
    }
    .width('100%')
    .backgroundColor(this.palette.card)
    .borderRadius(20)
    .border(this.palette.isEvernight
      ? { width: 0.5, color: this.palette.outlineVariant }
      : { width: 0, color: Color.Transparent })
    .shadow(this.palette.isDark
      ? { radius: 0, color: Color.Transparent }
      : { radius: 14, color: '#0A000000', offsetY: 2 })
  }
}

@ComponentV2
export struct SegmentedBar {
  @Param options: string[] = [];
  @Param selectedIndex: number = 0;
  @Param barEnabled: boolean = true;
  @Param palette: ThemePalette = ThemePalette.light();
  @Event onSelect: (index: number) => void = () => {};

  private segmentItems(): SegmentButtonV2Items {
    const arr: SegmentButtonV2ItemOptions[] = [];
    for (let i = 0; i < this.options.length; i++) {
      arr.push({ text: this.options[i] });
    }
    return new SegmentButtonV2Items(arr);
  }

  private safeColor(color: string): ColorMetrics {
    try {
      return ColorMetrics.resourceColor(color);
    } catch (err) {
      return ColorMetrics.rgba(128, 128, 128, 1);
    }
  }

  build() {
    Column() {
      TabSegmentButtonV2({
        items: this.segmentItems(),
        selectedIndex: this.selectedIndex,
        $selectedIndex: (idx: number) => {
          if (this.barEnabled) {
            this.onSelect(idx);
          }
        },
        enableStateAnimation: true,
        buttonBackgroundColor: this.safeColor(this.palette.surfaceHigh),
        itemSelectedBackgroundColor: this.safeColor(this.palette.primary),
        itemFontColor: this.safeColor(this.palette.onSurfaceVariant),
        itemSelectedFontColor: this.safeColor(this.palette.onPrimary),
        itemFontSize: LengthMetrics.vp(13.5),
        itemSelectedFontSize: LengthMetrics.vp(13.5),
        itemFontWeight: FontWeight.Medium,
        itemSelectedFontWeight: FontWeight.Bold,
        buttonMinHeight: LengthMetrics.vp(40),
        itemMinHeight: LengthMetrics.vp(32),
        buttonBorderRadius: LengthMetrics.vp(20),
        itemBorderRadius: LengthMetrics.vp(16),
        buttonPadding: LengthMetrics.vp(4)
      })
    }
    .width('100%')
    .opacity(this.barEnabled ? 1 : 0.5)
  }
}

export enum ActionStyle {
  START = 'START',
  STOP = 'STOP',
  PLAIN = 'PLAIN'
}

@ComponentV2
export struct BigActionButton {
  @Param label: string = '';
  @Param styleType: ActionStyle = ActionStyle.START;
  @Param btnEnabled: boolean = true;
  @Param loading: boolean = false;
  @Param compact: boolean = false;
  @Param icon?: Resource = undefined;
  @Param palette: ThemePalette = ThemePalette.light();
  @Event onAction: () => void = () => {};

  private fgColor(): string {
    if (this.styleType === ActionStyle.START) {
      return this.palette.onAction;
    }
    if (this.styleType === ActionStyle.STOP) {
      return this.palette.isEvernight ? this.palette.primary : this.palette.inverseOnSurface;
    }
    return this.palette.onSecondaryContainer;
  }

  private bgColors(): Array<[ResourceColor, number]> {
    if (this.styleType === ActionStyle.START) {
      return [[this.palette.actionStart, 0], [this.palette.actionEnd, 1]];
    }
    if (this.styleType === ActionStyle.STOP) {
      const c = this.palette.isEvernight ? '#24E0656D' : this.palette.inverseSurface;
      return [[c, 0], [c, 1]];
    }
    return [[this.palette.secondaryContainer, 0], [this.palette.secondaryContainer, 1]];
  }

  build() {
    Row({ space: 8 }) {
      if (this.loading) {
        LoadingProgress()
          .width(20)
          .height(20)
          .color(this.fgColor())
      } else if (this.icon !== undefined) {
        SymbolGlyph(this.icon)
          .fontSize(this.compact ? 19 : 22)
          .fontColor([this.fgColor()])
      }
      Text(this.label)
        .fontSize(this.compact ? 15.5 : 17.5)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.fgColor())
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .width('100%')
    .height(52)
    .justifyContent(FlexAlign.Center)
    .alignItems(VerticalAlign.Center)
    .padding({ left: this.compact ? 12 : 22, right: this.compact ? 12 : 22 })
    .borderRadius(26)
    .linearGradient({ direction: GradientDirection.Right, colors: this.bgColors() })
    .border(this.palette.isEvernight && this.styleType === ActionStyle.STOP
      ? { width: 1, color: '#59E0656D' }
      : { width: 0, color: Color.Transparent })
    .opacity(this.btnEnabled || this.loading ? 1 : 0.5)
    .shadow({ radius: 14, color: this.palette.isDark ? '#40000000' : '#24D83878', offsetY: 4 })
    .hoverEffect(this.btnEnabled ? HoverEffect.Scale : HoverEffect.None)
    .stateStyles({
      pressed: {
        .scale({ x: this.btnEnabled ? 0.975 : 1, y: this.btnEnabled ? 0.975 : 1 })
      },
      normal: {
        .scale({ x: 1, y: 1 })
      }
    })
    .animation({ duration: 120, curve: Curve.EaseOut })
    .onClick(() => {
      if (this.btnEnabled && !this.loading) {
        this.onAction();
      }
    })
  }
}

@ComponentV2
export struct CharacterAvatar {
  @Param characterKey: string = '';
  @Param displayName: string = '';
  @Param avatarSize: number = 38;
  @Param badge: string = '';
  @Param palette: ThemePalette = ThemePalette.light();
  private store: AppStore = AppStore.getInstance();

  build() {
    Stack({ alignContent: Alignment.BottomEnd }) {
      if (this.store.avatarUri(this.characterKey).length > 0) {
        Image(this.store.avatarUri(this.characterKey))
          .width(this.avatarSize)
          .height(this.avatarSize)
          .objectFit(ImageFit.Cover)
          .borderRadius(Math.round(this.avatarSize * 0.18))
          .backgroundColor(this.palette.surfaceHigh)
      } else {
        Stack({ alignContent: Alignment.Center }) {
          Text(this.displayName.length > 0 ? this.displayName.substring(0, 1) : '?')
            .fontSize(Math.round(this.avatarSize * 0.42))
            .fontWeight(FontWeight.Bold)
            .fontColor(this.palette.onPrimaryContainer)
        }
        .width(this.avatarSize)
        .height(this.avatarSize)
        .borderRadius(Math.round(this.avatarSize * 0.18))
        .backgroundColor(this.palette.primaryContainer)
      }

      if (this.badge.length > 0) {
        Text(this.badge)
          .fontSize(9.5)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.palette.onPrimary)
          .padding({ left: 4, right: 4, top: 1, bottom: 1 })
          .borderRadius(6)
          .backgroundColor(this.palette.primary)
          .translate({ x: 3, y: 3 })
      }
    }
    .width(this.avatarSize)
    .height(this.avatarSize)
    .flexShrink(0)
  }
}

@ComponentV2
export struct TeamPreviewRow {
  @Param team: ChallengeMember[] = [];
  @Param avatarSize: number = 34;
  @Param palette: ThemePalette = ThemePalette.light();
  private store: AppStore = AppStore.getInstance();

  build() {
    Row({ space: 8 }) {
      ForEach(this.team, (m: ChallengeMember, idx: number) => {
        CharacterAvatar({
          characterKey: m.key,
          displayName: this.store.catalog.characterName(m.key),
          avatarSize: this.avatarSize,
          badge: techniqueBadge(m.technique),
          palette: this.palette
        })
      }, (m: ChallengeMember, idx: number) => m.key + '_' + m.technique.toString() + '_' + idx.toString())
    }
    .margin({ top: 6 })
  }
}

@ComponentV2
export struct StepResultList {
  @Param steps: StepResult[] = [];
  @Param running: boolean = false;
  @Param palette: ThemePalette = ThemePalette.light();
  @Local showDisabled: boolean = false;

  private shownSteps(): StepResult[] {
    const out: StepResult[] = [];
    for (let i = 0; i < this.steps.length; i++) {
      if (this.steps[i].listed) {
        out.push(this.steps[i]);
      }
    }
    return out;
  }

  private hiddenSteps(): StepResult[] {
    const out: StepResult[] = [];
    for (let i = 0; i < this.steps.length; i++) {
      if (!this.steps[i].listed) {
        out.push(this.steps[i]);
      }
    }
    return out;
  }

  private stepIcon(status: StepStatus): Resource {
    if (status === StepStatus.DONE) return AppSymbols.CHECK_CIRCLE;
    if (status === StepStatus.FAILED) return AppSymbols.ERROR_CIRCLE;
    if (status === StepStatus.STOPPED || status === StepStatus.HANDOFF) return AppSymbols.PAUSE;
    if (status === StepStatus.RUNNING) return AppSymbols.PLAY;
    if (status === StepStatus.DISABLED) return AppSymbols.MINUS;
    return AppSymbols.CLOCK;
  }

  private stepColor(status: StepStatus): string {
    if (status === StepStatus.DONE) return this.palette.success;
    if (status === StepStatus.FAILED) return this.palette.error;
    if (status === StepStatus.STOPPED || status === StepStatus.HANDOFF) return this.palette.warning;
    if (status === StepStatus.RUNNING) return this.palette.primary;
    return this.palette.outline;
  }

  private stepDetailText(step: StepResult): string {
    if (step.status === StepStatus.DONE) {
      return step.detail.length > 0 ? step.detail : '已完成';
    }
    if (step.status === StepStatus.FAILED) {
      return step.detail.length > 0 ? step.detail : '没有完成，详情见日志';
    }
    if (step.status === StepStatus.HANDOFF) {
      return '等你处理';
    }
    if (step.status === StepStatus.STOPPED) {
      return '已停止';
    }
    if (step.status === StepStatus.RUNNING) {
      return '进行中';
    }
    if (step.status === StepStatus.DISABLED) {
      return step.startDay > 0 ? (weekdayLabel(step.startDay) + '开始') : '未启用';
    }
    return this.running ? '等待执行' : '没有执行';
  }

  build() {
    Column({ space: 6 }) {
      ForEach(this.shownSteps(), (step: StepResult, idx: number) => {
        Row({ space: 10 }) {
          SymbolGlyph(this.stepIcon(step.status))
            .fontSize(18)
            .fontColor([this.stepColor(step.status)])
          Text(step.name)
            .fontSize(13.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(step.status === StepStatus.DISABLED || step.status === StepStatus.PENDING
              ? this.palette.onSurfaceVariant
              : this.palette.onSurface)
            .constraintSize({ minWidth: 68 })
          Text(this.stepDetailText(step))
            .fontSize(13)
            .fontColor(step.status === StepStatus.FAILED ? this.palette.error : this.palette.onSurfaceVariant)
            .layoutWeight(1)
        }
        .width('100%')
        .alignItems(VerticalAlign.Top)
        .padding({ top: 3, bottom: 3 })
      }, (s: StepResult, idx: number) => s.name + '_' + s.status + '_' + idx.toString())

      if (this.hiddenSteps().length > 0) {
        Row({ space: 8 }) {
          SymbolGlyph(AppSymbols.MINUS)
            .fontSize(16)
            .fontColor([this.palette.outline])
          Text('另有 ' + this.hiddenSteps().length.toString() + ' 项未启用')
            .fontSize(12.5)
            .fontColor(this.palette.onSurfaceVariant)
            .layoutWeight(1)
          SymbolGlyph(this.showDisabled ? AppSymbols.CHEVRON_UP : AppSymbols.CHEVRON_DOWN)
            .fontSize(14)
            .fontColor([this.palette.outline])
        }
        .width('100%')
        .padding({ top: 6, bottom: 4 })
        .onClick(() => {
          this.showDisabled = !this.showDisabled;
        })

        if (this.showDisabled) {
          ForEach(this.hiddenSteps(), (step: StepResult, idx: number) => {
            Row({ space: 10 }) {
              SymbolGlyph(AppSymbols.MINUS)
                .fontSize(16)
                .fontColor([this.palette.outline])
              Text(step.name)
                .fontSize(13)
                .fontColor(this.palette.onSurfaceVariant)
                .constraintSize({ minWidth: 68 })
              Text(this.stepDetailText(step))
                .fontSize(12.5)
                .fontColor(this.palette.onSurfaceVariant)
                .layoutWeight(1)
            }
            .width('100%')
            .padding({ top: 2, bottom: 2 })
          }, (s: StepResult, idx: number) => 'h_' + s.name + '_' + idx.toString())
        }
      }
    }
    .width('100%')
  }
}

@ComponentV2
export struct SingleChoiceSheet {
  @Param title: string = '';
  @Param items: CatalogItem[] = [];
  @Param selectedId: string = '';
  @Param showSearch: boolean = false;
  @Param showAvatars: boolean = false;
  @Param palette: ThemePalette = ThemePalette.light();
  @Event onSelect: (id: string) => void = () => {};
  @Event onClose: () => void = () => {};
  @Local query: string = '';

  private filtered(): CatalogItem[] {
    const q = this.query.trim().toLowerCase();
    if (q.length === 0) {
      return this.items;
    }
    const out: CatalogItem[] = [];
    for (let i = 0; i < this.items.length; i++) {
      const it = this.items[i];
      if (it.title.toLowerCase().indexOf(q) >= 0 || it.detail.toLowerCase().indexOf(q) >= 0) {
        out.push(it);
      }
    }
    return out;
  }

  build() {
    Column({ space: 10 }) {
      Row() {
        Text(this.title)
          .fontSize(18)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.palette.onSurface)
          .layoutWeight(1)
        Button() {
          SymbolGlyph(AppSymbols.CLOSE)
            .fontSize(16)
            .fontColor([this.palette.onSurfaceVariant])
        }
        .type(ButtonType.Circle)
        .width(34)
        .height(34)
        .backgroundColor(this.palette.surfaceHigh)
        .onClick(() => this.onClose())
      }
      .width('100%')
      .padding({ left: 20, right: 16, top: 16 })

      if (this.showSearch || this.items.length > 8) {
        Search({ value: this.query, placeholder: '搜索名称或说明' })
          .width('100%')
          .height(40)
          .padding({ left: 16, right: 16 })
          .backgroundColor(Color.Transparent)
          .fontColor(this.palette.onSurface)
          .placeholderColor(this.palette.outline)
          .onChange((val: string) => {
            this.query = val;
          })
      }

      List({ space: 2 }) {
        ForEach(this.filtered(), (item: CatalogItem) => {
          ListItem() {
            Row({ space: 12 }) {
              if (this.showAvatars) {
                if (item.id.length === 0) {
                  IconBadge({ symbol: AppSymbols.MINUS, tone: Tone.NEUTRAL, palette: this.palette, badgeSize: 38 })
                } else {
                  CharacterAvatar({ characterKey: item.id, displayName: item.title, avatarSize: 38, palette: this.palette })
                }
              }
              Column({ space: 2 }) {
                Text(item.title)
                  .fontSize(15)
                  .fontWeight(item.id === this.selectedId ? FontWeight.Bold : FontWeight.Regular)
                  .fontColor(item.id === this.selectedId ? this.palette.primary : this.palette.onSurface)
                if (item.detail.length > 0) {
                  Text(item.detail)
                    .fontSize(12)
                    .fontColor(this.palette.onSurfaceVariant)
                    .maxLines(2)
                }
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)

              if (item.id === this.selectedId) {
                SymbolGlyph(AppSymbols.CHECK_CIRCLE)
                  .fontSize(20)
                  .fontColor([this.palette.primary])
              }
            }
            .width('100%')
            .constraintSize({ minHeight: 54 })
            .padding({ left: 20, right: 20, top: 8, bottom: 8 })
            .opacity(item.enabled ? 1 : 0.4)
            .onClick(() => {
              if (item.enabled) {
                this.onSelect(item.id);
              }
            })
          }
        }, (item: CatalogItem) => item.id)
      }
      .width('100%')
      .layoutWeight(1)
      .divider({ strokeWidth: 0.5, color: this.palette.divider, startMargin: 20, endMargin: 20 })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Color.Transparent)
  }
}

@ComponentV2
export struct MultiChoiceSheet {
  @Param title: string = '';
  @Param items: CatalogItem[] = [];
  @Param initialSelected: string[] = [];
  @Param maxCount: number = 6;
  @Param palette: ThemePalette = ThemePalette.light();
  @Event onConfirm: (keys: string[]) => void = () => {};
  @Event onClose: () => void = () => {};
  @Local picked: string[] = [];
  @Local query: string = '';

  aboutToAppear(): void {
    this.picked = this.initialSelected.slice();
  }

  private filtered(): CatalogItem[] {
    const q = this.query.trim().toLowerCase();
    if (q.length === 0) {
      return this.items;
    }
    const out: CatalogItem[] = [];
    for (let i = 0; i < this.items.length; i++) {
      if (this.items[i].title.toLowerCase().indexOf(q) >= 0) {
        out.push(this.items[i]);
      }
    }
    return out;
  }

  private toggleKey(key: string): void {
    const idx = this.picked.indexOf(key);
    if (idx >= 0) {
      const next: string[] = [];
      for (let i = 0; i < this.picked.length; i++) {
        if (i !== idx) next.push(this.picked[i]);
      }
      this.picked = next;
    } else if (this.picked.length < this.maxCount) {
      const next = this.picked.slice();
      next.push(key);
      this.picked = next;
    }
  }

  build() {
    Column({ space: 10 }) {
      Row() {
        Column({ space: 2 }) {
          Text(this.title)
            .fontSize(18)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.palette.onSurface)
          Text('已选 ' + this.picked.length.toString() + ' / ' + this.maxCount.toString())
            .fontSize(12)
            .fontColor(this.palette.onSurfaceVariant)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Button('确定')
          .fontSize(14)
          .height(34)
          .backgroundColor(this.palette.primary)
          .fontColor(this.palette.onPrimary)
          .onClick(() => this.onConfirm(this.picked.slice()))
      }
      .width('100%')
      .padding({ left: 20, right: 16, top: 16 })

      Search({ value: this.query, placeholder: '搜索角色名' })
        .width('100%')
        .height(40)
        .padding({ left: 16, right: 16 })
        .backgroundColor(Color.Transparent)
        .fontColor(this.palette.onSurface)
        .placeholderColor(this.palette.outline)
        .onChange((val: string) => {
          this.query = val;
        })

      List({ space: 2 }) {
        ForEach(this.filtered(), (item: CatalogItem) => {
          ListItem() {
            Row({ space: 12 }) {
              CharacterAvatar({ characterKey: item.id, displayName: item.title, avatarSize: 38, palette: this.palette })
              Text(item.title)
                .fontSize(15)
                .fontColor(this.palette.onSurface)
                .layoutWeight(1)
              Checkbox({ name: item.id, group: 'multi' })
                .select(this.picked.indexOf(item.id) >= 0)
                .selectedColor(this.palette.primary)
                .enabled(this.picked.indexOf(item.id) >= 0 || this.picked.length < this.maxCount)
                .onChange(() => {
                  this.toggleKey(item.id);
                })
            }
            .width('100%')
            .constraintSize({ minHeight: 54 })
            .padding({ left: 20, right: 16, top: 6, bottom: 6 })
            .opacity(this.picked.indexOf(item.id) >= 0 || this.picked.length < this.maxCount ? 1 : 0.45)
            .onClick(() => this.toggleKey(item.id))
          }
        }, (item: CatalogItem) => item.id)
      }
      .width('100%')
      .layoutWeight(1)
      .divider({ strokeWidth: 0.5, color: this.palette.divider, startMargin: 20, endMargin: 20 })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Color.Transparent)
  }
}
