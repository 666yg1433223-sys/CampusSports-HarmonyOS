/**
 * 间距、圆角、阴影主题常量（单位 vp）。
 * 分组表面使用一致的圆角，保留现有控件高度与响应式尺寸。
 */
export class SpacingConstants {
  /** 页面左右边距 */
  static readonly SPACE_PAGE: number = 16;
  /** 卡片之间间距 */
  static readonly SPACE_CARD: number = 12;
  /** 卡片内边距 */
  static readonly SPACE_CARD_PADDING: number = 16;
  /** 元素之间间距 */
  static readonly SPACE_ITEM: number = 8;
  /** 分组/区块间距 */
  static readonly SPACE_GROUP: number = 24;
  /** 描边宽度 */
  static readonly LINE_WIDTH: number = 1;

  /** 卡片圆角 */
  static readonly RADIUS_CARD: number = 20;
  /** 按钮圆角 */
  static readonly RADIUS_BUTTON: number = 16;
  /** 输入框圆角 */
  static readonly RADIUS_INPUT: number = 16;
  /** 主按钮胶囊圆角（规格：主按钮可用 24） */
  static readonly RADIUS_CAPSULE: number = 24;
  /** 底部弹层圆角 */
  static readonly RADIUS_SHEET: number = 24;
  static readonly RADIUS_GROUP: number = 20;
  static readonly RADIUS_CONTROL: number = 12;
  static readonly SPACE_TITLE: number = 28;
  /** 登录页 Logo 尺寸 */
  static readonly LOGO_SIZE: number = 56;
  /** 登录页 Logo 圆角（LOGO_SIZE 的一半，形成圆形） */
  static readonly RADIUS_LOGO: number = 28;
  /** 输入框高度 */
  static readonly HEIGHT_INPUT: number = 48;
  /** 主按钮高度 */
  static readonly HEIGHT_BUTTON: number = 48;
  /** 状态标签高度 */
  static readonly HEIGHT_TAG: number = 24;
  /** 筛选/小按钮高度 */
  static readonly HEIGHT_FILTER: number = 32;
  /** 说明输入框高度 */
  static readonly HEIGHT_TEXTAREA: number = 96;
  /** 日期滚轮高度 */
  static readonly HEIGHT_DATE_PICKER: number = 220;
  /** 时间滚轮高度 */
  static readonly HEIGHT_TIME_PICKER: number = 180;
  /** 底部 Tab 栏高度 */
  static readonly TAB_BAR_HEIGHT: number = 56;
  /** 导航图标统一画布尺寸 */
  static readonly NAV_ICON_SIZE: number = 22;
  /** 宽屏内容区最大宽度（平板/折叠屏居中，避免拉伸过长） */
  static readonly LAYOUT_MAX_WIDTH: number = 840;
  /** 宽屏侧边栏宽度 */
  static readonly SIDEBAR_WIDTH: number = 200;
  /** 资料表单标签列宽度 */
  static readonly LABEL_WIDTH: number = 72;
  /** 空态内容限宽，长说明保持居中并自动换行 */
  static readonly STATE_CONTENT_MAX_WIDTH: number = 400;
  /** 空态系统符号尺寸 */
  static readonly EMPTY_ICON_SIZE: number = 48;
  /** 加载进度尺寸 */
  static readonly LOADING_SIZE: number = 32;

  /** 卡片轻阴影：横向偏移 */
  static readonly SHADOW_CARD_OFFSET_X: number = 0;
  /** 卡片轻阴影：纵向偏移 */
  static readonly SHADOW_CARD_OFFSET_Y: number = 2;
  /** 卡片轻阴影：模糊半径 */
  static readonly SHADOW_CARD_RADIUS: number = 8;
  /** 卡片轻阴影：通过表面色区分层级，降低阴影存在感 */
  static readonly SHADOW_CARD_COLOR: string = 'rgba(0, 0, 0, 0.04)';
}
