import { common } from '@kit.AbilityKit';
import { EmptyState } from '../common/components/EmptyState';
import { LoadingView } from '../common/components/LoadingView';
import { ColorConstants } from '../common/theme/ColorConstants';
import { FontConstants } from '../common/theme/FontConstants';
import { SpacingConstants } from '../common/theme/SpacingConstants';
import { Logger } from '../common/utils/Logger';
import { BreakpointSystem } from '../common/utils/BreakpointSystem';
import { Schedule } from '../model/Schedule';
import { EventItem } from '../model/EventItem';
import { Venue } from '../model/Venue';
import { ScheduleService } from '../service/ScheduleService';
import { EventService } from '../service/EventService';
import { RegistrationService, RosterItem } from '../service/RegistrationService';
import { VenueService } from '../service/VenueService';
import { ResultService } from '../service/ResultService';
import { MotionConstants } from '../common/theme/MotionConstants';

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
}

/** 一个进行中赛事下的单个团体项目及其赛程行。 */
class OngoingEventGroup {
  public eventId: number = 0;
  public eventName: string = '';
  public eventItemId: number = 0;
  public eventItemName: string = '';
  public rows: Array<ScheduleViewRow> = [];
}

/**
 * 赛程 Tab：显示当前进行赛事的赛程（轮次/对阵/时间/场地/比分）。
 * 未完赛显示“待定”，完赛显示比分；顶部提供“结果与排名”入口。
 */
@Component
export struct OngoingPage {
  /** 首页容器在页面显示或 Tab 切换时 +1，用于刷新列表 */
  @Prop @Watch('onRefreshVersionChange') refreshVersion: number = 0;
  @State groups: Array<OngoingEventGroup> = [];
  @State isLoading: boolean = true;
  @State loadError: boolean = false;
  @State listVersion: number = 0;
  @State isWide: boolean = false;
  @State selectedGroupKey: string = '';
  @State contentVisible: boolean = false;
  @State detailVisible: boolean = true;
  @State pressedGroupKey: string = '';
  private detailTransitionTimer: number = -1;
  private pressFeedbackTimer: number = -1;
  private contentTransitionTimer: number = -1;
  private breakpointSystem: BreakpointSystem = new BreakpointSystem();

  aboutToAppear(): void {
    this.loadPageData();
    const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
    this.breakpointSystem.register(context, (breakpoint: string): void => {
      this.isWide = this.breakpointSystem.isWideForLayout();
    });
  }

  aboutToDisappear(): void {
    this.breakpointSystem.unregister();
    this.clearTransitionTimers();
  }

  private onRefreshVersionChange(): void {
    this.loadPageData();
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
      const ongoingEvents = await EventService.getOngoingEvents(context);
      const venues: Array<Venue> = await VenueService.getVenues(context);
      const groups: Array<OngoingEventGroup> = [];
      for (const event of ongoingEvents) {
        const items: Array<EventItem> = await EventService.getItemsByEvent(context, event.id);
        for (const item of items) {
          if (item.type !== EventItem.TYPE_TEAM) {
            continue;
          }
          const group: OngoingEventGroup = new OngoingEventGroup();
          group.eventId = event.id;
          group.eventName = event.name;
          group.eventItemId = item.id;
          group.eventItemName = item.name;
          const schedules: Array<Schedule> = await ScheduleService.getScheduleByEventItem(context, item.id);
          const roster: Array<RosterItem> =
            await RegistrationService.getRosterItems(context, event.id, item.id, '');
          for (const schedule of schedules) {
            const row: ScheduleViewRow = new ScheduleViewRow();
            row.scheduleId = schedule.id;
            row.eventItemId = item.id;
            row.round = schedule.round;
            row.teamAName = this.findTeamName(roster, schedule.teamAId);
            row.teamBName = this.findTeamName(roster, schedule.teamBId);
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
      this.groups = groups;
      if (this.selectedGroupKey === '' || !groups.some((group: OngoingEventGroup): boolean =>
        this.getGroupKey(group) === this.selectedGroupKey)) {
        this.selectedGroupKey = groups.length > 0 ? this.getGroupKey(groups[0]) : '';
      }
      this.listVersion++;
    } catch (err) {
      Logger.error(ONGOING_TAG, `Load ongoing schedules failed: ${JSON.stringify(err)}`);
      this.loadError = true;
      this.getUIContext().getPromptAction().showToast({ message: '加载失败，请重试' });
    } finally {
      this.isLoading = false;
      if (this.loadError) {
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

  private findTeamName(roster: Array<RosterItem>, teamId: number | null): string {
    if (teamId === null) {
      return '待定';
    }
    for (const item of roster) {
      if (item.teamId === teamId && item.teamName !== '') {
        return item.teamName;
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

  private getSelectedGroup(): OngoingEventGroup | null {
    for (const group of this.groups) {
      if (this.getGroupKey(group) === this.selectedGroupKey) {
        return group;
      }
    }
    return this.groups.length > 0 ? this.groups[0] : null;
  }

  @Builder
  matchRow(row: ScheduleViewRow) {
    Column() {
      Row() {
        Text(row.teamAName)
          .fontSize(FontConstants.FONT_CARD_TITLE)
          .fontWeight(FontWeight.Medium)
          .fontColor(ColorConstants.TEXT_MAIN)
          .layoutWeight(1)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(row.status === Schedule.STATUS_FINISHED ? row.scoreText : 'vs')
          .fontSize(FontConstants.FONT_CARD_TITLE)
          .fontWeight(FontWeight.Medium)
          .fontColor(ColorConstants.TEXT_MAIN)
          .width(72)
          .textAlign(TextAlign.Center)
        Text(row.teamBName)
          .fontSize(FontConstants.FONT_CARD_TITLE)
          .fontWeight(FontWeight.Medium)
          .fontColor(ColorConstants.TEXT_MAIN)
          .layoutWeight(1)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .textAlign(TextAlign.End)
      }
      .width('100%')

      Row() {
        Text(`${this.formatMatchTime(row.matchTime)} · ${row.venueName}`)
          .fontSize(FontConstants.FONT_AUX)
          .fontColor(ColorConstants.TEXT_SUB)
          .layoutWeight(1)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(row.status === Schedule.STATUS_FINISHED ? '已完赛' : '待赛')
          .fontSize(FontConstants.FONT_AUX)
          .fontColor(row.status === Schedule.STATUS_FINISHED ? ColorConstants.SUCCESS : ColorConstants.TEXT_WEAK)
          .margin({ left: SpacingConstants.SPACE_ITEM })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      .margin({ top: SpacingConstants.SPACE_ITEM })
    }
    .width('100%')
    .padding({ top: SpacingConstants.SPACE_ITEM, bottom: SpacingConstants.SPACE_ITEM })
  }

  @Builder
  roundSection(rows: Array<ScheduleViewRow>, round: number) {
    Column({ space: SpacingConstants.SPACE_CARD }) {
      Row() {
        Text(`第 ${round} 轮`)
          .fontSize(FontConstants.FONT_CARD_TITLE)
          .fontWeight(FontWeight.Medium)
          .fontColor(ColorConstants.TEXT_MAIN)
        Blank()
        Text(`共 ${this.getRowsByRound(rows, round).length} 场`)
          .fontSize(FontConstants.FONT_AUX)
          .fontColor(ColorConstants.TEXT_WEAK)
      }
      .width('100%')

      ForEach(this.getRowsByRound(rows, round), (row: ScheduleViewRow, rowIndex: number) => {
        this.matchRow(row)
        if (rowIndex < this.getRowsByRound(rows, round).length - 1) {
          Divider().color(ColorConstants.LINE).strokeWidth(SpacingConstants.LINE_WIDTH)
        }
      }, (row: ScheduleViewRow) => `${this.listVersion}_${row.eventItemId}_${row.round}_${row.scheduleId}`)
    }
    .width('100%')
    .padding({ top: SpacingConstants.SPACE_ITEM, bottom: SpacingConstants.SPACE_ITEM })
  }

  @Builder
  eventCard(group: OngoingEventGroup) {
    Column({ space: SpacingConstants.SPACE_CARD }) {
      Row() {
        Column({ space: SpacingConstants.SPACE_ITEM }) {
          Text(group.eventItemName)
            .fontSize(FontConstants.FONT_CARD_TITLE)
            .fontWeight(FontWeight.Medium)
            .fontColor(ColorConstants.TEXT_MAIN)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
          Text(group.eventName)
            .fontSize(FontConstants.FONT_AUX)
            .fontColor(ColorConstants.TEXT_SUB)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
        }
          .layoutWeight(1)

        Text(`共 ${group.rows.length} 场`)
          .fontSize(FontConstants.FONT_AUX)
          .fontColor(ColorConstants.TEXT_SUB)

        Text(group.rows.length === 0 ? '未排程' : (this.isItemFinished(group) ? '项目已结束' : '进行中'))
          .fontSize(FontConstants.FONT_SMALL)
          .fontColor(group.rows.length === 0 || this.isItemFinished(group) ?
            ColorConstants.TEXT_WEAK : ColorConstants.SUCCESS)
          .height(SpacingConstants.HEIGHT_TAG)
          .padding({
            left: SpacingConstants.SPACE_ITEM,
            right: SpacingConstants.SPACE_ITEM
          })
          .backgroundColor(ColorConstants.BG_SECONDARY)
          .borderRadius(SpacingConstants.RADIUS_CONTROL)
          .margin({ left: SpacingConstants.SPACE_ITEM })
      }
      .width('100%')

      if (group.rows.length === 0) {
          Text('当前项目暂未生成赛程')
          .fontSize(FontConstants.FONT_BODY)
          .fontColor(ColorConstants.TEXT_WEAK)
          .width('100%')
          .padding({ top: SpacingConstants.SPACE_ITEM, bottom: SpacingConstants.SPACE_ITEM })
      } else {
        ForEach(this.getRounds(group.rows), (round: number) => {
          this.roundSection(group.rows, round)
        }, (round: number) => `${this.listVersion}_event_${group.eventId}_item_${group.eventItemId}_round_${round}`)
      }
    }
    .width('100%')
    .padding(SpacingConstants.SPACE_CARD_PADDING)
    .backgroundColor(ColorConstants.BG_CARD)
    .borderRadius(SpacingConstants.RADIUS_CARD)
  }

  @Builder
  groupSelector(group: OngoingEventGroup) {
    Row() {
      Column() {
        Text(group.eventItemName)
          .fontSize(FontConstants.FONT_BODY)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.getGroupKey(group) === this.selectedGroupKey ?
            ColorConstants.PRIMARY : ColorConstants.TEXT_MAIN)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
      }
      .layoutWeight(1)
      Text(`${group.rows.length} 场`)
        .fontSize(FontConstants.FONT_AUX)
        .fontColor(ColorConstants.TEXT_WEAK)
    }
    .width('100%')
    .padding({ top: SpacingConstants.SPACE_ITEM, bottom: SpacingConstants.SPACE_ITEM })
    .backgroundColor(this.getGroupKey(group) === this.selectedGroupKey ?
      ColorConstants.BG_SECONDARY : ColorConstants.BG_CARD)
    .borderRadius(SpacingConstants.RADIUS_CONTROL)
    .opacity(this.getGroupKey(group) === this.pressedGroupKey ? 0.72 : 1)
    .animation({ duration: MotionConstants.FAST, curve: Curve.EaseOut })
    .onClick(() => {
      this.selectGroup(group);
    })
  }

  @Builder
  wideSplitLayout() {
    Row({ space: SpacingConstants.SPACE_GROUP }) {
      Scroll() {
        Column({ space: SpacingConstants.SPACE_ITEM }) {
          ForEach(this.groups, (group: OngoingEventGroup) => {
            this.groupSelector(group)
          }, (group: OngoingEventGroup) => `${this.listVersion}_selector_${this.getGroupKey(group)}`)
        }
        .width('100%')
        .justifyContent(FlexAlign.Start)
      }
      .width('24%')
      .height('100%')
      .align(Alignment.TopStart)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)

      Scroll() {
        Column() {
          if (this.getSelectedGroup() !== null) {
            this.eventCard(this.getSelectedGroup() as OngoingEventGroup)
          }
        }
        .width('100%')
        .padding({ bottom: SpacingConstants.SPACE_CARD })
      }
      .layoutWeight(1)
      .height('100%')
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
      .opacity(this.detailVisible ? 1 : 0.72)
      .translate({ x: this.detailVisible ? 0 : 4, y: 0 })
      .animation({ duration: MotionConstants.STANDARD, curve: Curve.EaseOut })
    }
    .width('100%')
    .height('100%')
    .padding({
      left: SpacingConstants.SPACE_PAGE,
      right: SpacingConstants.SPACE_PAGE,
      bottom: SpacingConstants.SPACE_PAGE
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

  build() {
    Column() {
      Row() {
        Text('赛程')
          .fontSize(FontConstants.FONT_PAGE_LARGE)
          .fontWeight(FontWeight.Bold)
          .fontColor(ColorConstants.TEXT_MAIN)
          .layoutWeight(1)

        Text('结果与排名 ›')
          .fontSize(FontConstants.FONT_AUX)
          .fontColor(ColorConstants.PRIMARY)
          .onClick(() => {
            this.getUIContext().getRouter().pushUrl({ url: 'pages/ResultPage' });
          })
      }
      .width('100%')
      .padding({
        left: SpacingConstants.SPACE_PAGE,
        right: SpacingConstants.SPACE_PAGE,
        top: SpacingConstants.SPACE_GROUP,
        bottom: SpacingConstants.SPACE_CARD
      })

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
        .opacity(this.contentVisible ? 1 : 0.72)
        .translate({ x: this.contentVisible ? 0 : 2, y: 0 })
        .animation({ duration: MotionConstants.STANDARD, curve: Curve.EaseOut })
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(ColorConstants.BG_PAGE)
  }
}
