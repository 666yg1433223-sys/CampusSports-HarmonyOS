/** 桌面公共概览的局部样式；背板和外缘裁剪交由卡片宿主负责。 */
export class WidgetCardTheme {
  static readonly PADDING: number = 12;
  static readonly GAP: number = 4;
  static readonly METRIC_GAP: number = 1;
  static readonly TITLE_SIZE: number = 12;
  static readonly TITLE_ICON_SIZE: number = 14;
  static readonly TITLE_HEIGHT: number = 18;
  static readonly LABEL_SIZE: number = 11;
  static readonly VALUE_SIZE: number = 22;
  static readonly EMPHASIS_SIZE: number = 26;
  static readonly MIN_VALUE_SIZE: number = 16;
  static readonly TIME_SIZE: number = 10;
  static readonly EVENT_TITLE_SIZE: number = 17;
  static readonly EVENT_TITLE_MIN_SIZE: number = 14;
  static readonly EVENT_STATUS_SIZE: number = 12;
  static readonly EVENT_DATE_SIZE: number = 11;
  static readonly PRIMARY: Resource = $r('sys.color.ohos_fa_text_primary');
  static readonly SECONDARY: Resource = $r('sys.color.ohos_fa_text_secondary');
  static readonly EMPHASIS: Resource = $r('sys.color.brand');
}
