import { AbilityConstant, UIAbility, Want } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { Logger } from '../common/utils/Logger';
import { AuthService } from '../service/AuthService';
import { NotificationService } from '../service/NotificationService';
import { ThemeService } from '../service/ThemeService';

const ABILITY_TAG: string = 'EntryAbility';
const NOTIFICATION_ROUTE_PAGE_KEY: string = 'notificationRoutePage';
const NOTIFICATION_ROUTE_EVENT_ID_KEY: string = 'notificationRouteEventId';

/** 通知跳转路由参数：目前仅需要赛事 id。 */
class NotificationRouteParams {
  public eventId: number = 0;
}

/**
 * 应用入口：启动时判断登录态，未登录加载 LoginPage，已登录加载 Index。
 */
export default class EntryAbility extends UIAbility {
  private mainWindowStage: window.WindowStage | null = null;

  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    this.handleNotificationWant(want);
    Logger.info(ABILITY_TAG, 'Ability onCreate');
  }

  onNewWant(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    this.handleNotificationWant(want);
    this.pushStoredRoute();
    Logger.info(ABILITY_TAG, 'Ability onNewWant');
  }

  /** 通知点击带目标页面参数时暂存到 AppStorage，由页面显示时跳转。 */
  private handleNotificationWant(want: Want): void {
    const uri: string = want.uri ?? '';
    const pageMarker: string = 'page=';
    const eventMarker: string = 'eventId=';
    if (!uri.startsWith('campus://notification?')) {
      return;
    }
    const pageIndex: number = uri.indexOf(pageMarker);
    if (pageIndex < 0) {
      return;
    }
    const pageStart: number = pageIndex + pageMarker.length;
    const pageEnd: number = uri.indexOf('&', pageStart);
    const targetPage: string =
      pageEnd < 0 ? uri.substring(pageStart) : uri.substring(pageStart, pageEnd);
    if (targetPage === '') {
      return;
    }
    let eventId: number = 0;
    const eventIndex: number = uri.indexOf(eventMarker);
    if (eventIndex >= 0) {
      const eventStart: number = eventIndex + eventMarker.length;
      const eventEnd: number = uri.indexOf('&', eventStart);
      const eventText: string =
        eventEnd < 0 ? uri.substring(eventStart) : uri.substring(eventStart, eventEnd);
      const parsedEventId: number = Number(eventText);
      eventId = Number.isNaN(parsedEventId) ? 0 : parsedEventId;
    }
    AppStorage.setOrCreate(NOTIFICATION_ROUTE_PAGE_KEY, targetPage);
    AppStorage.setOrCreate(NOTIFICATION_ROUTE_EVENT_ID_KEY, eventId);
    Logger.info(ABILITY_TAG, `Notification route stored: ${targetPage}, eventId=${eventId}`);
  }

  onDestroy(): void {
    Logger.info(ABILITY_TAG, 'Ability onDestroy');
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    Logger.info(ABILITY_TAG, 'Ability onWindowStageCreate');
    this.mainWindowStage = windowStage;
    NotificationService.requestPermission(this.context);
    this.loadInitialPage(windowStage);
  }

  private async loadInitialPage(windowStage: window.WindowStage): Promise<void> {
    let targetPage: string = 'pages/LoginPage';
    try {
      await ThemeService.applySavedColorMode(this.context);
      const currentUser = await AuthService.getCurrentUser(this.context);
      targetPage = currentUser === null ? 'pages/LoginPage' : 'pages/Index';
      Logger.info(ABILITY_TAG, `Load initial page: ${targetPage}`);
    } catch (err) {
      Logger.error(ABILITY_TAG, `Check login state failed, fallback to LoginPage: ${JSON.stringify(err)}`);
    }
    windowStage.loadContent(targetPage, (err) => {
      if (err.code) {
        Logger.error(ABILITY_TAG, `Load content failed: ${JSON.stringify(err)}`);
        return;
      }
      Logger.info(ABILITY_TAG, 'Content loaded.');
      this.pushStoredRoute();
    });
  }

  /** 通知点击后从 WindowStage 获取 UIContext 直接推入目标页。 */
  private pushStoredRoute(): void {
    const targetPage: string = AppStorage.get<string>(NOTIFICATION_ROUTE_PAGE_KEY) ?? '';
    if (targetPage === '') {
      return;
    }
    const eventId: number = AppStorage.get<number>(NOTIFICATION_ROUTE_EVENT_ID_KEY) ?? 0;
    AppStorage.setOrCreate(NOTIFICATION_ROUTE_PAGE_KEY, '');
    AppStorage.setOrCreate(NOTIFICATION_ROUTE_EVENT_ID_KEY, 0);
    if (eventId <= 0) {
      return;
    }
    const stage: window.WindowStage | null = this.mainWindowStage;
    if (stage === null) {
      return;
    }
    try {
      const params: NotificationRouteParams = new NotificationRouteParams();
      params.eventId = eventId;
      stage.getMainWindowSync().getUIContext().getRouter().pushUrl({ url: targetPage, params: params });
      Logger.info(ABILITY_TAG, `Notification route pushed: ${targetPage}, eventId=${eventId}`);
    } catch (err) {
      Logger.error(ABILITY_TAG, `Push notification route failed: ${JSON.stringify(err)}`);
    }
  }

  onWindowStageDestroy(): void {
    Logger.info(ABILITY_TAG, 'Ability onWindowStageDestroy');
  }

  onForeground(): void {
    Logger.info(ABILITY_TAG, 'Ability onForeground');
  }

  onBackground(): void {
    Logger.info(ABILITY_TAG, 'Ability onBackground');
  }
}
