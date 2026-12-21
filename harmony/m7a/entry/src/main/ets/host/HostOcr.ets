import { textRecognition } from '@kit.CoreVisionKit';
import { image } from '@kit.ImageKit';
import { fileIo } from '@kit.CoreFileKit';
import { BusinessError } from '@kit.BasicServicesKit';
import util from '@ohos.util';
import { HostLog } from './HostLog';
import { HostJson } from './HostHttp';

export interface HostOcrRequest {
  path: string | null;
  dataBase64: string | null;
  format: string;
  width: number;
  height: number;
  directionDetection: boolean;
}

class HostOcrLoadedImage {
  pixelMap: image.PixelMap | null = null;
  imageSource: image.ImageSource | null = null;
  fd: number = -1;
  width: number = 0;
  height: number = 0;
}

/**
 * Serialized wrapper around HarmonyOS Core Vision Kit textRecognition.
 *
 * Core Vision Kit runs on-device (offline, scheduled on Kirin NPU where
 * available) and rejects concurrent calls from the same process, so all
 * init/recognize/release operations flow through a single promise chain.
 */
export class HostOcr {
  private filesDir: string = '';
  private initState: string = 'idle'; // idle | ready | failed
  private lastError: string = '';
  private supportedLanguages: string[] = [];
  private callCount: number = 0;
  private errorCount: number = 0;
  private lastElapsedMs: number = 0;
  private lastDecodeMs: number = 0;
  private lastInferMs: number = 0;
  private chain: Promise<void> = Promise.resolve();

  init(filesDir: string): void {
    this.filesDir = HostOcr.normalizePath(filesDir);
  }

  private enqueue<T>(task: () => Promise<T>): Promise<T> {
    const run: Promise<T> = this.chain.then(task, task);
    this.chain = run.then(() => {
    }, () => {
    });
    return run;
  }

  getStatus(): HostJson {
    return {
      'ok': true,
      'engine': 'core_vision_kit',
      'state': this.initState,
      'ready': this.initState === 'ready',
      'supportedLanguages': this.supportedLanguages,
      'callCount': this.callCount,
      'errorCount': this.errorCount,
      'lastElapsedMs': this.lastElapsedMs,
      'lastDecodeMs': this.lastDecodeMs,
      'lastInferMs': this.lastInferMs,
      'lastError': this.lastError
    };
  }

  async ensureReady(): Promise<HostJson> {
    return this.enqueue<HostJson>(async () => {
      return await this.initInternal();
    });
  }

  async release(): Promise<HostJson> {
    return this.enqueue<HostJson>(async () => {
      return await this.releaseInternal();
    });
  }

  shutdown(): void {
    this.release().catch(() => {
      // best effort
    });
  }

  async recognize(req: HostOcrRequest): Promise<HostJson> {
    return this.enqueue<HostJson>(async () => {
      return await this.recognizeInternal(req);
    });
  }

  private static errorMessage(err: Object): string {
    const be: BusinessError = err as BusinessError;
    if (be !== null && be !== undefined && be.code !== undefined) {
      return 'code=' + String(be.code) + ' msg=' + String(be.message ?? '');
    }
    return String(err);
  }

  private static normalizePath(raw: string): string {
    let cleaned: string = raw.trim().replace(/\\/g, '/');
    while (cleaned.indexOf('//') >= 0) {
      cleaned = cleaned.replace('//', '/');
    }
    if (cleaned.length > 1 && cleaned.endsWith('/')) {
      cleaned = cleaned.substring(0, cleaned.length - 1);
    }
    return cleaned;
  }

  private resolveSafePath(rawPath: string): string | null {
    if (this.filesDir.length === 0 || rawPath.length === 0 || rawPath.indexOf('\0') >= 0) {
      return null;
    }
    const normalized: string = HostOcr.normalizePath(rawPath);
    const parts: string[] = normalized.split('/');
    for (let i = 0; i < parts.length; i++) {
      if (parts[i] === '..') {
        return null;
      }
    }
    const prefix: string = this.filesDir + '/';
    if (!normalized.startsWith(prefix)) {
      return null;
    }
    return normalized;
  }

  private async initInternal(): Promise<HostJson> {
    if (this.initState === 'ready') {
      return this.getStatus();
    }
    const startedAt: number = Date.now();
    try {
      const ok: boolean = await textRecognition.init();
      if (!ok) {
        this.initState = 'failed';
        this.lastError = 'textRecognition.init() returned false';
        HostLog.error('ocr', this.lastError);
        return {
          'ok': false,
          'code': 'ocr_init_failed',
          'error': this.lastError,
          'message': this.lastError
        };
      }
      this.initState = 'ready';
      this.lastError = '';
      try {
        this.supportedLanguages = await textRecognition.getSupportedLanguages();
      } catch (langErr) {
        HostLog.warn('ocr', 'getSupportedLanguages failed: ' + HostOcr.errorMessage(langErr as Object));
      }
      const elapsed: number = Date.now() - startedAt;
      HostLog.info('ocr', 'CoreVisionKit initialized in ' + elapsed + 'ms langs=' + this.supportedLanguages.join(','));
      const status: HostJson = this.getStatus();
      status['initMs'] = elapsed;
      return status;
    } catch (err) {
      this.initState = 'failed';
      this.lastError = HostOcr.errorMessage(err as Object);
      HostLog.error('ocr', 'init exception: ' + this.lastError);
      return {
        'ok': false,
        'code': 'ocr_init_failed',
        'error': this.lastError,
        'message': this.lastError
      };
    }
  }

  private async releaseInternal(): Promise<HostJson> {
    if (this.initState !== 'ready') {
      this.initState = 'idle';
      return { 'ok': true, 'released': false };
    }
    try {
      await textRecognition.release();
      this.initState = 'idle';
      HostLog.info('ocr', 'CoreVisionKit released');
      return { 'ok': true, 'released': true };
    } catch (err) {
      const msg: string = HostOcr.errorMessage(err as Object);
      this.initState = 'idle';
      this.lastError = msg;
      HostLog.warn('ocr', 'release failed: ' + msg);
      return { 'ok': false, 'code': 'ocr_release_failed', 'error': msg, 'message': msg };
    }
  }

  private static readExactFile(path: string, expectedBytes: number): ArrayBuffer {
    let stat: fileIo.Stat;
    try {
      stat = fileIo.statSync(path);
    } catch (err) {
      throw new Error('stat rgba file failed: ' + HostOcr.errorMessage(err as Object));
    }
    if (stat.size < expectedBytes) {
      throw new Error('rgba file too small: ' + stat.size + ' < ' + expectedBytes);
    }
    let file: fileIo.File;
    try {
      file = fileIo.openSync(path, fileIo.OpenMode.READ_ONLY);
    } catch (err) {
      throw new Error('open rgba file failed: ' + HostOcr.errorMessage(err as Object));
    }
    try {
      const buf: ArrayBuffer = new ArrayBuffer(expectedBytes);
      let offset: number = 0;
      while (offset < expectedBytes) {
        let readLen: number;
        try {
          readLen = fileIo.readSync(file.fd, buf, { offset: offset, length: expectedBytes - offset });
        } catch (err) {
          throw new Error('read rgba file failed: ' + HostOcr.errorMessage(err as Object));
        }
        if (readLen <= 0) {
          throw new Error('short read on rgba file at ' + offset + '/' + expectedBytes);
        }
        offset += readLen;
      }
      return buf;
    } finally {
      try {
        fileIo.closeSync(file.fd);
      } catch (closeErr) {
        // ignore
      }
    }
  }

  private async loadImage(req: HostOcrRequest): Promise<HostOcrLoadedImage> {
    const loaded: HostOcrLoadedImage = new HostOcrLoadedImage();
    const fmt: string = req.format;
    if (req.dataBase64 !== null && req.dataBase64.length > 0) {
      let bytes: Uint8Array;
      try {
        const helper: util.Base64Helper = new util.Base64Helper();
        bytes = helper.decodeSync(req.dataBase64);
      } catch (err) {
        throw new Error('invalid base64 image: ' + HostOcr.errorMessage(err as Object));
      }
      const copy: ArrayBuffer = new ArrayBuffer(bytes.byteLength);
      new Uint8Array(copy).set(bytes);
      if (fmt === 'rgba') {
        const w: number = Math.floor(req.width);
        const h: number = Math.floor(req.height);
        if (w <= 0 || h <= 0 || copy.byteLength < w * h * 4) {
          throw new Error('invalid rgba dimensions or buffer length');
        }
        try {
          loaded.pixelMap = image.createPixelMapFromPixelsSync(copy, {
            size: { width: w, height: h },
            srcPixelFormat: image.PixelMapFormat.RGBA_8888,
            pixelFormat: image.PixelMapFormat.RGBA_8888,
            alphaType: image.AlphaType.OPAQUE,
            editable: false
          });
        } catch (err) {
          throw new Error('createPixelMapFromPixelsSync failed: ' + HostOcr.errorMessage(err as Object));
        }
        loaded.width = w;
        loaded.height = h;
        return loaded;
      }
      const source: image.ImageSource = image.createImageSource(copy);
      loaded.imageSource = source;
      const pm: image.PixelMap = await source.createPixelMap({
        desiredPixelFormat: image.PixelMapFormat.RGBA_8888
      });
      loaded.pixelMap = pm;
      const info: image.ImageInfo = await pm.getImageInfo();
      loaded.width = info.size.width;
      loaded.height = info.size.height;
      return loaded;
    }

    if (req.path === null || req.path.length === 0) {
      throw new Error('missing path or dataBase64');
    }
    const safePath: string | null = this.resolveSafePath(req.path);
    if (safePath === null) {
      throw new Error('path outside app filesDir or invalid');
    }
    if (fmt === 'rgba') {
      const w: number = Math.floor(req.width);
      const h: number = Math.floor(req.height);
      if (w <= 0 || h <= 0) {
        throw new Error('rgba format requires positive width and height');
      }
      const buf: ArrayBuffer = HostOcr.readExactFile(safePath, w * h * 4);
      try {
        loaded.pixelMap = image.createPixelMapFromPixelsSync(buf, {
          size: { width: w, height: h },
          srcPixelFormat: image.PixelMapFormat.RGBA_8888,
          pixelFormat: image.PixelMapFormat.RGBA_8888,
          alphaType: image.AlphaType.OPAQUE,
          editable: false
        });
      } catch (err) {
        throw new Error('createPixelMapFromPixelsSync failed: ' + HostOcr.errorMessage(err as Object));
      }
      loaded.width = w;
      loaded.height = h;
      return loaded;
    }

    let file: fileIo.File;
    try {
      file = fileIo.openSync(safePath, fileIo.OpenMode.READ_ONLY);
    } catch (err) {
      throw new Error('open image file failed: ' + HostOcr.errorMessage(err as Object));
    }
    loaded.fd = file.fd;
    const source: image.ImageSource = image.createImageSource(file.fd);
    loaded.imageSource = source;
    const pm: image.PixelMap = await source.createPixelMap({
      desiredPixelFormat: image.PixelMapFormat.RGBA_8888
    });
    loaded.pixelMap = pm;
    const info: image.ImageInfo = await pm.getImageInfo();
    loaded.width = info.size.width;
    loaded.height = info.size.height;
    return loaded;
  }

  private static disposeLoaded(loaded: HostOcrLoadedImage): void {
    if (loaded.pixelMap !== null) {
      try {
        loaded.pixelMap.release().catch(() => {
        });
      } catch (err) {
        // ignore
      }
      loaded.pixelMap = null;
    }
    if (loaded.imageSource !== null) {
      try {
        loaded.imageSource.release().catch(() => {
        });
      } catch (err) {
        // ignore
      }
      loaded.imageSource = null;
    }
    if (loaded.fd >= 0) {
      try {
        fileIo.closeSync(loaded.fd);
      } catch (err) {
        // ignore
      }
      loaded.fd = -1;
    }
  }

  private static pointsToBox(points: Array<textRecognition.PixelPoint> | undefined, w: number, h: number): Array<Array<number>> {
    if (points !== undefined && points.length >= 4) {
      const box: Array<Array<number>> = [];
      for (let i = 0; i < 4; i++) {
        box.push([points[i].x, points[i].y]);
      }
      return box;
    }
    return [[0, 0], [w, 0], [w, h], [0, h]];
  }

  private async recognizeInternal(req: HostOcrRequest): Promise<HostJson> {
    const totalStart: number = Date.now();
    if (this.initState !== 'ready') {
      const initRes: HostJson = await this.initInternal();
      if (initRes['ok'] !== true) {
        this.errorCount++;
        return initRes;
      }
    }
    let loaded: HostOcrLoadedImage = new HostOcrLoadedImage();
    try {
      const decodeStart: number = Date.now();
      loaded = await this.loadImage(req);
      const decodeMs: number = Date.now() - decodeStart;
      if (loaded.pixelMap === null) {
        throw new Error('failed to create PixelMap');
      }
      if (loaded.width <= 100 || loaded.height <= 100 || loaded.width >= 10000 || loaded.height >= 15210) {
        this.errorCount++;
        const msg: string = 'image size out of CoreVisionKit range (must be 100<w<10000 and 100<h<15210): ' +
          loaded.width + 'x' + loaded.height;
        this.lastError = msg;
        return {
          'ok': false,
          'code': 'ocr_invalid_size',
          'error': msg,
          'message': msg,
          'width': loaded.width,
          'height': loaded.height
        };
      }
      const visionInfo: textRecognition.VisionInfo = {
        pixelMap: loaded.pixelMap
      };
      const cfg: textRecognition.TextRecognitionConfiguration = {
        isDirectionDetectionSupported: req.directionDetection
      };
      const inferStart: number = Date.now();
      const result: textRecognition.TextRecognitionResult = await textRecognition.recognizeText(visionInfo, cfg);
      const inferMs: number = Date.now() - inferStart;
      const totalMs: number = Date.now() - totalStart;

      const linesOut: Array<HostJson> = [];
      const blocks: Array<textRecognition.TextBlock> = result.blocks ?? [];
      for (let bi = 0; bi < blocks.length; bi++) {
        const lines: Array<textRecognition.TextLine> = blocks[bi].lines ?? [];
        for (let li = 0; li < lines.length; li++) {
          const line: textRecognition.TextLine = lines[li];
          const txt: string = (line.value ?? '').trim();
          if (txt.length === 0) {
            continue;
          }
          const item: HostJson = {
            'txt': txt,
            'box': HostOcr.pointsToBox(line.cornerPoints, loaded.width, loaded.height),
            'blockIndex': bi
          };
          linesOut.push(item);
        }
      }

      this.callCount++;
      this.lastElapsedMs = totalMs;
      this.lastDecodeMs = decodeMs;
      this.lastInferMs = inferMs;
      this.lastError = '';
      HostLog.info('ocr', 'ok ' + loaded.width + 'x' + loaded.height + ' lines=' + linesOut.length +
        ' decode=' + decodeMs + 'ms infer=' + inferMs + 'ms total=' + totalMs + 'ms');
      return {
        'ok': true,
        'engine': 'core_vision_kit',
        'elapsedMs': totalMs,
        'decodeMs': decodeMs,
        'inferMs': inferMs,
        'width': loaded.width,
        'height': loaded.height,
        'value': result.value ?? '',
        'lines': linesOut
      };
    } catch (err) {
      this.errorCount++;
      const msg: string = HostOcr.errorMessage(err as Object);
      this.lastError = msg;
      HostLog.error('ocr', 'recognize failed: ' + msg);
      return {
        'ok': false,
        'code': 'ocr_failed',
        'error': msg,
        'message': msg
      };
    } finally {
      HostOcr.disposeLoaded(loaded);
    }
  }
}
