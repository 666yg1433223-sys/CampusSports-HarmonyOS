import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { Event } from '../model/Event';
import { User } from '../model/User';
import { UserDao } from '../data/UserDao';
import { Logger } from '../common/utils/Logger';
import { AuthService } from './AuthService';
import { EventService } from './EventService';
import { LiveViewService } from './LiveViewService';
import { RemoteGateway } from '../data/RemoteGateway';

const FOLLOW_PREFERENCES: string = 'campus_sports_followed_events';

export class EventFollowResult {
  public success: boolean = false;
  public message: string = '';
}

/** 持久保存当前账号关注的赛事。 */
export class FollowedEventService {
  private static writeQueue: Promise<void> = Promise.resolve();

  public static async getFollowedEvents(context: common.Context): Promise<Array<Event>> {
    await RemoteGateway.initialize(context);
    if (RemoteGateway.isEnabled()) {
      return await RemoteGateway.call<Array<Event>>('FollowedEventService', 'getFollowedEvents', []);
    }
    const user: User | null = await FollowedEventService.currentUser(context);
    if (user === null) {
      return [];
    }
    await FollowedEventService.writeQueue;
    const settings: preferences.Preferences = await preferences.getPreferences(context, FOLLOW_PREFERENCES);
    const ids: Array<number> = await FollowedEventService.readIds(settings, user);
    // 浏览权限由赛事服务决定；报名的学校/学院限制不是阅读和关注限制。
    const events: Array<Event> = await EventService.getEventList(context);
    if (!await FollowedEventService.isSameUser(context, user)) {
      return [];
    }
    const result: Array<Event> = [];
    ids.forEach((id: number): void => {
      const event: Event | undefined = events.find((item: Event): boolean => item.id === id);
      if (event !== undefined) {
        result.push(event);
      }
    });
    return result;
  }

  public static async isFollowing(context: common.Context, eventId: number): Promise<boolean> {
    await RemoteGateway.initialize(context);
    if (RemoteGateway.isEnabled()) {
      return await RemoteGateway.call<boolean>('FollowedEventService', 'isFollowing', [eventId]);
    }
    const events: Array<Event> = await FollowedEventService.getFollowedEvents(context);
    return events.some((event: Event): boolean => event.id === eventId);
  }

  /** 第一版本地统计：只计当前数据库内有效账号，每个账号对每场赛事最多计一次。 */
  public static async getFollowerCounts(context: common.Context,
    eventIds: Array<number>): Promise<Map<number, number>> {
    await RemoteGateway.initialize(context);
    if (RemoteGateway.isEnabled()) {
      const pairs: number[][] = await RemoteGateway.call<number[][]>('FollowedEventService',
        'getFollowerCounts', [eventIds]);
      const remoteCounts: Map<number, number> = new Map<number, number>();
      pairs.forEach((pair: number[]): void => { remoteCounts.set(pair[0], pair[1]); });
      return remoteCounts;
    }
    const counts: Map<number, number> = new Map<number, number>();
    eventIds.forEach((id: number): void => {
      if (Number.isSafeInteger(id) && id > 0) {
        counts.set(id, 0);
      }
    });
    const user: User | null = await FollowedEventService.currentUser(context);
    if (user === null || counts.size === 0) {
      return counts;
    }
    await FollowedEventService.writeQueue;
    const settings: preferences.Preferences = await preferences.getPreferences(context, FOLLOW_PREFERENCES);
    const users: Array<User> = await new UserDao().findAll();
    const countedAccounts: Set<string> = new Set<string>();
    for (const follower of users) {
      if (!follower.enabled || follower.id <= 0 || follower.account.trim() === '' ||
        countedAccounts.has(follower.account)) {
        continue;
      }
      countedAccounts.add(follower.account);
      try {
        const ids: Array<number> = await FollowedEventService.readIds(settings, follower);
        ids.forEach((id: number): void => {
          if (counts.has(id)) {
            counts.set(id, (counts.get(id) ?? 0) + 1);
          }
        });
      } catch (_) {
        Logger.warn('FollowedEventService', 'Skipped invalid local follow record when counting');
      }
    }
    if (!await FollowedEventService.isSameUser(context, user)) {
      counts.forEach((_value: number, id: number): void => { counts.set(id, 0); });
    }
    return counts;
  }

  public static async setFollowing(context: common.Context, eventId: number,
    following: boolean): Promise<EventFollowResult> {
    await RemoteGateway.initialize(context);
    if (RemoteGateway.isEnabled()) {
      try {
        const result: EventFollowResult = await RemoteGateway.call<EventFollowResult>(
          'FollowedEventService', 'setFollowing', [eventId, following]);
        if (result.success) {
          AppStorage.setOrCreate<number>('eventFollowVersion',
            (AppStorage.get<number>('eventFollowVersion') ?? 0) + 1);
          AppStorage.setOrCreate<number>('eventEngagementVersion',
            (AppStorage.get<number>('eventEngagementVersion') ?? 0) + 1);
          try {
            const events: Event[] = await FollowedEventService.getFollowedEvents(context);
            const message: string = await LiveViewService.synchronize(context, events, following ? eventId : 0);
            if (following && message !== '') {
              result.message = `已关注；${message}`;
            }
          } catch (_) {
            result.message = following ? '已关注；实况窗暂时未就绪' : '已取消关注；实况窗稍后更新';
          }
        }
        return result;
      } catch (err) {
        return FollowedEventService.result(false, err instanceof Error ? err.message : '网络不可用，关注未保存');
      }
    }
    try {
      const user: User | null = await FollowedEventService.currentUser(context);
      if (user === null) {
        return FollowedEventService.result(false, '请先登录有效账号');
      }
      if (!Number.isInteger(eventId) || eventId <= 0) {
        return FollowedEventService.result(false, '赛事不存在');
      }
      // 调用时捕获账号，再排队读取/写入，避免多个关注操作互相覆盖或写入新登录账号。
      const operation: Promise<EventFollowResult> = FollowedEventService.writeQueue.then(
        async (): Promise<EventFollowResult> => {
          return await FollowedEventService.writeFollowing(context, user, eventId, following);
        }).catch((): EventFollowResult => FollowedEventService.result(false, '关注保存失败，请重试'));
      FollowedEventService.writeQueue = operation.then((): void => {});
      const result: EventFollowResult = await operation;
      // 实况窗失败不回滚关注；等待写队列结束以后读取关注列表，避免队列循环等待。
      if (result.success && await FollowedEventService.isSameUser(context, user)) {
        try {
          const events: Array<Event> = await FollowedEventService.getFollowedEvents(context);
          const message: string = await LiveViewService.synchronize(context, events, following ? eventId : 0);
          if (following && message !== '') {
            result.message = message.startsWith('关注已保存') ? message : `已关注；${message}`;
          }
        } catch (_) {
          result.message = following ? '已关注；实况窗暂时未就绪' : '已取消关注；实况窗稍后重试结束';
        }
      }
      return result;
    } catch (err) {
      return FollowedEventService.result(false, '关注保存失败，请重试');
    }
  }

  private static async writeFollowing(context: common.Context, user: User, eventId: number,
    following: boolean): Promise<EventFollowResult> {
    if (!await FollowedEventService.isSameUser(context, user)) {
      return FollowedEventService.result(false, '登录账号已变化，请重试');
    }
    if (following) {
      const events: Array<Event> = await EventService.getEventList(context);
      if (!events.some((event: Event): boolean => event.id === eventId)) {
        return FollowedEventService.result(false, '赛事不存在或暂不可查看');
      }
    }
    const settings: preferences.Preferences = await preferences.getPreferences(context, FOLLOW_PREFERENCES);
    const ids: Array<number> = await FollowedEventService.readIds(settings, user);
    if (!await FollowedEventService.isSameUser(context, user)) {
      return FollowedEventService.result(false, '登录账号已变化，请重试');
    }
    if (ids.includes(eventId) === following) {
      return FollowedEventService.result(true, following ? '已关注该比赛' : '已取消关注');
    }
    const next: Array<number> = following ? [eventId, ...ids] :
      ids.filter((id: number): boolean => id !== eventId);
    try {
      await settings.put(FollowedEventService.userKey(user), JSON.stringify(next));
      await settings.flush();
    } catch (err) {
      // Preferences 会先修改内存缓存；写盘失败时恢复缓存，避免界面误报已保存。
      await settings.put(FollowedEventService.userKey(user), JSON.stringify(ids));
      await settings.flush();
      return FollowedEventService.result(false, '关注保存失败，请重试');
    }
    const version: number = AppStorage.get<number>('eventFollowVersion') ?? 0;
    AppStorage.setOrCreate<number>('eventFollowVersion', version + 1);
    return FollowedEventService.result(true, following ? '已加入我关注的比赛' : '已取消关注');
  }

  private static async readIds(settings: preferences.Preferences, user: User): Promise<Array<number>> {
    const value: preferences.ValueType = await settings.get(FollowedEventService.userKey(user), '[]');
    if (typeof value !== 'string') {
      throw new Error('关注记录格式异常');
    }
    const parsed: Array<number> = JSON.parse(value) as Array<number>;
    if (!Array.isArray(parsed)) {
      throw new Error('关注记录格式异常');
    }
    const ids: Array<number> = [];
    parsed.forEach((id: number): void => {
      if (typeof id === 'number' && Number.isInteger(id) && id > 0 && !ids.includes(id)) {
        ids.push(id);
      }
    });
    return ids;
  }

  private static userKey(user: User): string {
    // 账号名同时参与键，数据库重置后复用数字 ID 也不会显示另一账号的关注。
    return `followed_events_${user.id}_${encodeURIComponent(user.account)}`;
  }

  private static async currentUser(context: common.Context): Promise<User | null> {
    const user: User | null = await AuthService.getCurrentUser(context);
    return user !== null && user.id > 0 && user.enabled ? user : null;
  }

  private static async isSameUser(context: common.Context, expected: User): Promise<boolean> {
    const current: User | null = await FollowedEventService.currentUser(context);
    return current !== null && current.id === expected.id && current.account === expected.account;
  }

  private static result(success: boolean, message: string): EventFollowResult {
    const result: EventFollowResult = new EventFollowResult();
    result.success = success;
    result.message = message;
    return result;
  }
}
