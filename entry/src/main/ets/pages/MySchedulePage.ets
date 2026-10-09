import { AppSurface } from '../common/theme/AppSurface';
import { AppPageHeader } from '../common/components/AppPageHeader';
import { common } from '@kit.AbilityKit';
import { curves } from '@kit.ArkUI';
import { AnimatedCollapse } from '../common/components/AnimatedCollapse';
import { SoftPressModifier } from '../common/theme/SoftPressModifier';
import { EmptyState } from '../common/components/EmptyState';
import { LoadingView } from '../common/components/LoadingView';
import { ColorConstants } from '../common/theme/ColorConstants';
import { FontConstants } from '../common/theme/FontConstants';
import { SpacingConstants } from '../common/theme/SpacingConstants';
import { Logger } from '../common/utils/Logger';
import { BreakpointSystem } from '../common/utils/BreakpointSystem';
import { User } from '../model/User';
import { Schedule } from '../model/Schedule';
import { AuthService } from '../service/AuthService';
import { CalendarAddResult, CalendarService } from '../service/CalendarService';
import { MyScheduledMatch, RegistrationService } from '../service/RegistrationService';
import { EventService } from '../service/EventService';
import { ScheduleGroupExpansion } from '../common/utils/ScheduleGroupExpansion';
import { DateTimeUtil } from '../common/utils/DateTimeUtil';
import { MotionConstants } from '../common/theme/MotionConstants';
import { SportMatchCard } from '../common/components/SportMatchCard';
import { SportFormatPolicy } from '../common/utils/SportFormatPolicy';

const MY_SCHEDULE_TAG: string = 'MySchedulePage';

/** 按日期分组的“我的赛程”视图。 */
class MyScheduleDateGroup {
  public date: string = '';
  public matches: Array<MyScheduledMatch> = [];
  public eventSummary: string = '';
  public schoolSummary: string = '';
}

/**
 * 我的赛程日历：按日期分组展示当前学生已报名且已排期的比赛
 * （比赛时间、场地、对阵双方、比赛状态），点击跳转赛事详情页。
 * 可通过系统日历编辑页添加开赛提醒；学生端赛程/比分须管理员“开始比赛”后才显示内容。
 */
@Entry
@Component
struct MySchedulePage {
  private pageTitleOptions: NavigationTitleOptions = AppSurface.titleOptions();
  @State matchList: Array<MyScheduledMatch> = [];
  @State dateGroups: Array<MyScheduleDateGroup> = [];
  @State expandedDates: Array<string> = [];
  @State isLoading: boolean = true;
  @State loadError: boolean = false;
  @State hasPermission: boolean = false;
  @State isCheckingPermission: boolean = true;
  @State listVersion: number = 0;
  @State isWide: boolean = false;
  @State openingCalendarScheduleId: number = 0;
  private breakpointSystem: BreakpointSystem = new BreakpointSystem();
  private knownDates: Array<string> = [];
  private softPress: SoftPressModifier = new SoftPressModifier();
  private itemKinds: Map<number, string> = new Map<number, string>();

  aboutToAppear(): void {
    this.checkPermission();
    const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
    this.breakpointSystem.register(context, (breakpoint: string): void => {
      this.isWide = this.breakpointSystem.isWideForLayout();
    });
  }

  aboutToDisappear(): void {
    this.breakpointSystem.unregister();
  }

  private async checkPermission(): Promise<void> {
    try {
      const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const user = await AuthService.getCurrentUser(context);
      this.hasPermission = user !== null && user.role === User.ROLE_STUDENT;
      if (this.hasPermission) {
        await this.loadMatches();
      }
    } catch (err) {
      Logger.error(MY_SCHEDULE_TAG, `Check permission failed: ${JSON.stringify(err)}`);
      this.hasPermission = false;
    } finally {
      this.isCheckingPermission = false;
    }
  }

  private async loadMatches(): Promise<void> {
    this.isLoading = true;
    this.loadError = false;
    try {
      const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const user = await AuthService.getCurrentUser(context);
      this.matchList = await RegistrationService.getMyScheduledMatches(context, user === null ? 0 : user.id);
      const eventSchools: Map<number, string> = await this.loadEventSchools(context);
      this.dateGroups = this.buildGroups(eventSchools);
      const dates: Array<string> = this.dateGroups.map((group: MyScheduleDateGroup): string => group.date);
      this.expandedDates = ScheduleGroupExpansion.reconcile(dates, this.knownDates, this.expandedDates,
        ScheduleGroupExpansion.preferredDate(dates, DateTimeUtil.currentMinuteText().substring(0, 10)));
      this.knownDates = dates;
      this.listVersion++;
    } catch (err) {
      Logger.error(MY_SCHEDULE_TAG, `Load my schedule failed: ${JSON.stringify(err)}`);
      this.loadError = true;
      this.getUIContext().getPromptAction().showToast({ message: '加载失败，请重试' });
    } finally {
      this.isLoading = false;
    }
  }

  private goBack(): void {
    this.getUIContext().getRouter().back();
  }

  private openEventDetail(eventId: number): void {
    this.getUIContext().getRouter().pushUrl({
      url: 'pages/EventDetailPage',
      params: { eventId: eventId }
    });
  }

  private async addCalendarReminder(match: MyScheduledMatch): Promise<void> {
    if (this.openingCalendarScheduleId !== 0) {
      return;
    }
    this.openingCalendarScheduleId = match.scheduleId;
    try {
      const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const result: CalendarAddResult = await CalendarService.addMatchReminder(context, match.scheduleId);
      this.getUIContext().getPromptAction().showToast({ message: result.message });
    } catch (err) {
      Logger.error(MY_SCHEDULE_TAG, `Add calendar reminder failed: ${JSON.stringify(err)}`);
      this.getUIContext().getPromptAction().showToast({ message: '暂时无法添加日历提醒，请稍后重试' });
    } finally {
      this.openingCalendarScheduleId = 0;
    }
  }

  private async loadEventSchools(context: common.UIAbilityContext): Promise<Map<number, string>> {
    const schools: Map<number, string> = new Map<number, string>();
    this.itemKinds.clear();
    for (const match of this.matchList) {
      if (schools.has(match.eventId)) {
        continue;
      }
      schools.set(match.eventId, '');
      try {
        const event = await EventService.getEventDetail(context, match.eventId);
        schools.set(match.eventId, event === null ? '' : event.hostSchool.trim());
        const items = await EventService.getItemsByEvent(context, match.eventId);
        for (const item of items) {
          this.itemKinds.set(item.id, SportFormatPolicy.kind(item));
        }
      } catch (err) {
        Logger.warn(MY_SCHEDULE_TAG, `Load schedule school failed: ${JSON.stringify(err)}`);
      }
    }
    return schools;
  }

  private buildGroups(eventSchools: Map<number, string>): Array<MyScheduleDateGroup> {
    const groups: Array<MyScheduleDateGroup> = [];
    for (const match of this.matchList) {
      const date: string = match.matchTime.length >= 10 ? match.matchTime.substring(0, 10) : match.matchTime;
      let group: MyScheduleDateGroup | undefined =
        groups.find((item: MyScheduleDateGroup): boolean => item.date === date);
      if (group === undefined) {
        group = new MyScheduleDateGroup();
        group.date = date;
        groups.push(group);
      }
      group.matches.push(match);
    }
    for (const group of groups) {
      const eventIds: Array<number> = [];
      const eventNames: Array<string> = [];
      const schools: Array<string> = [];
      for (const match of group.matches) {
        if (!eventIds.includes(match.eventId)) {
          eventIds.push(match.eventId);
          eventNames.push(match.eventName);
        }
        const school: string = eventSchools.get(match.eventId) || '';
        if (school !== '' && !schools.includes(school)) {
          schools.push(school);
        }
      }
      group.eventSummary = eventNames.length > 1 ? `${eventNames[0]} 等 ${eventNames.length} 项赛事` :
        (eventNames.length > 0 ? eventNames[0] : '赛事待确认');
      group.schoolSummary = schools.length > 0 ? schools.join('、') : '主办学校未填写';
    }
    return groups;
  }

  private isDateExpanded(date: string): boolean {
    return this.expandedDates.includes(date);
  }

  private toggleDate(date: string): void {
    this.expandedDates = ScheduleGroupExpansion.toggle(this.expandedDates, date);
  }

  private getMatchTimeText(matchTime: string): string {
    return matchTime.length >= 16 ? matchTime.substring(11, 16) : matchTime;
  }

  private getStatusLabel(status: string): string {
    if (status === Schedule.STATUS_FINISHED) {
      return '已完赛';
    }
    if (status === Schedule.STATUS_SCHEDULED) {
      return '已排期';
    }
    return '未排期';
  }

  private getStatusColor(status: string): ResourceColor {
    if (status === Schedule.STATUS_FINISHED) {
      return ColorConstants.SUCCESS;
    }
    if (status === Schedule.STATUS_SCHEDULED) {
      return ColorConstants.TEXT_SUB;
    }
    return ColorConstants.WARNING;
  }

  @Builder
  header() {
    AppPageHeader({
      title: '我的赛程',
      onBack: (): void => { this.goBack(); }
    })
  }

  @Builder
  matchDetails(match: MyScheduledMatch) {
    Column({ space: SpacingConstants.SPACE_ITEM }) {
      Text(match.eventName)
        .fontSize(FontConstants.FONT_CARD_TITLE)
        .fontWeight(FontWeight.Medium)
        .fontColor(ColorConstants.TEXT_MAIN)
        .width('100%')
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
      Text(match.eventItemName)
        .fontSize(FontConstants.FONT_AUX)
        .fontColor(ColorConstants.TEXT_SUB)
        .width('100%')
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })

      SportMatchCard({
        kind: this.itemKinds.get(match.eventItemId) || 'general',
        teamAName: match.teamAName,
        teamBName: match.teamBName,
        scoreText: match.scoreText,
        status: match.status,
        timeText: `第 ${match.round} 轮 · ${this.getMatchTimeText(match.matchTime)}`,
        venueName: match.venueName,
        hasOpponents: match.teamAName !== '待定' && match.teamBName !== '待定'
      })
    }
    .width('100%')
    .onClick(() => {
      this.openEventDetail(match.eventId);
    })
  }

  @Builder
  matchRow(match: MyScheduledMatch) {
    Column({ space: SpacingConstants.SPACE_CARD }) {
      this.matchDetails(match)

      if (CalendarService.canAddReminder(match)) {
        Button(this.openingCalendarScheduleId === match.scheduleId ? '正在打开日历…' : '添加到系统日历')
          .width('100%')
          .height(SpacingConstants.HEIGHT_BUTTON)
          .fontSize(FontConstants.FONT_AUX)
          .fontColor(ColorConstants.PRIMARY)
          .backgroundColor(ColorConstants.BG_SECONDARY)
          .borderRadius(SpacingConstants.RADIUS_BUTTON)
          .enabled(this.openingCalendarScheduleId === 0)
          .onClick(() => {
            this.addCalendarReminder(match);
          })
      }
    }
    .width('100%')
    .padding(SpacingConstants.SPACE_CARD_PADDING)
    .backgroundColor(ColorConstants.BG_CARD)
    .borderRadius(SpacingConstants.RADIUS_CARD)
  }

  @Builder
  dateGroup(group: MyScheduleDateGroup) {
    Column() {
      Button({ type: ButtonType.Normal }) {
        Column({ space: SpacingConstants.SPACE_ITEM }) {
          Row({ space: SpacingConstants.SPACE_ITEM }) {
            Text(group.date)
              .fontSize(FontConstants.FONT_CARD_TITLE)
              .fontWeight(FontWeight.Medium)
              .fontColor(ColorConstants.TEXT_MAIN)
              .layoutWeight(1)
            Text(`${group.matches.length} 场`)
              .fontSize(FontConstants.FONT_AUX)
              .fontColor(ColorConstants.TEXT_WEAK)
            SymbolGlyph($r('sys.symbol.chevron_down'))
              .fontSize(AppSurface.ICON_SIZE)
              .fontColor([ColorConstants.TEXT_WEAK])
              .rotate({ angle: this.isDateExpanded(group.date) ? 180 : 0 })
              .animation({ curve: curves.springMotion(MotionConstants.EXPAND_RESPONSE, MotionConstants.EXPAND_DAMPING) })
          }
          .width('100%')
          Text(group.eventSummary)
            .fontSize(FontConstants.FONT_AUX)
            .fontColor(ColorConstants.TEXT_SUB)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
          Text(group.schoolSummary)
            .fontSize(FontConstants.FONT_SMALL)
            .fontColor(ColorConstants.TEXT_WEAK)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
        }
        .width('100%')
      }
      .width('100%')
      .constraintSize({ minHeight: AppSurface.TOUCH_SIZE })
      .padding(SpacingConstants.SPACE_CARD_PADDING)
      .backgroundColor(ColorConstants.BG_CARD)
      .borderRadius(SpacingConstants.RADIUS_CARD)
      .attributeModifier(this.softPress)
      .accessibilityText(`${group.date}，${group.eventSummary}，${group.schoolSummary}，${group.matches.length} 场，` +
        (this.isDateExpanded(group.date) ? '已展开，点击收起' : '已收起，点击展开'))
      .onClick(() => { this.toggleDate(group.date); })

      AnimatedCollapse({
        expanded: this.isDateExpanded(group.date),
        content: () => { this.dateMatches(group); }
      })
    }
    .width('100%')
    .clip(true)
  }

  @Builder
  dateMatches(group: MyScheduleDateGroup) {
    Column({ space: SpacingConstants.SPACE_CARD }) {
      ForEach(group.matches, (match: MyScheduledMatch) => {
        this.matchRow(match)
      }, (match: MyScheduledMatch) => `${this.listVersion}_${match.eventItemId}_${match.scheduleId}`)
    }
    .width('100%')
    .padding({ top: SpacingConstants.SPACE_CARD })
  }

  build() {
    Navigation() {
      Column() {
        if (this.hasPermission && !this.isLoading && !this.loadError && this.matchList.length > 0) {
          Text('赛程调整后，请同步修改系统日历')
            .fontSize(FontConstants.FONT_AUX)
            .fontColor(ColorConstants.TEXT_SUB)
            .width('100%')
            .constraintSize({ maxWidth: SpacingConstants.LAYOUT_MAX_WIDTH })
            .alignSelf(ItemAlign.Center)
            .padding({
              left: SpacingConstants.SPACE_PAGE,
              right: SpacingConstants.SPACE_PAGE,
              top: SpacingConstants.SPACE_CARD
            })
        }

        if (this.isCheckingPermission) {
          LoadingView({ text: '校验权限中…' })
            .layoutWeight(1)
        } else if (!this.hasPermission) {
          EmptyState({
            message: '无权限访问',
            description: '我的赛程入口仅学生可用',
            actionText: '返回',
            onAction: (): void => {
              this.goBack();
            }
          })
            .layoutWeight(1)
        } else if (this.isLoading) {
          LoadingView({ text: '加载中…' })
            .layoutWeight(1)
        } else if (this.loadError) {
          EmptyState({
            message: '加载失败',
            description: '赛程数据读取异常，请重试',
            actionText: '重试',
            onAction: (): void => {
              this.loadMatches();
            }
          })
            .layoutWeight(1)
        } else if (this.matchList.length === 0) {
          EmptyState({
            message: '暂无赛程安排',
            description: '报名审核通过且赛事开始后，这里会按日期展示你的比赛'
          })
            .layoutWeight(1)
        } else if (this.isWide) {
          Scroll() {
            GridRow({
              columns: 2,
              gutter: { x: SpacingConstants.SPACE_CARD, y: SpacingConstants.SPACE_CARD }
            }) {
              ForEach(this.dateGroups, (group: MyScheduleDateGroup) => {
                GridCol({ span: 1 }) {
                  this.dateGroup(group)
                }
              }, (group: MyScheduleDateGroup) => `${this.listVersion}_${group.date}`)
            }
            .width('100%')
            .padding({
              left: SpacingConstants.SPACE_PAGE,
              right: SpacingConstants.SPACE_PAGE,
              top: SpacingConstants.SPACE_CARD,
              bottom: SpacingConstants.SPACE_CARD
            })
          }
          .layoutWeight(1)
          .align(Alignment.TopStart)
          .scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring)
          .alignSelf(ItemAlign.Center)
          .constraintSize({ maxWidth: SpacingConstants.LAYOUT_MAX_WIDTH })
        } else {
          List({ space: SpacingConstants.SPACE_CARD }) {
            ForEach(this.dateGroups, (group: MyScheduleDateGroup) => {
              ListItem() {
                this.dateGroup(group)
              }
            }, (group: MyScheduleDateGroup) => `${this.listVersion}_${group.date}`)
          }
          .width('100%')
          .layoutWeight(1)
          .scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring)
          .alignSelf(ItemAlign.Center)
          .constraintSize({ maxWidth: SpacingConstants.LAYOUT_MAX_WIDTH })
          .padding({
            left: SpacingConstants.SPACE_PAGE,
            right: SpacingConstants.SPACE_PAGE,
            top: SpacingConstants.SPACE_CARD,
            bottom: SpacingConstants.SPACE_CARD
          })
        }
      }
      .width('100%')
      .height('100%')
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
