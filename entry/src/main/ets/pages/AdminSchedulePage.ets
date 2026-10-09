import { AppSurface } from '../common/theme/AppSurface';
import { SurfaceModifier } from '../common/theme/SurfaceModifier';
import { AppPageHeader } from '../common/components/AppPageHeader';
import { common } from '@kit.AbilityKit';
import { EmptyState } from '../common/components/EmptyState';
import { LoadingView } from '../common/components/LoadingView';
import { ColorConstants } from '../common/theme/ColorConstants';
import { FontConstants } from '../common/theme/FontConstants';
import { SpacingConstants } from '../common/theme/SpacingConstants';
import { Logger } from '../common/utils/Logger';
import { Event } from '../model/Event';
import { EventItem } from '../model/EventItem';
import { Schedule } from '../model/Schedule';
import { Venue } from '../model/Venue';
import {
  RegistrationService,
  RosterItem
} from '../service/RegistrationService';
import { EventService } from '../service/EventService';
import {
  EventTimeSlotItem,
  VenueService
} from '../service/VenueService';
import {
  ScheduleGenerationResult,
  ScheduleService
} from '../service/ScheduleService';
import { NotificationService } from '../service/NotificationService';
import { LiveViewService } from '../service/LiveViewService';
import { WidgetService } from '../service/WidgetService';
import { AuthService } from '../service/AuthService';
import { User } from '../model/User';
import {
  MatchRecordResult,
  ResultService
} from '../service/ResultService';
import {
  Conflict,
  Round,
  ScheduleAlgorithm,
  TimeSlotInput,
  VenueInput
} from '../service/ScheduleAlgorithm';

const SCHEDULE_PAGE_TAG: string = 'AdminSchedulePage';
const MIN_TEAM_COUNT: number = 2;
const MAX_CONFLICT_SHOW: number = 5;

/** 参赛队伍条目：队伍 ID + 展示名称。 */
interface TeamEntry {
  id: number;
  name: string;
}

/** 场地名称条目。 */
interface VenueNameEntry {
  id: number;
  name: string;
}

/** 赛程展示行：比赛 + 比分展示字段。 */
class ScheduleScoreRow {
  public schedule: Schedule = new Schedule();
  public scoreText: string = '待定';
  public scoreA: number | null = null;
  public scoreB: number | null = null;
  public hasResult: boolean = false;
}

/**
 * 管理员赛程管理页：
 * 选择赛事 → 展示已审核参赛队伍与可用时间段 → 一键生成单淘汰赛程并保存 → 录入/修改比分自动晋级。
 * 参考《毕设UI风格规范》表格+操作模式；数据读写只走 service。
 */
@Entry
@Component
struct AdminSchedulePage {
  private nativeScoreSheetOptions: SheetOptions = AppSurface.sheetOptions(300);
  private pageTitleOptions: NavigationTitleOptions = AppSurface.titleOptions();
  private toolbarSurface: SurfaceModifier = new SurfaceModifier('toolbar');
  @State events: Array<Event> = [];
  @State selectedEventId: number = 0;
  @State selectedEventName: string = '';
  @State eventItems: Array<EventItem> = [];
  @State selectedEventItemId: number = 0;
  @State selectedEventItemName: string = '';
  @State teamItems: Array<TeamEntry> = [];
  @State rosterCount: number = 0;
  @State timeSlots: Array<EventTimeSlotItem> = [];
  @State schedules: Array<Schedule> = [];
  @State scoreRows: Array<ScheduleScoreRow> = [];
  @State venueMap: Array<VenueNameEntry> = [];
  @State tipMessage: string = '';
  @State isLoading: boolean = true;
  @State loadError: boolean = false;
  @State isGenerating: boolean = false;
  @State listVersion: number = 0;
  @State @Watch('onScoreSheetVisibilityChange') showScoreSheet: boolean = false;
  @State editingExisting: boolean = false;
  @State scoreInputA: string = '';
  @State scoreInputB: string = '';
  @State scoreError: string = '';
  @State isSavingScore: boolean = false;
  @State isCheckingDownstream: boolean = false;
  private scoreSchedule: Schedule | null = null;
  @State currentUserRole: string = '';
  private selectionVersion: number = 0;

  aboutToAppear(): void {
    this.readParams();
    this.loadPageData();
  }

  private readParams(): void {
    const params: Record<string, Object> = this.getUIContext().getRouter().getParams() as Record<string, Object>;
    const eventIdValue: Object | undefined = params['eventId'];
    if (typeof eventIdValue === 'number') {
      this.selectedEventId = eventIdValue;
    }
    const eventNameValue: Object | undefined = params['eventName'];
    if (typeof eventNameValue === 'string') {
      this.selectedEventName = eventNameValue;
    }
  }

  private async loadPageData(): Promise<void> {
    this.isLoading = true;
    this.loadError = false;
    const requestVersion: number = ++this.selectionVersion;
    try {
      const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const user = await AuthService.getCurrentUser(context);
      this.currentUserRole = user === null ? '' : user.role;
      this.events = await RegistrationService.getEventsForAdmin(context);
      if (requestVersion !== this.selectionVersion) {
        return;
      }
      if (this.selectedEventId === 0 && this.events.length > 0) {
        this.selectedEventId = this.events[0].id;
      }
      const selectedEvent: Event | undefined = this.events.find((event: Event): boolean =>
        event.id === this.selectedEventId);
      // 系统通知只携带 ID；名称与可访问状态始终从本机赛事记录取得。
      this.selectedEventName = selectedEvent === undefined ? '' : selectedEvent.name;
      if (selectedEvent === undefined && this.selectedEventId > 0) {
        this.selectedEventId = 0;
        this.resetEventItemState();
        this.tipMessage = '该赛事已不存在或暂不可访问，请选择其他赛事';
      }
      await this.loadEventData(context, true, requestVersion);
    } catch (err) {
      Logger.error(SCHEDULE_PAGE_TAG, `Load page failed: ${JSON.stringify(err)}`);
      this.loadError = true;
      this.getUIContext().getPromptAction().showToast({ message: '加载失败，请重试' });
    } finally {
      this.isLoading = false;
    }
  }

  private isAdminMode(): boolean {
    return this.currentUserRole === User.ROLE_ADMIN;
  }

  private isTeacherMode(): boolean {
    return this.currentUserRole === User.ROLE_TEACHER;
  }

  private async selectEvent(event: Event): Promise<void> {
    if (this.selectedEventId === event.id || this.isInteractionLocked()) {
      return;
    }
    const requestVersion: number = ++this.selectionVersion;
    this.selectedEventId = event.id;
    this.selectedEventName = event.name;
    this.resetEventItemState();
    this.tipMessage = '';
    this.loadError = false;
    this.isLoading = true;
    try {
      const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      await this.loadEventData(context, true, requestVersion);
    } catch (err) {
      Logger.error(SCHEDULE_PAGE_TAG, `Switch event failed: ${JSON.stringify(err)}`);
      this.loadError = true;
      this.getUIContext().getPromptAction().showToast({ message: '加载失败，请重试' });
    } finally {
      this.isLoading = false;
    }
  }

  private isInteractionLocked(): boolean {
    return this.isLoading || this.isGenerating || this.isSavingScore || this.isCheckingDownstream;
  }

  /** Keep the score-sheet state consistent when the system closes the sheet. */
  private onScoreSheetVisibilityChange(): void {
    if (!this.showScoreSheet && !this.isSavingScore) {
      this.clearScoreSheetState();
    }
  }

  private isCurrentSelection(eventId: number, eventItemId: number, requestVersion: number): boolean {
    return this.selectedEventId === eventId && this.selectedEventItemId === eventItemId &&
      this.selectionVersion === requestVersion;
  }

  private async loadEventData(context: common.UIAbilityContext, selectFirstItem: boolean,
    requestVersion: number): Promise<void> {
    this.resetEventItemState();
    const eventId: number = this.selectedEventId;
    if (eventId === 0) {
      return;
    }
    const allItems: Array<EventItem> = await EventService.getItemsByEvent(context, eventId);
    if (this.selectedEventId !== eventId || this.selectionVersion !== requestVersion) {
      return;
    }
    const teamItems: Array<EventItem> = allItems.filter((item: EventItem): boolean => item.type === EventItem.TYPE_TEAM);
    this.eventItems = teamItems;
    if (teamItems.length === 0) {
      this.listVersion++;
      return;
    }
    const currentItem: EventItem | undefined = teamItems.find((item: EventItem): boolean =>
      item.id === this.selectedEventItemId);
    const itemToLoad: EventItem = selectFirstItem || currentItem === undefined ? teamItems[0] : currentItem;
    this.selectedEventItemId = itemToLoad.id;
    this.selectedEventItemName = itemToLoad.name;
    await this.loadSelectedEventItemData(context, eventId, itemToLoad.id, requestVersion);
  }

  private resetEventItemState(): void {
    this.eventItems = [];
    this.selectedEventItemId = 0;
    this.selectedEventItemName = '';
    this.teamItems = [];
    this.timeSlots = [];
    this.schedules = [];
    this.scoreRows = [];
    this.venueMap = [];
    this.rosterCount = 0;
    this.closeScoreSheet();
  }

  private async selectEventItem(item: EventItem): Promise<void> {
    if (this.selectedEventItemId === item.id || this.isInteractionLocked()) {
      return;
    }
    const requestVersion: number = ++this.selectionVersion;
    this.selectedEventItemId = item.id;
    this.selectedEventItemName = item.name;
    this.tipMessage = '';
    this.loadError = false;
    this.closeScoreSheet();
    this.isLoading = true;
    try {
      const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      await this.loadSelectedEventItemData(context, this.selectedEventId, item.id, requestVersion);
    } catch (err) {
      Logger.error(SCHEDULE_PAGE_TAG, `Switch event item failed: ${JSON.stringify(err)}`);
      this.loadError = true;
      this.getUIContext().getPromptAction().showToast({ message: '加载失败，请重试' });
    } finally {
      this.isLoading = false;
    }
  }

  private async loadSelectedEventItemData(context: common.UIAbilityContext, eventId: number,
    eventItemId: number, requestVersion: number): Promise<void> {
    if (eventId === 0 || eventItemId === 0) {
      return;
    }
    const roster: Array<RosterItem> =
      await RegistrationService.getRosterItems(context, eventId, eventItemId, '');
    const teamItems: Array<TeamEntry> = this.buildTeamEntries(roster);
    const timeSlots: Array<EventTimeSlotItem> = await VenueService.getEventTimeSlots(context, eventId);
    const venues: Array<Venue> = await VenueService.getVenues(context);
    const venueMap: Array<VenueNameEntry> = venues.map((venue: Venue): VenueNameEntry => {
      return { id: venue.id, name: venue.name };
    });
    const schedules: Array<Schedule> = await ScheduleService.getScheduleByEventItem(context, eventItemId);
    const scoreRows: Array<ScheduleScoreRow> = await this.buildScoreRows(context, schedules);
    if (!this.isCurrentSelection(eventId, eventItemId, requestVersion)) {
      return;
    }
    this.teamItems = teamItems;
    this.rosterCount = teamItems.length;
    this.timeSlots = timeSlots;
    this.venueMap = venueMap;
    this.schedules = schedules;
    this.scoreRows = scoreRows;
    this.loadError = false;
    this.listVersion++;
  }

  private async buildScoreRows(context: common.UIAbilityContext,
    schedules: Array<Schedule>): Promise<Array<ScheduleScoreRow>> {
    const rows: Array<ScheduleScoreRow> = [];
    for (const schedule of schedules) {
      const row: ScheduleScoreRow = new ScheduleScoreRow();
      row.schedule = schedule;
      const matchResult = await ResultService.getResultBySchedule(context, schedule.id);
      if (matchResult !== null && matchResult.scoreA !== null && matchResult.scoreB !== null) {
        row.scoreA = matchResult.scoreA;
        row.scoreB = matchResult.scoreB;
        row.scoreText = `${matchResult.scoreA} : ${matchResult.scoreB}`;
        row.hasResult = true;
      }
      rows.push(row);
    }
    return rows;
  }

  /** 只取已审核通过的团队报名（teamId>0），同一队伍去重。 */
  private buildTeamEntries(roster: Array<RosterItem>): Array<TeamEntry> {
    const entries: Array<TeamEntry> = [];
    const seenIds: Array<number> = [];
    for (const item of roster) {
      if (item.teamId <= 0 || seenIds.includes(item.teamId)) {
        continue;
      }
      seenIds.push(item.teamId);
      const entry: TeamEntry = {
        id: item.teamId,
        name: item.teamName === '' ? `队伍${item.teamId}` : item.teamName
      };
      entries.push(entry);
    }
    return entries;
  }

  private validateGenerateInput(): string {
    if (this.selectedEventItemId === 0) {
      return '暂无可编排团体项目';
    }
    if (this.teamItems.length < MIN_TEAM_COUNT) {
      return '已审核参赛队伍不足 2 支，无法生成赛程';
    }
    if (this.timeSlots.length === 0) {
      return '该赛事未配置可用时间段，请先到“时间段”页配置';
    }
    return '';
  }

  private handleGenerateClick(): void {
    if (!this.isAdminMode()) {
      this.getUIContext().getPromptAction().showToast({ message: '无权限操作，赛程生成仅管理员可用' });
      return;
    }
    if (this.isInteractionLocked()) {
      return;
    }
    const error: string = this.validateGenerateInput();
    if (error !== '') {
      this.tipMessage = error;
      this.getUIContext().getPromptAction().showToast({ message: error });
      return;
    }
    this.tipMessage = '';
    if (this.schedules.length > 0) {
      this.confirmRegenerate();
    } else {
      this.doGenerate();
    }
  }

  private confirmRegenerate(): void {
    const hasResults: boolean = this.scoreRows.some((row: ScheduleScoreRow): boolean => row.hasResult);
    this.getUIContext().showAlertDialog({
      title: '重新生成确认',
      message: `当前项目已存在 ${this.schedules.length} 场比赛记录，重新生成只覆盖当前项目的赛程` +
        `${hasResults ? '和已录入的比分' : ''}，确定继续吗？`,
      autoCancel: true,
      primaryButton: {
        value: '取消',
        action: () => {
        }
      },
      secondaryButton: {
        value: '重新生成',
        fontColor: ColorConstants.DANGER,
        action: () => {
          this.doGenerate();
        }
      }
    });
  }

  private async doGenerate(): Promise<void> {
    const notificationEpoch: number = NotificationService.getSessionEpoch();
    const eventId: number = this.selectedEventId;
    const eventItemId: number = this.selectedEventItemId;
    const requestVersion: number = this.selectionVersion;
    const teamIds: Array<string> = this.teamItems.map((entry: TeamEntry): string => entry.id.toString());
    const venues: Array<VenueInput> = this.buildVenueInputs();
    const slots: Array<TimeSlotInput> = this.buildSlotInputs();
    if (eventId === 0 || eventItemId === 0 || this.isInteractionLocked()) {
      return;
    }
    this.isGenerating = true;
    try {
      const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const result: ScheduleGenerationResult =
        await ScheduleService.generateAndSaveScheduleByEventItem(context, eventId, eventItemId, teamIds, venues, slots);
      if (result.success) {
        LiveViewService.refresh(context);
        WidgetService.refreshAll(context);
      }
      if (!this.isCurrentSelection(eventId, eventItemId, requestVersion)) {
        return;
      }
      if (result.success) {
        // 已结束赛事重新生成后比赛不再全部完赛，状态回退为“进行中”。
        const currentEvent = await EventService.getEventDetail(context, eventId);
        if (currentEvent !== null && currentEvent.status === Event.STATUS_FINISHED) {
          await EventService.updateEventStatus(context, eventId, Event.STATUS_ONGOING);
        }
        await this.loadSelectedEventItemData(context, eventId, eventItemId, requestVersion);
        NotificationService.publishScheduleGenerated(context, eventId,
          currentEvent === null ? '' : currentEvent.name, result.savedCount, notificationEpoch);
        this.getUIContext().getPromptAction().showToast({ message: result.message });
      } else if (result.conflicts.length > 0) {
        this.tipMessage = result.message;
        this.showConflictDialog(result.conflicts);
      } else {
        this.tipMessage = result.message;
        this.getUIContext().getPromptAction().showToast({ message: result.message });
      }
    } catch (err) {
      Logger.error(SCHEDULE_PAGE_TAG, `Generate schedule failed: ${JSON.stringify(err)}`);
      this.tipMessage = '生成失败，请稍后重试';
      this.getUIContext().getPromptAction().showToast({ message: '生成失败，请稍后重试' });
    } finally {
      this.isGenerating = false;
      this.isLoading = false;
    }
  }

  private buildVenueInputs(): Array<VenueInput> {
    const inputs: Array<VenueInput> = [];
    const seenIds: Array<number> = [];
    for (const slot of this.timeSlots) {
      if (seenIds.includes(slot.venueId)) {
        continue;
      }
      seenIds.push(slot.venueId);
      const venue: VenueInput = new VenueInput();
      venue.id = slot.venueId.toString();
      venue.name = slot.venueName;
      inputs.push(venue);
    }
    return inputs;
  }

  private buildSlotInputs(): Array<TimeSlotInput> {
    const inputs: Array<TimeSlotInput> = [];
    for (const slot of this.timeSlots) {
      const input: TimeSlotInput = new TimeSlotInput();
      input.venueId = slot.venueId.toString();
      input.date = slot.slotDate;
      input.startTime = slot.startTime;
      input.endTime = slot.endTime;
      inputs.push(input);
    }
    return inputs;
  }

  private showConflictDialog(conflicts: Array<Conflict>): void {
    const lines: Array<string> = [];
    const showCount: number = Math.min(MAX_CONFLICT_SHOW, conflicts.length);
    for (let index: number = 0; index < showCount; index++) {
      lines.push(`${index + 1}. ${conflicts[index].description}`);
    }
    if (conflicts.length > MAX_CONFLICT_SHOW) {
      lines.push(`… 共 ${conflicts.length} 处冲突`);
    }
    this.getUIContext().showAlertDialog({
      title: '排期冲突',
      message: lines.join('\n'),
      autoCancel: true,
      primaryButton: {
        value: '知道了',
        action: () => {
        }
      }
    });
  }

  private openScoreSheet(row: ScheduleScoreRow): void {
    if (this.isInteractionLocked()) {
      return;
    }
    this.scoreSchedule = row.schedule;
    this.editingExisting = row.hasResult;
    if (row.hasResult) {
      this.scoreInputA = row.scoreA === null ? '' : row.scoreA.toString();
      this.scoreInputB = row.scoreB === null ? '' : row.scoreB.toString();
    } else {
      this.scoreInputA = '';
      this.scoreInputB = '';
    }
    this.scoreError = '';
    this.showScoreSheet = true;
  }

  private closeScoreSheet(): void {
    if (this.isSavingScore) {
      return;
    }
    this.clearScoreSheetState();
  }

  private clearScoreSheetState(): void {
    this.showScoreSheet = false;
    this.scoreSchedule = null;
    this.editingExisting = false;
    this.scoreInputA = '';
    this.scoreInputB = '';
    this.scoreError = '';
  }

  private isScoreIdentityCurrent(scheduleId: number, eventId: number, eventItemId: number,
    requestVersion: number): boolean {
    return this.showScoreSheet && this.scoreSchedule !== null && this.scoreSchedule.id === scheduleId &&
      this.isCurrentSelection(eventId, eventItemId, requestVersion);
  }

  private handleScoreSave(): void {
    if (this.isInteractionLocked()) {
      return;
    }
    const inputA: string = this.scoreInputA.trim();
    const inputB: string = this.scoreInputB.trim();
    if (inputA === '' || inputB === '') {
      this.scoreError = '请输入双方比分';
      return;
    }
    const scoreA: number = Number(inputA);
    const scoreB: number = Number(inputB);
    if (Number.isNaN(scoreA) || !Number.isInteger(scoreA) || scoreA < 0 ||
      Number.isNaN(scoreB) || !Number.isInteger(scoreB) || scoreB < 0) {
      this.scoreError = '比分必须是非负整数';
      return;
    }
    if (scoreA === 0 && scoreB === 0) {
      this.scoreError = '双方至少一方有分';
      return;
    }
    if (scoreA === scoreB) {
      this.scoreError = '单淘汰赛双方比分不能相同';
      return;
    }
    this.scoreError = '';
    if (this.editingExisting) {
      this.confirmUpdateScore(scoreA, scoreB);
    } else {
      this.confirmRecordScore(scoreA, scoreB);
    }
  }

  private confirmRecordScore(scoreA: number, scoreB: number): void {
    const schedule: Schedule | null = this.scoreSchedule;
    if (schedule === null || this.isInteractionLocked()) {
      return;
    }
    const scheduleId: number = schedule.id;
    const eventId: number = this.selectedEventId;
    const eventItemId: number = this.selectedEventItemId;
    const requestVersion: number = this.selectionVersion;
    const teamAName: string = this.getTeamName(schedule.teamAId);
    const teamBName: string = this.getTeamName(schedule.teamBId);
    const isFinal: boolean = this.isFinalRound(schedule.round);
    const actionText: string = isFinal ? '完成当前项目决赛，产生当前项目冠军' : '晋级下一轮';
    this.getUIContext().showAlertDialog({
      title: '录入比分确认',
      message: `确认录入「${teamAName} ${scoreA} : ${scoreB} ${teamBName}」？胜者将${actionText}。`,
      autoCancel: true,
      primaryButton: {
        value: '取消',
        action: () => {
        }
      },
      secondaryButton: {
        value: '确认录入',
        fontColor: ColorConstants.PRIMARY,
        action: () => {
          this.doRecordScore(scoreA, scoreB, scheduleId, eventId, eventItemId, requestVersion);
        }
      }
    });
  }

  private async confirmUpdateScore(scoreA: number, scoreB: number): Promise<void> {
    const schedule: Schedule | null = this.scoreSchedule;
    if (schedule === null || this.isInteractionLocked()) {
      return;
    }
    const scheduleId: number = schedule.id;
    const eventId: number = this.selectedEventId;
    const eventItemId: number = this.selectedEventItemId;
    const requestVersion: number = this.selectionVersion;
    let hasDownstream: boolean = false;
    this.isCheckingDownstream = true;
    try {
      const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      hasDownstream = await ResultService.hasRecordedDownstreamResultsByEventItem(context,
        eventItemId, schedule.round);
    } catch (err) {
      Logger.error(SCHEDULE_PAGE_TAG, `Check downstream results failed: ${JSON.stringify(err)}`);
    } finally {
      this.isCheckingDownstream = false;
    }
    if (!this.isScoreIdentityCurrent(scheduleId, eventId, eventItemId, requestVersion)) {
      return;
    }
    const teamAName: string = this.getTeamName(schedule.teamAId);
    const teamBName: string = this.getTeamName(schedule.teamBId);
    const message: string = hasDownstream ?
      `修改该场比分为「${teamAName} ${scoreA} : ${scoreB} ${teamBName}」将清空后续轮次已录入的比分并重新计算晋级对阵，确定继续吗？` :
      `确认将该场比分修改为「${teamAName} ${scoreA} : ${scoreB} ${teamBName}」？`;
    this.getUIContext().showAlertDialog({
      title: '修改比分确认',
      message: message,
      autoCancel: true,
      primaryButton: {
        value: '取消',
        action: () => {
        }
      },
      secondaryButton: {
        value: '确认修改',
        fontColor: ColorConstants.PRIMARY,
        action: () => {
          this.doUpdateScore(scoreA, scoreB, scheduleId, eventId, eventItemId, requestVersion);
        }
      }
    });
  }

  private async doRecordScore(scoreA: number, scoreB: number, scheduleId: number, eventId: number,
    eventItemId: number, requestVersion: number): Promise<void> {
    const notificationEpoch: number = NotificationService.getSessionEpoch();
    if (this.isInteractionLocked() ||
      !this.isScoreIdentityCurrent(scheduleId, eventId, eventItemId, requestVersion)) {
      return;
    }
    this.isSavingScore = true;
    const notificationEventName: string = this.selectedEventName;
    try {
      const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const result: MatchRecordResult =
        await ResultService.recordMatchResult(context, scheduleId, scoreA, scoreB);
      if (result.success) {
        NotificationService.publishScoreRecorded(context, eventId, scheduleId, notificationEventName,
          scoreA, scoreB, notificationEpoch);
        LiveViewService.refresh(context);
        WidgetService.refreshAll(context);
        if (!this.isCurrentSelection(eventId, eventItemId, requestVersion)) {
          return;
        }
        this.clearScoreSheetState();
        await this.loadSelectedEventItemData(context, eventId, eventItemId, requestVersion);
        this.getUIContext().getPromptAction().showToast({ message: result.message });
      } else {
        if (this.isScoreIdentityCurrent(scheduleId, eventId, eventItemId, requestVersion)) {
          this.scoreError = result.message;
        }
      }
    } catch (err) {
      Logger.error(SCHEDULE_PAGE_TAG, `Record score failed: ${JSON.stringify(err)}`);
      if (this.isScoreIdentityCurrent(scheduleId, eventId, eventItemId, requestVersion)) {
        this.scoreError = '录入失败，请稍后重试';
      }
    } finally {
      this.isSavingScore = false;
      if (!this.showScoreSheet) {
        this.clearScoreSheetState();
      }
    }
  }

  private async doUpdateScore(scoreA: number, scoreB: number, scheduleId: number, eventId: number,
    eventItemId: number, requestVersion: number): Promise<void> {
    const notificationEpoch: number = NotificationService.getSessionEpoch();
    if (this.isInteractionLocked() ||
      !this.isScoreIdentityCurrent(scheduleId, eventId, eventItemId, requestVersion)) {
      return;
    }
    this.isSavingScore = true;
    const notificationEventName: string = this.selectedEventName;
    try {
      const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const result: MatchRecordResult =
        await ResultService.updateMatchResult(context, scheduleId, scoreA, scoreB);
      if (result.success) {
        NotificationService.publishScoreRecorded(context, eventId, scheduleId, notificationEventName,
          scoreA, scoreB, notificationEpoch);
        LiveViewService.refresh(context);
        WidgetService.refreshAll(context);
        if (!this.isCurrentSelection(eventId, eventItemId, requestVersion)) {
          return;
        }
        this.clearScoreSheetState();
        await this.loadSelectedEventItemData(context, eventId, eventItemId, requestVersion);
        this.getUIContext().getPromptAction().showToast({ message: result.message });
      } else {
        if (this.isScoreIdentityCurrent(scheduleId, eventId, eventItemId, requestVersion)) {
          this.scoreError = result.message;
        }
      }
    } catch (err) {
      Logger.error(SCHEDULE_PAGE_TAG, `Update score failed: ${JSON.stringify(err)}`);
      if (this.isScoreIdentityCurrent(scheduleId, eventId, eventItemId, requestVersion)) {
        this.scoreError = '修改失败，请稍后重试';
      }
    } finally {
      this.isSavingScore = false;
      if (!this.showScoreSheet) {
        this.clearScoreSheetState();
      }
    }
  }

  private isFinalRound(round: number): boolean {
    return round >= this.getMaxRoundFromRows();
  }

  private getMaxRoundFromRows(): number {
    let maxRound: number = 0;
    for (const row of this.scoreRows) {
      if (row.schedule.round > maxRound) {
        maxRound = row.schedule.round;
      }
    }
    return maxRound;
  }

  private getScoreSheetTitle(): string {
    const schedule: Schedule | null = this.scoreSchedule;
    if (schedule === null) {
      return '';
    }
    const prefix: string = this.editingExisting ? '修改比分' : '录入比分';
    return `${prefix}：${this.getTeamName(schedule.teamAId)} vs ${this.getTeamName(schedule.teamBId)}`;
  }

  @Builder
  scoreSheet() {
    Scroll() {
      Column({ space: SpacingConstants.SPACE_CARD }) {
        Text(this.getScoreSheetTitle())
          .fontSize(FontConstants.FONT_CARD_TITLE)
          .fontWeight(FontWeight.Medium)
          .fontColor(ColorConstants.TEXT_MAIN)
          .width('100%')

        Row({ space: SpacingConstants.SPACE_ITEM }) {
          TextInput({ placeholder: 'A 队得分', text: this.scoreInputA })
            .type(InputType.Number)
            .fontSize(FontConstants.FONT_BODY)
            .fontColor(ColorConstants.TEXT_MAIN)
            .placeholderColor(ColorConstants.TEXT_WEAK)
            .caretColor(ColorConstants.PRIMARY)
            .height(SpacingConstants.HEIGHT_INPUT)
            .backgroundColor(ColorConstants.BG_PAGE)
            .border({
              width: SpacingConstants.LINE_WIDTH,
              color: ColorConstants.LINE
            })
            .borderRadius(SpacingConstants.RADIUS_INPUT)
            .layoutWeight(1)
            .onChange((value: string) => {
              this.scoreInputA = value;
            })

          Text(':')
            .fontSize(FontConstants.FONT_TITLE)
            .fontColor(ColorConstants.TEXT_WEAK)

          TextInput({ placeholder: 'B 队得分', text: this.scoreInputB })
            .type(InputType.Number)
            .fontSize(FontConstants.FONT_BODY)
            .fontColor(ColorConstants.TEXT_MAIN)
            .placeholderColor(ColorConstants.TEXT_WEAK)
            .caretColor(ColorConstants.PRIMARY)
            .height(SpacingConstants.HEIGHT_INPUT)
            .backgroundColor(ColorConstants.BG_PAGE)
            .border({
              width: SpacingConstants.LINE_WIDTH,
              color: ColorConstants.LINE
            })
            .borderRadius(SpacingConstants.RADIUS_INPUT)
            .layoutWeight(1)
            .onChange((value: string) => {
              this.scoreInputB = value;
            })
        }
        .width('100%')

        if (this.scoreError !== '') {
          Text(this.scoreError)
            .fontSize(FontConstants.FONT_AUX)
            .fontColor(ColorConstants.DANGER)
            .width('100%')
        }

        Row({ space: SpacingConstants.SPACE_CARD }) {
          Button('取消')
            .layoutWeight(1)
            .height(SpacingConstants.HEIGHT_BUTTON)
            .fontSize(FontConstants.FONT_BODY)
            .fontColor(ColorConstants.TEXT_SUB)
            .backgroundColor(ColorConstants.BG_PAGE)
            .border({
              width: SpacingConstants.LINE_WIDTH,
              color: ColorConstants.LINE
            })
            .borderRadius(SpacingConstants.RADIUS_BUTTON)
            .enabled(!this.isSavingScore && !this.isCheckingDownstream)
            .onClick(() => {
              this.closeScoreSheet();
            })

          Button(this.isSavingScore ? '保存中…' : '保存')
            .layoutWeight(1)
            .height(SpacingConstants.HEIGHT_BUTTON)
            .fontSize(FontConstants.FONT_BODY)
            .fontWeight(FontWeight.Medium)
            .fontColor(ColorConstants.TEXT_ON_PRIMARY)
            .backgroundColor(this.isSavingScore ? ColorConstants.PRIMARY_DARK : ColorConstants.PRIMARY)
            .borderRadius(SpacingConstants.RADIUS_BUTTON)
            .enabled(!this.isSavingScore && !this.isCheckingDownstream && !this.isGenerating)
            .onClick(() => {
              this.handleScoreSave();
            })
        }
        .width('100%')
      }
      .width('100%')
      .padding({
        left: SpacingConstants.SPACE_PAGE,
        right: SpacingConstants.SPACE_PAGE,
        top: SpacingConstants.SPACE_CARD,
        bottom: SpacingConstants.SPACE_CARD
      })
      .constraintSize({ maxWidth: 640 })
      .alignSelf(ItemAlign.Center)
    }
    .width('100%')
    .height('100%')
    .align(Alignment.Top)
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Spring)
  }

  private getTeamName(teamId: number | null): string {
    if (teamId === null) {
      return '待定';
    }
    for (const entry of this.teamItems) {
      if (entry.id === teamId) {
        return entry.name;
      }
    }
    return `队伍${teamId}`;
  }

  private getVenueName(venueId: number | null): string {
    if (venueId === null) {
      return '未排期';
    }
    for (const entry of this.venueMap) {
      if (entry.id === venueId) {
        return entry.name;
      }
    }
    return '未知场地';
  }

  /** 第一轮轮空队伍（仅非 2 的幂时存在），由算法按当前队伍名单推导。 */
  private getRoundOneByes(): Array<string> {
    const teamIds: Array<string> = this.teamItems.map((entry: TeamEntry): string => entry.id.toString());
    const rounds: Array<Round> = ScheduleAlgorithm.generateBracket(teamIds);
    if (rounds.length === 0) {
      return [];
    }
    const byeNames: Array<string> = [];
    for (const teamId of rounds[0].byes) {
      byeNames.push(this.getTeamName(Number(teamId)));
    }
    return byeNames;
  }

  /** 第一轮轮空提示文案；无轮空时返回空字符串。 */
  private getRoundOneByeText(): string {
    const byeNames: Array<string> = this.getRoundOneByes();
    return byeNames.length === 0 ? '' : `本轮轮空：${byeNames.join('、')}`;
  }

  private getRounds(): Array<number> {
    const rounds: Array<number> = [];
    for (const row of this.scoreRows) {
      if (!rounds.includes(row.schedule.round)) {
        rounds.push(row.schedule.round);
      }
    }
    rounds.sort((first: number, second: number): number => first - second);
    return rounds;
  }

  private getRowsByRound(round: number): Array<ScheduleScoreRow> {
    return this.scoreRows.filter((row: ScheduleScoreRow): boolean => row.schedule.round === round);
  }

  private getTeamNamesText(): string {
    const names: Array<string> = this.teamItems.map((entry: TeamEntry): string => entry.name);
    return names.length === 0 ? '暂无' : names.join('、');
  }

  private goBack(): void {
    this.getUIContext().getRouter().back();
  }

  @Builder
  header() {
    AppPageHeader({
      title: '赛程管理',
      subtitle: this.selectedEventName === '' ? '' : `${this.selectedEventName}${this.selectedEventItemName === '' ? '' : ` · ${this.selectedEventItemName}`}`,
      onBack: (): void => { this.goBack(); }
    })
  }

  @Builder
  eventFilterBar() {
    Scroll() {
      Row({ space: SpacingConstants.SPACE_ITEM }) {
        ForEach(this.events, (event: Event) => {
          Text(event.name)
            .fontSize(FontConstants.FONT_AUX)
            .fontColor(this.selectedEventId === event.id ? ColorConstants.PRIMARY : ColorConstants.TEXT_SUB)
            .height(SpacingConstants.HEIGHT_FILTER)
            .padding({
              left: SpacingConstants.SPACE_CARD,
              right: SpacingConstants.SPACE_CARD
            })
            .backgroundColor(this.selectedEventId === event.id ? ColorConstants.BG_SECONDARY : ColorConstants.BG_CARD)
            .border({
              width: SpacingConstants.LINE_WIDTH,
              color: this.selectedEventId === event.id ? ColorConstants.PRIMARY : ColorConstants.LINE
            })
            .borderRadius(SpacingConstants.RADIUS_BUTTON)
            .onClick(() => {
              this.selectEvent(event);
            })
        }, (event: Event) => event.id.toString())
      }
    }
    .scrollable(ScrollDirection.Horizontal)
    .scrollBar(BarState.Off)
    .width('100%')
    .padding({
      left: SpacingConstants.SPACE_PAGE,
      right: SpacingConstants.SPACE_PAGE,
      top: SpacingConstants.SPACE_CARD,
      bottom: SpacingConstants.SPACE_ITEM
    })
  }

  @Builder
  eventItemFilterBar() {
    if (this.eventItems.length > 0) {
      Scroll() {
        Row({ space: SpacingConstants.SPACE_ITEM }) {
          ForEach(this.eventItems, (item: EventItem) => {
            Text(item.name)
              .fontSize(FontConstants.FONT_AUX)
              .fontColor(this.selectedEventItemId === item.id ? ColorConstants.PRIMARY : ColorConstants.TEXT_SUB)
              .height(SpacingConstants.HEIGHT_FILTER)
              .padding({ left: SpacingConstants.SPACE_CARD, right: SpacingConstants.SPACE_CARD })
              .backgroundColor(this.selectedEventItemId === item.id ? ColorConstants.BG_SECONDARY : ColorConstants.BG_CARD)
              .border({
                width: SpacingConstants.LINE_WIDTH,
                color: this.selectedEventItemId === item.id ? ColorConstants.PRIMARY : ColorConstants.LINE
              })
              .borderRadius(SpacingConstants.RADIUS_BUTTON)
              .onClick(() => {
                this.selectEventItem(item);
              })
          }, (item: EventItem) => item.id.toString())
        }
      }
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .width('100%')
      .padding({
        left: SpacingConstants.SPACE_PAGE,
        right: SpacingConstants.SPACE_PAGE,
        bottom: SpacingConstants.SPACE_ITEM
      })
    }
  }

  @Builder
  matchRow(row: ScheduleScoreRow) {
    Column() {
      Row() {
        Text(`${this.getTeamName(row.schedule.teamAId)} vs ${this.getTeamName(row.schedule.teamBId)}`)
          .fontSize(FontConstants.FONT_BODY)
          .fontWeight(FontWeight.Medium)
          .fontColor(ColorConstants.TEXT_MAIN)
          .layoutWeight(1)
      }
      .width('100%')

      Row() {
        Text(row.schedule.matchTime === '' ? '时间待定' : row.schedule.matchTime)
          .fontSize(FontConstants.FONT_AUX)
          .fontColor(ColorConstants.TEXT_SUB)
          .layoutWeight(1)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })

        Text('场地')
          .fontSize(FontConstants.FONT_AUX)
          .fontColor(ColorConstants.TEXT_WEAK)
        Text(this.getVenueName(row.schedule.venueId))
          .fontSize(FontConstants.FONT_AUX)
          .fontColor(ColorConstants.TEXT_SUB)
          .margin({ left: SpacingConstants.SPACE_ITEM })
          .layoutWeight(1)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Blank()
        Text(this.getScheduleStatusLabel(row.schedule.status))
          .fontSize(FontConstants.FONT_SMALL)
          .fontColor(this.getScheduleStatusColor(row.schedule.status))
      }
      .width('100%')
      .margin({ top: SpacingConstants.SPACE_ITEM })

      Row() {
        Text('比分')
          .fontSize(FontConstants.FONT_AUX)
          .fontColor(ColorConstants.TEXT_WEAK)
        Text(row.hasResult ? row.scoreText : '待定')
          .fontSize(FontConstants.FONT_BODY)
          .fontWeight(FontWeight.Medium)
          .fontColor(row.hasResult ? ColorConstants.TEXT_MAIN : ColorConstants.TEXT_WEAK)
          .margin({ left: SpacingConstants.SPACE_ITEM })
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)

        if (row.hasResult && !this.isInteractionLocked()) {
          this.scoreActionButton('修改比分', ColorConstants.BG_CARD, ColorConstants.PRIMARY, ColorConstants.PRIMARY,
            (): void => {
              this.openScoreSheet(row);
            })
        } else if (row.schedule.teamAId !== null && row.schedule.teamBId !== null && !this.isInteractionLocked()) {
          this.scoreActionButton('录入比分', ColorConstants.PRIMARY, ColorConstants.TEXT_ON_PRIMARY, ColorConstants.PRIMARY,
            (): void => {
              this.openScoreSheet(row);
            })
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      .margin({ top: SpacingConstants.SPACE_ITEM })
    }
    .width('100%')
  }

  @Builder
  scoreActionButton(label: string, backgroundColor: ResourceColor, fontColor: ResourceColor, borderColor: ResourceColor,
    action: () => void) {
    Button(label)
      .fontSize(FontConstants.FONT_SMALL)
      .fontColor(fontColor)
      .height(SpacingConstants.HEIGHT_FILTER)
      .padding({
        left: SpacingConstants.SPACE_CARD,
        right: SpacingConstants.SPACE_CARD
      })
      .backgroundColor(backgroundColor)
      .border({
        width: SpacingConstants.LINE_WIDTH,
        color: borderColor
      })
      .borderRadius(SpacingConstants.RADIUS_BUTTON)
      .onClick(() => {
        action();
      })
  }

  private getScheduleStatusLabel(status: string): string {
    if (status === Schedule.STATUS_FINISHED) {
      return '已完赛';
    }
    if (status === Schedule.STATUS_SCHEDULED) {
      return '已排期';
    }
    return '未排期';
  }

  private getScheduleStatusColor(status: string): ResourceColor {
    if (status === Schedule.STATUS_FINISHED) {
      return ColorConstants.SUCCESS;
    }
    if (status === Schedule.STATUS_SCHEDULED) {
      return ColorConstants.TEXT_SUB;
    }
    return ColorConstants.WARNING;
  }

  @Builder
  roundSection(round: number) {
    Column({ space: SpacingConstants.SPACE_CARD }) {
      Row() {
        Text(`第 ${round} 轮`)
          .fontSize(FontConstants.FONT_CARD_TITLE)
          .fontWeight(FontWeight.Medium)
          .fontColor(ColorConstants.TEXT_MAIN)
        Blank()
        Text(`共 ${this.getRowsByRound(round).length} 场`)
          .fontSize(FontConstants.FONT_AUX)
          .fontColor(ColorConstants.TEXT_WEAK)
      }
      .width('100%')

      if (round === 1 && this.getRoundOneByeText() !== '') {
        Text(this.getRoundOneByeText())
          .fontSize(FontConstants.FONT_AUX)
          .fontColor(ColorConstants.WARNING)
          .width('100%')
      }

      ForEach(this.getRowsByRound(round), (row: ScheduleScoreRow) => {
        Column({ space: SpacingConstants.SPACE_CARD }) {
          this.matchRow(row)
          Divider()
            .color(ColorConstants.LINE)
        }
        .width('100%')
      }, (row: ScheduleScoreRow) => `${this.listVersion}_${row.schedule.id}`)
    }
    .width('100%')
    .padding(SpacingConstants.SPACE_CARD)
    .backgroundColor(ColorConstants.BG_CARD)
    .borderRadius(SpacingConstants.RADIUS_CARD)
  }

  @Builder
  scheduleContent() {
    List({ space: SpacingConstants.SPACE_CARD }) {
      ForEach(this.getRounds(), (round: number) => {
        ListItem() {
          this.roundSection(round)
        }
      }, (round: number) => `${this.listVersion}_round_${round}`)
    }
    .width('100%')
    .layoutWeight(1)
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Spring)
    .padding({
      left: SpacingConstants.SPACE_PAGE,
      right: SpacingConstants.SPACE_PAGE,
      bottom: SpacingConstants.SPACE_CARD
    })
  }

  @Builder
  bottomBar() {
    Row() {
      if (this.isAdminMode()) {
        Button(this.isGenerating ? '生成中…' : (this.schedules.length > 0 ? '重新生成赛程' : '生成赛程'))
          .width('100%')
          .height(SpacingConstants.HEIGHT_BUTTON)
          .fontSize(FontConstants.FONT_BODY)
          .fontWeight(FontWeight.Medium)
          .fontColor(ColorConstants.TEXT_ON_PRIMARY)
          .backgroundColor(this.canGenerate() ? ColorConstants.PRIMARY : ColorConstants.TEXT_WEAK)
          .borderRadius(SpacingConstants.RADIUS_BUTTON)
          .enabled(this.canGenerate())
          .onClick(() => {
            this.handleGenerateClick();
          })
      } else if (this.isTeacherMode()) {
        Text('教师模式：可录入/修改比分，赛程生成仅管理员可用')
          .fontSize(FontConstants.FONT_AUX)
          .fontColor(ColorConstants.TEXT_SUB)
          .width('100%')
          .textAlign(TextAlign.Center)
      }
    }
    .width('100%')
    .padding({
      left: SpacingConstants.SPACE_PAGE,
      right: SpacingConstants.SPACE_PAGE,
      top: SpacingConstants.SPACE_ITEM,
      bottom: SpacingConstants.SPACE_ITEM
    })
    .constraintSize({ maxWidth: 560 })
    .alignSelf(ItemAlign.Center)
    .attributeModifier(this.toolbarSurface)
    .border({
      width: {
        top: SpacingConstants.LINE_WIDTH
      },
      color: ColorConstants.LINE
    })
  }

  private canGenerate(): boolean {
    return !this.isInteractionLocked() && this.selectedEventItemId > 0 &&
      this.teamItems.length >= MIN_TEAM_COUNT;
  }

  build() {
    Navigation() {
      Column() {
        this.eventFilterBar()
        this.eventItemFilterBar()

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
        } else {
          Scroll() {
            Column({ space: SpacingConstants.SPACE_CARD }) {
              Column() {
                Row() {
                  Text('赛事准备情况')
                    .fontSize(FontConstants.FONT_CARD_TITLE)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(ColorConstants.TEXT_MAIN)
                  Blank()
                  Text(this.rosterCount > 0 ? `已审核队伍 ${this.rosterCount} 支` : '暂无已审核队伍')
                    .fontSize(FontConstants.FONT_AUX)
                    .fontColor(this.rosterCount > 0 ? ColorConstants.SUCCESS : ColorConstants.TEXT_WEAK)
                }
                .width('100%')

                Row() {
                  Text('参赛队伍')
                    .fontSize(FontConstants.FONT_AUX)
                    .fontColor(ColorConstants.TEXT_WEAK)
                  Text(`${this.teamItems.length} 支`)
                    .fontSize(FontConstants.FONT_AUX)
                    .fontColor(ColorConstants.TEXT_SUB)
                    .margin({ left: SpacingConstants.SPACE_ITEM })
                    .layoutWeight(1)
                }
                .width('100%')
                .alignItems(VerticalAlign.Top)
                .margin({ top: SpacingConstants.SPACE_ITEM })

                if (this.teamItems.length > 0) {
                  Row() {
                    Text('队伍名单')
                      .fontSize(FontConstants.FONT_AUX)
                      .fontColor(ColorConstants.TEXT_WEAK)
                    Text(this.getTeamNamesText())
                      .fontSize(FontConstants.FONT_AUX)
                      .fontColor(ColorConstants.TEXT_SUB)
                      .maxLines(2)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .margin({ left: SpacingConstants.SPACE_ITEM })
                      .layoutWeight(1)
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Top)
                  .margin({ top: SpacingConstants.SPACE_ITEM })
                }

                Row() {
                  Text('可用时间段')
                    .fontSize(FontConstants.FONT_AUX)
                    .fontColor(ColorConstants.TEXT_WEAK)
                  Text(`${this.timeSlots.length} 个`)
                    .fontSize(FontConstants.FONT_AUX)
                    .fontColor(ColorConstants.TEXT_SUB)
                    .margin({ left: SpacingConstants.SPACE_ITEM })
                    .layoutWeight(1)
                }
                .width('100%')
                .alignItems(VerticalAlign.Top)
                .margin({ top: SpacingConstants.SPACE_ITEM })

                Row() {
                  Text('已生成场次')
                    .fontSize(FontConstants.FONT_AUX)
                    .fontColor(ColorConstants.TEXT_WEAK)
                  Text(`${this.schedules.length} 场`)
                    .fontSize(FontConstants.FONT_AUX)
                    .fontColor(this.schedules.length > 0 ? ColorConstants.SUCCESS : ColorConstants.TEXT_SUB)
                    .margin({ left: SpacingConstants.SPACE_ITEM })
                    .layoutWeight(1)
                }
                .width('100%')
                .alignItems(VerticalAlign.Top)
                .margin({ top: SpacingConstants.SPACE_ITEM })
              }
              .width('100%')
              .padding(SpacingConstants.SPACE_CARD_PADDING)
              .backgroundColor(ColorConstants.BG_CARD)
              .borderRadius(SpacingConstants.RADIUS_CARD)
              .shadow({
                radius: SpacingConstants.SHADOW_CARD_RADIUS,
                color: SpacingConstants.SHADOW_CARD_COLOR,
                offsetX: SpacingConstants.SHADOW_CARD_OFFSET_X,
                offsetY: SpacingConstants.SHADOW_CARD_OFFSET_Y
              })

              if (this.tipMessage !== '') {
                Text(this.tipMessage)
                  .fontSize(FontConstants.FONT_AUX)
                  .fontColor(ColorConstants.DANGER)
                  .width('100%')
                  .padding({
                    left: SpacingConstants.SPACE_CARD_PADDING,
                    right: SpacingConstants.SPACE_CARD_PADDING
                  })
                  .backgroundColor(ColorConstants.BG_CARD)
                  .borderRadius(SpacingConstants.RADIUS_CARD)
              }

              if (this.schedules.length === 0) {
                EmptyState({
                  message: this.getEmptyMessage(),
                  description: this.getEmptyDescription()
                })
                  .width('100%')
                  .padding({ top: SpacingConstants.SPACE_GROUP, bottom: SpacingConstants.SPACE_GROUP })
              } else {
                ForEach(this.getRounds(), (round: number) => {
                  this.roundSection(round)
                }, (round: number) => `${this.listVersion}_round_${round}`)
              }
            }
            .width('100%')
            .padding({
              left: SpacingConstants.SPACE_PAGE,
              right: SpacingConstants.SPACE_PAGE,
              top: SpacingConstants.SPACE_CARD,
              bottom: SpacingConstants.SPACE_GROUP
            })
          }
          .layoutWeight(1)
          .scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring)
        }

        this.bottomBar()
      }
      .width('100%')
      .height('100%')
      .backgroundColor(ColorConstants.BG_PAGE)
      .bindSheet($$this.showScoreSheet, this.scoreSheet(), this.nativeScoreSheetOptions)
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

  private getEmptyMessage(): string {
    if (this.selectedEventId > 0 && this.eventItems.length === 0) {
      return '暂无可编排团体项目';
    }
    if (this.teamItems.length < MIN_TEAM_COUNT) {
      return '暂无足够参赛队伍';
    }
    if (this.timeSlots.length === 0) {
      return '未配置可用时间段';
    }
    return '暂未生成赛程';
  }

  private getEmptyDescription(): string {
    if (this.selectedEventId > 0 && this.eventItems.length === 0) {
      return '当前赛事没有团体项目，无法生成淘汰赛程';
    }
    if (this.teamItems.length < MIN_TEAM_COUNT) {
      return '已审核通过的团队参赛队伍不足 2 支，先完成报名审核';
    }
    if (this.timeSlots.length === 0) {
      return '请先为该赛事配置场地与可用时间段';
    }
    return '点击底部按钮一键生成单淘汰赛程';
  }
}
