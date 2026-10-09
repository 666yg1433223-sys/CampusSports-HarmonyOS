import { AbilityConstant, UIAbility, Want, common } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { Logger } from '../common/utils/Logger';
import { AuthService } from '../service/AuthService';
import { NotificationService } from '../service/NotificationService';
import { ThemeService } from '../service/ThemeService';
import { EntryRouteService } from '../service/EntryRouteService';
import { LiveViewService } from '../service/LiveViewService';
import { FollowedEventService } from '../service/FollowedEventService';
import { Event } from '../model/Event';
import { WidgetService } from '../service/WidgetService';
import { WindowSurfaceTheme } from '../common/theme/WindowSurfaceTheme';

const ABILITY_TAG: string = 'EntryAbility';

/**
 * 应用入口：启动时判断登录态，未登录加载 LoginPage，已登录加载 Index。
 */
export default class EntryAbility extends UIAbility {
  private mainWindow: window.Window | undefined = undefined;
  private environmentCallbackId: number = -1;
  private liveRefreshTimer: number = -1;

  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    AppStorage.setOrCreate<boolean>('appForeground', true);
    LiveViewService.setFollowedEventsProvider(async (context: common.Context): Promise<Array<Event>> => {
      return await FollowedEventService.getFollowedEvents(context);
    });
    EntryRouteService.storeWant(want);
    Logger.info(ABILITY_TAG, 'Ability onCreate');
  }

  onNewWant(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    EntryRouteService.storeWant(want);
    Logger.info(ABILITY_TAG, 'Ability onNewWant');
  }

  onDestroy(): void {
    this.stopLiveRefreshTimer();
    Logger.info(ABILITY_TAG, 'Ability onDestroy');
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    Logger.info(ABILITY_TAG, 'Ability onWindowStageCreate');
    this.loadInitialPage(windowStage);
  }

  private async loadInitialPage(windowStage: window.WindowStage): Promise<void> {
    let targetPage: string = 'pages/LoginPage';
    try {
      await ThemeService.applySavedColorMode(this.context);
      const currentUser = await AuthService.getCurrentUser(this.context);
      NotificationService.activateSession(currentUser === null || !currentUser.enabled ? 0 : currentUser.id);
      LiveViewService.activateSession(currentUser === null || !currentUser.enabled ? 0 : currentUser.id);
      LiveViewService.refresh(this.context);
      targetPage = currentUser === null || !currentUser.enabled ? 'pages/LoginPage' : 'pages/Index';
      Logger.info(ABILITY_TAG, `Load initial page: ${targetPage}`);
    } catch (err) {
      Logger.error(ABILITY_TAG, `Check login state failed, fallback to LoginPage: ${JSON.stringify(err)}`);
    }
    windowStage.loadContent(targetPage, (err) => {
      if (err.code) {
        Logger.error(ABILITY_TAG, `Load content failed: ${JSON.stringify(err)}`);
        return;
      }
      this.configureWindowSurface(windowStage);
      Logger.info(ABILITY_TAG, 'Content loaded.');
    });
  }

  private configureWindowSurface(windowStage: window.WindowStage): void {
    try {
      this.mainWindow = windowStage.getMainWindowSync();
      this.refreshWindowSurface();
      this.environmentCallbackId = this.context.getApplicationContext().on('environment', {
        onConfigurationUpdated: () => { this.refreshWindowSurface(); },
        onMemoryLevel: () => {}
      });
    } catch (err) {
      Logger.warn(ABILITY_TAG, `Configure window surface failed: ${JSON.stringify(err)}`);
    }
  }

  private refreshWindowSurface(): void {
    if (this.mainWindow !== undefined) {
      WindowSurfaceTheme.apply(this.mainWindow);
    }
  }

  onWindowStageDestroy(): void {
    this.mainWindow = undefined;
    if (this.environmentCallbackId >= 0) {
      this.context.getApplicationContext().off('environment', this.environmentCallbackId).catch((err: Error) => {
        Logger.warn(ABILITY_TAG, `Remove window theme observer failed: ${JSON.stringify(err)}`);
      });
      this.environmentCallbackId = -1;
    }
    Logger.info(ABILITY_TAG, 'Ability onWindowStageDestroy');
  }

  onForeground(): void {
    AppStorage.setOrCreate<boolean>('appForeground', true);
    this.refreshWindowSurface();
    LiveViewService.refresh(this.context);
    this.stopLiveRefreshTimer();
    this.liveRefreshTimer = setInterval((): void => { LiveViewService.refresh(this.context); }, 60000);
    WidgetService.refreshAll(this.context);
    Logger.info(ABILITY_TAG, 'Ability onForeground');
  }

  onBackground(): void {
    AppStorage.setOrCreate<boolean>('appForeground', false);
    this.stopLiveRefreshTimer();
    LiveViewService.refresh(this.context);
    WidgetService.refreshAll(this.context);
    Logger.info(ABILITY_TAG, 'Ability onBackground');
  }

  private stopLiveRefreshTimer(): void {
    if (this.liveRefreshTimer >= 0) {
      clearInterval(this.liveRefreshTimer);
      this.liveRefreshTimer = -1;
    }
  }
}
