import { common } from '@kit.AbilityKit';
import { Logger } from '../common/utils/Logger';
import { DBHelper } from '../data/DBHelper';
import { RemoteGateway } from '../data/RemoteGateway';
import { EventItemDao } from '../data/EventItemDao';
import { RegistrationDao } from '../data/RegistrationDao';
import { SeedData } from '../data/SeedData';
import { TeamDao } from '../data/TeamDao';
import { TestDataDao } from '../data/TestDataDao';
import { UserDao } from '../data/UserDao';
import { VenueDao } from '../data/VenueDao';
import { Event } from '../model/Event';
import { EventItem } from '../model/EventItem';
import { EventTimeSlot } from '../model/EventTimeSlot';
import { Schedule } from '../model/Schedule';
import { User } from '../model/User';
import { Venue } from '../model/Venue';
import { PasswordUtil } from '../common/utils/PasswordUtil';
import { EventService } from './EventService';
import { RegistrationService, RosterItem } from './RegistrationService';
import { ResultService } from './ResultService';
import { ScheduleGenerationResult, ScheduleService } from './ScheduleService';
import { AnnouncementService } from './AnnouncementService';
import { TimeSlotInput, VenueInput } from './ScheduleAlgorithm';
import { EventTimeSlotItem, VenueService } from './VenueService';

const FACTORY_TAG: string = 'TestDataFactory';

/** 时间段窗口：某一小时内可用的场地数量。 */
interface SlotWindow {
  hour: number;
  venueCount: number;
}

/** 测试造数操作结果。 */
export class TestDataResult {
  public success: boolean = false;
  public message: string = '';
}

/**
 * 测试数据工厂（仅管理员测试入口使用，不进学生端）：
 * 按《毕设功能清单》规则调用真实业务 service 生成 4/8/12 队全流程数据，
 * 便于模块回归与答辩演示；核心业务逻辑（报名校验、批量审核、排程、比分推进）均未被绕过。
 */
export class TestDataFactory {
  private static readonly DEMO_EVENT_NAME: string = '答辩演示赛-校园篮球联赛';
  private static readonly SLOT_DATE: string = '2026-10-10';
  private static readonly EVENT_START: string = '2026-10-10 09:00';
  private static readonly EVENT_END: string = '2026-10-20 18:00';
  private static readonly DEADLINE: string = '2026-10-01 18:00';
  private static readonly STUDENT_ACCOUNTS: Array<string> = [
    '20230001', '20230002', '20230003', '20230004',
    '20230005', '20230006', '20230007', '20230008'
  ];
  private static readonly PROJECT_B_ACCOUNTS: Array<string> = [
    '20230009', '20230010', '20230011', '20230012'
  ];
  private static readonly TEAM_NAMES_4: Array<string> = ['先锋队', '战狼队', '飞鹰队', '雷霆队'];
  private static readonly TEAM_NAMES_8: Array<string> =
    ['麒麟队', '雄狮队', '猎豹队', '旋风队', '战狼队', '飞鹰队', '雷霆队', '先锋队'];
  private static readonly TEAM_NAMES_12A: Array<string> =
    ['旭日队', '逐风队', '烈焰队', '凌云队', '星辰队', '雷鸣队', '疾风队', '龙腾队'];
  private static readonly TEAM_NAMES_12B: Array<string> = ['傲雪队', '沧海队', '苍穹队', '皓月队'];

  /**
   * 重置数据：清空全部业务表，恢复预置账号/场地/示例赛事。
   */
  public static async resetData(context: common.Context): Promise<TestDataResult> {
    const result: TestDataResult = new TestDataResult();
    await RemoteGateway.initialize(context);
    if (RemoteGateway.isEnabled()) {
      result.message = '测试造数仅支持本机数据，请先切换到“本机演示”';
      return result;
    }
    try {
      await TestDataFactory.ensureReady(context);
      await new TestDataDao().resetBusinessData();
      await SeedData.ensureSeedData();
      result.success = true;
      result.message = '已重置：业务数据已清空，预置账号/场地/示例赛事已重建';
    } catch (err) {
      Logger.error(FACTORY_TAG, `resetData failed: ${JSON.stringify(err)}`);
      result.message = '重置失败，请稍后重试';
    }
    return result;
  }

  /**
   * 一键造 N 队全流程（N=4/8/12）：
   * 重置 → 建赛事+团体项目 → 配置按轮次分时段窗口的可用时间段 → 多账号建队报名 →
   * 批量审核 → 关闭/开始比赛（进行中）→ 生成赛程。
   */
  public static async buildFullFlow(context: common.Context, teamCount: number): Promise<TestDataResult> {
    const result: TestDataResult = new TestDataResult();
    await RemoteGateway.initialize(context);
    if (RemoteGateway.isEnabled()) {
      result.message = '测试造数仅支持本机数据，请先切换到“本机演示”';
      return result;
    }
    try {
      await TestDataFactory.ensureReady(context);
      await new TestDataDao().resetBusinessData();
      await SeedData.ensureSeedData();
      const eventId: number = await TestDataFactory.createEvent(context, teamCount);
      await TestDataFactory.createSlots(context, eventId, teamCount);
      const registrationCount: number = await TestDataFactory.createRegistrations(context, eventId, teamCount);
      await TestDataFactory.approveAll(context, eventId);
      await EventService.updateEventStatus(context, eventId, Event.STATUS_CLOSED);
      await EventService.updateEventStatus(context, eventId, Event.STATUS_ONGOING);
      const scheduleResult: ScheduleGenerationResult = await TestDataFactory.generateSchedulesByEventItem(context, eventId);
      if (!scheduleResult.success) {
        result.message = `造数失败：${scheduleResult.message}`;
        return result;
      }
      result.success = true;
      result.message = `${teamCount} 队全流程已就绪：赛事已开始，报名 ${registrationCount} 条全部通过，` +
        `赛程 ${scheduleResult.savedCount} 场已生成（可到赛程页查看，学生端“进行中”可见）`;
    } catch (err) {
      Logger.error(FACTORY_TAG, `buildFullFlow(${teamCount}) failed: ${JSON.stringify(err)}`);
      result.message = '造数失败，请查看日志';
    }
    return result;
  }

  /**
   * 一键模拟完赛：对最新赛事逐轮录入 2:1（A 队胜），走真实 ResultService 推进直到赛事结束。
   */
  public static async simulateComplete(context: common.Context): Promise<TestDataResult> {
    const result: TestDataResult = new TestDataResult();
    await RemoteGateway.initialize(context);
    if (RemoteGateway.isEnabled()) {
      result.message = '测试造数仅支持本机数据，请先切换到“本机演示”';
      return result;
    }
    try {
      await TestDataFactory.ensureReady(context);
      const latest: Event | null = await TestDataFactory.getLatestEvent(context);
      if (latest === null) {
        result.message = '暂无赛事，请先执行“一键造全流程”';
        return result;
      }
      if (latest.status === Event.STATUS_FINISHED) {
        result.success = true;
        result.message = `赛事“${latest.name}”已是“已结束”，无需模拟`;
        return result;
      }
      if (latest.status !== Event.STATUS_ONGOING) {
        result.message = `赛事“${latest.name}”不是“进行中”，请先执行造数`;
        return result;
      }
      const teamItems: Array<EventItem> = (await new EventItemDao().findByEventId(latest.id))
        .filter((item: EventItem): boolean => item.type === EventItem.TYPE_TEAM);
      if (teamItems.length === 0) {
        result.message = '最新赛事暂无赛程，请先执行造数';
        return result;
      }
      let recordedCount: number = 0;
      let skippedCount: number = 0;
      for (const item of teamItems) {
        const itemResult: TestDataResult = await TestDataFactory.simulateEventItemComplete(context, latest.id, item.id);
        if (!itemResult.success) {
          result.message = `模拟完赛失败（${item.name}）：${itemResult.message}`;
          return result;
        }
        recordedCount += Number.parseInt(itemResult.message.split('|')[0]) || 0;
        skippedCount += Number.parseInt(itemResult.message.split('|')[1]) || 0;
      }
      result.success = true;
      result.message = `已模拟完赛：录入 ${recordedCount} 场、跳过已完赛 ${skippedCount} 场，赛事已结束`;
    } catch (err) {
      Logger.error(FACTORY_TAG, `simulateComplete failed: ${JSON.stringify(err)}`);
      result.message = '模拟完赛失败，请查看日志';
    }
    return result;
  }

  /**
   * 一键生成答辩演示数据：预置一场完整赛事演示链——
   * 赛事已发布并开始、项目与报名就绪、报名全部审核通过、参赛名单完整、
   * 场地与时间段可用、赛程已生成、第 1 轮比分已录入（决赛对阵自动推进）、公告已发布。
   * 复用现有造数与模拟逻辑，不改排程算法；重复调用会重建演示数据。
   */
  public static async buildDemoData(context: common.Context): Promise<TestDataResult> {
    const result: TestDataResult = new TestDataResult();
    await RemoteGateway.initialize(context);
    if (RemoteGateway.isEnabled()) {
      result.message = '测试造数仅支持本机数据，请先切换到“本机演示”';
      return result;
    }
    try {
      await TestDataFactory.ensureReady(context);
      await new TestDataDao().resetBusinessData();
      await SeedData.ensureSeedData();
      const eventId: number = await TestDataFactory.createEvent(context, 4,
        TestDataFactory.DEMO_EVENT_NAME, '答辩演示数据（管理员测试入口一键生成）');
      await TestDataFactory.createSlots(context, eventId, 4);
      const registrationCount: number = await TestDataFactory.createRegistrations(context, eventId, 4);
      await TestDataFactory.approveAll(context, eventId);
      await EventService.updateEventStatus(context, eventId, Event.STATUS_CLOSED);
      await EventService.updateEventStatus(context, eventId, Event.STATUS_ONGOING);
      const scheduleResult: ScheduleGenerationResult = await TestDataFactory.generateSchedulesByEventItem(context, eventId);
      if (!scheduleResult.success) {
        result.message = `演示数据生成失败：${scheduleResult.message}`;
        return result;
      }

      let recordedCount: number = 0;
      const schedules = await ScheduleService.getScheduleByEventItem(context,
        (await new EventItemDao().findByEventId(eventId))[0].id);
      for (const schedule of schedules) {
        if (schedule.round !== 1) {
          continue;
        }
        const recordResult = await ResultService.recordMatchResult(context, schedule.id, 2, 1);
        if (!recordResult.success) {
          result.message = `演示比分录入失败：${recordResult.message}`;
          return result;
        }
        recordedCount++;
      }

      await AnnouncementService.createAnnouncement(context, eventId,
        '演示公告-赛程与比分说明',
        '本赛事为答辩演示数据：报名已全部审核通过，第 1 轮比分已录入，决赛对阵已自动生成，' +
        '可按 赛事→报名→审核→名单→排程→比分→统计→公告 顺序现场演示。');

      result.success = true;
      result.message = `答辩演示数据已就绪：赛事“${TestDataFactory.DEMO_EVENT_NAME}”已发布并进行中，` +
        `报名 ${registrationCount} 条全部通过，赛程 ${scheduleResult.savedCount} 场（已录入比分 ${recordedCount} 场），` +
        '公告已发布；可按 赛事→报名→审核→名单→排程→比分→统计→公告 顺序演示';
    } catch (err) {
      Logger.error(FACTORY_TAG, `buildDemoData failed: ${JSON.stringify(err)}`);
      result.message = '演示数据生成失败，请查看日志';
    }
    return result;
  }

  /** 是否已存在答辩演示赛事（页面用于区分“首次生成”与“重建”提示）。 */
  public static async isDemoDataExists(context: common.Context): Promise<boolean> {
    await TestDataFactory.ensureReady(context);
    const events = await EventService.getEventList(context);
    for (const event of events) {
      if (event.name === TestDataFactory.DEMO_EVENT_NAME) {
        return true;
      }
    }
    return false;
  }

  /** 最新赛事（按 id 倒序），供模拟完赛与页面展示目标。 */
  public static async getLatestEvent(context: common.Context): Promise<Event | null> {
    await TestDataFactory.ensureReady(context);
    const events: Array<Event> = await EventService.getEventList(context);
    return events.length === 0 ? null : events[0];
  }

  private static async createEvent(context: common.Context, teamCount: number,
    eventName: string = '', description: string = ''): Promise<number> {
    const admin: User | null = await new UserDao().findByAccount('admin');
    const event: Event = new Event();
    event.name = eventName === '' ? TestDataFactory.eventName(teamCount) : eventName;
    event.description = description === '' ? '测试数据一键生成（管理员测试入口）' : description;
    event.startTime = TestDataFactory.EVENT_START;
    event.endTime = TestDataFactory.EVENT_END;
    event.registerDeadline = TestDataFactory.DEADLINE;
    event.status = Event.STATUS_REGISTERING;
    event.createdBy = admin === null ? 0 : admin.id;

    const itemA: EventItem = new EventItem();
    itemA.name = teamCount === 12 ? '12队团体A' : `${teamCount}队团体赛`;
    itemA.type = EventItem.TYPE_TEAM;
    itemA.maxParticipants = teamCount === 12 ? 8 : teamCount;
    itemA.teamSizeLimit = teamCount === 12 ? 1 : 2;

    const items: Array<EventItem> = [itemA];
    if (teamCount === 12) {
      const itemB: EventItem = new EventItem();
      itemB.name = '12队团体B';
      itemB.type = EventItem.TYPE_TEAM;
      itemB.maxParticipants = 8;
      itemB.teamSizeLimit = 1;
      items.push(itemB);
    }
    return await EventService.createEventWithItems(context, event, items);
  }

  /**
   * 可用时间段按“轮次窗口”排列：第 1 轮用最早窗口、第 2 轮用下一窗口……
   * 保证晋级队伍前后轮比赛时间不重叠（规避已知“同时段双赛”排程大问题，见模块8测试记录）。
   */
  private static async createSlots(context: common.Context, eventId: number, teamCount: number): Promise<void> {
    const venues: Array<Venue> = await new VenueDao().findAll();
    const windows: Array<SlotWindow> = TestDataFactory.getSlotWindows(teamCount);
    for (const window of windows) {
      const startHour: number = window.hour;
      const endHour: number = window.hour + 1;
      const usedVenueCount: number = Math.min(window.venueCount, venues.length);
      for (let index: number = 0; index < usedVenueCount; index++) {
        const slot: EventTimeSlot = new EventTimeSlot();
        slot.eventId = eventId;
        slot.venueId = venues[index].id;
        slot.slotDate = TestDataFactory.SLOT_DATE;
        slot.startTime = `${TestDataFactory.pad2(startHour)}:00`;
        slot.endTime = `${TestDataFactory.pad2(endHour)}:00`;
        await VenueService.saveEventTimeSlot(context, slot);
      }
    }
  }

  private static getSlotWindows(teamCount: number): Array<SlotWindow> {
    if (teamCount === 4) {
      return [{ hour: 9, venueCount: 2 }, { hour: 10, venueCount: 2 }];
    }
    if (teamCount === 8) {
      return [{ hour: 9, venueCount: 4 }, { hour: 10, venueCount: 2 }, { hour: 11, venueCount: 1 }];
    }
    return [
      { hour: 9, venueCount: 4 },
      { hour: 10, venueCount: 4 },
      { hour: 11, venueCount: 2 },
      { hour: 12, venueCount: 1 }
    ];
  }

  private static async createRegistrations(context: common.Context, eventId: number,
    teamCount: number): Promise<number> {
    const items: Array<EventItem> = await new EventItemDao().findByEventId(eventId);
    const itemA: EventItem = items[0];
    const users: Array<User> = [];
    for (const account of TestDataFactory.STUDENT_ACCOUNTS) {
      const user: User | null = await new UserDao().findByAccount(account);
      if (user !== null) {
        users.push(user);
      }
    }
    if (teamCount === 4) {
      for (let index: number = 0; index < 4; index++) {
        await RegistrationService.createTeam(context, itemA.id, users[index].id,
          TestDataFactory.TEAM_NAMES_4[index]);
      }
      const teams = await new TeamDao().findByEventItemId(itemA.id);
      for (let index: number = 0; index < 4; index++) {
        await RegistrationService.joinTeam(context, teams[index].id, users[index + 4].id);
      }
      return 8;
    }
    if (teamCount === 8) {
      for (let index: number = 0; index < 8; index++) {
        await RegistrationService.createTeam(context, itemA.id, users[index].id,
          TestDataFactory.TEAM_NAMES_8[index]);
      }
      return 8;
    }
    for (let index: number = 0; index < 8; index++) {
      await RegistrationService.createTeam(context, itemA.id, users[index].id,
        TestDataFactory.TEAM_NAMES_12A[index]);
    }
    await TestDataFactory.ensureProjectBUsers();
    const itemB: EventItem = items[1];
    for (let index: number = 0; index < TestDataFactory.PROJECT_B_ACCOUNTS.length; index++) {
      const user: User | null = await new UserDao().findByAccount(TestDataFactory.PROJECT_B_ACCOUNTS[index]);
      if (user === null) {
        throw new Error(`Missing project B test user: ${TestDataFactory.PROJECT_B_ACCOUNTS[index]}`);
      }
      await RegistrationService.createTeam(context, itemB.id, user.id,
        TestDataFactory.TEAM_NAMES_12B[index]);
    }
    return 12;
  }

  private static async ensureProjectBUsers(): Promise<void> {
    const userDao: UserDao = new UserDao();
    for (let index: number = 0; index < TestDataFactory.PROJECT_B_ACCOUNTS.length; index++) {
      const account: string = TestDataFactory.PROJECT_B_ACCOUNTS[index];
      if (await userDao.findByAccount(account) !== null) {
        continue;
      }
      const user: User = new User();
      user.account = account;
      user.password = await PasswordUtil.hashPassword('123456');
      user.name = `测试学生${index + 9}`;
      user.role = User.ROLE_STUDENT;
      await userDao.insertUser(user);
    }
  }

  private static async approveAll(context: common.Context, eventId: number): Promise<void> {
    const items: Array<EventItem> = await new EventItemDao().findByEventId(eventId);
    const registrationDao: RegistrationDao = new RegistrationDao();
    const registrationIds: Array<number> = [];
    for (const item of items) {
      const registrations = await registrationDao.findByEventItem(item.id);
      for (const registration of registrations) {
        registrationIds.push(registration.id);
      }
    }
    await RegistrationService.batchAuditRegistrations(context, registrationIds, true);
  }

  private static async generateSchedulesByEventItem(context: common.Context,
    eventId: number): Promise<ScheduleGenerationResult> {
    const result: ScheduleGenerationResult = new ScheduleGenerationResult();
    const slotItems: Array<EventTimeSlotItem> = await VenueService.getEventTimeSlots(context, eventId);
    const venues: Array<VenueInput> = [];
    const slots: Array<TimeSlotInput> = [];
    const seenVenueIds: Array<number> = [];
    for (const slot of slotItems) {
      if (!seenVenueIds.includes(slot.venueId)) {
        seenVenueIds.push(slot.venueId);
        const venueInput: VenueInput = new VenueInput();
        venueInput.id = slot.venueId.toString();
        venueInput.name = slot.venueName;
        venues.push(venueInput);
      }
      const timeSlot: TimeSlotInput = new TimeSlotInput();
      timeSlot.venueId = slot.venueId.toString();
      timeSlot.date = slot.slotDate;
      timeSlot.startTime = slot.startTime;
      timeSlot.endTime = slot.endTime;
      slots.push(timeSlot);
    }
    const items: Array<EventItem> = (await new EventItemDao().findByEventId(eventId))
      .filter((item: EventItem): boolean => item.type === EventItem.TYPE_TEAM);
    for (const item of items) {
      const roster: Array<RosterItem> = await RegistrationService.getRosterItems(context, eventId, item.id, '');
      const teamIds: Array<string> = [];
      for (const rosterItem of roster) {
        if (rosterItem.teamId > 0 && !teamIds.includes(rosterItem.teamId.toString())) {
          teamIds.push(rosterItem.teamId.toString());
        }
      }
      const itemResult: ScheduleGenerationResult = await ScheduleService.generateAndSaveScheduleByEventItem(
        context, eventId, item.id, teamIds, venues, slots);
      if (!itemResult.success) {
        result.message = `${item.name}：${itemResult.message}`;
        return result;
      }
      result.savedCount += itemResult.savedCount;
    }
    result.success = items.length > 0;
    result.message = result.success ? `已按项目生成 ${result.savedCount} 场赛程` : '赛事没有可排程的团体项目';
    return result;
  }

  private static async simulateEventItemComplete(context: common.Context, eventId: number,
    eventItemId: number): Promise<TestDataResult> {
    const result: TestDataResult = new TestDataResult();
    let recordedCount: number = 0;
    let skippedCount: number = 0;
    const initial: Array<Schedule> = await ScheduleService.getScheduleByEventItem(context, eventItemId);
    let maxRound: number = 0;
    for (const schedule of initial) {
      maxRound = Math.max(maxRound, schedule.round);
    }
    if (maxRound <= 0) {
      result.message = '0|0|暂无赛程';
      return result;
    }
    for (let round: number = 1; round <= maxRound; round++) {
      const schedules: Array<Schedule> = await ScheduleService.getScheduleByEventItem(context, eventItemId);
      for (const schedule of schedules) {
        if (schedule.round !== round || schedule.status === Schedule.STATUS_FINISHED) {
          if (schedule.round === round && schedule.status === Schedule.STATUS_FINISHED) {
            skippedCount++;
          }
          continue;
        }
        if (schedule.teamAId === null || schedule.teamBId === null) {
          continue;
        }
        const recordResult = await ResultService.recordMatchResult(context, schedule.id, 2, 1);
        if (!recordResult.success) {
          result.message = `0|0|第 ${round} 轮：${recordResult.message}`;
          return result;
        }
        recordedCount++;
      }
    }
    result.success = true;
    result.message = `${recordedCount}|${skippedCount}|完成`;
    return result;
  }

  private static eventName(teamCount: number): string {
    return `模块8-${teamCount}队测试赛`;
  }

  private static pad2(value: number): string {
    return value < 10 ? `0${value}` : `${value}`;
  }

  private static async ensureReady(context: common.Context): Promise<void> {
    await RemoteGateway.initialize(context);
    if (!RemoteGateway.isEnabled()) {
      await DBHelper.getInstance().init(context);
    }
  }
}
