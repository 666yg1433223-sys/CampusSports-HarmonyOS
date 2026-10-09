/** 交互动效主题常量，单位 ms。 */
export class MotionConstants {
  static readonly FAST: number = 120;
  static readonly STANDARD: number = 180;
  static readonly PAGE: number = 260;
  static readonly PRESS_SCALE: number = 0.98;
  /** 展开、收起和内容高度变化共用的弹簧参数。 */
  static readonly EXPAND_RESPONSE: number = 0.347;
  static readonly EXPAND_DAMPING: number = 0.99;
  /** 多轮赛程由同一次原生动画驱动完整卡片、轮次和箭头。 */
  static readonly SCHEDULE_EXPAND_DURATION: number = 420;
  static readonly SCHEDULE_REFERENCE_DISTANCE: number = 200;
  static readonly SCHEDULE_MAX_DURATION: number = 2400;
  static readonly SCHEDULE_EXPAND_EASING: string = 'cubic-bezier(0.33, 0, 0.67, 1)';
  /** 忽略测量舍入造成的极小高度变化，单位 vp。 */
  static readonly MEASURE_TOLERANCE: number = 0.25;
}
