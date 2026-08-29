/**
 * 字号主题常量（单位 fp）。
 * 取值严格遵循《毕设 UI 风格规范》第二节，页面禁止写死字号。
 */
export class FontConstants {
  /** 页面大标题 */
  static readonly FONT_TITLE_LARGE: number = 20;
  /** Apple 式页面大标题，仅用于本任务涉及页面，避免影响旧页面层级 */
  static readonly FONT_PAGE_LARGE: number = 32;
  /** 页面标题/导航标题 */
  static readonly FONT_TITLE: number = 18;
  /** 卡片标题 */
  static readonly FONT_CARD_TITLE: number = 16;
  /** 正文 */
  static readonly FONT_BODY: number = 14;
  /** 辅助信息/标签 */
  static readonly FONT_AUX: number = 12;
  /** 角标/时间戳 */
  static readonly FONT_SMALL: number = 10;
  static readonly FONT_SECTION: number = 13;
}
