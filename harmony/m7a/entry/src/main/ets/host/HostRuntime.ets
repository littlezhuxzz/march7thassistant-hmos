import { webview } from '@kit.ArkWeb';
import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import util from '@ohos.util';
import { HostConfig } from './HostConfig';
import { HostLog } from './HostLog';
import { HostOcr, HostOcrRequest } from './HostOcr';
import { HostServer, HostRequestHandler } from './HostServer';
import { HostHttpRequest, HostHttpResponse, HostHttpUtil, HostJson } from './HostHttp';

export class HostRuntimeError extends Error {
  code: string = 'internal_error';
  status: number = 500;

  constructor(code: string, status: number, message: string) {
    super(message);
    this.code = code;
    this.status = status;
  }
}

class HostViewport {
  w: number = 0;
  h: number = 0;
  dpr: number = 1;
}

class HostDecodedImage {
  format: string = '';
  contentType: string = '';
  data: Uint8Array = new Uint8Array(0);
}

class HostCaptureOutcome {
  ok: boolean = false;
  code: string = '';
  error: string = '';
  format: string = '';
  contentType: string = '';
  data: Uint8Array = new Uint8Array(0);
  width: number = 0;
  height: number = 0;
  sourceWidth: number = 0;
  sourceHeight: number = 0;
  frameSeq: number = 0;
  bridgeVersion: string = '';
  reqId: string = '';
}

class HostPendingCapture {
  reqId: string = '';
  timer: number = -1;
  resolve: (outcome: HostCaptureOutcome) => void;

  constructor(reqId: string, resolve: (outcome: HostCaptureOutcome) => void) {
    this.reqId = reqId;
    this.resolve = resolve;
  }
}

const HOST_LIVE_STATE_JS: string = '(function(){try{' +
  'var hasBridge=!!(window.m7cloud&&typeof window.m7cloud.probe===\'function\');' +
  'var p=null;if(hasBridge){try{p=window.m7cloud.probe();}catch(eProbe){}}' +
  'var vp={w:(window.innerWidth||0),h:(window.innerHeight||0),dpr:(window.devicePixelRatio||1)};' +
  'return JSON.stringify({ok:true,href:String(location.href),title:String(document.title),viewport:vp,' +
  'ua:String(navigator.userAgent),hasBridge:hasBridge,' +
  'bridgeVersion:(window.m7cloud&&window.m7cloud.version)?String(window.m7cloud.version):null,' +
  'entryState:(p&&p.entryState)?String(p.entryState):null,portReady:!!window.__m7aPort,' +
  'hasFrameChannel:!!(window.m7frameChannel&&typeof window.m7frameChannel.postMessage===\'function\'),' +
  'hasHostHelper:!!window.__m7aHost});' +
  '}catch(e){return JSON.stringify({ok:false,code:\'webview_eval_error\',error:String(e&&e.stack||e)});}})()';

const HOST_VERIFY_BRIDGE_JS: string = '(function(){try{return JSON.stringify({ok:true,' +
  'hasBridge:!!(window.m7cloud&&typeof window.m7cloud.probe===\'function\'),' +
  'hasFrameChannel:!!(window.m7frameChannel&&typeof window.m7frameChannel.postMessage===\'function\'),' +
  'hasHostHelper:!!window.__m7aHost,' +
  'version:(window.m7cloud&&window.m7cloud.version)?String(window.m7cloud.version):null,' +
  'href:String(location.href),title:String(document.title),' +
  'viewport:{w:(window.innerWidth||0),h:(window.innerHeight||0),dpr:(window.devicePixelRatio||1)},' +
  'ua:String(navigator.userAgent)});}catch(e){return JSON.stringify({ok:false,error:String(e&&e.stack||e)});}})()';

export interface HostDiagnostics {
  chromeMajor: number;
  bridgeVersion: string;
  bridgeMode: string;
  bridgeReady: boolean;
  portReady: boolean;
  serverRunning: boolean;
  pageUrl: string;
  pageLoading: boolean;
  navError: string;
  viewportW: number;
  viewportH: number;
  viewportDpr: number;
}

export class HostRuntime implements HostRequestHandler {
  private static shared: HostRuntime | null = null;

  private server: HostServer = new HostServer();
  private ocr: HostOcr = new HostOcr();
  private context: common.UIAbilityContext | null = null;
  private controller: webview.WebviewController | null = null;
  private attached: boolean = false;
  private foreground: boolean = true;
  private bgStopTimer: number = -1;
  private initCalled: boolean = false;

  private listenerScript: string = '';
  private bridgeScript: string = '';
  private expectedBridgeVersion: string = '';
  private pageUrl: string = HostConfig.TARGET_URL;
  private pageTitle: string = '';
  private pageLoading: boolean = false;
  private pageLoads: number = 0;
  private renderAlive: boolean = true;
  private renderResponding: boolean = true;
  private bridgeReady: boolean = false;
  private bridgeVersion: string = '';
  private injectionMode: string = 'none';
  private bridgeInjectedByHost: boolean = false;
  private portReady: boolean = false;
  private ports: webview.WebMessagePort[] = [];
  private ua: string = '';
  private chromeMajor: number = 0;
  private viewport: HostViewport = new HostViewport();
  private navError: string = '';
  private verifyGen: number = 0;
  private reqSeq: number = 0;
  private startedAt: number = Date.now();
  private pendingCaptures: Map<string, HostPendingCapture> = new Map<string, HostPendingCapture>();
  private serverRetryTimer: number = -1;
  private serverRetryCount: number = 0;

  constructor() {
    this.server.setHandler(this);
  }

  static getInstance(): HostRuntime {
    if (HostRuntime.shared === null) {
      HostRuntime.shared = new HostRuntime();
    }
    return HostRuntime.shared;
  }

  init(context: common.UIAbilityContext): void {
    if (this.initCalled) {
      return;
    }
    this.initCalled = true;
    this.context = context;
    this.startedAt = Date.now();
    try {
      HostLog.init(context.filesDir);
    } catch (err) {
      // Logging still works in memory.
    }
    this.ocr.init(context.filesDir);
    try {
      const listenerBytes: Uint8Array = context.resourceManager.getRawFileContentSync('host-listener.js');
      this.listenerScript = util.TextDecoder.create('utf-8').decodeToString(listenerBytes);
    } catch (err) {
      HostLog.error('init', 'load host-listener.js failed ' + String(err));
    }
    try {
      const bridgeBytes: Uint8Array = context.resourceManager.getRawFileContentSync('bridge.js');
      this.bridgeScript = util.TextDecoder.create('utf-8').decodeToString(bridgeBytes);
    } catch (err) {
      HostLog.error('init', 'load bridge.js failed ' + String(err));
    }
    try {
      const match: RegExpMatchArray | null = this.bridgeScript.match(/BRIDGE_VERSION\s*=\s*'([^']+)'/);
      if (match !== null && match.length > 1) {
        this.expectedBridgeVersion = match[1];
      }
    } catch (err) {
      // optional
    }
    HostLog.info('init', 'host ' + HostConfig.HOST_VERSION + ' ready; listenerChars=' + this.listenerScript.length +
      ' bridgeChars=' + this.bridgeScript.length + ' expectedBridge=' + this.expectedBridgeVersion);
  }

  getListenerScript(): string {
    return this.listenerScript;
  }

  getBridgeScript(): string {
    return this.bridgeScript;
  }

  attach(controller: webview.WebviewController): void {
    this.controller = controller;
    this.attached = true;
    this.renderAlive = true;
    this.renderResponding = true;
    HostLog.info('web', 'controller attached');
    this.attemptPortInit('attach');
  }

  setUserAgent(ua: string): void {
    this.ua = ua;
    const matched = ua.match(/Chrome\/(\d+)/);
    if (matched !== null) {
      const parsed = Number(matched[1]);
      if (!Number.isNaN(parsed)) {
        this.chromeMajor = parsed;
      }
    }
    HostLog.info('ua', 'custom=' + ua);
  }

  getHostDiagnostics(): HostDiagnostics {
    return {
      chromeMajor: this.chromeMajor,
      bridgeVersion: this.bridgeVersion,
      bridgeMode: this.injectionMode,
      bridgeReady: this.bridgeReady,
      portReady: this.portReady,
      serverRunning: this.server.isRunning(),
      pageUrl: this.pageUrl,
      pageLoading: this.pageLoading,
      navError: this.navError,
      viewportW: this.viewport.w,
      viewportH: this.viewport.h,
      viewportDpr: this.viewport.dpr
    };
  }

  reloadOfficialPage(): void {
    if (!this.attached || this.controller === null) {
      return;
    }
    try {
      this.controller.loadUrl(HostConfig.TARGET_URL);
      this.pageUrl = HostConfig.TARGET_URL;
      this.pageLoading = true;
      HostLog.info('web', 'manual reloadOfficialPage');
    } catch (err) {
      HostLog.warn('web', 'reloadOfficialPage failed: ' + String(err));
    }
  }

  clearLoginData(): void {
    try {
      webview.WebCookieManager.clearAllCookiesSync(false);
    } catch (err) {
      HostLog.warn('web', 'clearAllCookiesSync failed: ' + String(err));
    }
    try {
      webview.WebStorage.deleteAllData(false);
    } catch (err) {
      HostLog.warn('web', 'WebStorage.deleteAllData failed: ' + String(err));
    }
    this.bridgeReady = false;
    this.portReady = false;
    HostLog.info('web', 'login data cleared; reloading official page');
    this.reloadOfficialPage();
  }

  releaseInputsSafe(): void {
    if (!this.attached || this.controller === null || !this.renderAlive) {
      return;
    }
    try {
      this.controller.runJavaScript(
        '(function(){try{if(window.m7cloud&&typeof window.m7cloud.releaseAll===\'function\'){window.m7cloud.releaseAll();}}catch(e){}})()'
      ).catch(() => {
        // best effort
      });
    } catch (err) {
      // best effort
    }
  }

  recheckBridge(): void {
    if (!this.attached || this.controller === null) {
      return;
    }
    this.verifyBridge(0, this.verifyGen);
  }

  ensureStarted(): void {
    if (this.foreground && !this.server.isRunning() && !this.server.isStarting()) {
      this.startServer();
    }
  }

  onAppForeground(): void {
    if (this.bgStopTimer >= 0) {
      clearTimeout(this.bgStopTimer);
      this.bgStopTimer = -1;
    }
    this.foreground = true;
    HostLog.info('app', 'foreground');
    this.startServer();
  }

  onAppBackground(): void {
    this.releaseInputsSafe();
    this.foreground = false;
    if (this.bgStopTimer >= 0) {
      clearTimeout(this.bgStopTimer);
    }
    HostLog.info('app', 'background; scheduling server stop');
    // Defer tearing down :17891 briefly so AppStore's POST /pause to :17892 lands first.
    this.bgStopTimer = setTimeout(() => {
      this.bgStopTimer = -1;
      if (!this.foreground) {
        HostLog.info('app', 'background; stopping server');
        this.stopServer();
        this.resolveAllPending('host_background', 'host went to background');
      }
    }, 180);
  }

  shutdown(): void {
    if (this.bgStopTimer >= 0) {
      clearTimeout(this.bgStopTimer);
      this.bgStopTimer = -1;
    }
    this.foreground = false;
    this.stopServer();
    this.resolveAllPending('host_shutdown', 'host is shutting down');
    this.closePorts();
    this.ocr.shutdown();
  }

  onPageBegin(url: string): void {
    this.pageUrl = url;
    this.pageLoading = true;
    this.pageLoads++;
    this.bridgeReady = false;
    this.bridgeVersion = '';
    this.injectionMode = 'none';
    this.bridgeInjectedByHost = false;
    this.portReady = false;
    this.navError = '';
    this.renderAlive = true;
    this.renderResponding = true;
    this.verifyGen++;
    const gen: number = this.verifyGen;
    HostLog.info('web', 'page begin ' + url);
    if (this.isOfficialUrl(url)) {
      this.attemptPortInit('pagebegin');
      this.schedulePortRetries(gen);
    }
  }

  onPageEnd(url: string): void {
    this.pageUrl = url;
    this.pageLoading = false;
    HostLog.info('web', 'page end ' + url);
    if (!this.isOfficialUrl(url)) {
      return;
    }
    const gen: number = this.verifyGen;
    this.attemptPortInit('pageend');
    this.schedulePortRetries(gen);
    setTimeout(() => {
      if (gen === this.verifyGen) {
        this.verifyBridge(0, gen);
      }
    }, 120);
  }

  onTitle(title: string): void {
    if (title !== this.pageTitle) {
      this.pageTitle = title;
      HostLog.info('web', 'title ' + title);
    }
  }

  onMainFrameError(code: number, info: string): void {
    this.navError = code + ' ' + info;
    this.pageLoading = false;
    this.bridgeReady = false;
    HostLog.error('web', 'main frame error ' + this.navError);
  }

  onRenderExited(reason: string): void {
    this.renderAlive = false;
    this.renderResponding = false;
    this.bridgeReady = false;
    this.portReady = false;
    HostLog.error('web', 'render process exited: ' + reason);
    this.resolveAllPending('webview_render_gone', 'render process exited');
  }

  onRenderNotResponding(): void {
    this.renderResponding = false;
    HostLog.warn('web', 'render process not responding');
  }

  onRenderResponding(): void {
    this.renderResponding = true;
    HostLog.info('web', 'render process responding again');
  }

  getStatusText(): string {
    const bridge: string = this.bridgeReady ? ('bridge ' + this.bridgeVersion) : 'bridge pending';
    const fg: string = this.foreground ? 'fg' : 'bg';
    let title: string = this.pageTitle.length > 0 ? this.pageTitle : this.pageUrl;
    if (title.length > 28) {
      title = title.substring(0, 28);
    }
    return 'M7A host :' + HostConfig.PORT + ' · ' + bridge + ' · ' + title + ' · ' + fg;
  }

  // ------------------------------------------------------------------
  // WebView plumbing
  // ------------------------------------------------------------------

  private isOfficialUrl(url: string): boolean {
    return HostRuntime.isAllowedUrl(url);
  }

  private static isAllowedUrl(url: string): boolean {
    if (url.length === 0) {
      return false;
    }
    if (/\s/.test(url)) {
      return false;
    }
    return url.startsWith(HostConfig.ALLOWED_URL_PREFIX) || url === 'https://sr.mihoyo.com';
  }

  private setupPorts(reason: string): void {
    this.closePorts();
    this.portReady = false;
    if (this.controller === null) {
      return;
    }
    try {
      const ports: webview.WebMessagePort[] = this.controller.createWebMessagePorts();
      if (ports.length < 2) {
        HostLog.warn('port', 'createWebMessagePorts returned ' + ports.length);
        return;
      }
      this.ports = ports;
      ports[1].onMessageEvent((msg: webview.WebMessage) => {
        this.onPortMessage(msg);
      });
      HostLog.info('port', 'ports created (' + reason + ')');
    } catch (err) {
      HostLog.warn('port', 'createWebMessagePorts failed (' + reason + ') ' + String(err));
      this.ports = [];
    }
  }

  private closePorts(): void {
    for (let i = 0; i < this.ports.length; i++) {
      try {
        this.ports[i].close();
      } catch (err) {
        // already closed
      }
    }
    this.ports = [];
  }

  private attemptPortInit(reason: string): void {
    if (!this.attached || this.controller === null || this.portReady) {
      return;
    }
    this.setupPorts(reason);
    this.postPortInit(reason);
  }

  private postPortInit(reason: string): void {
    if (!this.attached || this.controller === null || this.ports.length < 2) {
      return;
    }
    try {
      this.controller.postMessage('__m7a_init_port__', [this.ports[0]], '*');
      HostLog.info('port', 'init message posted (' + reason + ')');
    } catch (err) {
      HostLog.warn('port', 'postMessage failed (' + reason + ') ' + String(err));
    }
  }

  private schedulePortRetries(gen: number): void {
    const delays: number[] = [500, 1500, 3000];
    for (let i = 0; i < delays.length; i++) {
      const delay: number = delays[i];
      setTimeout(() => {
        if (gen === this.verifyGen && !this.portReady) {
          this.attemptPortInit('retry' + delay);
        }
      }, delay);
    }
  }

  private onPortMessage(msg: webview.WebMessage): void {
    if (typeof msg === 'string') {
      if (msg === 'port-ready') {
        this.portReady = true;
        HostLog.info('port', 'port-ready from page');
        return;
      }
      if (msg === 'm7a-pong') {
        return;
      }
      if (msg.length > 0 && msg.charAt(0) === '{') {
        const obj: HostJson | null = HostHttpUtil.parseJsonBody(msg);
        if (obj !== null) {
          const reqId: string | null = HostHttpUtil.stringField(obj, 'reqId');
          if (reqId !== null) {
            if (this.pendingCaptures.has(reqId)) {
              HostLog.info('port', 'frame result ' + reqId + ' ok=' + (HostHttpUtil.boolField(obj, 'ok') === true));
              this.resolvePendingCapture(reqId, this.frameMessageToOutcome(obj, reqId));
            } else {
              HostLog.info('port', 'frame message for unknown reqId ' + reqId);
            }
            return;
          }
        }
      }
      HostLog.info('port', 'page message ' + msg.substring(0, 160));
      return;
    }
    HostLog.info('port', 'binary message bytes=' + (msg as ArrayBuffer).byteLength);
  }

  private static delay(ms: number): Promise<void> {
    return new Promise<void>((resolve: () => void) => {
      setTimeout(() => {
        resolve();
      }, ms);
    });
  }

  private async runJs(script: string, timeoutMs: number): Promise<string> {
    if (!this.attached || this.controller === null) {
      throw new HostRuntimeError('webview_page_not_ready', 503, 'webview_page_not_ready');
    }
    if (!this.renderAlive) {
      throw new HostRuntimeError('webview_render_gone', 410, 'webview_render_gone');
    }
    let promise: Promise<string>;
    try {
      promise = this.controller.runJavaScript(script);
    } catch (err) {
      throw new HostRuntimeError('webview_eval_error', 500, 'runJavaScript failed: ' + String(err));
    }
    const timeout: Promise<string> = new Promise<string>((resolve: (value: string) => void) => {
      setTimeout(() => {
        resolve('__m7a_timeout__');
      }, timeoutMs);
    });
    let result: string;
    try {
      result = await Promise.race<string>([promise, timeout]);
    } catch (err) {
      if (err instanceof HostRuntimeError) {
        throw err;
      }
      const error: BusinessError = err as BusinessError;
      throw new HostRuntimeError('webview_eval_error', 500,
        'runJavaScript rejected: ' + (error.message !== undefined ? error.message : String(err)));
    }
    if (result === '__m7a_timeout__') {
      throw new HostRuntimeError('webview_timeout', 504, 'runJavaScript timed out after ' + timeoutMs + ' ms');
    }
    return result;
  }

  private static tryParse(text: string): Object | null {
    try {
      const parsed: Object | null = JSON.parse(text) as Object | null;
      return parsed;
    } catch (err) {
      return null;
    }
  }

  /**
   * ArkWeb runJavaScript returns a JSON encoding of the JS completion value
   * (strings come back quoted/escaped). Our wrappers always return a JSON
   * string, so this unwraps up to two JSON layers.
   */
  private static parseJsResult(raw: string): HostJson {
    let text: string = raw;
    const first: Object | null = HostRuntime.tryParse(raw);
    if (first !== null) {
      if (typeof first === 'string') {
        text = first as string;
      } else if (typeof first === 'object') {
        if (Array.isArray(first)) {
          return HostRuntime.errorJson('webview_eval_error', 'unexpected_array_result');
        }
        return first as HostJson;
      } else {
        return { 'ok': true, 'value': first };
      }
    }
    const second: Object | null = HostRuntime.tryParse(text);
    if (second !== null && typeof second === 'object' && !Array.isArray(second)) {
      return second as HostJson;
    }
    return HostRuntime.errorJson('webview_eval_error', 'unparseable_js_result: ' + raw.substring(0, 160));
  }

  private static errorJson(code: string, message: string): HostJson {
    return {
      'ok': false,
      'code': code,
      'error': message,
      'message': message
    };
  }

  private static errorOutcome(code: string, message: string): HostCaptureOutcome {
    const outcome: HostCaptureOutcome = new HostCaptureOutcome();
    outcome.ok = false;
    outcome.code = code;
    outcome.error = message;
    return outcome;
  }

  private applyLiveState(obj: HostJson): void {
    const href: string | null = HostHttpUtil.stringField(obj, 'href');
    if (href !== null && href.length > 0) {
      this.pageUrl = href;
    }
    const title: string | null = HostHttpUtil.stringField(obj, 'title');
    if (title !== null) {
      this.pageTitle = title;
    }
    const ua: string | null = HostHttpUtil.stringField(obj, 'ua');
    if (ua !== null && ua.length > 0) {
      this.ua = ua;
    }
    const vp: HostJson | null = HostHttpUtil.objectField(obj, 'viewport');
    if (vp !== null) {
      const w: number | null = HostHttpUtil.numberField(vp, 'w');
      const h: number | null = HostHttpUtil.numberField(vp, 'h');
      const dpr: number | null = HostHttpUtil.numberField(vp, 'dpr');
      if (w !== null) {
        this.viewport.w = w;
      }
      if (h !== null) {
        this.viewport.h = h;
      }
      if (dpr !== null && dpr > 0) {
        this.viewport.dpr = dpr;
      }
    }
  }

  private applyProbeViewport(probe: HostJson): void {
    const vp: HostJson | null = HostHttpUtil.objectField(probe, 'viewport');
    if (vp === null) {
      return;
    }
    const w: number | null = HostHttpUtil.numberField(vp, 'width');
    const h: number | null = HostHttpUtil.numberField(vp, 'height');
    const dpr: number | null = HostHttpUtil.numberField(vp, 'dpr');
    if (w !== null) {
      this.viewport.w = w;
    }
    if (h !== null) {
      this.viewport.h = h;
    }
    if (dpr !== null && dpr > 0) {
      this.viewport.dpr = dpr;
    }
  }

  // ------------------------------------------------------------------
  // Bridge lifecycle (document-start injection + page-end fallback)
  // ------------------------------------------------------------------

  private async verifyBridge(attempt: number, gen: number): Promise<void> {
    if (!this.attached || this.controller === null || gen !== this.verifyGen) {
      return;
    }
    let obj: HostJson;
    try {
      const raw: string = await this.runJs(HOST_VERIFY_BRIDGE_JS, 4000);
      if (gen !== this.verifyGen) {
        return;
      }
      obj = HostRuntime.parseJsResult(raw);
    } catch (err) {
      if (gen !== this.verifyGen) {
        return;
      }
      HostLog.warn('bridge', 'verify attempt ' + attempt + ' failed: ' + String(err));
      this.scheduleVerify(attempt + 1, gen);
      return;
    }
    if (HostHttpUtil.boolField(obj, 'ok') !== true) {
      this.scheduleVerify(attempt + 1, gen);
      return;
    }
    this.applyLiveState(obj);
    const hasBridge: boolean = HostHttpUtil.boolField(obj, 'hasBridge') === true;
    const hasFrameChannel: boolean = HostHttpUtil.boolField(obj, 'hasFrameChannel') === true;
    const hasHostHelper: boolean = HostHttpUtil.boolField(obj, 'hasHostHelper') === true;
    const version: string | null = HostHttpUtil.stringField(obj, 'version');
    if (hasBridge && hasFrameChannel) {
      this.bridgeReady = true;
      if (version !== null && version.length > 0) {
        this.bridgeVersion = version;
      }
      if (this.injectionMode === 'none') {
        this.injectionMode = this.bridgeInjectedByHost ? 'page-end' : 'document-start';
      }
      if (!this.portReady) {
        this.attemptPortInit('verify');
      }
      HostLog.info('bridge', 'ready version=' + this.bridgeVersion + ' mode=' + this.injectionMode +
        ' portReady=' + this.portReady + ' attempt=' + attempt);
      return;
    }
    if (attempt >= 6) {
      this.bridgeReady = false;
      HostLog.error('bridge', 'bridge unavailable after ' + attempt + ' attempts');
      return;
    }
    // Page-end fallback: inject whatever is missing (both scripts are idempotent).
    try {
      if (!hasHostHelper || !hasFrameChannel) {
        HostLog.info('bridge', 'injecting host-listener fallback (attempt ' + attempt + ')');
        await this.runJs(this.listenerScript, 5000);
      }
      if (!hasBridge) {
        HostLog.info('bridge', 'injecting bridge.js fallback (attempt ' + attempt + ')');
        await this.runJs(this.bridgeScript, 8000);
        this.bridgeInjectedByHost = true;
        this.injectionMode = 'page-end';
      }
    } catch (err) {
      HostLog.warn('bridge', 'fallback injection failed: ' + String(err));
    }
    if (gen === this.verifyGen) {
      this.scheduleVerify(attempt + 1, gen);
    }
  }

  private scheduleVerify(attempt: number, gen: number): void {
    if (attempt > 6 || gen !== this.verifyGen) {
      return;
    }
    const delays: number[] = [300, 500, 800, 1200, 1800, 2500];
    let delay: number = 800;
    if (attempt < delays.length) {
      delay = delays[attempt];
    }
    setTimeout(() => {
      if (gen === this.verifyGen) {
        this.verifyBridge(attempt, gen);
      }
    }, delay);
  }

  // ------------------------------------------------------------------
  // Capture
  // ------------------------------------------------------------------

  private static decodeDataUrl(dataUrl: string): HostDecodedImage | null {
    if (dataUrl.indexOf('data:image/') !== 0) {
      return null;
    }
    const comma: number = dataUrl.indexOf(',');
    if (comma < 0) {
      return null;
    }
    const meta: string = dataUrl.substring(0, comma).toLowerCase();
    if (meta.indexOf(';base64') < 0) {
      return null;
    }
    const image: HostDecodedImage = new HostDecodedImage();
    if (meta.indexOf('image/png') >= 0) {
      image.format = 'png';
      image.contentType = 'image/png';
    } else if (meta.indexOf('image/jpeg') >= 0 || meta.indexOf('image/jpg') >= 0) {
      image.format = 'jpeg';
      image.contentType = 'image/jpeg';
    } else {
      return null;
    }
    try {
      const helper: util.Base64Helper = new util.Base64Helper();
      image.data = helper.decodeSync(dataUrl.substring(comma + 1));
    } catch (err) {
      return null;
    }
    if (image.data.length === 0) {
      return null;
    }
    return image;
  }

  private frameMessageToOutcome(obj: HostJson, reqId: string): HostCaptureOutcome {
    const outcome: HostCaptureOutcome = new HostCaptureOutcome();
    outcome.reqId = reqId;
    outcome.bridgeVersion = HostHttpUtil.stringField(obj, 'bridgeVersion') ?? '';
    if (HostHttpUtil.boolField(obj, 'ok') !== true) {
      outcome.ok = false;
      outcome.code = HostHttpUtil.stringField(obj, 'errorCode') ??
        HostHttpUtil.stringField(obj, 'code') ?? 'capture_failed';
      outcome.error = HostHttpUtil.stringField(obj, 'error') ??
        HostHttpUtil.stringField(obj, 'message') ?? 'capture_failed';
      return outcome;
    }
    const dataUrl: string = HostHttpUtil.stringField(obj, 'dataUrl') ?? '';
    const image: HostDecodedImage | null = HostRuntime.decodeDataUrl(dataUrl);
    if (image === null) {
      outcome.ok = false;
      outcome.code = 'invalid_data_url';
      outcome.error = 'captureFrame returned an invalid or empty dataURL';
      return outcome;
    }
    outcome.ok = true;
    outcome.format = image.format;
    outcome.contentType = image.contentType;
    outcome.data = image.data;
    outcome.width = HostHttpUtil.numberField(obj, 'width') ?? 0;
    outcome.height = HostHttpUtil.numberField(obj, 'height') ?? 0;
    outcome.sourceWidth = HostHttpUtil.numberField(obj, 'sourceWidth') ?? 0;
    outcome.sourceHeight = HostHttpUtil.numberField(obj, 'sourceHeight') ?? 0;
    outcome.frameSeq = HostHttpUtil.numberField(obj, 'frameSeq') ?? 0;
    return outcome;
  }

  private resolvePendingCapture(reqId: string, outcome: HostCaptureOutcome): void {
    const pending: HostPendingCapture | undefined = this.pendingCaptures.get(reqId);
    if (pending === undefined) {
      return;
    }
    this.pendingCaptures.delete(reqId);
    if (pending.timer >= 0) {
      clearTimeout(pending.timer);
    }
    pending.resolve(outcome);
  }

  private resolveAllPending(code: string, message: string): number {
    const ids: string[] = [];
    this.pendingCaptures.forEach((value: HostPendingCapture, key: string) => {
      ids.push(key);
    });
    for (let i = 0; i < ids.length; i++) {
      this.resolvePendingCapture(ids[i], HostRuntime.errorOutcome(code, message));
    }
    return ids.length;
  }

  private pollFrame(reqId: string, deadline: number): void {
    if (!this.pendingCaptures.has(reqId)) {
      return;
    }
    if (Date.now() > deadline) {
      return;
    }
    const script: string = '(function(){try{var H=window.__m7aHost;if(!H||!H.frames)return JSON.stringify({pending:true});' +
      'var m=H.takeFrame(' + HostHttpUtil.jsonQuote(reqId) + ');' +
      'if(m===null)return JSON.stringify({pending:true});return m;}' +
      'catch(e){return JSON.stringify({ok:false,code:\'webview_eval_error\',error:String(e&&e.stack||e)});}})()';
    this.runJs(script, 2500).then((raw: string) => {
      if (!this.pendingCaptures.has(reqId)) {
        return;
      }
      const obj: HostJson = HostRuntime.parseJsResult(raw);
      if (HostHttpUtil.boolField(obj, 'pending') === true) {
        setTimeout(() => {
          this.pollFrame(reqId, deadline);
        }, 250);
        return;
      }
      HostLog.info('poll', 'frame result ' + reqId + ' ok=' + (HostHttpUtil.boolField(obj, 'ok') === true));
      this.resolvePendingCapture(reqId, this.frameMessageToOutcome(obj, reqId));
    }).catch((err: Object) => {
      if (!this.pendingCaptures.has(reqId)) {
        return;
      }
      setTimeout(() => {
        this.pollFrame(reqId, deadline);
      }, 400);
    });
  }

  private async capture(format: string, quality: number, crop: number[], timeoutMs: number): Promise<HostCaptureOutcome> {
    if (this.pendingCaptures.size >= HostConfig.MAX_CAPTURE_PENDING) {
      return HostRuntime.errorOutcome('capture_busy', 'too many pending captures');
    }
    this.reqSeq++;
    const reqId: string = 'f_' + this.reqSeq + '_' + Date.now();
    const cropJson: string = '[' + crop[0] + ',' + crop[1] + ',' + crop[2] + ',' + crop[3] + ']';
    const script: string = '(function(){try{' +
      'if(!window.m7cloud||typeof window.m7cloud.captureFrame!==\'function\'){' +
      'return JSON.stringify({ok:false,code:\'bridge_unavailable\',error:\'window.m7cloud.captureFrame unavailable\'});}' +
      'var r=window.m7cloud.captureFrame(' + HostHttpUtil.jsonQuote(reqId) + ',' +
      HostHttpUtil.jsonQuote(format) + ',' + String(quality) + ',' + cropJson + ',false);' +
      'return JSON.stringify(r===undefined?{ok:false,code:\'capture_failed\',error:\'captureFrame returned undefined\'}:r);' +
      '}catch(e){return JSON.stringify({ok:false,code:\'webview_eval_error\',error:String(e&&e.stack||e)});}})()';
    const outcomePromise: Promise<HostCaptureOutcome> = new Promise<HostCaptureOutcome>(
      (resolve: (value: HostCaptureOutcome) => void) => {
        const pending: HostPendingCapture = new HostPendingCapture(reqId, resolve);
        pending.timer = setTimeout(() => {
          this.resolvePendingCapture(reqId,
            HostRuntime.errorOutcome('capture_timeout', 'capture timed out after ' + timeoutMs + ' ms'));
        }, timeoutMs);
        this.pendingCaptures.set(reqId, pending);
      });
    setTimeout(() => {
      this.pollFrame(reqId, Date.now() + timeoutMs);
    }, 800);
    let immediate: HostJson;
    try {
      const raw: string = await this.runJs(script, 6000);
      immediate = HostRuntime.parseJsResult(raw);
    } catch (err) {
      let code: string = 'webview_eval_error';
      let message: string = String(err);
      if (err instanceof HostRuntimeError) {
        code = err.code;
        message = err.message;
      }
      this.resolvePendingCapture(reqId, HostRuntime.errorOutcome(code, message));
      return HostRuntime.errorOutcome(code, message);
    }
    if (HostHttpUtil.boolField(immediate, 'ok') !== true) {
      const errorOutcome: HostCaptureOutcome = new HostCaptureOutcome();
      errorOutcome.ok = false;
      errorOutcome.reqId = reqId;
      errorOutcome.code = HostHttpUtil.stringField(immediate, 'code') ??
        HostHttpUtil.stringField(immediate, 'errorCode') ?? 'capture_failed';
      errorOutcome.error = HostHttpUtil.stringField(immediate, 'error') ??
        HostHttpUtil.stringField(immediate, 'message') ?? 'capture_failed';
      this.resolvePendingCapture(reqId, errorOutcome);
      return errorOutcome;
    }
    const outcome: HostCaptureOutcome = await outcomePromise;
    if (outcome.ok) {
      HostLog.info('capture', 'reqId=' + reqId + ' format=' + outcome.format + ' bytes=' + outcome.data.length +
        ' crop=' + outcome.width + 'x' + outcome.height + ' source=' + outcome.sourceWidth + 'x' + outcome.sourceHeight +
        ' seq=' + outcome.frameSeq + ' bridge=' + outcome.bridgeVersion);
    } else {
      HostLog.warn('capture', 'reqId=' + reqId + ' failed code=' + outcome.code + ' error=' + outcome.error);
    }
    return outcome;
  }

  private static captureErrorStatus(code: string): number {
    if (code === 'webview_no_frame') {
      return 409;
    }
    if (code === 'capture_timeout' || code === 'webview_timeout') {
      return 504;
    }
    if (code === 'bridge_unavailable' || code === 'webview_page_not_ready' ||
      code === 'handler_unavailable' || code === 'capture_busy' ||
      code === 'host_background' || code === 'host_reset' || code === 'host_shutdown') {
      return 503;
    }
    if (code === 'webview_render_gone') {
      return 410;
    }
    if (code === 'invalid_format' || code === 'invalid_crop' || code === 'invalid_quality') {
      return 400;
    }
    return 502;
  }

  // ------------------------------------------------------------------
  // Eval / bridge invocation
  // ------------------------------------------------------------------

  private static buildSyncEvalScript(script: string, reqId: string): string {
    const idJson: string = HostHttpUtil.jsonQuote(reqId);
    const scriptJson: string = HostHttpUtil.jsonQuote(script);
    return '(function(){var __id=' + idJson + ';var __s=window.__m7aResults;if(!__s){__s=window.__m7aResults={};}' +
      'function __out(v){try{var s=JSON.stringify(v);return s===undefined?\'null\':s;}' +
      'catch(e){return JSON.stringify({ok:true,value:String(v)});}}' +
      'try{var __v=(0,eval)(' + scriptJson + ');' +
      'if(__v&&typeof __v.then===\'function\'){__s[__id]={pending:true};' +
      '__v.then(function(v){__s[__id]={ok:true,value:(v===undefined?null:v)};},' +
      'function(e){__s[__id]={ok:false,error:String(e&&e.stack||e)};});' +
      'return JSON.stringify({ok:true,pending:true,reqId:__id});}' +
      'return __out({ok:true,value:(__v===undefined?null:__v)});' +
      '}catch(e){return JSON.stringify({ok:false,code:(e&&e.name===\'EvalError\')?\'eval_blocked\':\'webview_eval_error\',' +
      'error:String(e&&e.stack||e)});}})()';
  }

  private static buildExprEvalScript(script: string, reqId: string): string {
    const idJson: string = HostHttpUtil.jsonQuote(reqId);
    return '(function(){var __id=' + idJson + ';var __s=window.__m7aResults;if(!__s){__s=window.__m7aResults={};}' +
      'function __out(v){try{var s=JSON.stringify(v);return s===undefined?\'null\':s;}' +
      'catch(e){return JSON.stringify({ok:true,value:String(v)});}}' +
      'try{var __v=(\n' + script + '\n);' +
      'if(__v&&typeof __v.then===\'function\'){__s[__id]={pending:true};' +
      '__v.then(function(v){__s[__id]={ok:true,value:(v===undefined?null:v)};},' +
      'function(e){__s[__id]={ok:false,error:String(e&&e.stack||e)};});' +
      'return JSON.stringify({ok:true,pending:true,reqId:__id});}' +
      'return __out({ok:true,value:(__v===undefined?null:__v)});' +
      '}catch(e){return JSON.stringify({ok:false,code:\'webview_eval_error\',error:String(e&&e.stack||e)});}})()';
  }

  private static buildAsyncEvalScript(script: string, reqId: string): string {
    const idJson: string = HostHttpUtil.jsonQuote(reqId);
    return '(function(){var __id=' + idJson + ';var __s=window.__m7aResults;if(!__s){__s=window.__m7aResults={};}' +
      '__s[__id]={pending:true};' +
      '(async function(){try{var __r=await (async function(){\n' + script + '\n})();' +
      '__s[__id]={ok:true,value:(__r===undefined?null:__r)};}' +
      'catch(e){__s[__id]={ok:false,error:String(e&&e.stack||e),code:\'webview_eval_error\'};}})();' +
      'return JSON.stringify({ok:true,pending:true,reqId:__id});})()';
  }

  private async pollEvalResult(reqId: string, timeoutMs: number): Promise<HostJson> {
    const deadline: number = Date.now() + timeoutMs;
    const idJson: string = HostHttpUtil.jsonQuote(reqId);
    const script: string = '(function(){try{var s=window.__m7aResults;if(!s)return JSON.stringify({pending:true});' +
      'var r=s[' + idJson + '];if(!r||r.pending)return JSON.stringify({pending:true});delete s[' + idJson + '];' +
      'try{return JSON.stringify(r);}catch(e){return JSON.stringify({ok:true,value:String(r)});}}' +
      'catch(e){return JSON.stringify({ok:false,code:\'webview_eval_error\',error:String(e&&e.stack||e)});}})()';
    while (Date.now() < deadline) {
      await HostRuntime.delay(HostConfig.EVAL_POLL_MS);
      const remaining: number = deadline - Date.now();
      if (remaining <= 0) {
        break;
      }
      let raw: string;
      try {
        raw = await this.runJs(script, Math.max(500, Math.min(remaining, 3000)));
      } catch (err) {
        if (err instanceof HostRuntimeError &&
          (err.code === 'webview_page_not_ready' || err.code === 'webview_render_gone')) {
          throw err;
        }
        await HostRuntime.delay(100);
        continue;
      }
      const obj: HostJson = HostRuntime.parseJsResult(raw);
      if (HostHttpUtil.boolField(obj, 'pending') === true) {
        continue;
      }
      return obj;
    }
    try {
      await this.runJs('(function(){try{if(window.__m7aResults){delete window.__m7aResults[' + idJson + '];}}' +
        'catch(e){}return JSON.stringify({ok:true});})()', 1000);
    } catch (err) {
      // best effort cleanup
    }
    return HostRuntime.errorJson('webview_timeout', 'eval timed out after ' + timeoutMs + ' ms');
  }

  private async evalScript(script: string, asyncMode: boolean, timeoutMs: number): Promise<HostJson> {
    this.reqSeq++;
    const reqId: string = 'e_' + this.reqSeq + '_' + Date.now();
    const wrapper: string = asyncMode ?
      HostRuntime.buildAsyncEvalScript(script, reqId) : HostRuntime.buildSyncEvalScript(script, reqId);
    let result: HostJson;
    try {
      const raw: string = await this.runJs(wrapper, Math.min(timeoutMs, 8000));
      result = HostRuntime.parseJsResult(raw);
    } catch (err) {
      if (err instanceof HostRuntimeError) {
        if (err.code === 'webview_page_not_ready' || err.code === 'webview_render_gone') {
          throw err;
        }
        if (err.code === 'webview_timeout') {
          return HostRuntime.errorJson('webview_timeout', err.message);
        }
        return HostRuntime.errorJson('webview_eval_error', err.message);
      }
      return HostRuntime.errorJson('webview_eval_error', String(err));
    }
    if (!asyncMode && HostHttpUtil.boolField(result, 'ok') !== true &&
      HostHttpUtil.stringField(result, 'code') === 'eval_blocked') {
      const exprId: string = reqId + '_x';
      const exprWrapper: string = HostRuntime.buildExprEvalScript(script, exprId);
      try {
        const raw2: string = await this.runJs(exprWrapper, Math.min(timeoutMs, 8000));
        const result2: HostJson = HostRuntime.parseJsResult(raw2);
        if (HostHttpUtil.boolField(result2, 'ok') === true && HostHttpUtil.boolField(result2, 'pending') === true) {
          return await this.pollEvalResult(exprId, timeoutMs);
        }
        return result2;
      } catch (err) {
        if (err instanceof HostRuntimeError &&
          (err.code === 'webview_page_not_ready' || err.code === 'webview_render_gone')) {
          throw err;
        }
        return HostRuntime.errorJson('webview_eval_error', String(err));
      }
    }
    if (HostHttpUtil.boolField(result, 'ok') === true && HostHttpUtil.boolField(result, 'pending') === true) {
      const pendingId: string = HostHttpUtil.stringField(result, 'reqId') ?? reqId;
      return await this.pollEvalResult(pendingId, timeoutMs);
    }
    return result;
  }

  private async invokeBridge(methodName: string, args: Array<Object | null>): Promise<HostJson> {
    let argsJson: string | undefined;
    try {
      argsJson = JSON.stringify(args);
    } catch (err) {
      return HostRuntime.errorJson('invalid_arguments', 'args are not JSON-serializable');
    }
    if (argsJson === undefined) {
      argsJson = '[]';
    }
    const script: string = '(function(){try{' +
      'if(!window.m7cloud){return JSON.stringify({ok:false,code:\'bridge_unavailable\',error:\'window.m7cloud unavailable\'});}' +
      'var m=' + HostHttpUtil.jsonQuote(methodName) + ';' +
      'if(typeof window.m7cloud[m]!==\'function\'){' +
      'return JSON.stringify({ok:false,code:\'bridge_method_missing\',error:\'window.m7cloud.\'+m+\' is not a function\'});}' +
      'var a=' + argsJson + ';var r=window.m7cloud[m].apply(window.m7cloud,a);' +
      'return JSON.stringify({ok:true,value:(r===undefined?null:r)});' +
      '}catch(e){return JSON.stringify({ok:false,code:\'webview_eval_error\',error:String(e&&e.stack||e)});}})()';
    let raw: string;
    try {
      raw = await this.runJs(script, 6000);
    } catch (err) {
      if (err instanceof HostRuntimeError) {
        if (err.code === 'webview_page_not_ready' || err.code === 'webview_render_gone') {
          throw err;
        }
        return HostRuntime.errorJson(err.code, err.message);
      }
      return HostRuntime.errorJson('webview_eval_error', String(err));
    }
    const obj: HostJson = HostRuntime.parseJsResult(raw);
    if (HostHttpUtil.boolField(obj, 'ok') !== true) {
      return HostRuntime.errorJson(HostHttpUtil.stringField(obj, 'code') ?? 'webview_eval_error',
        HostHttpUtil.stringField(obj, 'error') ?? 'bridge call failed');
    }
    if (methodName === 'mouse' && args.length >= 3) {
      const act: string = String(args[0] ?? '');
      if (act === 'click' || act === 'down' || act === 'drag') {
        const valObj: HostJson | null = HostHttpUtil.objectField(obj, 'value');
        const geom: HostJson | null = valObj !== null ? HostHttpUtil.objectField(valObj, 'geom') : null;
        if (geom !== null) {
          HostLog.info('mouse', act + ' (' + String(args[1]) + ',' + String(args[2]) + ') -> (' +
            String(geom['cx']) + ',' + String(geom['cy']) + ') rect=' +
            String(geom['rx']) + ',' + String(geom['ry']) + ' ' + String(geom['rw']) + 'x' + String(geom['rh']) +
            ' layer=' + String(geom['lw']) + 'x' + String(geom['lh']) +
            ' vp=' + String(geom['vw']) + 'x' + String(geom['vh']));
        }
      }
    }
    return obj;
  }

  private async probe(): Promise<HostJson> {
    const script: string = '(function(){try{' +
      'if(!window.m7cloud||typeof window.m7cloud.probe!==\'function\'){' +
      'return JSON.stringify({ok:false,code:\'bridge_unavailable\',error:\'window.m7cloud.probe unavailable\'});}' +
      'var p=window.m7cloud.probe();var out={ok:true,probe:(p===undefined?null:p)};' +
      'if(p&&typeof p===\'object\'){' +
      'if(p.entryState!==undefined&&p.entryState!==null){out.entryState=String(p.entryState);}' +
      'if(p.bridgeVersion!==undefined&&p.bridgeVersion!==null){out.bridgeVersion=String(p.bridgeVersion);}}' +
      'try{return JSON.stringify(out);}catch(e2){return JSON.stringify({ok:false,code:\'serialize_error\',error:String(e2&&e2.stack||e2)});}' +
      '}catch(e){return JSON.stringify({ok:false,code:\'webview_eval_error\',error:String(e&&e.stack||e)});}})()';
    let raw: string;
    try {
      raw = await this.runJs(script, 6000);
    } catch (err) {
      if (err instanceof HostRuntimeError) {
        if (err.code === 'webview_page_not_ready' || err.code === 'webview_render_gone') {
          throw err;
        }
        return HostRuntime.errorJson(err.code, err.message);
      }
      return HostRuntime.errorJson('webview_eval_error', String(err));
    }
    const obj: HostJson = HostRuntime.parseJsResult(raw);
    if (HostHttpUtil.boolField(obj, 'ok') !== true) {
      return HostRuntime.errorJson(HostHttpUtil.stringField(obj, 'code') ?? 'webview_eval_error',
        HostHttpUtil.stringField(obj, 'error') ?? 'probe failed');
    }
    const probeObj: HostJson | null = HostHttpUtil.objectField(obj, 'probe');
    const entry: string = HostHttpUtil.stringField(obj, 'entryState') ?? '';
    const version: string = HostHttpUtil.stringField(obj, 'bridgeVersion') ?? '';
    this.bridgeReady = true;
    if (version.length > 0) {
      this.bridgeVersion = version;
    }
    if (this.injectionMode === 'none') {
      this.injectionMode = this.bridgeInjectedByHost ? 'page-end' : 'document-start';
    }
    if (probeObj !== null) {
      this.applyProbeViewport(probeObj);
    }
    return {
      'ok': true,
      'probe': probeObj,
      'entryState': entry,
      'bridgeVersion': version.length > 0 ? version : this.bridgeVersion
    };
  }

  private async getStatus(): Promise<HostJson> {
    let live: HostJson | null = null;
    if (this.attached && this.renderAlive) {
      try {
        const raw: string = await this.runJs(HOST_LIVE_STATE_JS, 2500);
        const obj: HostJson = HostRuntime.parseJsResult(raw);
        if (HostHttpUtil.boolField(obj, 'ok') === true) {
          live = obj;
          this.applyLiveState(obj);
          const hasBridge: boolean = HostHttpUtil.boolField(obj, 'hasBridge') === true;
          this.bridgeReady = hasBridge;
          if (hasBridge) {
            const version: string | null = HostHttpUtil.stringField(obj, 'bridgeVersion');
            if (version !== null && version.length > 0) {
              this.bridgeVersion = version;
            }
            if (this.injectionMode === 'none') {
              this.injectionMode = this.bridgeInjectedByHost ? 'page-end' : 'document-start';
            }
            this.portReady = HostHttpUtil.boolField(obj, 'portReady') === true;
          }
        }
      } catch (err) {
        // fall back to cached state
      }
    }
    const viewportJson: HostJson = {
      'w': this.viewport.w,
      'h': this.viewport.h,
      'dpr': this.viewport.dpr
    };
    let entryState: string = '';
    if (live !== null) {
      entryState = HostHttpUtil.stringField(live, 'entryState') ?? '';
    }
    const result: HostJson = {
      'ok': true,
      'hostVersion': HostConfig.HOST_VERSION,
      'port': HostConfig.PORT,
      'attached': this.attached,
      'visible': this.attached && this.foreground,
      'foreground': this.foreground,
      'renderAlive': this.renderAlive,
      'renderResponding': this.renderResponding,
      'paused': false,
      'networkType': 'unknown',
      'viewportMode': 'game_1080',
      'url': this.pageUrl,
      'title': this.pageTitle,
      'isLoading': this.pageLoading,
      'bridgeReady': this.bridgeReady,
      'bridgeVersion': this.bridgeVersion,
      'bridgeMode': this.injectionMode,
      'expectedBridgeVersion': this.expectedBridgeVersion,
      'portReady': this.portReady,
      'viewport': viewportJson,
      'ua': this.ua,
      'entryState': entryState,
      'pageLoads': this.pageLoads,
      'navError': this.navError,
      'lastNavError': this.navError,
      'serverRunning': this.server.isRunning(),
      'serverStarting': this.server.isStarting(),
      'serverError': this.server.getLastError(),
      'requestCount': this.server.getRequestCount(),
      'connections': this.server.getConnectionCount(),
      'serverStartedAt': this.server.getStartedAt(),
      'startedAt': this.startedAt,
      'uptimeMs': Date.now() - this.startedAt
    };
    return result;
  }

  // ------------------------------------------------------------------
  // HTTP handler
  // ------------------------------------------------------------------

  private static methodNotAllowed(allow: string, close: boolean): HostHttpResponse {
    const response: HostHttpResponse = HostHttpUtil.errorResponse(405, 'method_not_allowed', 'method_not_allowed', close);
    response.headers.set('Allow', allow);
    return response;
  }

  private pingJson(): HostJson {
    return {
      'ok': true,
      'pong': true,
      'ts': Date.now(),
      'uptimeMs': Date.now() - this.startedAt,
      'port': HostConfig.PORT,
      'hostVersion': HostConfig.HOST_VERSION,
      'serverRunning': this.server.isRunning()
    };
  }

  private async reloadPage(): Promise<HostJson> {
    if (!this.attached || this.controller === null) {
      throw new HostRuntimeError('webview_page_not_ready', 503, 'webview_page_not_ready');
    }
    try {
      this.controller.refresh();
    } catch (err) {
      try {
        this.controller.loadUrl(HostConfig.TARGET_URL);
      } catch (err2) {
        throw new HostRuntimeError('webview_reload_failed', 500, 'reload failed: ' + String(err2));
      }
    }
    this.pageLoading = true;
    return { 'ok': true };
  }

  async handle(request: HostHttpRequest, body: HostJson, rawBody: Uint8Array, keepAlive: boolean): Promise<HostHttpResponse> {
    const path: string = request.path;
    const method: string = request.method;
    const close: boolean = !keepAlive;
    try {
      if (path === '/ping') {
        if (method !== 'GET') {
          return HostRuntime.methodNotAllowed('GET', close);
        }
        return HostHttpUtil.jsonResponse(200, this.pingJson(), close);
      }
      if (path === '/status') {
        if (method !== 'GET') {
          return HostRuntime.methodNotAllowed('GET', close);
        }
        return HostHttpUtil.jsonResponse(200, await this.getStatus(), close);
      }
      if (path === '/logs') {
        if (method !== 'GET') {
          return HostRuntime.methodNotAllowed('GET', close);
        }
        let tail: number = 200;
        const tailRaw: string | null = HostHttpUtil.queryParam(request.query, 'tail');
        if (tailRaw !== null) {
          const parsed: number = Number(tailRaw);
          if (Number.isFinite(parsed) && parsed > 0) {
            tail = parsed;
          }
        }
        return HostHttpUtil.textResponse(200, HostLog.recent(tail), close);
      }
      if (path === '/probe') {
        if (method !== 'POST') {
          return HostRuntime.methodNotAllowed('POST', close);
        }
        return HostHttpUtil.jsonResponse(200, await this.probe(), close);
      }
      if (path === '/eval') {
        if (method !== 'POST') {
          return HostRuntime.methodNotAllowed('POST', close);
        }
        const script: string | null = HostHttpUtil.stringField(body, 'script');
        if (script === null) {
          return HostHttpUtil.errorResponse(400, 'missing_script', 'missing_script', close);
        }
        const asyncMode: boolean = HostHttpUtil.boolField(body, 'async') === true;
        let timeoutMs: number = HostConfig.EVAL_TIMEOUT_MS;
        const timeout: number | null = HostHttpUtil.numberField(body, 'timeoutMs');
        if (timeout !== null) {
          timeoutMs = Math.min(60000, Math.max(200, timeout));
        }
        const result: HostJson = await this.evalScript(script, asyncMode, timeoutMs);
        return HostHttpUtil.jsonResponse(200, result, close);
      }
      if (path === '/capture') {
        if (method !== 'POST') {
          return HostRuntime.methodNotAllowed('POST', close);
        }
        let format: string = (HostHttpUtil.stringField(body, 'format') ?? 'jpeg').trim().toLowerCase();
        if (format === 'jpg') {
          format = 'jpeg';
        }
        if (format !== 'jpeg' && format !== 'png') {
          return HostHttpUtil.errorResponse(400, 'invalid_format', 'format must be jpeg or png', close);
        }
        let quality: number = 0.92;
        const qualityRaw: number | null = HostHttpUtil.numberField(body, 'quality');
        if (qualityRaw !== null) {
          let q: number = qualityRaw;
          if (q > 1) {
            q = q / 100;
          }
          if (q < 0.1) {
            q = 0.1;
          }
          if (q > 1) {
            q = 1;
          }
          quality = q;
        }
        let crop: number[] = [0, 0, 1, 1];
        const cropRaw: Array<Object | null> | null = HostHttpUtil.arrayField(body, 'crop');
        if (cropRaw !== null) {
          if (cropRaw.length !== 4) {
            return HostHttpUtil.errorResponse(400, 'invalid_crop', 'crop must be [x,y,w,h]', close);
          }
          const values: number[] = [];
          for (let i = 0; i < 4; i++) {
            const item: Object | null = cropRaw[i];
            if (typeof item !== 'number' || !Number.isFinite(item as number)) {
              return HostHttpUtil.errorResponse(400, 'invalid_crop', 'crop values must be finite numbers', close);
            }
            values.push(item as number);
          }
          let x: number = values[0];
          let y: number = values[1];
          let w: number = values[2];
          let h: number = values[3];
          if (x < 0) {
            x = 0;
          }
          if (x > 1) {
            x = 1;
          }
          if (y < 0) {
            y = 0;
          }
          if (y > 1) {
            y = 1;
          }
          if (w <= 0) {
            w = 0.0001;
          }
          if (w > 1) {
            w = 1;
          }
          if (h <= 0) {
            h = 0.0001;
          }
          if (h > 1) {
            h = 1;
          }
          if (x + w > 1) {
            w = 1 - x;
          }
          if (y + h > 1) {
            h = 1 - y;
          }
          if (w <= 0 || h <= 0) {
            return HostHttpUtil.errorResponse(400, 'invalid_crop', 'crop rectangle is empty', close);
          }
          crop = [x, y, w, h];
        }
        let timeoutMs: number = HostConfig.CAPTURE_TIMEOUT_MS;
        const timeout: number | null = HostHttpUtil.numberField(body, 'timeoutMs');
        if (timeout !== null) {
          timeoutMs = Math.min(30000, Math.max(1000, timeout));
        }
        const outcome: HostCaptureOutcome = await this.capture(format, quality, crop, timeoutMs);
        if (outcome.ok) {
          const headers: Map<string, string> = new Map<string, string>();
          headers.set('X-M7A-Capture-Ok', '1');
          headers.set('X-M7A-Format', outcome.format);
          headers.set('X-M7A-Width', String(outcome.width));
          headers.set('X-M7A-Height', String(outcome.height));
          headers.set('X-M7A-Source-Width', String(outcome.sourceWidth));
          headers.set('X-M7A-Source-Height', String(outcome.sourceHeight));
          headers.set('X-M7A-Frame-Seq', String(outcome.frameSeq));
          headers.set('X-M7A-Req-Id', outcome.reqId);
          headers.set('X-M7A-Bridge-Version', outcome.bridgeVersion);
          return HostHttpUtil.binaryResponse(outcome.contentType, outcome.data, headers, close);
        }
        return HostHttpUtil.errorResponse(HostRuntime.captureErrorStatus(outcome.code), outcome.code,
          outcome.error, close);
      }
      if (path === '/navigate') {
        if (method !== 'POST') {
          return HostRuntime.methodNotAllowed('POST', close);
        }
        const url: string | null = HostHttpUtil.stringField(body, 'url');
        if (url === null || url.length === 0) {
          return HostHttpUtil.errorResponse(400, 'invalid_url', 'invalid_url', close);
        }
        if (!HostRuntime.isAllowedUrl(url)) {
          return HostHttpUtil.errorResponse(400, 'url_not_allowed', 'only https://sr.mihoyo.com/* is allowed', close);
        }
        if (!this.attached || this.controller === null) {
          throw new HostRuntimeError('webview_page_not_ready', 503, 'webview_page_not_ready');
        }
        try {
          this.controller.loadUrl(url);
        } catch (err) {
          throw new HostRuntimeError('webview_navigate_failed', 500, 'loadUrl failed: ' + String(err));
        }
        this.pageUrl = url;
        this.pageLoading = true;
        HostLog.info('web', 'navigate ' + url);
        return HostHttpUtil.jsonResponse(200, { 'ok': true, 'url': url }, close);
      }
      if (path === '/reload') {
        if (method !== 'POST') {
          return HostRuntime.methodNotAllowed('POST', close);
        }
        return HostHttpUtil.jsonResponse(200, await this.reloadPage(), close);
      }
      if (path === '/bridge') {
        if (method !== 'POST') {
          return HostRuntime.methodNotAllowed('POST', close);
        }
        const methodName: string | null = HostHttpUtil.stringField(body, 'method');
        if (methodName === null || methodName.length === 0) {
          return HostHttpUtil.errorResponse(400, 'missing_method', 'missing_method', close);
        }
        const argsArr: Array<Object | null> | null = HostHttpUtil.arrayField(body, 'args');
        const argsRaw: Object | null | undefined = body['args'];
        if (argsRaw !== undefined && argsRaw !== null && argsArr === null) {
          return HostHttpUtil.errorResponse(400, 'invalid_args', 'args must be an array', close);
        }
        const args: Array<Object | null> = argsArr !== null ? argsArr : [];
        const result: HostJson = await this.invokeBridge(methodName, args);
        return HostHttpUtil.jsonResponse(200, result, close);
      }
      if (path === '/clipboard') {
        if (method !== 'POST') {
          return HostRuntime.methodNotAllowed('POST', close);
        }
        const text: string | null = HostHttpUtil.stringField(body, 'text');
        if (text === null) {
          return HostHttpUtil.errorResponse(400, 'missing_text', 'missing_text', close);
        }
        const result: HostJson = await this.invokeBridge('setClipboard', [text]);
        return HostHttpUtil.jsonResponse(200, result, close);
      }
      if (path === '/exit') {
        if (method !== 'POST') {
          return HostRuntime.methodNotAllowed('POST', close);
        }
        const stopGameRaw: boolean | null = HostHttpUtil.boolField(body, 'stopGame');
        const stopGame: boolean = stopGameRaw === null ? true : stopGameRaw;
        if (!stopGame) {
          return HostHttpUtil.jsonResponse(200, { 'ok': true, 'stopGame': null }, close);
        }
        const result: HostJson = await this.invokeBridge('stopGame', []);
        if (HostHttpUtil.boolField(result, 'ok') !== true) {
          return HostHttpUtil.jsonResponse(200, result, close);
        }
        const value: Object | null | undefined = result['value'];
        return HostHttpUtil.jsonResponse(200, { 'ok': true, 'stopGame': value === undefined ? null : value }, close);
      }
      if (path === '/reset') {
        if (method !== 'POST') {
          return HostRuntime.methodNotAllowed('POST', close);
        }
        const reload: boolean = HostHttpUtil.boolField(body, 'reload') === true;
        const cleared: number = this.resolveAllPending('host_reset', 'host reset');
        let reloaded: boolean = false;
        if (reload) {
          await this.reloadPage();
          reloaded = true;
        }
        return HostHttpUtil.jsonResponse(200,
          { 'ok': true, 'reset': true, 'reloaded': reloaded, 'clearedCaptures': cleared }, close);
      }
      if (path === '/ocr/status') {
        if (method !== 'GET') {
          return HostRuntime.methodNotAllowed('GET', close);
        }
        return HostHttpUtil.jsonResponse(200, this.ocr.getStatus(), close);
      }
      if (path === '/ocr/init') {
        if (method !== 'POST') {
          return HostRuntime.methodNotAllowed('POST', close);
        }
        const res: HostJson = await this.ocr.ensureReady();
        return HostHttpUtil.jsonResponse(res['ok'] === true ? 200 : 503, res, close);
      }
      if (path === '/ocr/release') {
        if (method !== 'POST') {
          return HostRuntime.methodNotAllowed('POST', close);
        }
        const res: HostJson = await this.ocr.release();
        return HostHttpUtil.jsonResponse(res['ok'] === true ? 200 : 500, res, close);
      }
      if (path === '/ocr') {
        if (method !== 'POST') {
          return HostRuntime.methodNotAllowed('POST', close);
        }
        const ocrReq: HostOcrRequest = {
          path: HostHttpUtil.stringField(body, 'path'),
          dataBase64: HostHttpUtil.stringField(body, 'dataBase64'),
          format: (HostHttpUtil.stringField(body, 'format') ?? 'file').trim().toLowerCase(),
          width: HostHttpUtil.numberField(body, 'width') ?? 0,
          height: HostHttpUtil.numberField(body, 'height') ?? 0,
          directionDetection: HostHttpUtil.boolField(body, 'directionDetection') === true
        };
        const res: HostJson = await this.ocr.recognize(ocrReq);
        if (res['ok'] === true) {
          return HostHttpUtil.jsonResponse(200, res, close);
        }
        const code: string = HostHttpUtil.stringField(res, 'code') ?? 'ocr_failed';
        const status: number = code === 'ocr_invalid_size' ? 400 : 502;
        return HostHttpUtil.jsonResponse(status, res, close);
      }
      return HostHttpUtil.errorResponse(404, 'unknown_path', 'unknown_path:' + path, close);
    } catch (err) {
      if (err instanceof HostRuntimeError) {
        HostLog.warn('http', path + ' failed ' + err.code + ': ' + err.message);
        return HostHttpUtil.errorResponse(err.status, err.code, err.message, close);
      }
      HostLog.error('http', path + ' exception ' + String(err));
      return HostHttpUtil.errorResponse(500, 'internal_error', 'internal_error', close);
    }
  }

  // ------------------------------------------------------------------
  // Server lifecycle
  // ------------------------------------------------------------------

  private startServer(): void {
    if (this.server.isRunning() || this.server.isStarting()) {
      return;
    }
    this.server.start().then(() => {
      if (this.server.isRunning()) {
        this.serverRetryCount = 0;
      } else if (this.foreground) {
        this.scheduleServerRetry();
      }
    }).catch((err: Object) => {
      HostLog.error('server', 'start rejected ' + String(err));
      this.scheduleServerRetry();
    });
  }

  private scheduleServerRetry(): void {
    if (!this.foreground || this.serverRetryTimer >= 0) {
      return;
    }
    this.serverRetryCount++;
    if (this.serverRetryCount > 8) {
      HostLog.error('server', 'giving up after ' + this.serverRetryCount + ' attempts');
      return;
    }
    const delay: number = Math.min(3000, 400 * this.serverRetryCount);
    this.serverRetryTimer = setTimeout(() => {
      this.serverRetryTimer = -1;
      this.startServer();
    }, delay);
  }

  private stopServer(): void {
    if (this.serverRetryTimer >= 0) {
      clearTimeout(this.serverRetryTimer);
      this.serverRetryTimer = -1;
    }
    if (!this.server.isRunning() && !this.server.isStarting()) {
      return;
    }
    this.server.stop().catch((err: Object) => {
      HostLog.warn('server', 'stop failed ' + String(err));
    });
  }
}
