import { http } from '@kit.NetworkKit';
import fs from '@ohos.file.fs';

const REDEMPTION_URLS: string[] = [
  'https://m7a.top/assets/config/redemption_codes.json',
  'https://github.kotori.top/https://m7a.top/assets/config/redemption_codes.json',
  'https://raw.githubusercontent.com/moesnow/March7thAssistant/refs/heads/main/assets/config/redemption_codes.json'
];

interface RawRedemptionEntry {
  code?: string;
  server?: string;
  expires_at?: string | null;
}

export interface RedemptionFetchOutcome {
  ok: boolean;
  codes: string[];
  bundled: boolean;
  error: string;
}

function parseValidCodes(jsonText: string, server: string = 'cn'): string[] {
  const parsed = JSON.parse(jsonText) as RawRedemptionEntry[];
  if (!Array.isArray(parsed)) {
    throw new Error('not array');
  }
  const nowMs = Date.now();
  const out: string[] = [];
  for (let i = 0; i < parsed.length; i++) {
    const entry = parsed[i];
    if (entry === null || typeof entry !== 'object') {
      continue;
    }
    if (entry.server !== server || typeof entry.code !== 'string' || entry.code.length === 0) {
      continue;
    }
    const exp = entry.expires_at;
    if (exp === undefined || exp === null) {
      if (out.indexOf(entry.code) < 0) {
        out.push(entry.code);
      }
    } else if (typeof exp === 'string' && exp.length > 0) {
      let normalized = exp;
      if (normalized.indexOf('Z') < 0 && normalized.indexOf('+') < 0 && normalized.indexOf('T') > 0) {
        normalized = normalized + 'Z';
      }
      const ts = Date.parse(normalized);
      if (!Number.isNaN(ts) && ts > nowMs) {
        if (out.indexOf(entry.code) < 0) {
          out.push(entry.code);
        }
      }
    }
  }
  return out;
}

async function fetchOneUrl(url: string): Promise<string[]> {
  let req: http.HttpRequest;
  try {
    req = http.createHttp();
  } catch (err) {
    throw new Error('createHttp failed: ' + String(err));
  }
  try {
    let resp: http.HttpResponse;
    try {
      resp = await req.request(url, {
        method: http.RequestMethod.GET,
        expectDataType: http.HttpDataType.STRING,
        connectTimeout: 5000,
        readTimeout: 7000,
        header: {
          'Accept': 'application/json',
          'User-Agent': 'March7thAssistant-HarmonyOS'
        },
        usingCache: false
      });
    } catch (err) {
      throw new Error('request failed: ' + String(err));
    }
    if (resp.responseCode !== 200) {
      throw new Error('HTTP ' + resp.responseCode.toString());
    }
    const text = typeof resp.result === 'string' ? resp.result as string : '';
    if (text.length === 0 || text.length > 512 * 1024) {
      throw new Error('invalid body');
    }
    return parseValidCodes(text, 'cn');
  } finally {
    req.destroy();
  }
}

function readBundledCodes(filesDir: string): string[] {
  const path = filesDir + '/python/app/repo/assets/config/redemption_codes.json';
  let exists = false;
  try {
    exists = fs.accessSync(path);
  } catch (err) {
    throw new Error('bundled list access failed: ' + String(err));
  }
  if (!exists) {
    throw new Error('bundled list missing');
  }
  let text: string;
  try {
    text = fs.readTextSync(path);
  } catch (err) {
    throw new Error('bundled list read failed: ' + String(err));
  }
  return parseValidCodes(text, 'cn');
}

export async function fetchLatestRedemptionCodes(filesDir: string): Promise<RedemptionFetchOutcome> {
  for (let i = 0; i < REDEMPTION_URLS.length; i++) {
    try {
      const codes = await fetchOneUrl(REDEMPTION_URLS[i]);
      return {
        ok: true,
        codes: codes,
        bundled: false,
        error: ''
      };
    } catch (err) {
      // try next mirror
    }
  }
  try {
    const fallback = readBundledCodes(filesDir);
    return {
      ok: true,
      codes: fallback,
      bundled: true,
      error: ''
    };
  } catch (err) {
    return {
      ok: false,
      codes: [],
      bundled: false,
      error: String(err)
    };
  }
}
