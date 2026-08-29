import { hilog } from '@kit.PerformanceAnalysisKit';

const LOG_DOMAIN: number = 0x0000;

/**
 * 统一日志工具，业务代码统一走这里，不直接调用 hilog。
 */
export class Logger {
  public static info(tag: string, message: string): void {
    hilog.info(LOG_DOMAIN, tag, '%{public}s', message);
  }

  public static warn(tag: string, message: string): void {
    hilog.warn(LOG_DOMAIN, tag, '%{public}s', message);
  }

  public static error(tag: string, message: string): void {
    hilog.error(LOG_DOMAIN, tag, '%{public}s', message);
  }

  public static debug(tag: string, message: string): void {
    hilog.debug(LOG_DOMAIN, tag, '%{public}s', message);
  }
}