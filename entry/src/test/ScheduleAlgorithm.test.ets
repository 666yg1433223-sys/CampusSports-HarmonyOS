import { describe, beforeAll, beforeEach, afterEach, afterAll, it, expect } from '@ohos/hypium';
import {
  ScheduleAlgorithm,
  Round,
  MatchResultInput,
  ScheduledMatch,
  TimeSlotInput,
  VenueInput,
  ScheduleResult,
  AdvanceResult,
  Conflict
} from '../main/ets/service/ScheduleAlgorithm';

/** 测试用固定日期：两个比赛日。 */
const TEST_DATES: Array<string> = ['2026-10-10', '2026-10-11'];
/** 测试用固定开始时间（HH:mm 补零格式）。 */
const TEST_START_TIMES: Array<string> = ['09:00', '10:00', '14:00', '15:00'];
/** 与 START_TIMES 一一对应的结束时间。 */
const TEST_END_TIMES: Array<string> = ['10:00', '11:00', '15:00', '16:00'];

function buildTeamIds(count: number): Array<string> {
  const ids: Array<string> = [];
  for (let index: number = 1; index <= count; index++) {
    ids.push(`T${index}`);
  }
  return ids;
}

function buildVenues(count: number): Array<VenueInput> {
  const venues: Array<VenueInput> = [];
  for (let index: number = 1; index <= count; index++) {
    const venue: VenueInput = new VenueInput();
    venue.id = `V${index}`;
    venue.name = `场馆${index}`;
    venues.push(venue);
  }
  return venues;
}

/** 生成 venueCount 个场馆在指定日期、固定 4 个时间段的可用时间段。 */
function buildTimeSlots(venueCount: number, dates: Array<string>): Array<TimeSlotInput> {
  const slots: Array<TimeSlotInput> = [];
  for (let venueIndex: number = 1; venueIndex <= venueCount; venueIndex++) {
    for (const date of dates) {
      for (let timeIndex: number = 0; timeIndex < TEST_START_TIMES.length; timeIndex++) {
        const slot: TimeSlotInput = new TimeSlotInput();
        slot.venueId = `V${venueIndex}`;
        slot.date = date;
        slot.startTime = TEST_START_TIMES[timeIndex];
        slot.endTime = TEST_END_TIMES[timeIndex];
        slots.push(slot);
      }
    }
  }
  return slots;
}

/** 生成 venueCount 个场馆在单日指定时间段的可用时间段（按场馆优先排列，验证排序分组用）。 */
function buildTimeSlotsForTimes(venueCount: number,
  startTimes: Array<string>, endTimes: Array<string>): Array<TimeSlotInput> {
  const slots: Array<TimeSlotInput> = [];
  for (let venueIndex: number = 1; venueIndex <= venueCount; venueIndex++) {
    for (let timeIndex: number = 0; timeIndex < startTimes.length; timeIndex++) {
      const slot: TimeSlotInput = new TimeSlotInput();
      slot.venueId = `V${venueIndex}`;
      slot.date = '2026-10-10';
      slot.startTime = startTimes[timeIndex];
      slot.endTime = endTimes[timeIndex];
      slots.push(slot);
    }
  }
  return slots;
}

/** 记录某支队伍的一场比赛时间，供“跨轮次同队不同时”校验。 */
function addTeamTime(map: Map<string, Array<string>>, teamId: string | null, timeKey: string): void {
  if (teamId === null) {
    return;
  }
  const existing: Array<string> | undefined = map.get(teamId);
  if (existing === undefined) {
    map.set(teamId, [timeKey]);
  } else {
    existing.push(timeKey);
  }
}

function buildResult(matchId: number, winnerTeamId: string | null = null,
  scoreA: number | null = null, scoreB: number | null = null): MatchResultInput {
  const result: MatchResultInput = new MatchResultInput();
  result.matchId = matchId;
  result.winnerTeamId = winnerTeamId;
  result.scoreA = scoreA;
  result.scoreB = scoreB;
  return result;
}

function countMatches(rounds: Array<Round>): number {
  let total: number = 0;
  for (const round of rounds) {
    total += round.matches.length;
  }
  return total;
}

/**
 * 生成“对阵已全部确定”的赛程：每轮都让 A 方（输入顺序靠前的队伍）获胜并推进，
 * 用于排期测试的完整对阵集合。
 */
function buildResolvedBracket(teamIds: Array<string>): Array<Round> {
  const rounds: Array<Round> = ScheduleAlgorithm.generateBracket(teamIds);
  if (rounds.length <= 1) {
    return rounds;
  }
  const resolved: Array<Round> = [rounds[0]];
  for (let roundIndex: number = 0; roundIndex + 1 < rounds.length; roundIndex++) {
    const results: Array<MatchResultInput> = [];
    for (const match of resolved[roundIndex].matches) {
      if (match.teamAId !== null) {
        results.push(buildResult(match.matchId, match.teamAId));
      }
    }
    const advanced: AdvanceResult =
      ScheduleAlgorithm.advanceToNextRound(resolved[roundIndex], rounds[roundIndex + 1].matches, results);
    const nextRound: Round = new Round();
    nextRound.roundNumber = rounds[roundIndex + 1].roundNumber;
    nextRound.matches = advanced.nextRoundMatches;
    resolved.push(nextRound);
  }
  return resolved;
}

/** 手工校验：任意两场不能同时占用同一（场地+日期+开始时间）。 */
function assertNoDuplicateVenueSlot(scheduled: Array<ScheduledMatch>): void {
  const keys: Set<string> = new Set();
  for (const match of scheduled) {
    keys.add(`${match.venueId}|${match.date}|${match.startTime}`);
  }
  expect(keys.size).assertEqual(scheduled.length);
}

/** 手工校验：任意队伍不能在同一（日期+开始时间）同时打两场。 */
function assertNoDuplicateTeamSlot(scheduled: Array<ScheduledMatch>): void {
  const keys: Set<string> = new Set();
  for (const match of scheduled) {
    if (match.teamAId !== null) {
      keys.add(`${match.teamAId}|${match.date}|${match.startTime}`);
    }
    if (match.teamBId !== null) {
      keys.add(`${match.teamBId}|${match.date}|${match.startTime}`);
    }
  }
  let expectedKeyCount: number = 0;
  for (const match of scheduled) {
    expectedKeyCount += match.teamAId !== null ? 1 : 0;
    expectedKeyCount += match.teamBId !== null ? 1 : 0;
  }
  expect(keys.size).assertEqual(expectedKeyCount);
}

export default function scheduleAlgorithmTest() {
  describe('ScheduleAlgorithm', () => {
    beforeAll(() => {
    });
    beforeEach(() => {
    });
    afterEach(() => {
    });
    afterAll(() => {
    });

    describe('calcRoundCount 轮次计算', () => {
      it('fourTeams_twoRounds', 0, () => {
        // 期望：4 队 → ceil(log2(4)) = 2 轮
        expect(ScheduleAlgorithm.calcRoundCount(4)).assertEqual(2);
      });

      it('eightTeams_threeRounds', 0, () => {
        // 期望：8 队 → ceil(log2(8)) = 3 轮
        expect(ScheduleAlgorithm.calcRoundCount(8)).assertEqual(3);
      });

      it('twelveTeams_fourRounds', 0, () => {
        // 期望：12 队 → ceil(log2(12)) = 4 轮（第一轮 4 场 + 4 个轮空）
        expect(ScheduleAlgorithm.calcRoundCount(12)).assertEqual(4);
      });

      it('sixteenTeams_fourRounds', 0, () => {
        // 期望：16 队 → 正好 4 轮
        expect(ScheduleAlgorithm.calcRoundCount(16)).assertEqual(4);
      });

      it('twoTeams_oneRound', 0, () => {
        // 期望：2 队 → 1 轮决赛
        expect(ScheduleAlgorithm.calcRoundCount(2)).assertEqual(1);
      });

      it('oneTeam_noRounds_boundary', 0, () => {
        // 边界说明：1 队无需比赛，唯一队伍直接成为冠军，期望 0 轮
        expect(ScheduleAlgorithm.calcRoundCount(1)).assertEqual(0);
      });

      it('zeroTeams_noRounds_boundary', 0, () => {
        // 边界说明：0 队表示没有赛事，期望 0 轮
        expect(ScheduleAlgorithm.calcRoundCount(0)).assertEqual(0);
      });
    });

    describe('generateBracket 对阵生成', () => {
      it('fourTeams_twoRounds_threeMatches', 0, () => {
        const rounds: Array<Round> = ScheduleAlgorithm.generateBracket(buildTeamIds(4));
        // 期望：4 队共 2 轮；第 1 轮 2 场、第 2 轮 1 场，总计 3 场
        // 说明：纯单淘汰总场数 = 队伍数 - 1 = 3；若需季军赛则属于额外排位赛，本模块不生成
        expect(rounds.length).assertEqual(2);
        expect(rounds[0].matches.length).assertEqual(2);
        expect(rounds[0].byes.length).assertEqual(0);
        expect(rounds[1].matches.length).assertEqual(1);
        expect(countMatches(rounds)).assertEqual(3);
        // 期望：第 1 轮对阵为 T1-T2、T3-T4
        expect(rounds[0].matches[0].teamAId).assertEqual('T1');
        expect(rounds[0].matches[0].teamBId).assertEqual('T2');
        expect(rounds[0].matches[1].teamAId).assertEqual('T3');
        expect(rounds[0].matches[1].teamBId).assertEqual('T4');
        // 期望：matchId 全赛程唯一递增 1、2、3
        expect(rounds[0].matches[0].matchId).assertEqual(1);
        expect(rounds[0].matches[1].matchId).assertEqual(2);
        expect(rounds[1].matches[0].matchId).assertEqual(3);
      });

      it('eightTeams_threeRounds_sevenMatches', 0, () => {
        const rounds: Array<Round> = ScheduleAlgorithm.generateBracket(buildTeamIds(8));
        // 期望：8 队共 3 轮，各轮场数为 4、2、1，总计 7 场
        expect(rounds.length).assertEqual(3);
        expect(rounds[0].matches.length).assertEqual(4);
        expect(rounds[1].matches.length).assertEqual(2);
        expect(rounds[2].matches.length).assertEqual(1);
        expect(countMatches(rounds)).assertEqual(7);
        expect(rounds[0].byes.length).assertEqual(0);
      });

      it('twelveTeams_fourRounds_byesCorrect', 0, () => {
        const rounds: Array<Round> = ScheduleAlgorithm.generateBracket(buildTeamIds(12));
        // 期望：12 队共 4 轮；补到 16 签位，第一轮 4 个轮空 + 4 场，后续 4、2、1 场，总计 11 场
        expect(rounds.length).assertEqual(4);
        expect(rounds[0].matches.length).assertEqual(4);
        expect(rounds[0].byes.length).assertEqual(4);
        expect(rounds[0].byes[0]).assertEqual('T1');
        expect(rounds[0].byes[3]).assertEqual('T4');
        expect(rounds[1].matches.length).assertEqual(4);
        expect(rounds[2].matches.length).assertEqual(2);
        expect(rounds[3].matches.length).assertEqual(1);
        expect(countMatches(rounds)).assertEqual(11);
        // 期望：轮空只出现在第一轮
        expect(rounds[1].byes.length).assertEqual(0);
        expect(rounds[2].byes.length).assertEqual(0);
        expect(rounds[3].byes.length).assertEqual(0);
        // 期望：第一轮轮空队伍后，实际参赛队伍从 T5 开始两两配对
        expect(rounds[0].matches[0].teamAId).assertEqual('T5');
        expect(rounds[0].matches[0].teamBId).assertEqual('T6');
        expect(rounds[0].matches[3].teamAId).assertEqual('T11');
        expect(rounds[0].matches[3].teamBId).assertEqual('T12');
      });

      it('oneTeam_emptyBracket_boundary', 0, () => {
        // 边界说明：1 队直接夺冠，不生成任何对阵
        expect(ScheduleAlgorithm.generateBracket(buildTeamIds(1)).length).assertEqual(0);
      });

      it('zeroTeams_emptyBracket_boundary', 0, () => {
        // 边界说明：0 队不生成任何对阵
        expect(ScheduleAlgorithm.generateBracket([]).length).assertEqual(0);
      });
    });

    describe('scheduleMatches / scheduleBracket 排期', () => {
      it('eightTeams_allSevenMatchesScheduled_noConflict', 0, () => {
        const rounds: Array<Round> = buildResolvedBracket(buildTeamIds(8));
        // 按轮次分时间窗口：第 1 轮 4 场需要同一窗口内至少 4 个场地
        const venues: Array<VenueInput> = buildVenues(4);
        const slots: Array<TimeSlotInput> = buildTimeSlots(4, TEST_DATES);
        const result: ScheduleResult = ScheduleAlgorithm.scheduleBracket(rounds, venues, slots);
        // 期望：8 队 7 场全部排入，无排不开的场次
        expect(result.scheduled.length).assertEqual(7);
        expect(result.unscheduled.length).assertEqual(0);
        // 期望：贪心策略下第一场固定排到 V1 第一天 09:00
        expect(result.scheduled[0].venueId).assertEqual('V1');
        expect(result.scheduled[0].date).assertEqual('2026-10-10');
        expect(result.scheduled[0].startTime).assertEqual('09:00');
        // 期望：冲突检测返回空（无场地/时间/队伍冲突）
        expect(ScheduleAlgorithm.detectConflicts(result.scheduled).length).assertEqual(0);
        // 期望：手工按（场地+日期+开始时间）与（队伍+日期+开始时间）去重也无不重复
        assertNoDuplicateVenueSlot(result.scheduled);
        assertNoDuplicateTeamSlot(result.scheduled);
      });

      it('twelveTeams_allElevenMatchesScheduled_noConflict', 0, () => {
        const rounds: Array<Round> = buildResolvedBracket(buildTeamIds(12));
        // 按轮次分时间窗口：第 1/2 轮各 4 场，需要同一窗口内至少 4 个场地
        const venues: Array<VenueInput> = buildVenues(4);
        const slots: Array<TimeSlotInput> = buildTimeSlots(4, TEST_DATES);
        const result: ScheduleResult = ScheduleAlgorithm.scheduleBracket(rounds, venues, slots);
        // 期望：12 队共 11 场（4+4+2+1）全部排入
        expect(result.scheduled.length).assertEqual(11);
        expect(result.unscheduled.length).assertEqual(0);
        expect(ScheduleAlgorithm.detectConflicts(result.scheduled).length).assertEqual(0);
        assertNoDuplicateVenueSlot(result.scheduled);
        assertNoDuplicateTeamSlot(result.scheduled);
      });

      it('fourTeams_insufficientSlots_unscheduledMatchesListed', 0, () => {
        const rounds: Array<Round> = buildResolvedBracket(buildTeamIds(4));
        const venues: Array<VenueInput> = buildVenues(1);
        const singleSlot: TimeSlotInput = new TimeSlotInput();
        singleSlot.venueId = 'V1';
        singleSlot.date = '2026-10-10';
        singleSlot.startTime = '09:00';
        singleSlot.endTime = '10:00';
        const slots: Array<TimeSlotInput> = [singleSlot];
        const result: ScheduleResult = ScheduleAlgorithm.scheduleBracket(rounds, venues, slots);
        // 期望：只有 1 个空闲时段，4 队 3 场只能排 1 场，其余 2 场进入 unscheduled
        expect(result.scheduled.length).assertEqual(1);
        expect(result.unscheduled.length).assertEqual(2);
        // 期望：排不开的是第 2、3 场（matchId = 2、3）
        expect(result.unscheduled[0].matchId).assertEqual(2);
        expect(result.unscheduled[1].matchId).assertEqual(3);
      });

      it('slotWithUnknownVenue_isSkipped', 0, () => {
        const rounds: Array<Round> = buildResolvedBracket(buildTeamIds(4));
        const venues: Array<VenueInput> = buildVenues(1);
        const slots: Array<TimeSlotInput> = buildTimeSlots(1, ['2026-10-10']);
        for (const slot of slots) {
          slot.venueId = 'UNKNOWN_VENUE';
        }
        const result: ScheduleResult = ScheduleAlgorithm.scheduleBracket(rounds, venues, slots);
        // 期望：可用时间段指向未知场地时全部跳过，3 场都排不开
        expect(result.scheduled.length).assertEqual(0);
        expect(result.unscheduled.length).assertEqual(3);
      });

      it('fourTeams_finalUsesLaterWindow', 0, () => {
        const rounds: Array<Round> = buildResolvedBracket(buildTeamIds(4));
        const venues: Array<VenueInput> = buildVenues(2);
        const slots: Array<TimeSlotInput> =
          buildTimeSlotsForTimes(2, ['09:00', '10:00'], ['10:00', '11:00']);
        const result: ScheduleResult = ScheduleAlgorithm.scheduleBracket(rounds, venues, slots);
        // 期望：4 队 3 场全部排入；第 1 轮 2 场在 09:00，决赛使用其后窗口 10:00
        expect(result.scheduled.length).assertEqual(3);
        expect(result.unscheduled.length).assertEqual(0);
        expect(result.scheduled[0].startTime).assertEqual('09:00');
        expect(result.scheduled[1].startTime).assertEqual('09:00');
        let finalMatch: ScheduledMatch | null = null;
        for (const match of result.scheduled) {
          if (match.round === 2) {
            finalMatch = match;
            break;
          }
        }
        expect(finalMatch === null).assertFalse();
        if (finalMatch !== null) {
          expect(finalMatch.startTime).assertEqual('10:00');
          expect(finalMatch.startTime > '09:00').assertTrue();
        }
      });

      it('eightTeams_finalLaterThanSemifinals', 0, () => {
        const rounds: Array<Round> = buildResolvedBracket(buildTeamIds(8));
        const venues: Array<VenueInput> = buildVenues(4);
        const slots: Array<TimeSlotInput> = buildTimeSlots(4, TEST_DATES);
        const result: ScheduleResult = ScheduleAlgorithm.scheduleBracket(rounds, venues, slots);
        // 期望：8 队 7 场全部排入，半决赛与决赛不同时，决赛时间晚于半决赛
        expect(result.scheduled.length).assertEqual(7);
        expect(result.unscheduled.length).assertEqual(0);
        const semifinals: Array<ScheduledMatch> =
          result.scheduled.filter((match: ScheduledMatch): boolean => match.round === 2);
        let finalMatch: ScheduledMatch | null = null;
        for (const match of result.scheduled) {
          if (match.round === 3) {
            finalMatch = match;
            break;
          }
        }
        expect(semifinals.length).assertEqual(2);
        expect(finalMatch === null).assertFalse();
        if (finalMatch !== null) {
          expect(finalMatch.startTime).assertEqual('14:00');
          for (const semifinal of semifinals) {
            expect(finalMatch.startTime > semifinal.startTime).assertTrue();
          }
        }
        expect(ScheduleAlgorithm.detectConflicts(result.scheduled).length).assertEqual(0);
        assertNoDuplicateTeamSlot(result.scheduled);
      });

      it('twelveTeams_crossRoundSameTeamDifferentTime', 0, () => {
        const rounds: Array<Round> = buildResolvedBracket(buildTeamIds(12));
        const venues: Array<VenueInput> = buildVenues(4);
        const slots: Array<TimeSlotInput> = buildTimeSlots(4, TEST_DATES);
        const result: ScheduleResult = ScheduleAlgorithm.scheduleBracket(rounds, venues, slots);
        // 期望：12 队 11 场全部排入；任何队伍跨轮次的两场比赛时间不同
        expect(result.scheduled.length).assertEqual(11);
        expect(result.unscheduled.length).assertEqual(0);
        const teamTimes: Map<string, Array<string>> = new Map();
        for (const match of result.scheduled) {
          const timeKey: string = `${match.date}|${match.startTime}`;
          addTeamTime(teamTimes, match.teamAId, timeKey);
          addTeamTime(teamTimes, match.teamBId, timeKey);
        }
        for (const times of teamTimes.values()) {
          const uniqueTimes: Set<string> = new Set(times);
          expect(uniqueTimes.size).assertEqual(times.length);
        }
        // T5 每轮均获胜并一路晋级：期望共 4 场比赛，且时间逐轮不同（09:00/10:00/14:00/15:00）
        const t5Matches: Array<ScheduledMatch> =
          result.scheduled.filter((match: ScheduledMatch): boolean =>
            match.teamAId === 'T5' || match.teamBId === 'T5');
        expect(t5Matches.length).assertEqual(4);
        expect(t5Matches[0].startTime).assertEqual('09:00');
        expect(t5Matches[1].startTime).assertEqual('10:00');
        expect(t5Matches[0].startTime === t5Matches[1].startTime).assertFalse();
        assertNoDuplicateTeamSlot(result.scheduled);
      });

      it('eightTeams_insufficientWindows_finalUnscheduledWithMessage', 0, () => {
        const rounds: Array<Round> = buildResolvedBracket(buildTeamIds(8));
        const venues: Array<VenueInput> = buildVenues(4);
        // 只有 09:00/10:00 两个时间窗口：第 1 轮 4 场、第 2 轮 2 场可排，决赛无窗口
        const slots: Array<TimeSlotInput> =
          buildTimeSlotsForTimes(4, ['09:00', '10:00'], ['10:00', '11:00']);
        const result: ScheduleResult = ScheduleAlgorithm.scheduleBracket(rounds, venues, slots);
        expect(result.scheduled.length).assertEqual(6);
        expect(result.unscheduled.length).assertEqual(1);
        expect(result.unscheduled[0].round).assertEqual(3);
        expect(result.message).assertEqual(ScheduleAlgorithm.INSUFFICIENT_SLOTS_MESSAGE);
      });
    });

    describe('detectConflicts 冲突检测', () => {
      it('sameVenueSameTime_reportsVenueConflict', 0, () => {
        const first: ScheduledMatch = new ScheduledMatch();
        first.matchId = 1;
        first.teamAId = 'T1';
        first.teamBId = 'T2';
        first.venueId = 'V1';
        first.date = '2026-10-10';
        first.startTime = '09:00';
        first.endTime = '10:00';

        const second: ScheduledMatch = new ScheduledMatch();
        second.matchId = 2;
        second.teamAId = 'T3';
        second.teamBId = 'T4';
        second.venueId = 'V1';
        second.date = '2026-10-10';
        second.startTime = '09:30';
        second.endTime = '10:30';

        const conflicts: Array<Conflict> =
          ScheduleAlgorithm.detectConflicts([first, second]);
        // 期望：同一场地同一日期时间段重叠 → 1 条场地冲突
        expect(conflicts.length).assertEqual(1);
        expect(conflicts[0].type).assertEqual(ScheduleAlgorithm.CONFLICT_VENUE);
        expect(conflicts[0].matchAId).assertEqual(1);
        expect(conflicts[0].matchBId).assertEqual(2);
      });

      it('sameTeamSameTime_reportsTeamConflict', 0, () => {
        const first: ScheduledMatch = new ScheduledMatch();
        first.matchId = 1;
        first.teamAId = 'T1';
        first.teamBId = 'T2';
        first.venueId = 'V1';
        first.date = '2026-10-10';
        first.startTime = '09:00';
        first.endTime = '10:00';

        const second: ScheduledMatch = new ScheduledMatch();
        second.matchId = 2;
        second.teamAId = 'T1';
        second.teamBId = 'T5';
        second.venueId = 'V2';
        second.date = '2026-10-10';
        second.startTime = '09:30';
        second.endTime = '10:30';

        const conflicts: Array<Conflict> =
          ScheduleAlgorithm.detectConflicts([first, second]);
        // 期望：不同场地但 T1 同一时间段打两场 → 1 条队伍冲突
        expect(conflicts.length).assertEqual(1);
        expect(conflicts[0].type).assertEqual(ScheduleAlgorithm.CONFLICT_TEAM);
        expect(conflicts[0].teamId).assertEqual('T1');
      });

      it('sameVenueDifferentTime_noConflict', 0, () => {
        const first: ScheduledMatch = new ScheduledMatch();
        first.matchId = 1;
        first.teamAId = 'T1';
        first.teamBId = 'T2';
        first.venueId = 'V1';
        first.date = '2026-10-10';
        first.startTime = '09:00';
        first.endTime = '10:00';

        const second: ScheduledMatch = new ScheduledMatch();
        second.matchId = 2;
        second.teamAId = 'T1';
        second.teamBId = 'T3';
        second.venueId = 'V1';
        second.date = '2026-10-10';
        second.startTime = '10:00';
        second.endTime = '11:00';

        // 期望：同一场地/同一队伍但时间段不重叠（09:00-10:00 与 10:00-11:00）→ 无冲突
        expect(ScheduleAlgorithm.detectConflicts([first, second]).length).assertEqual(0);
      });

      it('emptyInput_returnsEmpty', 0, () => {
        // 期望：无排期数据时冲突列表为空
        expect(ScheduleAlgorithm.detectConflicts([]).length).assertEqual(0);
      });
    });

    describe('advanceToNextRound 结果推进', () => {
      it('fourTeams_round2GeneratedFromWinners', 0, () => {
        const rounds: Array<Round> = ScheduleAlgorithm.generateBracket(buildTeamIds(4));
        const results: Array<MatchResultInput> = [
          buildResult(1, 'T1'),
          buildResult(2, 'T3')
        ];
        const advanced: AdvanceResult =
          ScheduleAlgorithm.advanceToNextRound(rounds[0], rounds[1].matches, results);
        // 期望：首轮 T1、T3 获胜，决赛为 T1 vs T3，沿用决赛占位 matchId=3
        expect(advanced.errors.length).assertEqual(0);
        expect(advanced.nextRoundMatches.length).assertEqual(1);
        expect(advanced.nextRoundMatches[0].matchId).assertEqual(3);
        expect(advanced.nextRoundMatches[0].teamAId).assertEqual('T1');
        expect(advanced.nextRoundMatches[0].teamBId).assertEqual('T3');
      });

      it('fourTeams_winnerDerivedFromScores', 0, () => {
        const rounds: Array<Round> = ScheduleAlgorithm.generateBracket(buildTeamIds(4));
        // 只给比分不给胜者：T1 21 分、T2 15 分 → 期望自动判定 T1 获胜
        const results: Array<MatchResultInput> = [
          buildResult(1, null, 21, 15),
          buildResult(2, 'T3')
        ];
        const advanced: AdvanceResult =
          ScheduleAlgorithm.advanceToNextRound(rounds[0], rounds[1].matches, results);
        expect(advanced.errors.length).assertEqual(0);
        expect(advanced.nextRoundMatches[0].teamAId).assertEqual('T1');
        expect(advanced.nextRoundMatches[0].teamBId).assertEqual('T3');
      });

      it('twelveTeams_byesAutoAdvance', 0, () => {
        const rounds: Array<Round> = ScheduleAlgorithm.generateBracket(buildTeamIds(12));
        // 第一轮 4 场比赛（matchId 1-4）：T5-T6、T7-T8、T9-T10、T11-T12，胜者取 A 方
        const results: Array<MatchResultInput> = [
          buildResult(1, 'T5'),
          buildResult(2, 'T7'),
          buildResult(3, 'T9'),
          buildResult(4, 'T11')
        ];
        const advanced: AdvanceResult =
          ScheduleAlgorithm.advanceToNextRound(rounds[0], rounds[1].matches, results);
        // 期望：4 名胜者 + 4 个轮空队伍（T1-T4）进入第二轮，共 4 场
        expect(advanced.errors.length).assertEqual(0);
        expect(advanced.nextRoundMatches.length).assertEqual(4);
        expect(advanced.nextRoundMatches[0].matchId).assertEqual(5);
        expect(advanced.nextRoundMatches[0].teamAId).assertEqual('T5');
        expect(advanced.nextRoundMatches[0].teamBId).assertEqual('T7');
        expect(advanced.nextRoundMatches[1].matchId).assertEqual(6);
        expect(advanced.nextRoundMatches[1].teamAId).assertEqual('T9');
        expect(advanced.nextRoundMatches[1].teamBId).assertEqual('T11');
        expect(advanced.nextRoundMatches[2].matchId).assertEqual(7);
        expect(advanced.nextRoundMatches[2].teamAId).assertEqual('T1');
        expect(advanced.nextRoundMatches[2].teamBId).assertEqual('T2');
        expect(advanced.nextRoundMatches[3].matchId).assertEqual(8);
        expect(advanced.nextRoundMatches[3].teamAId).assertEqual('T3');
        expect(advanced.nextRoundMatches[3].teamBId).assertEqual('T4');
      });

      it('eightTeams_fullFlow_reachesFinal', 0, () => {
        // 逐轮推进：第一轮胜者 T1/T3/T5/T7，第二轮胜者 T1/T5，决赛 T1 vs T5
        const rounds: Array<Round> = ScheduleAlgorithm.generateBracket(buildTeamIds(8));
        const roundOneResults: Array<MatchResultInput> = [
          buildResult(1, 'T1'),
          buildResult(2, 'T3'),
          buildResult(3, 'T5'),
          buildResult(4, 'T7')
        ];
        const roundTwo: AdvanceResult =
          ScheduleAlgorithm.advanceToNextRound(rounds[0], rounds[1].matches, roundOneResults);
        expect(roundTwo.errors.length).assertEqual(0);
        expect(roundTwo.nextRoundMatches[0].teamAId).assertEqual('T1');
        expect(roundTwo.nextRoundMatches[0].teamBId).assertEqual('T3');
        expect(roundTwo.nextRoundMatches[1].teamAId).assertEqual('T5');
        expect(roundTwo.nextRoundMatches[1].teamBId).assertEqual('T7');

        const roundTwoResults: Array<MatchResultInput> = [
          buildResult(5, 'T1'),
          buildResult(6, 'T5')
        ];
        const roundTwoRound: Round = new Round();
        roundTwoRound.roundNumber = 2;
        roundTwoRound.matches = roundTwo.nextRoundMatches;
        const finalRound: AdvanceResult =
          ScheduleAlgorithm.advanceToNextRound(roundTwoRound, rounds[2].matches, roundTwoResults);
        // 期望：决赛 1 场，matchId=7，T1 vs T5
        expect(finalRound.errors.length).assertEqual(0);
        expect(finalRound.nextRoundMatches.length).assertEqual(1);
        expect(finalRound.nextRoundMatches[0].matchId).assertEqual(7);
        expect(finalRound.nextRoundMatches[0].teamAId).assertEqual('T1');
        expect(finalRound.nextRoundMatches[0].teamBId).assertEqual('T5');
      });

      it('winnerNotInMatch_returnsError', 0, () => {
        const rounds: Array<Round> = ScheduleAlgorithm.generateBracket(buildTeamIds(4));
        // 期望：胜者 T9 不在 T1-T2 对阵中 → 校验失败，不生成下一轮
        const results: Array<MatchResultInput> = [
          buildResult(1, 'T9'),
          buildResult(2, 'T3')
        ];
        const advanced: AdvanceResult =
          ScheduleAlgorithm.advanceToNextRound(rounds[0], rounds[1].matches, results);
        expect(advanced.errors.length).assertEqual(1);
        expect(advanced.nextRoundMatches.length).assertEqual(0);
      });

      it('missingResult_returnsError', 0, () => {
        const rounds: Array<Round> = ScheduleAlgorithm.generateBracket(buildTeamIds(4));
        // 期望：缺少第 2 场结果 → 无法推进
        const results: Array<MatchResultInput> = [buildResult(1, 'T1')];
        const advanced: AdvanceResult =
          ScheduleAlgorithm.advanceToNextRound(rounds[0], rounds[1].matches, results);
        expect(advanced.errors.length).assertEqual(1);
        expect(advanced.nextRoundMatches.length).assertEqual(0);
      });

      it('tieScoreWithoutWinner_returnsError', 0, () => {
        const rounds: Array<Round> = ScheduleAlgorithm.generateBracket(buildTeamIds(4));
        // 期望：比分相同且未给胜者 → 无法判定
        const results: Array<MatchResultInput> = [
          buildResult(1, null, 10, 10),
          buildResult(2, 'T3')
        ];
        const advanced: AdvanceResult =
          ScheduleAlgorithm.advanceToNextRound(rounds[0], rounds[1].matches, results);
        expect(advanced.errors.length).assertEqual(1);
        expect(advanced.nextRoundMatches.length).assertEqual(0);
      });

      it('negativeScore_returnsError', 0, () => {
        const rounds: Array<Round> = ScheduleAlgorithm.generateBracket(buildTeamIds(4));
        // 期望：负分非法
        const results: Array<MatchResultInput> = [
          buildResult(1, 'T1', -1, 10),
          buildResult(2, 'T3')
        ];
        const advanced: AdvanceResult =
          ScheduleAlgorithm.advanceToNextRound(rounds[0], rounds[1].matches, results);
        expect(advanced.errors.length).assertEqual(1);
        expect(advanced.nextRoundMatches.length).assertEqual(0);
      });

      it('winnerScoreInconsistent_returnsError', 0, () => {
        const rounds: Array<Round> = ScheduleAlgorithm.generateBracket(buildTeamIds(4));
        // 期望：声明 T1 获胜但比分 10:20 → 胜者与比分不一致
        const results: Array<MatchResultInput> = [
          buildResult(1, 'T1', 10, 20),
          buildResult(2, 'T3')
        ];
        const advanced: AdvanceResult =
          ScheduleAlgorithm.advanceToNextRound(rounds[0], rounds[1].matches, results);
        expect(advanced.errors.length).assertEqual(1);
        expect(advanced.nextRoundMatches.length).assertEqual(0);
      });
    });
  });
}
