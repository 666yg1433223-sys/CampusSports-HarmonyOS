import { common } from '@kit.AbilityKit';
import { SegmentButton, SegmentButtonOptions } from '@kit.ArkUI';
import { ColorConstants } from '../common/theme/ColorConstants';
import { FontConstants } from '../common/theme/FontConstants';
import { SpacingConstants } from '../common/theme/SpacingConstants';
import { HomePageTheme } from '../common/theme/HomePageTheme';
import { MinePageTheme } from '../common/theme/MinePageTheme';
import { ExpandedLayoutTheme } from '../common/theme/ExpandedLayoutTheme';
import { AppConstants } from '../common/theme/AppConstants';
import { AppSurface } from '../common/theme/AppSurface';
import { SurfaceModifier } from '../common/theme/SurfaceModifier';
import { SoftPressModifier } from '../common/theme/SoftPressModifier';
import { AnimatedCollapse } from '../common/components/AnimatedCollapse';
import { SportVisualTheme } from '../common/theme/SportVisualTheme';
import { EventPresentation } from '../common/utils/EventPresentation';
import { EventDisplayUtil } from '../common/utils/EventDisplayUtil';
import { Logger } from '../common/utils/Logger';
import { AuthService } from '../service/AuthService';
import { FollowedEventService } from '../service/FollowedEventService';
import { PersonalEventsService, PersonalEventItem, PersonalUpcomingMatch } from '../service/PersonalEventsService';
import { User } from '../model/User';
import { Event } from '../model/Event';

const MINE_TAG: string = 'MinePage';
const PROFILE_REFRESH_KEY: string = 'profileRefreshVersion';
const EVENT_FOLLOW_KEY: string = 'eventFollowVersion';

@Component
struct MineCompactHint {
  @Prop title: string = '';
  @Prop description: string = '';

  build() {
    Column({ space: MinePageTheme.SPACE_HINT }) {
      Text(this.title).fontSize(FontConstants.FONT_SECTION).fontColor(ColorConstants.TEXT_SUB)
      if (this.description !== '') {
        Text(this.description).fontSize(MinePageTheme.FONT_SECONDARY).fontColor(ColorConstants.TEXT_WEAK)
          .lineHeight(MinePageTheme.HINT_LINE_HEIGHT)
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(SpacingConstants.SPACE_CARD_PADDING)
    .backgroundColor(ColorConstants.BG_CARD)
    .borderRadius(MinePageTheme.HINT_RADIUS)
  }
}

/** 个人信息、报名和关注集中在同一个入口；所有赛事内容来自当前登录账号。 */
@Component
export struct MinePage {
  @Prop bottomContentInset: number = 0;
  @Prop @Watch('onRefreshVersionChange') refreshVersion: number = 0;
  @StorageProp(PROFILE_REFRESH_KEY) @Watch('onRefreshVersionChange') profileRefreshVersion: number = 0;
  @StorageProp(EVENT_FOLLOW_KEY) @Watch('onRefreshVersionChange') eventFollowVersion: number = 0;
  @State userName: string = '';
  @State userRole: string = '';
  @State userSchool: string = '';
  @State userCollege: string = '';
  @State isLoading: boolean = true;
  @State loadError: boolean = false;
  @State isWide: boolean = false;
  @State @Watch('onEventFilterChange') eventFilterIndexes: number[] = [0];
  @State eventFilterOptions: SegmentButtonOptions = SegmentButtonOptions.tab({
    buttons: [{ text: '全部' }, { text: '审核中' }, { text: '待参赛' }, { text: '已结束' }],
    fontSize: FontConstants.FONT_SECTION,
    selectedFontSize: FontConstants.FONT_SECTION,
    fontColor: ColorConstants.TEXT_SUB,
    selectedFontColor: ColorConstants.PRIMARY,
    selectedBackgroundColor: ColorConstants.BG_CARD,
    selectedFontWeight: FontWeight.Medium,
    buttonPadding: {
      top: MinePageTheme.FILTER_PADDING_VERTICAL,
      bottom: MinePageTheme.FILTER_PADDING_VERTICAL,
      left: MinePageTheme.FILTER_PADDING_HORIZONTAL,
      right: MinePageTheme.FILTER_PADDING_HORIZONTAL
    }
  });
  @State allMyEvents: Array<PersonalEventItem> = [];
  @State visibleMyEvents: Array<PersonalEventItem> = [];
  @State myEventCount: number = 0;
  @State upcomingMatches: Array<PersonalUpcomingMatch> = [];
  @State allFollowedEvents: Array<Event> = [];
  @State visibleFollowedEvents: Array<Event> = [];
  @State showAllMyEvents: boolean = false;
  @State showAllFollowedEvents: boolean = false;
  @State followChangingId: number = 0;
  @State dataVersion: number = 0;
  @State versionTapCount: number = 0;
  @State showTestEntry: boolean = false;
  private loadVersion: number = 0;
  private isVisible: boolean = false;
  private eventListUpdateTimer: number = -1;
  private settingsSurface: SurfaceModifier = new SurfaceModifier('control', true);
  private softPress: SoftPressModifier = new SoftPressModifier();
  private pageTitleOptions: NavigationTitleOptions = AppSurface.titleOptions();
  private readonly eventFilterStatuses: string[] = ['', 'pending', 'upcoming', 'finished'];

  aboutToAppear(): void {
    this.isVisible = true;
    this.loadPageData();
  }

  aboutToDisappear(): void {
    this.isVisible = false;
    this.loadVersion++;
    this.cancelEventListUpdate();
  }

  private onRefreshVersionChange(): void {
    if (this.isVisible) {
      this.loadPageData();
    }
  }

  private async loadPageData(): Promise<void> {
    const version: number = ++this.loadVersion;
    if (this.dataVersion === 0) {
      this.isLoading = true;
    }
    this.loadError = false;
    try {
      const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const user: User | null = await AuthService.getCurrentUser(context);
      if (version !== this.loadVersion) {
        return;
      }
      this.userName = user === null ? '' : user.name;
      this.userRole = user === null ? '' : user.role;
      this.userSchool = user === null ? '' : user.school;
      this.userCollege = user === null ? '' : user.college;
      if (user === null) {
        this.allMyEvents = [];
        this.upcomingMatches = [];
        this.allFollowedEvents = [];
      } else {
        const events: Array<PersonalEventItem> = await PersonalEventsService.getMyEvents(context);
        const upcoming: PersonalUpcomingMatch | null = await PersonalEventsService.getUpcomingMatch(context);
        const followed: Array<Event> = await FollowedEventService.getFollowedEvents(context);
        if (version !== this.loadVersion) {
          return;
        }
        this.allMyEvents = events;
        this.upcomingMatches = upcoming === null ? [] : [upcoming];
        this.allFollowedEvents = followed;
      }
      this.dataVersion++;
      this.updateVisibleEvents();
    } catch (err) {
      if (version === this.loadVersion) {
        this.loadError = true;
      }
      Logger.error(MINE_TAG, `Load personal events failed: ${JSON.stringify(err)}`);
    } finally {
      if (version === this.loadVersion) {
        this.isLoading = false;
      }
    }
  }

  private onEventFilterChange(): void {
    this.scheduleEventListUpdate(false);
  }

  private cancelEventListUpdate(): void {
    if (this.eventListUpdateTimer >= 0) {
      clearTimeout(this.eventListUpdateTimer);
      this.eventListUpdateTimer = -1;
    }
  }

  private scheduleEventListUpdate(expandRecords: boolean): void {
    this.cancelEventListUpdate();
    // 隔离原生点击／拖动事务；内容高度动画由 AnimatedCollapse 统一处理。
    this.eventListUpdateTimer = setTimeout((): void => {
      this.eventListUpdateTimer = -1;
      if (!this.isVisible) {
        return;
      }
      this.showAllMyEvents = expandRecords;
      this.updateVisibleEvents();
    }, 0);
  }

  private updateVisibleEvents(): void {
    const selectedStatus: string = this.eventFilterStatuses[this.eventFilterIndexes[0]] ?? '';
    const filtered: Array<PersonalEventItem> = this.allMyEvents.filter((item: PersonalEventItem): boolean =>
      selectedStatus === '' || item.status === selectedStatus ||
        (selectedStatus === 'upcoming' && item.status === 'ongoing'));
    this.myEventCount = filtered.length;
    this.visibleMyEvents = this.showAllMyEvents ? filtered : filtered.slice(0, 3);
    this.visibleFollowedEvents = this.showAllFollowedEvents ? this.allFollowedEvents : this.allFollowedEvents.slice(0, 3);
  }

  private openPage(target: string): void {
    this.getUIContext().getRouter().pushUrl({ url: target });
  }

  private openEvent(eventId: number): void {
    if (!Number.isInteger(eventId) || eventId <= 0) {
      this.getUIContext().getPromptAction().showToast({ message: '该赛事已不可用' });
      return;
    }
    this.getUIContext().getRouter().pushUrl({ url: 'pages/EventDetailPage', params: { eventId: eventId } });
  }

  private async removeFollow(event: Event): Promise<void> {
    if (this.followChangingId !== 0) {
      return;
    }
    this.followChangingId = event.id;
    try {
      const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const result = await FollowedEventService.setFollowing(context, event.id, false);
      this.getUIContext().getPromptAction().showToast({ message: result.message });
      if (result.success) {
        this.allFollowedEvents = this.allFollowedEvents.filter((item: Event): boolean => item.id !== event.id);
        this.dataVersion++;
        this.updateVisibleEvents();
      }
    } catch (err) {
      Logger.error(MINE_TAG, `Remove event follow failed: ${JSON.stringify(err)}`);
      this.getUIContext().getPromptAction().showToast({ message: '取消关注失败，请重试' });
    } finally {
      this.followChangingId = 0;
    }
  }

  /** 保留管理员版本号五连点入口，普通账号不显示。 */
  private handleVersionTap(): void {
    if (this.userRole === User.ROLE_ADMIN) {
      this.versionTapCount++;
      if (this.versionTapCount >= AppConstants.TEST_ENTRY_TAP_COUNT) {
        this.showTestEntry = true;
      }
    }
  }

  private getProfileSubtitle(): string {
    const school: string = this.userSchool === '' ? '完善个人资料' : this.userSchool;
    return this.userCollege === '' ? school : `${school} · ${this.userCollege}`;
  }

  private getRoleLabel(): string {
    return this.userRole === User.ROLE_ADMIN ? '管理员' : this.userRole === User.ROLE_TEACHER ? '教师' : '学生';
  }

  private getPersonalStatusColor(status: string): ResourceColor {
    if (status === 'rejected') {
      return ColorConstants.DANGER;
    }
    if (status === 'pending') {
      return ColorConstants.WARNING;
    }
    if (status === 'ongoing') {
      return ColorConstants.SUCCESS;
    }
    return status === 'upcoming' ? ColorConstants.PRIMARY : ColorConstants.TEXT_SUB;
  }

  private getRecordSubtitle(item: PersonalEventItem): string {
    const parts: Array<string> = [];
    if (item.itemName !== '' && item.itemName !== item.eventName) {
      parts.push(item.itemName);
    }
    if (item.teamName !== '') {
      parts.push(item.teamName);
    }
    return parts.join(' · ');
  }

  private menuSymbol(target: string): Resource {
    switch (target) {
      case 'pages/AdminUserPage': return $r('sys.symbol.person');
      case 'pages/AdminVenuePage': return $r('sys.symbol.calendar');
      case 'pages/AdminEventPage':
      case 'pages/ResultPage': return $r('sys.symbol.star_trophy');
      case 'pages/AdminAuditPage':
      case 'pages/AdminRosterPage': return $r('sys.symbol.flag');
      case 'pages/StatsPage':
      case 'pages/TestDataPage': return $r('sys.symbol.square_grid_2x2');
      case 'pages/BackupPage': return $r('sys.symbol.lock');
      default: return $r('sys.symbol.doc_text');
    }
  }

  @Builder
  titleBar() {
    Row() {
      Text('我的')
        .fontSize(MinePageTheme.FONT_PAGE)
        .fontWeight(FontWeight.Bold)
        .fontColor(ColorConstants.TEXT_MAIN)
        .layoutWeight(1)
      Button({ type: ButtonType.Circle }) {
        SymbolGlyph($r('sys.symbol.gearshape'))
          .fontSize(SpacingConstants.NAV_ICON_SIZE)
          .fontColor([ColorConstants.TEXT_MAIN])
          .accessibilityLevel('no')
      }
      .width(MinePageTheme.SETTINGS_SIZE)
      .height(MinePageTheme.SETTINGS_SIZE)
      .padding(0)
      .buttonStyle(ButtonStyleMode.NORMAL)
      .attributeModifier(this.settingsSurface)
      .accessibilityText('设置')
      .onClick(() => { this.openPage('pages/SettingsPage'); })
    }
    .width('100%')
    .height(AppSurface.HEADER_HEIGHT)
    .padding({ left: SpacingConstants.SPACE_PAGE, right: SpacingConstants.SPACE_PAGE })
  }

  @Builder
  profileRow() {
    Button({ type: ButtonType.Normal }) {
      Row({ space: MinePageTheme.SPACE_PROFILE }) {
        Text(this.userName === '' ? '我' : this.userName.substring(0, 1))
          .width(MinePageTheme.AVATAR_SIZE)
          .height(MinePageTheme.AVATAR_SIZE)
          .textAlign(TextAlign.Center)
          .fontSize(MinePageTheme.FONT_AVATAR)
          .fontWeight(FontWeight.Medium)
          .fontColor(ColorConstants.PRIMARY)
          .backgroundColor(ColorConstants.BG_SECONDARY)
          .borderRadius(MinePageTheme.AVATAR_RADIUS)
        Column({ space: MinePageTheme.SPACE_LABEL }) {
          Row({ space: SpacingConstants.SPACE_ITEM }) {
            Text(this.userName === '' ? (this.isLoading ? '加载中' : '未登录') : this.userName)
              .fontSize(MinePageTheme.FONT_USER)
              .fontWeight(FontWeight.Bold)
              .fontColor(ColorConstants.TEXT_MAIN)
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)
            if (this.userRole !== '' && this.userRole !== User.ROLE_STUDENT) {
              Text(this.getRoleLabel())
                .fontSize(FontConstants.FONT_SMALL)
                .fontColor(ColorConstants.TEXT_SUB)
                .padding({ left: MinePageTheme.SPACE_TAG, right: MinePageTheme.SPACE_TAG, top: MinePageTheme.SPACE_FILTER_INSET, bottom: MinePageTheme.SPACE_FILTER_INSET })
                .backgroundColor(ColorConstants.BG_SECONDARY)
                .borderRadius(MinePageTheme.ROLE_RADIUS)
            }
          }
          .width('100%')
          Text(this.getProfileSubtitle())
            .fontSize(FontConstants.FONT_AUX)
            .fontColor(ColorConstants.TEXT_SUB)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
        SymbolGlyph($r('sys.symbol.chevron_right'))
          .fontSize(FontConstants.FONT_AUX)
          .fontColor([ColorConstants.TEXT_WEAK])
          .accessibilityLevel('no')
      }
      .width('100%')
      .padding({ top: SpacingConstants.SPACE_CARD, bottom: SpacingConstants.SPACE_CARD })
    }
    .width('100%')
    .padding(0)
    .backgroundColor(Color.Transparent)
    .attributeModifier(this.softPress)
    .borderRadius(SpacingConstants.RADIUS_BUTTON)
    .accessibilityText('个人资料')
    .onClick(() => { this.openPage('pages/ProfilePage'); })
  }

  @Builder
  sectionTitle(title: string) {
    Text(title)
      .fontSize(MinePageTheme.FONT_SECTION_TITLE)
      .fontWeight(FontWeight.Bold)
      .fontColor(ColorConstants.TEXT_MAIN)
      .layoutWeight(1)
  }

  @Builder
  expandedProfileCard() {
    Button({ type: ButtonType.Normal }) {
      Column({ space: SpacingConstants.SPACE_CARD }) {
        Row({ space: SpacingConstants.SPACE_CARD }) {
          Text(this.userName === '' ? '我' : this.userName.substring(0, 1))
            .width(MinePageTheme.WIDE_PROFILE_AVATAR)
            .height(MinePageTheme.WIDE_PROFILE_AVATAR)
            .fontSize(MinePageTheme.FONT_AVATAR)
            .fontWeight(FontWeight.Medium)
            .fontColor(ColorConstants.PRIMARY)
            .textAlign(TextAlign.Center)
            .backgroundColor(ColorConstants.BG_SECONDARY)
            .borderRadius(MinePageTheme.WIDE_PROFILE_RADIUS)
          Column({ space: MinePageTheme.SPACE_LABEL }) {
            Text(this.userName === '' ? (this.isLoading ? '加载中' : '未登录') : this.userName)
              .fontSize(MinePageTheme.WIDE_PROFILE_NAME)
              .fontWeight(FontWeight.Bold)
              .fontColor(ColorConstants.TEXT_MAIN)
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            if (this.userRole !== '') {
              Text(this.getRoleLabel())
                .fontSize(MinePageTheme.FONT_SECONDARY)
                .fontColor(ColorConstants.TEXT_SUB)
            }
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)
        }
        .width('100%')
        Text(this.getProfileSubtitle())
          .fontSize(FontConstants.FONT_AUX)
          .fontColor(ColorConstants.TEXT_SUB)
          .width('100%')
          .maxLines(3)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Row() {
          Text('个人资料')
            .fontSize(FontConstants.FONT_AUX)
            .fontColor(ColorConstants.PRIMARY)
            .layoutWeight(1)
          this.chevron()
        }
        .width('100%')
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .padding(SpacingConstants.SPACE_CARD_PADDING)
    .backgroundColor(ColorConstants.BG_CARD)
    .borderRadius(SpacingConstants.RADIUS_CARD)
    .attributeModifier(this.softPress)
    .accessibilityText('个人资料')
    .onClick(() => { this.openPage('pages/ProfilePage'); })
  }

  @Builder
  chevron() {
    SymbolGlyph($r('sys.symbol.chevron_right'))
      .fontSize(MinePageTheme.FONT_SECONDARY)
      .fontColor([ColorConstants.TEXT_WEAK])
      .accessibilityLevel('no')
  }

  @Builder
  sportIcon(kind: string) {
    Image(SportVisualTheme.icon(kind))
      .supportSvg2(true)
      .colorFilter(SportVisualTheme.tint(ColorConstants.PRIMARY))
      .width(MinePageTheme.SPORT_ICON_SIZE)
      .height(MinePageTheme.SPORT_ICON_SIZE)
      .padding(0)
      .accessibilityLevel('no')
  }

  @Builder
  upcomingCard(match: PersonalUpcomingMatch) {
    Column({ space: SpacingConstants.SPACE_CARD }) {
      Row({ space: MinePageTheme.SPACE_SECTION }) {
        this.sportIcon(match.projectType)
        Text(match.eventName)
          .fontSize(FontConstants.FONT_BODY)
          .fontWeight(FontWeight.Medium)
          .fontColor(ColorConstants.TEXT_MAIN)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        Text(match.statusLabel)
          .fontSize(FontConstants.FONT_SMALL)
          .fontColor(ColorConstants.PRIMARY)
      }
      .width('100%')
      Text(match.timeText)
        .fontSize(FontConstants.FONT_TITLE_LARGE)
        .fontWeight(FontWeight.Bold)
        .fontColor(ColorConstants.TEXT_MAIN)
        .width('100%')
        .maxLines(2)
      if (match.venueName !== '') {
        Row({ space: MinePageTheme.SPACE_TAG }) {
          SymbolGlyph($r('sys.symbol.mappin_and_rectangle'))
            .fontSize(FontConstants.FONT_SECTION)
            .fontColor([ColorConstants.TEXT_SUB])
            .accessibilityLevel('no')
          Text(match.venueName)
            .fontSize(FontConstants.FONT_AUX)
            .fontColor(ColorConstants.TEXT_SUB)
            .layoutWeight(1)
        }
        .width('100%')
      }
      Divider().color(ColorConstants.LINE)
      Row({ space: MinePageTheme.SPACE_SECTION }) {
        Text(match.teamName === '' ? '个人项目' : match.teamName)
          .fontSize(FontConstants.FONT_AUX)
          .fontColor(ColorConstants.TEXT_SUB)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        Button('查看详情', { type: ButtonType.Capsule })
          .buttonStyle(ButtonStyleMode.NORMAL)
          .fontSize(FontConstants.FONT_AUX)
          .fontColor(ColorConstants.PRIMARY)
          .backgroundColor(ColorConstants.BG_SECONDARY)
          .height(MinePageTheme.DETAIL_BUTTON_HEIGHT)
          .padding({ left: MinePageTheme.SPACE_ROW, right: MinePageTheme.SPACE_ROW })
          .onClick(() => { this.openEvent(match.eventId); })
      }
      .width('100%')
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(SpacingConstants.SPACE_CARD_PADDING)
    .backgroundColor(ColorConstants.BG_CARD)
    .borderRadius(SpacingConstants.RADIUS_CARD)
  }

  @Builder
  upcomingSection() {
    Column({ space: MinePageTheme.SPACE_SECTION }) {
      Row() {
        this.sectionTitle('即将参赛')
        if (this.userRole === User.ROLE_STUDENT) {
          Button('查看赛程', { type: ButtonType.Normal })
            .height(MinePageTheme.SECTION_ACTION_HEIGHT)
            .fontSize(FontConstants.FONT_AUX)
            .fontColor(ColorConstants.TEXT_SUB)
            .backgroundColor(Color.Transparent)
            .attributeModifier(this.softPress)
            .padding({ left: SpacingConstants.SPACE_CARD, right: 0 })
            .onClick(() => { this.openPage('pages/MySchedulePage'); })
        }
      }
      .width('100%')
      .constraintSize({ minHeight: MinePageTheme.SECTION_ACTION_HEIGHT })
      if (this.upcomingMatches.length > 0) {
        ForEach(this.upcomingMatches, (match: PersonalUpcomingMatch) => {
          this.upcomingCard(match)
        }, (match: PersonalUpcomingMatch): string => `${this.dataVersion}_${match.eventId}`)
      } else {
        MineCompactHint({ title: this.isLoading ? '正在加载参赛安排…' : '暂无待参赛比赛',
          description: this.isLoading ? '' : '报名通过后，在这里查看参赛安排。' })
      }
    }
    .width('100%')
  }

  @Builder
  filterBar() {
    Column() {
      SegmentButton({
        options: this.eventFilterOptions,
        selectedIndexes: $eventFilterIndexes,
        enableStateAnimation: true
      })
    }
    .width('100%')
  }

  @Builder
  personalEventRow(item: PersonalEventItem) {
    Button({ type: ButtonType.Normal }) {
      Row({ space: SpacingConstants.SPACE_CARD }) {
        Column() {
          this.sportIcon(item.projectType)
        }
        .width(MinePageTheme.SPORT_FRAME_WIDTH)
        .height(MinePageTheme.SPORT_FRAME_HEIGHT)
        .justifyContent(FlexAlign.Center)
        .backgroundColor(ColorConstants.BG_SECONDARY)
        .borderRadius(SpacingConstants.RADIUS_CONTROL)
        Column({ space: MinePageTheme.SPACE_LABEL }) {
          Text(item.eventName)
            .fontSize(MinePageTheme.FONT_ROW)
            .fontWeight(FontWeight.Medium)
            .fontColor(ColorConstants.TEXT_MAIN)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          if (this.getRecordSubtitle(item) !== '') {
            Text(this.getRecordSubtitle(item))
              .fontSize(MinePageTheme.FONT_SECONDARY)
              .fontColor(ColorConstants.TEXT_SUB)
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          Row({ space: SpacingConstants.SPACE_ITEM }) {
            Text(item.dateText)
              .fontSize(MinePageTheme.FONT_SECONDARY)
              .fontColor(ColorConstants.TEXT_WEAK)
              .layoutWeight(1)
            Text(item.statusLabel)
              .fontSize(MinePageTheme.FONT_SECONDARY)
              .fontColor(this.getPersonalStatusColor(item.status))
          }
          .width('100%')
          if (item.status === 'rejected' && item.rejectReason !== '') {
            Text(`驳回原因：${item.rejectReason}`)
              .fontSize(MinePageTheme.FONT_SECONDARY)
              .lineHeight(MinePageTheme.REASON_LINE_HEIGHT)
              .fontColor(ColorConstants.DANGER)
              .width('100%')
          }
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
        this.chevron()
      }
      .width('100%')
      .padding({ top: MinePageTheme.SPACE_ROW, bottom: MinePageTheme.SPACE_ROW })
      .alignItems(VerticalAlign.Top)
    }
    .width('100%')
    .padding(0)
    .backgroundColor(Color.Transparent)
    .attributeModifier(this.softPress)
    .borderRadius(SpacingConstants.RADIUS_CONTROL)
    .onClick(() => { this.openEvent(item.eventId); })
  }

  @Builder
  myEventsSection() {
    Column({ space: MinePageTheme.SPACE_SECTION }) {
      Row() {
        this.sectionTitle('我的赛事')
        Button(this.showAllMyEvents ? '收起' : '全部记录', { type: ButtonType.Normal })
          .height(MinePageTheme.SECTION_ACTION_HEIGHT)
          .fontSize(FontConstants.FONT_AUX)
          .fontColor(ColorConstants.TEXT_SUB)
          .backgroundColor(Color.Transparent)
          .attributeModifier(this.softPress)
          .padding({ left: SpacingConstants.SPACE_CARD, right: 0 })
          .onClick(() => {
            const expandRecords: boolean = !this.showAllMyEvents;
            this.eventFilterIndexes = [0];
            this.scheduleEventListUpdate(expandRecords);
          })
      }
      .width('100%')
      this.filterBar()
      AnimatedCollapse({ content: (): void => { this.personalEventsBody(); } })
        .backgroundColor(ColorConstants.BG_CARD)
        .borderRadius(SpacingConstants.RADIUS_CARD)
        .clip(true)
    }
    .width('100%')
  }

  @Builder
  personalEventsBody() {
    if (this.visibleMyEvents.length > 0) {
      Column() {
        ForEach(this.visibleMyEvents, (item: PersonalEventItem, index: number) => {
          if (index > 0) {
            Divider().color(ColorConstants.LINE).margin({ left: MinePageTheme.RECORD_INDENT })
          }
          this.personalEventRow(item)
        }, (item: PersonalEventItem): string => `${this.dataVersion}_${item.registrationId}`)
        if (this.myEventCount > this.visibleMyEvents.length) {
          Button(`查看其余 ${this.myEventCount - this.visibleMyEvents.length} 条记录`, { type: ButtonType.Normal })
            .width('100%')
            .height(MinePageTheme.SETTINGS_SIZE)
            .fontSize(FontConstants.FONT_AUX)
            .fontColor(ColorConstants.PRIMARY)
            .backgroundColor(Color.Transparent)
            .attributeModifier(this.softPress)
            .onClick(() => { this.scheduleEventListUpdate(true); })
        }
      }
      .width('100%')
      .padding({ left: MinePageTheme.SPACE_PROFILE, right: MinePageTheme.SPACE_PROFILE })
    } else {
      MineCompactHint({ title: this.isLoading ? '正在加载报名记录…' :
        (this.allMyEvents.length === 0 ? '还没有报名赛事' : '暂无此状态的赛事'),
        description: this.isLoading ? '' : (this.allMyEvents.length === 0 ? '在赛事页找到喜欢的项目，即可报名。' : '切换上方筛选，查看其他报名记录。') })
    }
  }

  @Builder
  followedEventRow(event: Event) {
    Column({ space: 0 }) {
      Button({ type: ButtonType.Normal }) {
        Row({ space: SpacingConstants.SPACE_CARD }) {
          this.sportIcon(EventPresentation.sportKind(event, []))
          Column({ space: MinePageTheme.SPACE_LABEL }) {
            Text(EventPresentation.displayName(event))
              .fontSize(MinePageTheme.FONT_ROW)
              .fontWeight(FontWeight.Medium)
              .fontColor(ColorConstants.TEXT_MAIN)
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            if (event.hostSchool !== '') {
              Text(event.hostSchool)
                .fontSize(MinePageTheme.FONT_SECONDARY)
                .fontColor(ColorConstants.TEXT_SUB)
                .maxLines(2)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            }
            Text(EventPresentation.dateRange(event))
              .fontSize(MinePageTheme.FONT_SECONDARY)
              .fontColor(ColorConstants.TEXT_WEAK)
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)
          this.chevron()
        }
        .width('100%')
        .alignItems(VerticalAlign.Top)
        .padding({ top: MinePageTheme.SPACE_ROW, bottom: MinePageTheme.SPACE_LABEL })
      }
      .width('100%')
      .padding(0)
      .backgroundColor(Color.Transparent)
      .attributeModifier(this.softPress)
      .borderRadius(SpacingConstants.RADIUS_CONTROL)
      .onClick(() => { this.openEvent(event.id); })
      Row() {
        Text(EventDisplayUtil.getStatusLabel(event.status))
          .fontSize(MinePageTheme.FONT_SECONDARY)
          .fontColor(EventDisplayUtil.getStatusColor(event.status))
          .layoutWeight(1)
        Button(this.followChangingId === event.id ? '处理中' : '取消关注', { type: ButtonType.Normal })
          .fontSize(MinePageTheme.FONT_SECONDARY)
          .fontColor(ColorConstants.TEXT_SUB)
          .backgroundColor(Color.Transparent)
          .attributeModifier(this.softPress)
          .height(MinePageTheme.SECTION_ACTION_HEIGHT)
          .padding({ left: SpacingConstants.SPACE_CARD, right: 0 })
          .enabled(this.followChangingId === 0)
          .accessibilityText(`取消关注${EventPresentation.displayName(event)}`)
          .onClick(() => { this.removeFollow(event); })
      }
      .width('100%')
      .padding({ left: MinePageTheme.FOLLOW_INDENT, bottom: MinePageTheme.SPACE_TOP })
    }
    .width('100%')
  }

  @Builder
  followedSection() {
    Column({ space: MinePageTheme.SPACE_SECTION }) {
      Row() {
        this.sectionTitle('我关注的比赛')
        if (this.allFollowedEvents.length > 3) {
          Button(this.showAllFollowedEvents ? '收起' : `全部 ${this.allFollowedEvents.length}`, { type: ButtonType.Normal })
            .height(MinePageTheme.SECTION_ACTION_HEIGHT)
            .fontSize(FontConstants.FONT_AUX)
            .fontColor(ColorConstants.TEXT_SUB)
            .backgroundColor(Color.Transparent)
            .attributeModifier(this.softPress)
            .padding({ left: SpacingConstants.SPACE_CARD, right: 0 })
            .onClick(() => { this.showAllFollowedEvents = !this.showAllFollowedEvents; this.updateVisibleEvents(); })
        }
      }
      .width('100%')
      .constraintSize({ minHeight: MinePageTheme.SECTION_ACTION_HEIGHT })
      AnimatedCollapse({ content: (): void => { this.followedEventsBody(); } })
        .backgroundColor(ColorConstants.BG_CARD)
        .borderRadius(SpacingConstants.RADIUS_CARD)
        .clip(true)
    }
    .width('100%')
  }

  @Builder
  followedEventsBody() {
    if (this.visibleFollowedEvents.length > 0) {
      Column() {
        ForEach(this.visibleFollowedEvents, (event: Event, index: number) => {
          if (index > 0) {
            Divider().color(ColorConstants.LINE).margin({ left: MinePageTheme.FOLLOW_INDENT })
          }
          this.followedEventRow(event)
        }, (event: Event): string => `${this.dataVersion}_${event.id}`)
      }
      .width('100%')
      .padding({ left: SpacingConstants.SPACE_CARD_PADDING, right: SpacingConstants.SPACE_CARD_PADDING })
    } else {
      MineCompactHint({ title: this.isLoading ? '正在加载关注…' : '还没有关注的比赛',
        description: this.isLoading ? '' : '在赛事详情点击“关注比赛”，喜欢的赛事会收在这里。' })
    }
  }

  @Builder
  menuRow(title: string, target: string) {
    Button({ type: ButtonType.Normal }) {
      Row({ space: SpacingConstants.SPACE_CARD }) {
        SymbolGlyph(this.menuSymbol(target))
          .fontSize(HomePageTheme.MENU_ICON_SIZE)
          .fontColor([ColorConstants.TEXT_SUB])
          .accessibilityLevel('no')
        Text(title)
          .fontSize(FontConstants.FONT_BODY)
          .fontColor(ColorConstants.TEXT_MAIN)
          .layoutWeight(1)
        this.chevron()
      }
      .width('100%')
      .constraintSize({ minHeight: HomePageTheme.MENU_ROW_HEIGHT })
    }
    .width('100%')
    .padding(0)
    .backgroundColor(Color.Transparent)
    .attributeModifier(this.softPress)
    .borderRadius(SpacingConstants.RADIUS_CONTROL)
    .accessibilityText(title)
    .onClick(() => { this.openPage(target); })
  }

  @Builder
  separator() {
    Divider().color(ColorConstants.LINE).margin({ left: MinePageTheme.MENU_INDENT })
  }

  @Builder
  managementSection() {
    if (this.userRole === User.ROLE_ADMIN || this.userRole === User.ROLE_TEACHER) {
      Column({ space: MinePageTheme.SPACE_SECTION }) {
        Row() {
          this.sectionTitle(this.userRole === User.ROLE_ADMIN ? '管理工作台' : '教学工作台')
        }
        .width('100%')
        .constraintSize({ minHeight: MinePageTheme.SECTION_ACTION_HEIGHT })
        Column() {
          this.menuRow(this.userRole === User.ROLE_ADMIN ? '赛事管理' : '赛事管理（只读）', 'pages/AdminEventPage')
          this.separator()
          if (this.userRole === User.ROLE_ADMIN) {
            this.menuRow('场地管理', 'pages/AdminVenuePage')
            this.separator()
          }
          this.menuRow(this.userRole === User.ROLE_ADMIN ? '报名审核' : '报名审核（只读）', 'pages/AdminAuditPage')
          this.separator()
          this.menuRow('参赛名单', 'pages/AdminRosterPage')
          this.separator()
          this.menuRow('数据统计', 'pages/StatsPage')
          if (this.userRole === User.ROLE_TEACHER) {
            this.separator()
            this.menuRow('比赛结果', 'pages/ResultPage')
          }
        }
        .width('100%')
        .padding({ left: SpacingConstants.SPACE_CARD_PADDING, right: SpacingConstants.SPACE_CARD_PADDING })
        .backgroundColor(ColorConstants.BG_CARD)
        .borderRadius(SpacingConstants.RADIUS_CARD)
        if (this.userRole === User.ROLE_ADMIN) {
          Column() {
            this.menuRow('操作日志', 'pages/AdminLogPage')
            this.separator()
            this.menuRow('数据备份/恢复', 'pages/BackupPage')
            this.separator()
            this.menuRow('成绩导出', 'pages/ExportPage')
            this.separator()
            this.menuRow('账号管理', 'pages/AdminUserPage')
          }
          .width('100%')
          .padding({ left: SpacingConstants.SPACE_CARD_PADDING, right: SpacingConstants.SPACE_CARD_PADDING })
          .backgroundColor(ColorConstants.BG_CARD)
          .borderRadius(SpacingConstants.RADIUS_CARD)
        }
      }
      .width('100%')
    }
  }

  @Builder
  footer() {
    Column({ space: SpacingConstants.SPACE_ITEM }) {
      if (this.showTestEntry) {
        Column() {
          this.menuRow('测试数据', 'pages/TestDataPage')
        }
        .width('100%')
        .padding({ left: SpacingConstants.SPACE_CARD_PADDING, right: SpacingConstants.SPACE_CARD_PADDING })
        .backgroundColor(ColorConstants.BG_CARD)
        .borderRadius(SpacingConstants.RADIUS_CARD)
      }
      Text(AppConstants.VERSION)
        .fontSize(FontConstants.FONT_SMALL)
        .fontColor(ColorConstants.TEXT_WEAK)
        .padding(SpacingConstants.SPACE_ITEM)
        .onClick(() => { this.handleVersionTap(); })
    }
    .width('100%')
    .margin({ top: MinePageTheme.SPACE_HINT })
  }

  @Builder
  expandedTool(title: string, target: string) {
    Button({ type: ButtonType.Normal }) {
      Column({ space: SpacingConstants.SPACE_ITEM }) {
        SymbolGlyph(this.menuSymbol(target))
          .fontSize(HomePageTheme.MENU_ICON_SIZE)
          .fontColor([ColorConstants.PRIMARY])
          .accessibilityLevel('no')
        Text(title)
          .fontSize(FontConstants.FONT_SECTION)
          .fontColor(ColorConstants.TEXT_MAIN)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .height(MinePageTheme.WIDE_TOOL_HEIGHT)
    .padding(SpacingConstants.SPACE_CARD_PADDING)
    .backgroundColor(ColorConstants.BG_CARD)
    .borderRadius(SpacingConstants.RADIUS_CARD)
    .attributeModifier(this.softPress)
    .accessibilityText(title)
    .onClick(() => { this.openPage(target); })
  }

  @Builder
  expandedManagementSection() {
    Column({ space: MinePageTheme.SPACE_SECTION }) {
      Row() {
        this.sectionTitle(this.userRole === User.ROLE_ADMIN ? '管理工作台' : '教学工作台')
      }
      .width('100%')
      .height(MinePageTheme.SECTION_ACTION_HEIGHT)
      GridRow({ columns: 2, gutter: MinePageTheme.WIDE_TOOL_GAP }) {
        GridCol() {
          this.expandedTool(this.userRole === User.ROLE_ADMIN ? '赛事管理' : '赛事管理（只读）', 'pages/AdminEventPage')
        }
        GridCol() {
          this.expandedTool(this.userRole === User.ROLE_ADMIN ? '报名审核' : '报名审核（只读）', 'pages/AdminAuditPage')
        }
        GridCol() { this.expandedTool('参赛名单', 'pages/AdminRosterPage') }
        GridCol() { this.expandedTool('数据统计', 'pages/StatsPage') }
        if (this.userRole === User.ROLE_ADMIN) {
          GridCol() { this.expandedTool('场地管理', 'pages/AdminVenuePage') }
          GridCol() { this.expandedTool('账号管理', 'pages/AdminUserPage') }
          GridCol() { this.expandedTool('操作日志', 'pages/AdminLogPage') }
          GridCol() { this.expandedTool('成绩导出', 'pages/ExportPage') }
          GridCol({ span: 2 }) { this.expandedTool('数据备份/恢复', 'pages/BackupPage') }
        } else {
          GridCol({ span: 2 }) { this.expandedTool('比赛结果', 'pages/ResultPage') }
        }
      }
      .width('100%')
    }
    .width('100%')
  }

  @Builder
  loadErrorBanner() {
    if (this.loadError) {
      Button('数据加载失败，点击重试', { type: ButtonType.Capsule })
        .height(MinePageTheme.SECTION_ACTION_HEIGHT)
        .width('100%')
        .fontSize(FontConstants.FONT_AUX)
        .fontColor(ColorConstants.PRIMARY)
        .backgroundColor(ColorConstants.BG_CARD)
        .onClick(() => { this.loadPageData(); })
    }
  }

  @Builder
  expandedContent() {
    Row({ space: ExpandedLayoutTheme.COLUMN_GAP }) {
      Scroll() {
        Column({ space: MinePageTheme.SPACE_GROUP }) {
          this.expandedProfileCard()
          if (this.userRole === User.ROLE_STUDENT) {
            this.upcomingSection()
          } else {
            this.followedSection()
          }
          this.footer()
        }
        .width('100%')
        .padding({ top: ExpandedLayoutTheme.TOP_PADDING,
          bottom: this.bottomContentInset + MinePageTheme.SPACE_BOTTOM })
      }
      .width(ExpandedLayoutTheme.PROFILE_COLUMN_WIDTH)
      .height('100%')
      .align(Alignment.TopStart)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)

      Scroll() {
        Column({ space: MinePageTheme.SPACE_GROUP }) {
          this.loadErrorBanner()
          if (this.userRole === User.ROLE_ADMIN || this.userRole === User.ROLE_TEACHER) {
            this.expandedManagementSection()
          }
          if (this.userRole === User.ROLE_STUDENT || this.allMyEvents.length > 0) {
            this.myEventsSection()
          }
          if (this.userRole === User.ROLE_STUDENT) {
            this.followedSection()
          }
        }
        .width('100%')
        .padding({ bottom: this.bottomContentInset + MinePageTheme.SPACE_BOTTOM })
      }
      .layoutWeight(1)
      .height('100%')
      .align(Alignment.TopStart)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
    }
    .width('100%')
    .height('100%')
    .constraintSize({ maxWidth: ExpandedLayoutTheme.CONTENT_MAX_WIDTH })
    .padding({ left: ExpandedLayoutTheme.PAGE_PADDING, right: ExpandedLayoutTheme.PAGE_PADDING })
    .alignItems(VerticalAlign.Top)
  }

  @Builder
  compactContent() {
    Scroll() {
      Column({ space: MinePageTheme.SPACE_GROUP }) {
        this.profileRow()
        this.loadErrorBanner()
        if (this.userRole === User.ROLE_STUDENT) {
          this.upcomingSection()
        }
        if (this.userRole === User.ROLE_STUDENT || this.allMyEvents.length > 0) {
          this.myEventsSection()
        }
        this.followedSection()
        this.managementSection()
        this.footer()
      }
      .width('100%')
      .constraintSize({ maxWidth: MinePageTheme.CONTENT_MAX_WIDTH })
      .padding({ left: SpacingConstants.SPACE_PAGE, right: SpacingConstants.SPACE_PAGE,
        top: MinePageTheme.SPACE_TOP, bottom: this.bottomContentInset + MinePageTheme.SPACE_BOTTOM })
    }
    .width('100%')
    .height('100%')
    .scrollBar(BarState.Off)
    .align(Alignment.Top)
    .edgeEffect(EdgeEffect.Spring)
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
  }

  build() {
    Navigation() {
      Column() {
        if (this.isWide) {
          this.expandedContent()
        } else {
          this.compactContent()
        }
      }
      .width('100%')
      .height('100%')
      .backgroundColor(ColorConstants.BG_PAGE)
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
      .onAreaChange((_oldArea: Area, newArea: Area) => {
        this.isWide = Number(newArea.width) >= MinePageTheme.WIDE_CONTENT_MIN;
      })
    }
    .width('100%')
    .height('100%')
    .mode(NavigationMode.Stack)
    .hideBackButton(true)
    .hideToolBar(true)
    .titleMode(NavigationTitleMode.Mini)
    .title({ builder: this.titleBar(), height: AppSurface.HEADER_HEIGHT }, this.pageTitleOptions)
    .backgroundColor(ColorConstants.BG_PAGE)
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
  }
}
