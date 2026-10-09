import { RemoteGateway } from '../data/RemoteGateway';
import { common } from '@kit.AbilityKit';
import { Schedule } from '../model/Schedule';
import { DBHelper } from '../data/DBHelper';
import { ScheduleDao } from '../data/ScheduleDao';
import { EventDao } from '../data/EventDao';
import { EventItemDao } from '../data/EventItemDao';
import { TeamDao } from '../data/TeamDao';
import { EventItem } from '../model/EventItem';
import { Team } from '../model/Team';
import { MatchResultDao } from '../data/MatchResultDao';
import { RegistrationService, RosterItem } from './RegistrationService';
import { Logger } from '../common/utils/Logger';
import {
  ScheduleAlgorithm,
  VenueInput,
  TimeSlotInput,
  Conflict
} from './ScheduleAlgorithm';

const SCHEDULE_TAG: string = 'ScheduleService';

/** 赛程生成结果：成功与否、提示文案、保存场次与冲突明细。 */
export class ScheduleGenerationResult {
  public success: boolean = false;
  public message: string = '';
  public savedCount: number = 0;
  public unscheduledCount: number = 0;
  public conflicts: Array<Conflict> = [];
}

/**
 * 赛程业务服务：查询赛程、生成并保存单淘汰赛程。
 * 编排策略在 ScheduleAlgorithm 纯函数实现，本服务只负责校验结果并写入 schedule 表。
 */
export class ScheduleService {
  /** 实况窗读取项目参赛单位，联网时与赛事和赛程保持同一数据来源。 */
  public static async getTeamsByEventItem(context: common.Context, eventItemId: number): Promise<Array<Team>> {
    await RemoteGateway.initialize(context);
    if (RemoteGateway.isEnabled()) {
      return await RemoteGateway.call<Array<Team>>('ScheduleService', 'getTeamsByEventItem', [eventItemId]);
    }
    await ScheduleService.ensureReady(context);
    return await new TeamDao().findByEventItemId(eventItemId);
  }

  public static async getScheduleByEvent(context: common.Context, eventId: number): Promise<Array<Schedule>> {
    await RemoteGateway.initialize(context);
    if (RemoteGateway.isEnabled()) {
      return await RemoteGateway.call<Array<Schedule>>('ScheduleService', 'getScheduleByEvent', [eventId]);
    }
    await ScheduleService.ensureReady(context);
    return await new ScheduleDao().findByEventId(eventId);
  }

  /** 查询一个团体项目的赛程；项目级流程不得退回整赛事查询。 */
  public static async getScheduleByEventItem(context: common.Context, eventItemId: number): Promise<Array<Schedule>> {
    await RemoteGateway.initialize(context);
    if (RemoteGateway.isEnabled()) {
      return await RemoteGateway.call<Array<Schedule>>('ScheduleService', 'getScheduleByEventItem', [eventItemId]);
    }
    await ScheduleService.ensureReady(context);
    return await new ScheduleDao().findByEventItemId(eventItemId);
  }

  /** 查询单场比赛（结果录入/修改前读取对阵与状态）。 */
  public static async getScheduleById(context: common.Context, scheduleId: number): Promise<Schedule | null> {
    await RemoteGateway.initialize(context);
    if (RemoteGateway.isEnabled()) {
      return await RemoteGateway.call<Schedule | null>('ScheduleService', 'getScheduleById', [scheduleId]);
    }
    await ScheduleService.ensureReady(context);
    return await new ScheduleDao().findById(scheduleId);
  }

  /**
   * 更新某场比赛的对阵双方，供结果推进后填充下一轮使用；
   * 传入 null 表示清空尚未确定的占位对阵。
   */
  public static async updateScheduleTeams(context: common.Context, scheduleId: number,
    teamAId: number | null, teamBId: number | null): Promise<boolean> {
    await RemoteGateway.initialize(context);
    if (RemoteGateway.isEnabled()) {
      return await RemoteGateway.call<boolean>('ScheduleService', 'updateScheduleTeams', [scheduleId, teamAId, teamBId]);
    }
    await ScheduleService.ensureReady(context);
    const dao: ScheduleDao = new ScheduleDao();
    const schedule: Schedule | null = await dao.findById(scheduleId);
    if (schedule === null) {
      return false;
    }
    schedule.teamAId = teamAId;
    schedule.teamBId = teamBId;
    const updatedCount: number = await dao.updateSchedule(schedule);
    return updatedCount > 0;
  }

  /** 更新某场比赛状态（scheduled / finished）。 */
  public static async updateScheduleStatus(context: common.Context, scheduleId: number,
    status: string): Promise<boolean> {
    await RemoteGateway.initialize(context);
    if (RemoteGateway.isEnabled()) {
      return await RemoteGateway.call<boolean>('ScheduleService', 'updateScheduleStatus', [scheduleId, status]);
    }
    await ScheduleService.ensureReady(context);
    const dao: ScheduleDao = new ScheduleDao();
    const schedule: Schedule | null = await dao.findById(scheduleId);
    if (schedule === null) {
      return false;
    }
    schedule.status = status;
    const updatedCount: number = await dao.updateSchedule(schedule);
    return updatedCount > 0;
  }

  /**
   * 生成并保存赛程：
   * 1. 用 ScheduleAlgorithm 生成对阵并排期；
   * 2. 冲突检测：存在冲突不保存并返回冲突明细；
   * 3. 时间段不足：存在未排期场次不保存；
   * 4. 校验通过后删除旧赛程，逐场写入 schedule（status=scheduled）。
   */
  public static async generateAndSaveSchedule(context: common.Context, eventId: number,
    teamIds: Array<string>, venues: Array<VenueInput>,
    slots: Array<TimeSlotInput>): Promise<ScheduleGenerationResult> {
    await RemoteGateway.initialize(context);
    if (RemoteGateway.isEnabled()) {
      return await RemoteGateway.call<ScheduleGenerationResult>('ScheduleService', 'generateAndSaveSchedule', [eventId, teamIds, venues, slots]);
    }
    await ScheduleService.ensureReady(context);
    const result: ScheduleGenerationResult = new ScheduleGenerationResult();
    const eventItemId: number | null = await ScheduleService.resolveUniqueEventItemId(teamIds);
    if (eventItemId === null) {
      result.message = '队伍项目归属不唯一或队伍不存在，无法生成混合项目赛程';
      return result;
    }
    return await ScheduleService.generateAndSaveScheduleByEventItem(
      context, eventId, eventItemId, teamIds, venues, slots);
  }

  /** 按项目生成单淘汰赛程；所有校验均在删除或写入前完成。 */
  public static async generateAndSaveScheduleByEventItem(context: common.Context, eventId: number,
    eventItemId: number, teamIds: Array<string>, venues: Array<VenueInput>,
    slots: Array<TimeSlotInput>): Promise<ScheduleGenerationResult> {
    await RemoteGateway.initialize(context);
    if (RemoteGateway.isEnabled()) {
      return await RemoteGateway.call<ScheduleGenerationResult>('ScheduleService', 'generateAndSaveScheduleByEventItem', [eventId, eventItemId, teamIds, venues, slots]);
    }
    const result: ScheduleGenerationResult = new ScheduleGenerationResult();
    await ScheduleService.ensureReady(context);
    const validationMessage: string = await ScheduleService.validateGenerationRequest(
      context, eventId, eventItemId, teamIds);
    if (validationMessage !== '') {
      result.message = validationMessage;
      return result;
    }

    const availableSlots: Array<TimeSlotInput> = await ScheduleService.excludeOccupiedSlots(
      context, eventId, eventItemId, slots);
    const bracket = ScheduleAlgorithm.generateBracket(teamIds);
    if (bracket.length === 0) {
      result.message = '参赛队伍不足，无法生成赛程';
      return result;
    }
    const scheduleResult = ScheduleAlgorithm.scheduleBracket(bracket, venues, availableSlots);
    result.unscheduledCount = scheduleResult.unscheduled.length;
    const conflicts: Array<Conflict> = ScheduleAlgorithm.detectConflicts(scheduleResult.scheduled);
    result.conflicts = conflicts;
    if (conflicts.length > 0) {
      result.message = `排期存在 ${conflicts.length} 处冲突，未保存`;
      return result;
    }
    if (scheduleResult.unscheduled.length > 0) {
      result.message = `可用时间段不足或与其他项目场地时刻冲突，仍有 ${scheduleResult.unscheduled.length} 场未排期，未保存`;
      return result;
    }

    const oldSchedules: Array<Schedule> = await new ScheduleDao().findByEventItemId(eventItemId);
    const oldScheduleIds: Array<number> = oldSchedules.map((schedule: Schedule): number => schedule.id);
    await DBHelper.getInstance().runInTransaction(async (): Promise<void> => {
      await new MatchResultDao().deleteByScheduleIds(oldScheduleIds);
      await new ScheduleDao().deleteByEventItemId(eventItemId);
      for (const match of scheduleResult.scheduled) {
        const schedule: Schedule = new Schedule();
        schedule.eventId = eventId;
        schedule.eventItemId = eventItemId;
        schedule.round = match.round;
        schedule.teamAId = ScheduleService.toNullableId(match.teamAId);
        schedule.teamBId = ScheduleService.toNullableId(match.teamBId);
        schedule.venueId = match.venueId === '' ? null : Number(match.venueId);
        schedule.matchTime = `${match.date} ${match.startTime}`;
        schedule.status = Schedule.STATUS_SCHEDULED;
        await new ScheduleDao().insertSchedule(schedule);
        result.savedCount++;
      }
    });
    result.success = true;
    result.message = `赛程生成成功，共 ${result.savedCount} 场`;
    Logger.info(SCHEDULE_TAG, `Schedule generated for event ${eventId}, item ${eventItemId}, matches: ${result.savedCount}`);
    return result;
  }

  /** 删除某赛事的全部赛程记录（重新生成前调用），返回删除条数。 */
  public static async deleteSchedulesByEvent(context: common.Context, eventId: number): Promise<number> {
    await RemoteGateway.initialize(context);
    if (RemoteGateway.isEnabled()) {
      return await RemoteGateway.call<number>('ScheduleService', 'deleteSchedulesByEvent', [eventId]);
    }
    await ScheduleService.ensureReady(context);
    const dao: ScheduleDao = new ScheduleDao();
    const existing: Array<Schedule> = await dao.findByEventId(eventId);
    let deletedCount: number = 0;
    for (const schedule of existing) {
      await dao.deleteById(schedule.id);
      deletedCount++;
    }
    if (deletedCount > 0) {
      Logger.info(SCHEDULE_TAG, `Deleted ${deletedCount} schedules of event ${eventId}.`);
    }
    return deletedCount;
  }

  /** 仅删除一个项目的赛程；重新生成项目时必须使用本方法。 */
  public static async deleteSchedulesByEventItem(context: common.Context, eventItemId: number): Promise<number> {
    await RemoteGateway.initialize(context);
    if (RemoteGateway.isEnabled()) {
      return await RemoteGateway.call<number>('ScheduleService', 'deleteSchedulesByEventItem', [eventItemId]);
    }
    await ScheduleService.ensureReady(context);
    const deletedCount: number = await new ScheduleDao().deleteByEventItemId(eventItemId);
    if (deletedCount > 0) {
      Logger.info(SCHEDULE_TAG, `Deleted ${deletedCount} schedules of event item ${eventItemId}.`);
    }
    return deletedCount;
  }

  private static async validateGenerationRequest(context: common.Context, eventId: number,
    eventItemId: number, teamIds: Array<string>): Promise<string> {
    if (!Number.isInteger(eventItemId) || eventItemId <= 0) {
      return '项目编号无效';
    }
    const event = await new EventDao().findById(eventId);
    if (event === null) {
      return '赛事不存在';
    }
    const item: EventItem | null = await new EventItemDao().findById(eventItemId);
    if (item === null) {
      return '项目不存在';
    }
    if (item.eventId !== eventId) {
      return '项目不属于当前赛事';
    }
    if (item.type !== EventItem.TYPE_TEAM) {
      return '仅团体项目可以生成淘汰赛程';
    }
    if (teamIds.length < 2) {
      return '参赛队伍至少需要两支';
    }
    const numericIds: Array<number> = [];
    for (const teamIdText of teamIds) {
      const teamId: number = Number(teamIdText);
      if (!Number.isInteger(teamId) || teamId <= 0) {
        return '队伍编号必须是有效正整数';
      }
      if (numericIds.includes(teamId)) {
        return '参赛队伍不能重复';
      }
      numericIds.push(teamId);
    }
    const teamDao: TeamDao = new TeamDao();
    for (const teamId of numericIds) {
      const team: Team | null = await teamDao.findById(teamId);
      if (team === null) {
        return '存在不存在的队伍，未生成赛程';
      }
      if (team.eventItemId !== eventItemId) {
        return '存在不属于当前项目的队伍，未生成赛程';
      }
    }
    const roster: Array<RosterItem> = await RegistrationService.getRosterItems(context, eventId, eventItemId, '');
    const approvedTeamIds: Array<number> = [];
    for (const rosterItem of roster) {
      if (rosterItem.teamId > 0 && !approvedTeamIds.includes(rosterItem.teamId)) {
        approvedTeamIds.push(rosterItem.teamId);
      }
    }
    for (const teamId of numericIds) {
      if (!approvedTeamIds.includes(teamId)) {
        return '存在未通过审核或未进入已审核名单的队伍，未生成赛程';
      }
    }
    return '';
  }

  private static async resolveUniqueEventItemId(teamIds: Array<string>): Promise<number | null> {
    if (teamIds.length < 2) {
      return null;
    }
    const teamDao: TeamDao = new TeamDao();
    let eventItemId: number | null = null;
    const seen: Array<number> = [];
    for (const teamIdText of teamIds) {
      const teamId: number = Number(teamIdText);
      if (!Number.isInteger(teamId) || teamId <= 0 || seen.includes(teamId)) {
        return null;
      }
      seen.push(teamId);
      const team: Team | null = await teamDao.findById(teamId);
      if (team === null) {
        return null;
      }
      if (eventItemId === null) {
        eventItemId = team.eventItemId;
      } else if (eventItemId !== team.eventItemId) {
        return null;
      }
    }
    return eventItemId;
  }

  private static async excludeOccupiedSlots(context: common.Context, eventId: number, eventItemId: number,
    slots: Array<TimeSlotInput>): Promise<Array<TimeSlotInput>> {
    const eventSchedules: Array<Schedule> = await ScheduleService.getScheduleByEvent(context, eventId);
    const occupied: Array<Schedule> = eventSchedules.filter((schedule: Schedule): boolean =>
      schedule.eventItemId !== eventItemId && schedule.venueId !== null && schedule.matchTime !== '');
    return slots.filter((slot: TimeSlotInput): boolean => {
      const slotVenueId: number = Number(slot.venueId);
      const slotTime: string = `${slot.date} ${slot.startTime}`;
      return !occupied.some((schedule: Schedule): boolean =>
        schedule.venueId === slotVenueId && schedule.matchTime === slotTime);
    });
  }

  private static toNullableId(value: string | null): number | null {
    return value === null ? null : Number(value);
  }

  private static async ensureReady(context: common.Context): Promise<void> {
    await DBHelper.getInstance().init(context);
  }
}
