/**
 * 时间工具：统一生成业务与界面使用的时间字符串。
 */
export class DateTimeUtil {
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
