import { common } from '@kit.AbilityKit';
import { ColorConstants } from '../common/theme/ColorConstants';
import { FontConstants } from '../common/theme/FontConstants';
import { SpacingConstants } from '../common/theme/SpacingConstants';
import { AppConstants } from '../common/theme/AppConstants';
import { BreakpointSystem } from '../common/utils/BreakpointSystem';
import { EventsPage } from './EventsPage';
import { OngoingPage } from './OngoingPage';
import { RegistrationPage } from './RegistrationPage';
import { MinePage } from './MinePage';

/** 通知点击跳转参数：目前仅需要赛事 id。 */
class NotificationRouteParams {
  public eventId: number = 0;
}

/**
 * 首页容器：手机窄屏使用底部 Tab（赛事/赛程/报名/我的），
 * 平板/折叠屏宽屏切换为 SideBarContainer 侧边栏导航。
 */
@Entry
@Component
struct Index {
  @State currentTabIndex: number = 0;
  @State refreshVersion: number = 0;
  @State isWide: boolean = false;
  private isFirstPageShow: boolean = true;
  private breakpointSystem: BreakpointSystem = new BreakpointSystem();

  aboutToAppear(): void {
    const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
    this.breakpointSystem.register(context, (breakpoint: string): void => {
      this.isWide = this.breakpointSystem.isWideForLayout();
    });
    this.handleNotificationRoute();
  }

  aboutToDisappear(): void {
    this.breakpointSystem.unregister();
  }

  onPageShow(): void {
    if (!this.isFirstPageShow) {
      this.refreshVersion++;
    }
    this.isFirstPageShow = false;
    this.handleNotificationRoute();
  }

  /** 通知点击跳转：读取 EntryAbility 暂存的目标页并推入路由，跳转后清除。 */
  private handleNotificationRoute(): void {
    const targetPage: string = AppStorage.get<string>('notificationRoutePage') ?? '';
    if (targetPage === '') {
      return;
    }
    const eventId: number = AppStorage.get<number>('notificationRouteEventId') ?? 0;
    AppStorage.setOrCreate('notificationRoutePage', '');
    AppStorage.setOrCreate('notificationRouteEventId', 0);
    if (eventId > 0) {
      const params: NotificationRouteParams = new NotificationRouteParams();
      params.eventId = eventId;
      this.getUIContext().getRouter().pushUrl({ url: targetPage, params: params });
    }
  }

  private switchTab(index: number): void {
    if (this.currentTabIndex === index) {
      return;
    }
    this.currentTabIndex = index;
    this.refreshVersion++;
  }

  @Builder
  navIcon(index: number) {
    if (index === 0) {
      Image(this.currentTabIndex === index ? $r('app.media.nav_events_selected') : $r('app.media.nav_events'))
        .width(SpacingConstants.NAV_ICON_SIZE)
        .height(SpacingConstants.NAV_ICON_SIZE)
        .objectFit(ImageFit.Contain)
    } else if (index === 1) {
      Image(this.currentTabIndex === index ? $r('app.media.nav_schedule_selected') : $r('app.media.nav_schedule'))
        .width(SpacingConstants.NAV_ICON_SIZE)
        .height(SpacingConstants.NAV_ICON_SIZE)
        .objectFit(ImageFit.Contain)
    } else if (index === 2) {
      Image(this.currentTabIndex === index ? $r('app.media.nav_my_events_selected') : $r('app.media.nav_my_events'))
        .width(SpacingConstants.NAV_ICON_SIZE)
        .height(SpacingConstants.NAV_ICON_SIZE)
        .objectFit(ImageFit.Contain)
    } else {
      Image(this.currentTabIndex === index ? $r('app.media.nav_mine_selected') : $r('app.media.nav_mine'))
        .width(SpacingConstants.NAV_ICON_SIZE)
        .height(SpacingConstants.NAV_ICON_SIZE)
        .objectFit(ImageFit.Contain)
    }
  }

  @Builder
  tabContent() {
    if (this.currentTabIndex === 0) {
      EventsPage({ refreshVersion: this.refreshVersion })
    } else if (this.currentTabIndex === 1) {
      OngoingPage({ refreshVersion: this.refreshVersion })
    } else if (this.currentTabIndex === 2) {
      RegistrationPage({ refreshVersion: this.refreshVersion })
    } else {
      MinePage()
    }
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

  @Builder
  sidebarItem(title: string, index: number) {
    Row({ space: SpacingConstants.SPACE_CARD }) {
      this.navIcon(index)
      Text(title)
        .fontSize(FontConstants.FONT_BODY)
        .fontColor(this.currentTabIndex === index ? ColorConstants.PRIMARY : ColorConstants.TEXT_MAIN)
        .fontWeight(this.currentTabIndex === index ? FontWeight.Medium : FontWeight.Normal)
    }
    .width('100%')
    .height(SpacingConstants.HEIGHT_INPUT)
    .padding({
      left: SpacingConstants.SPACE_CARD_PADDING,
      right: SpacingConstants.SPACE_CARD_PADDING
    })
    .borderRadius(SpacingConstants.RADIUS_BUTTON)
    .backgroundColor(this.currentTabIndex === index ? ColorConstants.BG_PAGE : Color.Transparent)
    .onClick(() => {
      this.switchTab(index);
    })
  }

  @Builder
  sidebarContent() {
    Column({ space: SpacingConstants.SPACE_ITEM }) {
      Row({ space: SpacingConstants.SPACE_CARD }) {
        Text('体')
          .width(SpacingConstants.LOGO_SIZE)
          .height(SpacingConstants.LOGO_SIZE)
          .textAlign(TextAlign.Center)
          .fontSize(FontConstants.FONT_TITLE)
          .fontWeight(FontWeight.Bold)
          .fontColor(ColorConstants.TEXT_ON_PRIMARY)
          .backgroundColor(ColorConstants.PRIMARY)
          .borderRadius(SpacingConstants.RADIUS_LOGO)

        Text('校园体育')
          .fontSize(FontConstants.FONT_CARD_TITLE)
          .fontWeight(FontWeight.Bold)
          .fontColor(ColorConstants.TEXT_MAIN)
      }
      .width('100%')
      .padding({
        left: SpacingConstants.SPACE_CARD_PADDING,
        right: SpacingConstants.SPACE_CARD_PADDING,
        top: SpacingConstants.SPACE_GROUP,
        bottom: SpacingConstants.SPACE_GROUP
      })

      Divider()
        .color(ColorConstants.LINE)
        .margin({
          left: SpacingConstants.SPACE_CARD_PADDING,
          right: SpacingConstants.SPACE_CARD_PADDING,
          bottom: SpacingConstants.SPACE_CARD
        })

      this.sidebarItem('赛事', 0)
      this.sidebarItem('赛程', 1)
      this.sidebarItem('我的赛事', 2)
      this.sidebarItem('我的', 3)

      Blank()

      Text(AppConstants.VERSION)
        .fontSize(FontConstants.FONT_SMALL)
        .fontColor(ColorConstants.TEXT_WEAK)
        .margin({ bottom: SpacingConstants.SPACE_CARD })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(ColorConstants.BG_CARD)
  }

  @Builder
  wideLayout() {
    SideBarContainer(SideBarContainerType.Embed) {
      this.sidebarContent()

      Column() {
        this.tabContent()
      }
      .width('100%')
      .height('100%')
      .backgroundColor(ColorConstants.BG_PAGE)
    }
    .showSideBar(true)
    .showControlButton(false)
    .sideBarWidth(SpacingConstants.SIDEBAR_WIDTH)
    .minSideBarWidth(160)
    .maxSideBarWidth(240)
    .divider({
      strokeWidth: SpacingConstants.LINE_WIDTH,
      color: ColorConstants.LINE
    })
    .width('100%')
    .height('100%')
  }

  build() {
    if (this.isWide) {
      this.wideLayout()
    } else {
      Tabs({ barPosition: BarPosition.End, index: this.currentTabIndex }) {
        TabContent() {
          EventsPage({ refreshVersion: this.refreshVersion })
        }
        .tabBar(this.tabBarBuilder('赛事', 0))

        TabContent() {
          OngoingPage({ refreshVersion: this.refreshVersion })
        }
        .tabBar(this.tabBarBuilder('赛程', 1))

        TabContent() {
          RegistrationPage({ refreshVersion: this.refreshVersion })
        }
        .tabBar(this.tabBarBuilder('我的赛事', 2))

        TabContent() {
          MinePage()
        }
        .tabBar(this.tabBarBuilder('我的', 3))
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
}
