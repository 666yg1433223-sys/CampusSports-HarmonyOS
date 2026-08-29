/**
 * 应用级常量：版本号、隐藏入口触发次数等。
 */
export class AppConstants {
  /** 应用版本号（登录页/我的页底部弱文字展示） */
  static readonly VERSION: string = 'v1.0.0';
  /** 管理员在我的页底部版本号连续点击次数，达到后显示测试数据入口 */
  static readonly TEST_ENTRY_TAP_COUNT: number = 5;
}
