/**
 * 赛程/对阵安排实体（比分与胜者在 MatchResult）。
 */
export class Schedule {
  public static readonly STATUS_PENDING: string = 'pending';
  public static readonly STATUS_SCHEDULED: string = 'scheduled';
  public static readonly STATUS_FINISHED: string = 'finished';

  public id: number = 0;
  public eventId: number = 0;
  public eventItemId: number | null = null;
  public round: number = 1;
  public teamAId: number | null = null;
  public teamBId: number | null = null;
  public venueId: number | null = null;
  public matchTime: string = '';
  public status: string = Schedule.STATUS_PENDING;
}
