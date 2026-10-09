/** 刷新与排序时保留用户的展开选择，包括主动收起全部分组。 */
export class ScheduleGroupExpansion {
  public static reconcile(keys: Array<string>, knownKeys: Array<string>, expandedKeys: Array<string>,
    preferredKey: string): Array<string> {
    const retained: Array<string> = expandedKeys.filter((key: string): boolean => keys.includes(key));
    if (keys.some((key: string): boolean => knownKeys.includes(key))) {
      return retained;
    }
    return keys.includes(preferredKey) ? [preferredKey] : [];
  }

  public static toggle(expandedKeys: Array<string>, key: string): Array<string> {
    return expandedKeys.includes(key) ? expandedKeys.filter((item: string): boolean => item !== key) :
      expandedKeys.concat([key]);
  }

  /** 标准日期字符串可直接比较；优先今天，其次最近未来，最后最近过去。 */
  public static preferredDate(dates: Array<string>, today: string): string {
    const ordered: Array<string> = dates.filter((date: string): boolean => /^\d{4}-\d{2}-\d{2}$/.test(date));
    ordered.sort();
    const upcoming: string | undefined = ordered.find((date: string): boolean => date >= today);
    return upcoming !== undefined ? upcoming : (ordered.length > 0 ? ordered[ordered.length - 1] :
      (dates.length > 0 ? dates[0] : ''));
  }
}
