import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { util } from '@kit.ArkTS';

/**
 * M7A Host Lab configuration.
 *
 * Both loopback servers (HostServer :17891 and Python ControlServer :17892)
 * use per-launch cryptographically random tokens generated in-process so
 * other apps on the device cannot call them with a hardcoded secret.
 */
export class HostConfig {
  private static generateSessionToken(): string {
    if (canIUse('SystemCapability.Security.CryptoFramework')) {
      try {
        const rand: cryptoFramework.Random = cryptoFramework.createRandom();
        const blob: cryptoFramework.DataBlob = rand.generateRandomSync(24);
        const bytes: Uint8Array = blob.data;
        let hex: string = '';
        for (let i = 0; i < bytes.length; i++) {
          hex += bytes[i].toString(16).padStart(2, '0');
        }
        if (hex.length >= 32) {
          return hex;
        }
      } catch (_err) {
        // Fallback to CSPRNG UUIDv4 from ArkTS stdlib.
      }
    }
    try {
      return util.generateRandomUUID(true).replace(/-/g, '') + util.generateRandomUUID(true).replace(/-/g, '');
    } catch (_err) {
      return '';
    }
  }

  static readonly HOST_VERSION: string = '0.1.0';
  static readonly HOST_NAME: string = 'm7a-host-lab';

  static readonly BIND_ADDRESS: string = '127.0.0.1';
  static readonly PORT: number = 17891;
  static readonly TOKEN: string = HostConfig.generateSessionToken();
  static readonly CONTROL_TOKEN: string = HostConfig.generateSessionToken();

  static readonly TARGET_URL: string = 'https://sr.mihoyo.com/cloud/';
  static readonly ALLOWED_URL_PREFIX: string = 'https://sr.mihoyo.com/';
  static readonly SCRIPT_RULE: string = 'https://sr.mihoyo.com';
  static readonly OFFICIAL_HOST: string = 'sr.mihoyo.com';

  static readonly MAX_HTTP_BODY_BYTES: number = 4 * 1024 * 1024;
  static readonly MAX_HEADER_BYTES: number = 64 * 1024;
  static readonly KEEP_ALIVE_IDLE_MS: number = 30000;
  static readonly REQUEST_TIMEOUT_MS: number = 20000;

  static readonly EVAL_TIMEOUT_MS: number = 15000;
  static readonly CAPTURE_TIMEOUT_MS: number = 12000;
  static readonly EVAL_POLL_MS: number = 50;

  static readonly LOG_MAX_LINES: number = 600;
  static readonly LOG_FILE_MAX_BYTES: number = 2 * 1024 * 1024;
  static readonly MAX_CAPTURE_PENDING: number = 8;
}
