import { common } from '@kit.AbilityKit';
import { DateTimeUtil } from '../common/utils/DateTimeUtil';
import { Logger } from '../common/utils/Logger';
import { PasswordUtil } from '../common/utils/PasswordUtil';
import { SportFormatPolicy, SportFormatTemplate } from '../common/utils/SportFormatPolicy';
import { DBHelper } from '../data/DBHelper';
import { RemoteGateway } from '../data/RemoteGateway';
import { EventDao } from '../data/EventDao';
import { RegistrationDao } from '../data/RegistrationDao';
import { TeamDao } from '../data/TeamDao';
import { TeamMemberDao } from '../data/TeamMemberDao';
import { UserDao } from '../data/UserDao';
import { Event } from '../model/Event';
import { EventItem } from '../model/EventItem';
import { EventTimeSlot } from '../model/EventTimeSlot';
import { Registration } from '../model/Registration';
import { Schedule } from '../model/Schedule';
import { TeamMember } from '../model/TeamMember';
import { User } from '../model/User';
import { Venue } from '../model/Venue';
import { AuthService } from './AuthService';
import { EventService } from './EventService';
import { RegistrationService } from './RegistrationService';
import { ResultService } from './ResultService';
import { TimeSlotInput, VenueInput } from './ScheduleAlgorithm';
import { ScheduleService } from './ScheduleService';
import { EventTimeSlotItem, VenueService } from './VenueService';

interface InterSchoolDefinition {
  key: string;
  title: string;
  format: string;
  schools: string[];
  state: string;
  dayOffset: number;
  finishRounds: number;
  scoreA: number;
  scoreB: number;
}

export class InterSchoolDemoResult {
  public success: boolean = false;
  public message: string = '';
  public created: number = 0;
  public skipped: number = 0;
  public scheduleCount: number = 0;
  public latestEventName: string = '';
}

/** 显式追加独立校际样例：真实学校名称，模拟比赛、队伍和比分；从不切换账号或重置已有数据。 */
export class InterSchoolDemoService {
  private static busy: boolean = false;
  private static readonly ACCOUNT_TAG: string = '校际演示-v1专用账号';
  private static readonly READY: string = '[校际演示-v1:已完成]';
  private static readonly DEFINITIONS: InterSchoolDefinition[] = [
    { key: 'nanning-basketball', title: '南宁高校三人篮球交流赛', format: 'basketball_3v3',
      schools: ['南宁学院', '广西大学', '广西民族大学', '南宁师范大学'],
      state: Event.STATUS_ONGOING, dayOffset: 0, finishRounds: 1, scoreA: 21, scoreB: 17 },
    { key: 'guangxi-football', title: '桂粤高校五人制足球邀请赛', format: 'football_5v5',
      schools: ['广西大学', '南宁学院', '深圳大学', '桂林电子科技大学'],
      state: Event.STATUS_CLOSED, dayOffset: 1, finishRounds: 0, scoreA: 3, scoreB: 1 },
    { key: 'nanning-badminton', title: '南宁高校羽毛球双打交流赛', format: 'badminton_doubles',
      schools: ['广西医科大学', '南宁师范大学', '广西民族大学', '南宁学院'],
      state: Event.STATUS_ONGOING, dayOffset: 0, finishRounds: 0, scoreA: 2, scoreB: 1 },
    { key: 'guangxi-table-tennis', title: '广西高校乒乓球单打交流赛', format: 'table_tennis_singles',
      schools: ['广西民族大学', '桂林电子科技大学', '广西医科大学', '广西大学'],
      state: Event.STATUS_FINISHED, dayOffset: -1, finishRounds: 2, scoreA: 3, scoreB: 1 },
    { key: 'shenzhen-basketball', title: '深邕高校三人篮球交流赛', format: 'basketball_3v3',
      schools: ['深圳大学', '南宁学院', '南宁师范大学', '广西大学'],
      state: Event.STATUS_CLOSED, dayOffset: 3, finishRounds: 0, scoreA: 21, scoreB: 18 }
  ];

  public static async append(context: common.Context, operatorId: number): Promise<InterSchoolDemoResult> {
    const result: InterSchoolDemoResult = new InterSchoolDemoResult();
    await RemoteGateway.initialize(context);
    if (RemoteGateway.isEnabled()) {
      result.message = '补充演示数据前，请先切换到“本机演示”';
      return result;
    }
    if (InterSchoolDemoService.busy) {
      result.message = '校际演示赛程正在补充，请稍后查看';
      return result;
    }
    InterSchoolDemoService.busy = true;
    try {
      await InterSchoolDemoService.requireAdmin(context, operatorId);
      await DBHelper.getInstance().init(context);
      const existing: Event[] = await new EventDao().findAll();
      for (const definition of InterSchoolDemoService.DEFINITIONS) {
        await InterSchoolDemoService.requireAdmin(context, operatorId);
        const marker: string = `[校际演示-v1:${definition.key}]`;
        const candidates: Event[] = existing.filter((event: Event): boolean =>
          event.description.startsWith(`${marker}\n`));
        if (candidates.length > 1 || (candidates.length === 1 &&
          (candidates[0].createdBy !== operatorId || candidates[0].hostSchool !== definition.schools[0] ||
          !candidates[0].name.startsWith('[演示]') || !candidates[0].isInterSchool))) {
          throw new Error('校际演示标记归属冲突，原有记录已保留');
        }
        let event: Event;
        if (candidates.length === 1) {
          event = candidates[0];
          result.skipped++;
        } else {
          event = InterSchoolDemoService.makeEvent(definition, marker, operatorId);
          const item: EventItem = InterSchoolDemoService.makeItem(definition);
          event.id = await DBHelper.getInstance().runInTransaction(async (): Promise<number> =>
            await EventService.createEventWithItems(context, event, [item]));
          existing.push(event);
          result.created++;
        }
        result.latestEventName = event.name;
        if (!event.description.endsWith(`\n${InterSchoolDemoService.READY}`)) {
          await InterSchoolDemoService.completeFixture(context, event, definition, operatorId);
        }
        result.scheduleCount += (await ScheduleService.getScheduleByEvent(context, event.id)).length;
      }
      result.success = true;
      result.message = `已新增 ${result.created} 场、复用 ${result.skipped} 场校际演示赛事，共 ${result.scheduleCount} 场对阵。` +
        '覆盖 7 所真实高校，含待开赛、进行中、完赛比分与晋级；比赛信息均为本地模拟。';
    } catch (err) {
      Logger.error('InterSchoolDemoService', `Append failed: ${String(err)}`);
      result.message = `补充未全部完成：${String(err)}。已新增 ${result.created} 场，已有数据保留，可重试补齐。`;
    } finally {
      InterSchoolDemoService.busy = false;
    }
    return result;
  }

  private static async requireAdmin(context: common.Context, operatorId: number): Promise<void> {
    const user: User | null = await AuthService.getCurrentUser(context);
    if (user === null || user.id !== operatorId || !user.enabled || user.role !== User.ROLE_ADMIN) {
      throw new Error('仅当前已登录且启用的管理员可补充校际演示赛程');
    }
  }

  private static makeEvent(definition: InterSchoolDefinition, marker: string, operatorId: number): Event {
    const event: Event = new Event();
    event.name = `[演示]${definition.title}`;
    event.description = `${marker}\n真实学校名称与标识仅作界面展示，比赛、队伍、场地和比分均为本地模拟，` +
      `不代表学校主办或认可。\n参赛学校：${definition.schools.join('、')}。`;
    event.rule = '四方单淘汰，半决赛胜者进入决赛。' +
      '按项目人数建立完整报名名单；单打为每校一名模拟选手。所有参赛账号均为本地演示账号。';
    event.hostSchool = definition.schools[0];
    event.isInterSchool = true;
    event.scope = Event.SCOPE_ALL;
    event.genderGroup = '不限';
    event.createdBy = operatorId;
    event.status = Event.STATUS_REGISTERING;
    event.registerDeadline = InterSchoolDemoService.minuteText(new Date(Date.now() + 4 * 86400000));
    event.startTime = InterSchoolDemoService.minuteText(new Date(Date.now() + 7 * 86400000));
    event.endTime = InterSchoolDemoService.minuteText(new Date(Date.now() + 8 * 86400000));
    return event;
  }

  private static makeItem(definition: InterSchoolDefinition): EventItem {
    const template: SportFormatTemplate | null = SportFormatPolicy.get(definition.format);
    if (template === null) {
      throw new Error('校际演示比赛形式不存在');
    }
    const item: EventItem = new EventItem();
    item.name = template.name;
    item.formatCode = template.code;
    item.type = template.type;
    item.teamSizeLimit = template.sideSize;
    item.maxParticipants = definition.schools.length;
    return item;
  }

  private static async completeFixture(context: common.Context, event: Event,
    definition: InterSchoolDefinition, operatorId: number): Promise<void> {
    const items: EventItem[] = await EventService.getItemsByEvent(context, event.id);
    const expected: EventItem = InterSchoolDemoService.makeItem(definition);
    if (items.length !== 1 || items[0].formatCode !== expected.formatCode || items[0].type !== expected.type ||
      items[0].teamSizeLimit !== expected.teamSizeLimit || items[0].maxParticipants !== expected.maxParticipants) {
      throw new Error(`${event.name}项目配置已变化，保留现状`);
    }
    const item: EventItem = items[0];
    let schedules: Schedule[] = await ScheduleService.getScheduleByEvent(context, event.id);
    const users: User[][] = await InterSchoolDemoService.ensureParticipants(context, definition, item, operatorId);
    await InterSchoolDemoService.validateExistingRoster(item, users);
    if (schedules.length === 0) {
      // 仅恢复尚未排程的专用样例，不能重开已有正式赛事或已完成样例。
      await InterSchoolDemoService.requireAdmin(context, operatorId);
      event.status = Event.STATUS_REGISTERING;
      event.registerDeadline = InterSchoolDemoService.minuteText(new Date(Date.now() + 86400000));
      await EventService.updateEvent(context, event);
      await InterSchoolDemoService.ensureRoster(context, item, users, definition, operatorId);
      const teamIds: string[] = await InterSchoolDemoService.verifyRoster(item, users, definition);
      const venues: Venue[] = await InterSchoolDemoService.ensureVenues(context, definition, operatorId);
      const start: Date = InterSchoolDemoService.firstRoundTime(definition);
      const slots: TimeSlotInput[] = await InterSchoolDemoService.ensureSlots(context, event.id, venues, start);
      const inputs: VenueInput[] = venues.map((venue: Venue): VenueInput =>
        ({ id: String(venue.id), name: venue.name }));
      await InterSchoolDemoService.requireAdmin(context, operatorId);
      await EventService.updateEventStatus(context, event.id, Event.STATUS_CLOSED);
      const generated = await ScheduleService.generateAndSaveScheduleByEventItem(context,
        event.id, item.id, teamIds, inputs, slots);
      if (!generated.success) {
        throw new Error(generated.message);
      }
      schedules = await ScheduleService.getScheduleByEvent(context, event.id);
    }
    const teamIds: string[] = await InterSchoolDemoService.verifyRoster(item, users, definition);
    if (schedules.length !== 3 || schedules.filter((match: Schedule): boolean => match.round === 1).length !== 2 ||
      schedules.filter((match: Schedule): boolean => match.round === 2).length !== 1 ||
      schedules.some((match: Schedule): boolean => match.eventId !== event.id || match.eventItemId !== item.id ||
        (match.teamAId !== null && !teamIds.includes(String(match.teamAId))) ||
        (match.teamBId !== null && !teamIds.includes(String(match.teamBId))))) {
      throw new Error(`${event.name}已有赛程结构变化，保留现状`);
    }
    await InterSchoolDemoService.requireAdmin(context, operatorId);
    InterSchoolDemoService.applyTimes(event, schedules, definition);
    await EventService.updateEvent(context, event);
    // 每轮重新读取，以使用 ResultService 根据上一轮比分推进的决赛双方。
    for (let round: number = 1; round <= definition.finishRounds; round++) {
      const current: Schedule[] = await ScheduleService.getScheduleByEvent(context, event.id);
      for (const match of current.filter((value: Schedule): boolean => value.round === round)) {
        const score = await ResultService.getResultBySchedule(context, match.id);
        if (score !== null && match.status === Schedule.STATUS_FINISHED) {
          continue; // 中断后或管理员已录入的比分保留，不用演示比分覆盖。
        }
        if (score !== null || match.status === Schedule.STATUS_FINISHED) {
          throw new Error('已有比分与赛程状态不一致，请保留现状检查');
        }
        await InterSchoolDemoService.requireAdmin(context, operatorId);
        const recorded = await ResultService.recordMatchResult(context, match.id, definition.scoreA, definition.scoreB);
        if (!recorded.success) {
          throw new Error(recorded.message);
        }
      }
    }
    // 读取结果推进后的状态，避免把已结束赛事改回进行中。
    const saved: Event | null = await new EventDao().findById(event.id);
    if (saved === null) {
      throw new Error('校际演示赛事已移除');
    }
    saved.description += `\n${InterSchoolDemoService.READY}`;
    await InterSchoolDemoService.requireAdmin(context, operatorId);
    await EventService.updateEvent(context, saved);
  }

  private static async ensureParticipants(context: common.Context, definition: InterSchoolDefinition,
    item: EventItem, operatorId: number): Promise<User[][]> {
    const teams: User[][] = [];
    const dao: UserDao = new UserDao();
    for (const school of definition.schools) {
      const members: User[] = [];
      for (let index: number = 0; index < item.teamSizeLimit; index++) {
        const account: string = InterSchoolDemoService.account(school, operatorId, index);
        let user: User | null = await dao.findByAccount(account);
        if (user === null) {
          await InterSchoolDemoService.requireAdmin(context, operatorId);
          user = new User();
          user.account = account;
          user.name = `${school}·模拟队员${index + 1}`;
          user.school = school;
          user.college = '本地演示';
          user.className = InterSchoolDemoService.ACCOUNT_TAG;
          user.gradeMajor = '模拟参赛账号';
          user.password = await PasswordUtil.hashPassword(`LocalDemo@${Date.now()}-${Math.random()}`);
          user.id = await dao.insertUser(user);
        } else if (user.school !== school || user.className !== InterSchoolDemoService.ACCOUNT_TAG ||
          user.role !== User.ROLE_STUDENT || !user.enabled) {
          throw new Error('校际演示账号标识已被占用或禁用，保留原账号');
        }
        members.push(user);
      }
      teams.push(members);
    }
    return teams;
  }

  private static async validateExistingRoster(item: EventItem, teams: User[][]): Promise<void> {
    const allowed: number[] = [];
    for (const members of teams) {
      members.forEach((user: User): void => { allowed.push(user.id); });
    }
    const registrations: Registration[] = await new RegistrationDao().findByEventItem(item.id);
    if (registrations.some((value: Registration): boolean => !allowed.includes(value.userId) ||
      (value.status !== Registration.STATUS_APPROVED && value.status !== Registration.STATUS_PENDING))) {
      throw new Error('校际演示名单已有其他成员或审核调整，未更改名单');
    }
  }

  private static async ensureRoster(context: common.Context, item: EventItem, teams: User[][],
    definition: InterSchoolDefinition, operatorId: number): Promise<void> {
    const dao: RegistrationDao = new RegistrationDao();
    const pending: number[] = [];
    for (let side: number = 0; side < teams.length; side++) {
      const members: User[] = teams[side];
      let captain: Registration | null = await dao.findByEventItemAndUser(item.id, members[0].id);
      if (captain === null) {
        await InterSchoolDemoService.requireAdmin(context, operatorId);
        const created = await RegistrationService.createTeam(context, item.id, members[0].id,
          InterSchoolDemoService.teamName(definition.schools[side], item.teamSizeLimit));
        if (!created.success || created.registration === null) {
          throw new Error(created.message);
        }
        captain = created.registration;
      }
      if (captain.teamId === null) {
        throw new Error('校际演示报名队伍缺失');
      }
      const team = await new TeamDao().findById(captain.teamId);
      if (team === null || team.eventItemId !== item.id || team.captainId !== members[0].id ||
        team.name !== InterSchoolDemoService.teamName(definition.schools[side], item.teamSizeLimit)) {
        throw new Error('校际演示队伍归属已变化，保留现状');
      }
      for (const member of members) {
        let registration: Registration | null = await dao.findByEventItemAndUser(item.id, member.id);
        if (registration === null) {
          await InterSchoolDemoService.requireAdmin(context, operatorId);
          const joined = await RegistrationService.joinTeam(context, team.id, member.id);
          if (!joined.success || joined.registration === null) {
            throw new Error(joined.message);
          }
          registration = joined.registration;
        }
        if (registration.teamId !== team.id) {
          throw new Error('校际演示成员已调整队伍，保留现状');
        }
        if (registration.status === Registration.STATUS_PENDING) {
          pending.push(registration.id);
        }
      }
    }
    if (pending.length > 0) {
      await InterSchoolDemoService.requireAdmin(context, operatorId);
      const audited = await RegistrationService.batchAuditRegistrations(context, pending, true);
      if (audited.successCount !== pending.length) {
        throw new Error(audited.message || '校际演示报名未全部审核通过');
      }
    }
  }

  private static async verifyRoster(item: EventItem, teams: User[][],
    definition: InterSchoolDefinition): Promise<string[]> {
    const registrations: Registration[] = await new RegistrationDao().findByEventItem(item.id);
    if (registrations.length !== item.teamSizeLimit * teams.length) {
      throw new Error('校际演示参赛名单人数不完整');
    }
    const ids: string[] = [];
    for (let side: number = 0; side < teams.length; side++) {
      const captain: Registration | undefined = registrations.find((value: Registration): boolean =>
        value.userId === teams[side][0].id);
      const team = captain === undefined || captain.teamId === null ? null : await new TeamDao().findById(captain.teamId);
      if (team === null || team.eventItemId !== item.id || team.captainId !== teams[side][0].id ||
        team.name !== InterSchoolDemoService.teamName(definition.schools[side], item.teamSizeLimit)) {
        throw new Error('校际演示队伍归属已变化');
      }
      const members = await new TeamMemberDao().findByTeamId(team.id);
      if (members.length !== item.teamSizeLimit || teams[side].some((user: User): boolean =>
        !members.some((member: TeamMember): boolean => member.userId === user.id) ||
        !registrations.some((value: Registration): boolean => value.userId === user.id &&
          value.teamId === team.id && value.status === Registration.STATUS_APPROVED))) {
        throw new Error('校际演示队伍须具备完整且已审核的报名名单');
      }
      ids.push(String(team.id));
    }
    return ids;
  }

  private static teamName(school: string, teamSize: number): string {
    return `${school}·${teamSize === 1 ? '演示选手' : '演示队'}`;
  }

  private static account(school: string, operatorId: number, index: number): string {
    let hash: number = 0;
    for (let offset: number = 0; offset < school.length; offset++) {
      hash = (hash * 31 + school.charCodeAt(offset)) >>> 0;
    }
    return `interschool_v1_${operatorId}_${hash}_${index}`;
  }

  private static async ensureVenues(context: common.Context, definition: InterSchoolDefinition,
    operatorId: number): Promise<Venue[]> {
    const all: Venue[] = await VenueService.getVenues(context);
    const result: Venue[] = [];
    for (let index: number = 0; index < 2; index++) {
      const location: string = `[校际演示-v1:${definition.key}:venue:${operatorId}:${index}] 虚拟场地，无真实地点`;
      let venue: Venue | undefined = all.find((value: Venue): boolean => value.location === location);
      if (venue === undefined) {
        await InterSchoolDemoService.requireAdmin(context, operatorId);
        venue = new Venue();
        venue.name = `校际${definition.format.startsWith('basketball') ? '篮球' :
          definition.format.startsWith('football') ? '足球' :
          definition.format.startsWith('badminton') ? '羽毛球' : '乒乓球'}演示场 ${index + 1}`;
        venue.location = location;
        const saved = await VenueService.saveVenue(context, venue);
        if (!saved.success) {
          throw new Error(saved.message);
        }
      }
      result.push(venue);
    }
    return result;
  }

  private static async ensureSlots(context: common.Context, eventId: number, venues: Venue[],
    start: Date): Promise<TimeSlotInput[]> {
    const existing: EventTimeSlotItem[] = await VenueService.getEventTimeSlots(context, eventId);
    const result: TimeSlotInput[] = [];
    for (let round: number = 0; round < 2; round++) {
      const time: Date = new Date(start.getTime() + round * 120 * 60000);
      // 每场独立日期，午夜附近创建也不会写入跨日的非法时间段。
      if (time.getHours() === 23 && time.getMinutes() > 14) {
        time.setHours(0, 0, 0, 0);
        time.setDate(time.getDate() + 1);
      }
      for (let side: number = 0; side < (round === 0 ? 2 : 1); side++) {
        const text: string = InterSchoolDemoService.minuteText(time);
        const slot: EventTimeSlot = new EventTimeSlot();
        slot.eventId = eventId;
        slot.venueId = venues[side].id;
        slot.slotDate = text.substring(0, 10);
        slot.startTime = text.substring(11);
        slot.endTime = InterSchoolDemoService.minuteText(new Date(time.getTime() + 45 * 60000)).substring(11);
        if (!existing.some((value: EventTimeSlotItem): boolean => value.venueId === slot.venueId &&
          value.slotDate === slot.slotDate && value.startTime === slot.startTime && value.endTime === slot.endTime)) {
          const saved = await VenueService.saveEventTimeSlot(context, slot);
          if (!saved.success) {
            throw new Error(saved.message);
          }
        }
        result.push({ venueId: String(slot.venueId), date: slot.slotDate,
          startTime: slot.startTime, endTime: slot.endTime });
      }
    }
    return result;
  }

  private static firstRoundTime(definition: InterSchoolDefinition): Date {
    const now: Date = new Date();
    if (definition.dayOffset !== 0) {
      return new Date(now.getFullYear(), now.getMonth(), now.getDate() + definition.dayOffset, 14, 0);
    }
    return new Date(Date.now() - (definition.finishRounds > 0 ? 130 : 10) * 60000);
  }

  private static applyTimes(event: Event, schedules: Schedule[], definition: InterSchoolDefinition): void {
    const times: number[] = schedules.map((match: Schedule): number => {
      const time: number | null = DateTimeUtil.parseLocalMinuteText(match.matchTime);
      if (time === null) { throw new Error('校际演示赛程时间格式无效'); }
      return time;
    });
    const start: number = Math.min(...times);
    const end: number = Math.max(...times);
    event.startTime = InterSchoolDemoService.minuteText(new Date(start - 15 * 60000));
    event.endTime = InterSchoolDemoService.minuteText(new Date(end + 90 * 60000));
    event.registerDeadline = InterSchoolDemoService.minuteText(new Date(
      Math.min(start - 86400000, Date.now() - 60000)));
    event.status = schedules.every((match: Schedule): boolean => match.status === Schedule.STATUS_FINISHED) ?
      Event.STATUS_FINISHED : definition.state === Event.STATUS_CLOSED ? Event.STATUS_CLOSED : Event.STATUS_ONGOING;
  }

  private static minuteText(date: Date): string {
    const pad = (value: number): string => value.toString().padStart(2, '0');
    return `${date.getFullYear()}-${pad(date.getMonth() + 1)}-${pad(date.getDate())} ` +
      `${pad(date.getHours())}:${pad(date.getMinutes())}`;
  }
}
