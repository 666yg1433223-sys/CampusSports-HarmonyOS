/**
 * 比赛结果实体（比分与胜者，关联赛程）。
 */
export class MatchResult {
  public id: number = 0;
  public scheduleId: number = 0;
  public scoreA: number | null = null;
  public scoreB: number | null = null;
  public winnerTeamId: number | null = null;
  public recordedAt: string = '';
}
