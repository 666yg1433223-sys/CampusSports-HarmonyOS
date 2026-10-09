import { RemoteGateway } from '../data/RemoteGateway';
import { common } from '@kit.AbilityKit';
import { Logger } from '../common/utils/Logger';
import { DateTimeUtil } from '../common/utils/DateTimeUtil';
import { Event } from '../model/Event';
import { MatchResult } from '../model/MatchResult';
import { Schedule } from '../model/Schedule';
import { DBHelper } from '../data/DBHelper';
import { MatchResultDao } from '../data/MatchResultDao';
import { TeamDao } from '../data/TeamDao';
import { EventDao } from '../data/EventDao';
import { EventItemDao } from '../data/EventItemDao';
import { EventItem } from '../model/EventItem';
import { Team } from '../model/Team';
import { EventService } from './EventService';
import { RegistrationService, RosterItem } from './RegistrationService';
import { ScheduleService } from './ScheduleService';
import { AuthService } from './AuthService';
import { OperationLogService } from './OperationLogService';
import {
  AdvanceResult,
  BracketMatch,
  MatchResultInput,
  Round,
  ScheduleAlgorithm
} from './ScheduleAlgorithm';

const RESULT_TAG: string = 'ResultService';

/** 比分操作结果：成功与否 + 给用户看的提示文案。 */
export class MatchRecordResult {
  public success: boolean = false;
  public message: string = '';
}

/** 排名中的队伍条目。 */
export class TeamResultEntry {
  public teamId: number = 0;
  public teamName: string = '';
}

/** 结果页单场展示：对阵 + 比分 + 状态。 */
export class RankingMatchView {
  public scheduleId: number = 0;
  public round: number = 1;
  public teamAName: string = '待定';
  public teamBName: string = '待定';
  public scoreA: number | null = null;
  public scoreB: number | null = null;
  public status: string = Schedule.STATUS_SCHEDULED;
}

/** 已结束赛事的排名视图：冠军/亚军/并列季军 + 全部赛果。 */
export class EventRanking {
  public eventId: number = 0;
  public eventName: string = '';
  public hostSchool: string = '';
  public isInterSchool: boolean = false;
  public eventItemId: number = 0;
  public eventItemName: string = '';
  public champion: TeamResultEntry | null = null;
  public runnerUp: TeamResultEntry | null = null;
  public thirdPlaceTeams: Array<TeamResultEntry> = [];
  public matches: Array<RankingMatchView> = [];
}

/**
 * 结果业务服务：比分录入/修改、胜者晋级推进、赛事结束判定与结果/排名查询。
 * 推进规则复用 ScheduleAlgorithm.advanceToNextRound（纯函数）。
 */
export class ResultService {
  public static async getResultBySchedule(context: common.Context, scheduleId: number): Promise<MatchResult | null> {
    await RemoteGateway.initialize(context);
    if (RemoteGateway.isEnabled()) {
      return await RemoteGateway.call<MatchResult | null>('ResultService', 'getResultBySchedule', [scheduleId]);
    }
    await ResultService.ensureReady(context);
    return await new MatchResultDao().findByScheduleId(scheduleId);
  }

  /**
   * 录入一场比赛比分：
   * 1. 校验比赛存在、已排期、未录入、双方对阵已确定、比分合法；
   * 2. 写入 match_result，胜者按比分高低判定；
   * 3. 比赛状态置为 finished；
   * 4. 本轮全部完赛后自动推进下一轮；决赛完赛后赛事置为“已结束”。
   */
  public static async recordMatchResult(context: common.Context, scheduleId: number,
    scoreA: number, scoreB: number): Promise<MatchRecordResult> {
    await RemoteGateway.initialize(context);
    if (RemoteGateway.isEnabled()) {
      return await RemoteGateway.call<MatchRecordResult>('ResultService', 'recordMatchResult', [scheduleId, scoreA, scoreB]);
    }
    const result: MatchRecordResult = new MatchRecordResult();
    await ResultService.ensureReady(context);

    const schedule: Schedule | null = await ScheduleService.getScheduleById(context, scheduleId);
    if (schedule === null) {
      result.message = '比赛不存在';
      return result;
    }
    const boundaryMessage: string = await ResultService.validateScheduleProjectBoundary(schedule);
    if (boundaryMessage !== '') {
      result.message = boundaryMessage;
      return result;
    }
    if (schedule.status === Schedule.STATUS_FINISHED) {
      result.message = '该场比赛已录入比分，请使用“修改”';
      return result;
    }
    if (schedule.status !== Schedule.STATUS_SCHEDULED) {
      result.message = '该场比赛尚未排期';
      return result;
    }
    if (schedule.teamAId === null || schedule.teamBId === null) {
      result.message = '对阵尚未确定，暂无法录入比分';
      return result;
    }
    const existing: MatchResult | null = await ResultService.getResultBySchedule(context, scheduleId);
    if (existing !== null) {
      result.message = '该场比赛已录入比分，请使用“修改”';
      return result;
    }

    const error: string = ResultService.validateScores(scoreA, scoreB);
    if (error !== '') {
      result.message = error;
      return result;
    }

    const teamAId: number = schedule.teamAId;
    const teamBId: number = schedule.teamBId;
    const winnerTeamId: number = scoreA > scoreB ? teamAId : teamBId;
    const matchResult: MatchResult = new MatchResult();
    matchResult.scheduleId = scheduleId;
    matchResult.scoreA = scoreA;
    matchResult.scoreB = scoreB;
    matchResult.winnerTeamId = winnerTeamId;
    matchResult.recordedAt = DateTimeUtil.currentMinuteText();
    await new MatchResultDao().insertMatchResult(matchResult);
    await ScheduleService.updateScheduleStatus(context, scheduleId, Schedule.STATUS_FINISHED);

    const completionScope: string = await ResultService.advanceIfRoundFinished(
      context, schedule.eventId, schedule.eventItemId as number, schedule.round);
    result.success = true;
    if (completionScope === 'event') {
      result.message = '比分已录入，赛事全部项目已结束';
    } else if (completionScope === 'item') {
      result.message = '比分已录入，当前项目已结束';
    } else {
      result.message = '比分已录入，胜者已晋级';
    }
    await ResultService.logScoreChange(context, schedule, scoreA, scoreB, false);
    Logger.info(RESULT_TAG, `Match ${scheduleId} recorded, winner team: ${winnerTeamId}`);
    return result;
  }

  /**
   * 修改已录入的比分（需页面二次确认）：
   * 1. 校验比赛已完赛且存在旧结果；
   * 2. 更新 match_result 与胜者；
   * 3. 清空后续轮次旧结果并从头重新推进，保证晋级对阵与比分一致；
   * 4. 全部完赛则赛事保持“已结束”，否则回退为“进行中”。
   */
  public static async updateMatchResult(context: common.Context, scheduleId: number,
    scoreA: number, scoreB: number): Promise<MatchRecordResult> {
    await RemoteGateway.initialize(context);
    if (RemoteGateway.isEnabled()) {
      return await RemoteGateway.call<MatchRecordResult>('ResultService', 'updateMatchResult', [scheduleId, scoreA, scoreB]);
    }
    const result: MatchRecordResult = new MatchRecordResult();
    await ResultService.ensureReady(context);

    const schedule: Schedule | null = await ScheduleService.getScheduleById(context, scheduleId);
    if (schedule === null) {
      result.message = '比赛不存在';
      return result;
    }
    const boundaryMessage: string = await ResultService.validateScheduleProjectBoundary(schedule);
    if (boundaryMessage !== '') {
      result.message = boundaryMessage;
      return result;
    }
    if (schedule.status !== Schedule.STATUS_FINISHED) {
      result.message = '该场比赛还未完赛，无需修改';
      return result;
    }
    const existing: MatchResult | null = await ResultService.getResultBySchedule(context, scheduleId);
    if (existing === null) {
      result.message = '该场比赛还未录入比分';
      return result;
    }
    if (schedule.teamAId === null || schedule.teamBId === null) {
      result.message = '对阵数据异常，无法修改';
      return result;
    }

    const error: string = ResultService.validateScores(scoreA, scoreB);
    if (error !== '') {
      result.message = error;
      return result;
    }

    const teamAId: number = schedule.teamAId;
    const teamBId: number = schedule.teamBId;
    existing.scoreA = scoreA;
    existing.scoreB = scoreB;
    existing.winnerTeamId = scoreA > scoreB ? teamAId : teamBId;
    existing.recordedAt = DateTimeUtil.currentMinuteText();
    await new MatchResultDao().updateMatchResult(existing);
    await ResultService.recomputeBracket(context, schedule.eventId, schedule.eventItemId as number, schedule.round);

    const fullyFinished: boolean = await ResultService.isEventFullyFinished(context, schedule.eventId);
    result.success = true;
    result.message = fullyFinished ? '比分已修改，赛事结果已更新' : '比分已修改，晋级对阵已重新计算';
    await ResultService.logScoreChange(context, schedule, scoreA, scoreB, true);
    Logger.info(RESULT_TAG, `Match ${scheduleId} updated to ${scoreA}:${scoreB}`);
    return result;
  }

  /**
   * 查询某赛事全部已录入结果（供推进与统计使用）。
   */
  public static async getMatchResultsByEvent(context: common.Context, eventId: number): Promise<Array<MatchResult>> {
    await RemoteGateway.initialize(context);
    if (RemoteGateway.isEnabled()) {
      return await RemoteGateway.call<Array<MatchResult>>('ResultService', 'getMatchResultsByEvent', [eventId]);
    }
    await ResultService.ensureReady(context);
    const results: Array<MatchResult> = [];
    const schedules: Array<Schedule> = await ScheduleService.getScheduleByEvent(context, eventId);
    for (const schedule of schedules) {
      const matchResult: MatchResult | null = await ResultService.getResultBySchedule(context, schedule.id);
      if (matchResult !== null) {
        results.push(matchResult);
      }
    }
    return results;
  }

  /** 查询一个项目的全部已录入比分。 */
  public static async getMatchResultsByEventItem(context: common.Context,
    eventItemId: number): Promise<Array<MatchResult>> {
    await RemoteGateway.initialize(context);
    if (RemoteGateway.isEnabled()) {
      return await RemoteGateway.call<Array<MatchResult>>('ResultService', 'getMatchResultsByEventItem', [eventItemId]);
    }
    await ResultService.ensureReady(context);
    return await ResultService.collectResults(context,
      await ScheduleService.getScheduleByEventItem(context, eventItemId));
  }

  /** 判断某场比赛之后的轮次是否已有比分（修改确认弹窗用）。 */
  public static async hasRecordedDownstreamResults(context: common.Context, eventId: number,
    round: number): Promise<boolean> {
    await RemoteGateway.initialize(context);
    if (RemoteGateway.isEnabled()) {
      return await RemoteGateway.call<boolean>('ResultService', 'hasRecordedDownstreamResults', [eventId, round]);
    }
    await ResultService.ensureReady(context);
    const schedules: Array<Schedule> = await ScheduleService.getScheduleByEvent(context, eventId);
    for (const schedule of schedules) {
      if (schedule.round <= round) {
        continue;
      }
      const matchResult: MatchResult | null = await ResultService.getResultBySchedule(context, schedule.id);
      if (matchResult !== null) {
        return true;
      }
    }
    return false;
  }

  /** 仅检查当前项目后续轮次的比分，不能受同赛事其他项目影响。 */
  public static async hasRecordedDownstreamResultsByEventItem(context: common.Context, eventItemId: number,
    round: number): Promise<boolean> {
    await RemoteGateway.initialize(context);
    if (RemoteGateway.isEnabled()) {
      return await RemoteGateway.call<boolean>('ResultService', 'hasRecordedDownstreamResultsByEventItem', [eventItemId, round]);
    }
    await ResultService.ensureReady(context);
    const schedules: Array<Schedule> = await ScheduleService.getScheduleByEventItem(context, eventItemId);
    for (const schedule of schedules) {
      if (schedule.round > round && await ResultService.getResultBySchedule(context, schedule.id) !== null) {
        return true;
      }
    }
    return false;
  }

  /**
   * 删除某赛事全部比赛结果（重新生成赛程前调用，避免遗留孤立比分）。
   * 只删 match_result，不影响 schedule。
   */
  public static async deleteResultsByEvent(context: common.Context, eventId: number): Promise<number> {
    await RemoteGateway.initialize(context);
    if (RemoteGateway.isEnabled()) {
      return await RemoteGateway.call<number>('ResultService', 'deleteResultsByEvent', [eventId]);
    }
    await ResultService.ensureReady(context);
    const dao: MatchResultDao = new MatchResultDao();
    let deletedCount: number = 0;
    const schedules: Array<Schedule> = await ScheduleService.getScheduleByEvent(context, eventId);
    for (const schedule of schedules) {
      const matchResult: MatchResult | null = await ResultService.getResultBySchedule(context, schedule.id);
      if (matchResult !== null) {
        await dao.deleteById(matchResult.id);
        deletedCount++;
      }
    }
    if (deletedCount > 0) {
      Logger.info(RESULT_TAG, `Deleted ${deletedCount} results of event ${eventId}.`);
    }
    return deletedCount;
  }

  /** 仅删除一个项目的比分，保留同赛事其他项目的结果。 */
  public static async deleteResultsByEventItem(context: common.Context, eventItemId: number): Promise<number> {
    await RemoteGateway.initialize(context);
    if (RemoteGateway.isEnabled()) {
      return await RemoteGateway.call<number>('ResultService', 'deleteResultsByEventItem', [eventItemId]);
    }
    await ResultService.ensureReady(context);
    return await ResultService.deleteResultsForSchedules(
      await ScheduleService.getScheduleByEventItem(context, eventItemId), `event item ${eventItemId}`);
  }

  /** 查询单个已结束赛事的排名与全部赛果；赛事不存在或未结束时返回 null。 */
  public static async getEventRanking(context: common.Context, eventId: number): Promise<EventRanking | null> {
    await RemoteGateway.initialize(context);
    if (RemoteGateway.isEnabled()) {
      return await RemoteGateway.call<EventRanking | null>('ResultService', 'getEventRanking', [eventId]);
    }
    await ResultService.ensureReady(context);
    const event: Event | null = await EventService.getEventDetail(context, eventId);
    if (event === null || event.status !== Event.STATUS_FINISHED) {
      return null;
    }
    const schedules: Array<Schedule> = await ScheduleService.getScheduleByEvent(context, eventId);
    const items: Array<EventItem> = await new EventItemDao().findByEventId(eventId);
    const teamItems: Array<EventItem> = items.filter((item: EventItem): boolean => item.type === EventItem.TYPE_TEAM);
    if (teamItems.length !== 1) {
      Logger.info(RESULT_TAG, `Event ranking ${eventId} skipped because team project is not unique.`);
      return null;
    }
    for (const schedule of schedules) {
      if (schedule.eventItemId === null || schedule.eventItemId !== teamItems[0].id) {
        Logger.info(RESULT_TAG, `Event ranking ${eventId} skipped because schedule project ownership is uncertain.`);
        return null;
      }
    }
    return await ResultService.getEventItemRanking(context, eventId, teamItems[0].id);
  }

  /** 查询一个已完成团体项目的冠军、亚军、并列季军和比赛列表。 */
  public static async getEventItemRanking(context: common.Context, eventId: number,
    eventItemId: number): Promise<EventRanking | null> {
    await RemoteGateway.initialize(context);
    if (RemoteGateway.isEnabled()) {
      return await RemoteGateway.call<EventRanking | null>('ResultService', 'getEventItemRanking', [eventId, eventItemId]);
    }
    await ResultService.ensureReady(context);
    const event: Event | null = await new EventDao().findById(eventId);
    const item: EventItem | null = await new EventItemDao().findById(eventItemId);
    if (event === null || item === null || item.eventId !== eventId || item.type !== EventItem.TYPE_TEAM) {
      return null;
    }
    const schedules: Array<Schedule> = await ScheduleService.getScheduleByEventItem(context, eventItemId);
    const maxRound: number = ResultService.getMaxRound(schedules);
    if (maxRound <= 0 || !await ResultService.areSchedulesFinished(schedules)) {
      return null;
    }
    const roster: Array<RosterItem> = await RegistrationService.getRosterItems(context, eventId, eventItemId, '');
    const ranking: EventRanking = new EventRanking();
    ranking.eventId = eventId;
    ranking.eventName = event.name;
    ranking.hostSchool = event.hostSchool;
    ranking.isInterSchool = event.isInterSchool;
    ranking.eventItemId = eventItemId;
    ranking.eventItemName = item.name;
    for (const schedule of schedules) {
      const view: RankingMatchView = new RankingMatchView();
      view.scheduleId = schedule.id;
      view.round = schedule.round;
      view.teamAName = ResultService.findTeamName(roster, schedule.teamAId);
      view.teamBName = ResultService.findTeamName(roster, schedule.teamBId);
      view.status = schedule.status;
      const matchResult: MatchResult | null = await ResultService.getResultBySchedule(context, schedule.id);
      if (matchResult !== null) {
        view.scoreA = matchResult.scoreA;
        view.scoreB = matchResult.scoreB;
      }
      ranking.matches.push(view);
    }

    const finalMatches: Array<Schedule> = schedules.filter((schedule: Schedule): boolean => schedule.round === maxRound);
    if (finalMatches.length > 0) {
      const finalResult: MatchResult | null = await ResultService.getResultBySchedule(context, finalMatches[0].id);
      if (finalResult !== null && finalResult.winnerTeamId !== null) {
        ranking.champion = ResultService.buildTeamEntry(roster, finalResult.winnerTeamId);
        const loserId: number | null = finalMatches[0].teamAId === finalResult.winnerTeamId ?
          finalMatches[0].teamBId : finalMatches[0].teamAId;
        if (loserId !== null) {
          ranking.runnerUp = ResultService.buildTeamEntry(roster, loserId);
        }
      }
    }

    // 单淘汰无季军赛：半决赛（决赛前一轮）负者并列季军。
    if (maxRound > 1) {
      const semiFinalSchedules: Array<Schedule> =
        schedules.filter((schedule: Schedule): boolean => schedule.round === maxRound - 1);
      for (const semiFinal of semiFinalSchedules) {
        const matchResult: MatchResult | null = await ResultService.getResultBySchedule(context, semiFinal.id);
        if (matchResult === null || matchResult.winnerTeamId === null) {
          continue;
        }
        const loserId: number | null = semiFinal.teamAId === matchResult.winnerTeamId ?
          semiFinal.teamBId : semiFinal.teamAId;
        if (loserId !== null) {
          ranking.thirdPlaceTeams.push(ResultService.buildTeamEntry(roster, loserId));
        }
      }
    }
    return ranking;
  }

  /** 查询当前页面兼容的赛事级排名：一个赛事最多一条，多团体项目安全跳过。 */
  public static async getFinishedEventRankings(context: common.Context): Promise<Array<EventRanking>> {
    await RemoteGateway.initialize(context);
    if (RemoteGateway.isEnabled()) {
      return await RemoteGateway.call<Array<EventRanking>>('ResultService', 'getFinishedEventRankings', []);
    }
    await ResultService.ensureReady(context);
    const events: Array<Event> = await EventService.getEventList(context);
    const rankings: Array<EventRanking> = [];
    for (const event of events) {
      if (event.status !== Event.STATUS_FINISHED) {
        continue;
      }
      const ranking: EventRanking | null = await ResultService.getEventRanking(context, event.id);
      if (ranking !== null) {
        rankings.push(ranking);
      }
    }
    return rankings;
  }

  /** 查询全部已完成团体项目的排名，供 S2-01C 项目级页面接入。 */
  public static async getFinishedEventItemRankings(context: common.Context): Promise<Array<EventRanking>> {
    await RemoteGateway.initialize(context);
    if (RemoteGateway.isEnabled()) {
      return await RemoteGateway.call<Array<EventRanking>>('ResultService', 'getFinishedEventItemRankings', []);
    }
    await ResultService.ensureReady(context);
    const events: Array<Event> = await EventService.getEventList(context);
    const rankings: Array<EventRanking> = [];
    for (const event of events) {
      const items: Array<EventItem> = await new EventItemDao().findByEventId(event.id);
      for (const item of items) {
        if (item.type !== EventItem.TYPE_TEAM) {
          continue;
        }
        const ranking: EventRanking | null = await ResultService.getEventItemRanking(context, event.id, item.id);
        if (ranking !== null) {
          rankings.push(ranking);
        }
      }
    }
    return rankings;
  }

  /**
   * 比分校验（录入/修改共用）：
   * 非负整数、双方至少一方有分、单淘汰不允许平分。
   */
  private static validateScores(scoreA: number, scoreB: number): string {
    if (Number.isNaN(scoreA) || !Number.isInteger(scoreA) || scoreA < 0) {
      return '比分必须是非负整数';
    }
    if (Number.isNaN(scoreB) || !Number.isInteger(scoreB) || scoreB < 0) {
      return '比分必须是非负整数';
    }
    if (scoreA === 0 && scoreB === 0) {
      return '双方至少一方有分';
    }
    if (scoreA === scoreB) {
      return '单淘汰赛双方比分不能相同';
    }
    return '';
  }

  /**
   * 录完一场后推进：
   * 决赛（最后一轮）完赛 → 赛事置为“已结束”并返回 true；
   * 非决赛且本轮已全部完赛 → 用 ScheduleAlgorithm 推进下一轮对阵。
   */
  private static async advanceIfRoundFinished(context: common.Context, eventId: number, eventItemId: number,
    round: number): Promise<string> {
    const schedules: Array<Schedule> = await ScheduleService.getScheduleByEventItem(context, eventItemId);
    const maxRound: number = ResultService.getMaxRound(schedules);
    if (maxRound <= 0) {
      return '';
    }
    if (round >= maxRound) {
      await ResultService.updateEventCompletionStatus(context, eventId);
      Logger.info(RESULT_TAG, `Event ${eventId} item ${eventItemId} finished by final round result.`);
      const event: Event | null = await EventService.getEventDetail(context, eventId);
      return event !== null && event.status === Event.STATUS_FINISHED ? 'event' : 'item';
    }
    if (ResultService.isRoundFinished(schedules, round)) {
      await ResultService.advanceToNextRound(context, eventId, eventItemId, schedules, round, maxRound);
    }
    return '';
  }

  /** 修改比分后的整体重推：清空后续轮次结果与对阵，再从被修改轮次逐轮推进。 */
  private static async recomputeBracket(context: common.Context, eventId: number, eventItemId: number,
    modifiedRound: number): Promise<void> {
    const schedules: Array<Schedule> = await ScheduleService.getScheduleByEventItem(context, eventItemId);
    const maxRound: number = ResultService.getMaxRound(schedules);
    if (maxRound <= 0) {
      return;
    }

    const dao: MatchResultDao = new MatchResultDao();
    for (const schedule of schedules) {
      if (schedule.round <= modifiedRound) {
        continue;
      }
      const matchResult: MatchResult | null = await ResultService.getResultBySchedule(context, schedule.id);
      if (matchResult !== null) {
        await dao.deleteById(matchResult.id);
      }
      if (schedule.teamAId !== null || schedule.teamBId !== null ||
        schedule.status !== Schedule.STATUS_SCHEDULED) {
        await ScheduleService.updateScheduleTeams(context, schedule.id, null, null);
        await ScheduleService.updateScheduleStatus(context, schedule.id, Schedule.STATUS_SCHEDULED);
      }
    }

    for (let round: number = modifiedRound; round < maxRound; round++) {
      const currentSchedules: Array<Schedule> = await ScheduleService.getScheduleByEventItem(context, eventItemId);
      if (ResultService.isRoundFinished(currentSchedules, round)) {
        await ResultService.advanceToNextRound(context, eventId, eventItemId, currentSchedules, round, maxRound);
      } else {
        const nextSchedules: Array<Schedule> =
          currentSchedules.filter((schedule: Schedule): boolean => schedule.round === round + 1);
        for (const next of nextSchedules) {
          await ScheduleService.updateScheduleTeams(context, next.id, null, null);
        }
      }
    }

    const event: Event | null = await EventService.getEventDetail(context, eventId);
    if (event === null) {
      return;
    }
    const fullyFinished: boolean = await ResultService.isEventFullyFinished(context, eventId);
    if (fullyFinished && event.status !== Event.STATUS_FINISHED) {
      await EventService.updateEventStatus(context, eventId, Event.STATUS_FINISHED);
    } else if (!fullyFinished && event.status === Event.STATUS_FINISHED) {
      await EventService.updateEventStatus(context, eventId, Event.STATUS_ONGOING);
    }
  }

  /** 用当前轮已录入结果推进下一轮对阵（算法纯函数封装）。 */
  private static async advanceToNextRound(context: common.Context, eventId: number, eventItemId: number,
    schedules: Array<Schedule>, round: number, maxRound: number): Promise<void> {
    const teamIds: Array<string> = await ResultService.getRosterTeamIds(context, eventId, eventItemId);
    const currentRound: Round = ResultService.buildRound(schedules, round, teamIds);
    const nextMatches: Array<BracketMatch> = ResultService.buildRoundMatches(schedules, round + 1);
    const results: Array<MatchResultInput> = [];
    for (const match of currentRound.matches) {
      const matchResult: MatchResult | null = await ResultService.getResultBySchedule(context, match.matchId);
      if (matchResult !== null) {
        results.push(ResultService.buildResultInput(matchResult, match.matchId));
      }
    }

    const advanced: AdvanceResult = ScheduleAlgorithm.advanceToNextRound(currentRound, nextMatches, results);
    if (advanced.errors.length > 0) {
      Logger.error(RESULT_TAG, `Advance failed for event ${eventId}, item ${eventItemId}: ${advanced.errors.join('; ')}`);
      return;
    }
    for (const next of advanced.nextRoundMatches) {
      const target: Schedule | undefined =
        schedules.find((schedule: Schedule): boolean => schedule.id === next.matchId);
      if (target !== undefined) {
        await ScheduleService.updateScheduleTeams(context, target.id,
          ResultService.toNullableTeamId(next.teamAId), ResultService.toNullableTeamId(next.teamBId));
      }
    }
    Logger.info(RESULT_TAG, `Event ${eventId} item ${eventItemId} round ${round} advanced to round ${round + 1}.`);
  }

  private static buildRound(schedules: Array<Schedule>, round: number,
    teamIds: Array<string>): Round {
    const roundObj: Round = new Round();
    roundObj.roundNumber = round;
    roundObj.matches = ResultService.buildRoundMatches(schedules, round);
    if (round === ScheduleAlgorithm.FIRST_ROUND) {
      const bracket: Array<Round> = ScheduleAlgorithm.generateBracket(teamIds);
      if (bracket.length > 0) {
        for (const byeTeamId of bracket[0].byes) {
          roundObj.byes.push(byeTeamId);
        }
      }
    }
    return roundObj;
  }

  private static buildRoundMatches(schedules: Array<Schedule>, round: number): Array<BracketMatch> {
    const matches: Array<BracketMatch> = [];
    for (const schedule of schedules) {
      if (schedule.round !== round) {
        continue;
      }
      const match: BracketMatch = new BracketMatch();
      match.matchId = schedule.id;
      match.round = round;
      match.teamAId = schedule.teamAId === null ? null : schedule.teamAId.toString();
      match.teamBId = schedule.teamBId === null ? null : schedule.teamBId.toString();
      matches.push(match);
    }
    return matches;
  }

  private static buildResultInput(matchResult: MatchResult, matchId: number): MatchResultInput {
    const input: MatchResultInput = new MatchResultInput();
    input.matchId = matchId;
    input.scoreA = matchResult.scoreA;
    input.scoreB = matchResult.scoreB;
    input.winnerTeamId = matchResult.winnerTeamId === null ? null : matchResult.winnerTeamId.toString();
    return input;
  }

  private static isRoundFinished(schedules: Array<Schedule>, round: number): boolean {
    let hasMatches: boolean = false;
    for (const schedule of schedules) {
      if (schedule.round !== round) {
        continue;
      }
      hasMatches = true;
      if (schedule.status !== Schedule.STATUS_FINISHED) {
        return false;
      }
    }
    return hasMatches;
  }

  private static async collectResults(context: common.Context,
    schedules: Array<Schedule>): Promise<Array<MatchResult>> {
    const results: Array<MatchResult> = [];
    for (const schedule of schedules) {
      const matchResult: MatchResult | null = await ResultService.getResultBySchedule(context, schedule.id);
      if (matchResult !== null) {
        results.push(matchResult);
      }
    }
    return results;
  }

  private static async deleteResultsForSchedules(schedules: Array<Schedule>, scope: string): Promise<number> {
    const dao: MatchResultDao = new MatchResultDao();
    let deletedCount: number = 0;
    for (const schedule of schedules) {
      const matchResult: MatchResult | null = await dao.findByScheduleId(schedule.id);
      if (matchResult !== null) {
        await dao.deleteById(matchResult.id);
        deletedCount++;
      }
    }
    if (deletedCount > 0) {
      Logger.info(RESULT_TAG, `Deleted ${deletedCount} results of ${scope}.`);
    }
    return deletedCount;
  }

  private static areSchedulesFinished(schedules: Array<Schedule>): boolean {
    if (schedules.length === 0) {
      return false;
    }
    return schedules.every((schedule: Schedule): boolean => schedule.status === Schedule.STATUS_FINISHED);
  }

  /** 从赛程本身取得项目边界，任何不完整归属都在首次写入前拒绝。 */
  private static async validateScheduleProjectBoundary(schedule: Schedule): Promise<string> {
    if (schedule.eventItemId === null) {
      return '旧赛程项目归属未确定，请重新生成赛程';
    }
    const item: EventItem | null = await new EventItemDao().findById(schedule.eventItemId);
    if (item === null) {
      return '赛程所属项目不存在，请重新生成赛程';
    }
    if (item.eventId !== schedule.eventId) {
      return '赛程项目不属于当前赛事，请重新生成赛程';
    }
    if (item.type !== EventItem.TYPE_TEAM) {
      return '赛程所属项目不是团体项目，无法录入淘汰赛比分';
    }
    if (schedule.teamAId === null || schedule.teamBId === null) {
      return '';
    }
    const teamDao: TeamDao = new TeamDao();
    const teamA: Team | null = await teamDao.findById(schedule.teamAId);
    const teamB: Team | null = await teamDao.findById(schedule.teamBId);
    if (teamA === null || teamB === null) {
      return '对阵队伍不存在，无法录入比分';
    }
    if (teamA.eventItemId !== schedule.eventItemId || teamB.eventItemId !== schedule.eventItemId) {
      return '对阵队伍不属于当前项目，无法录入比分';
    }
    return '';
  }

  private static async updateEventCompletionStatus(context: common.Context, eventId: number): Promise<void> {
    const fullyFinished: boolean = await ResultService.isEventFullyFinished(context, eventId);
    const event: Event | null = await EventService.getEventDetail(context, eventId);
    if (event === null) {
      return;
    }
    if (fullyFinished && event.status !== Event.STATUS_FINISHED) {
      await EventService.updateEventStatus(context, eventId, Event.STATUS_FINISHED);
    } else if (!fullyFinished && event.status === Event.STATUS_FINISHED) {
      await EventService.updateEventStatus(context, eventId, Event.STATUS_ONGOING);
    }
  }

  private static async isEventFullyFinished(context: common.Context, eventId: number): Promise<boolean> {
    const schedules: Array<Schedule> = await ScheduleService.getScheduleByEvent(context, eventId);
    const itemDao: EventItemDao = new EventItemDao();
    const items: Array<EventItem> = await itemDao.findByEventId(eventId);
    const itemIds: Array<number> = items.map((item: EventItem): number => item.id);
    for (const schedule of schedules) {
      if (schedule.status !== Schedule.STATUS_FINISHED) {
        if (schedule.eventItemId === null || !itemIds.includes(schedule.eventItemId)) {
          Logger.info(RESULT_TAG, `Event ${eventId} remains ongoing because an unfinished schedule has invalid project ownership.`);
        } else {
          Logger.info(RESULT_TAG, `Event ${eventId} remains ongoing because schedule ${schedule.id} is unfinished.`);
        }
        return false;
      }
    }
    let hasSchedulableTeamItem: boolean = false;
    for (const item of items) {
      if (item.type !== EventItem.TYPE_TEAM) {
        continue;
      }
      const approvedTeamIds: Array<number> = await ResultService.getApprovedRosterTeamIds(
        context, eventId, item.id);
      if (approvedTeamIds.length < 2) {
        continue;
      }
      hasSchedulableTeamItem = true;
      const itemSchedules: Array<Schedule> = await ScheduleService.getScheduleByEventItem(context, item.id);
      if (itemSchedules.length === 0 || !await ResultService.areSchedulesFinished(itemSchedules)) {
        return false;
      }
    }
    return hasSchedulableTeamItem;
  }

  private static async getApprovedRosterTeamIds(context: common.Context, eventId: number,
    eventItemId: number): Promise<Array<number>> {
    const roster: Array<RosterItem> = await RegistrationService.getRosterItems(context, eventId, eventItemId, '');
    const teamIds: Array<number> = [];
    for (const rosterItem of roster) {
      if (rosterItem.teamId > 0 && !teamIds.includes(rosterItem.teamId)) {
        teamIds.push(rosterItem.teamId);
      }
    }
    return teamIds;
  }

  private static getMaxRound(schedules: Array<Schedule>): number {
    let maxRound: number = 0;
    for (const schedule of schedules) {
      if (schedule.round > maxRound) {
        maxRound = schedule.round;
      }
    }
    return maxRound;
  }

  private static async getRosterTeamIds(context: common.Context, eventId: number,
    eventItemId: number): Promise<Array<string>> {
    const approvedTeamIds: Array<number> = await ResultService.getApprovedRosterTeamIds(context, eventId, eventItemId);
    const teamIds: Array<string> = [];
    for (const teamId of approvedTeamIds) {
      teamIds.push(teamId.toString());
    }
    return teamIds;
  }

  private static findTeamName(roster: Array<RosterItem>, teamId: number | null): string {
    if (teamId === null) {
      return '待定';
    }
    for (const item of roster) {
      if (item.teamId === teamId && item.teamName !== '') {
        return item.teamName;
      }
    }
    return `队伍${teamId}`;
  }

  private static buildTeamEntry(roster: Array<RosterItem>, teamId: number): TeamResultEntry {
    const entry: TeamResultEntry = new TeamResultEntry();
    entry.teamId = teamId;
    entry.teamName = ResultService.findTeamName(roster, teamId);
    return entry;
  }

  private static toNullableTeamId(value: string | null): number | null {
    return value === null ? null : Number(value);
  }

  /**
   * 比分埋点：录入/修改成功后写操作日志（失败不影响业务结果，OperationLogService 内部已容错）。
   */
  private static async logScoreChange(context: common.Context, schedule: Schedule,
    scoreA: number, scoreB: number, isUpdate: boolean): Promise<void> {
    try {
      const operator = await AuthService.getCurrentUser(context);
      const event = await EventService.getEventDetail(context, schedule.eventId);
      const teamDao: TeamDao = new TeamDao();
      const teamA = schedule.teamAId === null ? null : await teamDao.findById(schedule.teamAId);
      const teamB = schedule.teamBId === null ? null : await teamDao.findById(schedule.teamBId);
      const nameA: string = teamA === null ? '待定' : teamA.name;
      const nameB: string = teamB === null ? '待定' : teamB.name;
      const eventName: string = event === null ? '' : event.name;
      const target: string = `${eventName} · 第${schedule.round}轮 ${nameA} vs ${nameB}`;
      const detail: string = isUpdate ? `修改比分 ${scoreA} : ${scoreB}` : `录入比分 ${scoreA} : ${scoreB}`;
      await OperationLogService.record(context, operator,
        isUpdate ? OperationLogService.ACTION_UPDATE_SCORE : OperationLogService.ACTION_RECORD_SCORE,
        target, detail);
    } catch (err) {
      Logger.error(RESULT_TAG, `Log score change failed: ${JSON.stringify(err)}`);
    }
  }

  private static async ensureReady(context: common.Context): Promise<void> {
    await DBHelper.getInstance().init(context);
  }
}
