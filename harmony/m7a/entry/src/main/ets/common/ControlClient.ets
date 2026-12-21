import { http } from '@kit.NetworkKit';
import { BusinessError } from '@kit.BasicServicesKit';

export const M7A_CONTROL_BASE: string = 'http://127.0.0.1:17892';
export const M7A_CONTROL_PORT: number = 17892;

export interface M7AControlLog {
  seq?: number;
  time_ms?: number;
  level?: string;
  category?: string;
  text?: string;
  heading?: boolean;
}

export interface M7AControlStep {
  name?: string;
  state?: string;
  detail?: string;
  time_ms?: number;
}

export interface M7AControlLogin {
  logged_in?: boolean;
  entry_state?: string;
  login_state?: string;
  host_ready?: boolean;
  bridge_ready?: boolean;
  host_reachable?: boolean;
  error?: string;
}

export interface M7AControlWallet {
  freeMin?: number | null;
  paidMin?: number | null;
  playCardActive?: boolean;
}

export interface M7AControlHost {
  reachable?: boolean;
  status_ok?: boolean;
  probe_ok?: boolean;
  bridge_ready?: boolean;
  bridge_version?: string;
  entry_state?: string;
  logged_in?: boolean;
  wallet?: M7AControlWallet | null;
  error?: string;
}

export interface M7AControlInfo {
  pause_state?: string;
  paused?: boolean;
  pause_reason?: string | null;
}

export interface M7AControlTask {
  id?: string;
  task?: string;
  state?: string;
  queued?: boolean;
  safe?: boolean;
  elapsed_s?: number;
  result?: string;
  error_code?: string | null;
  message?: string;
  summary?: string;
  current_step?: string;
  cloud_stage?: string | null;
  cloud_progress?: string | null;
  steps?: M7AControlStep[];
}

export interface M7AControlOcrInfo {
  ok?: boolean;
  requested_mode?: string;
  active_mode?: string | null;
  ready?: boolean;
  core_vision_enabled?: boolean;
  core_vision_active?: boolean;
  mslite_active?: boolean;
  npu_device?: string;
  mslite_ready_count?: number;
  mslite_npu_count?: number;
  fallback_on_empty?: boolean;
  languages?: string[];
  elapsed_s?: number;
  code?: string;
  message?: string;
}

export interface M7AControlStatus {
  ok?: boolean;
  service?: string;
  version?: string;
  state?: string;
  ready?: boolean;
  can_start?: boolean;
  logged_in?: boolean;
  login_state?: string;
  host_ready?: boolean;
  queued?: boolean;
  task_running?: boolean;
  login?: M7AControlLogin;
  host?: M7AControlHost;
  control?: M7AControlInfo;
  ocr?: M7AControlOcrInfo;
  task?: M7AControlTask;
  progress?: Record<string, Object | null>;
  logs?: M7AControlLog[];
  log_count?: number;
  error?: string;
  code?: string;
}

export interface M7AControlLogsResult {
  ok?: boolean;
  logs?: M7AControlLog[];
  log_count?: number;
  returned?: number;
}

export interface M7AControlConfigResult {
  ok?: boolean;
  settings?: Record<string, Object | null>;
  progress?: Record<string, Object | null>;
  code?: string;
  message?: string;
}

export interface M7ACatalogRawItem {
  id?: string;
  title?: string;
  detail?: string | null;
  enabled?: boolean;
}

export interface M7AControlCatalogResult {
  ok?: boolean;
  instances?: Record<string, M7ACatalogRawItem[]>;
  characters?: M7ACatalogRawItem[];
  code?: string;
  message?: string;
}

export interface M7AControlStartResult {
  ok?: boolean;
  accepted?: boolean;
  task?: string;
  safe?: boolean;
  state?: string;
  queued?: boolean;
  waiting_for_login?: boolean;
  code?: string;
  message?: string;
  error?: string;
}

export interface M7AControlStopResult {
  ok?: boolean;
  stopping?: boolean;
  cancelled_pending?: string;
  message?: string;
  code?: string;
  error?: string;
}

export interface M7AControlPauseResult {
  ok?: boolean;
  paused?: boolean;
  pause_reason?: string | null;
  code?: string;
  message?: string;
}

export class M7AControlClient {
  private baseUrl: string;
  private token: string;

  constructor(baseUrl: string = M7A_CONTROL_BASE, token: string = '') {
    this.baseUrl = baseUrl;
    this.token = token;
  }

  private async requestText(path: string, method: http.RequestMethod, body: string, timeoutMs: number): Promise<string> {
    const request: http.HttpRequest = http.createHttp();
    try {
      const headers: Record<string, string> = { 'Content-Type': 'application/json' };
      if (this.token.length > 0) {
        headers['X-M7A-Control-Token'] = this.token;
      }
      const options: http.HttpRequestOptions = {
        method: method,
        expectDataType: http.HttpDataType.STRING,
        connectTimeout: 1500,
        readTimeout: timeoutMs,
        header: headers,
        extraData: body,
        usingCache: false
      };
      let response: http.HttpResponse;
      try {
        response = await request.request(this.baseUrl + path, options);
      } catch (err) {
        const be: BusinessError = err as BusinessError;
        throw new Error(be && be.message ? be.message : String(err));
      }
      const raw: string | Object | ArrayBuffer = response.result;
      let text: string = '';
      if (typeof raw === 'string') {
        text = raw as string;
      } else if (raw instanceof ArrayBuffer) {
        text = '';
      } else if (raw !== undefined && raw !== null) {
        text = JSON.stringify(raw);
      }
      if (response.responseCode < 200 || response.responseCode >= 300) {
        let parsedMsg: string = '';
        if (text.length > 0) {
          try {
            const failure: M7AControlStartResult = JSON.parse(text) as M7AControlStartResult;
            const code: string = failure.code !== undefined ? failure.code : '';
            const message: string = failure.message !== undefined ? failure.message : '';
            if (code.length > 0 || message.length > 0) {
              parsedMsg = code + (message.length > 0 ? ': ' + message : '');
            }
          } catch (parseError) {
            parsedMsg = '';
          }
        }
        throw new Error(parsedMsg.length > 0 ? parsedMsg : ('HTTP ' + response.responseCode.toString()));
      }
      return text;
    } finally {
      request.destroy();
    }
  }

  async fetchStatus(): Promise<M7AControlStatus> {
    const text: string = await this.requestText('/status', http.RequestMethod.GET, '', 2500);
    return JSON.parse(text) as M7AControlStatus;
  }

  async fetchLogs(since: number = 0, tail: number = 200): Promise<M7AControlLogsResult> {
    const url = '/logs?since=' + since.toString() + '&tail=' + tail.toString();
    const text: string = await this.requestText(url, http.RequestMethod.GET, '', 3500);
    return JSON.parse(text) as M7AControlLogsResult;
  }

  async fetchConfig(): Promise<M7AControlConfigResult> {
    const text: string = await this.requestText('/config', http.RequestMethod.GET, '', 4000);
    return JSON.parse(text) as M7AControlConfigResult;
  }

  async saveConfig(settings: Record<string, Object>): Promise<M7AControlConfigResult> {
    const body: string = JSON.stringify({ settings: settings });
    const text: string = await this.requestText('/config', http.RequestMethod.POST, body, 6000);
    return JSON.parse(text) as M7AControlConfigResult;
  }

  async fetchCatalog(): Promise<M7AControlCatalogResult> {
    const text: string = await this.requestText('/catalog', http.RequestMethod.GET, '', 4000);
    return JSON.parse(text) as M7AControlCatalogResult;
  }

  async startTask(task: string, safe: boolean, settings?: Record<string, Object>): Promise<M7AControlStartResult> {
    let bodyObj: Record<string, Object> = { 'task': task, 'safe': safe };
    if (settings !== undefined) {
      bodyObj = { 'task': task, 'safe': safe, 'settings': settings };
    }
    const text: string = await this.requestText('/start', http.RequestMethod.POST, JSON.stringify(bodyObj), 5000);
    return JSON.parse(text) as M7AControlStartResult;
  }

  async stopTask(): Promise<M7AControlStopResult> {
    const text: string = await this.requestText('/stop', http.RequestMethod.POST, '{}', 5000);
    return JSON.parse(text) as M7AControlStopResult;
  }

  async pauseTask(reason: string): Promise<M7AControlPauseResult> {
    const body: string = JSON.stringify({ reason: reason });
    const text: string = await this.requestText('/pause', http.RequestMethod.POST, body, 3000);
    return JSON.parse(text) as M7AControlPauseResult;
  }

  async resumeTask(): Promise<M7AControlPauseResult> {
    const text: string = await this.requestText('/resume', http.RequestMethod.POST, '{}', 3000);
    return JSON.parse(text) as M7AControlPauseResult;
  }

  async setOcrEngine(engine: string): Promise<M7AControlOcrInfo> {
    const body: string = JSON.stringify({ engine: engine });
    const text: string = await this.requestText('/ocr/engine', http.RequestMethod.POST, body, 15000);
    return JSON.parse(text) as M7AControlOcrInfo;
  }
}

export function m7aErrorMessage(error: BusinessError): string {
  if (error === undefined || error === null) {
    return 'unknown';
  }
  const message: string = error.message !== undefined ? error.message : '';
  return message.length > 0 ? message : 'unknown';
}
