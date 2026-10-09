import { common } from '@kit.AbilityKit';
import { ScheduleAccordion, SectionSize } from '../common/components/ScheduleAccordion';
import { ScheduleMotionPolicy } from '../common/utils/ScheduleMotionPolicy';
import { SoftPressModifier } from '../common/theme/SoftPressModifier';
import { EmptyState } from '../common/components/EmptyState';
import { LoadingView } from '../common/components/LoadingView';
import { ColorConstants } from '../common/theme/ColorConstants';
import { FontConstants } from '../common/theme/FontConstants';
import { SpacingConstants } from '../common/theme/SpacingConstants';
import { Logger } from '../common/utils/Logger';
import { BreakpointSystem } from '../common/utils/BreakpointSystem';
import { Schedule } from '../model/Schedule';
import { Event } from '../model/Event';
import { EventItem } from '../model/EventItem';
import { Venue } from '../model/Venue';
import { ScheduleService } from '../service/ScheduleService';
import { EventService } from '../service/EventService';
import { Team } from '../model/Team';
import { VenueService } from '../service/VenueService';
import { ResultService } from '../service/ResultService';
import { MotionConstants } from '../common/theme/MotionConstants';
import { LiveViewService } from '../service/LiveViewService';
import { EventPresentation } from '../common/utils/EventPresentation';
import { ScheduleFollowPresentation } from '../common/utils/ScheduleFollowPresentation';
import { MatchPresentation } from '../common/utils/MatchPresentation';
import { ScheduleGroupExpansion } from '../common/utils/ScheduleGroupExpansion';
import { AppSurface } from '../common/theme/AppSurface';
import { SurfaceModifier } from '../common/theme/SurfaceModifier';
import { ExpandedLayoutTheme } from '../common/theme/ExpandedLayoutTheme';
import { SportMatchCard } from '../common/components/SportMatchCard';
import { SportFormatPolicy } from '../common/utils/SportFormatPolicy';
import { SportVisualTheme } from '../common/theme/SportVisualTheme';
import { SportMatchTheme } from '../common/theme/SportMatchTheme';

const ONGOING_TAG: string = 'OngoingPage';

/** 学生端赛程行：已拼好展示字段。 */
class ScheduleViewRow {
  public scheduleId: number = 0;
  public eventItemId: number = 0;
  public round: number = 1;
  public teamAName: string = '';
  public teamBName: string = '';
  public matchTime: string = '';
  public venueName: string = '';
  public status: string = Schedule.STATUS_SCHEDULED;
  public scoreText: string = '待定';
  public hasOpponents: boolean = false;
}

/** 一个已有赛程赛事下的单个团体项目及其赛程行。 */
class OngoingEventGroup {
  public eventId: number = 0;
  public eventStatus: string = Event.STATUS_ONGOING;
  public eventName: string = '';
  public hostSchool: string = '';
  public isInterSchool: boolean = false;
  public isDemo: boolean = false;
  public eventItemId: number = 0;
  public eventItemName: string = '';
  public item: EventItem = new EventItem();
  public rows: Array<ScheduleViewRow> = [];
}

/**
 * 赛程 Tab：显示已排期赛事的赛程（轮次/对阵/时间/场地/比分）。
 * 未完赛显示“待定”，完赛显示比分；顶部提供“结果与排名”入口。
 */
@Component
export struct OngoingPage {
  @Prop bottomContentInset: number = 0;
  /** 首页容器在页面显示或 Tab 切换时 +1，用于刷新列表 */
  @Prop @Watch('onRefreshVersionChange') refreshVersion: number = 0;
  @State groups: Array<OngoingEventGroup> = [];
  @State isLoading: boolean = true;
  @State loadError: boolean = false;
  @State listVersion: number = 0;
  @State isWide: boolean = false;
  @State selectedGroupKey: string = '';
  @State expandedGroupKeys: Array<string> = [];
  @State collapsedRoundKeys: Array<string> = [];
  @State contentVisible: boolean = false;
  @State detailVisible: boolean = true;
  @State pressedGroupKey: string = '';
  @State currentTime: number = Date.now();
  private followClockTimer: number = -1;
  private pageVisible: boolean = false;
  private detailTransitionTimer: number = -1;
  private pressFeedbackTimer: number = -1;
  private contentTransitionTimer: number = -1;
  private breakpointSystem: BreakpointSystem = new BreakpointSystem();
  private knownGroupKeys: Array<string> = [];
  private softPress: SoftPressModifier = new SoftPressModifier();
  private pageTitleOptions: NavigationTitleOptions = AppSurface.titleOptions();
  private resultsSurface: SurfaceModifier = new SurfaceModifier('control', true);
  private groupMeasurements: Map<string, SectionSize[]> = new Map();

  aboutToAppear(): void {
    this.pageVisible = true;
    this.startFollowClock();
    this.loadPageData();
    const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
    this.breakpointSystem.register(context, (breakpoint: string): void => {
      this.isWide = this.breakpointSystem.isWideForLayout();
    });
  }

  aboutToDisappear(): void {
    this.pageVisible = false;
    this.stopFollowClock();
    this.breakpointSystem.unregister();
    this.clearTransitionTimers();
  }

  private onRefreshVersionChange(): void {
    this.currentTime = Date.now();
    this.loadPageData();
  }

  private startFollowClock(): void {
    this.stopFollowClock();
    this.currentTime = Date.now();
    this.followClockTimer = setInterval((): void => {
      this.currentTime = Date.now();
      this.groups = this.orderGroups(this.groups);
    }, 60 * 1000);
  }

  private stopFollowClock(): void {
    if (this.followClockTimer >= 0) {
      clearInterval(this.followClockTimer);
      this.followClockTimer = -1;
    }
  }

  private canFollowGroup(group: OngoingEventGroup): boolean {
    return group.rows.some((row: ScheduleViewRow): boolean =>
      ScheduleFollowPresentation.canStart(row.matchTime, row.status, row.hasOpponents, this.currentTime));
  }

  private orderGroups(groups: Array<OngoingEventGroup>): Array<OngoingEventGroup> {
    const ordered: Array<OngoingEventGroup> = groups.slice();
    ordered.sort((first: OngoingEventGroup, second: OngoingEventGroup): number => {
      const firstPriority: number = this.groupPriority(first);
      const secondPriority: number = this.groupPriority(second);
      if (firstPriority !== secondPriority) {
        return firstPriority - secondPriority;
      }
      return first.eventId !== second.eventId ? first.eventId - second.eventId : first.eventItemId - second.eventItemId;
    });
    return ordered;
  }

  private groupPriority(group: OngoingEventGroup): number {
    if (group.eventStatus === Event.STATUS_FINISHED || this.isItemFinished(group)) {
      return 3;
    }
    if (this.canFollowGroup(group)) {
      return 0;
    }
    return group.eventStatus === Event.STATUS_ONGOING ? 1 : 2;
  }

  private groupStatusText(group: OngoingEventGroup): string {
    if (group.eventStatus === Event.STATUS_FINISHED || this.isItemFinished(group)) {
      return '项目已结束';
    }
    return group.eventStatus === Event.STATUS_ONGOING ? '进行中' : '即将开赛';
  }

  private async loadPageData(): Promise<void> {
    this.isLoading = true;
    this.loadError = false;
    this.contentVisible = false;
    if (this.contentTransitionTimer >= 0) {
      clearTimeout(this.contentTransitionTimer);
      this.contentTransitionTimer = -1;
    }
    try {
      const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const events: Array<Event> = await EventService.getEventList(context);
      await LiveViewService.refresh(context);
      const venues: Array<Venue> = await VenueService.getVenues(context);
      const groups: Array<OngoingEventGroup> = [];
      for (const event of events) {
        if (![Event.STATUS_NOT_STARTED, Event.STATUS_CLOSED, Event.STATUS_ONGOING,
          Event.STATUS_FINISHED].includes(event.status)) {
          continue;
        }
        const items: Array<EventItem> = await EventService.getItemsByEvent(context, event.id);
        for (const item of items) {
          if (item.type !== EventItem.TYPE_TEAM) {
            continue;
          }
          const schedules: Array<Schedule> = await ScheduleService.getScheduleByEventItem(context, item.id);
          if (schedules.length === 0) {
            continue;
          }
          const group: OngoingEventGroup = new OngoingEventGroup();
          group.eventId = event.id;
          group.eventStatus = event.status;
          group.eventName = EventPresentation.displayName(event);
          group.hostSchool = event.hostSchool.trim();
          group.isInterSchool = event.isInterSchool;
          group.isDemo = EventPresentation.isDemo(event);
          group.eventItemId = item.id;
          group.eventItemName = item.name;
          group.item = item;
          const teams: Array<Team> = await ScheduleService.getTeamsByEventItem(context, item.id);
          for (const schedule of schedules) {
            const row: ScheduleViewRow = new ScheduleViewRow();
            row.scheduleId = schedule.id;
            row.eventItemId = item.id;
            row.round = schedule.round;
            row.teamAName = MatchPresentation.teamName(this.findTeamName(teams, schedule.teamAId),
              event.hostSchool, MatchPresentation.isMultiSchoolDemo(event));
            row.teamBName = MatchPresentation.teamName(this.findTeamName(teams, schedule.teamBId),
              event.hostSchool, MatchPresentation.isMultiSchoolDemo(event));
            row.hasOpponents = schedule.teamAId !== null && schedule.teamBId !== null &&
              schedule.teamAId !== schedule.teamBId;
            row.matchTime = schedule.matchTime === '' ? '时间待定' : schedule.matchTime;
            row.venueName = this.findVenueName(venues, schedule.venueId);
            row.status = schedule.status;
            const matchResult = await ResultService.getResultBySchedule(context, schedule.id);
            if (matchResult !== null && matchResult.scoreA !== null && matchResult.scoreB !== null) {
              row.scoreText = `${matchResult.scoreA} : ${matchResult.scoreB}`;
            }
            group.rows.push(row);
          }
          groups.push(group);
        }
      }
      this.currentTime = Date.now();
      this.groups = this.orderGroups(groups);
      this.groupMeasurements.clear();
      const groupKeys: Array<string> = this.groups.map((group: OngoingEventGroup): string => this.getGroupKey(group));
      this.expandedGroupKeys = ScheduleGroupExpansion.reconcile(groupKeys, this.knownGroupKeys,
        this.expandedGroupKeys, groupKeys.length > 0 ? groupKeys[0] : '');
      this.knownGroupKeys = groupKeys;
      this.collapsedRoundKeys = this.collapsedRoundKeys.filter((key: string): boolean =>
        this.groups.some((group: OngoingEventGroup): boolean => this.getRounds(group.rows).some((round: number): boolean =>
          this.getRoundKey(group, round) === key)));
      if (this.selectedGroupKey === '' || !groups.some((group: OngoingEventGroup): boolean =>
        this.getGroupKey(group) === this.selectedGroupKey)) {
        this.selectedGroupKey = this.groups.length > 0 ? this.getGroupKey(this.groups[0]) : '';
      }
      this.listVersion++;
    } catch (err) {
      Logger.error(ONGOING_TAG, `Load ongoing schedules failed: ${JSON.stringify(err)}`);
      this.loadError = true;
      this.getUIContext().getPromptAction().showToast({ message: '加载失败，请重试' });
    } finally {
      this.isLoading = false;
      if (this.loadError || !this.pageVisible) {
        this.contentVisible = false;
      } else {
        this.contentVisible = false;
        this.contentTransitionTimer = setTimeout(() => {
          this.contentVisible = true;
          this.contentTransitionTimer = -1;
        }, 16);
      }
    }
  }

  private clearTransitionTimers(): void {
    if (this.detailTransitionTimer >= 0) {
      clearTimeout(this.detailTransitionTimer);
      this.detailTransitionTimer = -1;
    }
    if (this.pressFeedbackTimer >= 0) {
      clearTimeout(this.pressFeedbackTimer);
      this.pressFeedbackTimer = -1;
    }
    if (this.contentTransitionTimer >= 0) {
      clearTimeout(this.contentTransitionTimer);
      this.contentTransitionTimer = -1;
    }
  }

  private selectGroup(group: OngoingEventGroup): void {
    const nextKey: string = this.getGroupKey(group);
    if (nextKey === this.selectedGroupKey) {
      this.triggerPressFeedback(nextKey);
      return;
    }
    if (this.detailTransitionTimer >= 0) {
      clearTimeout(this.detailTransitionTimer);
      this.detailTransitionTimer = -1;
    }
    this.selectedGroupKey = nextKey;
    this.detailVisible = false;
    this.triggerPressFeedback(nextKey);
    this.detailTransitionTimer = setTimeout(() => {
      this.detailVisible = true;
      this.detailTransitionTimer = -1;
    }, MotionConstants.FAST);
  }

  private triggerPressFeedback(groupKey: string): void {
    if (this.pressFeedbackTimer >= 0) {
      clearTimeout(this.pressFeedbackTimer);
      this.pressFeedbackTimer = -1;
    }
    this.pressedGroupKey = groupKey;
    this.pressFeedbackTimer = setTimeout(() => {
      this.pressedGroupKey = '';
      this.pressFeedbackTimer = -1;
    }, MotionConstants.FAST);
  }

  private findTeamName(teams: Array<Team>, teamId: number | null): string {
    if (teamId === null) {
      return '待定';
    }
    for (const team of teams) {
      if (team.id === teamId && team.name !== '') {
        return team.name;
      }
    }
    return '待定';
  }

  private formatMatchTime(value: string): string {
    if (value === '' || value === '时间待定') {
      return '时间待定';
    }
    const parts: Array<string> = value.split(' ');
    if (parts.length > 1) {
      const dateParts: Array<string> = parts[0].split('-');
      if (dateParts.length === 3) {
        return `${dateParts[1]}月${dateParts[2]}日 ${parts[1]}`;
      }
    }
    return value;
  }

  private findVenueName(venues: Array<Venue>, venueId: number | null): string {
    if (venueId === null) {
      return '场地待定';
    }
    for (const venue of venues) {
      if (venue.id === venueId) {
        return venue.name;
      }
    }
    return '未知场地';
  }

  private getRounds(rows: Array<ScheduleViewRow>): Array<number> {
    const rounds: Array<number> = [];
    for (const row of rows) {
      if (!rounds.includes(row.round)) {
        rounds.push(row.round);
      }
    }
    rounds.sort((first: number, second: number): number => first - second);
    return rounds;
  }

  private getRowsByRound(rows: Array<ScheduleViewRow>, round: number): Array<ScheduleViewRow> {
    return rows.filter((row: ScheduleViewRow): boolean => row.round === round);
  }

  private isItemFinished(group: OngoingEventGroup): boolean {
    return group.rows.length > 0 && group.rows.every((row: ScheduleViewRow): boolean =>
      row.status === Schedule.STATUS_FINISHED);
  }

  private getGroupKey(group: OngoingEventGroup): string {
    return `${group.eventId}_${group.eventItemId}`;
  }

  private isGroupExpanded(group: OngoingEventGroup): boolean {
    return this.isWide || this.expandedGroupKeys.includes(this.getGroupKey(group));
  }

  private toggleGroup(group: OngoingEventGroup): void {
    this.getUIContext().animateTo({ duration: ScheduleMotionPolicy.duration(this.groupExpansionDistance(group)),
      curve: MotionConstants.SCHEDULE_EXPAND_EASING }, (): void => {
      this.expandedGroupKeys = ScheduleGroupExpansion.toggle(this.expandedGroupKeys, this.getGroupKey(group));
    });
  }

  private getRoundKey(group: OngoingEventGroup, round: number): string {
    return `${this.getGroupKey(group)}_round_${round}`;
  }

  private isRoundExpanded(group: OngoingEventGroup, round: number): boolean {
    return !this.collapsedRoundKeys.includes(this.getRoundKey(group, round));
  }

  private toggleRound(group: OngoingEventGroup, round: number): void {
    const sizes: SectionSize[] = this.groupMeasurements.get(this.getGroupKey(group)) ?? [];
    const size: SectionSize | undefined = sizes.find((value: SectionSize): boolean => value.key === round);
    this.getUIContext().animateTo({ duration: ScheduleMotionPolicy.duration(size === undefined ? 0 : size.body),
      curve: MotionConstants.SCHEDULE_EXPAND_EASING }, (): void => {
      this.collapsedRoundKeys = ScheduleGroupExpansion.toggle(this.collapsedRoundKeys, this.getRoundKey(group, round));
    });
  }

  private groupExpansionDistance(group: OngoingEventGroup): number {
    const sizes: SectionSize[] = this.groupMeasurements.get(this.getGroupKey(group)) ?? [];
    const expanded: number[] = this.getExpandedSections(group);
    return sizes.reduce((height: number, size: SectionSize): number =>
      height + size.header + (expanded.includes(size.key) ? size.body : 0),
      SpacingConstants.SPACE_CARD_PADDING + Math.max(0, sizes.length - 1) * SpacingConstants.SPACE_CARD);
  }

  private getCardSections(group: OngoingEventGroup): number[] {
    return group.rows.length === 0 ? [0] : this.getRounds(group.rows);
  }

  private getExpandedSections(group: OngoingEventGroup): number[] {
    const sections: number[] = this.getCardSections(group);
    return sections.filter((round: number): boolean => sections.length === 1 || this.isRoundExpanded(group, round));
  }

  private getSelectedGroup(): OngoingEventGroup | null {
    for (const group of this.groups) {
      if (this.getGroupKey(group) === this.selectedGroupKey) {
        return group;
      }
    }
    return this.groups.length > 0 ? this.groups[0] : null;
  }

  private selectedDetailGroups(): Array<OngoingEventGroup> {
    const group: OngoingEventGroup | null = this.getSelectedGroup();
    return group === null ? [] : [group];
  }

  @Builder
  matchRow(row: ScheduleViewRow, group: OngoingEventGroup) {
    SportMatchCard({
      kind: SportFormatPolicy.kind(group.item),
      teamAName: row.teamAName,
      teamBName: row.teamBName,
      scoreText: row.scoreText,
      status: row.status,
      timeText: this.formatMatchTime(row.matchTime),
      venueName: row.venueName,
      hasOpponents: row.hasOpponents
    })
  }

  @Builder
  roundHeader(group: OngoingEventGroup, round: number) {
    if (this.getRounds(group.rows).length > 1) {
      Button({ type: ButtonType.Normal }) {
        Row({ space: SpacingConstants.SPACE_ITEM }) {
          Text(`第 ${round} 轮`)
            .fontSize(FontConstants.FONT_SECTION)
            .fontWeight(FontWeight.Medium)
            .fontColor(ColorConstants.TEXT_SUB)
            .layoutWeight(1)
          Text(`${this.getRowsByRound(group.rows, round).length} 场`)
            .fontSize(FontConstants.FONT_AUX)
            .fontColor(ColorConstants.TEXT_WEAK)
          SymbolGlyph($r('sys.symbol.chevron_down'))
            .fontSize(FontConstants.FONT_SMALL)
            .fontColor([ColorConstants.TEXT_WEAK])
            .rotate({ angle: this.isRoundExpanded(group, round) ? 180 : 0 })
        }
        .width('100%')
      }
      .width('100%')
      .constraintSize({ minHeight: AppSurface.TOUCH_SIZE })
      .padding({ left: SpacingConstants.SPACE_ITEM, right: SpacingConstants.SPACE_ITEM })
      .backgroundColor(ColorConstants.BG_SECONDARY)
      .borderRadius(SpacingConstants.RADIUS_CONTROL)
      .attributeModifier(this.softPress)
      .accessibilityText(`第 ${round} 轮，${this.getRowsByRound(group.rows, round).length} 场，` +
        (this.isRoundExpanded(group, round) ? '已展开，点击收起' : '已收起，点击展开'))
      .onClick(() => { this.toggleRound(group, round); })
    }
  }

  @Builder
  roundMatches(group: OngoingEventGroup, round: number) {
    Column({ space: SpacingConstants.SPACE_CARD }) {
      ForEach(this.getRowsByRound(group.rows, round), (row: ScheduleViewRow, rowIndex: number) => {
        this.matchRow(row, group)
        if (rowIndex < this.getRowsByRound(group.rows, round).length - 1) {
          Divider().color(ColorConstants.LINE).strokeWidth(SpacingConstants.LINE_WIDTH)
        }
      }, (row: ScheduleViewRow) => `${this.listVersion}_${row.eventItemId}_${row.round}_${row.scheduleId}`)
    }
    .width('100%')
    .padding({ top: this.getRounds(group.rows).length > 1 ? SpacingConstants.SPACE_CARD : 0 })
  }

  @Builder
  groupSummary(group: OngoingEventGroup) {
    Column({ space: SpacingConstants.SPACE_CARD }) {
      Row({ space: SpacingConstants.SPACE_CARD }) {
        Image(SportVisualTheme.icon(SportFormatPolicy.kind(group.item)))
          .width(SportMatchTheme.SPORT_ICON)
          .height(SportMatchTheme.SPORT_ICON)
          .supportSvg2(true)
          .colorFilter(SportVisualTheme.tint(ColorConstants.PRIMARY))
        Column({ space: SpacingConstants.SPACE_ITEM }) {
          Text(group.eventName)
            .fontSize(FontConstants.FONT_CARD_TITLE)
            .fontWeight(FontWeight.Medium)
            .fontColor(ColorConstants.TEXT_MAIN)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
          Text(group.eventItemName)
            .fontSize(FontConstants.FONT_AUX)
            .fontColor(ColorConstants.TEXT_SUB)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
          if (group.item.formatCode !== '' && SportFormatPolicy.label(group.item) !== group.item.name) {
            Text(SportFormatPolicy.label(group.item))
              .fontSize(FontConstants.FONT_SMALL)
              .fontColor(ColorConstants.PRIMARY)
              .width('100%')
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
        }
        .layoutWeight(1)
        if (!this.isWide) {
          SymbolGlyph($r('sys.symbol.chevron_down'))
            .fontSize(AppSurface.ICON_SIZE)
            .fontColor([ColorConstants.TEXT_WEAK])
            .rotate({ angle: this.isGroupExpanded(group) ? 180 : 0 })
        }
      }
      .width('100%')

      Row({ space: SpacingConstants.SPACE_ITEM }) {
        Text(group.hostSchool === '' ? '主办学校未填写' : group.hostSchool)
          .fontSize(FontConstants.FONT_AUX)
          .fontColor(ColorConstants.TEXT_SUB)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        if (group.isInterSchool) {
          Text('校际')
            .fontSize(FontConstants.FONT_SMALL)
            .fontColor(ColorConstants.PRIMARY)
        }
        if (group.isDemo) {
          Text('演示')
            .fontSize(FontConstants.FONT_SMALL)
            .fontColor(ColorConstants.TEXT_WEAK)
        }
      }
      .width('100%')

      Row({ space: SpacingConstants.SPACE_ITEM }) {
        Text(this.groupStatusText(group))
          .fontSize(FontConstants.FONT_SMALL)
          .fontColor(group.eventStatus === Event.STATUS_ONGOING && !this.isItemFinished(group) ?
            ColorConstants.SUCCESS : ColorConstants.TEXT_WEAK)
        Text(`${group.rows.length} 场对阵`)
          .fontSize(FontConstants.FONT_SMALL)
          .fontColor(ColorConstants.TEXT_WEAK)
      }
      .width('100%')
    }
    .width('100%')
  }

  @Builder
  eventCard(group: OngoingEventGroup) {
    ScheduleAccordion({
      expanded: this.isGroupExpanded(group),
      sections: this.getCardSections(group),
      expandedSections: this.getExpandedSections(group),
      onContentMeasured: (sizes: SectionSize[]): void => {
        this.groupMeasurements.set(this.getGroupKey(group), sizes);
      },
      header: () => { this.eventHeader(group); },
      sectionHeader: (round: number) => { this.roundHeader(group, round); },
      sectionBody: (round: number) => { this.eventSectionBody(group, round); }
    })
  }

  @Builder
  eventHeader(group: OngoingEventGroup) {
    if (this.isWide) {
      this.groupSummary(group)
    } else {
      Button({ type: ButtonType.Normal }) {
        this.groupSummary(group)
      }
      .width('100%')
      .constraintSize({ minHeight: AppSurface.TOUCH_SIZE })
      .padding(0)
      .backgroundColor(Color.Transparent)
      .borderRadius(SpacingConstants.RADIUS_CONTROL)
      .attributeModifier(this.softPress)
      .accessibilityText(`${group.eventName}，${group.eventItemName}，${group.hostSchool}，${group.rows.length} 场，` +
        (this.isGroupExpanded(group) ? '已展开，点击收起' : '已收起，点击展开'))
      .onClick(() => { this.toggleGroup(group); })
    }
  }

  @Builder
  eventSectionBody(group: OngoingEventGroup, round: number) {
    if (group.rows.length === 0) {
      Text('当前项目暂未生成赛程')
        .fontSize(FontConstants.FONT_BODY)
        .fontColor(ColorConstants.TEXT_WEAK)
        .width('100%')
        .padding({ top: SpacingConstants.SPACE_ITEM, bottom: SpacingConstants.SPACE_ITEM })
    } else {
      this.roundMatches(group, round)
    }
  }

  @Builder
  groupSelector(group: OngoingEventGroup) {
    Button({ type: ButtonType.Normal }) {
      Row({ space: SpacingConstants.SPACE_CARD }) {
        Image(SportVisualTheme.icon(SportFormatPolicy.kind(group.item)))
          .width(ExpandedLayoutTheme.SELECTOR_ICON_SIZE)
          .height(ExpandedLayoutTheme.SELECTOR_ICON_SIZE)
          .supportSvg2(true)
          .colorFilter(SportVisualTheme.tint(this.getGroupKey(group) === this.selectedGroupKey ?
            ColorConstants.PRIMARY : ColorConstants.TEXT_SUB))
          .margin({ top: SpacingConstants.SPACE_ITEM })
          .accessibilityLevel('no')
        Column({ space: SpacingConstants.SPACE_ITEM }) {
          Text(group.eventName)
            .fontSize(FontConstants.FONT_SECTION)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.getGroupKey(group) === this.selectedGroupKey ?
              ColorConstants.PRIMARY : ColorConstants.TEXT_MAIN)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
          Text(group.eventItemName + (group.isInterSchool ? ' · 校际' : '') + (group.isDemo ? ' · 演示' : ''))
            .fontSize(FontConstants.FONT_SMALL)
            .fontColor(ColorConstants.TEXT_SUB)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
          Text(group.hostSchool === '' ? '主办学校未填写' : group.hostSchool)
            .fontSize(FontConstants.FONT_SMALL)
            .fontColor(ColorConstants.TEXT_WEAK)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
          Row({ space: SpacingConstants.SPACE_ITEM }) {
            Text(`${group.rows.length} 场对阵`)
              .fontSize(FontConstants.FONT_SMALL)
              .fontColor(ColorConstants.TEXT_WEAK)
              .layoutWeight(1)
            if (this.canFollowGroup(group) && group.eventStatus !== Event.STATUS_FINISHED) {
              Text('临场')
                .fontSize(FontConstants.FONT_SMALL)
                .fontColor(ColorConstants.PRIMARY)
            } else {
              Text(this.groupStatusText(group))
                .fontSize(FontConstants.FONT_SMALL)
                .fontColor(ColorConstants.TEXT_WEAK)
            }
          }
          .width('100%')
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')
      .alignItems(VerticalAlign.Top)
    }
    .width('100%')
    .padding(SpacingConstants.SPACE_CARD)
    .backgroundColor(this.getGroupKey(group) === this.selectedGroupKey ?
      ColorConstants.BG_CARD : Color.Transparent)
    .borderRadius(SpacingConstants.RADIUS_CARD)
    .attributeModifier(this.softPress)
    .opacity(this.getGroupKey(group) === this.pressedGroupKey ? 0.72 : 1)
    .animation({ duration: MotionConstants.FAST, curve: Curve.EaseOut })
    .accessibilityText(`${group.eventName}，${group.eventItemName}，${group.rows.length} 场对阵，` +
      (this.getGroupKey(group) === this.selectedGroupKey ? '已选中' : '点击查看'))
    .onClick(() => {
      this.selectGroup(group);
    })
  }

  @Builder
  wideSplitLayout() {
    Row({ space: ExpandedLayoutTheme.COLUMN_GAP }) {
      Column() {
        Row() {
          Text('赛事项目')
            .fontSize(FontConstants.FONT_SECTION)
            .fontWeight(FontWeight.Medium)
            .fontColor(ColorConstants.TEXT_SUB)
            .layoutWeight(1)
          Text(`${this.groups.length}`)
            .fontSize(FontConstants.FONT_AUX)
            .fontColor(ColorConstants.TEXT_WEAK)
        }
        .width('100%')
        .height(ExpandedLayoutTheme.PANEL_HEADING_HEIGHT)
        .padding({ left: SpacingConstants.SPACE_CARD, right: SpacingConstants.SPACE_CARD })
        Scroll() {
          Column({ space: SpacingConstants.SPACE_ITEM }) {
            ForEach(this.groups, (group: OngoingEventGroup) => {
              this.groupSelector(group)
            }, (group: OngoingEventGroup) => `${this.listVersion}_selector_${this.getGroupKey(group)}`)
          }
          .width('100%')
          .padding({ bottom: this.bottomContentInset + SpacingConstants.SPACE_CARD })
          .justifyContent(FlexAlign.Start)
        }
        .width('100%')
        .layoutWeight(1)
        .align(Alignment.TopStart)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
      }
      .width(ExpandedLayoutTheme.SCHEDULE_COLUMN_WIDTH)
      .height('100%')

      Scroll() {
        Column() {
          Row() {
            Text('对阵赛程')
              .fontSize(FontConstants.FONT_SECTION)
              .fontWeight(FontWeight.Medium)
              .fontColor(ColorConstants.TEXT_SUB)
              .layoutWeight(1)
            Text('按轮次查看')
              .fontSize(FontConstants.FONT_SMALL)
              .fontColor(ColorConstants.TEXT_WEAK)
          }
          .width('100%')
          .height(ExpandedLayoutTheme.PANEL_HEADING_HEIGHT)
          .padding({ left: SpacingConstants.SPACE_CARD, right: SpacingConstants.SPACE_CARD })
          // Builder 按值捕获项目；切换或重载时用唯一键刷新整张详情及轮次测量。
          ForEach(this.selectedDetailGroups(), (group: OngoingEventGroup) => {
            this.eventCard(group)
          }, (group: OngoingEventGroup): string => `${this.listVersion}_detail_${this.getGroupKey(group)}`)
        }
        .width('100%')
        .padding({ bottom: this.bottomContentInset + SpacingConstants.SPACE_CARD })
      }
      .layoutWeight(1)
      .height('100%')
      .align(Alignment.TopStart)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
      .opacity(this.detailVisible ? 1 : 0.72)
      .translate({ x: this.detailVisible ? 0 : 4, y: 0 })
      .animation({ duration: MotionConstants.STANDARD, curve: Curve.EaseOut })
    }
    .width('100%')
    .height('100%')
    .constraintSize({ maxWidth: ExpandedLayoutTheme.CONTENT_MAX_WIDTH })
    .padding({
      left: ExpandedLayoutTheme.PAGE_PADDING,
      right: ExpandedLayoutTheme.PAGE_PADDING,
      top: ExpandedLayoutTheme.TOP_PADDING
    })
  }

  @Builder
  pageContent() {
    if (this.isWide) {
      this.wideSplitLayout()
    } else {
      List({ space: SpacingConstants.SPACE_CARD }) {
        ForEach(this.groups, (group: OngoingEventGroup) => {
          ListItem() {
            this.eventCard(group)
          }
        }, (group: OngoingEventGroup) => `${this.listVersion}_${group.eventId}_${group.eventItemId}`)
      }
      .width('100%')
      .layoutWeight(1)
      .scrollBar(BarState.Off)
      .contentEndOffset(this.bottomContentInset)
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
      .edgeEffect(EdgeEffect.Spring)
      .alignSelf(ItemAlign.Center)
      .constraintSize({ maxWidth: SpacingConstants.LAYOUT_MAX_WIDTH })
      .padding({
        left: SpacingConstants.SPACE_PAGE,
        right: SpacingConstants.SPACE_PAGE,
        bottom: SpacingConstants.SPACE_CARD
      })
    }
  }

  @Builder
  titleBar() {
    Row() {
      Text('赛程')
        .fontSize(FontConstants.FONT_PAGE_LARGE)
        .fontWeight(FontWeight.Bold)
        .fontColor(ColorConstants.TEXT_MAIN)
        .layoutWeight(1)

      Button('结果与排名', { type: ButtonType.Capsule })
        .fontSize(FontConstants.FONT_AUX)
        .fontColor(ColorConstants.PRIMARY)
        .buttonStyle(ButtonStyleMode.NORMAL)
        .attributeModifier(this.resultsSurface)
        .height(AppSurface.BACK_SIZE)
        .padding({ left: SpacingConstants.SPACE_CARD, right: SpacingConstants.SPACE_CARD })
        .onClick(() => {
          this.getUIContext().getRouter().pushUrl({ url: 'pages/ResultPage' });
        })
    }
    .width('100%')
    .height(AppSurface.HEADER_HEIGHT)
    .padding({ left: SpacingConstants.SPACE_PAGE, right: SpacingConstants.SPACE_PAGE })
  }

  build() {
    Navigation() {
    Column() {
      Text('关注赛事后，开赛前 30 分钟显示倒计时，开赛后查看比分与轮次。')
        .fontSize(FontConstants.FONT_SMALL)
        .fontColor(ColorConstants.TEXT_WEAK)
        .width('100%')
        .padding({ left: SpacingConstants.SPACE_PAGE, right: SpacingConstants.SPACE_PAGE,
          top: SpacingConstants.SPACE_ITEM, bottom: SpacingConstants.SPACE_CARD })

      if (this.isLoading) {
        LoadingView({ text: '加载中…' })
          .layoutWeight(1)
      } else if (this.loadError) {
        EmptyState({
          message: '加载失败',
          description: '赛程数据读取异常，请重试',
          actionText: '重试',
          onAction: (): void => {
            this.loadPageData();
          }
        })
          .layoutWeight(1)
      } else if (this.groups.length === 0) {
        EmptyState({
          message: '暂无可展示的团体项目赛程',
          description: '团体项目生成赛程后，这里会按项目显示对阵、比分和晋级情况'
        })
          .layoutWeight(1)
      } else {
        Column() {
          this.pageContent()
        }
        .width('100%')
        .layoutWeight(1)
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
        .opacity(this.contentVisible ? 1 : 0.72)
        .translate({ x: this.contentVisible ? 0 : 2, y: 0 })
        .animation({ duration: MotionConstants.STANDARD, curve: Curve.EaseOut })
      }
    }
    .width('100%')
    .height('100%')
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
    .backgroundColor(ColorConstants.BG_PAGE)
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
