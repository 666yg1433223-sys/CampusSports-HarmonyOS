import { Schedule } from '../../model/Schedule';
import { DateTimeUtil } from './DateTimeUtil';
import { LiveMatchPolicy } from './LiveMatchPolicy';

/** 保持临近开赛入口可发现，已开赛后等待真实完赛状态。 */
export class ScheduleFollowPresentation {
  public static showEntry(status: string, followed: boolean): boolean {
    return followed || status !== Schedule.STATUS_FINISHED;
  }

  public static canStart(matchTime: string, status: string, hasOpponents: boolean, now: number): boolean {
    return hasOpponents && LiveMatchPolicy.canFollow(matchTime, status, now);
  }

  public static hint(matchTime: string, status: string, hasOpponents: boolean,
    followed: boolean, now: number): string {
    if (followed) {
      return '实况窗已开启，可随时关闭';
    }
    if (status === Schedule.STATUS_FINISHED) {
      return '比赛已完赛';
    }
    const start: number | null = DateTimeUtil.parseLocalMinuteText(matchTime);
    if (start === null) {
      return '赛程时间确定后可开启';
    }
    if (status !== Schedule.STATUS_SCHEDULED || !hasOpponents) {
      return '对阵确定后可开启';
    }
    if (now < start - LiveMatchPolicy.LEAD_MS) {
      return '开赛前30分钟可开启';
    }
    return '在实况窗查看对阵与比分';
  }
}
