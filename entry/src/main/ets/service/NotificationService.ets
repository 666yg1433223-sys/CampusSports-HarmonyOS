import { common, Want } from '@kit.AbilityKit';
import wantAgent from '@ohos.app.ability.wantAgent';
import { preferences } from '@kit.ArkData';
import { notificationManager } from '@kit.NotificationKit';
import { Logger } from '../common/utils/Logger';
import { EventItemDao } from '../data/EventItemDao';
import { EventAnnouncement } from '../model/EventAnnouncement';
import { AnnouncementService } from './AnnouncementService';
import { AuthService } from './AuthService';

const NOTIFY_TAG: string = 'NotificationService';
const NOTIFY_PREFERENCES: string = 'campus_sports_notifications';
const ENABLED_KEY: string = 'enabled';

export class NotificationSettingsState {
  public appEnabled: boolean = true;
  public systemEnabled: boolean = false;
  public status: string = 'unavailable';
  public message: string = '';
}

export class NotificationSettingResult {
  public success: boolean = false;
  public message: string = '';
}

class NotificationSessionTicket {
  public epoch: number = 0;
  public ownerId: number = 0;
}

/** 仅发送本机普通通知；业务失败处理与通知失败处理相互独立。 */
export class NotificationService {
  private static sessionEpoch: number = 0;
  private static ownerId: number = 0;
  private static appEnabled: boolean = true;
  private static sessionClosed: boolean = false;
  private static dataRestoreInProgress: boolean = false;
  private static operationQueue: Promise<void> = Promise.resolve();

  /** 首页确认登录用户后调用；相同账号刷新页面不会更换通知会话。 */
  public static activateSession(userId: number, expectedEpoch: number = NotificationService.sessionEpoch): void {
    if (NotificationService.dataRestoreInProgress || expectedEpoch !== NotificationService.sessionEpoch) {
      return;
    }
    if (NotificationService.ownerId !== userId || NotificationService.sessionClosed) {
      NotificationService.sessionEpoch++;
      NotificationService.ownerId = userId;
      NotificationService.sessionClosed = userId <= 0;
    }
  }

  public static getSessionEpoch(): number {
    return NotificationService.sessionEpoch;
  }

  /** 退出开始时同步失效所有在途消息，注销完成后再清理已显示通知。 */
  public static invalidateSession(): void {
    NotificationService.sessionEpoch++;
    NotificationService.ownerId = 0;
    NotificationService.sessionClosed = true;
  }

  public static async clearForLogout(): Promise<void> {
    await NotificationService.enqueue(async (): Promise<void> => {
      await notificationManager.cancelAll();
    });
  }

  public static async getSettings(context: common.Context): Promise<NotificationSettingsState> {
    const state: NotificationSettingsState = new NotificationSettingsState();
    try {
      const store: preferences.Preferences = await preferences.getPreferences(context, NOTIFY_PREFERENCES);
      const saved: preferences.ValueType = await store.get(ENABLED_KEY, true);
      state.appEnabled = saved === true;
      if (!canIUse('SystemCapability.Notification.Notification')) {
        state.status = 'unsupported';
        state.message = '当前设备不支持系统通知';
        return state;
      }
      state.systemEnabled = await notificationManager.isNotificationEnabled();
      if (!state.appEnabled) {
        state.status = 'off';
        state.message = '赛事通知已暂停，开启后接收这台设备上的业务更新';
      } else if (!state.systemEnabled) {
        state.status = 'blocked';
        state.message = '系统尚未允许通知，授权后才能接收赛事更新';
      } else {
        state.status = 'ready';
        state.message = '赛事通知已就绪，点击通知可返回对应赛事';
      }
    } catch (err) {
      state.message = '暂时无法读取通知状态，请稍后刷新';
      Logger.error(NOTIFY_TAG, `Read notification settings failed: ${JSON.stringify(err)}`);
    }
    return state;
  }

  public static async setEnabled(context: common.Context, enabled: boolean): Promise<NotificationSettingResult> {
    const previousEnabled: boolean = NotificationService.appEnabled;
    NotificationService.appEnabled = enabled;
    const settingEpoch: number = ++NotificationService.sessionEpoch;
    const result: NotificationSettingResult = new NotificationSettingResult();
    result.message = enabled ? '应用通知已开启' : '应用通知已关闭';
    await NotificationService.enqueue(async (): Promise<void> => {
      try {
        const store: preferences.Preferences = await preferences.getPreferences(context, NOTIFY_PREFERENCES);
        await store.put(ENABLED_KEY, enabled);
        await store.flush();
        result.success = true;
        if (!enabled) {
          await notificationManager.cancelAll();
        }
      } catch (err) {
        if (!result.success && NotificationService.sessionEpoch === settingEpoch) {
          NotificationService.appEnabled = previousEnabled;
        }
        result.message = result.success ? '通知设置已保存，部分现有通知未能清理' : '通知设置保存失败，请刷新状态后重试';
        Logger.error(NOTIFY_TAG, `Save notification setting failed: ${JSON.stringify(err)}`);
      }
    });
    return result;
  }

  /** 仅在设置页的用户操作中调用；启动与业务完成均不主动弹授权框。 */
  public static async requestPermission(context: common.UIAbilityContext): Promise<string> {
    try {
      if (!await notificationManager.isNotificationEnabled()) {
        await notificationManager.requestEnableNotification(context);
      }
      return await notificationManager.isNotificationEnabled() ? '系统通知已开启' : '尚未开启系统通知，请在系统设置中调整';
    } catch (err) {
      Logger.error(NOTIFY_TAG, `Request notification permission failed: ${JSON.stringify(err)}`);
      return '未能开启系统通知，可点击“系统设置”调整';
    }
  }

  public static async openSettings(context: common.UIAbilityContext): Promise<string> {
    try {
      if (!canIUse('SystemCapability.Notification.NotificationSettings')) {
        return '当前设备不支持此入口，请在系统设置中管理本应用通知';
      }
      await notificationManager.openNotificationSettings(context);
      return '可在系统设置中调整通知，返回后可刷新状态';
    } catch (err) {
      Logger.error(NOTIFY_TAG, `Open notification settings failed: ${JSON.stringify(err)}`);
      return '无法打开系统通知设置，请稍后重试';
    }
  }

  public static async publishAuditResult(context: common.UIAbilityContext, registrationId: number,
    studentName: string, itemName: string, approved: boolean, eventItemId: number,
    expectedEpoch: number = NotificationService.sessionEpoch): Promise<void> {
    const ticket: NotificationSessionTicket = NotificationService.captureSession(expectedEpoch);
    try {
      const item = await new EventItemDao().findById(eventItemId);
      if (item === null) {
        return;
      }
      const title: string = approved ? '报名审核通过' : '报名审核驳回';
      const text: string = `同学「${studentName}」报名的「${itemName}」${approved ? '已通过审核' : '未通过审核'}，` +
        '可在应用内查看。';
      await NotificationService.publish(context, ticket, 'audit', registrationId, title, text,
        'pages/EventDetailPage', item.eventId);
    } catch (err) {
      Logger.error(NOTIFY_TAG, `Prepare audit notification failed: ${JSON.stringify(err)}`);
    }
  }

  public static async publishScheduleGenerated(context: common.UIAbilityContext, eventId: number,
    eventName: string, matchCount: number, expectedEpoch: number = NotificationService.sessionEpoch): Promise<void> {
    await NotificationService.publish(context, NotificationService.captureSession(expectedEpoch), 'schedule', eventId,
      '赛程已生成', `「${eventName}」赛程生成成功，共 ${matchCount} 场。`, 'pages/AdminSchedulePage', eventId);
  }

  public static async publishScoreRecorded(context: common.UIAbilityContext, eventId: number,
    scheduleId: number, eventName: string, scoreA: number, scoreB: number,
    expectedEpoch: number = NotificationService.sessionEpoch): Promise<void> {
    await NotificationService.publish(context, NotificationService.captureSession(expectedEpoch), 'result', scheduleId,
      '比赛成绩已更新', `「${eventName}」比赛比分 ${scoreA} : ${scoreB} 已保存，可查看赛程与晋级结果。`,
      'pages/AdminSchedulePage', eventId);
  }

  /** 同赛事使用一条最新公告通知；编辑更新内容，删完后撤销，置顶不改变最新发布顺序。 */
  public static async syncAnnouncement(context: common.UIAbilityContext, eventId: number,
    expectedEpoch: number = NotificationService.sessionEpoch): Promise<void> {
    const ticket: NotificationSessionTicket = NotificationService.captureSession(expectedEpoch);
    await NotificationService.enqueue(async (): Promise<void> => {
      if (!NotificationService.isCurrentSession(ticket)) {
        return;
      }
      const announcements: Array<EventAnnouncement> = await AnnouncementService.getAnnouncementsByEvent(context, eventId);
      if (!NotificationService.isCurrentSession(ticket)) {
        return;
      }
      if (announcements.length === 0) {
        await notificationManager.cancel(eventId, 'announcement');
        return;
      }
      let latest: EventAnnouncement = announcements[0];
      for (const announcement of announcements) {
        if (announcement.createTime > latest.createTime ||
          (announcement.createTime === latest.createTime && announcement.id > latest.id)) {
          latest = announcement;
        }
      }
      await NotificationService.publishNow(context, ticket, 'announcement', eventId,
        '赛事公告更新', latest.title, 'pages/EventDetailPage', eventId);
    });
  }

  private static captureSession(expectedEpoch: number): NotificationSessionTicket {
    const ticket: NotificationSessionTicket = new NotificationSessionTicket();
    ticket.epoch = expectedEpoch;
    ticket.ownerId = NotificationService.ownerId;
    return ticket;
  }

  private static isCurrentSession(ticket: NotificationSessionTicket): boolean {
    return !NotificationService.sessionClosed && ticket.ownerId > 0 &&
      ticket.ownerId === NotificationService.ownerId && ticket.epoch === NotificationService.sessionEpoch;
  }

  private static async publish(context: common.UIAbilityContext, ticket: NotificationSessionTicket,
    label: string, id: number, title: string, text: string, targetPage: string, eventId: number): Promise<void> {
    await NotificationService.enqueue(async (): Promise<void> => {
      await NotificationService.publishNow(context, ticket, label, id, title, text, targetPage, eventId);
    });
  }

  /** 整库恢复前清除旧 ID 对应的系统入口；清理失败时调用方不得替换数据库。 */
  public static async beginDataRestore(): Promise<boolean> {
    NotificationService.dataRestoreInProgress = true;
    NotificationService.invalidateSession();
    let cleared: boolean = false;
    await NotificationService.enqueue(async (): Promise<void> => {
      await notificationManager.cancelAll();
      cleared = true;
    });
    return cleared;
  }

  public static async endDataRestore(context: common.Context, expectedEpoch: number): Promise<void> {
    try {
      const user = await AuthService.getCurrentUser(context);
      NotificationService.dataRestoreInProgress = false;
      NotificationService.activateSession(user === null || !user.enabled ? 0 : user.id, expectedEpoch);
    } catch (err) {
      NotificationService.dataRestoreInProgress = false;
      Logger.error(NOTIFY_TAG, `Restore notification session failed: ${JSON.stringify(err)}`);
    }
  }

  private static async publishNow(context: common.UIAbilityContext, ticket: NotificationSessionTicket,
    label: string, id: number, title: string, text: string, targetPage: string, eventId: number): Promise<void> {
    if (!NotificationService.isCurrentSession(ticket) || !NotificationService.appEnabled) {
      return;
    }
    const user = await AuthService.getCurrentUser(context);
    if (user === null || !user.enabled || user.id !== ticket.ownerId) {
      return;
    }
    const state: NotificationSettingsState = await NotificationService.getSettings(context);
    if (!state.appEnabled || !state.systemEnabled || !NotificationService.isCurrentSession(ticket)) {
      return;
    }
    const uri: string = `campus://notification?page=${encodeURIComponent(targetPage)}&eventId=${eventId}` +
      `&ownerId=${ticket.ownerId}`;
    const targetWant: Want = { bundleName: 'com.campus.sports', abilityName: 'EntryAbility', uri: uri };
    const agentInfo: wantAgent.WantAgentInfo = {
      wants: [targetWant],
      actionType: wantAgent.OperationType.START_ABILITY,
      requestCode: id
    };
    const agent = await wantAgent.getWantAgent(agentInfo);
    if (!NotificationService.isCurrentSession(ticket) || !NotificationService.appEnabled) {
      return;
    }
    const request: notificationManager.NotificationRequest = {
      id: id,
      label: label,
      content: {
        notificationContentType: notificationManager.ContentType.NOTIFICATION_CONTENT_BASIC_TEXT,
        normal: { title: title, text: text }
      },
      wantAgent: agent
    };
    await notificationManager.publish(request);
  }

  private static async enqueue(operation: () => Promise<void>): Promise<void> {
    const pending: Promise<void> = NotificationService.operationQueue.then(operation).catch((err: Error): void => {
      Logger.error(NOTIFY_TAG, `Notification operation failed: ${JSON.stringify(err)}`);
    });
    NotificationService.operationQueue = pending;
    await pending;
  }
}
