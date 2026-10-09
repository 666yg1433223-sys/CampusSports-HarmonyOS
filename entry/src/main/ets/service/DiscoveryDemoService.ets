import { common } from '@kit.AbilityKit';
import { LiveMatchPolicy } from '../common/utils/LiveMatchPolicy';
import { DateTimeUtil } from '../common/utils/DateTimeUtil';
import { Logger } from '../common/utils/Logger';
import { PasswordUtil } from '../common/utils/PasswordUtil';
import { DBHelper } from '../data/DBHelper';
import { RemoteGateway } from '../data/RemoteGateway';
import { EventDao } from '../data/EventDao';
import { RegistrationDao } from '../data/RegistrationDao';
import { ScheduleDao } from '../data/ScheduleDao';
import { TeamDao } from '../data/TeamDao';
import { UserDao } from '../data/UserDao';
import { Event } from '../model/Event';
import { EventItem } from '../model/EventItem';
import { EventTimeSlot } from '../model/EventTimeSlot';
import { Registration } from '../model/Registration';
import { Schedule } from '../model/Schedule';
import { User } from '../model/User';
import { Venue } from '../model/Venue';
import { AuthService } from './AuthService';
import { EventService } from './EventService';
import { RegistrationService } from './RegistrationService';
import { ResultService } from './ResultService';
import { TimeSlotInput, VenueInput } from './ScheduleAlgorithm';
import { ScheduleService } from './ScheduleService';
import { UiDemoDataService } from './UiDemoDataService';
import { EventTimeSlotItem, VenueService } from './VenueService';

interface DiscoveryDefinition {
  state: string;
  title: string;
  item: string;
  teamSize: number;
}

export class DiscoveryDemoResult {
  public success: boolean = false;
  public message: string = '';
  public created: number = 0;
  public skipped: number = 0;
  public scheduleId: number = 0;
  public latestEventName: string = '';
}

/** 显式追加的多校演示数据。稳定标记用于恢复中断；不重置业务库或自动关注比赛。 */
export class DiscoveryDemoService {
  private static busy: boolean = false;
  private static readonly ACCOUNT_TAG: string = '多校演示-v1专用账号';
  private static readonly DEFINITIONS: Array<DiscoveryDefinition> = [
    { state: Event.STATUS_NOT_STARTED, title: '田径秋日挑战赛', item: '800米跑', teamSize: 0 },
    { state: Event.STATUS_REGISTERING, title: '羽毛球新生交流赛', item: '羽毛球单打', teamSize: 0 },
    { state: Event.STATUS_CLOSED, title: '足球校园邀请赛', item: '五人制足球', teamSize: 5 },
    { state: Event.STATUS_ONGOING, title: '篮球校园友谊赛', item: '篮球对阵演示', teamSize: 1 },
    { state: Event.STATUS_FINISHED, title: '乒乓球团体交流赛', item: '乒乓球团体对阵演示', teamSize: 1 }
  ];

  public static async append(context: common.Context, operatorId: number): Promise<DiscoveryDemoResult> {
    const result: DiscoveryDemoResult = new DiscoveryDemoResult();
    await RemoteGateway.initialize(context);
    if (RemoteGateway.isEnabled()) {
      result.message = '补充演示数据前，请先切换到“本机演示”';
      return result;
    }
    if (DiscoveryDemoService.busy) {
      result.message = '多校演示数据正在补充，请稍后查看';
      return result;
    }
    DiscoveryDemoService.busy = true;
    try {
      await DBHelper.getInstance().init(context);
      const operator: User = await DiscoveryDemoService.requireAdmin(context, operatorId);
      if (operator.school.trim() === '') {
        throw new Error('管理员所属学校为空，请先补全学校信息');
      }
      const schools: Array<string> = [operator.school.trim(), UiDemoDataService.TECH_SCHOOL,
        UiDemoDataService.SPORTS_SCHOOL].filter((school: string, index: number, all: Array<string>): boolean =>
          all.indexOf(school) === index);
      const existing: Array<Event> = await new EventDao().findAll();
      for (let schoolIndex: number = 0; schoolIndex < schools.length; schoolIndex++) {
        for (const definition of DiscoveryDemoService.DEFINITIONS) {
          await DiscoveryDemoService.requireAdmin(context, operatorId);
          const school: string = schools[schoolIndex];
          const marker: string = `[多校演示-v1:${school}:${definition.state}]`;
          const candidates: Array<Event> = existing.filter((event: Event): boolean =>
            event.description.startsWith(`${marker}\n`));
          if (candidates.length > 1 || (candidates.length === 1 &&
            (candidates[0].createdBy !== operatorId || candidates[0].hostSchool !== school ||
              !candidates[0].name.startsWith('[演示]')))) {
            throw new Error(`${school}的演示标记存在归属冲突，相关记录已保留`);
          }
          let event: Event;
          if (candidates.length === 1) {
            event = candidates[0];
            result.skipped++;
          } else {
            event = DiscoveryDemoService.makeEvent(definition, school, schoolIndex, marker, operatorId);
            const item: EventItem = DiscoveryDemoService.makeItem(definition);
            // 赛事与项目为一个原子写入；后续报名和排程各自使用其服务内的事务。
            event.id = await DBHelper.getInstance().runInTransaction(async (): Promise<number> =>
              await EventService.createEventWithItems(context, event, [item]));
            existing.push(event);
            result.created++;
          }
          result.latestEventName = event.name;
          if (DiscoveryDemoService.hasMatch(definition.state)) {
            const scheduleId: number = await DiscoveryDemoService.ensureMatch(context, event, definition, operatorId);
            if (result.scheduleId === 0 && scheduleId > 0) {
              result.scheduleId = scheduleId;
            }
          }
        }
      }
      result.success = true;
      result.message = `已新增 ${result.created} 场，复用 ${result.skipped} 场多校演示赛事。` +
        '包含未开始、报名中、已截止、进行中、已结束；进行中有可关注对阵，已结束有真实比分。';
    } catch (err) {
      Logger.error('DiscoveryDemoService', `Append failed: ${String(err)}`);
      result.message = `补充未全部完成：${String(err)}。已新增 ${result.created} 场，已存在数据保留，可重试补齐。`;
    } finally {
      DiscoveryDemoService.busy = false;
    }
    return result;
  }

  private static async requireAdmin(context: common.Context, operatorId: number): Promise<User> {
    const current: User | null = await AuthService.getCurrentUser(context);
    if (current === null || current.id !== operatorId || !current.enabled || current.role !== User.ROLE_ADMIN) {
      throw new Error('仅当前已登录且启用的管理员可补充演示赛事');
    }
    return current;
  }

  private static hasMatch(state: string): boolean {
    return state === Event.STATUS_ONGOING || state === Event.STATUS_FINISHED;
  }

  private static makeEvent(definition: DiscoveryDefinition, school: string, schoolIndex: number,
    marker: string, operatorId: number): Event {
    const event: Event = new Event();
    event.name = `[演示]${definition.title}`;
    event.description = `${marker}\n本地多校状态演示，并非正式活动通知。` +
      (DiscoveryDemoService.hasMatch(definition.state) ? '专用演示队伍通过报名、审核和排程生成真实对阵。' :
        '用于体验学校、项目和赛事状态筛选。');
    event.rule = DiscoveryDemoService.hasMatch(definition.state) ?
      '演示采用每队一名队长的简化测试阵容，仅用于体验对阵、关注和成绩展示，不代表正式比赛人数规则。' :
      '本地演示赛事，正式比赛请以主办方通知为准。';
    event.genderGroup = '不限';
    event.hostSchool = school;
    event.isInterSchool = (schoolIndex === 1 && definition.state === Event.STATUS_REGISTERING) ||
      (schoolIndex === 2 && definition.state === Event.STATUS_ONGOING);
    event.scope = event.isInterSchool ? Event.SCOPE_ALL : Event.SCOPE_SCHOOL;
    event.createdBy = operatorId;
    const now: Date = new Date();
    if (definition.state === Event.STATUS_NOT_STARTED) {
      event.startTime = DiscoveryDemoService.dayTime(now, 14, 9);
      event.endTime = DiscoveryDemoService.dayTime(now, 14, 18);
      event.registerDeadline = DiscoveryDemoService.dayTime(now, 10, 18);
    } else if (definition.state === Event.STATUS_CLOSED) {
      event.startTime = DiscoveryDemoService.dayTime(now, 2, 9);
      event.endTime = DiscoveryDemoService.dayTime(now, 2, 18);
      event.registerDeadline = DiscoveryDemoService.dayTime(now, -1, 18);
    } else {
      event.startTime = DiscoveryDemoService.dayTime(now, 7, 9);
      event.endTime = DiscoveryDemoService.dayTime(now, 7, 18);
      event.registerDeadline = DiscoveryDemoService.dayTime(now, 4, 18);
    }
    // 带对阵的两种状态先走合法报名，再由比赛链设置最终时间及状态。
    event.status = DiscoveryDemoService.hasMatch(definition.state) ? Event.STATUS_REGISTERING : definition.state;
    return event;
  }

  private static makeItem(definition: DiscoveryDefinition): EventItem {
    const item: EventItem = new EventItem();
    item.name = definition.item;
    item.type = definition.teamSize > 0 ? EventItem.TYPE_TEAM : EventItem.TYPE_INDIVIDUAL;
    item.teamSizeLimit = definition.teamSize > 0 ? definition.teamSize : 1;
    item.maxParticipants = DiscoveryDemoService.hasMatch(definition.state) ? 2 : 32;
    return item;
  }

  private static async ensureMatch(context: common.Context, event: Event,
    definition: DiscoveryDefinition, operatorId: number): Promise<number> {
    const items: Array<EventItem> = await EventService.getItemsByEvent(context, event.id);
    if (items.length !== 1 || items[0].name !== definition.item || items[0].type !== EventItem.TYPE_TEAM) {
      throw new Error(`${event.name}的项目已变化，保留现状`);
    }
    const schedules: Array<Schedule> = await ScheduleService.getScheduleByEvent(context, event.id);
    if (schedules.length > 1) {
      throw new Error(`${event.name}的对阵已变化，保留现状`);
    }
    if (schedules.length === 1) {
      const match: Schedule = schedules[0];
      const score = await ResultService.getResultBySchedule(context, match.id);
      if (match.status === Schedule.STATUS_FINISHED || score !== null || event.status === Event.STATUS_FINISHED) {
        return 0; // 不修改任何已录入比分，包括后来由管理员手动完赛的“进行中”演示。
      }
      await DiscoveryDemoService.verifyDemoRoster(context, event, items[0], operatorId);
      const roster: Array<Registration> = await new RegistrationDao().findByEventItem(items[0].id);
      if (match.eventId !== event.id || match.eventItemId !== items[0].id || match.teamAId === null ||
        match.teamBId === null || match.teamAId === match.teamBId ||
        !roster.some((registration: Registration): boolean => registration.teamId === match.teamAId) ||
        !roster.some((registration: Registration): boolean => registration.teamId === match.teamBId)) {
        throw new Error('演示对阵的参赛队伍已变化，保留现状');
      }
      if (definition.state === Event.STATUS_FINISHED) {
        await DiscoveryDemoService.finishMatch(context, event, match);
        return 0;
      }
      if (!LiveMatchPolicy.canFollow(match.matchTime, match.status, Date.now())) {
        await DiscoveryDemoService.refreshMatch(context, event, match);
      }
      return match.id;
    }

    const captains: Array<User> = await DiscoveryDemoService.ensureCaptains(event.hostSchool, operatorId);
    const registrations: Array<Registration> = await new RegistrationDao().findByEventItem(items[0].id);
    if (registrations.some((registration: Registration): boolean =>
      !captains.some((captain: User): boolean => captain.id === registration.userId))) {
      throw new Error(`${event.name}已有其他成员报名，未修改其名单`);
    }
    event.status = Event.STATUS_REGISTERING;
    event.registerDeadline = DiscoveryDemoService.dayTime(new Date(), 1, 18);
    await EventService.updateEvent(context, event);
    const teamIds: Array<string> = [];
    const pendingIds: Array<number> = [];
    for (let index: number = 0; index < captains.length; index++) {
      let registration: Registration | null = await new RegistrationDao().findByEventItemAndUser(items[0].id,
        captains[index].id);
      if (registration === null) {
        const created = await RegistrationService.createTeam(context, items[0].id, captains[index].id,
          DiscoveryDemoService.teamName(event.hostSchool, index));
        if (!created.success || created.registration === null) {
          throw new Error(created.message);
        }
        registration = created.registration;
      }
      if (registration.teamId === null ||
        (registration.status !== Registration.STATUS_PENDING && registration.status !== Registration.STATUS_APPROVED)) {
        throw new Error('演示报名已被调整，保留现状');
      }
      teamIds.push(String(registration.teamId));
      if (registration.status === Registration.STATUS_PENDING) {
        pendingIds.push(registration.id);
      }
    }
    if (pendingIds.length > 0) {
      const audit = await RegistrationService.batchAuditRegistrations(context, pendingIds, true);
      if (audit.successCount !== pendingIds.length) {
        throw new Error(audit.message || '演示报名未全部审核通过');
      }
    }
    await DiscoveryDemoService.verifyDemoRoster(context, event, items[0], operatorId);
    const venue: Venue = await DiscoveryDemoService.ensureVenue(context, event.hostSchool, operatorId);
    const start: Date = definition.state === Event.STATUS_FINISHED ?
      new Date(new Date().getFullYear(), new Date().getMonth(), new Date().getDate() - 1, 15, 0) :
      DiscoveryDemoService.nextMatchTime();
    const slot: EventTimeSlot = DiscoveryDemoService.makeSlot(event.id, venue.id, start);
    await DiscoveryDemoService.saveSlot(context, slot);
    await EventService.updateEventStatus(context, event.id, Event.STATUS_CLOSED);
    await EventService.updateEventStatus(context, event.id, Event.STATUS_ONGOING);
    const inputVenue: VenueInput = { id: String(venue.id), name: venue.name };
    const inputSlot: TimeSlotInput = { venueId: inputVenue.id, date: slot.slotDate,
      startTime: slot.startTime, endTime: slot.endTime };
    const generated = await ScheduleService.generateAndSaveScheduleByEventItem(context,
      event.id, items[0].id, teamIds, [inputVenue], [inputSlot]);
    if (!generated.success) {
      throw new Error(generated.message);
    }
    const saved: Array<Schedule> = await ScheduleService.getScheduleByEvent(context, event.id);
    if (saved.length !== 1) {
      throw new Error('演示赛程写入数量异常');
    }
    if (definition.state === Event.STATUS_FINISHED) {
      await DiscoveryDemoService.finishMatch(context, event, saved[0]);
      return 0;
    }
    DiscoveryDemoService.applyMatchTimes(event, start, false);
    await EventService.updateEvent(context, event);
    return saved[0].id;
  }

  private static async ensureCaptains(school: string, operatorId: number): Promise<Array<User>> {
    const users: Array<User> = [];
    const dao: UserDao = new UserDao();
    for (let side: number = 0; side < 2; side++) {
      const account: string = DiscoveryDemoService.account(school, operatorId, side);
      const existing: User | null = await dao.findByAccount(account);
      if (existing !== null) {
        if (existing.school !== school || existing.className !== DiscoveryDemoService.ACCOUNT_TAG ||
          existing.role !== User.ROLE_STUDENT || !existing.enabled) {
          throw new Error('演示账号标识已被占用或禁用，原账号资料保留');
        }
        users.push(existing);
      } else {
        const user: User = new User();
        user.account = account;
        user.name = side === 0 ? '蓝队队长（多校演示）' : '橙队队长（多校演示）';
        user.school = school;
        user.college = '演示学院';
        user.className = DiscoveryDemoService.ACCOUNT_TAG;
        user.gradeMajor = '本地演示';
        user.password = await PasswordUtil.hashPassword(`Demo@${Date.now()}-${Math.random()}`);
        user.id = await dao.insertUser(user);
        users.push(user);
      }
    }
    return users;
  }

  private static async verifyDemoRoster(context: common.Context, event: Event, item: EventItem,
    operatorId: number): Promise<void> {
    const registrations: Array<Registration> = await new RegistrationDao().findByEventItem(item.id);
    if (registrations.length !== 2) {
      throw new Error(`${event.name}的名单已变化，保留现状`);
    }
    for (let side: number = 0; side < 2; side++) {
      const captain = await new UserDao().findByAccount(DiscoveryDemoService.account(event.hostSchool, operatorId, side));
      const registration = captain === null ? undefined : registrations.find((value: Registration): boolean =>
        value.userId === captain.id);
      const team = registration === undefined || registration.teamId === null ? null :
        await new TeamDao().findById(registration.teamId);
      if (captain === null || captain.school !== event.hostSchool || captain.className !== DiscoveryDemoService.ACCOUNT_TAG ||
        registration === undefined || registration.status !== Registration.STATUS_APPROVED || team === null ||
        team.captainId !== captain.id || team.eventItemId !== item.id ||
        team.name !== DiscoveryDemoService.teamName(event.hostSchool, side)) {
        throw new Error(`${event.name}的演示名单归属已变化，保留现状`);
      }
    }
    await DiscoveryDemoService.requireAdmin(context, operatorId);
  }

  private static account(school: string, operatorId: number, side: number): string {
    let hash: number = 0;
    for (let index: number = 0; index < school.length; index++) {
      hash = (hash * 31 + school.charCodeAt(index)) >>> 0;
    }
    return `discovery_v1_${operatorId}_${hash}_${side}`;
  }

  private static teamName(school: string, side: number): string {
    return `${school.replace('（演示）', '')}${side === 0 ? '蓝队' : '橙队'}（演示）`;
  }

  private static async ensureVenue(context: common.Context, school: string, operatorId: number): Promise<Venue> {
    const name: string = `${school.replace('（演示）', '')}多校演示场地`;
    const location: string = `[多校演示-v1:${school}:venue:${operatorId}] 本地虚拟场地`;
    const venues: Array<Venue> = await VenueService.getVenues(context);
    const existing: Venue | undefined = venues.find((venue: Venue): boolean =>
      venue.name === name && venue.location === location);
    if (existing !== undefined) {
      return existing;
    }
    const venue: Venue = new Venue();
    venue.name = name;
    venue.location = location;
    const saved = await VenueService.saveVenue(context, venue);
    if (!saved.success) {
      throw new Error(saved.message);
    }
    return venue;
  }

  private static async saveSlot(context: common.Context, slot: EventTimeSlot): Promise<void> {
    const slots = await VenueService.getEventTimeSlots(context, slot.eventId);
    if (!slots.some((existing: EventTimeSlotItem): boolean => existing.venueId === slot.venueId && existing.slotDate === slot.slotDate &&
      existing.startTime === slot.startTime && existing.endTime === slot.endTime)) {
      const saved = await VenueService.saveEventTimeSlot(context, slot);
      if (!saved.success) {
        throw new Error(saved.message);
      }
    }
  }

  private static async refreshMatch(context: common.Context, event: Event, match: Schedule): Promise<void> {
    if (match.eventItemId === null || match.venueId === null || match.status !== Schedule.STATUS_SCHEDULED) {
      throw new Error('已有演示对阵不完整，保留现状');
    }
    const venue: Venue = await DiscoveryDemoService.ensureVenue(context, event.hostSchool, event.createdBy);
    if (venue.id !== match.venueId) {
      throw new Error('演示赛程场地已被调整，保留现状');
    }
    const start: Date = DiscoveryDemoService.nextMatchTime();
    const slot: EventTimeSlot = DiscoveryDemoService.makeSlot(event.id, venue.id, start);
    await DiscoveryDemoService.saveSlot(context, slot);
    match.matchTime = DiscoveryDemoService.minuteText(start);
    DiscoveryDemoService.applyMatchTimes(event, start, false);
    await DBHelper.getInstance().runInTransaction(async (): Promise<void> => {
      await new ScheduleDao().updateSchedule(match);
      await new EventDao().updateEvent(event);
    });
  }

  private static async finishMatch(context: common.Context, event: Event, match: Schedule): Promise<void> {
    const timestamp: number | null = DateTimeUtil.parseLocalMinuteText(match.matchTime);
    if (timestamp === null) {
      throw new Error('演示赛程时间格式无效');
    }
    const start: Date = new Date(timestamp);
    DiscoveryDemoService.applyMatchTimes(event, start, true);
    await EventService.updateEvent(context, event);
    // ResultService 会读回新比分推进决赛；不能嵌套在读写连接不可见的外层事务中。
    const recorded = await ResultService.recordMatchResult(context, match.id, 3, 1);
    if (!recorded.success) {
      throw new Error(recorded.message);
    }
  }

  private static applyMatchTimes(event: Event, start: Date, finished: boolean): void {
    event.startTime = DiscoveryDemoService.minuteText(new Date(start.getTime() - 30 * 60 * 1000));
    event.endTime = DiscoveryDemoService.minuteText(new Date(start.getTime() + (finished ? 20 : 180) * 60 * 1000));
    event.registerDeadline = DiscoveryDemoService.minuteText(new Date(start.getTime() - 60 * 60 * 1000));
    event.status = Event.STATUS_ONGOING;
  }

  private static nextMatchTime(): Date {
    let start: Date = new Date(Date.now() + 5 * 60 * 1000);
    const end: Date = new Date(start.getTime() + 10 * 60 * 1000);
    if (start.getDate() !== end.getDate()) {
      start = new Date(end.getFullYear(), end.getMonth(), end.getDate(), 0, 0);
    }
    return start;
  }

  private static makeSlot(eventId: number, venueId: number, start: Date): EventTimeSlot {
    const slot: EventTimeSlot = new EventTimeSlot();
    const startText: string = DiscoveryDemoService.minuteText(start);
    slot.eventId = eventId;
    slot.venueId = venueId;
    slot.slotDate = startText.substring(0, 10);
    slot.startTime = startText.substring(11);
    slot.endTime = DiscoveryDemoService.minuteText(new Date(start.getTime() + 10 * 60 * 1000)).substring(11);
    return slot;
  }

  private static dayTime(base: Date, offset: number, hour: number): string {
    return DiscoveryDemoService.minuteText(new Date(base.getFullYear(), base.getMonth(), base.getDate() + offset, hour, 0));
  }

  private static minuteText(date: Date): string {
    const pad = (value: number): string => value.toString().padStart(2, '0');
    return `${date.getFullYear()}-${pad(date.getMonth() + 1)}-${pad(date.getDate())} ` +
      `${pad(date.getHours())}:${pad(date.getMinutes())}`;
  }
}
