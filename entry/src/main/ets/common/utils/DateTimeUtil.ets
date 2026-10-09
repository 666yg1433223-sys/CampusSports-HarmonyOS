/**
 * 时间工具：统一生成业务与界面使用的时间字符串。
 */
export class DateTimeUtil {
  /** 严格按设备本地时区解析业务分钟时间，拒绝日期溢出。 */
  public static parseLocalMinuteText(value: string): number | null {
    if (!/^\d{4}-\d{2}-\d{2} \d{2}:\d{2}$/.test(value)) {
      return null;
    }
    const year: number = Number(value.substring(0, 4));
    const month: number = Number(value.substring(5, 7));
    const day: number = Number(value.substring(8, 10));
    const hour: number = Number(value.substring(11, 13));
    const minute: number = Number(value.substring(14, 16));
    if (year < 1970 || month < 1 || month > 12 || day < 1 || day > 31 || hour > 23 || minute > 59) {
      return null;
    }
    const date: Date = new Date(year, month - 1, day, hour, minute, 0, 0);
    if (Number.isNaN(date.getTime()) || date.getFullYear() !== year || date.getMonth() !== month - 1 ||
      date.getDate() !== day || date.getHours() !== hour || date.getMinutes() !== minute) {
      return null;
    }
    return date.getTime();
  }

  /**
   * 当前时间，格式 yyyy-MM-dd HH:mm（分钟精度，与《毕设数据字典》一致）。
   */
  public static currentMinuteText(): string {
    const now: Date = new Date();
    const pad = (value: number): string => (value < 10 ? '0' + value : '' + value);
    return `${now.getFullYear()}-${pad(now.getMonth() + 1)}-${pad(now.getDate())} ` +
      `${pad(now.getHours())}:${pad(now.getMinutes())}`;
  }
}
