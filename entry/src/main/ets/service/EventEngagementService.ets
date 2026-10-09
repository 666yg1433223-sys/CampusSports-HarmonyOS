import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { Event } from '../model/Event';
import { User } from '../model/User';
import { AuthService } from './AuthService';
import { EventService } from './EventService';
import { FollowedEventService } from './FollowedEventService';
import { RemoteGateway } from '../data/RemoteGateway';

const ENGAGEMENT_PREFERENCES: string = 'campus_sports_event_engagement';
const VIEW_DEDUPLICATION_MS: number = 30000;
const DEMO_BASELINES_KEY: string = 'event_demo_baselines_v1';

export class EventEngagementStats {
  public eventId: number = 0;
  public viewCount: number = 0;
  public followerCount: number = 0;
  public hasDemoBaseline: boolean = false;
}

export class EventEngagementDemoResult {
  public success: boolean = false;
  public message: string = '';
  public created: number = 0;
  public skipped: number = 0;
}

class EventDemoBaseline {
  public identity: string = '';
  public eventId: number = 0;
  public views: number = 0;
  public followers: number = 0;
}

class EventViewerRecord {
  public accountKey: string = '';
  public count: number = 0;
  public lastViewedAt: number = 0;
}

/** 本机访问与关注统计；显式生成的演示底数单独保存，不伪造访问、账号或关注关系。 */
export class EventEngagementService {
  private static writeQueue: Promise<void> = Promise.resolve();

  public static async getStats(context: common.Context, eventId: number): Promise<EventEngagementStats> {
    const records: Array<EventEngagementStats> = await EventEngagementService.getStatsForEvents(context, [eventId]);
    return records[0] ?? EventEngagementService.emptyStats(eventId);
  }

  public static async getStatsForEvents(context: common.Context,
    eventIds: Array<number>): Promise<Array<EventEngagementStats>> {
    await RemoteGateway.initialize(context);
    if (RemoteGateway.isEnabled()) {
      return await RemoteGateway.call<Array<EventEngagementStats>>('EventEngagementService',
        'getStatsForEvents', [eventIds]);
    }
    const user: User | null = await EventEngagementService.currentUser(context);
    if (user === null) {
      return [];
    }
    await EventEngagementService.writeQueue;
    const visible: Array<Event> = await EventService.getEventList(context);
    const ids: Array<number> = eventIds.filter((id: number, index: number): boolean =>
      EventEngagementService.validId(id) && eventIds.indexOf(id) === index &&
        visible.some((event: Event): boolean => event.id === id));
    const settings: preferences.Preferences = await preferences.getPreferences(context, ENGAGEMENT_PREFERENCES);
    const followers: Map<number, number> = await FollowedEventService.getFollowerCounts(context, ids);
    const hasDemoEvents: boolean = visible.some((event: Event): boolean =>
      ids.includes(event.id) && event.name.startsWith('[演示]'));
    const baselines: EventDemoBaseline[] = hasDemoEvents ?
      await EventEngagementService.readDemoBaselines(settings) : [];
    const stats: Array<EventEngagementStats> = [];
    for (const id of ids) {
      const viewers: Array<EventViewerRecord> = await EventEngagementService.readViewers(settings, id);
      const item: EventEngagementStats = EventEngagementService.emptyStats(id);
      item.viewCount = viewers.reduce((count: number, viewer: EventViewerRecord): number => count + viewer.count, 0);
      item.followerCount = followers.get(id) ?? 0;
      const event: Event | undefined = visible.find((value: Event): boolean => value.id === id);
      const baseline: EventDemoBaseline | undefined = event === undefined || !event.name.startsWith('[演示]') ?
        undefined : baselines.find((value: EventDemoBaseline): boolean =>
          value.identity === EventEngagementService.eventIdentity(event));
      if (baseline !== undefined) {
        item.viewCount += baseline.views;
        item.followerCount += baseline.followers;
        item.hasDemoBaseline = true;
      }
      stats.push(item);
    }
    return await EventEngagementService.isSameUser(context, user) ? stats : [];
  }

  /** 仅当前管理员显式调用；只补充带 [演示] 前缀的赛事，重复调用不会重新随机或写入。 */
  public static async seedDemoStats(context: common.Context, operatorId: number): Promise<EventEngagementDemoResult> {
    await RemoteGateway.initialize(context);
    if (RemoteGateway.isEnabled()) {
      const result: EventEngagementDemoResult = await RemoteGateway.call<EventEngagementDemoResult>(
        'EventEngagementService', 'seedDemoStats', [operatorId]);
      if (result.created > 0) {
        AppStorage.setOrCreate<number>('eventEngagementVersion',
          (AppStorage.get<number>('eventEngagementVersion') ?? 0) + 1);
      }
      return result;
    }
    try {
      const user: User | null = await EventEngagementService.currentUser(context);
      if (user === null || user.id !== operatorId || user.role !== User.ROLE_ADMIN) {
        throw new Error('仅当前已登录且启用的管理员可补充演示统计');
      }
      const operation: Promise<EventEngagementDemoResult> = EventEngagementService.writeQueue.then(
        async (): Promise<EventEngagementDemoResult> =>
          await EventEngagementService.writeDemoStats(context, user));
      EventEngagementService.writeQueue = operation.then((): void => {}, (): void => {});
      return await operation;
    } catch (err) {
      const failed: EventEngagementDemoResult = new EventEngagementDemoResult();
      failed.message = `演示统计未保存：${String(err)}`;
      return failed;
    }
  }

  private static async writeDemoStats(context: common.Context, operator: User): Promise<EventEngagementDemoResult> {
    await EventEngagementService.requireSameAdmin(context, operator);
    const events: Event[] = await EventService.getEventList(context);
    const settings: preferences.Preferences = await preferences.getPreferences(context, ENGAGEMENT_PREFERENCES);
    const baselines: EventDemoBaseline[] = await EventEngagementService.readDemoBaselines(settings);
    const previous: string = JSON.stringify(baselines);
    const result: EventEngagementDemoResult = new EventEngagementDemoResult();
    const seen: Set<string> = new Set();
    for (const event of events) {
      if (!EventEngagementService.validId(event.id) || !event.name.startsWith('[演示]')) {
        continue;
      }
      const identity: string = EventEngagementService.eventIdentity(event);
      if (seen.has(identity)) {
        continue;
      }
      seen.add(identity);
      if (baselines.some((value: EventDemoBaseline): boolean => value.identity === identity)) {
        result.skipped++;
      } else {
        baselines.push(EventEngagementService.makeDemoBaseline(event, identity));
        result.created++;
      }
    }
    await EventEngagementService.requireSameAdmin(context, operator);
    if (result.created > 0) {
      try {
        await settings.put(DEMO_BASELINES_KEY, JSON.stringify(baselines));
        await EventEngagementService.requireSameAdmin(context, operator);
        await settings.flush();
      } catch (err) {
        // 回滚 Preferences 内存缓存，失败时不会在页面上出现尚未保存的虚增数字。
        await settings.put(DEMO_BASELINES_KEY, previous);
        await settings.flush();
        throw new Error('演示统计保存失败，请重试');
      }
      AppStorage.setOrCreate<number>('eventEngagementVersion',
        (AppStorage.get<number>('eventEngagementVersion') ?? 0) + 1);
    }
    result.success = true;
    result.message = result.created === 0 && result.skipped === 0 ? '暂无带 [演示] 标记的赛事可补充' :
      `已为 ${result.created} 场演示赛事补充浏览与关注底数，保留 ${result.skipped} 场已有演示统计。` +
        '真实访问和关注继续独立计数。';
    return result;
  }

  private static makeDemoBaseline(event: Event, identity: string): EventDemoBaseline {
    let hash: number = 2166136261;
    for (let index: number = 0; index < identity.length; index++) {
      hash = (hash * 31 + identity.charCodeAt(index)) >>> 0;
    }
    const stateBoost: number = event.status === Event.STATUS_ONGOING ? 1400 :
      event.status === Event.STATUS_FINISHED ? 1000 : event.status === Event.STATUS_CLOSED ? 700 :
        event.status === Event.STATUS_REGISTERING ? 400 : 0;
    const baseline: EventDemoBaseline = new EventDemoBaseline();
    baseline.identity = identity;
    baseline.eventId = event.id;
    baseline.views = 200 + hash % 5201 + stateBoost + (event.isInterSchool ? 1400 : 0);
    baseline.followers = Math.min(650, Math.floor(baseline.views * 0.22),
      10 + (hash >>> 8) % 350 + Math.floor(stateBoost / 10) + (event.isInterSchool ? 120 : 0));
    return baseline;
  }

  private static eventIdentity(event: Event): string {
    // 使用完整字段而非仅数值 id，避免重置数据后复用主键的其他赛事继承演示热度。
    return JSON.stringify([String(event.id), event.name, event.hostSchool ?? '', String(event.createdBy ?? 0)]);
  }

  private static async readDemoBaselines(settings: preferences.Preferences): Promise<EventDemoBaseline[]> {
    const value: preferences.ValueType = await settings.get(DEMO_BASELINES_KEY, '[]');
    if (typeof value !== 'string') {
      throw new Error('演示统计格式异常');
    }
    const parsed: EventDemoBaseline[] = JSON.parse(value) as EventDemoBaseline[];
    if (!Array.isArray(parsed)) {
      throw new Error('演示统计格式异常');
    }
    const seen: Set<string> = new Set();
    for (const baseline of parsed) {
      if (baseline === null || typeof baseline !== 'object' || typeof baseline.identity !== 'string' ||
        baseline.identity === '' || seen.has(baseline.identity) || !EventEngagementService.validId(baseline.eventId) ||
        !Number.isSafeInteger(baseline.views) || baseline.views < 200 || baseline.views > 9000 ||
        !Number.isSafeInteger(baseline.followers) || baseline.followers < 10 || baseline.followers > 650) {
        throw new Error('演示统计格式异常');
      }
      seen.add(baseline.identity);
    }
    return parsed;
  }

  private static async requireSameAdmin(context: common.Context, expected: User): Promise<void> {
    const current: User | null = await EventEngagementService.currentUser(context);
    if (current === null || current.id !== expected.id || current.account !== expected.account ||
      current.role !== User.ROLE_ADMIN) {
      throw new Error('管理员登录状态已变化，请重新操作');
    }
  }

  public static async recordView(context: common.Context, eventId: number): Promise<EventEngagementStats> {
    await RemoteGateway.initialize(context);
    if (RemoteGateway.isEnabled()) {
      const result: EventEngagementStats = await RemoteGateway.call<EventEngagementStats>(
        'EventEngagementService', 'recordView', [eventId]);
      AppStorage.setOrCreate<number>('eventEngagementVersion',
        (AppStorage.get<number>('eventEngagementVersion') ?? 0) + 1);
      return result;
    }
    const user: User | null = await EventEngagementService.currentUser(context);
    if (user === null || !EventEngagementService.validId(eventId)) {
      throw new Error('登录状态或赛事编号无效');
    }
    // 捕获发起访问的账号，并串行完成读改写；失败不会阻塞后续访问。
    const operation: Promise<void> = EventEngagementService.writeQueue.then(async (): Promise<void> => {
      await EventEngagementService.writeView(context, user, eventId);
    });
    EventEngagementService.writeQueue = operation.catch((): void => {});
    await operation;
    return await EventEngagementService.isSameUser(context, user) ?
      await EventEngagementService.getStats(context, eventId) : EventEngagementService.emptyStats(eventId);
  }

  private static async writeView(context: common.Context, user: User, eventId: number): Promise<void> {
    if (!await EventEngagementService.isSameUser(context, user)) {
      throw new Error('登录账号已变化');
    }
    const visible: Array<Event> = await EventService.getEventList(context);
    if (!visible.some((event: Event): boolean => event.id === eventId)) {
      throw new Error('赛事不存在或暂不可查看');
    }
    const settings: preferences.Preferences = await preferences.getPreferences(context, ENGAGEMENT_PREFERENCES);
    const viewers: Array<EventViewerRecord> = await EventEngagementService.readViewers(settings, eventId);
    const previous: string = JSON.stringify(viewers);
    const accountKey: string = `${user.id}_${encodeURIComponent(user.account)}`;
    const now: number = Date.now();
    let viewer: EventViewerRecord | undefined = viewers.find((item: EventViewerRecord): boolean =>
      item.accountKey === accountKey);
    if (viewer !== undefined && now >= viewer.lastViewedAt && now - viewer.lastViewedAt < VIEW_DEDUPLICATION_MS) {
      return;
    }
    if (viewer === undefined) {
      viewer = new EventViewerRecord();
      viewer.accountKey = accountKey;
      viewers.push(viewer);
    }
    viewer.count++;
    viewer.lastViewedAt = now;
    if (!await EventEngagementService.isSameUser(context, user)) {
      throw new Error('登录账号已变化');
    }
    const key: string = EventEngagementService.eventKey(eventId);
    try {
      await settings.put(key, JSON.stringify(viewers));
      if (!await EventEngagementService.isSameUser(context, user)) {
        throw new Error('登录账号已变化');
      }
      await settings.flush();
    } catch (err) {
      // Preferences 的缓存先于落盘更新；恢复旧值，避免失败时显示虚增浏览量。
      await settings.put(key, previous);
      await settings.flush();
      throw new Error('浏览记录保存失败');
    }
    AppStorage.setOrCreate<number>('eventEngagementVersion',
      (AppStorage.get<number>('eventEngagementVersion') ?? 0) + 1);
  }

  private static async readViewers(settings: preferences.Preferences,
    eventId: number): Promise<Array<EventViewerRecord>> {
    const value: preferences.ValueType = await settings.get(EventEngagementService.eventKey(eventId), '[]');
    if (typeof value !== 'string') {
      throw new Error('浏览记录格式异常');
    }
    const parsed: Array<EventViewerRecord> = JSON.parse(value) as Array<EventViewerRecord>;
    if (!Array.isArray(parsed)) {
      throw new Error('浏览记录格式异常');
    }
    const keys: Set<string> = new Set();
    parsed.forEach((item: EventViewerRecord): void => {
      if (item === null || typeof item !== 'object' || typeof item.accountKey !== 'string' ||
        item.accountKey === '' || keys.has(item.accountKey) || !Number.isSafeInteger(item.count) ||
        item.count < 0 || !Number.isFinite(item.lastViewedAt) || item.lastViewedAt < 0) {
        throw new Error('浏览记录格式异常');
      }
      keys.add(item.accountKey);
    });
    return parsed;
  }

  private static eventKey(eventId: number): string {
    return `event_views_${eventId}`;
  }

  private static validId(eventId: number): boolean {
    return Number.isInteger(eventId) && eventId > 0;
  }

  private static emptyStats(eventId: number): EventEngagementStats {
    const stats: EventEngagementStats = new EventEngagementStats();
    stats.eventId = eventId;
    return stats;
  }

  private static async currentUser(context: common.Context): Promise<User | null> {
    const user: User | null = await AuthService.getCurrentUser(context);
    return user !== null && user.id > 0 && user.enabled ? user : null;
  }

  private static async isSameUser(context: common.Context, expected: User): Promise<boolean> {
    const current: User | null = await EventEngagementService.currentUser(context);
    return current !== null && current.id === expected.id && current.account === expected.account;
  }
}
