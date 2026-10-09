import { RemoteGateway } from '../data/RemoteGateway';
import { common } from '@kit.AbilityKit';
import { Logger } from '../common/utils/Logger';
import { Event } from '../model/Event';
import { EventItem } from '../model/EventItem';
import { Registration } from '../model/Registration';
import { Schedule } from '../model/Schedule';
import { DBHelper } from '../data/DBHelper';
import { EventDao } from '../data/EventDao';
import { EventItemDao } from '../data/EventItemDao';
import { RegistrationDao } from '../data/RegistrationDao';
import { ScheduleDao } from '../data/ScheduleDao';
import { TeamDao } from '../data/TeamDao';
import { User } from '../model/User';
import { UserDao } from '../data/UserDao';

const STATS_TAG: string = 'StatsService';

/** 赛事状态总览：四类状态数量。 */
export class EventStatusStat {
  public registering: number = 0;
  public closed: number = 0;
  public ongoing: number = 0;
  public finished: number = 0;
  public total: number = 0;
}

/** 单赛事统计：报名/团队/审核状态/赛程进度。 */
export class EventDetailStat {
  public registrationCount: number = 0;
  public teamCount: number = 0;
  public pendingCount: number = 0;
  public approvedCount: number = 0;
  public rejectedCount: number = 0;
  public finishedMatchCount: number = 0;
  public totalMatchCount: number = 0;
}

/** 项目分布项：项目名 + 报名人数。 */
export class ItemDistributionItem {
  public itemName: string = '';
  public count: number = 0;
}

/** 班级分布项：班级 + 报名人数（未填写班级归入“未填写”）。 */
export class ClassDistributionItem {
  public className: string = '';
  public count: number = 0;
}

/**
 * 数据统计服务：全部指标实时从数据库聚合，供 StatsPage 使用。
 * 页面不直接写 SQL，聚合逻辑统一放在本服务。
 */
export class StatsService {
  public static async getEventOptions(context: common.Context): Promise<Array<Event>> {
    await RemoteGateway.initialize(context);
    if (RemoteGateway.isEnabled()) {
      return await RemoteGateway.call<Array<Event>>('StatsService', 'getEventOptions', []);
    }
    await DBHelper.getInstance().init(context);
    return await new EventDao().findAll();
  }

  public static async getEventStatusOverview(context: common.Context): Promise<EventStatusStat> {
    await RemoteGateway.initialize(context);
    if (RemoteGateway.isEnabled()) {
      return await RemoteGateway.call<EventStatusStat>('StatsService', 'getEventStatusOverview', []);
    }
    await DBHelper.getInstance().init(context);
    const stat: EventStatusStat = new EventStatusStat();
    const events: Array<Event> = await new EventDao().findAll();
    stat.total = events.length;
    for (const event of events) {
      if (event.status === Event.STATUS_REGISTERING) {
        stat.registering++;
      } else if (event.status === Event.STATUS_CLOSED) {
        stat.closed++;
      } else if (event.status === Event.STATUS_ONGOING) {
        stat.ongoing++;
      } else if (event.status === Event.STATUS_FINISHED) {
        stat.finished++;
      }
    }
    Logger.info(STATS_TAG, `Event overview: total=${stat.total}`);
    return stat;
  }

  public static async getEventDetailStat(context: common.Context,
    eventId: number, className: string = ''): Promise<EventDetailStat> {
    await RemoteGateway.initialize(context);
    if (RemoteGateway.isEnabled()) {
      return await RemoteGateway.call<EventDetailStat>('StatsService', 'getEventDetailStat', [eventId, className]);
    }
    await DBHelper.getInstance().init(context);
    const stat: EventDetailStat = new EventDetailStat();
    const itemDao: EventItemDao = new EventItemDao();
    const registrationDao: RegistrationDao = new RegistrationDao();
    const teamDao: TeamDao = new TeamDao();
    const userDao: UserDao = new UserDao();
    const normalizedClass: string = className.trim();
    const teamIds: Set<number> = new Set();
    const items: Array<EventItem> = await itemDao.findByEventId(eventId);
    for (const item of items) {
      const registrations: Array<Registration> = await registrationDao.findByEventItem(item.id);
      for (const registration of registrations) {
        if (normalizedClass !== '') {
          const user: User | null = await userDao.findById(registration.userId);
          if (user === null || !user.className.includes(normalizedClass)) {
            continue;
          }
        }
        stat.registrationCount++;
        if (registration.status === Registration.STATUS_PENDING) {
          stat.pendingCount++;
        } else if (registration.status === Registration.STATUS_APPROVED) {
          stat.approvedCount++;
        } else if (registration.status === Registration.STATUS_REJECTED) {
          stat.rejectedCount++;
        }
        if (registration.teamId !== null) {
          teamIds.add(registration.teamId);
        }
      }
      if (item.type === EventItem.TYPE_TEAM) {
        if (normalizedClass === '') {
          stat.teamCount += await teamDao.countByEventItemId(item.id);
        }
      }
    }
    if (normalizedClass !== '') {
      stat.teamCount = teamIds.size;
    }
    const schedules: Array<Schedule> = await new ScheduleDao().findByEventId(eventId);
    stat.totalMatchCount = schedules.length;
    for (const schedule of schedules) {
      if (schedule.status === Schedule.STATUS_FINISHED) {
        stat.finishedMatchCount++;
      }
    }
    Logger.info(STATS_TAG, `Event detail stat, eventId=${eventId}, registrations=${stat.registrationCount}`);
    return stat;
  }

  public static async getItemDistribution(context: common.Context,
    eventId: number, className: string = ''): Promise<Array<ItemDistributionItem>> {
    await RemoteGateway.initialize(context);
    if (RemoteGateway.isEnabled()) {
      return await RemoteGateway.call<Array<ItemDistributionItem>>('StatsService', 'getItemDistribution', [eventId, className]);
    }
    await DBHelper.getInstance().init(context);
    const result: Array<ItemDistributionItem> = [];
    const items: Array<EventItem> = await new EventItemDao().findByEventId(eventId);
    const registrationDao: RegistrationDao = new RegistrationDao();
    const userDao: UserDao = new UserDao();
    const normalizedClass: string = className.trim();
    for (const item of items) {
      const entry: ItemDistributionItem = new ItemDistributionItem();
      entry.itemName = item.name;
      const registrations: Array<Registration> = await registrationDao.findByEventItem(item.id);
      for (const registration of registrations) {
        if (normalizedClass !== '') {
          const user: User | null = await userDao.findById(registration.userId);
          if (user === null || !user.className.includes(normalizedClass)) {
            continue;
          }
        }
        entry.count++;
      }
      result.push(entry);
    }
    result.sort((a: ItemDistributionItem, b: ItemDistributionItem): number => b.count - a.count);
    return result;
  }

  /**
   * 按班级聚合报名人数（可配合班级筛选；筛选时仅返回匹配班级）。
   */
  public static async getClassDistribution(context: common.Context,
    eventId: number, className: string = ''): Promise<Array<ClassDistributionItem>> {
    await RemoteGateway.initialize(context);
    if (RemoteGateway.isEnabled()) {
      return await RemoteGateway.call<Array<ClassDistributionItem>>('StatsService', 'getClassDistribution', [eventId, className]);
    }
    await DBHelper.getInstance().init(context);
    const normalizedClass: string = className.trim();
    const counts: Map<string, number> = new Map();
    const userDao: UserDao = new UserDao();
    const items: Array<EventItem> = await new EventItemDao().findByEventId(eventId);
    const registrationDao: RegistrationDao = new RegistrationDao();
    for (const item of items) {
      const registrations: Array<Registration> = await registrationDao.findByEventItem(item.id);
      for (const registration of registrations) {
        const user: User | null = await userDao.findById(registration.userId);
        if (user === null) {
          continue;
        }
        const key: string = user.className === '' ? '未填写' : user.className;
        if (normalizedClass !== '' && !key.includes(normalizedClass)) {
          continue;
        }
        const current: number = counts.get(key) ?? 0;
        counts.set(key, current + 1);
      }
    }
    const result: Array<ClassDistributionItem> = [];
    counts.forEach((count: number, key: string): void => {
      const entry: ClassDistributionItem = new ClassDistributionItem();
      entry.className = key;
      entry.count = count;
      result.push(entry);
    });
    result.sort((a: ClassDistributionItem, b: ClassDistributionItem): number => b.count - a.count);
    return result;
  }
}
