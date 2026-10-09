/**
 * 颜色主题常量。
 * 基础表面与文字使用系统语义色，业务状态保留独立含义。
 */
export class ColorConstants {
  /** 主色：按钮、选中态、链接 */
  static readonly PRIMARY: Resource = $r('sys.color.ohos_id_color_emphasize');
  // Live View Kit 的系统胶囊只接受 #ARGB 字符串，保留现有胶囊配色。
  static readonly LIVE_CAPSULE_BACKGROUND: string = '#FF0A7AFF';
  /** 主色按下/深色场景 */
  static readonly PRIMARY_DARK: Resource = $r('app.color.primary_dark');
  /** 已通过、进行中、成功提示 */
  static readonly SUCCESS: string = '#22A878';
  /** 待审核、即将截止 */
  static readonly WARNING: string = '#FF9F0A';
  /** 驳回、冲突、报错 */
  static readonly DANGER: string = '#FF3B30';
  /** 主色按钮/徽标上的文字（深浅色均保持白色） */
  static readonly TEXT_ON_PRIMARY: string = '#FFFFFF';
  /** 页面背景，随当前窗口深浅色切换 */
  static readonly BG_PAGE: Resource = $r('sys.color.ohos_id_color_sub_background');
  /** 分组卡片表面，与页面背景形成层级 */
  static readonly BG_CARD: Resource = $r('sys.color.ohos_id_color_list_card_bg');
  /** 次级表面：输入、标签、分段控制和列表内部层级 */
  static readonly BG_SECONDARY: Resource = $r('sys.color.ohos_id_color_button_normal');
  /** 主文字 */
  static readonly TEXT_MAIN: Resource = $r('sys.color.ohos_id_color_primary');
  /** 次要文字 */
  static readonly TEXT_SUB: Resource = $r('sys.color.ohos_id_color_secondary');
  /** 占位/弱提示 */
  static readonly TEXT_WEAK: Resource = $r('sys.color.ohos_id_color_tertiary');
  /** 分割线/描边 */
  static readonly LINE: Resource = $r('sys.color.ohos_id_color_list_separator');
  /** 毛玻璃底色（base 白 80%，dark 黑 70%） */
  static readonly GLASS: Resource = $r('app.color.glass');
}
