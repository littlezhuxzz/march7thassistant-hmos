/**
 * M7A Host Lab configuration.
 *
 * Dev-only fixed token: documented in harmony/HOST-PROTOCOL.md.
 * The server binds to 127.0.0.1 only, so the token is a guard against other
 * local apps, not a network secret.
 */
export class HostConfig {
  static readonly HOST_VERSION: string = '0.1.0';
  static readonly HOST_NAME: string = 'm7a-host-lab';

  static readonly BIND_ADDRESS: string = '127.0.0.1';
  static readonly PORT: number = 17891;
  static readonly TOKEN: string = 'm7a-hostlab-dev-token-20261220';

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
