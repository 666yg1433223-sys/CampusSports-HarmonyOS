import { MotionConstants } from '../theme/MotionConstants';

/** 配合起步缓慢的原生曲线，保持长列表首屏的展开速度，不把所有高度压进固定时长。 */
export class ScheduleMotionPolicy {
  public static duration(distance: number): number {
    const validDistance: number = Number.isFinite(distance) ? Math.max(0, distance) : 0;
    const factor: number = Math.sqrt(Math.max(1, validDistance / MotionConstants.SCHEDULE_REFERENCE_DISTANCE));
    return Math.min(MotionConstants.SCHEDULE_MAX_DURATION,
      Math.round(MotionConstants.SCHEDULE_EXPAND_DURATION * factor));
  }
}
