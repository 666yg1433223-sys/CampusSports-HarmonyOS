import { DateTimeUtil } from './DateTimeUtil';

export class LiveMatchRecord {
  public id: number = 0;
  public ownerId: number = 0;
  public scheduleId: number = 0;
  public matchTime: string = '';
  public identity: string = '';
  public expiresAt: number = 0;
  public stopRequested: boolean = false;
  public ownerAccount: string = '';
  public eventId: number = 0;
  public automatic: boolean = false;
  public dismissed: boolean = false;
  public started: boolean = false;
}

/** 临近开赛后持续展示，不将开赛时间当作真实比赛进度。 */
export class LiveMatchPolicy {
  public static readonly LEAD_MS: number = 30 * 60 * 1000;
  public static readonly MAX_ALIVE_SECONDS: number = 28800;

  public static parseRecord(value: string): LiveMatchRecord | null {
    try {
      const record: LiveMatchRecord = JSON.parse(value) as LiveMatchRecord;
      if (record === null || typeof record !== 'object' || Array.isArray(record) ||
        !Number.isInteger(record.id) || record.id <= 0 || record.id > 2147483647 ||
        !Number.isSafeInteger(record.ownerId) || record.ownerId <= 0 ||
        !Number.isSafeInteger(record.scheduleId) || record.scheduleId <= 0 ||
        !Number.isFinite(record.expiresAt) || record.expiresAt <= 0 ||
        typeof record.matchTime !== 'string' || DateTimeUtil.parseLocalMinuteText(record.matchTime) === null ||
        typeof record.identity !== 'string' || record.identity === '' ||
        (record.stopRequested !== undefined && typeof record.stopRequested !== 'boolean') ||
        (record.ownerAccount !== undefined && typeof record.ownerAccount !== 'string') ||
        (record.eventId !== undefined && (!Number.isSafeInteger(record.eventId) || record.eventId < 0)) ||
        (record.automatic !== undefined && typeof record.automatic !== 'boolean') ||
        (record.dismissed !== undefined && typeof record.dismissed !== 'boolean') ||
        (record.started !== undefined && typeof record.started !== 'boolean')) {
        return null;
      }
      // 兼容没有停止标记的旧版本记录。
      record.stopRequested = record.stopRequested === true;
      record.ownerAccount = record.ownerAccount ?? '';
      record.eventId = record.eventId || Number(record.identity.split('|')[0]) || 0;
      record.automatic = record.automatic === true;
      record.dismissed = record.dismissed === true;
      record.started = record.started !== false;
      return record;
    } catch (_) {
      return null;
    }
  }

  public static canFollow(matchTime: string, status: string, now: number): boolean {
    const start: number | null = DateTimeUtil.parseLocalMinuteText(matchTime);
    return status === 'scheduled' && start !== null && now >= start - LiveMatchPolicy.LEAD_MS;
  }

  public static instanceExpiresAt(now: number): number {
    return now + LiveMatchPolicy.MAX_ALIVE_SECONDS * 1000;
  }

  public static statusText(matchTime: string, now: number): string {
    const start: number | null = DateTimeUtil.parseLocalMinuteText(matchTime);
    return start !== null && now < start ? '待开赛' : '等待成绩';
  }
}
