import { common } from '@kit.AbilityKit';
import { Logger } from '../common/utils/Logger';
import { DateTimeUtil } from '../common/utils/DateTimeUtil';
import { Event } from '../model/Event';
import { EventItem } from '../model/EventItem';
import { Venue } from '../model/Venue';
import { DBHelper } from '../data/DBHelper';
import { EventDao } from '../data/EventDao';
import { EventItemDao } from '../data/EventItemDao';
import { EventAnnouncementDao } from '../data/EventAnnouncementDao';
import { EventTimeSlotDao } from '../data/EventTimeSlotDao';
import { MatchResultDao } from '../data/MatchResultDao';
import { RegistrationDao } from '../data/RegistrationDao';
import { ScheduleDao } from '../data/ScheduleDao';
import { TeamDao } from '../data/TeamDao';
import { TeamMemberDao } from '../data/TeamMemberDao';
import { VenueDao } from '../data/VenueDao';
import { User } from '../model/User';
import { AuthService } from './AuthService';
import { OperationLogService } from './OperationLogService';

const EVENT_TAG: string = 'EventService';

/**
 * 赛事业务服务：赛事列表/详情/项目/场地。
 */
export class EventService {
  public static async getEventList(context: common.Context): Promise<Array<Event>> {
    await EventService.ensureReady(context);
    await EventService.autoCloseExpiredEvents();
    return await new EventDao().findAll();
  }

  public static async getEventDetail(context: common.Context, eventId: number): Promise<Event | null> {
    await EventService.ensureReady(context);
    await EventService.autoCloseExpiredEvents();
    return await new EventDao().findById(eventId);
  }

  /** 查询“进行中”状态的赛事，供学生端进行中 Tab 展示赛程。 */
  public static async getOngoingEvents(context: common.Context): Promise<Array<Event>> {
    await EventService.ensureReady(context);
    return await new EventDao().findByStatus(Event.STATUS_ONGOING);
  }

  public static async getItemsByEvent(context: common.Context, eventId: number): Promise<Array<EventItem>> {
    await EventService.ensureReady(context);
    return await new EventItemDao().findByEventId(eventId);
  }

  public static async getVenues(context: common.Context): Promise<Array<Venue>> {
    await EventService.ensureReady(context);
    return await new VenueDao().findAll();
  }

  public static async createEvent(context: common.Context, event: Event): Promise<number> {
    await EventService.ensureReady(context);
    const eventId: number = await new EventDao().insertEvent(event);
    Logger.info(EVENT_TAG, `Event created, id: ${eventId}`);
    return eventId;
  }

  /**
   * 创建赛事并写入其项目列表，供管理员新建赛事表单使用。
   */
  public static async createEventWithItems(context: common.Context, event: Event,
    items: Array<EventItem>): Promise<number> {
    const eventId: number = await EventService.createEvent(context, event);
    const itemDao: EventItemDao = new EventItemDao();
    for (const item of items) {
      item.eventId = eventId;
      await itemDao.insertEventItem(item);
    }
    Logger.info(EVENT_TAG, `Event ${eventId} created with ${items.length} items.`);
    return eventId;
  }

  /**
   * 更新赛事基本信息（名称、说明、时间、截止时间、状态）。
   */
  public static async updateEvent(context: common.Context, event: Event): Promise<boolean> {
    await EventService.ensureReady(context);
    const updatedCount: number = await new EventDao().updateEvent(event);
    Logger.info(EVENT_TAG, `Event ${event.id} updated, affected rows: ${updatedCount}`);
    return updatedCount > 0;
  }

  /**
   * 保存赛事项目列表：已存在的项目更新，新增项目插入，被移除的项目删除。
   */
  public static async saveEventItems(context: common.Context, eventId: number,
    items: Array<EventItem>): Promise<void> {
    await EventService.ensureReady(context);
    const itemDao: EventItemDao = new EventItemDao();
    const existingItems: Array<EventItem> = await itemDao.findByEventId(eventId);
    const keptIds: Array<number> = [];
    for (const item of items) {
      if (item.id > 0) {
        keptIds.push(item.id);
        await itemDao.updateEventItem(item);
      } else {
        item.eventId = eventId;
        await itemDao.insertEventItem(item);
      }
    }
    for (const existingItem of existingItems) {
      if (!keptIds.includes(existingItem.id)) {
        await itemDao.deleteById(existingItem.id);
        Logger.info(EVENT_TAG, `Event item ${existingItem.id} removed.`);
      }
    }
    Logger.info(EVENT_TAG, `Event ${eventId} items saved, total: ${items.length}.`);
  }

  public static async updateEventStatus(context: common.Context, eventId: number, status: string): Promise<boolean> {
    await EventService.ensureReady(context);
    const eventDao: EventDao = new EventDao();
    const event: Event | null = await eventDao.findById(eventId);
    if (event === null) {
      return false;
    }
    event.status = status;
    await eventDao.updateEvent(event);
    Logger.info(EVENT_TAG, `Event ${eventId} status -> ${status}`);
    return true;
  }

  /**
   * 删除赛事及其全部关联数据（公告/时间段/报名/队伍成员/队伍/赛程/比分），
   * 成功后写入操作日志。当前页面暂无删除赛事入口，该方法供后续功能复用。
   */
  public static async deleteEvent(context: common.Context, eventId: number): Promise<boolean> {
    await EventService.ensureReady(context);
    const eventDao: EventDao = new EventDao();
    const event = await eventDao.findById(eventId);
    if (event === null) {
      return false;
    }

    const scheduleDao: ScheduleDao = new ScheduleDao();
    const matchResultDao: MatchResultDao = new MatchResultDao();
    const schedules = await scheduleDao.findByEventId(eventId);
    for (const schedule of schedules) {
      const matchResult = await matchResultDao.findByScheduleId(schedule.id);
      if (matchResult !== null) {
        await matchResultDao.deleteById(matchResult.id);
      }
      await scheduleDao.deleteById(schedule.id);
    }

    const itemDao: EventItemDao = new EventItemDao();
    const registrationDao: RegistrationDao = new RegistrationDao();
    const teamDao: TeamDao = new TeamDao();
    const teamMemberDao: TeamMemberDao = new TeamMemberDao();
    const items = await itemDao.findByEventId(eventId);
    for (const item of items) {
      const registrations = await registrationDao.findByEventItem(item.id);
      for (const registration of registrations) {
        await registrationDao.deleteById(registration.id);
      }
      const teams = await teamDao.findByEventItemId(item.id);
      for (const team of teams) {
        const members = await teamMemberDao.findByTeamId(team.id);
        for (const member of members) {
          await teamMemberDao.deleteById(member.id);
        }
        await teamDao.deleteById(team.id);
      }
      await itemDao.deleteById(item.id);
    }

    await new EventTimeSlotDao().deleteByEventId(eventId);
    const announcements = await new EventAnnouncementDao().findByEventId(eventId);
    for (const announcement of announcements) {
      await new EventAnnouncementDao().deleteById(announcement.id);
    }

    await eventDao.deleteById(eventId);
    const operator: User | null = await AuthService.getCurrentUser(context);
    await OperationLogService.record(context, operator, OperationLogService.ACTION_DELETE_EVENT,
      `赛事#${eventId}（${event.name}）`, '删除赛事及其关联数据');
    Logger.info(EVENT_TAG, `Event ${eventId} deleted with related data.`);
    return true;
  }

  /**
   * 自动截止：状态仍为“报名中”且已过报名截止时间的赛事，自动转为“已截止”。
   * 在读取赛事列表/详情时执行，避免依赖管理员手动关闭；未设置截止时间的不处理。
   */
  private static async autoCloseExpiredEvents(): Promise<void> {
    const eventDao: EventDao = new EventDao();
    const registeringEvents: Array<Event> = await eventDao.findByStatus(Event.STATUS_REGISTERING);
    const now: string = DateTimeUtil.currentMinuteText();
    for (const event of registeringEvents) {
      if (event.registerDeadline !== '' && event.registerDeadline < now) {
        event.status = Event.STATUS_CLOSED;
        await eventDao.updateEvent(event);
        Logger.info(EVENT_TAG, `Event ${event.id} auto closed by deadline: ${event.registerDeadline}`);
      }
    }
  }

  private static async ensureReady(context: common.Context): Promise<void> {
    await DBHelper.getInstance().init(context);
  }
}
