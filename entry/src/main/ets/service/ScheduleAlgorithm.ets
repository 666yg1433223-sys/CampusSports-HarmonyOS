/**
 * 单淘汰赛程编排算法（纯函数）。
 *
 * 设计思路：
 * 1. 轮次：ceil(log2(队伍数))，用“容量翻倍直到不小于队伍数”的整数循环实现，避免浮点误差。
 * 2. 对阵：非 2 的幂时，把轮空名额给输入顺序最靠前的队伍（等价于“种子优先轮空”），
 *    其余队伍按输入顺序两两配对；后续轮次先生成空位，待结果录入后填充。
 * 3. 排期：按轮次分时间窗口——可用时间段按“日期+开始时间”升序分组，
 *    第 1 轮用最早的时间窗口、第 2 轮用其后窗口，依此类推；每轮内部贪心挑选
 *    “场地+时间段”，同一场地同一时段、同一队伍同一时段互斥。窗口内排不开的
 *    比赛进入 unscheduled 并给出“可用时间段不足，请先添加更多时间段”提示，
 *    避免后续轮次与已排轮次共用同一时间段导致同一队伍同时双赛。
 * 4. 冲突检测：两两比较，同一日期同一场地时间重叠 = 场地冲突；同一队伍时间重叠 = 队伍冲突。
 * 5. 结果推进：校验比分/胜者后，胜者按对阵顺序晋级；第一轮轮空队伍自动进入下一轮。
 *
 * 本文件不依赖数据库与 UI，所有输入输出类型在本文件内定义。
 */

/** 可用时间段输入：一场比赛可使用的场地 + 日期 + 起止时间。时间格式要求 HH:mm（补零）。 */
export class TimeSlotInput {
  public venueId: string = '';
  public date: string = '';
  public startTime: string = '';
  public endTime: string = '';
}

/** 场地输入。 */
export class VenueInput {
  public id: string = '';
  public name: string = '';
}

/** 对阵：一场比赛的双方队伍；后续轮次的空位用 null 占位。 */
export class BracketMatch {
  public matchId: number = 0;
  public round: number = 1;
  public teamAId: string | null = null;
  public teamBId: string | null = null;
}

/** 一轮比赛：实际对阵列表 + 该轮轮空队伍（仅第一轮可能产生轮空）。 */
export class Round {
  public roundNumber: number = 1;
  public matches: Array<BracketMatch> = [];
  public byes: Array<string> = [];
}

/** 比赛结果输入：比分与胜者二选一，均提供时校验两者一致。 */
export class MatchResultInput {
  public matchId: number = 0;
  public scoreA: number | null = null;
  public scoreB: number | null = null;
  public winnerTeamId: string | null = null;
}

/** 已排期比赛：在对阵基础上附加场地与时间段。 */
export class ScheduledMatch {
  public matchId: number = 0;
  public round: number = 1;
  public teamAId: string | null = null;
  public teamBId: string | null = null;
  public venueId: string = '';
  public date: string = '';
  public startTime: string = '';
  public endTime: string = '';
}

/** 排期结果：成功排入的比赛与排不开的比赛。 */
export class ScheduleResult {
  public scheduled: Array<ScheduledMatch> = [];
  public unscheduled: Array<BracketMatch> = [];
  /** 存在排不开的比赛时的中文提示（时间窗口不足时填充）。 */
  public message: string = '';
}

/** 冲突项：场地冲突或队伍时间冲突。 */
export class Conflict {
  public type: string = '';
  public matchAId: number = 0;
  public matchBId: number = 0;
  public venueId: string = '';
  public date: string = '';
  public startTime: string = '';
  public endTime: string = '';
  public teamId: string = '';
  public description: string = '';
}

/** 结果推进结果：下一轮对阵与校验错误。 */
export class AdvanceResult {
  public nextRoundMatches: Array<BracketMatch> = [];
  public errors: Array<string> = [];
}

/** 内部辅助：解析胜者的结果。 */
class WinnerInfo {
  public valid: boolean = false;
  public winnerId: string = '';
  public error: string = '';
}

export class ScheduleAlgorithm {
  public static readonly CONFLICT_VENUE: string = 'venue';
  public static readonly CONFLICT_TEAM: string = 'team';
  public static readonly FIRST_ROUND: number = 1;
  /** 时间窗口不足时的中文提示。 */
  public static readonly INSUFFICIENT_SLOTS_MESSAGE: string = '可用时间段不足，请先添加更多时间段';
  /** 单淘汰每轮参与人数减半，二叉树基数固定为 2。 */
  private static readonly BRACKET_BASE: number = 2;

  /**
   * 计算单淘汰所需轮次：轮次 = ceil(log2(队伍数))。
   * 0 队或 1 队无需比赛，返回 0（0 队说明：没有赛事；1 队说明：唯一队伍直接成为冠军）。
   */
  public static calcRoundCount(teamCount: number): number {
    if (teamCount <= 1) {
      return 0;
    }
    let rounds: number = 0;
    let capacity: number = 1;
    while (capacity < teamCount) {
      capacity = capacity * ScheduleAlgorithm.BRACKET_BASE;
      rounds++;
    }
    return rounds;
  }

  /**
   * 生成完整单淘汰对阵，按轮次组织。
   * 非 2 的幂时，多余名额以“轮空”形式给输入顺序最靠前的队伍；
   * 后续轮次先以 null 占位，等待结果推进填充。
   */
  public static generateBracket(teamIds: Array<string>): Array<Round> {
    const rounds: Array<Round> = [];
    const teamCount: number = teamIds.length;
    if (teamCount <= 1) {
      return rounds;
    }

    const roundCount: number = ScheduleAlgorithm.calcRoundCount(teamCount);
    const totalSlots: number = ScheduleAlgorithm.powerOfTwo(roundCount);
    const byeCount: number = totalSlots - teamCount;

    let matchId: number = 1;
    const firstRound: Round = new Round();
    firstRound.roundNumber = ScheduleAlgorithm.FIRST_ROUND;
    for (let index: number = 0; index < byeCount; index++) {
      firstRound.byes.push(teamIds[index]);
    }
    for (let index: number = byeCount; index + 1 < teamCount; index += ScheduleAlgorithm.BRACKET_BASE) {
      firstRound.matches.push(ScheduleAlgorithm.buildMatch(matchId, ScheduleAlgorithm.FIRST_ROUND,
        teamIds[index], teamIds[index + 1]));
      matchId++;
    }
    rounds.push(firstRound);

    for (let roundNumber: number = ScheduleAlgorithm.FIRST_ROUND + 1;
      roundNumber <= roundCount; roundNumber++) {
      const round: Round = new Round();
      round.roundNumber = roundNumber;
      const matchCount: number = ScheduleAlgorithm.roundMatchCount(totalSlots, roundNumber);
      for (let index: number = 0; index < matchCount; index++) {
        round.matches.push(ScheduleAlgorithm.buildMatch(matchId, roundNumber, null, null));
        matchId++;
      }
      rounds.push(round);
    }
    return rounds;
  }

  /**
   * 对整份赛程排期：首轮与后续轮次的对阵占位一并排期，
   * 后续轮次队伍未确定时 teamId 为 null（结果录入前显示“待定”），
   * 但场次、场地与时间段现在就固定下来，保证 8 队 3 轮 7 场完整排期。
   * 排期策略：把可用时间段按“日期+开始时间”升序分成时间窗口，
   * 按轮次依次分配（第 1 轮用最早窗口、第 2 轮用其后窗口……），
   * 每轮内部贪心选择空闲“场地+时间段”，保证同一场地同一时段一场、
   * 同一队伍同一时段一场；某轮窗口不足时该轮剩余比赛进入 unscheduled。
   */
  public static scheduleBracket(rounds: Array<Round>,
    venues: Array<VenueInput>, slots: Array<TimeSlotInput>): ScheduleResult {
    const result: ScheduleResult = new ScheduleResult();
    const windows: Array<Array<TimeSlotInput>> = ScheduleAlgorithm.buildTimeWindows(slots);
    for (let roundIndex: number = 0; roundIndex < rounds.length; roundIndex++) {
      const window: Array<TimeSlotInput> = roundIndex < windows.length ? windows[roundIndex] : [];
      ScheduleAlgorithm.scheduleRound(rounds[roundIndex].matches, venues, window, result);
    }
    ScheduleAlgorithm.fillInsufficientMessage(result);
    return result;
  }

  /** 对指定对阵列表排期，规则同 scheduleBracket（按 match.round 分组轮次）。 */
  public static scheduleMatches(matches: Array<BracketMatch>,
    venues: Array<VenueInput>, slots: Array<TimeSlotInput>): ScheduleResult {
    const result: ScheduleResult = new ScheduleResult();
    const windows: Array<Array<TimeSlotInput>> = ScheduleAlgorithm.buildTimeWindows(slots);
    const roundOrder: Array<number> = [];
    const matchesByRound: Array<Array<BracketMatch>> = [];
    for (const match of matches) {
      const roundIndex: number = roundOrder.indexOf(match.round);
      if (roundIndex < 0) {
        roundOrder.push(match.round);
        matchesByRound.push([match]);
      } else {
        matchesByRound[roundIndex].push(match);
      }
    }
    for (let index: number = 0; index < roundOrder.length; index++) {
      const window: Array<TimeSlotInput> = index < windows.length ? windows[index] : [];
      ScheduleAlgorithm.scheduleRound(matchesByRound[index], venues, window, result);
    }
    ScheduleAlgorithm.fillInsufficientMessage(result);
    return result;
  }

  /**
   * 冲突检测：两两比较已排期比赛，返回全部冲突；无冲突返回空数组。
   * 场地冲突：同一日期、同一场地、时间段重叠。
   * 队伍冲突：同一日期、同一队伍、时间段重叠。
   */
  public static detectConflicts(scheduledMatches: Array<ScheduledMatch>): Array<Conflict> {
    const conflicts: Array<Conflict> = [];
    for (let first: number = 0; first < scheduledMatches.length; first++) {
      for (let second: number = first + 1; second < scheduledMatches.length; second++) {
        ScheduleAlgorithm.collectVenueConflict(scheduledMatches[first], scheduledMatches[second], conflicts);
        ScheduleAlgorithm.collectTeamConflict(scheduledMatches[first], scheduledMatches[second], conflicts);
      }
    }
    return conflicts;
  }

  /**
   * 结果推进：校验当前轮每场比赛的比分/胜者，胜者按对阵顺序晋级；
   * 第一轮轮空队伍自动进入下一轮，随后填充 nextRoundMatches 的对阵。
   */
  public static advanceToNextRound(currentRound: Round,
    nextRoundMatches: Array<BracketMatch>, results: Array<MatchResultInput>): AdvanceResult {
    const result: AdvanceResult = new AdvanceResult();
    const advancingTeams: Array<string> = [];
    for (const match of currentRound.matches) {
      const matchResult: MatchResultInput | undefined =
        ScheduleAlgorithm.findResult(match.matchId, results);
      if (matchResult === undefined) {
        result.errors.push(`缺少比赛 ${match.matchId} 的结果，无法推进`);
        continue;
      }
      const winner: WinnerInfo = ScheduleAlgorithm.resolveWinner(match, matchResult);
      if (!winner.valid) {
        result.errors.push(winner.error);
        continue;
      }
      advancingTeams.push(winner.winnerId);
    }
    for (const byeTeam of currentRound.byes) {
      advancingTeams.push(byeTeam);
    }

    if (result.errors.length > 0) {
      return result;
    }
    if (advancingTeams.length !== nextRoundMatches.length * ScheduleAlgorithm.BRACKET_BASE) {
      result.errors.push(`晋级队伍数 ${advancingTeams.length} 与下一轮对阵数 ${nextRoundMatches.length} 不匹配`);
      return result;
    }
    for (let index: number = 0; index < nextRoundMatches.length; index++) {
      const next: BracketMatch = new BracketMatch();
      next.matchId = nextRoundMatches[index].matchId;
      next.round = nextRoundMatches[index].round;
      next.teamAId = advancingTeams[index * ScheduleAlgorithm.BRACKET_BASE];
      next.teamBId = advancingTeams[index * ScheduleAlgorithm.BRACKET_BASE + 1];
      result.nextRoundMatches.push(next);
    }
    return result;
  }

  /** 2 的 exponent 次幂，用整数循环计算。 */
  private static powerOfTwo(exponent: number): number {
    let value: number = 1;
    for (let index: number = 0; index < exponent; index++) {
      value = value * ScheduleAlgorithm.BRACKET_BASE;
    }
    return value;
  }

  /**
   * 把可用时间段按“日期+开始时间”升序分成时间窗口：
   * 同一 (date, startTime) 的时间段属于同一窗口，窗口间按时间先后排列。
   */
  private static buildTimeWindows(slots: Array<TimeSlotInput>): Array<Array<TimeSlotInput>> {
    const sorted: Array<TimeSlotInput> = [];
    for (const slot of slots) {
      sorted.push(slot);
    }
    sorted.sort((first: TimeSlotInput, second: TimeSlotInput): number => {
      if (first.date !== second.date) {
        return first.date < second.date ? -1 : 1;
      }
      if (first.startTime !== second.startTime) {
        return first.startTime < second.startTime ? -1 : 1;
      }
      return 0;
    });

    const windows: Array<Array<TimeSlotInput>> = [];
    let currentKey: string = '';
    let currentWindow: Array<TimeSlotInput> = [];
    for (const slot of sorted) {
      const key: string = `${slot.date}|${slot.startTime}`;
      if (key !== currentKey) {
        if (currentWindow.length > 0) {
          windows.push(currentWindow);
        }
        currentWindow = [];
        currentKey = key;
      }
      currentWindow.push(slot);
    }
    if (currentWindow.length > 0) {
      windows.push(currentWindow);
    }
    return windows;
  }

  /** 在一个时间窗口内为某轮比赛排期：窗口内场地/队伍互斥，排不开的进入 unscheduled。 */
  private static scheduleRound(matches: Array<BracketMatch>, venues: Array<VenueInput>,
    window: Array<TimeSlotInput>, result: ScheduleResult): void {
    const occupied: Array<ScheduledMatch> = [];
    for (const match of matches) {
      const slot: TimeSlotInput | undefined =
        ScheduleAlgorithm.findFreeSlot(match, venues, window, occupied);
      if (slot === undefined) {
        result.unscheduled.push(match);
        continue;
      }
      const scheduled: ScheduledMatch = new ScheduledMatch();
      scheduled.matchId = match.matchId;
      scheduled.round = match.round;
      scheduled.teamAId = match.teamAId;
      scheduled.teamBId = match.teamBId;
      scheduled.venueId = slot.venueId;
      scheduled.date = slot.date;
      scheduled.startTime = slot.startTime;
      scheduled.endTime = slot.endTime;
      occupied.push(scheduled);
      result.scheduled.push(scheduled);
    }
  }

  /** 存在排不开的比赛时填充中文提示。 */
  private static fillInsufficientMessage(result: ScheduleResult): void {
    if (result.unscheduled.length > 0) {
      result.message = ScheduleAlgorithm.INSUFFICIENT_SLOTS_MESSAGE;
    }
  }

  /** 某轮的对阵数 = 总签位 / 2^轮次。 */
  private static roundMatchCount(totalSlots: number, roundNumber: number): number {
    return totalSlots / ScheduleAlgorithm.powerOfTwo(roundNumber);
  }

  private static buildMatch(matchId: number, round: number,
    teamAId: string | null, teamBId: string | null): BracketMatch {
    const match: BracketMatch = new BracketMatch();
    match.matchId = matchId;
    match.round = round;
    match.teamAId = teamAId;
    match.teamBId = teamBId;
    return match;
  }

  /** 贪心挑选空闲时间段：场地必须已知，且不与已排比赛发生场地/队伍冲突。 */
  private static findFreeSlot(match: BracketMatch, venues: Array<VenueInput>,
    slots: Array<TimeSlotInput>, occupied: Array<ScheduledMatch>): TimeSlotInput | undefined {
    for (const slot of slots) {
      if (!ScheduleAlgorithm.isKnownVenue(slot.venueId, venues)) {
        continue;
      }
      if (ScheduleAlgorithm.isSlotOccupied(match, slot, occupied)) {
        continue;
      }
      return slot;
    }
    return undefined;
  }

  private static isKnownVenue(venueId: string, venues: Array<VenueInput>): boolean {
    for (const venue of venues) {
      if (venue.id === venueId) {
        return true;
      }
    }
    return false;
  }

  private static isSlotOccupied(match: BracketMatch, slot: TimeSlotInput,
    occupied: Array<ScheduledMatch>): boolean {
    for (const item of occupied) {
      if (item.date !== slot.date) {
        continue;
      }
      if (item.venueId === slot.venueId &&
        ScheduleAlgorithm.isTimeOverlap(item.startTime, item.endTime, slot.startTime, slot.endTime)) {
        return true;
      }
      if (ScheduleAlgorithm.sharesTeam(match, item) &&
        ScheduleAlgorithm.isTimeOverlap(item.startTime, item.endTime, slot.startTime, slot.endTime)) {
        return true;
      }
    }
    return false;
  }

  private static sharesTeam(first: BracketMatch, second: ScheduledMatch): boolean {
    return ScheduleAlgorithm.hasTeam(first, second.teamAId) ||
      ScheduleAlgorithm.hasTeam(first, second.teamBId);
  }

  private static hasTeam(match: BracketMatch, teamId: string | null): boolean {
    if (teamId === null) {
      return false;
    }
    return match.teamAId === teamId || match.teamBId === teamId;
  }

  /**
   * 时间段重叠判断。HH:mm 补零格式可直接按字符串比较；
   * [aStart, aEnd) 与 [bStart, bEnd) 重叠当且仅当 aStart < bEnd 且 bStart < aEnd。
   */
  private static isTimeOverlap(firstStart: string, firstEnd: string,
    secondStart: string, secondEnd: string): boolean {
    return firstStart < secondEnd && secondStart < firstEnd;
  }

  private static collectVenueConflict(first: ScheduledMatch, second: ScheduledMatch,
    conflicts: Array<Conflict>): void {
    if (first.date !== second.date || first.venueId !== second.venueId) {
      return;
    }
    if (!ScheduleAlgorithm.isTimeOverlap(first.startTime, first.endTime,
      second.startTime, second.endTime)) {
      return;
    }
    const conflict: Conflict = new Conflict();
    conflict.type = ScheduleAlgorithm.CONFLICT_VENUE;
    conflict.matchAId = first.matchId;
    conflict.matchBId = second.matchId;
    conflict.venueId = first.venueId;
    conflict.date = first.date;
    conflict.startTime = first.startTime;
    conflict.endTime = first.endTime;
    conflict.description = `场地冲突：比赛 ${first.matchId} 与 ${second.matchId} 在同一场地同时段`;
    conflicts.push(conflict);
  }

  private static collectTeamConflict(first: ScheduledMatch, second: ScheduledMatch,
    conflicts: Array<Conflict>): void {
    if (first.date !== second.date ||
      !ScheduleAlgorithm.isTimeOverlap(first.startTime, first.endTime,
        second.startTime, second.endTime)) {
      return;
    }
    const sharedTeam: string | null = ScheduleAlgorithm.findSharedTeam(first, second);
    if (sharedTeam === null) {
      return;
    }
    const conflict: Conflict = new Conflict();
    conflict.type = ScheduleAlgorithm.CONFLICT_TEAM;
    conflict.matchAId = first.matchId;
    conflict.matchBId = second.matchId;
    conflict.date = first.date;
    conflict.startTime = first.startTime;
    conflict.endTime = first.endTime;
    conflict.teamId = sharedTeam;
    conflict.description = `队伍冲突：队伍 ${sharedTeam} 在 ${first.date} ${first.startTime} 同时参加两场比赛`;
    conflicts.push(conflict);
  }

  private static findSharedTeam(first: ScheduledMatch, second: ScheduledMatch): string | null {
    if (first.teamAId !== null &&
      (first.teamAId === second.teamAId || first.teamAId === second.teamBId)) {
      return first.teamAId;
    }
    if (first.teamBId !== null &&
      (first.teamBId === second.teamAId || first.teamBId === second.teamBId)) {
      return first.teamBId;
    }
    return null;
  }

  private static findResult(matchId: number, results: Array<MatchResultInput>): MatchResultInput | undefined {
    for (const result of results) {
      if (result.matchId === matchId) {
        return result;
      }
    }
    return undefined;
  }

  /** 校验并解析一场比赛的胜者；比分与胜者二选一，均提供时校验一致性。 */
  private static resolveWinner(match: BracketMatch, result: MatchResultInput): WinnerInfo {
    const info: WinnerInfo = new WinnerInfo();
    if (match.teamAId === null || match.teamBId === null) {
      info.error = `比赛 ${match.matchId} 对阵未确定，无法判定胜者`;
      return info;
    }
    if (ScheduleAlgorithm.isNegativeScore(result.scoreA) ||
      ScheduleAlgorithm.isNegativeScore(result.scoreB)) {
      info.error = `比赛 ${match.matchId} 的比分不能为负数`;
      return info;
    }
    if (result.winnerTeamId !== null) {
      if (result.winnerTeamId !== match.teamAId && result.winnerTeamId !== match.teamBId) {
        info.error = `比赛 ${match.matchId} 的胜者不在对阵双方中`;
        return info;
      }
      if (result.scoreA !== null && result.scoreB !== null &&
        !ScheduleAlgorithm.isWinnerScoreHigher(match, result)) {
        info.error = `比赛 ${match.matchId} 的胜者与比分不一致`;
        return info;
      }
      info.valid = true;
      info.winnerId = result.winnerTeamId;
      return info;
    }
    if (result.scoreA === null || result.scoreB === null) {
      info.error = `比赛 ${match.matchId} 缺少胜者或比分`;
      return info;
    }
    if (result.scoreA === result.scoreB) {
      info.error = `比赛 ${match.matchId} 比分相同，无法判定胜者`;
      return info;
    }
    info.valid = true;
    info.winnerId = result.scoreA > result.scoreB ? match.teamAId : match.teamBId;
    return info;
  }

  private static isNegativeScore(score: number | null): boolean {
    return score !== null && score < 0;
  }

  /** 校验：胜者一方得分必须严格高于另一方。 */
  private static isWinnerScoreHigher(match: BracketMatch, result: MatchResultInput): boolean {
    if (match.teamAId === null || match.teamBId === null ||
      result.scoreA === null || result.scoreB === null) {
      return false;
    }
    if (result.winnerTeamId === match.teamAId) {
      return result.scoreA > result.scoreB;
    }
    return result.scoreB > result.scoreA;
  }
}
