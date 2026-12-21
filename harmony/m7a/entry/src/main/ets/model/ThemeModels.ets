import { resourceManager } from '@kit.LocalizationKit';
import { uiMaterial } from '@kit.ArkUI';
import {
  HdsTitleBarContentStyle,
  ScrollEffectType,
  TitleBarStyleOptions,
  hdsMaterial
} from '@kit.UIDesignKit';

export function createSheetMaterial(): uiMaterial.ImmersiveMaterial {
  return new uiMaterial.ImmersiveMaterial({
    style: uiMaterial.ImmersiveStyle.THICK,
    interactive: true
  });
}

export function createTitleBarStyle(palette: ThemePalette): TitleBarStyleOptions {
  const contentStyle: HdsTitleBarContentStyle = {
    titleStyle: {
      mainTitleColor: palette.onSurface,
      subTitleColor: palette.onSurfaceVariant
    },
    menuStyle: {
      iconColor: palette.onSurface,
      textColor: palette.onSurface
    },
    backIconStyle: {
      iconColor: palette.onSurface
    }
  };
  return {
    scrollEffectOpts: {
      enableScrollEffect: true,
      scrollEffectType: ScrollEffectType.GRADIENT_BLUR
    },
    originalStyle: {
      contentStyle
    },
    scrollEffectStyle: {
      contentStyle
    },
    systemMaterialEffect: {
      materialType: hdsMaterial.MaterialType.ADAPTIVE,
      materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE
    }
  };
}

export enum ThemeMode {
  SYSTEM = 'SYSTEM',
  LIGHT = 'LIGHT',
  DARK = 'DARK',
  EVERNIGHT = 'EVERNIGHT'
}

export enum Tone {
  NEUTRAL = 'NEUTRAL',
  ACTIVE = 'ACTIVE',
  SUCCESS = 'SUCCESS',
  WARNING = 'WARNING',
  ERROR = 'ERROR'
}

export class ToneColors {
  container: string = '';
  content: string = '';
  accent: string = '';

  constructor(container: string, content: string, accent: string) {
    this.container = container;
    this.content = content;
    this.accent = accent;
  }
}

export class ThemePalette {
  isDark: boolean = false;
  isEvernight: boolean = false;
  primary: string = '#C93A76';
  onPrimary: string = '#FFFFFF';
  primaryContainer: string = '#FFD9E7';
  onPrimaryContainer: string = '#3E0424';
  secondary: string = '#2E6BC2';
  onSecondary: string = '#FFFFFF';
  secondaryContainer: string = '#D9E6FF';
  onSecondaryContainer: string = '#052049';
  background: string = '#FFF8FA';
  onBackground: string = '#221A1E';
  surface: string = '#FFF8FA';
  card: string = '#FFFFFF';
  surfaceLow: string = '#FFF1F5';
  surfaceContainer: string = '#FCEBF0';
  surfaceHigh: string = '#F8E4EA';
  surfaceHighest: string = '#F2DEE4';
  onSurface: string = '#221A1E';
  onSurfaceVariant: string = '#5A474F';
  outline: string = '#8A747D';
  outlineVariant: string = '#EFD9E0';
  inverseSurface: string = '#382E32';
  inverseOnSurface: string = '#FFECF1';
  heroStart: string = '#FFE0EB';
  heroEnd: string = '#E2EDFF';
  actionStart: string = '#C93A76';
  actionEnd: string = '#B8336B';
  onAction: string = '#FFFFFF';
  success: string = '#1E7B4B';
  successContainer: string = '#D5F3E0';
  onSuccessContainer: string = '#0B3A22';
  warning: string = '#8A5A00';
  warningContainer: string = '#FFE9BF';
  onWarningContainer: string = '#2C1B00';
  error: string = '#BA1A1A';
  errorContainer: string = '#FFDAD6';
  onErrorContainer: string = '#410002';
  pillSurface: string = '#B8FFFFFF';
  railBg: string = '#FFF1F5';
  divider: string = '#EFD9E0';

  toneColors(tone: Tone): ToneColors {
    if (tone === Tone.ACTIVE) {
      return new ToneColors(this.primaryContainer, this.onPrimaryContainer, this.primary);
    }
    if (tone === Tone.SUCCESS) {
      return new ToneColors(this.successContainer, this.onSuccessContainer, this.success);
    }
    if (tone === Tone.WARNING) {
      return new ToneColors(this.warningContainer, this.onWarningContainer, this.warning);
    }
    if (tone === Tone.ERROR) {
      return new ToneColors(this.errorContainer, this.onErrorContainer, this.error);
    }
    return new ToneColors(this.surfaceHigh, this.onSurfaceVariant, this.outline);
  }

  static light(): ThemePalette {
    const p = new ThemePalette();
    p.isDark = false;
    p.isEvernight = false;
    p.primary = '#D83878';
    p.onPrimary = '#FFFFFF';
    p.primaryContainer = '#FFE4EF';
    p.onPrimaryContainer = '#690C36';
    p.secondary = '#2E6BC2';
    p.onSecondary = '#FFFFFF';
    p.secondaryContainer = '#DDE9FF';
    p.onSecondaryContainer = '#0A2550';
    p.background = '#F1F3F5';
    p.onBackground = '#18191C';
    p.surface = '#F1F3F5';
    p.card = '#FFFFFF';
    p.surfaceLow = '#E8ECEF';
    p.surfaceContainer = '#ECEFF2';
    p.surfaceHigh = '#E4E8EC';
    p.surfaceHighest = '#DCE1E6';
    p.onSurface = '#18191C';
    p.onSurfaceVariant = '#60646C';
    p.outline = '#8A8F99';
    p.outlineVariant = '#12000000';
    p.inverseSurface = '#2A2C30';
    p.inverseOnSurface = '#F5F6F8';
    p.heroStart = '#FFE6F0';
    p.heroEnd = '#E7F0FF';
    p.actionStart = '#DF3D7E';
    p.actionEnd = '#C82D6B';
    p.onAction = '#FFFFFF';
    p.success = '#1E7B4B';
    p.successContainer = '#D9F4E4';
    p.onSuccessContainer = '#0C3D24';
    p.warning = '#9A6200';
    p.warningContainer = '#FFECC4';
    p.onWarningContainer = '#331F00';
    p.error = '#C62828';
    p.errorContainer = '#FFDFDC';
    p.onErrorContainer = '#4A0707';
    p.pillSurface = '#CCFFFFFF';
    p.railBg = '#F6F7F9';
    p.divider = '#14000000';
    return p;
  }

  static dark(): ThemePalette {
    const p = new ThemePalette();
    p.isDark = true;
    p.isEvernight = false;
    p.primary = '#FF8EB8';
    p.onPrimary = '#4D0A2A';
    p.primaryContainer = '#5C223B';
    p.onPrimaryContainer = '#FFDCE9';
    p.secondary = '#9CC0FF';
    p.onSecondary = '#0A2D5C';
    p.secondaryContainer = '#1F3F6B';
    p.onSecondaryContainer = '#DCE8FF';
    p.background = '#000000';
    p.onBackground = '#F2F2F7';
    p.surface = '#000000';
    p.card = '#1C1C1E';
    p.surfaceLow = '#141416';
    p.surfaceContainer = '#1C1C1E';
    p.surfaceHigh = '#27272A';
    p.surfaceHighest = '#323236';
    p.onSurface = '#F2F2F7';
    p.onSurfaceVariant = '#98989F';
    p.outline = '#6E6E73';
    p.outlineVariant = '#1AFFFFFF';
    p.inverseSurface = '#F2F2F7';
    p.inverseOnSurface = '#1C1C1E';
    p.heroStart = '#3A192D';
    p.heroEnd = '#17233E';
    p.actionStart = '#FF98BE';
    p.actionEnd = '#F075A5';
    p.onAction = '#3E0620';
    p.success = '#6FD99C';
    p.successContainer = '#123F28';
    p.onSuccessContainer = '#C9F5DA';
    p.warning = '#F5C45E';
    p.warningContainer = '#4B3600';
    p.onWarningContainer = '#FFE4A8';
    p.error = '#FF9A94';
    p.errorContainer = '#5E1818';
    p.onErrorContainer = '#FFDAD8';
    p.pillSurface = '#991C1C1E';
    p.railBg = '#0E0E10';
    p.divider = '#1FFFFFFF';
    return p;
  }

  static evernight(): ThemePalette {
    const p = ThemePalette.dark();
    p.isDark = true;
    p.isEvernight = true;
    p.primary = '#E86B74';
    p.onPrimary = '#360B14';
    p.primaryContainer = '#55222B';
    p.onPrimaryContainer = '#FFDADD';
    p.secondary = '#C8B8F2';
    p.onSecondary = '#2B213B';
    p.secondaryContainer = '#42334E';
    p.onSecondaryContainer = '#EFE2FF';
    p.background = '#09080F';
    p.surface = '#09080F';
    p.card = '#171522';
    p.surfaceLow = '#100E18';
    p.surfaceContainer = '#171522';
    p.surfaceHigh = '#232032';
    p.surfaceHighest = '#2F2B42';
    p.railBg = '#100E18';
    p.error = '#FF99A4';
    p.heroStart = '#1D1830';
    p.heroEnd = '#351828';
    p.actionStart = '#E86B74';
    p.actionEnd = '#D65560';
    p.onAction = '#1B1114';
    p.success = '#6CCB5F';
    p.warning = '#FCE100';
    p.pillSurface = '#66000000';
    p.outlineVariant = '#1AE0656D';
    p.divider = '#1FFFFFFF';
    return p;
  }

  static resolve(mode: ThemeMode, systemDark: boolean): ThemePalette {
    if (mode === ThemeMode.EVERNIGHT) {
      return ThemePalette.evernight();
    }
    if (mode === ThemeMode.DARK) {
      return ThemePalette.dark();
    }
    if (mode === ThemeMode.LIGHT) {
      return ThemePalette.light();
    }
    return systemDark ? ThemePalette.dark() : ThemePalette.light();
  }
}

export class AppSymbols {
  static readonly HOME: Resource = $r('sys.symbol.house');
  static readonly HOME_FILL: Resource = $r('sys.symbol.house_fill');
  static readonly TASKS: Resource = $r('sys.symbol.list_checkmask');
  static readonly TASKS_FILL: Resource = $r('sys.symbol.list_bullet');
  static readonly LOGS: Resource = $r('sys.symbol.doc_plaintext');
  static readonly LOGS_FILL: Resource = $r('sys.symbol.doc_plaintext_fill');
  static readonly SETTINGS: Resource = $r('sys.symbol.gearshape');
  static readonly SETTINGS_FILL: Resource = $r('sys.symbol.gearshape_fill');
  static readonly PLAY: Resource = $r('sys.symbol.play_fill');
  static readonly STOP: Resource = $r('sys.symbol.stop_circle_fill');
  static readonly PAUSE: Resource = $r('sys.symbol.pause_fill');
  static readonly CHEVRON_RIGHT: Resource = $r('sys.symbol.chevron_right');
  static readonly CHEVRON_LEFT: Resource = $r('sys.symbol.chevron_left');
  static readonly CHEVRON_DOWN: Resource = $r('sys.symbol.chevron_down');
  static readonly CHEVRON_UP: Resource = $r('sys.symbol.chevron_up');
  static readonly BOLT: Resource = $r('sys.symbol.bolt_1');
  static readonly GIFT: Resource = $r('sys.symbol.gift_fill');
  static readonly CALENDAR: Resource = $r('sys.symbol.calendar');
  static readonly STAR: Resource = $r('sys.symbol.star_fill');
  static readonly TROPHY: Resource = $r('sys.symbol.star_trophy_fill');
  static readonly PLANET: Resource = $r('sys.symbol.planets');
  static readonly WAND: Resource = $r('sys.symbol.wand_and_stars_fill');
  static readonly TICKET: Resource = $r('sys.symbol.ticket_fill');
  static readonly BAG: Resource = $r('sys.symbol.bag_fill');
  static readonly ACCOUNT: Resource = $r('sys.symbol.person_crop_circle_fill');
  static readonly TEAM: Resource = $r('sys.symbol.person_2_fill');
  static readonly DISPLAY: Resource = $r('sys.symbol.display');
  static readonly FULLSCREEN: Resource = $r('sys.symbol.full_screen');
  static readonly EXIT_FULLSCREEN: Resource = $r('sys.symbol.exit_full_screen');
  static readonly DIM: Resource = $r('sys.symbol.sun_min');
  static readonly BRIGHT: Resource = $r('sys.symbol.sun_max');
  static readonly MOON: Resource = $r('sys.symbol.moon_fill');
  static readonly PALETTE: Resource = $r('sys.symbol.paintpalette');
  static readonly CLOCK: Resource = $r('sys.symbol.clock');
  static readonly WIFI: Resource = $r('sys.symbol.wifi');
  static readonly REPEAT: Resource = $r('sys.symbol.repeat');
  static readonly CHECK_CIRCLE: Resource = $r('sys.symbol.checkmark_circle_fill');
  static readonly CHECK: Resource = $r('sys.symbol.checkmark');
  static readonly WARNING: Resource = $r('sys.symbol.exclamationmark_triangle_fill');
  static readonly ERROR_CIRCLE: Resource = $r('sys.symbol.xmark_circle_fill');
  static readonly INFO: Resource = $r('sys.symbol.info_circle_fill');
  static readonly QUESTION: Resource = $r('sys.symbol.questionmark_circle');
  static readonly REFRESH: Resource = $r('sys.symbol.arrow_clockwise');
  static readonly SEARCH: Resource = $r('sys.symbol.magnifyingglass');
  static readonly PLUS: Resource = $r('sys.symbol.plus');
  static readonly MINUS: Resource = $r('sys.symbol.minus');
  static readonly TRASH: Resource = $r('sys.symbol.trash');
  static readonly ARROW_UP: Resource = $r('sys.symbol.arrow_up');
  static readonly ARROW_DOWN: Resource = $r('sys.symbol.arrow_down');
  static readonly CLOSE: Resource = $r('sys.symbol.xmark');
  static readonly DOWNLOAD: Resource = $r('sys.symbol.download');
  static readonly SWAP: Resource = $r('sys.symbol.swap');
  static readonly WEB: Resource = $r('sys.symbol.website');
  static readonly SHIELD: Resource = $r('sys.symbol.checkmark_shield_fill');
  static readonly CLOUD: Resource = $r('sys.symbol.cloud_fill');
  static readonly COINS: Resource = $r('sys.symbol.creditcard_fill');
  static readonly SPARKLE: Resource = $r('sys.symbol.wand_and_stars');
  static readonly CHECK_SQUARE: Resource = $r('sys.symbol.checkmark_square_fill');
  static readonly MAIL: Resource = $r('sys.symbol.envelope_fill');
  static readonly BELL: Resource = $r('sys.symbol.bell_fill');
  static readonly SLIDERS: Resource = $r('sys.symbol.slider_horizontal_2');
  static readonly MESSAGE: Resource = $r('sys.symbol.message_fill');
  static readonly ROUTINE: Resource = $r('sys.symbol.arrow_counterclockwise_clock_fill');
  static readonly FULL_RUN: Resource = $r('sys.symbol.square_stack_3d_fill');
  static readonly COPY: Resource = $r('sys.symbol.rectangle_on_rectangle');
  static readonly OPEN_SIDEBAR: Resource = $r('sys.symbol.open_sidebar');
  static readonly CLOSE_SIDEBAR: Resource = $r('sys.symbol.close_sidebar');
  static readonly SUN_FILL: Resource = $r('sys.symbol.sun_max_fill');
  static readonly PAINTBRUSH: Resource = $r('sys.symbol.paintbrush_fill');
}

export class HeroArtAssets {
  static brandLogo(evernight: boolean): Resource {
    return evernight ? $r('app.media.evernight_logo') : $r('app.media.brand_logo');
  }

  static chibiFull(evernight: boolean): Resource {
    return evernight ? $r('app.media.evernight_full') : $r('app.media.chibi_full');
  }

  static chibiTyping(evernight: boolean): Resource {
    return evernight ? $r('app.media.evernight_typing') : $r('app.media.chibi_typing');
  }

  static chibiWave(evernight: boolean): Resource {
    return evernight ? $r('app.media.evernight_wave') : $r('app.media.chibi_wave');
  }

  static chibiLost(evernight: boolean): Resource {
    return evernight ? $r('app.media.evernight_lost') : $r('app.media.chibi_lost');
  }

  static chibiOk(evernight: boolean): Resource {
    return evernight ? $r('app.media.evernight_ok') : $r('app.media.chibi_ok');
  }

  static overviewOk(evernight: boolean): Resource {
    return evernight ? $r('app.media.evernight_overview_ok') : $r('app.media.overview_ok');
  }

  static chibiDizzy(): Resource {
    return $r('app.media.chibi_dizzy');
  }

  static eveyWide(): Resource {
    return $r('app.media.evey_wide');
  }
}

export function getSysColor(res: resourceManager.Resource): Resource {
  return res;
}
