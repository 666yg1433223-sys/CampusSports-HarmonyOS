import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { calendarManager } from '@kit.CalendarKit';
import { DateTimeUtil } from '../common/utils/DateTimeUtil';
import { Logger } from '../common/utils/Logger';
import { Schedule } from '../model/Schedule';
import { User } from '../model/User';
import { AuthService } from './AuthService';
import { MyScheduledMatch, RegistrationService } from './RegistrationService';

const CALENDAR_TAG: string = 'CalendarService';
const CALENDAR_PREFERENCES: string = 'campus_sports_calendar_reminders';
const REMINDER_MINUTES: number = 15;
const MARKER_DURATION_MS: number = 60 * 1000;
const PENDING_PREFIX: string = 'pending|';
const SAVED_PREFIX: string = 'saved|';

export class CalendarAddResult {
  public success: boolean = false;
  public message: string = '';
}

/** 通过系统编辑页添加开赛提醒；不读取系统日历，也不自动同步已有日程。 */
export class CalendarService {
  private static isOpeningEditor: boolean = false;

  public static canAddReminder(match: MyScheduledMatch): boolean {
    const startTime: number | null = DateTimeUtil.parseLocalMinuteText(match.matchTime);
    return match.status === Schedule.STATUS_SCHEDULED && startTime !== null && startTime > Date.now();
  }

  public static async addMatchReminder(context: common.UIAbilityContext,
    scheduleId: number): Promise<CalendarAddResult> {
    if (CalendarService.isOpeningEditor) {
      return CalendarService.buildResult(false, '正在打开系统日历，请勿重复点击');
    }
    CalendarService.isOpeningEditor = true;
    try {
      const user: User | null = await AuthService.getCurrentUser(context);
      if (user === null || !user.enabled || user.role !== User.ROLE_STUDENT) {
        return CalendarService.buildResult(false, '请使用学生账号登录后添加比赛提醒');
      }
      const matches: Array<MyScheduledMatch> = await RegistrationService.getMyScheduledMatches(context, user.id);
      const match: MyScheduledMatch | undefined = matches.find((item: MyScheduledMatch): boolean =>
        item.scheduleId === scheduleId);
      if (match === undefined) {
        return CalendarService.buildResult(false, '该场比赛已不在你的可见赛程中，请刷新后重试');
      }
      if (!CalendarService.canAddReminder(match)) {
        return CalendarService.buildResult(false, '仅可为时间有效、尚未开赛且未完赛的比赛添加提醒');
      }
      if (!canIUse('SystemCapability.Applications.CalendarData')) {
        return CalendarService.buildResult(false, '当前设备不支持系统日历，请手动记录比赛时间');
      }
      const store: preferences.Preferences = await preferences.getPreferences(context, CALENDAR_PREFERENCES);
      const recordKey: string = `user_${user.id}_schedule_${scheduleId}`;
      const fingerprint: string = CalendarService.buildFingerprint(match);
      const existing: preferences.ValueType = await store.get(recordKey, '');
      if (typeof existing === 'string' && existing !== '') {
        return CalendarService.buildResult(false, CalendarService.getExistingMessage(existing, fingerprint));
      }
      // 先保存打开标记：进程被系统中断时，不悄悄再次新建同一场次。
      await store.put(recordKey, PENDING_PREFIX + fingerprint);
      await store.flush();
      return await CalendarService.openEditor(context, match, store, recordKey, fingerprint);
    } catch (err) {
      Logger.error(CALENDAR_TAG, `Prepare calendar reminder failed: ${JSON.stringify(err)}`);
      return CalendarService.buildResult(false, '暂时无法添加日历提醒，请稍后重试');
    } finally {
      CalendarService.isOpeningEditor = false;
    }
  }

  private static async openEditor(context: common.UIAbilityContext, match: MyScheduledMatch,
    store: preferences.Preferences, recordKey: string, fingerprint: string): Promise<CalendarAddResult> {
    const startTime: number | null = DateTimeUtil.parseLocalMinuteText(match.matchTime);
    if (startTime === null || startTime <= Date.now()) {
      await CalendarService.clearPendingRecord(store, recordKey);
      return CalendarService.buildResult(false, '比赛开赛时间已到，请在赛程中查看比赛信息');
    }
    const event: calendarManager.Event = {
      type: calendarManager.EventType.NORMAL,
      title: `开赛提醒 · ${match.eventItemName}`.substring(0, 5000),
      startTime: startTime,
      endTime: startTime + MARKER_DURATION_MS,
      isAllDay: false,
      reminderTime: [startTime - Date.now() > REMINDER_MINUTES * 60000 ? REMINDER_MINUTES : 0],
      location: { location: match.venueName.substring(0, 5000) },
      description: `${match.eventName}\n${match.teamAName} vs ${match.teamBName}\n第 ${match.round} 轮\n` +
        '仅标记开赛时间，不代表比赛时长。\n赛程调整后，请同步修改系统日历。'
    };
    let eventId: number = 0;
    try {
      eventId = await calendarManager.getCalendarManager(context).editEvent(event);
    } catch (err) {
      await CalendarService.clearPendingRecord(store, recordKey);
      Logger.error(CALENDAR_TAG, `Open calendar editor failed: ${JSON.stringify(err)}`);
      return CalendarService.buildResult(false, '无法打开系统日历，请确认设备支持并已安装日历应用');
    }
    if (eventId < 0) {
      await CalendarService.clearPendingRecord(store, recordKey);
      return CalendarService.buildResult(false, '已取消添加日历提醒');
    }
    if (!Number.isInteger(eventId) || eventId <= 0) {
      return CalendarService.buildResult(false, '未能确认日历是否保存，请先检查系统日历，避免重复添加');
    }
    try {
      await store.put(recordKey, SAVED_PREFIX + fingerprint);
      await store.flush();
    } catch (err) {
      Logger.error(CALENDAR_TAG, `Save calendar reminder marker failed: ${JSON.stringify(err)}`);
      return CalendarService.buildResult(true, '日历已保存；本地标记更新失败，请在系统日历中管理，勿重复添加');
    }
    return CalendarService.buildResult(true, '已保存到系统日历，提醒时间以日历中的设置为准');
  }

  private static getExistingMessage(record: string, fingerprint: string): string {
    if (record.startsWith(PENDING_PREFIX)) {
      return '曾打开过该场次的日历编辑页，请先检查并在系统日历中修改，避免重复添加';
    }
    if (record !== SAVED_PREFIX + fingerprint) {
      return '这场比赛的赛程信息已调整，请到系统日历检查并修改原提醒';
    }
    return '已添加过该场比赛，请在系统日历中查看或修改提醒';
  }

  private static buildFingerprint(match: MyScheduledMatch): string {
    return `${match.eventId}|${match.eventItemId}|${match.matchTime}|${match.venueName}|` +
      `${match.eventName}|${match.eventItemName}|${match.teamAName}|${match.teamBName}`;
  }

  private static async clearPendingRecord(store: preferences.Preferences, recordKey: string): Promise<void> {
    try {
      await store.delete(recordKey);
      await store.flush();
    } catch (err) {
      Logger.error(CALENDAR_TAG, `Clear pending calendar marker failed: ${JSON.stringify(err)}`);
    }
  }

  private static buildResult(success: boolean, message: string): CalendarAddResult {
    const result: CalendarAddResult = new CalendarAddResult();
    result.success = success;
    result.message = message;
    return result;
  }
}
