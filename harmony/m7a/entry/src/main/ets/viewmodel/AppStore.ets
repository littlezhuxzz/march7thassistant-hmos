import { common } from '@kit.AbilityKit';
import { UIContext } from '@kit.ArkUI';
import { BusinessError, zlib } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import fs from '@ohos.file.fs';
import libentry from 'libentry.so';
import { HostConfig } from '../host/HostConfig';
import { HostDiagnostics, HostRuntime } from '../host/HostRuntime';
import { PAYLOAD_ID } from '../payloadmeta/PayloadMeta';
import {
  M7A_CONTROL_BASE,
  M7AControlClient,
  M7AControlConfigResult,
  M7AControlLog,
  M7AControlStartResult,
  M7AControlStatus,
  M7AControlStep,
  M7AControlStopResult,
  m7aErrorMessage
} from '../common/ControlClient';
import { catalogFromApiResult, loadCatalogFromFilesDir, resolveAvatarUri } from '../common/CatalogLoader';
import { WindowManager } from '../common/WindowManager';
import { ThemeMode, ThemePalette } from '../model/ThemeModels';
import {
  GameCatalog,
  HOME_TASKS,
  PAUSE_AUTO_STOP_MS,
  StepResult,
  StepStatus,
  TaskConfig,
  TaskId,
  TaskPage,
  isStepsIdle,
  plannedSteps,
  stepIdOfPythonName,
  taskIdTitle
} from '../model/TaskModels';

const DOMAIN = 0x0000;
const TAG = 'M7AStore';
const BUSY_STATES: string[] = ['starting', 'queued', 'running', 'stopping'];

export enum WebOverlayMode {
  HIDDEN = 'HIDDEN',
  LOGIN = 'LOGIN',
  LIVE_LARGE = 'LIVE_LARGE',
  LIVE_SMALL = 'LIVE_SMALL',
  LIVE_FULL = 'LIVE_FULL'
}

export enum NavRouteName {
  TASK_PAGE = 'TASK_PAGE',
  POWER_PLAN = 'POWER_PLAN',
  TEAM_RULES = 'TEAM_RULES',
  TEAM_EDITOR = 'TEAM_EDITOR',
  STATIONS = 'STATIONS'
}

export class NavRouteParam {
  page: string = '';
  arg: string = '';

  constructor(page: string, arg: string = '') {
    this.page = page;
    this.arg = arg;
  }
}

interface UiPrefsData {
  themeMode?: string;
  evernightUnlocked?: boolean;
  shortcutUsed?: boolean;
  homeTask?: string;
  webLoginRemembered?: boolean;
  ocrEngine?: string;
}

@ObservedV2
export class AppStore {
  private static shared: AppStore | null = null;

  private appContext: common.UIAbilityContext | null = null;
  private uiContext: UIContext | null = null;
  private client: M7AControlClient = new M7AControlClient(M7A_CONTROL_BASE, HostConfig.CONTROL_TOKEN);
  private pollTimer: number = -1;
  private pollBusy: boolean = false;
  private bootRunning: boolean = false;
  private pythonStarted: boolean = false;
  private configLoadedFromPy: boolean = false;
  private catalogLoadedFromPy: boolean = false;
  private saveTimer: number = -1;
  private toastTimer: number = -1;
  private hintTimer: number = -1;
  private pauseAutoStopTimer: number = -1;
  private backgroundedAt: number = 0;
  private pausePending: boolean = false;
  private loginWaitingForTransition: boolean = false;
  private logoTapTimes: number[] = [];
  private logoHintUntil: number = 0;
  private mascotTapTimes: number[] = [];
  private mascotHintUntil: number = 0;
  private lastKnownTaskState: string = 'idle';

  filesDir: string = '';
  libDir: string = '';
  pathStack: NavPathStack = new NavPathStack();
  homeScroller: Scroller = new Scroller();
  tasksScroller: Scroller = new Scroller();
  settingsScroller: Scroller = new Scroller();
  copyLogsListener: (() => void) | null = null;
  @Trace catalog: GameCatalog = GameCatalog.empty();
  @Trace config: TaskConfig = new TaskConfig();

  // Navigation & UI chrome
  @Trace currentTab: number = 0;
  @Trace stackDepth: number = 0;
  @Trace configVersion: number = 0;
  @Trace catalogVersion: number = 0;

  // Theme / Easter egg
  @Trace themeMode: ThemeMode = ThemeMode.SYSTEM;
  @Trace evernightUnlocked: boolean = false;
  @Trace shortcutUsed: boolean = false;
  @Trace tapHintText: string = '';
  @Trace mascotDizzy: boolean = false;

  // WebView overlay controls
  @Trace loginOverlayOpen: boolean = false;
  @Trace liveFullscreen: boolean = false;
  @Trace liveShrunk: boolean = false;
  @Trace webDimmed: boolean = false;
  @Trace webLoginRemembered: boolean = false;
  @Trace homeTask: TaskId = TaskId.ROUTINE;
  @Trace ocrEngine: string = 'mslite_npu';
  @Trace activeOcrEngine: string = '';
  @Trace ocrNpuDevice: string = '';
  @Trace ocrSwitching: boolean = false;
  @Trace consoleLogBytes: number = 0;

  // Engine / Host / Login state
  @Trace controlOnline: boolean = false;
  @Trace engineReady: boolean = false;
  @Trace engineMessage: string = '正在启动任务引擎…';
  @Trace pollFailures: number = 0;
  @Trace serviceState: string = '';
  @Trace loggedIn: boolean = false;
  @Trace entryState: string = '';
  @Trace bridgeReady: boolean = false;
  @Trace bridgeVersion: string = '';
  @Trace freeMinutes: number = -1;
  @Trace paidMinutes: number = -1;
  @Trace playCardActive: boolean = false;
  @Trace chromeMajor: number = 0;
  @Trace bridgeMode: string = 'none';
  @Trace hostServerRunning: boolean = false;
  @Trace webPageLoading: boolean = false;
  @Trace webNavError: string = '';

  // Task / Execution state
  @Trace canStart: boolean = false;
  @Trace taskBusy: boolean = false;
  @Trace taskId: string = '';
  @Trace taskName: string = '';
  @Trace taskState: string = 'idle';
  @Trace taskResult: string = '';
  @Trace taskErrorCode: string = '';
  @Trace taskSummary: string = '';
  @Trace taskMessage: string = '';
  @Trace cloudStage: string = '';
  @Trace cloudProgress: string = '';
  @Trace elapsedSeconds: number = 0;
  @Trace steps: StepResult[] = [];
  @Trace pauseActive: boolean = false;
  @Trace pauseReason: string = '';
  @Trace actionBusy: boolean = false;
  @Trace configSaveFailed: boolean = false;
  @Trace saveMessage: string = '';
  @Trace toastText: string = '';
  @Trace progressTimestamps: Record<string, number> = {};

  // Logs
  @Trace logs: M7AControlLog[] = [];
  @Trace totalLogCount: number = 0;

  // Modal signals
  @Trace showHomeTaskSheet: boolean = false;
  @Trace showAccountSheet: boolean = false;
  @Trace showQueueSheet: boolean = false;
  @Trace showStopConfirm: boolean = false;
  @Trace pendingConfirmTitle: string = '';
  @Trace pendingConfirmBody: string = '';
  @Trace showConfirmDialog: boolean = false;
  private pendingConfirmAction: (() => void) | null = null;

  static getInstance(): AppStore {
    if (AppStore.shared === null) {
      AppStore.shared = new AppStore();
    }
    return AppStore.shared;
  }

  get palette(): ThemePalette {
    return ThemePalette.resolve(this.themeMode, WindowManager.getInstance().systemDark);
  }

  get isEvernight(): boolean {
    return this.themeMode === ThemeMode.EVERNIGHT && this.evernightUnlocked;
  }

  get contentOffsetLeft(): number {
    return 0;
  }

  bindUIContext(ctx: UIContext): void {
    this.uiContext = ctx;
  }

  get webRunActive(): boolean {
    return this.taskBusy;
  }

  get windingDown(): boolean {
    return this.taskState === 'stopping';
  }

  get webOverlayMode(): WebOverlayMode {
    if (this.loginOverlayOpen) {
      return WebOverlayMode.LOGIN;
    }
    if (!this.webRunActive) {
      return WebOverlayMode.HIDDEN;
    }
    if (this.liveFullscreen) {
      return WebOverlayMode.LIVE_FULL;
    }
    const onHome = this.stackDepth === 0 && this.currentTab === 0;
    if (onHome && !this.liveShrunk) {
      return WebOverlayMode.LIVE_LARGE;
    }
    return WebOverlayMode.LIVE_SMALL;
  }

  get latestTaskLog(): string {
    for (let i = this.logs.length - 1; i >= 0; i--) {
      const item = this.logs[i];
      if (item.text !== undefined && item.text.length > 0 && item.category !== 'DEBUG') {
        return item.text.replace(/\n/g, ' ');
      }
    }
    return '';
  }

  get effectiveLoggedIn(): boolean {
    if (this.controlOnline) {
      return this.loggedIn;
    }
    return this.webLoginRemembered;
  }

  bindContext(context: common.UIAbilityContext): void {
    this.appContext = context;
    this.filesDir = context.filesDir;
    this.loadUiPrefs();
    this.loadLocalConfigBackup();
    const diskCatalog = loadCatalogFromFilesDir(this.filesDir);
    if (diskCatalog.characters.length > 0 || diskCatalog.getInstances(this.config.instanceType).length > 0) {
      this.catalog = diskCatalog;
      this.catalogVersion += 1;
    }
    WindowManager.getInstance().applyThemeColorMode(this.themeMode);
  }

  start(): void {
    if (this.pollTimer >= 0) {
      return;
    }
    HostRuntime.getInstance().ensureStarted();
    this.refreshHostDiagnostics();
    this.pollTimer = setInterval(() => {
      this.pollStatus();
    }, 1000);
    this.pollStatus();
    this.bootstrapRuntime();
  }

  stop(): void {
    if (this.pollTimer >= 0) {
      clearInterval(this.pollTimer);
      this.pollTimer = -1;
    }
    if (this.saveTimer >= 0) {
      clearTimeout(this.saveTimer);
      this.saveTimer = -1;
    }
    if (this.toastTimer >= 0) {
      clearTimeout(this.toastTimer);
      this.toastTimer = -1;
    }
    if (this.hintTimer >= 0) {
      clearTimeout(this.hintTimer);
      this.hintTimer = -1;
    }
    this.clearPauseAutoStop();
  }

  refreshHostDiagnostics(): void {
    const diag: HostDiagnostics = HostRuntime.getInstance().getHostDiagnostics();
    this.chromeMajor = diag.chromeMajor;
    this.bridgeMode = diag.bridgeMode;
    this.hostServerRunning = diag.serverRunning;
    this.webPageLoading = diag.pageLoading;
    this.webNavError = diag.navError;
    if (diag.bridgeVersion.length > 0) {
      this.bridgeVersion = diag.bridgeVersion;
    }
    if (diag.bridgeReady) {
      this.bridgeReady = true;
    }
  }

  avatarUri(characterKey: string): string {
    return resolveAvatarUri(this.filesDir, characterKey);
  }

  stampMillis(key: string): number {
    const v = this.progressTimestamps[key];
    return v !== undefined && v > 0 ? v : 0;
  }

  private uiPrefsPath(): string {
    return this.filesDir + '/ui_prefs.json';
  }

  private localConfigPath(): string {
    return this.filesDir + '/data/ui_config.json';
  }

  private loadUiPrefs(): void {
    try {
      const path = this.uiPrefsPath();
      if (!fs.accessSync(path)) {
        return;
      }
      const text = fs.readTextSync(path);
      const data = JSON.parse(text) as UiPrefsData;
      this.evernightUnlocked = data.evernightUnlocked === true;
      this.shortcutUsed = data.shortcutUsed === true;
      this.webLoginRemembered = data.webLoginRemembered === true;
      if (data.themeMode === ThemeMode.LIGHT) {
        this.themeMode = ThemeMode.LIGHT;
      } else if (data.themeMode === ThemeMode.DARK) {
        this.themeMode = ThemeMode.DARK;
      } else if (data.themeMode === ThemeMode.EVERNIGHT && this.evernightUnlocked) {
        this.themeMode = ThemeMode.EVERNIGHT;
      } else {
        this.themeMode = ThemeMode.SYSTEM;
      }
      if (data.homeTask !== undefined) {
        for (let i = 0; i < HOME_TASKS.length; i++) {
          if (HOME_TASKS[i] === data.homeTask) {
            this.homeTask = HOME_TASKS[i];
          }
        }
      }
      if (data.ocrEngine === 'mslite_npu' || data.ocrEngine === 'core_vision' || data.ocrEngine === 'onnx_cpu') {
        this.ocrEngine = data.ocrEngine;
      }
    } catch (err) {
      hilog.warn(DOMAIN, TAG, 'loadUiPrefs failed: %{public}s', String(err));
    }
  }

  private saveUiPrefs(): void {
    if (this.filesDir.length === 0) {
      return;
    }
    try {
      const data: UiPrefsData = {
        themeMode: this.themeMode,
        evernightUnlocked: this.evernightUnlocked,
        shortcutUsed: this.shortcutUsed,
        homeTask: this.homeTask,
        webLoginRemembered: this.webLoginRemembered,
        ocrEngine: this.ocrEngine
      };
      const file = fs.openSync(this.uiPrefsPath(), fs.OpenMode.CREATE | fs.OpenMode.READ_WRITE | fs.OpenMode.TRUNC);
      fs.writeSync(file.fd, JSON.stringify(data));
      fs.closeSync(file);
    } catch (err) {
      hilog.warn(DOMAIN, TAG, 'saveUiPrefs failed: %{public}s', String(err));
    }
  }

  private loadLocalConfigBackup(): void {
    try {
      const path = this.localConfigPath();
      if (!fs.accessSync(path)) {
        return;
      }
      const text = fs.readTextSync(path);
      const parsed = JSON.parse(text) as Record<string, Object | null>;
      this.config.applyPythonSettings(parsed);
      this.configVersion += 1;
    } catch (err) {
      // ignore missing backup
    }
  }

  private saveLocalConfigBackup(): void {
    if (this.filesDir.length === 0) {
      return;
    }
    try {
      const dir = this.filesDir + '/data';
      if (!fs.accessSync(dir)) {
        fs.mkdirSync(dir, true);
      }
      const payload = JSON.stringify(this.config.toPythonSettings(this.catalog));
      const file = fs.openSync(this.localConfigPath(), fs.OpenMode.CREATE | fs.OpenMode.READ_WRITE | fs.OpenMode.TRUNC);
      fs.writeSync(file.fd, payload);
      fs.closeSync(file);
    } catch (err) {
      hilog.warn(DOMAIN, TAG, 'saveLocalConfigBackup failed: %{public}s', String(err));
    }
  }

  // ------------------------------------------------------------------
  // Embedded CPython bootstrap
  // ------------------------------------------------------------------

  private async bootstrapRuntime(): Promise<void> {
    if (this.bootRunning) {
      return;
    }
    this.bootRunning = true;
    try {
      if (this.appContext === null) {
        this.engineMessage = '无法获取应用上下文';
        this.bootRunning = false;
        return;
      }
      this.filesDir = this.appContext.filesDir;
      this.libDir = libentry.getLibDir();
      this.engineMessage = '正在准备运行环境…';
      const ready = await this.ensurePayload();
      if (!ready) {
        this.engineMessage = '运行环境准备失败，请重启应用';
        this.bootRunning = false;
        return;
      }
      const diskCatalog = loadCatalogFromFilesDir(this.filesDir);
      if (diskCatalog.characters.length > 0) {
        this.catalog = diskCatalog;
        this.catalogVersion += 1;
      }
      this.startEmbeddedPython();
    } catch (error) {
      this.engineMessage = '运行环境准备失败：' + m7aErrorMessage(error as BusinessError);
    }
    this.bootRunning = false;
  }

  private async ensurePayload(): Promise<boolean> {
    const marker = this.filesDir + '/python/.payload-id';
    const outDir = this.filesDir + '/python';
    try {
      if (fs.accessSync(marker)) {
        const current = fs.readTextSync(marker).trim();
        if (current === PAYLOAD_ID) {
          const ctrlPath = outDir + '/app/harmony/python-bridge/m7a_bridge/control.py';
          if (fs.accessSync(ctrlPath) && fs.readTextSync(ctrlPath).indexOf('/config') >= 0) {
            this.engineMessage = '正在启动任务引擎…';
            return true;
          }
        }
      }
    } catch (err) {
      // first launch
    }
    try {
      if (fs.accessSync(outDir)) {
        this.engineMessage = '正在更新运行环境…';
        this.removeTree(outDir);
      }
      fs.mkdirSync(outDir, true);
      this.engineMessage = '正在解压运行环境（首次启动）…';
      await zlib.decompressFile(this.libDir + '/python-payload.zip', outDir);
      const markerFile = fs.openSync(marker, fs.OpenMode.CREATE | fs.OpenMode.READ_WRITE | fs.OpenMode.TRUNC);
      fs.writeSync(markerFile.fd, PAYLOAD_ID);
      fs.closeSync(markerFile);
      this.engineMessage = '正在启动任务引擎…';
      return true;
    } catch (error) {
      hilog.error(DOMAIN, TAG, 'extract payload failed: %{public}s', m7aErrorMessage(error as BusinessError));
      return false;
    }
  }

  private removeTree(target: string): void {
    try {
      if (!fs.accessSync(target)) {
        return;
      }
      const stat = fs.statSync(target);
      if (stat.isDirectory()) {
        const children = fs.listFileSync(target);
        for (let i = 0; i < children.length; i++) {
          this.removeTree(target + '/' + children[i]);
        }
        fs.rmdirSync(target);
      } else {
        fs.unlinkSync(target);
      }
    } catch (err) {
      // best effort
    }
  }

  private startEmbeddedPython(): void {
    try {
      const env: Record<string, string> = {
        'M7A_DATA_DIR': this.filesDir + '/data',
        'M7A_HOST_URL': 'http://127.0.0.1:' + HostConfig.PORT.toString(),
        'M7A_HOST_TOKEN': HostConfig.TOKEN,
        'M7A_CONTROL_PORT': '17892',
        'M7A_CONTROL_TOKEN': HostConfig.CONTROL_TOKEN,
        'M7A_WORKSPACE': this.filesDir + '/python/app',
        'M7A_LIGHT_GAME': '1',
        'M7A_ECHO_LOG': '0',
        'M7A_PRELOAD_OCR': '1',
        'M7A_OCR_ENGINE': this.ocrEngine
      };
      const script = this.filesDir + '/python/app/harmony/python-bridge/run_cloud.py';
      const result = libentry.startPython(this.filesDir, script, JSON.stringify(env));
      this.pythonStarted = result.ok;
      if (result.ok) {
        this.engineMessage = '正在启动任务引擎…';
      } else {
        this.engineMessage = '任务引擎启动失败：' + result.message;
      }
    } catch (error) {
      this.engineMessage = '任务引擎启动失败：' + m7aErrorMessage(error as BusinessError);
    }
  }

  // ------------------------------------------------------------------
  // Polling & sync
  // ------------------------------------------------------------------

  async pollStatus(): Promise<void> {
    if (this.pollBusy) {
      return;
    }
    this.pollBusy = true;
    this.refreshHostDiagnostics();
    try {
      const snapshot = await this.client.fetchStatus();
      this.applySnapshot(snapshot);
      if (snapshot.ok === true && snapshot.state !== 'starting') {
        if (!this.catalogLoadedFromPy) {
          this.syncCatalogFromPython();
        }
        if (!this.configLoadedFromPy) {
          this.syncConfigFromPython();
        }
      }
    } catch (err) {
      this.onPollFailure();
    }
    this.pollBusy = false;
  }

  private async syncCatalogFromPython(): Promise<void> {
    try {
      const res = await this.client.fetchCatalog();
      if (res.ok === true) {
        const loaded = catalogFromApiResult(res);
        if (loaded.characters.length > 0 || loaded.getInstances(this.config.instanceType).length > 0) {
          this.catalog = loaded;
          this.catalogLoadedFromPy = true;
          this.catalogVersion += 1;
        }
      }
    } catch (err) {
      // retry next poll
    }
  }

  private async syncConfigFromPython(): Promise<void> {
    try {
      const res: M7AControlConfigResult = await this.client.fetchConfig();
      if (res.ok === true && res.settings !== undefined && res.settings !== null) {
        this.config.applyPythonSettings(res.settings);
        this.configLoadedFromPy = true;
        this.configVersion += 1;
        this.saveLocalConfigBackup();
      }
      if (res.progress !== undefined && res.progress !== null) {
        this.applyProgressRecord(res.progress);
      }
    } catch (err) {
      // retry next poll
    }
  }

  private onPollFailure(): void {
    const nextFail = this.pollFailures + 1;
    this.pollFailures = nextFail;
    if (nextFail >= 3) {
      this.controlOnline = false;
      this.engineReady = false;
      this.canStart = false;
      if (nextFail >= 45) {
        this.engineMessage = '任务引擎未响应';
      } else if (this.engineMessage.length === 0) {
        this.engineMessage = '正在连接任务引擎…';
      }
    }
  }

  private applyProgressRecord(progress: Record<string, Object | null>): void {
    const next: Record<string, number> = {};
    const keys = Object.keys(progress);
    for (let i = 0; i < keys.length; i++) {
      const k = keys[i];
      const v = progress[k];
      if (k.endsWith('_timestamp') && typeof v === 'number' && Number.isFinite(v) && v > 0) {
        next[k] = Math.floor(v * 1000);
      }
    }
    this.progressTimestamps = next;
  }

  private applySnapshot(snapshot: M7AControlStatus): void {
    this.pollFailures = 0;
    const online = snapshot.ok === true;
    const svcState = snapshot.state !== undefined ? snapshot.state : '';
    this.controlOnline = online;
    this.engineReady = online && svcState !== 'starting';
    this.serviceState = svcState;
    this.engineMessage = svcState === 'starting' ? '正在启动任务引擎…' : '';

    let isLoggedIn = false;
    let entry = '';
    if (snapshot.login !== undefined && snapshot.login !== null) {
      isLoggedIn = snapshot.login.logged_in === true;
      entry = snapshot.login.entry_state !== undefined && snapshot.login.entry_state !== null ? snapshot.login.entry_state : '';
      if (snapshot.login.bridge_ready === true) {
        this.bridgeReady = true;
      }
    } else if (snapshot.logged_in !== undefined) {
      isLoggedIn = snapshot.logged_in === true;
      entry = snapshot.login_state !== undefined && snapshot.login_state !== null ? snapshot.login_state : '';
    }
    this.loggedIn = isLoggedIn;
    this.entryState = entry;

    if (isLoggedIn && !this.webLoginRemembered) {
      this.webLoginRemembered = true;
      this.saveUiPrefs();
    } else if (snapshot.login !== undefined && snapshot.login.login_state === 'logged_out' && this.webLoginRemembered) {
      this.webLoginRemembered = false;
      this.saveUiPrefs();
    }

    if (this.loginOverlayOpen) {
      if (!isLoggedIn) {
        this.loginWaitingForTransition = true;
      } else if (this.loginWaitingForTransition) {
        this.loginWaitingForTransition = false;
        this.closeWebLogin();
        this.showToast('登录成功，已返回小助手');
      }
    }

    if (snapshot.host !== undefined && snapshot.host !== null) {
      const host = snapshot.host;
      if (typeof host.bridge_version === 'string' && host.bridge_version.length > 0) {
        this.bridgeVersion = host.bridge_version;
      }
      if (host.bridge_ready === true) {
        this.bridgeReady = true;
      }
      if (host.wallet !== undefined && host.wallet !== null) {
        this.freeMinutes = typeof host.wallet.freeMin === 'number' ? host.wallet.freeMin : -1;
        this.paidMinutes = typeof host.wallet.paidMin === 'number' ? host.wallet.paidMin : -1;
        this.playCardActive = host.wallet.playCardActive === true;
      }
    }

    if (snapshot.control !== undefined && snapshot.control !== null) {
      const serverPaused = snapshot.control.paused === true;
      if (serverPaused) {
        this.pausePending = false;
        this.pauseActive = true;
        this.pauseReason = typeof snapshot.control.pause_reason === 'string' ? snapshot.control.pause_reason : '';
      } else if (!this.pausePending) {
        this.pauseActive = false;
        this.pauseReason = '';
      }
    } else if (!this.pausePending) {
      this.pauseActive = false;
      this.pauseReason = '';
    }

    if (snapshot.progress !== undefined && snapshot.progress !== null) {
      this.applyProgressRecord(snapshot.progress);
    }

    let busy = false;
    let tId = '';
    let label = '';
    let st = 'idle';
    let resText = '';
    let errCode = '';
    let summary = '';
    let msg = '';
    let stage = '';
    let cloudProg = '';
    let elapsed = 0;
    const stepList: StepResult[] = [];

    if (snapshot.task !== undefined && snapshot.task !== null) {
      const t = snapshot.task;
      st = typeof t.state === 'string' ? t.state : 'idle';
      busy = BUSY_STATES.indexOf(st) >= 0 || t.queued === true;
      tId = typeof t.task === 'string' ? t.task : '';
      label = this.taskLabelOf(tId);
      resText = typeof t.result === 'string' ? t.result : '';
      errCode = typeof t.error_code === 'string' ? t.error_code : '';
      summary = typeof t.summary === 'string' ? t.summary : '';
      msg = typeof t.message === 'string' ? t.message : '';
      stage = typeof t.cloud_stage === 'string' ? t.cloud_stage : '';
      cloudProg = typeof t.cloud_progress === 'string' ? t.cloud_progress : '';
      elapsed = typeof t.elapsed_s === 'number' ? Math.round(t.elapsed_s) : 0;
      if (Array.isArray(t.steps)) {
        const mergedMap: Map<string, StepResult> = new Map<string, StepResult>();
        for (let i = 0; i < t.steps.length; i++) {
          const rawStep: M7AControlStep = t.steps[i];
          const nm = typeof rawStep.name === 'string' ? rawStep.name : '';
          const sst = typeof rawStep.state === 'string' ? rawStep.state : '';
          const det = typeof rawStep.detail === 'string' ? rawStep.detail : '';
          let status = StepStatus.PENDING;
          if (sst === 'started') status = StepStatus.RUNNING;
          else if (sst === 'succeeded') status = StepStatus.DONE;
          else if (sst === 'handoff') status = StepStatus.HANDOFF;
          else if (sst === 'failed') status = StepStatus.FAILED;
          else if (sst === 'stopped') status = StepStatus.STOPPED;
          if (!busy && status === StepStatus.RUNNING) {
            if (st === 'handoff') status = StepStatus.HANDOFF;
            else if (st === 'stopped' || st === 'cancelled') status = StepStatus.STOPPED;
            else status = StepStatus.FAILED;
          }
          if (nm.length > 0) {
            mergedMap.set(nm, new StepResult(stepIdOfPythonName(nm), nm, status, det, 0));
          }
        }
        mergedMap.forEach((v: StepResult) => {
          stepList.push(v);
        });
      }
    }

    if (this.lastKnownTaskState !== st) {
      this.lastKnownTaskState = st;
      if (!busy) {
        this.liveFullscreen = false;
        this.liveShrunk = false;
        this.webDimmed = false;
        WindowManager.getInstance().setFullscreenLandscape(false);
        WindowManager.getInstance().setDimmed(false);
        this.clearPauseAutoStop();
        if (this.configLoadedFromPy) {
          this.syncConfigFromPython();
        }
      }
    }

    this.taskBusy = busy;
    this.taskId = tId;
    this.taskName = label;
    this.taskState = st;
    this.taskResult = resText;
    this.taskErrorCode = errCode;
    this.taskSummary = summary;
    this.taskMessage = msg;
    this.cloudStage = stage;
    this.cloudProgress = cloudProg;
    this.elapsedSeconds = elapsed;
    this.steps = stepList;

    const ready = snapshot.ready === true;
    this.canStart = snapshot.can_start === true && isLoggedIn && !busy && !this.actionBusy && ready;

    if (Array.isArray(snapshot.logs)) {
      this.logs = snapshot.logs;
    }
    if (typeof snapshot.log_count === 'number') {
      this.totalLogCount = snapshot.log_count;
    }
    if (snapshot.ocr !== undefined && snapshot.ocr !== null) {
      const activeMode = snapshot.ocr.active_mode;
      this.activeOcrEngine = typeof activeMode === 'string' ? activeMode : '';
      const npuDev = snapshot.ocr.npu_device;
      this.ocrNpuDevice = typeof npuDev === 'string' ? npuDev : '';
    }
  }

  taskLabelOf(rawTask: string): string {
    switch (rawTask) {
      case 'MAIN': return taskIdTitle(TaskId.MAIN);
      case 'ROUTINE': return taskIdTitle(TaskId.ROUTINE);
      case 'DAILY': return taskIdTitle(TaskId.DAILY);
      case 'POWER': return taskIdTitle(TaskId.POWER);
      case 'REDEEM': return taskIdTitle(TaskId.REDEEM);
      case 'CURRENCY_WARS': return taskIdTitle(TaskId.CURRENCY_WARS);
      case 'CURRENCY_WARS_LOOP': return taskIdTitle(TaskId.CURRENCY_WARS_LOOP);
      case 'DIVERGENT': return taskIdTitle(TaskId.DIVERGENT);
      case 'DIVERGENT_LOOP': return taskIdTitle(TaskId.DIVERGENT_LOOP);
      case 'FORGOTTEN_HALL': return taskIdTitle(TaskId.FORGOTTEN_HALL);
      case 'PURE_FICTION': return taskIdTitle(TaskId.PURE_FICTION);
      case 'APOCALYPTIC': return taskIdTitle(TaskId.APOCALYPTIC);
      case 'UNKNOWABLE': return taskIdTitle(TaskId.UNKNOWABLE);
      case 'DREAMLAND': return taskIdTitle(TaskId.DREAMLAND);
      default: return rawTask;
    }
  }

  // ------------------------------------------------------------------
  // Config mutations (immediate local + debounced POST /config)
  // ------------------------------------------------------------------

  notifyConfigChanged(): void {
    this.configVersion += 1;
    this.saveLocalConfigBackup();
    this.scheduleConfigPush();
  }

  private scheduleConfigPush(): void {
    if (this.saveTimer >= 0) {
      clearTimeout(this.saveTimer);
    }
    this.saveTimer = setTimeout(() => {
      this.saveTimer = -1;
      this.pushConfigToPython();
    }, 180);
  }

  async pushConfigToPython(): Promise<boolean> {
    if (!this.engineReady || this.taskBusy) {
      return false;
    }
    try {
      const payload = this.config.toPythonSettings(this.catalog);
      const res = await this.client.saveConfig(payload);
      if (res.ok === true) {
        this.configSaveFailed = false;
        this.saveMessage = '';
        return true;
      }
      this.configSaveFailed = true;
      this.saveMessage = res.message !== undefined ? res.message : '设置保存失败';
      return false;
    } catch (err) {
      this.configSaveFailed = true;
      this.saveMessage = '设置同步失败，请稍后重试';
      return false;
    }
  }

  // ------------------------------------------------------------------
  // Task execution
  // ------------------------------------------------------------------

  async startTask(task: TaskId, useSafePreset: boolean = false): Promise<void> {
    if (this.actionBusy) {
      return;
    }
    if (!this.loggedIn) {
      this.openWebLogin();
      return;
    }
    if (!this.canStart) {
      this.showToast('任务引擎尚未就绪或已有任务在运行');
      return;
    }
    if (isStepsIdle(plannedSteps(task, this.config))) {
      this.showToast('当前没有启用的步骤，请先打开要做的项目');
      return;
    }
    this.actionBusy = true;
    try {
      if (!useSafePreset) {
        await this.pushConfigToPython();
      }
      const settings = useSafePreset ? undefined : this.config.toPythonSettings(this.catalog);
      const res: M7AControlStartResult = await this.client.startTask(task, useSafePreset, settings);
      if (res.ok === true) {
        this.liveShrunk = false;
        this.showToast('已开始：' + taskIdTitle(task));
        this.openTab(0);
      } else {
        const msg = res.message !== undefined ? res.message : (res.code !== undefined ? res.code : '未知错误');
        this.showToast('无法开始：' + msg);
      }
    } catch (error) {
      this.showToast('无法开始：' + m7aErrorMessage(error as BusinessError));
    }
    this.actionBusy = false;
    this.pollStatus();
  }

  async stopTask(): Promise<void> {
    if (this.actionBusy) {
      return;
    }
    this.actionBusy = true;
    this.clearPauseAutoStop();
    try {
      const res: M7AControlStopResult = await this.client.stopTask();
      if (res.ok === true) {
        this.showToast('已请求停止，当前步骤会在下一个检查点结束');
      } else {
        this.showToast('停止请求失败');
      }
    } catch (error) {
      this.showToast('停止请求失败：' + m7aErrorMessage(error as BusinessError));
    }
    this.actionBusy = false;
    this.pollStatus();
  }

  async pauseTask(reason: string): Promise<void> {
    if (!this.taskBusy || this.pauseActive) {
      return;
    }
    this.pauseActive = true;
    this.pauseReason = reason;
    this.pausePending = true;
    HostRuntime.getInstance().releaseInputsSafe();
    try {
      const res = await this.client.pauseTask(reason);
      if (res.ok !== true) {
        this.pausePending = false;
        this.pauseActive = false;
        this.pauseReason = '';
      }
    } catch (err) {
      // task may be winding down or engine momentarily unreachable
      this.pausePending = false;
    }
  }

  async resumeTask(): Promise<void> {
    if (!this.taskBusy) {
      return;
    }
    this.clearPauseAutoStop();
    this.pausePending = false;
    try {
      const res = await this.client.resumeTask();
      if (res.ok === true) {
        this.pauseActive = false;
        this.pauseReason = '';
        this.showToast('已继续任务');
      } else {
        this.showToast('暂时无法继续，请稍候重试');
      }
    } catch (error) {
      this.showToast('继续任务失败：' + m7aErrorMessage(error as BusinessError));
    }
    this.pollStatus();
  }

  async setOcrEngine(engine: string): Promise<void> {
    const normalized: string = engine === 'onnx_cpu'
      ? 'onnx_cpu'
      : (engine === 'core_vision' ? 'core_vision' : 'mslite_npu');
    if (this.taskBusy) {
      this.showToast('任务运行中，请结束后再切换 OCR 引擎');
      return;
    }
    if (this.ocrSwitching) {
      return;
    }
    this.ocrEngine = normalized;
    this.saveUiPrefs();
    if (!this.controlOnline) {
      this.showToast('已保存 OCR 偏好，引擎就绪后生效');
      return;
    }
    this.ocrSwitching = true;
    try {
      const res = await this.client.setOcrEngine(normalized);
      if (res.ok === true) {
        const active: string = typeof res.active_mode === 'string' ? res.active_mode : '';
        this.activeOcrEngine = active;
        this.ocrNpuDevice = typeof res.npu_device === 'string' ? res.npu_device : '';
        if (normalized === 'mslite_npu' && active === 'mslite_npu') {
          this.showToast('已切换至 PP-OCRv4 NPU（MindSpore Lite）');
        } else if (normalized === 'mslite_npu' && active === 'onnx_cpu') {
          this.showToast('PP-OCRv4 NPU 不可用，已回退至 RapidOCR（ONNX CPU）');
        } else if (normalized === 'core_vision' && active !== 'core_vision_kit') {
          this.showToast('系统 OCR 不可用，已回退至 RapidOCR（ONNX CPU）');
        } else if (active === 'core_vision_kit') {
          this.showToast('已切换至 Core Vision Kit（系统 OCR）');
        } else if (active === 'mslite_hybrid' || active === 'mslite_cpu') {
          this.showToast('已切换至 PP-OCRv4（MindSpore Lite ' + active + '）');
        } else {
          this.showToast('已切换至 RapidOCR（ONNX CPU）');
        }
      } else {
        this.showToast('切换 OCR 引擎失败：' + (res.message ?? res.code ?? '未知错误'));
      }
    } catch (error) {
      this.showToast('切换 OCR 引擎失败：' + m7aErrorMessage(error as BusinessError));
    } finally {
      this.ocrSwitching = false;
      this.pollStatus();
    }
  }

  async refreshFullLogs(): Promise<void> {
    try {
      const res = await this.client.fetchLogs(0, 300);
      if (res.ok === true && Array.isArray(res.logs)) {
        this.logs = res.logs;
        if (typeof res.log_count === 'number') {
          this.totalLogCount = res.log_count;
        }
      }
    } catch (err) {
      // ignore
    }
  }

  // ------------------------------------------------------------------
  // App lifecycle
  // ------------------------------------------------------------------

  onAppBackground(): void {
    if (this.taskBusy && !this.windingDown) {
      this.backgroundedAt = Date.now();
      this.pauseTask('background');
      this.schedulePauseAutoStop();
    }
  }

  onAppForeground(): void {
    const bgDuration = this.backgroundedAt > 0 ? (Date.now() - this.backgroundedAt) : 0;
    const shouldAutoStop = bgDuration >= PAUSE_AUTO_STOP_MS && this.taskBusy && this.pauseActive && !this.windingDown;
    this.clearPauseAutoStop();
    if (shouldAutoStop) {
      this.stopTask();
      return;
    }
    this.pollStatus();
  }

  private schedulePauseAutoStop(): void {
    if (this.pauseAutoStopTimer >= 0) {
      clearTimeout(this.pauseAutoStopTimer);
    }
    this.pauseAutoStopTimer = setTimeout(() => {
      this.pauseAutoStopTimer = -1;
      if (this.taskBusy && this.pauseActive) {
        this.stopTask();
      }
    }, PAUSE_AUTO_STOP_MS);
  }

  private clearPauseAutoStop(): void {
    this.backgroundedAt = 0;
    if (this.pauseAutoStopTimer >= 0) {
      clearTimeout(this.pauseAutoStopTimer);
      this.pauseAutoStopTimer = -1;
    }
  }

  // ------------------------------------------------------------------
  // Navigation & overlay helpers
  // ------------------------------------------------------------------

  tabSyncListener: ((index: number) => void) | null = null;

  openTab(index: number): void {
    this.currentTab = index;
    this.pathStack.clear(false);
    this.stackDepth = 0;
    if (index === 3) {
      this.refreshConsoleLogSize();
    }
    if (this.tabSyncListener !== null) {
      this.tabSyncListener(index);
    }
  }

  pushRoute(name: NavRouteName, arg: string = ''): void {
    this.pathStack.pushPathByName(name, new NavRouteParam(name, arg));
    this.stackDepth = this.pathStack.size();
  }

  openTaskPage(page: TaskPage, arg: string = ''): void {
    const paramArg = arg.length > 0 ? (page + '.' + arg) : page;
    this.pushRoute(NavRouteName.TASK_PAGE, paramArg);
  }

  goBack(): boolean {
    if (this.pathStack.size() > 0) {
      this.pathStack.pop();
      this.stackDepth = this.pathStack.size();
      return true;
    }
    return false;
  }

  syncStackDepth(): void {
    this.stackDepth = this.pathStack.size();
  }

  openWebLogin(): void {
    this.loginWaitingForTransition = false;
    this.loginOverlayOpen = true;
    WindowManager.getInstance().setLandscapeForLogin(true);
  }

  closeWebLogin(): void {
    this.loginOverlayOpen = false;
    this.loginWaitingForTransition = false;
    WindowManager.getInstance().setLandscapeForLogin(false);
    this.pollStatus();
  }

  refreshOfficialPage(): void {
    HostRuntime.getInstance().reloadOfficialPage();
    this.showToast('正在刷新云·星穹铁道页面…');
  }

  logoutWebAccount(openLoginAfter: boolean): void {
    HostRuntime.getInstance().clearLoginData();
    this.loggedIn = false;
    this.webLoginRemembered = false;
    this.freeMinutes = -1;
    this.paidMinutes = -1;
    this.playCardActive = false;
    this.saveUiPrefs();
    this.showAccountSheet = false;
    if (openLoginAfter) {
      this.openWebLogin();
    } else {
      this.showToast('已清除云·星穹铁道网页登录态');
    }
  }

  refreshConsoleLogSize(): void {
    try {
      this.consoleLogBytes = libentry.getLogSize(this.filesDir);
    } catch (_error) {
      this.consoleLogBytes = 0;
    }
  }

  clearConsoleLog(): void {
    try {
      const before = this.consoleLogBytes;
      const res = libentry.clearLog(this.filesDir);
      this.refreshConsoleLogSize();
      if (res.ok) {
        const freed = before > 0 ? ('，释放 ' + AppStore.formatBytes(before)) : '';
        this.showToast('已清除 py-console.log' + freed);
      } else {
        this.showToast('清除失败：' + res.message);
      }
    } catch (error) {
      this.showToast('清除失败：' + m7aErrorMessage(error as BusinessError));
    }
  }

  static formatBytes(bytes: number): string {
    if (!Number.isFinite(bytes) || bytes <= 0) {
      return '0 B';
    }
    if (bytes >= 1024 * 1024 * 1024) {
      return (bytes / (1024 * 1024 * 1024)).toFixed(2) + ' GB';
    }
    if (bytes >= 1024 * 1024) {
      return (bytes / (1024 * 1024)).toFixed(1) + ' MB';
    }
    if (bytes >= 1024) {
      return (bytes / 1024).toFixed(1) + ' KB';
    }
    return Math.round(bytes).toString() + ' B';
  }

  setLiveFullscreen(full: boolean): void {
    this.liveFullscreen = full;
    WindowManager.getInstance().setFullscreenLandscape(full);
  }

  setLiveShrunk(shrunk: boolean): void {
    this.liveShrunk = shrunk;
    if (shrunk) {
      this.homeScroller.scrollEdge(Edge.Top);
    }
  }

  expandLiveToHome(): void {
    this.liveShrunk = false;
    this.openTab(0);
    this.homeScroller.scrollEdge(Edge.Top);
  }

  setWebDimmed(dimmed: boolean): void {
    this.webDimmed = dimmed;
    WindowManager.getInstance().setDimmed(dimmed);
  }

  setHomeTask(task: TaskId): void {
    this.homeTask = task;
    this.saveUiPrefs();
    this.showHomeTaskSheet = false;
  }

  setThemeMode(mode: ThemeMode): void {
    if (mode === ThemeMode.EVERNIGHT && !this.evernightUnlocked) {
      return;
    }
    this.themeMode = mode;
    WindowManager.getInstance().applyThemeColorMode(mode);
    this.saveUiPrefs();
  }

  useThemeShortcut(): void {
    this.shortcutUsed = true;
    this.saveUiPrefs();
    this.openTab(3);
  }

  handleBackPress(): boolean {
    if (this.webDimmed) {
      this.setWebDimmed(false);
      return true;
    }
    if (this.liveFullscreen) {
      this.setLiveFullscreen(false);
      return true;
    }
    if (this.loginOverlayOpen) {
      this.closeWebLogin();
      return true;
    }
    if (this.goBack()) {
      return true;
    }
    if (this.currentTab !== 0) {
      this.openTab(0);
      return true;
    }
    if (this.webRunActive && !this.windingDown) {
      this.confirmStopTask();
      return true;
    }
    return false;
  }

  confirmStopTask(): void {
    this.requestConfirm(
      '要停止正在运行的任务吗？',
      '停止后会退出云游戏，当前步骤将在下一个检查点结束。',
      () => {
        this.stopTask();
      }
    );
  }

  // ------------------------------------------------------------------
  // Evernight easter egg
  // ------------------------------------------------------------------

  handleLogoTap(): void {
    this.handleEasterEggTap(true);
  }

  handleMascotTap(): void {
    this.handleEasterEggTap(false);
  }

  private handleEasterEggTap(isLogo: boolean): void {
    if (this.evernightUnlocked) {
      return;
    }
    const now = Date.now();
    const list = isLogo ? this.logoTapTimes : this.mascotTapTimes;
    const hintUntil = isLogo ? this.logoHintUntil : this.mascotHintUntil;
    const windowMs = isLogo ? 5000 : 10000;
    const threshold = isLogo ? 5 : 10;

    if (hintUntil > 0 && now <= hintUntil) {
      list.push(now);
      if (list.length >= 5) {
        this.evernightUnlocked = true;
        this.themeMode = ThemeMode.EVERNIGHT;
        this.tapHintText = '';
        this.mascotDizzy = false;
        this.logoTapTimes = [];
        this.mascotTapTimes = [];
        this.logoHintUntil = 0;
        this.mascotHintUntil = 0;
        WindowManager.getInstance().applyThemeColorMode(ThemeMode.EVERNIGHT);
        this.saveUiPrefs();
        this.showToast('已解锁「长夜」主题');
      }
      return;
    }

    if (hintUntil > 0 && now > hintUntil) {
      list.length = 0;
      if (isLogo) this.logoHintUntil = 0;
      else this.mascotHintUntil = 0;
    }

    while (list.length > 0 && now - list[0] > windowMs) {
      list.shift();
    }
    list.push(now);
    if (list.length >= threshold) {
      list.length = 0;
      const newUntil = now + 5000;
      if (isLogo) this.logoHintUntil = newUntil;
      else this.mascotHintUntil = newUntil;
      this.mascotDizzy = true;
      this.tapHintText = isLogo ? '别晃啦！本姑娘头好晕( ꩜ ᯅ ꩜;)' : '别戳啦！本姑娘头好晕( ꩜ ᯅ ꩜;)';
      if (this.hintTimer >= 0) {
        clearTimeout(this.hintTimer);
      }
      this.hintTimer = setTimeout(() => {
        this.mascotDizzy = false;
        this.tapHintText = '';
        this.hintTimer = -1;
      }, 5000);
    }
  }

  // ------------------------------------------------------------------
  // Toast & confirmation helpers
  // ------------------------------------------------------------------

  showToast(message: string): void {
    if (this.uiContext !== null) {
      try {
        this.uiContext.getPromptAction().showToast({ message: message, duration: 2500 });
        return;
      } catch (err) {
        // fallback below
      }
    }
    this.toastText = message;
    if (this.toastTimer >= 0) {
      clearTimeout(this.toastTimer);
    }
    this.toastTimer = setTimeout(() => {
      this.toastText = '';
      this.toastTimer = -1;
    }, 3000);
  }

  requestConfirm(title: string, body: string, onConfirm: () => void): void {
    if (this.uiContext !== null) {
      try {
        this.uiContext.getPromptAction().showDialog({
          title: title,
          message: body,
          buttons: [
            { text: '取消', color: this.palette.onSurfaceVariant },
            { text: '确定', color: this.palette.primary }
          ]
        }).then((res) => {
          if (res.index === 1) {
            onConfirm();
          }
        }).catch(() => {
          // cancelled
        });
        return;
      } catch (err) {
        // fallback below
      }
    }
    this.pendingConfirmTitle = title;
    this.pendingConfirmBody = body;
    this.pendingConfirmAction = onConfirm;
    this.showConfirmDialog = true;
  }

  executePendingConfirm(): void {
    const action = this.pendingConfirmAction;
    this.pendingConfirmAction = null;
    this.showConfirmDialog = false;
    if (action !== null) {
      action();
    }
  }

  cancelPendingConfirm(): void {
    this.pendingConfirmAction = null;
    this.showConfirmDialog = false;
  }
}
