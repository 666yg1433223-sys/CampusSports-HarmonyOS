import { common } from '@kit.AbilityKit';
import wantAgent from '@ohos.app.ability.wantAgent';
import { preferences } from '@kit.ArkData';
import { BusinessError } from '@kit.BasicServicesKit';
import { liveViewManager } from '@kit.LiveViewKit';
import { ColorConstants } from '../common/theme/ColorConstants';
import { DateTimeUtil } from '../common/utils/DateTimeUtil';
import { LiveMatchPolicy, LiveMatchRecord } from '../common/utils/LiveMatchPolicy';
import { FollowedLiveMatchPolicy } from '../common/utils/FollowedLiveMatchPolicy';
import { Logger } from '../common/utils/Logger';
import { Event } from '../model/Event';
import { EventItem } from '../model/EventItem';
import { Schedule } from '../model/Schedule';
import { Team } from '../model/Team';
import { User } from '../model/User';
import { AuthService } from './AuthService';
import { EventService } from './EventService';
import { ResultService } from './ResultService';
import { ScheduleService } from './ScheduleService';

const LIVE_TAG: string = 'LiveViewService';
const LIVE_STORE: string = 'campus_sports_live_match';
const LIVE_RECORD_KEY: string = 'followed_match';
const LIVE_STORAGE_KEY: string = 'liveFollowScheduleId';
const LIVE_PENDING_KEY: string = 'liveFollowStopPending';
const LIVE_MESSAGE_KEY: string = 'liveViewStatusMessage';

class LiveOperationError extends Error {
  public code: number;

  constructor(error: BusinessError) {
    super(error.message);
    this.code = error.code;
  }
}

class LiveMatch {
  public schedule: Schedule = new Schedule();
  public event: Event = new Event();
  public item: EventItem = new EventItem();
  public teamA: Team = new Team();
  public teamB: Team = new Team();
  public scoreA: string = '—';
  public scoreB: string = '—';
}

/** 原生 SCORE 多实况窗；每个关注赛事独立创建，排序和展开由系统负责。 */
export class LiveViewService {
  private static queue: Promise<void> = Promise.resolve();
  private static sessionVersion: number = 0;
  private static automaticPaused: boolean = false;
  private static followedEventsProvider: ((context: common.Context) => Promise<Array<Event>>) | undefined = undefined;
  private static retryAfter: Map<number, number> = new Map<number, number>();

  public static activateSession(userId: number): void {
    LiveViewService.sessionVersion++;
    LiveViewService.automaticPaused = userId <= 0;
    LiveViewService.retryAfter.clear();
  }

  public static setFollowedEventsProvider(provider: (context: common.Context) => Promise<Array<Event>>): void {
    LiveViewService.followedEventsProvider = provider;
  }

  /** 保留管理员测试入口；学生通过关注赛事触发，不再提供单独开启按钮。 */
  public static follow(context: common.UIAbilityContext, scheduleId: number): Promise<string> {
    const version: number = LiveViewService.sessionVersion;
    return LiveViewService.serialize(async (): Promise<string> => {
      const user: User | null = await AuthService.getCurrentUser(context);
      if (user === null || !user.enabled || version !== LiveViewService.sessionVersion) {
        return '请先登录后关注比赛';
      }
      const match: LiveMatch | null = await LiveViewService.loadMatch(context, scheduleId);
      if (match === null || !LiveViewService.isEventReady(match.event) ||
        !LiveMatchPolicy.canFollow(match.schedule.matchTime, match.schedule.status, Date.now())) {
        return '实况窗支持已排程或进行中的赛事，开赛前 30 分钟起展示对阵已确定的未完赛比赛';
      }
      const records: Array<LiveMatchRecord> = await LiveViewService.readRecords(context);
      const existing: LiveMatchRecord | undefined = records.find((record: LiveMatchRecord): boolean =>
        record.ownerId === user.id && record.scheduleId === scheduleId && !record.stopRequested && !record.dismissed);
      if (existing !== undefined) {
        await LiveViewService.refreshRecords(context, records, version);
        const refreshed: LiveMatchRecord | undefined = (await LiveViewService.readRecords(context))
          .find((record: LiveMatchRecord): boolean => record.id === existing.id);
        if (refreshed !== undefined) {
          return refreshed.started && !refreshed.stopRequested && !refreshed.dismissed ?
            '该场比赛的实况窗已开启' : '该场比赛的实况窗暂未就绪';
        }
      }
      LiveViewService.automaticPaused = false;
      return await LiveViewService.startMatch(context, user, match, false, version);
    });
  }

  /** 立即隔离旧会话，结束全部实例。退出登录仍可先调用，再清除登录态并等待此 Promise。 */
  public static stop(context: common.Context): Promise<string> {
    LiveViewService.sessionVersion++;
    LiveViewService.automaticPaused = true;
    LiveViewService.publishEmpty();
    return LiveViewService.serialize(async (): Promise<string> => {
      const records: Array<LiveMatchRecord> = await LiveViewService.readRecords(context);
      if (records.length === 0) {
        AppStorage.setOrCreate<boolean>(LIVE_PENDING_KEY, false);
        return '当前没有开启的实况窗';
      }
      let error: string = '';
      for (const record of records) {
        try {
          const message: string = await LiveViewService.stopRecord(context, record);
          if (message !== '') {
            error = message;
          }
        } catch (err) {
          error = LiveViewService.errorMessage(err as BusinessError);
        }
      }
      return error === '' ? '已关闭全部比赛实况窗' : error;
    });
  }

  /** 前台及本机数据变化时同步；不存在后台轮询、云端比分推送。 */
  public static async refresh(context: common.Context): Promise<void> {
    const version: number = LiveViewService.sessionVersion;
    if (LiveViewService.followedEventsProvider !== undefined && !LiveViewService.automaticPaused) {
      try {
        const events: Array<Event> = await LiveViewService.followedEventsProvider(context);
        if (version === LiveViewService.sessionVersion) {
          await LiveViewService.synchronize(context, events);
        }
      } catch (err) {
        Logger.warn(LIVE_TAG, `Read followed events failed: ${JSON.stringify(err)}`);
      }
      return;
    }
    await LiveViewService.serialize(async (): Promise<string> => {
      if (version !== LiveViewService.sessionVersion) {
        return '';
      }
      return await LiveViewService.refreshRecords(context, await LiveViewService.readRecords(context), version);
    });
  }

  /** 写入关注队列结束后调用，避免关注服务等待自己。focusEventId 仅用于本次关注的真实结果提示。 */
  public static synchronize(context: common.Context, events: Array<Event>, focusEventId: number = 0): Promise<string> {
    const version: number = LiveViewService.sessionVersion;
    return LiveViewService.serialize(async (): Promise<string> => {
      if (version !== LiveViewService.sessionVersion || LiveViewService.automaticPaused) {
        return '';
      }
      const user: User | null = await AuthService.getCurrentUser(context);
      if (user === null || !user.enabled) {
        return await LiveViewService.stopAllRecords(context);
      }
      let records: Array<LiveMatchRecord> = await LiveViewService.readRecords(context);
      const followedIds: Array<number> = events.map((event: Event): number => event.id);
      for (const record of records) {
        if (record.automatic && !followedIds.includes(record.eventId)) {
          try {
            await LiveViewService.stopRecord(context, record);
          } catch (err) {
            Logger.warn(LIVE_TAG, `Unfollow cleanup pending: ${JSON.stringify(err)}`);
          }
        }
      }
      records = await LiveViewService.readRecords(context);
      const refreshMessage: string = await LiveViewService.refreshRecords(context, records, version);
      let focusMessage: string = '';
      let firstError: string = '';
      for (const event of events) {
        if (version !== LiveViewService.sessionVersion || LiveViewService.automaticPaused) {
          return '';
        }
        let message: string = '关注已保存，临近开赛时将显示实况窗';
        try {
          records = await LiveViewService.readRecords(context);
          const eventRecords: Array<LiveMatchRecord> = records.filter((record: LiveMatchRecord): boolean =>
            record.ownerId === user.id && record.eventId === event.id &&
            (record.ownerAccount === '' || record.ownerAccount === user.account));
          const existing: LiveMatchRecord | undefined = eventRecords.find((record: LiveMatchRecord): boolean =>
            !record.dismissed);
          if (existing !== undefined) {
            if (!existing.automatic) {
              existing.automatic = true;
              existing.ownerAccount = user.account;
              await LiveViewService.replaceRecord(context, existing);
            }
            if (existing.stopRequested) {
              message = '关注已保存；上一条实况窗尚待系统结束';
            } else {
              message = '实况窗已开启，随赛事数据更新';
            }
          } else if (LiveViewService.isEventReady(event)) {
            const schedules: Array<Schedule> = await ScheduleService.getScheduleByEvent(context, event.id);
            const dismissedIds: Array<number> = eventRecords.filter((record: LiveMatchRecord): boolean =>
              record.dismissed).map((record: LiveMatchRecord): number => record.scheduleId);
            const eligible: Array<Schedule> = FollowedLiveMatchPolicy.eligible(schedules, Date.now())
              .filter((schedule: Schedule): boolean => !dismissedIds.includes(schedule.id));
            let match: LiveMatch | null = null;
            for (const candidate of eligible) {
              match = await LiveViewService.loadMatch(context, candidate.id);
              if (match !== null && match.event.id === event.id && LiveViewService.isEventReady(match.event)) {
                break;
              }
              match = null;
            }
            if (match !== null && (LiveViewService.retryAfter.get(event.id) ?? 0) <= Date.now()) {
              message = await LiveViewService.startMatch(context, user, match, true, version);
              if (message !== '实况窗已开启，随赛事数据更新') {
                LiveViewService.retryAfter.set(event.id, Date.now() + 60000);
                firstError = firstError === '' ? message : firstError;
              }
            } else if (match !== null) {
              message = '关注已保存；实况窗暂未就绪，稍后自动重试';
            } else if (dismissedIds.length > 0) {
              message = '关注已保存；此场实况窗已结束，后续场次仍可显示，重新关注可恢复';
            } else {
              message = '关注已保存，有临近开赛且对阵确定的团体比赛时显示实况窗';
            }
          } else if (event.status === Event.STATUS_FINISHED) {
            message = '比赛已结束，关注仍保留在我的页面';
          }
        } catch (err) {
          message = LiveViewService.errorMessage(err as BusinessError);
          LiveViewService.retryAfter.set(event.id, Date.now() + 60000);
          firstError = firstError === '' ? message : firstError;
        }
        if (event.id === focusEventId) {
          focusMessage = message;
        }
      }
      if (version !== LiveViewService.sessionVersion) {
        return '';
      }
      records = await LiveViewService.readRecords(context);
      LiveViewService.publishState(records);
      return focusMessage !== '' ? focusMessage : (firstError !== '' ? firstError : refreshMessage);
    });
  }

  private static async startMatch(context: common.Context, user: User, match: LiveMatch,
    automatic: boolean, version: number): Promise<string> {
    if (!canIUse('SystemCapability.LiveView.LiveViewService')) {
      return '当前设备不支持实况窗，可使用系统日历提醒';
    }
    if (!(await liveViewManager.isLiveViewEnabled())) {
      return '实况窗未开启，请到系统设置中的应用通知设置查看';
    }
    const current: User | null = await AuthService.getCurrentUser(context);
    if (current === null || !current.enabled || current.id !== user.id || current.account !== user.account ||
      version !== LiveViewService.sessionVersion || (automatic && LiveViewService.automaticPaused)) {
      return '登录状态已变化，本次实况窗未开启';
    }
    const records: Array<LiveMatchRecord> = await LiveViewService.readRecords(context);
    const store: preferences.Preferences = await preferences.getPreferences(context, LIVE_STORE);
    const lastId: number = Number(await store.get('last_id', 0));
    const record: LiveMatchRecord = new LiveMatchRecord();
    record.id = Math.max(Date.now() % 2000000000, lastId + 1) % 2147483647 || 1;
    while (records.some((item: LiveMatchRecord): boolean => item.id === record.id)) {
      record.id = record.id % 2147483646 + 1;
    }
    record.ownerId = user.id;
    record.ownerAccount = user.account ?? '';
    record.eventId = match.event.id;
    record.scheduleId = match.schedule.id;
    record.matchTime = match.schedule.matchTime;
    record.identity = LiveViewService.identity(match.schedule);
    record.expiresAt = LiveMatchPolicy.instanceExpiresAt(Date.now());
    record.automatic = automatic;
    // 创建前持久化；进程中断后先查询该 ID，确认不存在才允许稍后重试。
    await store.put('last_id', record.id);
    records.push(record);
    await LiveViewService.writeRecords(context, records);
    const view: liveViewManager.LiveView = await LiveViewService.buildView(record, match, false);
    if (version !== LiveViewService.sessionVersion) {
      await LiveViewService.stopRecord(context, record);
      return '登录状态已变化，本次实况窗未开启';
    }
    try {
      const result: liveViewManager.LiveViewResult = await liveViewManager.startLiveView(view);
      if (result.resultCode !== 0) {
        const cleanup: string = await LiveViewService.stopRecord(context, record);
        return cleanup === '' ? '系统未完整创建实况窗，请稍后重试' : cleanup;
      }
    } catch (err) {
      await LiveViewService.stopRecord(context, record);
      throw new LiveOperationError(err as BusinessError);
    }
    if (version !== LiveViewService.sessionVersion) {
      await LiveViewService.stopRecord(context, record);
      return '登录状态已变化，已请求结束实况窗';
    }
    record.started = true;
    await LiveViewService.replaceRecord(context, record);
    LiveViewService.publishState(await LiveViewService.readRecords(context));
    return '实况窗已开启，随赛事数据更新';
  }

  private static async stopAllRecords(context: common.Context): Promise<string> {
    const records: Array<LiveMatchRecord> = await LiveViewService.readRecords(context);
    let message: string = '';
    for (const record of records) {
      try {
        const error: string = await LiveViewService.stopRecord(context, record);
        message = error === '' ? message : error;
      } catch (err) {
        message = LiveViewService.errorMessage(err as BusinessError);
      }
    }
    LiveViewService.publishEmpty();
    return message;
  }

  private static async refreshRecords(context: common.Context, records: Array<LiveMatchRecord>,
    version: number): Promise<string> {
    let message: string = '';
    for (const record of records) {
      if (version !== LiveViewService.sessionVersion) {
        return '';
      }
      try {
        const result: string = await LiveViewService.refreshRecord(context, record, version);
        message = result === '' ? message : result;
      } catch (err) {
        message = LiveViewService.errorMessage(err as BusinessError);
      }
    }
    if (version === LiveViewService.sessionVersion) {
      LiveViewService.publishState(await LiveViewService.readRecords(context));
    }
    return message;
  }

  private static async refreshRecord(context: common.Context, record: LiveMatchRecord,
    version: number): Promise<string> {
    if (record.stopRequested) {
      return await LiveViewService.stopRecord(context, record);
    }
    const user: User | null = await AuthService.getCurrentUser(context);
    if (user === null || !user.enabled || user.id !== record.ownerId ||
      (record.ownerAccount !== '' && record.ownerAccount !== user.account)) {
      return await LiveViewService.stopRecord(context, record);
    }
    const match: LiveMatch | null = await LiveViewService.loadMatch(context, record.scheduleId);
    if (version !== LiveViewService.sessionVersion) {
      return '';
    }
    if (match === null || LiveViewService.identity(match.schedule) !== record.identity ||
      match.schedule.status === Schedule.STATUS_PENDING ||
      (!LiveViewService.isEventReady(match.event) && match.schedule.status !== Schedule.STATUS_FINISHED)) {
      return await LiveViewService.stopRecord(context, record);
    }
    if (record.dismissed) {
      // 只保留同一未完赛场次的关闭意图，不能永久挡住整个赛事的后续场次。
      if (match.schedule.status === Schedule.STATUS_FINISHED) {
        await LiveViewService.clearRecord(context, record.id);
      }
      return '';
    }
    if (match.schedule.matchTime !== record.matchTime) {
      return await LiveViewService.stopRecord(context, record);
    }
    try {
      await liveViewManager.getActiveLiveView(record.id);
    } catch (err) {
      if (!LiveViewService.isAbsent(err as BusinessError)) {
        throw new LiveOperationError(err as BusinessError);
      }
      if (version !== LiveViewService.sessionVersion) {
        return '';
      }
      if (match.schedule.status === Schedule.STATUS_FINISHED) {
        await LiveViewService.clearRecord(context, record.id);
      } else if (record.automatic && record.started) {
        // 平台没有销毁原因回调：未知消失不当作用户操作，也不反复复活同一场。
        record.dismissed = true;
        await LiveViewService.replaceRecord(context, record);
      } else {
        await LiveViewService.clearRecord(context, record.id);
        if (record.automatic && !record.started) {
          // 创建尚未确认完成时的失败，不误标成用户在系统中主动删除。
          LiveViewService.retryAfter.set(record.eventId, Date.now() + 60000);
        }
      }
      return '';
    }
    if (version !== LiveViewService.sessionVersion) {
      return '';
    }
    if (Date.now() >= record.expiresAt) {
      // 只有确认实例仍在时才主动轮换，避免把已被关闭的同场当作到期后重建。
      return await LiveViewService.stopRecord(context, record);
    }
    const finished: boolean = match.schedule.status === Schedule.STATUS_FINISHED;
    const view: liveViewManager.LiveView = await LiveViewService.buildView(record, match, finished);
    if (version !== LiveViewService.sessionVersion) {
      return '';
    }
    const result: liveViewManager.LiveViewResult = finished ?
      await liveViewManager.stopLiveView(view) : await liveViewManager.updateLiveView(view);
    if (result.resultCode !== 0) {
      return '部分实况窗更新未完成';
    }
    if (finished) {
      await LiveViewService.clearRecord(context, record.id);
    } else if (version === LiveViewService.sessionVersion) {
      record.started = true;
      await LiveViewService.replaceRecord(context, record);
    }
    return version === LiveViewService.sessionVersion ?
      (finished ? '比赛已结束，已关闭对应实况窗' : '实况窗已开启，随赛事数据更新') : '';
  }

  private static serialize(action: () => Promise<string>): Promise<string> {
    const next: Promise<string> = LiveViewService.queue.then(async (): Promise<string> => {
      let message: string = '';
      try {
        message = await action();
      } catch (err) {
        message = LiveViewService.errorMessage(err as BusinessError);
      }
      if (message !== '') {
        AppStorage.setOrCreate<string>(LIVE_MESSAGE_KEY, message);
      }
      return message;
    });
    LiveViewService.queue = next.then((): void => {});
    return next;
  }

  private static errorMessage(error: BusinessError): string {
    Logger.warn(LIVE_TAG, `Live view failed: ${error.code}, ${error.message}`);
    if (error.code === 1003500005) {
      return '关注已保存；此应用尚未开通比赛实况窗能力';
    }
    if (error.code === 1003500004) {
      return '关注已保存；实况窗已被关闭，请检查系统通知设置';
    }
    if (error.message === 'LIVE_RECORD_RESET') {
      return '本机实况窗记录已重置；如系统仍有旧实况窗，请在系统中关闭后重试';
    }
    return '实况窗操作未完成，请稍后重试或检查系统设置';
  }
  private static async loadMatch(context: common.Context, scheduleId: number): Promise<LiveMatch | null> {
    if (!Number.isInteger(scheduleId) || scheduleId <= 0) {
      return null;
    }
    const schedule: Schedule | null = await ScheduleService.getScheduleById(context, scheduleId);
    if (schedule === null || schedule.eventItemId === null || schedule.teamAId === null ||
      schedule.teamBId === null || schedule.teamAId === schedule.teamBId) {
      return null;
    }
    const event: Event | null = await EventService.getEventDetail(context, schedule.eventId);
    const items: Array<EventItem> = await EventService.getItemsByEvent(context, schedule.eventId);
    const item: EventItem | null = items.find((value: EventItem): boolean => value.id === schedule.eventItemId) ?? null;
    const teams: Array<Team> = await ScheduleService.getTeamsByEventItem(context, schedule.eventItemId);
    const teamA: Team | null = teams.find((value: Team): boolean => value.id === schedule.teamAId) ?? null;
    const teamB: Team | null = teams.find((value: Team): boolean => value.id === schedule.teamBId) ?? null;
    if (event === null || item === null || item.eventId !== event.id || item.type !== EventItem.TYPE_TEAM ||
      teamA === null || teamB === null || teamA.eventItemId !== item.id || teamB.eventItemId !== item.id) {
      return null;
    }
    const match: LiveMatch = new LiveMatch();
    match.schedule = schedule;
    match.event = event;
    match.item = item;
    match.teamA = teamA;
    match.teamB = teamB;
    const result = await ResultService.getResultBySchedule(context, scheduleId);
    if (result !== null && result.scoreA !== null && result.scoreB !== null) {
      match.scoreA = String(result.scoreA);
      match.scoreB = String(result.scoreB);
    }
    return match;
  }

  private static identity(schedule: Schedule): string {
    return `${schedule.eventId}|${schedule.eventItemId}|${schedule.teamAId}|${schedule.teamBId}|${schedule.round}`;
  }

  private static isEventReady(event: Event): boolean {
    return event.status === Event.STATUS_ONGOING || event.status === Event.STATUS_CLOSED;
  }

  private static async buildView(record: LiveMatchRecord, match: LiveMatch,
    finished: boolean): Promise<liveViewManager.LiveView> {
    const now: number = Date.now();
    const start: number = DateTimeUtil.parseLocalMinuteText(record.matchTime) ?? now;
    const beforeKickoff: boolean = !finished && now < start;
    const remaining: number = beforeKickoff ? start - now : 0;
    const round: string = `第${match.schedule.round}轮`;
    const hasScores: boolean = match.scoreA !== '—' && match.scoreB !== '—';
    const score: string = `${match.scoreA}:${match.scoreB}`;
    let summary: string = `${hasScores ? score : '待更新'} · ${round}`;
    if (beforeKickoff) {
      summary = '${placeholder.timer} · 开赛倒计时';
    } else if (finished) {
      summary = `已完赛 · ${hasScores ? score : round}`;
    }
    const clickAction = await wantAgent.getWantAgent({
      wants: [{ bundleName: 'com.campus.sports', abilityName: 'EntryAbility',
        uri: `campus://notification?page=pages/Index&tabIndex=1&ownerId=${record.ownerId}` }],
      actionType: wantAgent.OperationType.START_ABILITY,
      requestCode: record.id
    });
    const layout: liveViewManager.ScoreLayout = {
      layoutType: liveViewManager.LayoutType.LAYOUT_TYPE_SCORE,
      hostName: LiveViewService.text(match.teamA.name, '队伍 A', 100),
      guestName: LiveViewService.text(match.teamB.name, '队伍 B', 100),
      // API24 创建 SCORE 时两侧图标必填；未设置队徽时使用应用内统一占位图。
      hostIcon: 'live_team_placeholder.png',
      guestIcon: 'live_team_placeholder.png',
      hostScore: match.scoreA,
      guestScore: match.scoreB,
      competitionDesc: round,
      competitionTime: beforeKickoff ? '${placeholder.timer}' : record.matchTime.substring(11, 16)
    };
    let capsule: liveViewManager.TextCapsule | liveViewManager.TimerCapsule = {
      type: liveViewManager.CapsuleType.CAPSULE_TYPE_TEXT,
      status: finished ? -1 : 1,
      icon: 'live_team_placeholder.png',
      backgroundColor: ColorConstants.LIVE_CAPSULE_BACKGROUND,
      title: hasScores ? score : (finished ? '已完赛' : '等待比分'),
      content: round,
      isContentDisplayed: true
    };
    if (beforeKickoff) {
      capsule = {
        type: liveViewManager.CapsuleType.CAPSULE_TYPE_TIMER,
        status: 1,
        icon: 'live_team_placeholder.png',
        backgroundColor: ColorConstants.LIVE_CAPSULE_BACKGROUND,
        content: '开赛倒计时',
        isContentDisplayed: true,
        time: remaining,
        isCountdown: true,
        isPaused: false
      };
    }
    const timer: liveViewManager.LiveViewTimer = {
      time: remaining,
      isCountdown: true,
      isPaused: !beforeKickoff,
      capsuleCountdownPreset: {
        presetTitle: '赛程时间已到',
        presetContent: '等待比分更新'
      }
    };
    return {
      id: record.id,
      event: 'SCORE',
      isMute: true,
      timer: timer,
      liveViewData: {
        primary: {
          title: LiveViewService.text(match.event.name, '校园比赛', 200),
          // 锁屏底部读取主内容，优先放倒计时或比分；倒计时由系统更新。
          content: [{ text: summary }],
          clickAction: clickAction,
          keepTime: 0,
          aliveTime: Math.max(15, Math.min(LiveMatchPolicy.MAX_ALIVE_SECONDS,
            Math.ceil((record.expiresAt - Date.now()) / 1000))),
          layoutData: layout
        },
        capsule: capsule
      }
    };
  }

  private static text(value: string, fallback: string, length: number): string {
    return value.trim() === '' ? fallback : value.trim().substring(0, length);
  }

  private static async readRecords(context: common.Context): Promise<Array<LiveMatchRecord>> {
    const store: preferences.Preferences = await preferences.getPreferences(context, LIVE_STORE);
    const value: preferences.ValueType = await store.get(LIVE_RECORD_KEY, '');
    if (typeof value !== 'string' || value === '') {
      return [];
    }
    // 一条时保留旧版对象格式，多条时保存数组；旧单记录可直接读取，不会重复创建。
    const values: Array<string> = [];
    try {
      if (value.trim().startsWith('[')) {
        const parsed: Array<LiveMatchRecord> = JSON.parse(value) as Array<LiveMatchRecord>;
        if (!Array.isArray(parsed) || parsed.length === 0) {
          throw new Error('Invalid record list');
        }
        parsed.forEach((record: LiveMatchRecord): void => { values.push(JSON.stringify(record)); });
      } else {
        values.push(value);
      }
      const records: Array<LiveMatchRecord> = [];
      for (const serialized of values) {
        const record: LiveMatchRecord | null = LiveMatchPolicy.parseRecord(serialized);
        if (record === null || records.some((item: LiveMatchRecord): boolean => item.id === record.id)) {
          throw new Error('Invalid live record');
        }
        records.push(record);
      }
      return records;
    } catch (_) {
      Logger.warn(LIVE_TAG, 'Invalid local live view records; system cleanup cannot be confirmed');
      await store.delete(LIVE_RECORD_KEY);
      await store.flush();
      LiveViewService.publishEmpty();
      throw new Error('LIVE_RECORD_RESET');
    }
  }

  private static async writeRecords(context: common.Context, records: Array<LiveMatchRecord>): Promise<void> {
    const store: preferences.Preferences = await preferences.getPreferences(context, LIVE_STORE);
    if (records.length === 0) {
      await store.delete(LIVE_RECORD_KEY);
    } else {
      await store.put(LIVE_RECORD_KEY, JSON.stringify(records.length === 1 ? records[0] : records));
    }
    await store.flush();
  }

  private static async replaceRecord(context: common.Context, record: LiveMatchRecord): Promise<void> {
    const records: Array<LiveMatchRecord> = await LiveViewService.readRecords(context);
    const index: number = records.findIndex((item: LiveMatchRecord): boolean => item.id === record.id);
    if (index >= 0) {
      records[index] = record;
      await LiveViewService.writeRecords(context, records);
    }
  }

  private static async stopRecord(context: common.Context, record: LiveMatchRecord): Promise<string> {
    if (record.dismissed) {
      await LiveViewService.clearRecord(context, record.id);
      return '';
    }
    // 每条记录分别保存停止意图；平台失败只重试结束，不恢复该场次更新。
    record.stopRequested = true;
    AppStorage.setOrCreate<boolean>(LIVE_PENDING_KEY, true);
    await LiveViewService.replaceRecord(context, record);
    LiveViewService.publishState(await LiveViewService.readRecords(context));
    try {
      const active: liveViewManager.LiveView = await liveViewManager.getActiveLiveView(record.id);
      active.liveViewData.primary.keepTime = 0;
      if (active.liveViewData.capsule !== undefined) {
        active.liveViewData.capsule.status = -1;
      }
      const result: liveViewManager.LiveViewResult = await liveViewManager.stopLiveView({
        id: record.id, event: 'SCORE', isMute: true,
        liveViewData: { primary: active.liveViewData.primary, capsule: active.liveViewData.capsule }
      });
      if (result.resultCode !== 0) {
        return '系统尚未结束部分实况窗，请稍后重试';
      }
    } catch (err) {
      if (!LiveViewService.isAbsent(err as BusinessError)) {
        throw new LiveOperationError(err as BusinessError);
      }
    }
    await LiveViewService.clearRecord(context, record.id);
    return '';
  }

  private static isAbsent(error: BusinessError): boolean {
    return error.code === 1003500009 || error.code === 1003500010;
  }

  private static async clearRecord(context: common.Context, id: number): Promise<void> {
    const records: Array<LiveMatchRecord> = (await LiveViewService.readRecords(context))
      .filter((record: LiveMatchRecord): boolean => record.id !== id);
    await LiveViewService.writeRecords(context, records);
    LiveViewService.publishState(records);
  }

  private static publishEmpty(): void {
    AppStorage.setOrCreate<number>(LIVE_STORAGE_KEY, 0);
    AppStorage.setOrCreate<number>('liveViewActiveCount', 0);
    AppStorage.setOrCreate<string>('liveViewActiveScheduleIds', '[]');
  }

  private static publishState(records: Array<LiveMatchRecord>): void {
    AppStorage.setOrCreate<boolean>(LIVE_PENDING_KEY,
      records.some((record: LiveMatchRecord): boolean => record.stopRequested));
    if (LiveViewService.automaticPaused) {
      LiveViewService.publishEmpty();
      return;
    }
    const ids: Array<number> = records.filter((record: LiveMatchRecord): boolean =>
      record.started && !record.stopRequested && !record.dismissed)
      .map((record: LiveMatchRecord): number => record.scheduleId);
    AppStorage.setOrCreate<number>(LIVE_STORAGE_KEY, ids.length === 0 ? 0 : ids[0]);
    AppStorage.setOrCreate<number>('liveViewActiveCount', ids.length);
    AppStorage.setOrCreate<string>('liveViewActiveScheduleIds', JSON.stringify(ids));
  }
}
