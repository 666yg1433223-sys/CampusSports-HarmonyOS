import { RemoteGateway } from '../data/RemoteGateway';
import { common } from '@kit.AbilityKit';
import { Logger } from '../common/utils/Logger';
import { DateTimeUtil } from '../common/utils/DateTimeUtil';
import { RegistrationEligibility } from '../common/utils/RegistrationEligibility';
import { Event } from '../model/Event';
import { EventItem } from '../model/EventItem';
import { Registration } from '../model/Registration';
import { Team } from '../model/Team';
import { TeamMember } from '../model/TeamMember';
import { DBHelper } from '../data/DBHelper';
import { EventDao } from '../data/EventDao';
import { EventItemDao } from '../data/EventItemDao';
import { RegistrationDao } from '../data/RegistrationDao';
import { TeamDao } from '../data/TeamDao';
import { TeamMemberDao } from '../data/TeamMemberDao';
import { ScheduleDao } from '../data/ScheduleDao';
import { MatchResultDao } from '../data/MatchResultDao';
import { VenueDao } from '../data/VenueDao';
import { User } from '../model/User';
import { UserDao } from '../data/UserDao';
import { Schedule } from '../model/Schedule';
import { AuthService } from './AuthService';
import { OperationLogService } from './OperationLogService';

const REG_TAG: string = 'RegistrationService';

/**
 * 报名操作结果。
 */
export class RegistrationResult {
  public success: boolean = false;
  public message: string = '';
  public registration: Registration | null = null;
}

/**
 * “我的赛事”列表项：报名记录 + 项目名 + 赛事名 + 队伍名。
 * 页面只依赖该视图，不直接查询数据库。
 */
export class MyRegistrationItem {
  public registrationId: number = 0;
  public eventItemId: number = 0;
  public eventId: number = 0;
  public itemName: string = '';
  public projectType: string = '';
  public eventName: string = '';
  public teamName: string = '';
  public status: string = Registration.STATUS_PENDING;
  public createdAt: string = '';
  /** 驳回原因（仅已驳回记录可能非空） */
  public rejectReason: string = '';
}

/**
 * 管理员审核列表项：报名记录 + 姓名/账号 + 项目名 + 队伍名。
 */
export class RegistrationAuditItem {
  public registrationId: number = 0;
  public eventItemId: number = 0;
  public userId: number = 0;
  public teamId: number = 0;
  public userName: string = '';
  public account: string = '';
  public className: string = '';
  public itemName: string = '';
  public teamName: string = '';
  public status: string = Registration.STATUS_PENDING;
  public createdAt: string = '';
  /** 驳回原因（仅已驳回记录可能非空） */
  public rejectReason: string = '';
}

/**
 * 参赛名单项：只包含已通过报名的用户信息。
 */
export class RosterItem {
  public registrationId: number = 0;
  public eventItemId: number = 0;
  public userId: number = 0;
  public teamId: number = 0;
  public userName: string = '';
  public account: string = '';
  public className: string = '';
  public itemName: string = '';
  public teamName: string = '';
  public status: string = Registration.STATUS_APPROVED;
}

/**
 * 批量审核结果：成功条数 + 失败记录 id 列表。
 */
export class BatchAuditResult {
  public successCount: number = 0;
  public failedIds: Array<number> = [];
  public message: string = '';
}

/**
 * 团体项目可选队伍：队名 + 当前人数/上限 + 是否已加入/已满。
 */
export class TeamOption {
  public teamId: number = 0;
  public teamName: string = '';
  public memberCount: number = 0;
  public teamSizeLimit: number = 1;
  public joined: boolean = false;
  public full: boolean = false;
}

/**
 * 详情页报名按钮状态：能否报名、置灰原因文案。
 */
export class ItemRegisterState {
  public itemId: number = 0;
  public canRegister: boolean = false;
  public registered: boolean = false;
  public full: boolean = false;
  public buttonText: string = '立即报名';
  public reason: string = '';
}

/**
 * “我的赛程”列表项：当前学生已报名且已排期的比赛（按日期分组展示）。
 */
export class MyScheduledMatch {
  public scheduleId: number = 0;
  public eventId: number = 0;
  public eventName: string = '';
  public eventItemId: number = 0;
  public eventItemName: string = '';
  public round: number = 1;
  public teamAName: string = '';
  public teamBName: string = '';
  public matchTime: string = '';
  public venueName: string = '';
  public status: string = Schedule.STATUS_SCHEDULED;
  public scoreText: string = '待定';
}

/**
 * 报名业务服务：个人报名、创建/加入队伍、审核。
 * 规则以《毕设功能清单》为准。
 */
export class RegistrationService {
  public static async registerIndividual(
    context: common.Context,
    eventItemId: number,
    userId: number
  ): Promise<RegistrationResult> {
    await RemoteGateway.initialize(context);
    if (RemoteGateway.isEnabled()) {
      return await RemoteGateway.call<RegistrationResult>('RegistrationService', 'registerIndividual', [eventItemId, userId]);
    }
    const result: RegistrationResult = new RegistrationResult();
    await RegistrationService.ensureReady(context);

    const itemDao: EventItemDao = new EventItemDao();
    const item: EventItem | null = await itemDao.findById(eventItemId);
    if (item === null) {
      result.message = '项目不存在';
      return result;
    }
    if (item.type !== EventItem.TYPE_INDIVIDUAL) {
      result.message = '该项目为团体项目，请创建或加入队伍';
      return result;
    }

    const registrationDao: RegistrationDao = new RegistrationDao();
    const existing: Registration | null = await registrationDao.findByEventItemAndUser(eventItemId, userId);
    if (existing !== null && RegistrationService.isEffectiveStatus(existing.status)) {
      result.message = '你已报名该项目';
      return result;
    }
    if (await registrationDao.countEffectiveByEventItem(eventItemId) >= item.maxParticipants) {
      result.message = '名额已满';
      return result;
    }

    const checkResult: RegistrationResult = await RegistrationService.checkRules(item, userId);
    if (!checkResult.success) {
      result.message = checkResult.message;
      return result;
    }

    try {
      const registration: Registration = existing === null ? new Registration() : existing;
      registration.eventItemId = eventItemId;
      registration.userId = userId;
      registration.status = Registration.STATUS_PENDING;
      registration.rejectReason = '';
      registration.createdAt = DateTimeUtil.currentMinuteText();
      if (existing === null) {
        registration.id = await registrationDao.insertRegistration(registration);
      } else {
        await registrationDao.updateRegistration(registration);
      }
      result.success = true;
      result.message = '报名成功，等待审核';
      result.registration = registration;
      Logger.info(REG_TAG, `Individual registration created, id: ${registration.id}`);
    } catch (err) {
      Logger.error(REG_TAG, `Insert individual registration failed: ${JSON.stringify(err)}`);
      result.message = '报名失败，请稍后重试';
    }
    return result;
  }

  public static async createTeam(
    context: common.Context,
    eventItemId: number,
    captainId: number,
    teamName: string
  ): Promise<RegistrationResult> {
    await RemoteGateway.initialize(context);
    if (RemoteGateway.isEnabled()) {
      return await RemoteGateway.call<RegistrationResult>('RegistrationService', 'createTeam', [eventItemId, captainId, teamName]);
    }
    const result: RegistrationResult = new RegistrationResult();
    await RegistrationService.ensureReady(context);
    const trimmedName: string = teamName.trim();
    if (trimmedName === '') {
      result.message = '请输入队名';
      return result;
    }

    const itemDao: EventItemDao = new EventItemDao();
    const item: EventItem | null = await itemDao.findById(eventItemId);
    if (item === null) {
      result.message = '项目不存在';
      return result;
    }
    if (item.type !== EventItem.TYPE_TEAM) {
      result.message = '该项目为个人项目，请直接报名';
      return result;
    }

    const teamDao: TeamDao = new TeamDao();
    const teamCount: number = await teamDao.countEffectiveByEventItemId(eventItemId);
    if (teamCount >= item.maxParticipants) {
      result.message = '队伍数量已达上限';
      return result;
    }

    const checkResult: RegistrationResult = await RegistrationService.checkRules(item, captainId);
    if (!checkResult.success) {
      result.message = checkResult.message;
      return result;
    }

    const registrationDao: RegistrationDao = new RegistrationDao();
    const existing: Registration | null = await registrationDao.findByEventItemAndUser(eventItemId, captainId);
    const memberDao: TeamMemberDao = new TeamMemberDao();
    if (existing !== null && existing.status === Registration.STATUS_REJECTED &&
      existing.teamId !== null && existing.teamId !== 0) {
      const oldTeam: Team | null = await teamDao.findById(existing.teamId);
      if (oldTeam !== null && oldTeam.captainId === captainId &&
        await memberDao.countEffectiveByTeamIdExcludingUser(oldTeam.id, captainId) > 0) {
        result.message = '原队仍有有效成员，队长暂不能更换队伍';
        return result;
      }
    }
    const team: Team = new Team();
    team.eventItemId = eventItemId;
    team.name = trimmedName;
    team.captainId = captainId;
    const registration: Registration = existing === null ? new Registration() : existing;
    await DBHelper.getInstance().runInTransaction(async (): Promise<void> => {
      if (existing !== null && existing.teamId !== null && existing.teamId !== 0) {
        await memberDao.deleteByTeamAndUser(existing.teamId, captainId);
      }
      team.id = await teamDao.insertTeam(team);
      const member: TeamMember = new TeamMember();
      member.teamId = team.id;
      member.userId = captainId;
      await memberDao.insertTeamMember(member);
      registration.eventItemId = eventItemId;
      registration.userId = captainId;
      registration.teamId = team.id;
      registration.status = Registration.STATUS_PENDING;
      registration.rejectReason = '';
      registration.createdAt = DateTimeUtil.currentMinuteText();
      if (existing === null) {
        registration.id = await registrationDao.insertRegistration(registration);
      } else {
        await registrationDao.updateRegistration(registration);
      }
    });
    result.success = true;
    result.message = '队伍创建成功，等待审核';
    result.registration = registration;
    Logger.info(REG_TAG, `Team created, id: ${team.id}`);
    return result;
  }

  public static async joinTeam(
    context: common.Context,
    teamId: number,
    userId: number
  ): Promise<RegistrationResult> {
    await RemoteGateway.initialize(context);
    if (RemoteGateway.isEnabled()) {
      return await RemoteGateway.call<RegistrationResult>('RegistrationService', 'joinTeam', [teamId, userId]);
    }
    const result: RegistrationResult = new RegistrationResult();
    await RegistrationService.ensureReady(context);

    const teamDao: TeamDao = new TeamDao();
    const team: Team | null = await teamDao.findById(teamId);
    if (team === null) {
      result.message = '队伍不存在';
      return result;
    }

    const itemDao: EventItemDao = new EventItemDao();
    const item: EventItem | null = await itemDao.findById(team.eventItemId);
    if (item === null) {
      result.message = '项目不存在';
      return result;
    }

    const memberDao: TeamMemberDao = new TeamMemberDao();
    const registrationDao: RegistrationDao = new RegistrationDao();
    const existing: Registration | null = await registrationDao.findByEventItemAndUser(team.eventItemId, userId);
    if (await memberDao.existsByTeamAndUser(teamId, userId) &&
      (existing === null || existing.teamId !== teamId)) {
      result.message = '你已在该队伍中';
      return result;
    }
    const checkResult: RegistrationResult = await RegistrationService.checkRules(item, userId);
    if (!checkResult.success) {
      result.message = checkResult.message;
      return result;
    }

    if (await memberDao.countEffectiveByTeamId(teamId) >= item.teamSizeLimit) {
      result.message = '队伍人数已满';
      return result;
    }

    if (existing !== null && existing.status === Registration.STATUS_REJECTED &&
      existing.teamId !== null && existing.teamId !== teamId) {
      const oldTeam: Team | null = await teamDao.findById(existing.teamId);
      if (oldTeam !== null && oldTeam.captainId === userId &&
        await memberDao.countEffectiveByTeamIdExcludingUser(oldTeam.id, userId) > 0) {
        result.message = '原队仍有有效成员，队长暂不能更换队伍';
        return result;
      }
    }

    const registration: Registration = existing === null ? new Registration() : existing;
    await DBHelper.getInstance().runInTransaction(async (): Promise<void> => {
      if (existing !== null && existing.teamId !== null && existing.teamId !== teamId) {
        await memberDao.deleteByTeamAndUser(existing.teamId, userId);
      }
      if (!(await memberDao.existsByTeamAndUser(teamId, userId))) {
        const member: TeamMember = new TeamMember();
        member.teamId = teamId;
        member.userId = userId;
        await memberDao.insertTeamMember(member);
      }
    registration.eventItemId = team.eventItemId;
    registration.userId = userId;
    registration.teamId = teamId;
    registration.status = Registration.STATUS_PENDING;
    registration.rejectReason = '';
    registration.createdAt = DateTimeUtil.currentMinuteText();
      if (existing === null) {
        registration.id = await registrationDao.insertRegistration(registration);
      } else {
        await registrationDao.updateRegistration(registration);
      }
    });
    result.success = true;
    result.message = '加入队伍成功，等待审核';
    result.registration = registration;
    Logger.info(REG_TAG, `User ${userId} joined team ${teamId}`);
    return result;
  }

  public static async auditRegistration(
    context: common.Context,
    registrationId: number,
    approved: boolean,
    rejectReason: string = ''
  ): Promise<boolean> {
    await RemoteGateway.initialize(context);
    if (RemoteGateway.isEnabled()) {
      return await RemoteGateway.call<boolean>('RegistrationService', 'auditRegistration', [registrationId, approved, rejectReason]);
    }
    await RegistrationService.ensureReady(context);
    const dao: RegistrationDao = new RegistrationDao();
    const registration: Registration | null = await dao.findById(registrationId);
    if (registration === null || registration.status !== Registration.STATUS_PENDING) {
      return false;
    }
    const item: EventItem | null = await new EventItemDao().findById(registration.eventItemId);
    const event: Event | null = item === null ? null : await new EventDao().findById(item.eventId);
    if (event !== null && (event.status === Event.STATUS_ONGOING || event.status === Event.STATUS_FINISHED)) {
      Logger.info(REG_TAG, `Audit registration ${registrationId} blocked: roster frozen.`);
      return false;
    }
    if (!approved && rejectReason.trim() === '') {
      Logger.info(REG_TAG, `Reject registration ${registrationId} blocked: reject reason is empty.`);
      return false;
    }
    registration.status = approved ? Registration.STATUS_APPROVED : Registration.STATUS_REJECTED;
    registration.rejectReason = approved ? '' : rejectReason.trim();
    await dao.updateRegistration(registration);
    await RegistrationService.logAudit(context, registration, approved);
    Logger.info(REG_TAG, `Registration ${registrationId} -> ${registration.status}`);
    return true;
  }

  public static async getAuditRestrictionMessage(context: common.Context,
    registrationId: number): Promise<string> {
    await RemoteGateway.initialize(context);
    if (RemoteGateway.isEnabled()) {
      return await RemoteGateway.call<string>('RegistrationService', 'getAuditRestrictionMessage', [registrationId]);
    }
    await RegistrationService.ensureReady(context);
    const registration: Registration | null = await new RegistrationDao().findById(registrationId);
    if (registration === null) {
      return '';
    }
    const item: EventItem | null = await new EventItemDao().findById(registration.eventItemId);
    const event: Event | null = item === null ? null : await new EventDao().findById(item.eventId);
    if (event !== null && (event.status === Event.STATUS_ONGOING || event.status === Event.STATUS_FINISHED)) {
      return '赛事已开始，参赛名单已冻结';
    }
    return '';
  }

  /**
   * 批量审核报名记录：只处理仍处于“待审核”的记录，返回成功与失败明细。
   */
  public static async batchAuditRegistrations(context: common.Context,
    registrationIds: Array<number>, approved: boolean): Promise<BatchAuditResult> {
    await RemoteGateway.initialize(context);
    if (RemoteGateway.isEnabled()) {
      return await RemoteGateway.call<BatchAuditResult>('RegistrationService', 'batchAuditRegistrations', [registrationIds, approved]);
    }
    await RegistrationService.ensureReady(context);
    const result: BatchAuditResult = new BatchAuditResult();
    const dao: RegistrationDao = new RegistrationDao();
    const registrations: Array<Registration> = [];
    let hasFrozenRegistration: boolean = false;
    for (const registrationId of registrationIds) {
      const registration: Registration | null = await dao.findById(registrationId);
      if (registration === null || registration.status !== Registration.STATUS_PENDING) {
        result.failedIds.push(registrationId);
        continue;
      }
      const item: EventItem | null = await new EventItemDao().findById(registration.eventItemId);
      const event: Event | null = item === null ? null : await new EventDao().findById(item.eventId);
      if (event !== null && (event.status === Event.STATUS_ONGOING || event.status === Event.STATUS_FINISHED)) {
        hasFrozenRegistration = true;
      }
      registrations.push(registration);
    }
    if (hasFrozenRegistration) {
      result.failedIds = registrationIds.slice();
      result.message = '赛事已开始，参赛名单已冻结';
      return result;
    }
    for (const registration of registrations) {
      try {
        registration.status = approved ? Registration.STATUS_APPROVED : Registration.STATUS_REJECTED;
        registration.rejectReason = '';
        await dao.updateRegistration(registration);
        await RegistrationService.logAudit(context, registration, approved);
        result.successCount++;
      } catch (err) {
        Logger.error(REG_TAG, `Batch audit failed for registration ${registration.id}: ${JSON.stringify(err)}`);
        result.failedIds.push(registration.id);
      }
    }
    Logger.info(REG_TAG, `Batch audit finished, approved=${approved}, success=${result.successCount}, ` +
      `failed=${result.failedIds.length}`);
    return result;
  }

  /**
   * 管理员审核页赛事选项：返回全部赛事（含无报名记录的赛事）。
   */
  public static async getEventsForAdmin(context: common.Context): Promise<Array<Event>> {
    await RemoteGateway.initialize(context);
    if (RemoteGateway.isEnabled()) {
      return await RemoteGateway.call<Array<Event>>('RegistrationService', 'getEventsForAdmin', []);
    }
    await RegistrationService.ensureReady(context);
    return await new EventDao().findAll();
  }

  /**
   * 查询某赛事的报名审核列表（含姓名/账号/项目/队伍）。
   * eventId 为 0 时返回全部赛事的报名记录。
   */
  public static async getRegistrationsByEvent(context: common.Context,
    eventId: number, className: string = ''): Promise<Array<RegistrationAuditItem>> {
    await RemoteGateway.initialize(context);
    if (RemoteGateway.isEnabled()) {
      return await RemoteGateway.call<Array<RegistrationAuditItem>>('RegistrationService', 'getRegistrationsByEvent', [eventId, className]);
    }
    await RegistrationService.ensureReady(context);
    const normalizedClass: string = className.trim();
    const eventDao: EventDao = new EventDao();
    const events: Array<Event> = [];
    if (eventId === 0) {
      const allEvents: Array<Event> = await eventDao.findAll();
      for (const event of allEvents) {
        events.push(event);
      }
    } else {
      const event: Event | null = await eventDao.findById(eventId);
      if (event !== null) {
        events.push(event);
      }
    }

    const result: Array<RegistrationAuditItem> = [];
    const itemDao: EventItemDao = new EventItemDao();
    const registrationDao: RegistrationDao = new RegistrationDao();
    const userDao: UserDao = new UserDao();
    const teamDao: TeamDao = new TeamDao();
    for (const event of events) {
      const items: Array<EventItem> = await itemDao.findByEventId(event.id);
      for (const item of items) {
        const registrations: Array<Registration> = await registrationDao.findByEventItem(item.id);
        for (const registration of registrations) {
          const view: RegistrationAuditItem =
            await RegistrationService.buildAuditItem(registration, item, userDao, teamDao);
          if (normalizedClass !== '' && !view.className.includes(normalizedClass)) {
            continue;
          }
          result.push(view);
        }
      }
    }
    result.sort((a: RegistrationAuditItem, b: RegistrationAuditItem): number => b.registrationId - a.registrationId);
    return result;
  }

  /**
   * 查询参赛名单（仅已通过报名），支持按赛事/项目筛选与姓名搜索。
   * eventId/itemId 为 0 表示不限制；keyword 为空表示不搜索。
   */
  public static async getRosterItems(context: common.Context, eventId: number, itemId: number,
    keyword: string, className: string = ''): Promise<Array<RosterItem>> {
    await RemoteGateway.initialize(context);
    if (RemoteGateway.isEnabled()) {
      return await RemoteGateway.call<Array<RosterItem>>('RegistrationService', 'getRosterItems', [eventId, itemId, keyword, className]);
    }
    await RegistrationService.ensureReady(context);
    const normalizedClass: string = className.trim();
    const itemDao: EventItemDao = new EventItemDao();
    const items: Array<EventItem> = [];
    if (itemId > 0) {
      const item: EventItem | null = await itemDao.findById(itemId);
      if (item !== null && (eventId === 0 || item.eventId === eventId)) {
        items.push(item);
      }
    } else if (eventId > 0) {
      const eventItems: Array<EventItem> = await itemDao.findByEventId(eventId);
      for (const eventItem of eventItems) {
        items.push(eventItem);
      }
    } else {
      const eventDao: EventDao = new EventDao();
      const events: Array<Event> = await eventDao.findAll();
      for (const event of events) {
        const eventItems: Array<EventItem> = await itemDao.findByEventId(event.id);
        for (const eventItem of eventItems) {
          items.push(eventItem);
        }
      }
    }

    const result: Array<RosterItem> = [];
    const registrationDao: RegistrationDao = new RegistrationDao();
    const userDao: UserDao = new UserDao();
    const teamDao: TeamDao = new TeamDao();
    const normalizedKeyword: string = keyword.trim().toLowerCase();
    for (const item of items) {
      const registrations: Array<Registration> = await registrationDao.findByEventItem(item.id);
      for (const registration of registrations) {
        if (registration.status !== Registration.STATUS_APPROVED) {
          continue;
        }
        const rosterItem: RosterItem =
          await RegistrationService.buildRosterItem(registration, item, userDao, teamDao);
        if (normalizedClass !== '' && !rosterItem.className.includes(normalizedClass)) {
          continue;
        }
        if (normalizedKeyword === '' ||
            rosterItem.userName.toLowerCase().includes(normalizedKeyword) ||
            rosterItem.account.toLowerCase().includes(normalizedKeyword)) {
          result.push(rosterItem);
        }
      }
    }
    result.sort((a: RosterItem, b: RosterItem): number => b.registrationId - a.registrationId);
    return result;
  }

  public static async getMyRegistrations(context: common.Context, userId: number): Promise<Array<Registration>> {
    await RemoteGateway.initialize(context);
    if (RemoteGateway.isEnabled()) {
      return await RemoteGateway.call<Array<Registration>>('RegistrationService', 'getMyRegistrations', [userId]);
    }
    await RegistrationService.ensureReady(context);
    return await new RegistrationDao().findByUser(userId);
  }

  /**
   * 查询“我的赛事”列表（报名记录 + 项目名 + 赛事名 + 队伍名），供页面直接展示。
   */
  public static async getMyRegistrationItems(context: common.Context,
    userId: number): Promise<Array<MyRegistrationItem>> {
    await RemoteGateway.initialize(context);
    if (RemoteGateway.isEnabled()) {
      return await RemoteGateway.call<Array<MyRegistrationItem>>('RegistrationService', 'getMyRegistrationItems', [userId]);
    }
    await RegistrationService.ensureReady(context);
    const registrations: Array<Registration> = await new RegistrationDao().findByUser(userId);
    const items: Array<MyRegistrationItem> = [];
    const eventItemDao: EventItemDao = new EventItemDao();
    const eventDao: EventDao = new EventDao();
    const teamDao: TeamDao = new TeamDao();
    for (const registration of registrations) {
      const view: MyRegistrationItem = new MyRegistrationItem();
      view.registrationId = registration.id;
      view.eventItemId = registration.eventItemId;
      view.status = registration.status;
      view.createdAt = registration.createdAt;
      view.rejectReason = registration.rejectReason;

      const item: EventItem | null = await eventItemDao.findById(registration.eventItemId);
      if (item !== null) {
        view.eventId = item.eventId;
        view.itemName = item.name;
        view.projectType = item.type;
        const event: Event | null = await eventDao.findById(item.eventId);
        if (event !== null) {
          view.eventName = event.name;
        }
      }
      if (registration.teamId !== null) {
        const team: Team | null = await teamDao.findById(registration.teamId);
        if (team !== null) {
          view.teamName = team.name;
        }
      }
      items.push(view);
    }
    return items;
  }

  /**
   * 查询“我的赛程”：当前学生已审核通过且已排期的比赛。
   * 沿用现有规则：学生端赛程/比分须管理员“开始比赛”（赛事进行中）后才显示内容；
   * 只读查询，不含签到/修改等操作。
   */
  public static async getMyScheduledMatches(context: common.Context,
    userId: number): Promise<Array<MyScheduledMatch>> {
    await RemoteGateway.initialize(context);
    if (RemoteGateway.isEnabled()) {
      return await RemoteGateway.call<Array<MyScheduledMatch>>('RegistrationService', 'getMyScheduledMatches', [userId]);
    }
    await RegistrationService.ensureReady(context);
    const registrations = await new RegistrationDao().findByUser(userId);
    const myTeamIds: Array<number> = [];
    for (const registration of registrations) {
      if (registration.status !== Registration.STATUS_APPROVED || registration.teamId === null) {
        continue;
      }
      if (!myTeamIds.includes(registration.teamId)) {
        myTeamIds.push(registration.teamId);
      }
    }

    const result: Array<MyScheduledMatch> = [];
    const seenScheduleIds: Array<number> = [];
    const teamDao: TeamDao = new TeamDao();
    const itemDao: EventItemDao = new EventItemDao();
    const eventDao: EventDao = new EventDao();
    const scheduleDao: ScheduleDao = new ScheduleDao();
    const venueDao: VenueDao = new VenueDao();
    const matchResultDao: MatchResultDao = new MatchResultDao();

    for (const myTeamId of myTeamIds) {
      const myTeam = await teamDao.findById(myTeamId);
      if (myTeam === null) {
        continue;
      }
      const item = await itemDao.findById(myTeam.eventItemId);
      if (item === null) {
        continue;
      }
      const event = await eventDao.findById(item.eventId);
      if (event === null || event.status !== Event.STATUS_ONGOING) {
        continue;
      }
      const schedules = await scheduleDao.findByEventItemId(item.id);
      for (const schedule of schedules) {
        if (seenScheduleIds.includes(schedule.id)) {
          continue;
        }
        if (schedule.teamAId !== myTeamId && schedule.teamBId !== myTeamId) {
          continue;
        }
        if (schedule.teamAId === null || schedule.teamBId === null || schedule.matchTime === '') {
          continue;
        }
        const view: MyScheduledMatch = new MyScheduledMatch();
        view.scheduleId = schedule.id;
        view.eventId = event.id;
        view.eventName = event.name;
        view.eventItemId = item.id;
        view.eventItemName = item.name;
        view.round = schedule.round;
        view.teamAName = await RegistrationService.findTeamNameById(teamDao, schedule.teamAId);
        view.teamBName = await RegistrationService.findTeamNameById(teamDao, schedule.teamBId);
        view.matchTime = schedule.matchTime;
        view.venueName = await RegistrationService.findVenueNameById(venueDao, schedule.venueId);
        view.status = schedule.status;
        const matchResult = await matchResultDao.findByScheduleId(schedule.id);
        if (matchResult !== null && matchResult.scoreA !== null && matchResult.scoreB !== null) {
          view.scoreText = `${matchResult.scoreA} : ${matchResult.scoreB}`;
        }
        seenScheduleIds.push(schedule.id);
        result.push(view);
      }
    }
    result.sort((a: MyScheduledMatch, b: MyScheduledMatch): number => {
      if (a.matchTime !== b.matchTime) {
        return a.matchTime < b.matchTime ? -1 : 1;
      }
      return a.scheduleId - b.scheduleId;
    });
    return result;
  }

  /**
   * 查询团体项目的可选队伍列表（含当前人数），供“加入队伍”弹层展示。
   */
  public static async getTeamsForItem(context: common.Context, eventItemId: number,
    userId: number): Promise<Array<TeamOption>> {
    await RemoteGateway.initialize(context);
    if (RemoteGateway.isEnabled()) {
      return await RemoteGateway.call<Array<TeamOption>>('RegistrationService', 'getTeamsForItem', [eventItemId, userId]);
    }
    await RegistrationService.ensureReady(context);
    const options: Array<TeamOption> = [];
    const item: EventItem | null = await new EventItemDao().findById(eventItemId);
    if (item === null || item.type !== EventItem.TYPE_TEAM) {
      return options;
    }

    const teamDao: TeamDao = new TeamDao();
    const memberDao: TeamMemberDao = new TeamMemberDao();
    const registrationDao: RegistrationDao = new RegistrationDao();
    const existing: Registration | null = await registrationDao.findByEventItemAndUser(eventItemId, userId);
    const teams: Array<Team> = await teamDao.findByEventItemId(eventItemId);
    for (const team of teams) {
      const memberCount: number = await memberDao.countEffectiveByTeamId(team.id);
      const isOwnRejectedTeam: boolean = existing !== null && existing.status === Registration.STATUS_REJECTED &&
        existing.teamId === team.id;
      if (memberCount === 0 && !isOwnRejectedTeam) {
        continue;
      }
      const option: TeamOption = new TeamOption();
      option.teamId = team.id;
      option.teamName = team.name;
      option.memberCount = memberCount;
      option.teamSizeLimit = item.teamSizeLimit;
      option.joined = isOwnRejectedTeam ? false :
        (await memberDao.existsByTeamAndUser(team.id, userId) &&
          existing !== null && RegistrationService.isEffectiveStatus(existing.status));
      option.full = option.memberCount >= item.teamSizeLimit;
      options.push(option);
    }
    return options;
  }

  /**
   * 查询详情页某个项目的报名按钮状态（已报名/名额满/截止等）。
   */
  public static async getItemRegisterState(context: common.Context, eventItemId: number,
    userId: number): Promise<ItemRegisterState> {
    await RemoteGateway.initialize(context);
    if (RemoteGateway.isEnabled()) {
      return await RemoteGateway.call<ItemRegisterState>('RegistrationService', 'getItemRegisterState', [eventItemId, userId]);
    }
    const state: ItemRegisterState = new ItemRegisterState();
    await RegistrationService.ensureReady(context);

    const itemDao: EventItemDao = new EventItemDao();
    const item: EventItem | null = await itemDao.findById(eventItemId);
    if (item === null) {
      state.itemId = eventItemId;
      state.buttonText = '项目不存在';
      return state;
    }
    state.itemId = eventItemId;

    const registrationDao: RegistrationDao = new RegistrationDao();
    const existing: Registration | null = await registrationDao.findByEventItemAndUser(eventItemId, userId);
    if (existing !== null && RegistrationService.isEffectiveStatus(existing.status)) {
      state.registered = true;
      state.buttonText = '已报名';
      return state;
    }

    if (item.type === EventItem.TYPE_INDIVIDUAL) {
      state.full = await registrationDao.countEffectiveByEventItem(eventItemId) >= item.maxParticipants;
    } else {
      state.full = await RegistrationService.isTeamItemFull(item);
    }
    if (state.full) {
      state.buttonText = '名额已满';
      return state;
    }

    const event: Event | null = await new EventDao().findById(item.eventId);
    if (event === null) {
      state.buttonText = '赛事不存在';
      return state;
    }
    if (event.status !== Event.STATUS_REGISTERING) {
      state.buttonText = RegistrationService.getClosedButtonText(event.status);
      return state;
    }
    if (event.registerDeadline !== '' && event.registerDeadline < DateTimeUtil.currentMinuteText()) {
      state.buttonText = '报名已截止';
      return state;
    }

    const user: User | null = await new UserDao().findById(userId);
    if (user === null) {
      state.buttonText = '请先登录';
      return state;
    }
    if (user.role === User.ROLE_STUDENT) {
      state.reason = RegistrationEligibility.scopeMessage(event, user);
      if (state.reason !== '') {
        state.buttonText = '不符合参赛范围';
        return state;
      }
    }
    state.canRegister = true;
    state.buttonText = '立即报名';
    return state;
  }

  /**
   * 团体项目是否“无队可加且无法创建”（队伍数量达上限且每队都已满员）。
   */
  private static async isTeamItemFull(item: EventItem): Promise<boolean> {
    const teamDao: TeamDao = new TeamDao();
    const memberDao: TeamMemberDao = new TeamMemberDao();
    const teamCount: number = await teamDao.countEffectiveByEventItemId(item.id);
    if (teamCount < item.maxParticipants) {
      return false;
    }
    const teams: Array<Team> = await teamDao.findByEventItemId(item.id);
    if (teams.length === 0) {
      return false;
    }
    for (const team of teams) {
      const memberCount: number = await memberDao.countEffectiveByTeamId(team.id);
      if (memberCount > 0 && memberCount < item.teamSizeLimit) {
        return false;
      }
    }
    return true;
  }

  private static getClosedButtonText(status: string): string {
    if (status === Event.STATUS_NOT_STARTED) {
      return '暂未开放报名';
    }
    if (status === Event.STATUS_CLOSED) {
      return '报名已截止';
    }
    if (status === Event.STATUS_ONGOING || status === Event.STATUS_FINISHED) {
      return '报名已结束';
    }
    return '暂不可报名';
  }

  private static isEffectiveStatus(status: string): boolean {
    return status === Registration.STATUS_PENDING || status === Registration.STATUS_APPROVED;
  }

  private static async checkRules(item: EventItem, userId: number): Promise<RegistrationResult> {
    const result: RegistrationResult = new RegistrationResult();
    const registrationDao: RegistrationDao = new RegistrationDao();
    const existing: Registration | null = await registrationDao.findByEventItemAndUser(item.id, userId);
    if (existing !== null && RegistrationService.isEffectiveStatus(existing.status)) {
      result.message = '你已报名该项目';
      return result;
    }
    const eventDao: EventDao = new EventDao();
    const event: Event | null = await eventDao.findById(item.eventId);
    if (event === null) {
      result.message = '赛事不存在';
      return result;
    }
    if (event.status !== Event.STATUS_REGISTERING) {
      result.message = '当前不在报名时间内';
      return result;
    }
    if (event.registerDeadline !== '' && event.registerDeadline < DateTimeUtil.currentMinuteText()) {
      result.message = '报名已截止';
      return result;
    }
    const userDao: UserDao = new UserDao();
    const user: User | null = await userDao.findById(userId);
    if (user === null) {
      result.message = '请先登录';
      return result;
    }
    if (user.role === User.ROLE_STUDENT) {
      const scopeMessage: string = RegistrationEligibility.scopeMessage(event, user);
      if (scopeMessage !== '') {
        result.message = scopeMessage;
        return result;
      }
    }
    result.success = true;
    return result;
  }

  /**
   * 审核埋点：只负责写操作日志，日志失败不影响审核结果（OperationLogService 内部已容错）。
   */
  private static async logAudit(context: common.Context, registration: Registration,
    approved: boolean): Promise<void> {
    const operator: User | null = await AuthService.getCurrentUser(context);
    const item: EventItem | null = await new EventItemDao().findById(registration.eventItemId);
    const user: User | null = await new UserDao().findById(registration.userId);
    const itemName: string = item === null ? '' : item.name;
    const userName: string = user === null ? '' : user.name;
    const target: string = `报名#${registration.id}（${userName} · ${itemName}）`;
    const detail: string = approved ? '审核通过' :
      `审核驳回：${registration.rejectReason === '' ? '未填写原因' : registration.rejectReason}`;
    await OperationLogService.record(context, operator,
      approved ? OperationLogService.ACTION_AUDIT_APPROVE : OperationLogService.ACTION_AUDIT_REJECT,
      target, detail);
  }

  private static async buildAuditItem(registration: Registration, item: EventItem, userDao: UserDao,
    teamDao: TeamDao): Promise<RegistrationAuditItem> {
    const view: RegistrationAuditItem = new RegistrationAuditItem();
    await RegistrationService.fillUserAndTeam(view, registration, item, userDao, teamDao);
    return view;
  }

  private static async buildRosterItem(registration: Registration, item: EventItem, userDao: UserDao,
    teamDao: TeamDao): Promise<RosterItem> {
    const source: RegistrationAuditItem = new RegistrationAuditItem();
    await RegistrationService.fillUserAndTeam(source, registration, item, userDao, teamDao);
    const view: RosterItem = new RosterItem();
    view.registrationId = source.registrationId;
    view.eventItemId = source.eventItemId;
    view.userId = source.userId;
    view.teamId = source.teamId;
    view.userName = source.userName;
    view.account = source.account;
    view.className = source.className;
    view.itemName = source.itemName;
    view.teamName = source.teamName;
    view.status = source.status;
    return view;
  }

  private static async fillUserAndTeam(view: RegistrationAuditItem, registration: Registration, item: EventItem,
    userDao: UserDao, teamDao: TeamDao): Promise<void> {
    view.registrationId = registration.id;
    view.eventItemId = registration.eventItemId;
    view.userId = registration.userId;
    view.itemName = item.name;
    view.status = registration.status;
    view.createdAt = registration.createdAt;
    view.rejectReason = registration.rejectReason;
    const user: User | null = await userDao.findById(registration.userId);
    if (user !== null) {
      view.userName = user.name;
      view.account = user.account;
      view.className = user.className;
    }
    if (registration.teamId !== null) {
      const team: Team | null = await teamDao.findById(registration.teamId);
      if (team !== null) {
        view.teamId = team.id;
        view.teamName = team.name;
      }
    }
  }

  private static async findTeamNameById(teamDao: TeamDao, teamId: number): Promise<string> {
    const team = await teamDao.findById(teamId);
    return team === null ? `队伍${teamId}` : team.name;
  }

  private static async findVenueNameById(venueDao: VenueDao, venueId: number | null): Promise<string> {
    if (venueId === null) {
      return '场地待定';
    }
    const venue = await venueDao.findById(venueId);
    return venue === null ? '未知场地' : venue.name;
  }

  private static async ensureReady(context: common.Context): Promise<void> {
    await DBHelper.getInstance().init(context);
  }
}
