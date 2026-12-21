import { socket } from '@kit.NetworkKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { HostConfig } from './HostConfig';
import { HostLog } from './HostLog';
import {
  HostHttpRequest,
  HostHttpResponse,
  HostHttpUtil,
  HostHeaderParseResult,
  HostJson
} from './HostHttp';

/** Implemented by HostRuntime: turns a parsed HTTP request into a response. */
export interface HostRequestHandler {
  handle(request: HostHttpRequest, body: HostJson, rawBody: Uint8Array, keepAlive: boolean): Promise<HostHttpResponse>;
}

class HostConnState {
  id: number = 0;
  conn: socket.TCPSocketConnection;
  chunks: Uint8Array[] = [];
  bufferedBytes: number = 0;
  header: HostHeaderParseResult | null = null;
  headerEnd: number = 0;
  contentLength: number = 0;
  processing: boolean = false;
  closed: boolean = false;
  idleTimer: number = -1;
  remote: string = '';

  constructor(id: number, conn: socket.TCPSocketConnection) {
    this.id = id;
    this.conn = conn;
  }

  append(chunk: Uint8Array): void {
    if (chunk.length === 0) {
      return;
    }
    this.chunks.push(chunk);
    this.bufferedBytes += chunk.length;
  }

  flatten(): Uint8Array {
    if (this.chunks.length === 0) {
      return new Uint8Array(0);
    }
    if (this.chunks.length === 1) {
      return this.chunks[0];
    }
    const merged: Uint8Array = new Uint8Array(this.bufferedBytes);
    let offset: number = 0;
    for (let i = 0; i < this.chunks.length; i++) {
      const part: Uint8Array = this.chunks[i];
      merged.set(part, offset);
      offset += part.length;
    }
    this.chunks = [merged];
    return merged;
  }

  consume(count: number): void {
    if (count <= 0) {
      return;
    }
    const flat: Uint8Array = this.flatten();
    if (count >= flat.length) {
      this.chunks = [];
      this.bufferedBytes = 0;
      return;
    }
    const rest: Uint8Array = flat.slice(count);
    this.chunks = [rest];
    this.bufferedBytes = rest.length;
  }
}

/**
 * Minimal HTTP/1.1 server over @ohos.net.socket TCPSocketServer, bound to
 * 127.0.0.1. Supports Content-Length bodies, keep-alive, pipelining,
 * concurrent connections, Expect: 100-continue and per-request token auth.
 */
export class HostServer {
  private server: socket.TCPSocketServer | null = null;
  private handler: HostRequestHandler | null = null;
  private connections: Map<number, HostConnState> = new Map<number, HostConnState>();
  private running: boolean = false;
  private starting: boolean = false;
  private lastError: string = '';
  private requestCount: number = 0;
  private startedAt: number = 0;

  setHandler(handler: HostRequestHandler): void {
    this.handler = handler;
  }

  isRunning(): boolean {
    return this.running;
  }

  isStarting(): boolean {
    return this.starting;
  }

  getLastError(): string {
    return this.lastError;
  }

  getRequestCount(): number {
    return this.requestCount;
  }

  getStartedAt(): number {
    return this.startedAt;
  }

  getConnectionCount(): number {
    return this.connections.size;
  }

  async start(): Promise<void> {
    if (this.running || this.starting) {
      return;
    }
    this.starting = true;
    this.lastError = '';
    try {
      const server: socket.TCPSocketServer = socket.constructTCPSocketServerInstance();
      this.server = server;
      server.on('connect', (conn: socket.TCPSocketConnection) => {
        this.onConnect(conn);
      });
      server.on('error', (err: BusinessError) => {
        this.lastError = 'server_error:' + err.code + ':' + err.message;
        HostLog.error('server', this.lastError);
      });
      await server.listen({
        address: HostConfig.BIND_ADDRESS,
        port: HostConfig.PORT,
        family: 1
      });
      this.running = true;
      this.startedAt = Date.now();
      HostLog.info('server', 'listening on ' + HostConfig.BIND_ADDRESS + ':' + HostConfig.PORT);
    } catch (err) {
      const error: BusinessError = err as BusinessError;
      this.lastError = 'listen_failed:' + error.code + ':' + error.message;
      HostLog.error('server', this.lastError);
      try {
        if (this.server !== null) {
          await this.server.close();
        }
      } catch (closeErr) {
        // ignore
      }
      this.server = null;
    } finally {
      this.starting = false;
    }
  }

  async stop(): Promise<void> {
    this.running = false;
    const states: HostConnState[] = [];
    this.connections.forEach((state: HostConnState) => {
      states.push(state);
    });
    for (let i = 0; i < states.length; i++) {
      await this.closeConnection(states[i]);
    }
    try {
      if (this.server !== null) {
        await this.server.close();
      }
    } catch (err) {
      HostLog.warn('server', 'close failed ' + String(err));
    }
    this.server = null;
    HostLog.info('server', 'stopped');
  }

  private onConnect(conn: socket.TCPSocketConnection): void {
    const id: number = conn.clientId;
    const state: HostConnState = new HostConnState(id, conn);
    this.connections.set(id, state);
    conn.on('message', (info: socket.SocketMessageInfo) => {
      this.onMessage(id, info);
    });
    conn.on('close', () => {
      this.onClose(id);
    });
    conn.on('error', (err: BusinessError) => {
      HostLog.warn('conn', 'id=' + id + ' error ' + err.code + ' ' + err.message);
    });
    HostLog.info('conn', 'accepted id=' + id + ' total=' + this.connections.size);
    this.armIdleTimer(state, HostConfig.REQUEST_TIMEOUT_MS);
  }

  private onMessage(id: number, info: socket.SocketMessageInfo): void {
    const state: HostConnState | undefined = this.connections.get(id);
    if (state === undefined || state.closed) {
      return;
    }
    let chunk: Uint8Array;
    if (info.message instanceof ArrayBuffer) {
      chunk = new Uint8Array(info.message);
    } else {
      chunk = HostHttpUtil.encode(String(info.message));
    }
    state.append(chunk);
    this.clearIdleTimer(state);
    if (state.bufferedBytes > HostConfig.MAX_HTTP_BODY_BYTES + HostConfig.MAX_HEADER_BYTES + 8192) {
      this.failAndClose(state, 413, 'payload_too_large', 'payload_too_large');
      return;
    }
    this.process(state);
  }

  private onClose(id: number): void {
    const state: HostConnState | undefined = this.connections.get(id);
    if (state === undefined) {
      return;
    }
    this.clearIdleTimer(state);
    state.closed = true;
    this.connections.delete(id);
    HostLog.info('conn', 'closed id=' + id + ' total=' + this.connections.size);
  }

  private async process(state: HostConnState): Promise<void> {
    if (state.processing || state.closed) {
      return;
    }
    state.processing = true;
    try {
      while (!state.closed) {
        if (state.header === null) {
          const flatHeader: Uint8Array = state.flatten();
          const headerEnd: number = HostHttpUtil.findHeaderEnd(flatHeader);
          if (headerEnd < 0) {
            if (state.bufferedBytes > HostConfig.MAX_HEADER_BYTES) {
              await this.failAndClose(state, 431, 'header_too_large', 'header_too_large');
            } else {
              this.armIdleTimer(state, HostConfig.REQUEST_TIMEOUT_MS);
            }
            return;
          }
          if (headerEnd > HostConfig.MAX_HEADER_BYTES) {
            await this.failAndClose(state, 431, 'header_too_large', 'header_too_large');
            return;
          }
          const headerText: string = HostHttpUtil.decode(flatHeader.subarray(0, headerEnd));
          const parsed: HostHeaderParseResult = HostHttpUtil.parseHeader(headerText);
          if (!parsed.ok) {
            await this.failAndClose(state, parsed.errorStatus, parsed.errorCode, parsed.errorMessage);
            return;
          }
          state.header = parsed;
          state.headerEnd = headerEnd + 4;
          state.contentLength = parsed.contentLength;
          if (parsed.expectContinue && state.bufferedBytes < state.headerEnd + state.contentLength) {
            await this.sendRaw(state, HostHttpUtil.encode('HTTP/1.1 100 Continue\r\n\r\n'));
          }
        }
        const header: HostHeaderParseResult = state.header as HostHeaderParseResult;
        const total: number = state.headerEnd + state.contentLength;
        if (state.bufferedBytes < total) {
          this.armIdleTimer(state, HostConfig.REQUEST_TIMEOUT_MS);
          return;
        }
        const flatBody: Uint8Array = state.flatten();
        const bodyBytes: Uint8Array = flatBody.slice(state.headerEnd, total);
        state.consume(total);
        state.header = null;
        state.headerEnd = 0;
        state.contentLength = 0;
        const request: HostHttpRequest = header.request;
        request.body = bodyBytes;
        const startedAt: number = Date.now();
        let response: HostHttpResponse;
        try {
          response = await this.dispatch(request, bodyBytes);
        } catch (err) {
          HostLog.error('http', 'dispatch exception ' + String(err));
          response = HostHttpUtil.errorResponse(500, 'internal_error', 'internal_error', true);
        }
        response.close = !request.keepAlive;
        const serialized: Uint8Array = HostHttpUtil.serialize(response);
        await this.sendRaw(state, serialized);
        this.requestCount++;
        const elapsed: number = Date.now() - startedAt;
        HostLog.info('http', request.method + ' ' + request.path + (request.query.length > 0 ? '?' + request.query : '') +
          ' -> ' + response.status + ' ' + response.body.length + 'B ' + elapsed + 'ms' +
          ' conn=' + state.id + (request.keepAlive ? ' keep-alive' : ' close'));
        if (response.close) {
          await this.closeConnection(state);
          return;
        }
        this.armIdleTimer(state, HostConfig.KEEP_ALIVE_IDLE_MS);
        if (state.bufferedBytes === 0) {
          return;
        }
      }
    } catch (err) {
      HostLog.error('conn', 'process id=' + state.id + ' failed ' + String(err));
      await this.closeConnection(state);
    } finally {
      state.processing = false;
    }
  }

  private async dispatch(request: HostHttpRequest, bodyBytes: Uint8Array): Promise<HostHttpResponse> {
    const keepAlive: boolean = request.keepAlive;
    const providedToken: string = request.headers.get('x-m7a-token') ?? '';
    if (!HostServer.tokenEquals(providedToken, HostConfig.TOKEN)) {
      HostLog.warn('http', 'auth failed ' + request.method + ' ' + request.path);
      return HostHttpUtil.errorResponse(403, 'unauthorized', 'unauthorized', !keepAlive);
    }
    if (request.method !== 'GET' && request.method !== 'POST') {
      const resp: HostHttpResponse = HostHttpUtil.errorResponse(405, 'method_not_allowed',
        'method_not_allowed', !keepAlive);
      resp.headers.set('Allow', 'GET, POST');
      return resp;
    }
    let body: HostJson = {};
    if (request.method === 'POST') {
      const parsed: HostJson | null = HostHttpUtil.parseJsonBody(HostHttpUtil.decode(bodyBytes));
      if (parsed === null) {
        return HostHttpUtil.errorResponse(400, 'invalid_json', 'invalid_json', !keepAlive);
      }
      body = parsed;
    }
    const handler: HostRequestHandler | null = this.handler;
    if (handler === null) {
      return HostHttpUtil.errorResponse(503, 'handler_unavailable', 'handler_unavailable', !keepAlive);
    }
    return handler.handle(request, body, bodyBytes, keepAlive);
  }

  private async sendRaw(state: HostConnState, data: Uint8Array): Promise<void> {
    if (state.closed) {
      return;
    }
    const copy: ArrayBuffer = new ArrayBuffer(data.byteLength);
    new Uint8Array(copy).set(data);
    try {
      await state.conn.send({ data: copy });
    } catch (err) {
      HostLog.warn('conn', 'send id=' + state.id + ' failed ' + String(err));
      await this.closeConnection(state);
    }
  }

  private async failAndClose(state: HostConnState, status: number, code: string, message: string): Promise<void> {
    if (state.closed) {
      return;
    }
    const response: HostHttpResponse = HostHttpUtil.errorResponse(status, code, message, true);
    await this.sendRaw(state, HostHttpUtil.serialize(response));
    HostLog.warn('http', 'early error ' + status + ' ' + code + ' conn=' + state.id);
    await this.closeConnection(state);
  }

  private async closeConnection(state: HostConnState): Promise<void> {
    if (state.closed) {
      return;
    }
    state.closed = true;
    this.clearIdleTimer(state);
    this.connections.delete(state.id);
    try {
      await state.conn.close();
    } catch (err) {
      // The peer may already be gone.
    }
  }

  private armIdleTimer(state: HostConnState, ms: number): void {
    this.clearIdleTimer(state);
    state.idleTimer = setTimeout(() => {
      state.idleTimer = -1;
      if (state.closed || state.processing) {
        return;
      }
      HostLog.info('conn', 'idle timeout id=' + state.id);
      this.closeConnection(state);
    }, ms);
  }

  private clearIdleTimer(state: HostConnState): void {
    if (state.idleTimer >= 0) {
      clearTimeout(state.idleTimer);
      state.idleTimer = -1;
    }
  }

  private static tokenEquals(provided: string, expected: string): boolean {
    if (provided.length === 0 || expected.length === 0) {
      return false;
    }
    let diff: number = provided.length ^ expected.length;
    const max: number = Math.max(provided.length, expected.length);
    for (let i = 0; i < max; i++) {
      const a: number = i < provided.length ? provided.charCodeAt(i) : 0;
      const b: number = i < expected.length ? expected.charCodeAt(i) : 0;
      diff |= a ^ b;
    }
    return diff === 0;
  }
}
