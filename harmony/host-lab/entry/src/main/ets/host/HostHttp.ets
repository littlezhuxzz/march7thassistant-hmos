import util from '@ohos.util';
import { HostConfig } from './HostConfig';

/** JSON object shape used across the host API. */
export type HostJson = Record<string, Object | null>;

export class HostHttpRequest {
  method: string = '';
  path: string = '';
  query: string = '';
  version: string = '';
  headers: Map<string, string> = new Map<string, string>();
  body: Uint8Array = new Uint8Array(0);
  keepAlive: boolean = false;
}

export class HostHttpResponse {
  status: number = 200;
  statusText: string = 'OK';
  contentType: string = 'application/json; charset=utf-8';
  headers: Map<string, string> = new Map<string, string>();
  body: Uint8Array = new Uint8Array(0);
  close: boolean = true;
}

export class HostHeaderParseResult {
  ok: boolean = false;
  errorStatus: number = 400;
  errorCode: string = 'bad_request';
  errorMessage: string = '';
  request: HostHttpRequest = new HostHttpRequest();
  contentLength: number = 0;
  expectContinue: boolean = false;
}

export class HostHttpUtil {
  static readonly encoder: util.TextEncoder = new util.TextEncoder();
  static readonly decoder: util.TextDecoder = util.TextDecoder.create('utf-8');

  static concat(first: Uint8Array, second: Uint8Array): Uint8Array {
    if (first.length === 0) {
      return second;
    }
    if (second.length === 0) {
      return first;
    }
    const out: Uint8Array = new Uint8Array(first.length + second.length);
    out.set(first, 0);
    out.set(second, first.length);
    return out;
  }

  static encode(text: string): Uint8Array {
    return HostHttpUtil.encoder.encodeInto(text);
  }

  static decode(bytes: Uint8Array): string {
    return HostHttpUtil.decoder.decodeToString(bytes);
  }

  /** Returns the index of the first CRLFCRLF, or -1. */
  static findHeaderEnd(data: Uint8Array): number {
    const limit: number = data.length - 3;
    for (let i = 0; i < limit; i++) {
      if (data[i] === 13 && data[i + 1] === 10 && data[i + 2] === 13 && data[i + 3] === 10) {
        return i;
      }
    }
    return -1;
  }

  static statusText(status: number): string {
    switch (status) {
      case 200:
        return 'OK';
      case 400:
        return 'Bad Request';
      case 401:
        return 'Unauthorized';
      case 403:
        return 'Forbidden';
      case 404:
        return 'Not Found';
      case 405:
        return 'Method Not Allowed';
      case 408:
        return 'Request Timeout';
      case 409:
        return 'Conflict';
      case 410:
        return 'Gone';
      case 413:
        return 'Payload Too Large';
      case 431:
        return 'Request Header Fields Too Large';
      case 500:
        return 'Internal Server Error';
      case 501:
        return 'Not Implemented';
      case 502:
        return 'Bad Gateway';
      case 503:
        return 'Service Unavailable';
      case 504:
        return 'Gateway Timeout';
      default:
        return 'OK';
    }
  }

  /**
   * Parses the request line and headers (without the trailing CRLFCRLF).
   */
  static parseHeader(text: string): HostHeaderParseResult {
    const result: HostHeaderParseResult = new HostHeaderParseResult();
    let lines: string[] = text.split('\r\n');
    if (lines.length === 1 && text.indexOf('\n') >= 0) {
      lines = text.split('\n');
    }
    if (lines.length === 0) {
      result.errorMessage = 'empty_request';
      return result;
    }
    const firstLine: string = lines[0].trim();
    const parts: string[] = firstLine.split(' ');
    if (parts.length < 2) {
      result.errorMessage = 'malformed_request_line';
      return result;
    }
    const method: string = parts[0].toUpperCase();
    let target: string = parts[1];
    const version: string = parts.length >= 3 ? parts[2].toUpperCase() : 'HTTP/1.1';
    if (version !== 'HTTP/1.1' && version !== 'HTTP/1.0') {
      result.errorMessage = 'unsupported_http_version';
      return result;
    }
    if (target.startsWith('http://') || target.startsWith('https://')) {
      const schemeEnd: number = target.indexOf('://') + 3;
      const pathStart: number = target.indexOf('/', schemeEnd);
      target = pathStart >= 0 ? target.substring(pathStart) : '/';
    }
    if (!target.startsWith('/')) {
      result.errorMessage = 'malformed_request_target';
      return result;
    }
    let path: string = target;
    let query: string = '';
    const queryIndex: number = target.indexOf('?');
    if (queryIndex >= 0) {
      path = target.substring(0, queryIndex);
      query = target.substring(queryIndex + 1);
    }
    const headers: Map<string, string> = new Map<string, string>();
    for (let i = 1; i < lines.length; i++) {
      const line: string = lines[i];
      if (line.length === 0) {
        continue;
      }
      const colon: number = line.indexOf(':');
      if (colon <= 0) {
        result.errorStatus = 400;
        result.errorCode = 'malformed_header';
        result.errorMessage = 'malformed_header';
        return result;
      }
      const key: string = line.substring(0, colon).trim().toLowerCase();
      const value: string = line.substring(colon + 1).trim();
      const existing: string | undefined = headers.get(key);
      if (existing !== undefined) {
        if (key === 'content-length') {
          if (existing !== value) {
            result.errorStatus = 400;
            result.errorCode = 'bad_request';
            result.errorMessage = 'conflicting_content_length';
            return result;
          }
          // identical duplicate Content-Length: keep the existing value
        } else {
          headers.set(key, existing + ', ' + value);
        }
      } else {
        headers.set(key, value);
      }
    }
    const contentLengthRaw: string | undefined = headers.get('content-length');
    let contentLength: number = 0;
    if (contentLengthRaw !== undefined) {
      if (!/^[0-9]+$/.test(contentLengthRaw)) {
        result.errorStatus = 400;
        result.errorCode = 'bad_request';
        result.errorMessage = 'invalid_content_length';
        return result;
      }
      contentLength = Number(contentLengthRaw);
      if (!Number.isFinite(contentLength) || contentLength < 0) {
        result.errorStatus = 400;
        result.errorCode = 'bad_request';
        result.errorMessage = 'invalid_content_length';
        return result;
      }
      if (contentLength > HostConfig.MAX_HTTP_BODY_BYTES) {
        result.errorStatus = 413;
        result.errorCode = 'payload_too_large';
        result.errorMessage = 'payload_too_large';
        return result;
      }
    }
    const transferEncoding: string | undefined = headers.get('transfer-encoding');
    if (transferEncoding !== undefined && transferEncoding.toLowerCase() !== 'identity') {
      result.errorStatus = 400;
      result.errorCode = 'unsupported_transfer_encoding';
      result.errorMessage = 'unsupported_transfer_encoding';
      return result;
    }
    const connection: string = (headers.get('connection') ?? '').toLowerCase();
    let keepAlive: boolean = false;
    if (version === 'HTTP/1.1') {
      keepAlive = connection.indexOf('close') < 0;
    } else {
      keepAlive = connection.indexOf('keep-alive') >= 0;
    }
    const expect: string = (headers.get('expect') ?? '').toLowerCase();
    result.ok = true;
    result.contentLength = contentLength;
    result.expectContinue = expect.indexOf('100-continue') >= 0;
    result.request.method = method;
    result.request.path = path;
    result.request.query = query;
    result.request.version = version;
    result.request.headers = headers;
    result.request.keepAlive = keepAlive;
    return result;
  }

  static parseJsonBody(text: string): HostJson | null {
    const trimmed: string = text.trim();
    if (trimmed.length === 0) {
      return {};
    }
    let parsed: Object;
    try {
      parsed = JSON.parse(trimmed) as Object;
    } catch (err) {
      return null;
    }
    if (parsed === null || typeof parsed !== 'object' || Array.isArray(parsed)) {
      return null;
    }
    return parsed as HostJson;
  }

  static jsonResponse(status: number, obj: HostJson, close: boolean): HostHttpResponse {
    const resp: HostHttpResponse = new HostHttpResponse();
    resp.status = status;
    resp.statusText = HostHttpUtil.statusText(status);
    resp.contentType = 'application/json; charset=utf-8';
    resp.close = close;
    let text: string = '{}';
    try {
      const encoded: string | undefined = JSON.stringify(obj);
      if (encoded !== undefined) {
        text = encoded;
      }
    } catch (err) {
      text = '{"ok":false,"error":"json_encode_failed","code":"json_encode_failed","message":"json_encode_failed"}';
    }
    resp.body = HostHttpUtil.encode(text);
    return resp;
  }

  static errorResponse(status: number, code: string, message: string, close: boolean): HostHttpResponse {
    const obj: HostJson = {
      'ok': false,
      'code': code,
      'error': message,
      'message': message
    };
    return HostHttpUtil.jsonResponse(status, obj, close);
  }

  static textResponse(status: number, text: string, close: boolean): HostHttpResponse {
    const resp: HostHttpResponse = new HostHttpResponse();
    resp.status = status;
    resp.statusText = HostHttpUtil.statusText(status);
    resp.contentType = 'text/plain; charset=utf-8';
    resp.close = close;
    resp.body = HostHttpUtil.encode(text);
    return resp;
  }

  static binaryResponse(contentType: string, body: Uint8Array, headers: Map<string, string>,
    close: boolean): HostHttpResponse {
    const resp: HostHttpResponse = new HostHttpResponse();
    resp.status = 200;
    resp.statusText = 'OK';
    resp.contentType = contentType;
    resp.headers = headers;
    resp.body = body;
    resp.close = close;
    return resp;
  }

  static serialize(resp: HostHttpResponse): Uint8Array {
    let header: string = 'HTTP/1.1 ' + resp.status + ' ' + resp.statusText + '\r\n';
    header += 'Content-Type: ' + resp.contentType + '\r\n';
    header += 'Content-Length: ' + resp.body.length + '\r\n';
    header += 'Connection: ' + (resp.close ? 'close' : 'keep-alive') + '\r\n';
    header += 'Cache-Control: no-store\r\n';
    header += 'X-M7A-Host: ' + HostConfig.HOST_NAME + '\r\n';
    header += 'X-M7A-Host-Version: ' + HostConfig.HOST_VERSION + '\r\n';
    resp.headers.forEach((value: string, key: string) => {
      const lower: string = key.toLowerCase();
      if (lower === 'content-type' || lower === 'content-length' || lower === 'connection' ||
        lower === 'cache-control' || lower === 'x-m7a-host' || lower === 'x-m7a-host-version') {
        return;
      }
      header += key + ': ' + value + '\r\n';
    });
    header += '\r\n';
    return HostHttpUtil.concat(HostHttpUtil.encode(header), resp.body);
  }

  static jsonQuote(value: string): string {
    const quoted: string | undefined = JSON.stringify(value);
    return quoted !== undefined ? quoted : '""';
  }

  static queryParam(query: string, key: string): string | null {
    if (query.length === 0) {
      return null;
    }
    const parts: string[] = query.split('&');
    for (let i = 0; i < parts.length; i++) {
      const part: string = parts[i];
      const eq: number = part.indexOf('=');
      const rawKey: string = eq >= 0 ? part.substring(0, eq) : part;
      const rawValue: string = eq >= 0 ? part.substring(eq + 1) : '';
      let decodedKey: string = rawKey;
      let decodedValue: string = rawValue;
      try {
        decodedKey = decodeURIComponent(rawKey.replace(/\+/g, ' '));
        decodedValue = decodeURIComponent(rawValue.replace(/\+/g, ' '));
      } catch (err) {
        // keep raw values
      }
      if (decodedKey === key) {
        return decodedValue;
      }
    }
    return null;
  }

  static stringField(obj: HostJson, key: string): string | null {
    const value: Object | null | undefined = obj[key];
    if (typeof value === 'string') {
      return value as string;
    }
    return null;
  }

  static numberField(obj: HostJson, key: string): number | null {
    const value: Object | null | undefined = obj[key];
    if (typeof value === 'number') {
      const num: number = value as number;
      if (Number.isFinite(num)) {
        return num;
      }
    }
    return null;
  }

  static boolField(obj: HostJson, key: string): boolean | null {
    const value: Object | null | undefined = obj[key];
    if (typeof value === 'boolean') {
      return value as boolean;
    }
    return null;
  }

  static arrayField(obj: HostJson, key: string): Array<Object | null> | null {
    const value: Object | null | undefined = obj[key];
    if (Array.isArray(value)) {
      return value as Array<Object | null>;
    }
    return null;
  }

  static objectField(obj: HostJson, key: string): HostJson | null {
    const value: Object | null | undefined = obj[key];
    if (value !== null && value !== undefined && typeof value === 'object' && !Array.isArray(value)) {
      return value as HostJson;
    }
    return null;
  }
}
