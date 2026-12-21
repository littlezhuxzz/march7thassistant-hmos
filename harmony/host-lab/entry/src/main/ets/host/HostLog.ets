import { hilog } from '@kit.PerformanceAnalysisKit';
import fs from '@ohos.file.fs';
import { HostConfig } from './HostConfig';

/**
 * Tiny logging facility: hilog + in-memory ring buffer (served by GET /logs)
 * + append-only app file (filesDir/host.log) for post-mortem evidence.
 */
export class HostLog {
  private static logPath: string = '';
  private static lines: string[] = [];
  private static fileBytes: number = 0;
  private static ready: boolean = false;

  static init(filesDir: string): void {
    if (HostLog.ready) {
      return;
    }
    HostLog.logPath = filesDir + '/host.log';
    HostLog.ready = true;
    try {
      const stat: fs.Stat = fs.statSync(HostLog.logPath);
      HostLog.fileBytes = stat.size;
      if (stat.size > HostConfig.LOG_FILE_MAX_BYTES) {
        fs.unlinkSync(HostLog.logPath);
        HostLog.fileBytes = 0;
      }
    } catch (err) {
      // The log file does not exist yet.
    }
  }

  static info(tag: string, message: string): void {
    HostLog.write('I', tag, message);
  }

  static warn(tag: string, message: string): void {
    HostLog.write('W', tag, message);
  }

  static error(tag: string, message: string): void {
    HostLog.write('E', tag, message);
  }

  static write(level: string, tag: string, message: string): void {
    const line: string = '[' + new Date().toISOString() + '] ' + level + ' ' + tag + ': ' + message;
    HostLog.lines.push(line);
    if (HostLog.lines.length > HostConfig.LOG_MAX_LINES) {
      HostLog.lines.splice(0, HostLog.lines.length - HostConfig.LOG_MAX_LINES);
    }
    if (level === 'E') {
      hilog.error(0x0000, 'M7AHost', '%{public}s', line);
    } else if (level === 'W') {
      hilog.warn(0x0000, 'M7AHost', '%{public}s', line);
    } else {
      hilog.info(0x0000, 'M7AHost', '%{public}s', line);
    }
    HostLog.appendFile(line);
  }

  private static appendFile(line: string): void {
    if (HostLog.logPath.length === 0) {
      return;
    }
    try {
      if (HostLog.fileBytes > HostConfig.LOG_FILE_MAX_BYTES) {
        fs.unlinkSync(HostLog.logPath);
        HostLog.fileBytes = 0;
      }
      const file: fs.File = fs.openSync(HostLog.logPath,
        fs.OpenMode.CREATE | fs.OpenMode.READ_WRITE | fs.OpenMode.APPEND);
      fs.writeSync(file.fd, line + '\n');
      fs.closeSync(file);
      HostLog.fileBytes += line.length + 1;
    } catch (err) {
      // Never let logging break request handling.
    }
  }

  static recent(tail: number): string {
    let count: number = tail;
    if (!Number.isFinite(count) || count <= 0) {
      count = 200;
    }
    if (count > HostConfig.LOG_MAX_LINES) {
      count = HostConfig.LOG_MAX_LINES;
    }
    const total: number = HostLog.lines.length;
    const start: number = Math.max(0, total - count);
    let out: string = '';
    for (let i = start; i < total; i++) {
      out += HostLog.lines[i] + '\n';
    }
    return out;
  }
}
