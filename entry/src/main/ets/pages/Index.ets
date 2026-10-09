import { common } from '@kit.AbilityKit';
import { ColorMetrics, CommonModifier, SymbolGlyphModifier } from '@kit.ArkUI';
import { ColorConstants } from '../common/theme/ColorConstants';
import { FontConstants } from '../common/theme/FontConstants';
import { SpacingConstants } from '../common/theme/SpacingConstants';
import { EventsPage } from './EventsPage';
import { OngoingPage } from './OngoingPage';
import { MinePage } from './MinePage';
import { WidgetService } from '../service/WidgetService';
import { Logger } from '../common/utils/Logger';
import { EntryRoutePolicy, EntryRouteResolution } from '../common/utils/EntryRoutePolicy';
import { EntryRouteDelivery, EntryRouteService } from '../service/EntryRouteService';
import { AuthService } from '../service/AuthService';
import { NotificationService } from '../service/NotificationService';
import { FloatingTabBarTheme } from '../common/theme/FloatingTabBarTheme';

/** 赛事相关页面的路由参数。 */
class NotificationRouteParams {
  public eventId: number = 0;
}

/**
 * 首页容器：折叠前后共用底部 Tab（赛事/赛程/我的）。
 * API 26 保留系统悬浮导航；展开态底部留白按左、中、右位置控制原生栏，折叠时不重建导航树。
 */
@Entry
@Component
struct Index {
  @State currentTabIndex: number = 0;
  @State refreshVersion: number = 0;
  @State tabSelectedColor: ResourceColor = FloatingTabBarTheme.SELECTED;
  @State tabUnselectedColor: ResourceColor = FloatingTabBarTheme.UNSELECTED;
  @StorageProp('entryRouteVersion') @Watch('onEntryRouteVersionChange') entryRouteVersion: number = 0;
  @StorageProp('appForeground') appForeground: boolean = true;
  @State routeReady: boolean = false;
  @State shellWidth: number = 0;
  @State shellTop: number = 0;
  @State floatingBarWidth: number = 0;
  @State floatingBarHeight: number = FloatingTabBarTheme.HEIGHT;
  @State floatingBarGlobalTop: number = 0;
  @State dockOffset: number = 0;
  private dockSide: number = 0;
  private tabsController: TabsController = new TabsController();
  private floatingBarModifier: CommonModifier = new CommonModifier()
    .id('homeFloatingBar')
    .onAreaChange((_oldArea: Area, newArea: Area): void => {
      this.floatingBarGlobalTop = Number(newArea.globalPosition.y);
      this.floatingBarHeight = Number(newArea.height);
      const nextWidth: number = Number(newArea.width);
      if (nextWidth !== this.floatingBarWidth) {
        this.floatingBarWidth = nextWidth;
        this.updateDockPosition(false);
      }
    });
  private isFirstPageShow: boolean = true;
  private isConsumingRoute: boolean = false;
  private consumedRouteVersion: number = 0;
  private indexPagePosition: number = 0;
  private floatingBarStyle: FloatingTabBarStyle | undefined = FloatingTabBarTheme.options();
  private environmentCallbackId: number = -1;

  aboutToAppear(): void {
    const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
    if (this.floatingBarStyle !== undefined) {
      try {
        this.environmentCallbackId = context.getApplicationContext().on('environment', {
          onConfigurationUpdated: () => { this.refreshTabColors(); },
          onMemoryLevel: () => {}
        });
      } catch (err) {
        Logger.warn('Index', `Observe tab color mode failed: ${JSON.stringify(err)}`);
      }
    }
  }

  aboutToDisappear(): void {
    this.routeReady = false;
    if (this.environmentCallbackId >= 0) {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      context.getApplicationContext().off('environment', this.environmentCallbackId).catch((err: Error) => {
        Logger.warn('Index', `Remove tab color mode observer failed: ${JSON.stringify(err)}`);
      });
      this.environmentCallbackId = -1;
    }
  }

  onPageShow(): void {
    this.refreshTabColors();
    this.refreshWidgets();
    if (!this.isFirstPageShow) {
      this.refreshVersion++;
    }
    this.isFirstPageShow = false;
    this.routeReady = true;
    this.indexPagePosition = this.getUIContext().getRouter().getState().index;
    this.refreshNotificationSession();
  }

  onPageHide(): void {
    this.routeReady = false;
  }

  private refreshTabColors(): void {
    if (this.floatingBarStyle === undefined) {
      return;
    }
    try {
      // Tab 样式会缓存资源色；在当前 UI 上下文解析系统色，再更新已有页签，避免重建内容页。
      this.getUIContext().runScopedTask(() => {
        this.tabSelectedColor = ColorMetrics.resourceColor(FloatingTabBarTheme.SELECTED).color;
        this.tabUnselectedColor = ColorMetrics.resourceColor(FloatingTabBarTheme.UNSELECTED).color;
      });
    } catch (err) {
      Logger.warn('Index', `Refresh tab colors failed: ${JSON.stringify(err)}`);
    }
  }

  private async refreshNotificationSession(): Promise<void> {
    const epoch: number = NotificationService.getSessionEpoch();
    try {
      const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const user = await AuthService.getCurrentUser(context);
      if (!this.routeReady) {
        return;
      }
      NotificationService.activateSession(user === null || !user.enabled ? 0 : user.id, epoch);
      await this.consumeEntryRoute();
    } catch (err) {
      Logger.error('Index', `Refresh entry session failed: ${JSON.stringify(err)}`);
    }
  }

  private onEntryRouteVersionChange(): void {
    this.consumeEntryRoute();
  }

  /** 唯一消费者：未登录保留请求，消费锁与版本比较避免首屏重复和新消息丢失。 */
  private async consumeEntryRoute(): Promise<void> {
    if (!this.routeReady || this.isConsumingRoute) {
      return;
    }
    const delivery: EntryRouteDelivery | null = EntryRouteService.peek();
    if (delivery === null || !EntryRoutePolicy.isNewVersion(delivery.version, this.consumedRouteVersion)) {
      return;
    }
    this.isConsumingRoute = true;
    try {
      const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const user = await AuthService.getCurrentUser(context);
      if (!this.routeReady || !EntryRouteService.isCurrent(delivery.version)) {
        return;
      }
      const resolution: EntryRouteResolution = EntryRoutePolicy.resolve(delivery.route,
        user === null || !user.enabled ? 0 : user.id, user === null ? '' : user.role);
      if (resolution.status === 'defer') {
        return;
      }
      this.consumedRouteVersion = delivery.version;
      EntryRouteService.consume(delivery.version);
      if (resolution.status === 'ready') {
        if (resolution.route.targetPage === 'pages/Index') {
          this.switchTab(resolution.route.tabIndex);
          if (this.getUIContext().getRouter().getState().index > this.indexPagePosition) {
            this.getUIContext().getRouter().back(this.indexPagePosition);
          }
        } else {
          const params: NotificationRouteParams = new NotificationRouteParams();
          params.eventId = resolution.route.eventId;
          await this.getUIContext().getRouter().pushUrl({ url: resolution.route.targetPage, params: params });
        }
      }
    } catch (err) {
      Logger.error('Index', `Consume entry route failed: ${JSON.stringify(err)}`);
    } finally {
      this.isConsumingRoute = false;
      const next: EntryRouteDelivery | null = EntryRouteService.peek();
      if (next !== null && next.version > delivery.version) {
        this.consumeEntryRoute();
      }
    }
  }

  private switchTab(index: number): void {
    if (!Number.isInteger(index) || index < 0 || index > 2) {
      return;
    }
    if (this.currentTabIndex === index) {
      return;
    }
    this.currentTabIndex = index;
    this.refreshVersion++;
    this.refreshWidgets();
  }

  /** 只平移系统 TabBar，三个页面和选中状态保持在原来的导航树中。 */
  private updateDockPosition(animated: boolean): void {
    if (this.floatingBarStyle === undefined || this.floatingBarWidth <= 0) {
      return;
    }
    const travel: number = this.shellWidth >= FloatingTabBarTheme.DOCK_MIN_WIDTH ?
      Math.max(0, (this.shellWidth - this.floatingBarWidth) / 2 - FloatingTabBarTheme.SIDE_MARGIN) : 0;
    const offset: number = this.dockSide * travel;
    if (animated) {
      this.getUIContext().animateTo({ duration: FloatingTabBarTheme.DOCK_DURATION, curve: Curve.Friction }, () => {
        this.dockOffset = offset;
        this.tabsController.setTabBarTranslate({ x: offset, y: 0 });
      });
    } else {
      this.dockOffset = offset;
      this.tabsController.setTabBarTranslate({ x: offset, y: 0 });
    }
  }

  private dockNavigation(side: number): void {
    this.dockSide = side;
    this.updateDockPosition(true);
  }

  private dockLeftSpace(): number {
    return Math.max(0, (this.shellWidth - this.floatingBarWidth) / 2 + this.dockOffset -
      FloatingTabBarTheme.DOCK_TOUCH_GAP);
  }

  private dockRightStart(): number {
    return (this.shellWidth + this.floatingBarWidth) / 2 + this.dockOffset +
      FloatingTabBarTheme.DOCK_TOUCH_GAP;
  }

  /** 点击意图由屏幕位置决定，热区只占当前原生栏外的留白。 */
  private dockTouchStart(side: number, blankSide: number): number {
    const regionStart: number = (side + 1) * this.shellWidth / FloatingTabBarTheme.DOCK_REGION_COUNT;
    return Math.max(regionStart, blankSide < 0 ? 0 : this.dockRightStart());
  }

  private dockTouchWidth(side: number, blankSide: number): number {
    const regionEnd: number = (side + 2) * this.shellWidth / FloatingTabBarTheme.DOCK_REGION_COUNT;
    const freeEnd: number = blankSide < 0 ? this.dockLeftSpace() : this.shellWidth;
    return Math.max(0, Math.min(regionEnd, freeEnd) - this.dockTouchStart(side, blankSide));
  }

  @Builder
  dockTouchArea(side: number, blankSide: number) {
    if (this.dockTouchWidth(side, blankSide) >= FloatingTabBarTheme.DOCK_MIN_TOUCH) {
      Button({ type: ButtonType.Normal }) { Row().width('100%').height('100%') }
        .id(`dockNavigation${side < 0 ? 'Left' : side > 0 ? 'Right' : 'Center'}${blankSide < 0 ? 'Before' : 'After'}`)
        .width(this.dockTouchWidth(side, blankSide))
        .height(this.floatingBarHeight)
        .position({ x: this.dockTouchStart(side, blankSide), y: this.floatingBarGlobalTop - this.shellTop })
        .backgroundColor(Color.Transparent)
        .stateEffect(false)
        .onClick(() => { this.dockNavigation(side); })
        .accessibilityText(side < 0 ? '将底部导航移到左侧' : side > 0 ? '将底部导航移到右侧' : '将底部导航移回中间')
    }
  }

  @Builder
  dockTouchAreas() {
    if (this.shellWidth >= FloatingTabBarTheme.DOCK_MIN_WIDTH && this.floatingBarWidth > 0) {
      this.dockTouchArea(-1, -1)
      this.dockTouchArea(-1, 1)
      this.dockTouchArea(0, -1)
      this.dockTouchArea(0, 1)
      this.dockTouchArea(1, -1)
      this.dockTouchArea(1, 1)
    }
  }

  /** 业务页返回、切换导航后同步公共概览；异常在服务内部隔离。 */
  private refreshWidgets(): void {
    const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
    WidgetService.refreshAll(context);
  }

  @Builder
  navIcon(index: number) {
    SymbolGlyph(index === 0 ? $r('sys.symbol.star_trophy') : index === 1 ? $r('sys.symbol.calendar') :
      $r('sys.symbol.person'))
      .fontSize(SpacingConstants.NAV_ICON_SIZE)
      .fontColor([this.currentTabIndex === index ? ColorConstants.PRIMARY : ColorConstants.TEXT_SUB])
      .width(SpacingConstants.NAV_ICON_SIZE)
      .height(SpacingConstants.NAV_ICON_SIZE)
  }
  @Builder
  tabBarBuilder(title: string, index: number) {
    Column({ space: 2 }) {
      this.navIcon(index)
      Text(title)
        .fontSize(FontConstants.FONT_SMALL)
        .fontColor(this.currentTabIndex === index ? ColorConstants.PRIMARY : ColorConstants.TEXT_WEAK)
        .fontWeight(this.currentTabIndex === index ? FontWeight.Medium : FontWeight.Normal)
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
  }

  private nativeTabStyle(icon: Resource, title: string): BottomTabBarStyle {
    const normal: SymbolGlyphModifier = new SymbolGlyphModifier(icon);
    normal.fontSize(FloatingTabBarTheme.ICON_SIZE).fontColor([this.tabUnselectedColor])
      .renderingStrategy(SymbolRenderingStrategy.SINGLE);
    const selected: SymbolGlyphModifier = new SymbolGlyphModifier(icon);
    selected.fontSize(FloatingTabBarTheme.ICON_SIZE).fontColor([this.tabSelectedColor])
      .renderingStrategy(SymbolRenderingStrategy.SINGLE);
    return new BottomTabBarStyle({ normal: normal, selected: selected }, title)
      .labelStyle({ selectedColor: this.tabSelectedColor, unselectedColor: this.tabUnselectedColor,
        font: { size: FloatingTabBarTheme.LABEL_SIZE } })
      .layoutMode(LayoutMode.VERTICAL);
  }

  @Builder
  floatingTabs() {
    Tabs({ barPosition: BarPosition.End, index: this.currentTabIndex,
      controller: this.tabsController, barModifier: this.floatingBarModifier }) {
      TabContent() {
        EventsPage({ refreshVersion: this.refreshVersion, bottomContentInset: FloatingTabBarTheme.CONTENT_INSET,
          isActive: this.currentTabIndex === 0 && this.routeReady && this.appForeground })
      }
      .height('100%')
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
      .tabBar(this.nativeTabStyle($r('sys.symbol.star_trophy'), '赛事'))
      TabContent() {
        OngoingPage({ refreshVersion: this.refreshVersion, bottomContentInset: FloatingTabBarTheme.CONTENT_INSET })
      }
      .height('100%')
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
      .tabBar(this.nativeTabStyle($r('sys.symbol.calendar'), '赛程'))
      TabContent() {
        MinePage({ refreshVersion: this.refreshVersion, bottomContentInset: FloatingTabBarTheme.CONTENT_INSET })
      }
      .height('100%')
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
      .tabBar(this.nativeTabStyle($r('sys.symbol.person'), '我的'))
    }
    .scrollable(false)
    .vertical(false)
    .onChange((index: number) => { this.switchTab(index); })
    .barFloatingStyle(this.floatingBarStyle)
    .barOverlap(true)
    .barBackgroundColor(Color.Transparent)
    .barBackgroundBlurStyle(BlurStyle.NONE)
    .barHeight(FloatingTabBarTheme.HEIGHT)
    .backgroundColor(ColorConstants.BG_PAGE)
    .width('100%')
    .height('100%')
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
    if (this.floatingBarStyle !== undefined) {
      this.floatingTabs()
      this.dockTouchAreas()
    } else {
      Tabs({ barPosition: BarPosition.End, index: this.currentTabIndex }) {
        TabContent() {
          EventsPage({ refreshVersion: this.refreshVersion,
            isActive: this.currentTabIndex === 0 && this.routeReady && this.appForeground })
        }
        .tabBar(this.tabBarBuilder('赛事', 0))

        TabContent() {
          OngoingPage({ refreshVersion: this.refreshVersion })
        }
        .tabBar(this.tabBarBuilder('赛程', 1))

        TabContent() {
          MinePage({ refreshVersion: this.refreshVersion })
        }
        .tabBar(this.tabBarBuilder('我的', 2))
      }
      .scrollable(false)
      .onChange((index: number) => {
        this.switchTab(index);
      })
      .barBackgroundColor(ColorConstants.GLASS)
      .barBackgroundBlurStyle(BlurStyle.Thick)
      .barHeight(SpacingConstants.TAB_BAR_HEIGHT)
      .divider({ strokeWidth: 1, color: ColorConstants.LINE, startMargin: 0, endMargin: 0 })
      .backgroundColor(ColorConstants.BG_PAGE)
      .width('100%')
      .height('100%')
    }
    }
    .width('100%')
    .height('100%')
    .onAreaChange((_oldArea: Area, newArea: Area): void => {
      this.shellTop = Number(newArea.globalPosition.y);
      const width: number = Number(newArea.width);
      if (width !== this.shellWidth) {
        this.shellWidth = width;
        this.updateDockPosition(false);
      }
    })
  }
}
