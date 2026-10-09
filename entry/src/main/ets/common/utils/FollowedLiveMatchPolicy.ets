import { DateTimeUtil } from './DateTimeUtil';
import { LiveMatchPolicy } from './LiveMatchPolicy';
import { Schedule } from '../../model/Schedule';

/** 同一赛事只呈现一组清晰对阵；开赛前 30 分钟加入，直至真实完赛。 */
export class FollowedLiveMatchPolicy {
  public static eligible(schedules: Array<Schedule>, now: number): Array<Schedule> {
    const matches: Array<Schedule> = schedules.filter((schedule: Schedule): boolean =>
      schedule.eventItemId !== null && schedule.teamAId !== null && schedule.teamBId !== null &&
      schedule.teamAId !== schedule.teamBId &&
      LiveMatchPolicy.canFollow(schedule.matchTime, schedule.status, now));
    matches.sort((first: Schedule, second: Schedule): number => {
      const firstTime: number = DateTimeUtil.parseLocalMinuteText(first.matchTime) ?? 0;
      const secondTime: number = DateTimeUtil.parseLocalMinuteText(second.matchTime) ?? 0;
      const firstStarted: boolean = firstTime <= now;
      const secondStarted: boolean = secondTime <= now;
      if (firstStarted !== secondStarted) {
        return firstStarted ? -1 : 1;
      }
      // 开赛后的场次按时间先后；尚未开赛时优先最近一场，ID 保证稳定顺序。
      return firstTime !== secondTime ? firstTime - secondTime : first.id - second.id;
    });
    return matches;
  }
}
