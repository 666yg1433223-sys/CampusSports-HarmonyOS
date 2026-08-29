/**
 * 颜色主题常量。
 * 取值严格遵循《毕设 UI 风格规范》第二节，页面禁止写死颜色。
 */
export class ColorConstants {
  /** 主色：按钮、选中态、链接 */
  static readonly PRIMARY: Resource = $r('app.color.primary');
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
  /** 页面背景（base/dark 资源限定词自动切换） */
  static readonly BG_PAGE: Resource = $r('app.color.bg_page');
  /** 卡片背景（base/dark 资源限定词自动切换） */
  static readonly BG_CARD: Resource = $r('app.color.bg_card');
  /** 次级表面：输入、标签、分段控制和列表内部层级 */
  static readonly BG_SECONDARY: Resource = $r('app.color.bg_secondary');
  /** 主文字（base/dark 资源限定词自动切换） */
  static readonly TEXT_MAIN: Resource = $r('app.color.text_main');
  /** 次要文字（base/dark 资源限定词自动切换） */
  static readonly TEXT_SUB: Resource = $r('app.color.text_sub');
  /** 占位/弱提示（base/dark 资源限定词自动切换） */
  static readonly TEXT_WEAK: Resource = $r('app.color.text_weak');
  /** 分割线/描边（base/dark 资源限定词自动切换） */
  static readonly LINE: Resource = $r('app.color.line');
  /** 毛玻璃底色（base 白 80%，dark 黑 70%） */
  static readonly GLASS: Resource = $r('app.color.glass');
}
