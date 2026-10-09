import { AppSurface } from '../common/theme/AppSurface';
import { SurfaceModifier } from '../common/theme/SurfaceModifier';
import { AppPageHeader } from '../common/components/AppPageHeader';
import { EventCoverImage } from '../common/components/EventCoverImage';
import { SchoolBadge } from '../common/components/SchoolBadge';
import { EventCoverTheme } from '../common/theme/EventCoverTheme';
import { EventDetailTheme } from '../common/theme/EventDetailTheme';
import { common } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { EmptyState } from '../common/components/EmptyState';
import { LoadingView } from '../common/components/LoadingView';
import { ColorConstants } from '../common/theme/ColorConstants';
import { FontConstants } from '../common/theme/FontConstants';
import { SpacingConstants } from '../common/theme/SpacingConstants';
import { Logger } from '../common/utils/Logger';
import { EventDisplayUtil } from '../common/utils/EventDisplayUtil';
import { EventPresentation } from '../common/utils/EventPresentation';
import { SportFormatPolicy } from '../common/utils/SportFormatPolicy';
import { SportVisualTheme } from '../common/theme/SportVisualTheme';
import { SportMatchTheme } from '../common/theme/SportMatchTheme';
import { SoloDuelRegistrationService } from '../service/SoloDuelRegistrationService';
import { RegistrationEligibility } from '../common/utils/RegistrationEligibility';
import { Event } from '../model/Event';
import { EventItem } from '../model/EventItem';
import { EventAnnouncement } from '../model/EventAnnouncement';
import { AnnouncementService } from '../service/AnnouncementService';
import { AuthService } from '../service/AuthService';
import { EventService } from '../service/EventService';
import { FollowedEventService } from '../service/FollowedEventService';
import { EventEngagementService, EventEngagementStats } from '../service/EventEngagementService';
import { WidgetService } from '../service/WidgetService';
import { NativeShareService } from '../service/NativeShareService';
import { ItemRegisterState, RegistrationService, TeamOption } from '../service/RegistrationService';

const DETAIL_TAG: string = 'EventDetailPage';
const TEAM_MODE_CHOOSE: string = 'choose';
const TEAM_MODE_CREATE: string = 'create';
const TEAM_MODE_JOIN: string = 'join';

/**
 * 赛事详情页：顶部信息 + 关键信息卡 + 项目列表 + 底部报名入口（模块 3 已接真实逻辑）。
 * 个人项目直接报名；团体项目弹出“创建队伍/加入队伍”弹层。
 * 已报名/名额满/截止等状态下按钮置灰并显示对应文案。
 */
@Entry
@Component
struct EventDetailPage {
  private moreSurface: SurfaceModifier = new SurfaceModifier('control', true);
  private toolbarSurface: SurfaceModifier = new SurfaceModifier('toolbar');
  private nativeMediumSheetOptions: SheetOptions = AppSurface.sheetOptions(SheetSize.MEDIUM);
  private pageTitleOptions: NavigationTitleOptions = AppSurface.titleOptions();
  @State eventId: number = 0;
  @State event: Event | null = null;
  @State items: Array<EventItem> = [];
  @State isLoading: boolean = true;
  @State loadError: boolean = false;
  @State isWide: boolean = false;
  @State heroCoverWidth: number = 0;
  @State heroInformationHeight: number = 0;
  @State currentUserId: number = 0;
  @State selectedItemId: number = 0;
  @State registerStates: Array<ItemRegisterState> = [];
  @State isRegistering: boolean = false;
  @State isSharing: boolean = false;
  @State isFollowing: boolean = false;
  @State isFollowBusy: boolean = false;
  @State isFollowLoaded: boolean = false;
  @State engagement: EventEngagementStats = new EventEngagementStats();
  @State isEngagementLoaded: boolean = false;
  @State eventWidgetCount: number = 0;
  @State isOpeningEventWidget: boolean = false;
  @StorageProp('eventFollowVersion') @Watch('onFollowVersionChange') eventFollowVersion: number = 0;
  private followLoadVersion: number = 0;
  private engagementLoadVersion: number = 0;
  private hasRecordedView: boolean = false;
  private isPageVisible: boolean = false;
  private awaitingWidgetManager: boolean = false;
  private widgetManagerLostFocus: boolean = false;
  private observedWindow: window.Window | undefined = undefined;
  private windowEventHandler: (event: window.WindowEventType) => void = (event: window.WindowEventType): void => {
    if (!this.awaitingWidgetManager) {
      return;
    }
    if (event === window.WindowEventType.WINDOW_INACTIVE || event === window.WindowEventType.WINDOW_HIDDEN) {
      this.widgetManagerLostFocus = true;
    } else if (event === window.WindowEventType.WINDOW_ACTIVE && this.widgetManagerLostFocus) {
      this.finishWidgetManager();
    }
  };

  @State announcements: Array<EventAnnouncement> = [];
  @State isAnnouncementLoading: boolean = false;
  @State announcementLoadError: boolean = false;
  @State announcementVersion: number = 0;
  @State selectedAnnouncement: EventAnnouncement | null = null;
  @State showAnnouncementDetail: boolean = false;

  @State showTeamSheet: boolean = false;
  @State teamMode: string = TEAM_MODE_CHOOSE;
  @State teamNameInput: string = '';
  @State teamOptions: Array<TeamOption> = [];
  @State teamError: string = '';
  @State isTeamSubmitting: boolean = false;

  aboutToAppear(): void {
    this.isPageVisible = true;
    this.readEventIdFromParams();
    this.loadPageData();
    this.loadAnnouncements();
    const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
    this.observeWindow(context);
  }

  aboutToDisappear(): void {
    this.isPageVisible = false;
    this.followLoadVersion++;
    this.engagementLoadVersion++;
    if (this.observedWindow !== undefined) {
      try {
        this.observedWindow.off('windowEvent', this.windowEventHandler);
      } catch (err) {
        Logger.warn(DETAIL_TAG, `Remove window observer failed: ${JSON.stringify(err)}`);
      }
      this.observedWindow = undefined;
    }
    if (this.awaitingWidgetManager) {
      WidgetService.clearPendingEvent(this.getUIContext().getHostContext() as common.UIAbilityContext, this.eventId);
    }
  }

  onPageShow(): void {
    if (this.event !== null) {
      this.loadEngagement();
      this.refreshEventWidgetCount();
    }
    if (this.awaitingWidgetManager && this.widgetManagerLostFocus) {
      this.finishWidgetManager();
    }
  }

  private async observeWindow(context: common.UIAbilityContext): Promise<void> {
    try {
      const mainWindow: window.Window = await window.getLastWindow(context);
      if (this.isPageVisible) {
        this.observedWindow = mainWindow;
        mainWindow.on('windowEvent', this.windowEventHandler);
      }
    } catch (err) {
      Logger.warn(DETAIL_TAG, `Observe widget manager return failed: ${JSON.stringify(err)}`);
    }
  }

  private readEventIdFromParams(): void {
    const params: Record<string, Object> = this.getUIContext().getRouter().getParams() as Record<string, Object>;
    const eventIdValue: Object | undefined = params['eventId'];
    if (typeof eventIdValue === 'number') {
      this.eventId = eventIdValue;
    }
  }

  private async loadPageData(): Promise<void> {
    this.isLoading = true;
    this.loadError = false;
    try {
      const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      this.event = await EventService.getEventDetail(context, this.eventId);
      this.items = await EventService.getItemsByEvent(context, this.eventId);
      const user = await AuthService.getCurrentUser(context);
      this.currentUserId = user === null ? 0 : user.id;
      if (this.items.length > 0) {
        this.selectedItemId = this.items[0].id;
      }
      await this.loadRegisterStates();
      await this.loadFollowState();
      if (this.event !== null) {
        this.loadEngagement(true);
        this.refreshEventWidgetCount();
      }
    } catch (err) {
      Logger.error(DETAIL_TAG, `Load event detail failed: ${JSON.stringify(err)}`);
      this.loadError = true;
    } finally {
      this.isLoading = false;
    }
  }

  private async loadRegisterStates(): Promise<void> {
    this.registerStates = [];
    if (this.currentUserId === 0) {
      return;
    }
    try {
      const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      for (const item of this.items) {
        const state: ItemRegisterState = await RegistrationService.getItemRegisterState(context, item.id,
          this.currentUserId);
        this.registerStates.push(state);
      }
    } catch (err) {
      Logger.error(DETAIL_TAG, `Load register states failed: ${JSON.stringify(err)}`);
    }
  }

  private onFollowVersionChange(): void {
    if (this.isPageVisible && this.eventId > 0 && this.currentUserId > 0) {
      this.loadFollowState();
      this.loadEngagement();
    }
  }

  private async loadEngagement(recordView: boolean = false): Promise<void> {
    if (this.event === null || !this.isPageVisible) {
      return;
    }
    const version: number = ++this.engagementLoadVersion;
    const shouldRecord: boolean = recordView && !this.hasRecordedView;
    if (shouldRecord) {
      this.hasRecordedView = true;
    }
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const stats: EventEngagementStats = shouldRecord ?
        await EventEngagementService.recordView(context, this.eventId) :
        await EventEngagementService.getStats(context, this.eventId);
      if (this.isPageVisible && version === this.engagementLoadVersion) {
        this.engagement = stats;
        this.isEngagementLoaded = true;
      }
    } catch (err) {
      Logger.warn(DETAIL_TAG, `Read event engagement failed: ${JSON.stringify(err)}`);
    }
  }

  private async refreshEventWidgetCount(): Promise<void> {
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const count: number = await WidgetService.getEventWidgetCount(context, this.eventId);
      if (this.isPageVisible) {
        this.eventWidgetCount = count;
      }
    } catch (err) {
      Logger.warn(DETAIL_TAG, `Read event widget count failed: ${JSON.stringify(err)}`);
    }
  }

  private async openEventWidget(): Promise<void> {
    if (this.isOpeningEventWidget || this.event === null) {
      return;
    }
    this.isOpeningEventWidget = true;
    this.awaitingWidgetManager = true;
    this.widgetManagerLostFocus = false;
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const message: string = await WidgetService.openEventManager(context, this.eventId);
      this.getUIContext().getPromptAction().showToast({ message: message });
    } catch (err) {
      this.awaitingWidgetManager = false;
      WidgetService.clearPendingEvent(this.getUIContext().getHostContext() as common.UIAbilityContext, this.eventId);
      this.getUIContext().getPromptAction().showToast({ message: '暂时无法打开桌面卡片，请稍后重试' });
      Logger.warn(DETAIL_TAG, `Open event widget failed: ${JSON.stringify(err)}`);
    } finally {
      this.isOpeningEventWidget = false;
    }
  }

  private async finishWidgetManager(): Promise<void> {
    this.awaitingWidgetManager = false;
    this.widgetManagerLostFocus = false;
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
    await this.refreshEventWidgetCount();
    WidgetService.clearPendingEvent(context, this.eventId);
  }

  private async loadFollowState(): Promise<void> {
    const version: number = ++this.followLoadVersion;
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const following: boolean = await FollowedEventService.isFollowing(context, this.eventId);
      if (version === this.followLoadVersion) {
        this.isFollowing = following;
        this.isFollowLoaded = true;
      }
    } catch (err) {
      if (version === this.followLoadVersion) {
        this.isFollowLoaded = false;
      }
      Logger.error(DETAIL_TAG, `Load followed event failed: ${JSON.stringify(err)}`);
    }
  }

  private async toggleEventFollow(): Promise<void> {
    if (this.isFollowBusy || this.event === null || this.currentUserId === 0) {
      return;
    }
    this.isFollowBusy = true;
    try {
      if (!this.isFollowLoaded) {
        await this.loadFollowState();
        if (!this.isFollowLoaded) {
          this.getUIContext().getPromptAction().showToast({ message: '关注状态读取失败，请稍后重试' });
        }
        return;
      }
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const result = await FollowedEventService.setFollowing(context, this.eventId, !this.isFollowing);
      this.getUIContext().getPromptAction().showToast({ message: result.message });
      if (result.success) {
        await this.loadFollowState();
      }
    } catch (err) {
      Logger.error(DETAIL_TAG, `Follow event failed: ${JSON.stringify(err)}`);
      this.getUIContext().getPromptAction().showToast({ message: '关注更新失败，请重试' });
    } finally {
      this.isFollowBusy = false;
    }
  }

  /**
   * 独立加载公告：失败不影响赛事主体内容，卡片内提供重试。
   */
  private async loadAnnouncements(): Promise<void> {
    this.isAnnouncementLoading = true;
    this.announcementLoadError = false;
    try {
      const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      this.announcements = await AnnouncementService.getAnnouncementsByEvent(context, this.eventId);
      this.announcementVersion++;
    } catch (err) {
      Logger.error(DETAIL_TAG, `Load announcements failed: ${JSON.stringify(err)}`);
      this.announcementLoadError = true;
    } finally {
      this.isAnnouncementLoading = false;
    }
  }

  private selectedItem(): EventItem | null {
    for (const item of this.items) {
      if (item.id === this.selectedItemId) {
        return item;
      }
    }
    return null;
  }

  private getStateForItem(itemId: number): ItemRegisterState | null {
    for (const state of this.registerStates) {
      if (state.itemId === itemId) {
        return state;
      }
    }
    return null;
  }

  private getItemStateHint(itemId: number): string {
    const state: ItemRegisterState | null = this.getStateForItem(itemId);
    return state === null ? '' : state.buttonText;
  }

  private getItemActionText(itemId: number): string {
    const hint: string = this.getItemStateHint(itemId);
    return hint === '' ? '加载中…' : hint;
  }

  private getItemActionEnabled(itemId: number): boolean {
    if (this.currentUserId === 0 || this.isRegistering) {
      return false;
    }
    const state: ItemRegisterState | null = this.getStateForItem(itemId);
    return state !== null && state.canRegister;
  }

  private selectedState(): ItemRegisterState | null {
    return this.getStateForItem(this.selectedItemId);
  }

  private getRegisterButtonText(): string {
    if (this.currentUserId === 0) {
      return '请先登录';
    }
    const state: ItemRegisterState | null = this.selectedState();
    return state === null ? '加载中…' : state.buttonText;
  }

  private getRegisterButtonEnabled(): boolean {
    if (this.currentUserId === 0 || this.isRegistering) {
      return false;
    }
    const state: ItemRegisterState | null = this.selectedState();
    return state !== null && state.canRegister;
  }

  private getRegistrationReason(): string {
    const state: ItemRegisterState | null = this.selectedState();
    return state === null ? '' : state.reason;
  }

  private goBack(): void {
    this.getUIContext().getRouter().back();
  }

  private async handleShare(): Promise<void> {
    if (this.isSharing || this.event === null) {
      return;
    }
    this.isSharing = true;
    try {
      const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const message: string = await NativeShareService.shareEvent(context, this.eventId);
      if (message !== '') {
        this.getUIContext().getPromptAction().showToast({ message });
      }
    } finally {
      this.isSharing = false;
    }
  }

  private handleRegisterClick(): void {
    if (this.currentUserId === 0) {
      this.getUIContext().getPromptAction().showToast({ message: '请先登录' });
      return;
    }
    const item: EventItem | null = this.selectedItem();
    if (item === null) {
      return;
    }
    if (item.type === EventItem.TYPE_TEAM && !SportFormatPolicy.isSoloDuel(item)) {
      this.openTeamSheet();
      return;
    }
    this.submitIndividualRegistration();
  }

  private async submitIndividualRegistration(): Promise<void> {
    const item: EventItem | null = this.selectedItem();
    if (item === null) {
      return;
    }
    this.isRegistering = true;
    try {
      const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const result = SportFormatPolicy.isSoloDuel(item) ?
        await SoloDuelRegistrationService.register(context, item.id, this.currentUserId) :
        await RegistrationService.registerIndividual(context, item.id, this.currentUserId);
      this.getUIContext().getPromptAction().showToast({ message: result.message });
      if (result.success) {
        await this.loadRegisterStates();
      }
    } catch (err) {
      Logger.error(DETAIL_TAG, `Individual register failed: ${JSON.stringify(err)}`);
      this.getUIContext().getPromptAction().showToast({ message: '报名失败，请稍后重试' });
    } finally {
      this.isRegistering = false;
    }
  }

  private async openTeamSheet(): Promise<void> {
    this.teamMode = TEAM_MODE_CHOOSE;
    this.teamNameInput = '';
    this.teamError = '';
    const item: EventItem | null = this.selectedItem();
    if (item === null) {
      return;
    }
    try {
      const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      this.teamOptions = await RegistrationService.getTeamsForItem(context, item.id, this.currentUserId);
      this.showTeamSheet = true;
    } catch (err) {
      Logger.error(DETAIL_TAG, `Load teams failed: ${JSON.stringify(err)}`);
      this.getUIContext().getPromptAction().showToast({ message: '加载队伍失败，请重试' });
    }
  }

  private switchTeamMode(mode: string): void {
    this.teamMode = mode;
    this.teamError = '';
  }

  private async submitCreateTeam(): Promise<void> {
    const item: EventItem | null = this.selectedItem();
    if (item === null) {
      return;
    }
    if (this.teamNameInput.trim() === '') {
      this.teamError = '请输入队名';
      return;
    }
    this.isTeamSubmitting = true;
    this.teamError = '';
    try {
      const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const result = await RegistrationService.createTeam(context, item.id, this.currentUserId, this.teamNameInput);
      this.getUIContext().getPromptAction().showToast({ message: result.message });
      if (result.success) {
        this.showTeamSheet = false;
        await this.loadRegisterStates();
      } else {
        this.teamError = result.message;
      }
    } catch (err) {
      Logger.error(DETAIL_TAG, `Create team failed: ${JSON.stringify(err)}`);
      this.teamError = '创建队伍失败，请稍后重试';
    } finally {
      this.isTeamSubmitting = false;
    }
  }

  private async submitJoinTeam(teamId: number): Promise<void> {
    if (this.isTeamSubmitting) {
      return;
    }
    this.isTeamSubmitting = true;
    this.teamError = '';
    try {
      const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const result = await RegistrationService.joinTeam(context, teamId, this.currentUserId);
      this.getUIContext().getPromptAction().showToast({ message: result.message });
      if (result.success) {
        this.showTeamSheet = false;
        await this.loadRegisterStates();
      } else {
        this.teamError = result.message;
      }
    } catch (err) {
      Logger.error(DETAIL_TAG, `Join team failed: ${JSON.stringify(err)}`);
      this.teamError = '加入队伍失败，请稍后重试';
    } finally {
      this.isTeamSubmitting = false;
    }
  }

  @Builder
  header() {
    AppPageHeader({
      title: '赛事详情',
      onBack: (): void => { this.goBack(); },
      trailing: () => { this.moreButton(); }
    })
  }

  @Builder
  moreButton() {
    Button({ type: ButtonType.Circle }) {
      SymbolGlyph($r('sys.symbol.more'))
        .fontSize(AppSurface.ICON_SIZE)
        .fontColor([ColorConstants.TEXT_MAIN])
    }
    .width(AppSurface.BACK_SIZE)
    .height(AppSurface.BACK_SIZE)
    .attributeModifier(this.moreSurface)
    .accessibilityText('更多赛事操作')
    .enabled(this.event !== null && !this.isOpeningEventWidget)
    .onClick(() => { this.refreshEventWidgetCount(); })
    .bindMenu(this.eventMenu, { placement: Placement.BottomRight })
  }

  @Builder
  eventMenu() {
    Menu() {
      MenuItem({ content: '添加桌面卡片',
        labelInfo: this.eventWidgetCount > 0 ? `已添加 ${this.eventWidgetCount} 张` : '' })
        .enabled(!this.isOpeningEventWidget && this.event !== null)
        .onClick(() => { this.openEventWidget(); })
    }
  }

  private detailCoverRatio(): number {
    if (!this.isWide) {
      return EventDetailTheme.PHONE_COVER_RATIO;
    }
    return this.heroCoverWidth > 0 && this.heroInformationHeight > 0 ?
      this.heroCoverWidth / this.heroInformationHeight : EventDetailTheme.WIDE_COVER_RATIO;
  }

  @Builder
  eventCover(event: Event) {
    Stack({ alignContent: Alignment.BottomEnd }) {
      EventCoverImage({
        coverKey: event.coverKey,
        sport: EventPresentation.sportKind(event, this.items),
        eventId: event.id,
        ratio: this.detailCoverRatio()
      })
      if (EventCoverTheme.isPhoto(event.coverKey, EventPresentation.sportKind(event, this.items), event.id)) {
        Text('示意封面')
          .fontSize(EventDetailTheme.COVER_NOTE_SIZE)
          .fontColor(ColorConstants.TEXT_ON_PRIMARY)
          .padding({ left: SpacingConstants.SPACE_ITEM, right: SpacingConstants.SPACE_ITEM,
            top: EventDetailTheme.COVER_NOTE_PADDING, bottom: EventDetailTheme.COVER_NOTE_PADDING })
          .backgroundColor(EventDetailTheme.COVER_NOTE_BACKGROUND)
          .borderRadius(SpacingConstants.RADIUS_CAPSULE)
          .margin(SpacingConstants.SPACE_CARD)
      }
    }
    .width('100%')
    .clip(true)
    .onAreaChange((_oldArea: Area, area: Area): void => {
      const width: number = Number(area.width);
      if (width > 0 && this.heroCoverWidth !== width) {
        this.heroCoverWidth = width;
      }
    })
    .accessibilityText(`${EventPresentation.displayName(event)}赛事封面`)
  }

  @Builder
  heroInformation(event: Event) {
    Column({ space: EventDetailTheme.HERO_GAP }) {
      Row({ space: SpacingConstants.SPACE_ITEM }) {
        Image(SportVisualTheme.icon(EventPresentation.sportKind(event, this.items)))
          .width(EventDetailTheme.SPORT_ICON)
          .height(EventDetailTheme.SPORT_ICON)
          .supportSvg2(true)
          .colorFilter(SportVisualTheme.tint(ColorConstants.PRIMARY))
        Text(EventPresentation.sportLabel(EventPresentation.sportKind(event, this.items)))
          .fontSize(FontConstants.FONT_AUX)
          .fontColor(ColorConstants.TEXT_SUB)
          .layoutWeight(1)
        Text(EventDisplayUtil.getStatusLabel(event.status))
          .fontSize(FontConstants.FONT_SMALL)
          .fontColor(EventDisplayUtil.getStatusColor(event.status))
          .fontWeight(FontWeight.Medium)
      }
      .width('100%')

      Text(EventPresentation.displayName(event))
        .fontSize(this.isWide ? EventDetailTheme.TITLE_WIDE : EventDetailTheme.TITLE_PHONE)
        .fontWeight(FontWeight.Bold)
        .fontColor(ColorConstants.TEXT_MAIN)
        .maxLines(3)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')

      Row({ space: SpacingConstants.SPACE_ITEM }) {
        SchoolBadge({ school: event.hostSchool, badgeSize: EventDetailTheme.SCHOOL_BADGE_SIZE })
          .flexShrink(0)
          .accessibilityLevel('no')
        Text((event.hostSchool.trim() === '' ? '主办学校待确认' : event.hostSchool) +
          (event.isInterSchool ? ' · 校际赛事' : ' · 校园赛事'))
          .fontSize(FontConstants.FONT_AUX)
          .fontColor(ColorConstants.TEXT_SUB)
          .layoutWeight(1)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .width('100%')

      if (this.isEngagementLoaded) {
        Text(`${this.engagement.viewCount} 次浏览 · ${this.engagement.followerCount} 人关注` +
          (this.engagement.hasDemoBaseline ? ' · 含演示数据' : EventPresentation.isDemo(event) ? ' · 演示赛事' : ''))
          .fontSize(FontConstants.FONT_SMALL)
          .fontColor(ColorConstants.TEXT_WEAK)
          .width('100%')
      }

      Row({ space: SpacingConstants.SPACE_ITEM }) {
        Button(this.isFollowBusy ? '处理中…' : !this.isFollowLoaded ? '重试关注状态' :
          this.isFollowing ? '已关注' : '关注比赛')
          .buttonStyle(ButtonStyleMode.NORMAL)
          .height(SpacingConstants.HEIGHT_BUTTON)
          .fontSize(FontConstants.FONT_AUX)
          .fontColor(ColorConstants.PRIMARY)
          .backgroundColor(ColorConstants.BG_SECONDARY)
          .borderRadius(SpacingConstants.RADIUS_CAPSULE)
          .layoutWeight(1)
          .enabled(!this.isFollowBusy && this.currentUserId > 0)
          .accessibilityText(this.isFollowing ? '已关注，点击取消关注比赛' : '关注比赛，保存到我的关注')
          .onClick(() => { this.toggleEventFollow(); })

        Button(this.isSharing ? '打开中…' : '分享赛事')
          .buttonStyle(ButtonStyleMode.NORMAL)
          .height(SpacingConstants.HEIGHT_BUTTON)
          .fontSize(FontConstants.FONT_AUX)
          .fontColor(ColorConstants.TEXT_MAIN)
          .backgroundColor(ColorConstants.BG_SECONDARY)
          .borderRadius(SpacingConstants.RADIUS_CAPSULE)
          .layoutWeight(1)
          .enabled(!this.isSharing)
          .onClick(() => { this.handleShare(); })
      }
      .width('100%')
    }
    .width('100%')
    .padding(EventDetailTheme.HERO_PADDING)
    .alignItems(HorizontalAlign.Start)
    .onAreaChange((_oldArea: Area, area: Area): void => {
      const height: number = Number(area.height);
      if (height > 0 && this.heroInformationHeight !== height) {
        this.heroInformationHeight = height;
      }
    })
  }

  @Builder
  infoCard(event: Event) {
    GridRow({ columns: 12 }) {
      GridCol({ span: this.isWide ? 5 : 12 }) {
        this.eventCover(event)
      }
      GridCol({ span: this.isWide ? 7 : 12 }) {
        this.heroInformation(event)
      }
    }
    .width('100%')
    .backgroundColor(ColorConstants.BG_CARD)
    .borderRadius(SpacingConstants.RADIUS_CARD)
    .clip(true)
  }

  @Builder
  infoRow(label: string, value: string) {
    Row() {
      Text(label)
        .fontSize(FontConstants.FONT_BODY)
        .fontColor(ColorConstants.TEXT_WEAK)
        .width(SpacingConstants.LABEL_WIDTH)
      Text(value)
        .fontSize(FontConstants.FONT_BODY)
        .fontColor(ColorConstants.TEXT_MAIN)
        .maxLines(3)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
  }

  @Builder
  dateSummary(event: Event) {
    Row({ space: SpacingConstants.SPACE_CARD }) {
      Column({ space: SpacingConstants.SPACE_ITEM }) {
        Text('比赛日期')
          .fontSize(FontConstants.FONT_SMALL)
          .fontColor(ColorConstants.TEXT_WEAK)
        Text(EventPresentation.dateRange(event))
          .fontSize(EventDetailTheme.DATE_TITLE)
          .fontWeight(FontWeight.Medium)
          .fontColor(ColorConstants.TEXT_MAIN)
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
      Column({ space: SpacingConstants.SPACE_ITEM }) {
        Text(event.status === Event.STATUS_REGISTERING ? '报名安排' : '当前状态')
          .fontSize(FontConstants.FONT_SMALL)
          .fontColor(ColorConstants.TEXT_WEAK)
        Text(EventPresentation.deadlineLabel(event))
          .fontSize(FontConstants.FONT_AUX)
          .fontWeight(FontWeight.Medium)
          .fontColor(ColorConstants.PRIMARY)
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
    .padding(SpacingConstants.SPACE_CARD_PADDING)
    .backgroundColor(ColorConstants.BG_SECONDARY)
    .borderRadius(SpacingConstants.RADIUS_BUTTON)
  }

  @Builder
  keyInfoCard(event: Event) {
    Column({ space: SpacingConstants.SPACE_CARD }) {
      Text('赛事信息')
        .fontSize(FontConstants.FONT_CARD_TITLE)
        .fontWeight(FontWeight.Medium)
        .fontColor(ColorConstants.TEXT_MAIN)
        .width('100%')

      this.dateSummary(event)
      this.infoRow('开始时间', event.startTime === '' ? '未设置' : event.startTime)
      this.infoRow('主办学校', event.hostSchool.trim() === '' ? '待确认' : event.hostSchool)
      this.infoRow('赛事类型', event.isInterSchool ? '校际赛事' : '校园赛事')
      this.infoRow('参赛范围', RegistrationEligibility.scopeLabel(event))
      this.infoRow('结束时间', event.endTime === '' ? '未设置' : event.endTime)
      this.infoRow('报名截止', event.registerDeadline === '' ? '未设置' : event.registerDeadline)
      this.infoRow('性别组', event.genderGroup === '' ? '未设置' : event.genderGroup)
    }
    .width('100%')
    .padding(SpacingConstants.SPACE_CARD_PADDING)
    .backgroundColor(ColorConstants.BG_CARD)
    .borderRadius(SpacingConstants.RADIUS_CARD)
  }

  @Builder
  introductionCard(event: Event) {
    Column({ space: SpacingConstants.SPACE_CARD }) {
      if (event.description !== '') {
        Text('关于比赛')
          .fontSize(FontConstants.FONT_CARD_TITLE)
          .fontWeight(FontWeight.Medium)
          .fontColor(ColorConstants.TEXT_MAIN)
        Text(EventPresentation.displayDescription(event))
          .fontSize(FontConstants.FONT_BODY)
          .fontColor(ColorConstants.TEXT_SUB)
          .width('100%')
      }
      if (event.rule !== '') {
        Text('比赛规则')
          .fontSize(FontConstants.FONT_CARD_TITLE)
          .fontWeight(FontWeight.Medium)
          .fontColor(ColorConstants.TEXT_MAIN)
        Text(event.rule)
          .fontSize(FontConstants.FONT_BODY)
          .fontColor(ColorConstants.TEXT_SUB)
          .width('100%')
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(SpacingConstants.SPACE_CARD_PADDING)
    .backgroundColor(ColorConstants.BG_CARD)
    .borderRadius(SpacingConstants.RADIUS_CARD)
  }

  @Builder
  itemRow(item: EventItem) {
    Row() {
      Column({ space: SpacingConstants.SPACE_ITEM }) {
        Row({ space: SpacingConstants.SPACE_ITEM }) {
          Image(SportVisualTheme.icon(SportFormatPolicy.kind(item)))
            .width(SportMatchTheme.SPORT_ICON)
            .height(SportMatchTheme.SPORT_ICON)
            .supportSvg2(true)
            .colorFilter(SportVisualTheme.tint(ColorConstants.PRIMARY))
          Text(item.name)
          .fontSize(FontConstants.FONT_BODY)
          .fontWeight(FontWeight.Medium)
          .fontColor(ColorConstants.TEXT_MAIN)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        }
        .width('100%')
        if (item.formatCode !== '' && SportFormatPolicy.label(item) !== item.name) {
          Text(SportFormatPolicy.label(item))
            .fontSize(FontConstants.FONT_AUX)
            .fontColor(ColorConstants.PRIMARY)
            .width('100%')
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        Text(EventDisplayUtil.getItemLimitText(item))
          .fontSize(FontConstants.FONT_AUX)
          .fontColor(ColorConstants.TEXT_SUB)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      Column({ space: SpacingConstants.SPACE_ITEM }) {
        Text(SportFormatPolicy.isSoloDuel(item) ? '个人对阵' : EventDisplayUtil.getItemTypeLabel(item.type))
          .fontSize(FontConstants.FONT_SMALL)
          .fontColor(EventDisplayUtil.getItemTypeLabel(item.type) === '团体项目'
            ? ColorConstants.SUCCESS : ColorConstants.PRIMARY)
          .height(SpacingConstants.HEIGHT_TAG)
          .padding({
            left: SpacingConstants.SPACE_ITEM,
            right: SpacingConstants.SPACE_ITEM
          })
          .backgroundColor(ColorConstants.BG_PAGE)
          .borderRadius(SpacingConstants.RADIUS_BUTTON)

        Button(this.getItemActionText(item.id))
          .height(SpacingConstants.HEIGHT_FILTER + SpacingConstants.SPACE_ITEM)
          .fontSize(FontConstants.FONT_AUX)
          .fontColor(this.getItemActionEnabled(item.id) ? ColorConstants.TEXT_ON_PRIMARY : ColorConstants.TEXT_WEAK)
          .backgroundColor(this.getItemActionEnabled(item.id) ? ColorConstants.PRIMARY : ColorConstants.BG_PAGE)
          .borderRadius(SpacingConstants.RADIUS_CAPSULE)
          .padding({
            left: SpacingConstants.SPACE_ITEM,
            right: SpacingConstants.SPACE_ITEM
          })
          .enabled(this.getItemActionEnabled(item.id))
          .onClick(() => {
            this.selectedItemId = item.id;
            this.handleRegisterClick();
          })
      }
      .alignItems(HorizontalAlign.End)
    }
    .width('100%')
    .padding(SpacingConstants.SPACE_CARD_PADDING)
    .backgroundColor(this.selectedItemId === item.id ? ColorConstants.BG_PAGE : ColorConstants.BG_CARD)
    .border({
      width: SpacingConstants.LINE_WIDTH,
      color: this.selectedItemId === item.id ? ColorConstants.PRIMARY : ColorConstants.LINE
    })
    .borderRadius(SpacingConstants.RADIUS_BUTTON)
    .onClick(() => {
      this.selectedItemId = item.id;
    })
  }

  @Builder
  itemsCard() {
    Column({ space: SpacingConstants.SPACE_CARD }) {
      Text('比赛项目')
        .fontSize(FontConstants.FONT_CARD_TITLE)
        .fontWeight(FontWeight.Medium)
        .fontColor(ColorConstants.TEXT_MAIN)
        .width('100%')

      if (this.items.length === 0) {
        Text('暂未设置比赛项目')
          .fontSize(FontConstants.FONT_BODY)
          .fontColor(ColorConstants.TEXT_WEAK)
          .width('100%')
          .padding({ top: SpacingConstants.SPACE_ITEM, bottom: SpacingConstants.SPACE_ITEM })
      } else {
        ForEach(this.items, (item: EventItem) => {
          this.itemRow(item)
        }, (item: EventItem) => item.id.toString())
      }
    }
    .width('100%')
    .padding(SpacingConstants.SPACE_CARD_PADDING)
    .backgroundColor(ColorConstants.BG_CARD)
    .borderRadius(SpacingConstants.RADIUS_CARD)
  }

  @Builder
  announcementRow(announcement: EventAnnouncement) {
    Row() {
      Column({ space: SpacingConstants.SPACE_ITEM }) {
        Row({ space: SpacingConstants.SPACE_ITEM }) {
          if (announcement.isTop) {
            Text('置顶')
              .fontSize(FontConstants.FONT_SMALL)
              .fontColor(ColorConstants.TEXT_ON_PRIMARY)
              .height(SpacingConstants.HEIGHT_TAG)
              .padding({
                left: SpacingConstants.SPACE_ITEM,
                right: SpacingConstants.SPACE_ITEM
              })
              .backgroundColor(ColorConstants.WARNING)
              .borderRadius(SpacingConstants.RADIUS_BUTTON)
          }

          Text(announcement.title)
            .fontSize(FontConstants.FONT_BODY)
            .fontWeight(FontWeight.Medium)
            .fontColor(ColorConstants.TEXT_MAIN)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
        }
        .width('100%')

        Text(announcement.createTime)
          .fontSize(FontConstants.FONT_SMALL)
          .fontColor(ColorConstants.TEXT_WEAK)
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

    }
    .width('100%')
    .padding({
      top: SpacingConstants.SPACE_ITEM,
      bottom: SpacingConstants.SPACE_ITEM
    })
    .onClick(() => {
      this.selectedAnnouncement = announcement;
      this.showAnnouncementDetail = true;
    })
  }

  @Builder
  announcementCard() {
    Column({ space: SpacingConstants.SPACE_CARD }) {
      Text('赛事公告')
        .fontSize(FontConstants.FONT_CARD_TITLE)
        .fontWeight(FontWeight.Medium)
        .fontColor(ColorConstants.TEXT_MAIN)
        .width('100%')

      if (this.isAnnouncementLoading) {
        LoadingView({ text: '公告加载中…' })
          .padding({
            top: SpacingConstants.SPACE_ITEM,
            bottom: SpacingConstants.SPACE_ITEM
          })
      } else if (this.announcementLoadError) {
        Row() {
          Text('公告加载失败')
            .fontSize(FontConstants.FONT_BODY)
            .fontColor(ColorConstants.TEXT_SUB)
            .layoutWeight(1)

          Text('重试')
            .fontSize(FontConstants.FONT_AUX)
            .fontColor(ColorConstants.PRIMARY)
            .onClick(() => {
              this.loadAnnouncements();
            })
        }
        .width('100%')
        .padding({
          top: SpacingConstants.SPACE_ITEM,
          bottom: SpacingConstants.SPACE_ITEM
        })
      } else if (this.announcements.length === 0) {
        Text('暂无公告')
          .fontSize(FontConstants.FONT_BODY)
          .fontColor(ColorConstants.TEXT_WEAK)
          .width('100%')
          .padding({
            top: SpacingConstants.SPACE_ITEM,
            bottom: SpacingConstants.SPACE_ITEM
          })
      } else {
        ForEach(this.announcements, (announcement: EventAnnouncement) => {
          this.announcementRow(announcement)
        }, (announcement: EventAnnouncement) => `${this.announcementVersion}_${announcement.id}`)
      }
    }
    .width('100%')
    .padding(SpacingConstants.SPACE_CARD_PADDING)
    .backgroundColor(ColorConstants.BG_CARD)
    .borderRadius(SpacingConstants.RADIUS_CARD)
    .bindSheet($$this.showAnnouncementDetail, this.announcementDetailSheet(), this.nativeMediumSheetOptions)
  }

  @Builder
  announcementDetailSheet() {
    Column({ space: SpacingConstants.SPACE_CARD }) {
      if (this.selectedAnnouncement !== null) {
        Text(this.selectedAnnouncement.title)
          .fontSize(FontConstants.FONT_CARD_TITLE)
          .fontWeight(FontWeight.Medium)
          .fontColor(ColorConstants.TEXT_MAIN)
          .width('100%')

        Text(this.selectedAnnouncement.createTime)
          .fontSize(FontConstants.FONT_AUX)
          .fontColor(ColorConstants.TEXT_WEAK)
          .width('100%')

        Divider()
          .color(ColorConstants.LINE)
          .width('100%')

        Scroll() {
          Text(this.selectedAnnouncement.content)
            .fontSize(FontConstants.FONT_BODY)
            .fontColor(ColorConstants.TEXT_MAIN)
            .width('100%')
        }
        .layoutWeight(1)
        .width('100%')
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
      }
    }
    .width('100%')
    .constraintSize({ maxWidth: this.isWide ? 560 : 10000 })
    .alignSelf(ItemAlign.Center)
    .padding({
      left: SpacingConstants.SPACE_PAGE,
      right: SpacingConstants.SPACE_PAGE,
      top: SpacingConstants.SPACE_CARD,
      bottom: SpacingConstants.SPACE_GROUP
    })
  }

  @Builder
  detailContent(event: Event) {
    Column({ space: SpacingConstants.SPACE_CARD }) {
      this.infoCard(event)
      GridRow({
        columns: 12,
        gutter: {
          x: SpacingConstants.SPACE_CARD,
          y: SpacingConstants.SPACE_CARD
        }
      }) {
        GridCol({ span: this.isWide ? 7 : 12 }) {
          Column({ space: SpacingConstants.SPACE_CARD }) {
            this.keyInfoCard(event)
            if (this.isWide && (event.description !== '' || event.rule !== '')) {
              this.introductionCard(event)
            }
          }
          .width('100%')
        }

        GridCol({ span: this.isWide ? 5 : 12 }) {
          Column({ space: SpacingConstants.SPACE_CARD }) {
            this.itemsCard()
            if (!this.isWide && (event.description !== '' || event.rule !== '')) {
              this.introductionCard(event)
            }
            this.announcementCard()
          }
          .width('100%')
        }
      }
      .width('100%')

    }
    .width('100%')
    .alignSelf(ItemAlign.Center)
    .constraintSize({ maxWidth: SpacingConstants.LAYOUT_MAX_WIDTH })
    .padding({
      left: this.isWide ? EventDetailTheme.WIDE_MARGIN : SpacingConstants.SPACE_PAGE,
      right: this.isWide ? EventDetailTheme.WIDE_MARGIN : SpacingConstants.SPACE_PAGE,
      top: SpacingConstants.SPACE_ITEM,
      bottom: SpacingConstants.SPACE_GROUP
    })
    .justifyContent(FlexAlign.Start)
  }

  @Builder
  chooseModeContent() {
    Column({ space: SpacingConstants.SPACE_CARD }) {
      Text('请选择报名方式')
        .fontSize(FontConstants.FONT_BODY)
        .fontColor(ColorConstants.TEXT_SUB)
        .width('100%')

      Button('创建队伍（我是队长）')
        .width('100%')
        .height(SpacingConstants.HEIGHT_BUTTON)
        .fontSize(FontConstants.FONT_BODY)
        .fontWeight(FontWeight.Medium)
        .fontColor(ColorConstants.TEXT_ON_PRIMARY)
        .backgroundColor(ColorConstants.PRIMARY)
        .borderRadius(SpacingConstants.RADIUS_CAPSULE)
        .onClick(() => {
          this.switchTeamMode(TEAM_MODE_CREATE);
        })

      Button('加入队伍')
        .width('100%')
        .height(SpacingConstants.HEIGHT_BUTTON)
        .fontSize(FontConstants.FONT_BODY)
        .fontWeight(FontWeight.Medium)
        .fontColor(ColorConstants.PRIMARY)
        .backgroundColor(ColorConstants.BG_CARD)
        .border({
          width: SpacingConstants.LINE_WIDTH,
          color: ColorConstants.PRIMARY
        })
        .borderRadius(SpacingConstants.RADIUS_CAPSULE)
        .onClick(() => {
          this.switchTeamMode(TEAM_MODE_JOIN);
        })
    }
    .width('100%')
  }

  @Builder
  createModeContent() {
    Column({ space: SpacingConstants.SPACE_CARD }) {
      Text('输入队名创建队伍，你将成为队长')
        .fontSize(FontConstants.FONT_BODY)
        .fontColor(ColorConstants.TEXT_SUB)
        .width('100%')

      TextInput({ placeholder: '请输入队名', text: this.teamNameInput })
        .type(InputType.Normal)
        .fontSize(FontConstants.FONT_BODY)
        .fontColor(ColorConstants.TEXT_MAIN)
        .placeholderColor(ColorConstants.TEXT_WEAK)
        .caretColor(ColorConstants.PRIMARY)
        .height(SpacingConstants.HEIGHT_INPUT)
        .backgroundColor(ColorConstants.BG_CARD)
        .border({
          width: SpacingConstants.LINE_WIDTH,
          color: ColorConstants.LINE
        })
        .borderRadius(SpacingConstants.RADIUS_INPUT)
        .padding({
          left: SpacingConstants.SPACE_CARD_PADDING,
          right: SpacingConstants.SPACE_CARD_PADDING
        })
        .onChange((value: string) => {
          this.teamNameInput = value;
        })

      if (this.teamError !== '') {
        Text(this.teamError)
          .fontSize(FontConstants.FONT_AUX)
          .fontColor(ColorConstants.DANGER)
          .width('100%')
      }

      Row({ space: SpacingConstants.SPACE_CARD }) {
        Button('返回')
          .layoutWeight(1)
          .height(SpacingConstants.HEIGHT_BUTTON)
          .fontSize(FontConstants.FONT_BODY)
          .fontColor(ColorConstants.TEXT_SUB)
          .backgroundColor(ColorConstants.BG_CARD)
          .border({
            width: SpacingConstants.LINE_WIDTH,
            color: ColorConstants.LINE
          })
          .borderRadius(SpacingConstants.RADIUS_CAPSULE)
          .enabled(!this.isTeamSubmitting)
          .onClick(() => {
            this.switchTeamMode(TEAM_MODE_CHOOSE);
          })

        Button(this.isTeamSubmitting ? '创建中…' : '确认创建')
          .layoutWeight(1)
          .height(SpacingConstants.HEIGHT_BUTTON)
          .fontSize(FontConstants.FONT_BODY)
          .fontWeight(FontWeight.Medium)
          .fontColor(ColorConstants.TEXT_ON_PRIMARY)
          .backgroundColor(this.isTeamSubmitting ? ColorConstants.PRIMARY_DARK : ColorConstants.PRIMARY)
          .borderRadius(SpacingConstants.RADIUS_CAPSULE)
          .enabled(!this.isTeamSubmitting)
          .onClick(() => {
            this.submitCreateTeam();
          })
      }
      .width('100%')
    }
    .width('100%')
  }

  @Builder
  teamRow(option: TeamOption) {
    Row() {
      Column({ space: SpacingConstants.SPACE_ITEM }) {
        Text(option.teamName)
          .fontSize(FontConstants.FONT_BODY)
          .fontWeight(FontWeight.Medium)
          .fontColor(ColorConstants.TEXT_MAIN)
          .width('100%')
          .maxLines(3)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(`当前 ${option.memberCount} / ${option.teamSizeLimit} 人`)
          .fontSize(FontConstants.FONT_AUX)
          .fontColor(ColorConstants.TEXT_SUB)
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      Text(option.joined ? '已加入' : (option.full ? '已满' : '加入'))
        .fontSize(FontConstants.FONT_AUX)
        .fontColor(!option.joined && !option.full ? ColorConstants.PRIMARY : ColorConstants.TEXT_WEAK)
        .margin({ left: SpacingConstants.SPACE_ITEM })
    }
    .width('100%')
    .padding(SpacingConstants.SPACE_CARD_PADDING)
    .backgroundColor(!option.joined && !option.full ? ColorConstants.BG_CARD : ColorConstants.BG_PAGE)
    .border({
      width: SpacingConstants.LINE_WIDTH,
      color: !option.joined && !option.full ? ColorConstants.PRIMARY : ColorConstants.LINE
    })
    .borderRadius(SpacingConstants.RADIUS_BUTTON)
    .onClick(() => {
      if (!option.joined && !option.full) {
        this.submitJoinTeam(option.teamId);
      }
    })
  }

  @Builder
  joinModeContent() {
    Column({ space: SpacingConstants.SPACE_CARD }) {
      Row() {
        Text('选择要加入的队伍')
          .fontSize(FontConstants.FONT_BODY)
          .fontColor(ColorConstants.TEXT_SUB)
          .layoutWeight(1)

        Text('返回')
          .fontSize(FontConstants.FONT_AUX)
          .fontColor(ColorConstants.TEXT_SUB)
          .onClick(() => {
            this.switchTeamMode(TEAM_MODE_CHOOSE);
          })
      }
      .width('100%')

      if (this.teamOptions.length === 0) {
        Text('暂无队伍，请先创建队伍')
          .fontSize(FontConstants.FONT_BODY)
          .fontColor(ColorConstants.TEXT_WEAK)
          .width('100%')
          .padding({ top: SpacingConstants.SPACE_GROUP, bottom: SpacingConstants.SPACE_GROUP })
      } else {
        List({ space: SpacingConstants.SPACE_CARD }) {
          ForEach(this.teamOptions, (option: TeamOption) => {
            ListItem() {
              this.teamRow(option)
            }
          }, (option: TeamOption) => option.teamId.toString())
        }
        .width('100%')
        .height(300)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
      }

      if (this.teamError !== '') {
        Text(this.teamError)
          .fontSize(FontConstants.FONT_AUX)
          .fontColor(ColorConstants.DANGER)
          .width('100%')
      }
    }
    .width('100%')
  }

  @Builder
  teamSheetContent() {
    Column({ space: SpacingConstants.SPACE_CARD }) {
      Text('团队报名')
        .fontSize(FontConstants.FONT_CARD_TITLE)
        .fontWeight(FontWeight.Medium)
        .fontColor(ColorConstants.TEXT_MAIN)
        .width('100%')

      if (this.teamMode === TEAM_MODE_CREATE) {
        this.createModeContent()
      } else if (this.teamMode === TEAM_MODE_JOIN) {
        this.joinModeContent()
      } else {
        this.chooseModeContent()
      }
    }
    .width('100%')
    .constraintSize({ maxWidth: this.isWide ? 560 : 10000 })
    .alignSelf(ItemAlign.Center)
    .padding({
      left: SpacingConstants.SPACE_PAGE,
      right: SpacingConstants.SPACE_PAGE,
      top: SpacingConstants.SPACE_GROUP,
      bottom: SpacingConstants.SPACE_GROUP
    })
  }

  @Builder
  bottomBar() {
    Column({ space: SpacingConstants.SPACE_ITEM }) {
      if (this.getRegistrationReason() !== '') {
        Text(this.getRegistrationReason())
          .fontSize(FontConstants.FONT_AUX)
          .fontColor(ColorConstants.TEXT_SUB)
          .width('100%')
      }
      Button(this.getRegisterButtonText())
        .width('100%')
        .height(SpacingConstants.HEIGHT_BUTTON)
        .fontSize(FontConstants.FONT_BODY)
        .fontWeight(FontWeight.Medium)
        .backgroundColor(this.getRegisterButtonEnabled() ? ColorConstants.PRIMARY : ColorConstants.BG_SECONDARY)
        .fontColor(this.getRegisterButtonEnabled() ? ColorConstants.TEXT_ON_PRIMARY : ColorConstants.TEXT_WEAK)
        .borderRadius(SpacingConstants.RADIUS_BUTTON)
        .enabled(this.getRegisterButtonEnabled())
        .onClick(() => {
          this.handleRegisterClick();
        })
    }
    .width('100%')
    .constraintSize({ maxWidth: this.isWide ? 560 : 10000 })
    .alignSelf(ItemAlign.Center)
    .padding({
      left: SpacingConstants.SPACE_PAGE,
      right: SpacingConstants.SPACE_PAGE,
      top: SpacingConstants.SPACE_CARD,
      bottom: SpacingConstants.SPACE_CARD
    })
    .attributeModifier(this.toolbarSurface)
    .border({
      width: {
        top: SpacingConstants.LINE_WIDTH
      },
      color: ColorConstants.LINE
    })
    .bindSheet($$this.showTeamSheet, this.teamSheetContent(), this.nativeMediumSheetOptions)
  }

  build() {
    Navigation() {
      Column() {
        if (this.isLoading) {
          LoadingView({ text: '加载中…' })
            .layoutWeight(1)
        } else if (this.loadError) {
          EmptyState({
            message: '加载失败',
            description: '赛事数据读取异常，请重试',
            actionText: '重试',
            onAction: (): void => {
              this.loadPageData();
            }
          })
            .layoutWeight(1)
        } else if (this.event === null) {
          EmptyState({
            message: '赛事不存在',
            description: '该赛事可能已被删除',
            actionText: '返回列表',
            onAction: (): void => {
              this.goBack();
            }
          })
            .layoutWeight(1)
        } else {
          Scroll() {
            this.detailContent(this.event)
          }
          .layoutWeight(1)
          .align(Alignment.TopStart)
          .scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring)

          this.bottomBar()
        }
      }
      .width('100%')
      .height('100%')
      .onAreaChange((_oldArea: Area, area: Area): void => {
        const width: number = Number(area.width);
        if (width > 0) {
          this.isWide = width >= EventDetailTheme.WIDE_MIN;
        }
      })
      .backgroundColor(ColorConstants.BG_PAGE)
    }
    .width('100%')
    .height('100%')
    .mode(NavigationMode.Stack)
    .hideBackButton(true)
    .hideToolBar(true)
    .titleMode(NavigationTitleMode.Mini)
    .title({ builder: this.header(), height: AppSurface.HEADER_HEIGHT }, this.pageTitleOptions)
    .backgroundColor(ColorConstants.BG_PAGE)
  }
}
