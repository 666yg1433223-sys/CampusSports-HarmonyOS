import { common, Want } from '@kit.AbilityKit';
import { formBindingData, formInfo, formProvider } from '@kit.FormKit';
import { preferences } from '@kit.ArkData';
import { Event } from '../model/Event';
import { Schedule } from '../model/Schedule';
import { EventService } from './EventService';
import { ScheduleService } from './ScheduleService';
import { DateTimeUtil } from '../common/utils/DateTimeUtil';
import { EventDisplayUtil } from '../common/utils/EventDisplayUtil';
import { Logger } from '../common/utils/Logger';

const WIDGET_TAG: string = 'WidgetService';
const WIDGET_BUNDLE: string = 'com.campus.sports';
const WIDGET_NAME: string = 'campus_sports_overview';
const EVENT_WIDGET_NAME: string = 'campus_sports_event';
const WIDGET_ABILITY: string = 'EntryFormAbility';
const WIDGET_MODULE: string = 'entry';
const FORM_IDENTITY_KEY: string = 'ohos.extra.param.key.form_identity';
const FORM_NAME_KEY: string = 'ohos.extra.param.key.form_name';
const FORM_CUSTOMIZE_KEY: string = 'ohos.extra.param.key.form_customize';
const FORM_LOCATION_KEY: string = 'ohos.extra.param.key.form_location';
const FORM_TEMPORARY_KEY: string = 'ohos.extra.param.key.form_temporary';
const WIDGET_BINDING_STORE: string = 'campus_sports_widget_binding_';
const WIDGET_PENDING_STORE: string = 'campus_sports_widget_pending';
const WIDGET_PENDING_TTL: number = 120000;

/** 桌面只提供公共赛事概览，不包含报名、审核或账号私有数据。 */
class WidgetOverviewData {
  public isEventCard: boolean = false;
  public eventId: number = 0;
  public eventName: string = '赛事卡片';
  public eventSchool: string = '';
  public eventStatus: string = '';
  public eventDate: string = '';
  public eventHint: string = '';
  public ongoingCount: string = '--';
  public registeringCount: string = '--';
  public scheduleCount: string = '--';
  public finishedCount: string = '--';
  public updatedAt: string = '待刷新';
}

class PendingWidgetEvent {
  public eventId: number = 0;
  public createdAt: number = 0;
  public eventName: string = '';
  public eventSchool: string = '';
  public eventStatus: string = '';
  public eventDate: string = '';
}

class EventWidgetParameters {
  public eventId: number = 0;
}

export class WidgetRefreshResult {
  public total: number = 0;
  public refreshed: number = 0;
  public failed: number = 0;
  public message: string = '';
}

/** 服务卡片的数据读取、系统管理入口和主动刷新。卡片失败不影响原业务。 */
export class WidgetService {
  public static addForm(context: common.Context, want: Want): formBindingData.FormBindingData {
    const formId: string = WidgetService.readFormId(want);
    const eventCard: boolean = want.parameters?.[FORM_NAME_KEY] === EVENT_WIDGET_NAME;
    const initial: WidgetOverviewData = new WidgetOverviewData();
    if (eventCard) {
      initial.isEventCard = true;
      initial.eventHint = '请从赛事详情添加这场比赛';
    }
    if (formId !== '') {
      if (eventCard) {
        try {
          const pending: PendingWidgetEvent | null = WidgetService.readPendingEvent(context);
          const requestedId: number = WidgetService.readRequestedEventId(want);
          const location: Object | undefined = want.parameters?.[FORM_LOCATION_KEY];
          const preview: boolean = location === formInfo.FormLocation.FORM_MANAGER ||
            want.parameters?.[FORM_TEMPORARY_KEY] === true;
          const binding: preferences.Preferences = WidgetService.openStore(context, WIDGET_BINDING_STORE + formId);
          const existingId: number = Number(binding.getSync('event_id', -1));
          const candidateId: number = requestedId > 0 ? requestedId :
            (requestedId === 0 ? (pending?.eventId ?? 0) : 0);
          const eventId: number = !preview && existingId > 0 ? existingId : candidateId;
          binding.putSync('event_id', eventId);
          binding.flushSync();
          Logger.info(WIDGET_TAG, `Bind form=${formId}, event=${eventId}, custom=${requestedId}, ` +
            `location=${location}, preview=${preview}, existing=${existingId}, pending=${pending?.eventId ?? 0}, ` +
            `customPresent=${want.parameters?.[FORM_CUSTOMIZE_KEY] !== undefined}`);
          if (pending !== null && pending.eventId === eventId) {
            initial.eventId = eventId;
            initial.eventName = pending.eventName;
            initial.eventSchool = pending.eventSchool;
            initial.eventStatus = pending.eventStatus;
            initial.eventDate = pending.eventDate;
            initial.eventHint = '点按查看比赛';
            // 管理器可能先创建预览，再用另一个 id 正式加桌；预览不能消耗发布请求。
            // 正式实例仅消费一次，取消或离开管理器由详情页清理，另外有两分钟时限。
            if (!preview) {
              WidgetService.clearPendingEvent(context, eventId);
            }
          }
        } catch (err) {
          Logger.error(WIDGET_TAG, `Bind event form failed: ${JSON.stringify(err)}`);
        }
      }
      WidgetService.refreshOne(context, formId, eventCard ? EVENT_WIDGET_NAME : WIDGET_NAME);
    } else {
      Logger.warn(WIDGET_TAG, 'New form request did not include a form id.');
    }
    return formBindingData.createFormBindingData(initial);
  }

  /** 打开系统确认页；仅系统已发布实例可以作为“已添加”的依据。 */
  public static async openEventManager(context: common.Context, eventId: number): Promise<string> {
    if (!Number.isSafeInteger(eventId) || eventId <= 0) {
      throw new Error('赛事信息无效，请重新打开比赛');
    }
    const event: Event | null = await EventService.getEventDetail(context, eventId);
    if (event === null) {
      throw new Error('赛事已不存在，无法添加卡片');
    }
    const pending: PendingWidgetEvent = new PendingWidgetEvent();
    pending.eventId = event.id;
    pending.createdAt = Date.now();
    pending.eventName = event.name;
    pending.eventSchool = event.hostSchool === '' ? '校园赛事' : event.hostSchool;
    pending.eventStatus = EventDisplayUtil.getStatusLabel(event.status);
    pending.eventDate = event.startTime === '' ? '时间待定' : event.startTime;
    const store: preferences.Preferences = WidgetService.openStore(context, WIDGET_PENDING_STORE);
    store.putSync('event', JSON.stringify(pending));
    store.flushSync();
    Logger.info(WIDGET_TAG, `Open event manager event=${eventId}, pending=${WidgetService.readPendingEvent(context)?.eventId ?? 0}`);
    try {
      const custom: EventWidgetParameters = new EventWidgetParameters();
      custom.eventId = eventId;
      const want: Want = {
        bundleName: WIDGET_BUNDLE,
        abilityName: WIDGET_ABILITY,
        parameters: {
          'ohos.extra.param.key.form_dimension': formInfo.FormDimension.Dimension_2_2,
          'ohos.extra.param.key.form_name': EVENT_WIDGET_NAME,
          'ohos.extra.param.key.module_name': WIDGET_MODULE,
          'ohos.extra.param.key.form_customize': custom
        }
      };
      formProvider.openFormManager(want);
      return '请在系统卡片页面确认添加到桌面';
    } catch (err) {
      WidgetService.clearPendingEvent(context, eventId);
      Logger.error(WIDGET_TAG, `Open event form manager failed: ${JSON.stringify(err)}`);
      throw new Error('暂时无法打开系统卡片页面，请稍后重试');
    }
  }

  public static clearPendingEvent(context: common.Context, eventId: number): void {
    try {
      const pending: PendingWidgetEvent | null = WidgetService.readPendingEvent(context);
      if (pending !== null && pending.eventId !== eventId) {
        return;
      }
      const store: preferences.Preferences = WidgetService.openStore(context, WIDGET_PENDING_STORE);
      store.deleteSync('event');
      store.flushSync();
      Logger.info(WIDGET_TAG, `Clear pending event=${eventId}, stored=${pending?.eventId ?? 0}`);
    } catch (err) {
      Logger.error(WIDGET_TAG, `Clear pending event form failed: ${JSON.stringify(err)}`);
    }
  }

  public static async getEventWidgetCount(context: common.Context, eventId: number): Promise<number> {
    if (!Number.isSafeInteger(eventId) || eventId <= 0) {
      return 0;
    }
    const forms: Array<formInfo.RunningFormInfo> = await formProvider.getPublishedRunningFormInfos();
    return forms.filter((item: formInfo.RunningFormInfo): boolean => {
      return WidgetService.isOurForm(item) && item.formName === EVENT_WIDGET_NAME &&
        WidgetService.readBinding(context, item.formId) === eventId;
    }).length;
  }

  public static removeForm(context: common.Context, formId: string): void {
    if (formId === '') {
      return;
    }
    try {
      const store: preferences.Preferences = WidgetService.openStore(context, WIDGET_BINDING_STORE + formId);
      store.clearSync();
      store.flushSync();
    } catch (err) {
      Logger.error(WIDGET_TAG, `Remove form binding failed: ${JSON.stringify(err)}`);
    }
  }

  public static openManager(): void {
    const want: Want = {
      bundleName: WIDGET_BUNDLE,
      abilityName: WIDGET_ABILITY,
      parameters: {
        'ohos.extra.param.key.form_dimension': formInfo.FormDimension.Dimension_2_2,
        'ohos.extra.param.key.form_name': WIDGET_NAME,
        'ohos.extra.param.key.module_name': WIDGET_MODULE
      }
    };
    // 系统管理页让用户决定是否添加；此返回值不代表卡片已经添加成功。
    formProvider.openFormManager(want);
  }

  public static async refreshOne(context: common.Context, formId: string,
    formName: string = ''): Promise<boolean> {
    if (formId === '') {
      Logger.warn(WIDGET_TAG, 'Skip refresh with an empty form id.');
      return false;
    }
    try {
      const eventId: number = WidgetService.readBinding(context, formId);
      const data: WidgetOverviewData = eventId >= 0 || formName === EVENT_WIDGET_NAME ?
        await WidgetService.loadEvent(context, eventId) : await WidgetService.loadOverview(context);
      return await WidgetService.updateOne(formId, data);
    } catch (err) {
      Logger.error(WIDGET_TAG, `Read widget data failed: ${JSON.stringify(err)}`);
      return false;
    }
  }

  public static async refreshAll(context: common.Context): Promise<WidgetRefreshResult> {
    const result: WidgetRefreshResult = new WidgetRefreshResult();
    try {
      // 查询系统已发布实例，覆盖应用升级前已经添加的卡片，不维护脆弱的本地 id 缓存。
      const publishedForms: Array<formInfo.RunningFormInfo> = await formProvider.getPublishedRunningFormInfos();
      const forms: Array<formInfo.RunningFormInfo> = publishedForms.filter((item: formInfo.RunningFormInfo): boolean => {
        return WidgetService.isOurForm(item);
      });
      result.total = forms.length;
      if (result.total === 0) {
        result.message = '尚未添加桌面卡片，可先打开卡片管理器添加';
        return result;
      }
      const updated: Array<boolean> = await Promise.all(forms.map((item: formInfo.RunningFormInfo): Promise<boolean> => {
        return WidgetService.refreshOne(context, item.formId, item.formName);
      }));
      result.refreshed = updated.filter((success: boolean): boolean => success).length;
      result.failed = result.total - result.refreshed;
      result.message = result.failed === 0 ? `已刷新 ${result.refreshed} 张桌面卡片` :
        `已刷新 ${result.refreshed} 张，${result.failed} 张刷新失败，请稍后重试`;
    } catch (err) {
      result.failed = result.total;
      result.message = '暂时无法刷新桌面卡片，请稍后重试';
      Logger.error(WIDGET_TAG, `Refresh published forms failed: ${JSON.stringify(err)}`);
    }
    return result;
  }

  private static isOurForm(item: formInfo.RunningFormInfo): boolean {
    return item.bundleName === WIDGET_BUNDLE &&
      (item.formName === WIDGET_NAME || item.formName === EVENT_WIDGET_NAME) &&
      item.moduleName === WIDGET_MODULE && item.abilityName === WIDGET_ABILITY;
  }

  private static openStore(context: common.Context, name: string): preferences.Preferences {
    // 主应用与卡片扩展分进程运行；读取前释放进程缓存，避免旧绑定遮住最新磁盘值。
    preferences.removePreferencesFromCacheSync(context, name);
    return preferences.getPreferencesSync(context, { name: name });
  }

  private static readBinding(context: common.Context, formId: string): number {
    const store: preferences.Preferences = WidgetService.openStore(context, WIDGET_BINDING_STORE + formId);
    return Number(store.getSync('event_id', -1));
  }

  private static readPendingEvent(context: common.Context): PendingWidgetEvent | null {
    const store: preferences.Preferences = WidgetService.openStore(context, WIDGET_PENDING_STORE);
    const text: string = String(store.getSync('event', ''));
    if (text === '') {
      return null;
    }
    const pending: PendingWidgetEvent = JSON.parse(text) as PendingWidgetEvent;
    if (!Number.isSafeInteger(pending.eventId) || pending.eventId <= 0 ||
      !Number.isFinite(pending.createdAt) || Date.now() < pending.createdAt ||
      Date.now() - pending.createdAt > WIDGET_PENDING_TTL) {
      return null;
    }
    return pending;
  }

  private static readRequestedEventId(want: Want): number {
    const custom: Object | undefined = want.parameters?.[FORM_CUSTOMIZE_KEY];
    if (custom === undefined || custom === null || typeof custom !== 'object' || Array.isArray(custom)) {
      return 0;
    }
    const value: Object | undefined = (custom as Record<string, Object>)['eventId'];
    if (value === undefined) {
      return 0;
    }
    const eventId: number = typeof value === 'number' ? value :
      (typeof value === 'string' && /^\d+$/.test(value) ? Number(value) : 0);
    return Number.isSafeInteger(eventId) && eventId > 0 ? eventId : -1;
  }

  private static async loadEvent(context: common.Context, eventId: number): Promise<WidgetOverviewData> {
    const data: WidgetOverviewData = new WidgetOverviewData();
    data.isEventCard = true;
    data.eventHint = '从赛事详情添加比赛卡片';
    if (eventId <= 0) {
      return data;
    }
    const event: Event | null = await EventService.getEventDetail(context, eventId);
    if (event === null) {
      data.eventName = '赛事已下架';
      data.eventHint = '点按发现其他校园比赛';
      return data;
    }
    data.eventId = event.id;
    data.eventName = event.name;
    data.eventSchool = event.hostSchool === '' ? '校园赛事' : event.hostSchool;
    data.eventStatus = EventDisplayUtil.getStatusLabel(event.status);
    data.eventDate = event.startTime === '' ? '时间待定' : event.startTime;
    data.eventHint = '点按查看比赛';
    data.updatedAt = DateTimeUtil.currentMinuteText().substring(11);
    return data;
  }

  private static async loadOverview(context: common.Context): Promise<WidgetOverviewData> {
    const events: Array<Event> = await EventService.getEventList(context);
    const schedules: Array<Array<Schedule>> = await Promise.all(events.map((event: Event): Promise<Array<Schedule>> =>
      ScheduleService.getScheduleByEvent(context, event.id)));
    const scheduleCount: number = schedules.reduce((total: number, matches: Array<Schedule>): number =>
      total + matches.filter((match: Schedule): boolean => match.status === Schedule.STATUS_SCHEDULED).length, 0);
    const data: WidgetOverviewData = new WidgetOverviewData();
    data.ongoingCount = `${events.filter((event: Event): boolean => event.status === Event.STATUS_ONGOING).length}`;
    data.registeringCount = `${events.filter((event: Event): boolean => event.status === Event.STATUS_REGISTERING).length}`;
    data.finishedCount = `${events.filter((event: Event): boolean => event.status === Event.STATUS_FINISHED).length}`;
    data.scheduleCount = `${scheduleCount}`;
    data.updatedAt = DateTimeUtil.currentMinuteText().substring(11);
    return data;
  }

  private static async updateOne(formId: string, data: WidgetOverviewData): Promise<boolean> {
    try {
      await formProvider.updateForm(formId, formBindingData.createFormBindingData(data));
      return true;
    } catch (err) {
      Logger.error(WIDGET_TAG, `Update form ${formId} failed: ${JSON.stringify(err)}`);
      return false;
    }
  }

  private static readFormId(want: Want): string {
    const parameters: Record<string, Object> | undefined = want.parameters;
    if (parameters === undefined) {
      return '';
    }
    const formId: Object | undefined = parameters[FORM_IDENTITY_KEY];
    return typeof formId === 'string' ? formId : '';
  }
}
