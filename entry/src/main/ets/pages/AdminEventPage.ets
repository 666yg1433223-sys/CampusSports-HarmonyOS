import { common } from '@kit.AbilityKit';
import { EmptyState } from '../common/components/EmptyState';
import { LoadingView } from '../common/components/LoadingView';
import { ColorConstants } from '../common/theme/ColorConstants';
import { FontConstants } from '../common/theme/FontConstants';
import { SpacingConstants } from '../common/theme/SpacingConstants';
import { Logger } from '../common/utils/Logger';
import { BreakpointSystem } from '../common/utils/BreakpointSystem';
import { EventDisplayUtil } from '../common/utils/EventDisplayUtil';
import { Event } from '../model/Event';
import { EventItem } from '../model/EventItem';
import { User } from '../model/User';
import { AuthService } from '../service/AuthService';
import { EventService } from '../service/EventService';

const ADMIN_EVENT_TAG: string = 'AdminEventPage';
const VIEW_MODE_LIST: string = 'list';
const VIEW_MODE_FORM: string = 'form';
const FORM_FIELD_START: string = 'start';
const FORM_FIELD_END: string = 'end';
const FORM_FIELD_DEADLINE: string = 'deadline';
const DATE_TIME_PATTERN: RegExp = /^(\d{4})-(\d{2})-(\d{2}) (\d{2}):(\d{2})$/;

interface StatusOption {
  label: string;
  value: string;
}

interface GenderOption {
  label: string;
  value: string;
}

interface ScopeOption {
  label: string;
  value: string;
}

/**
 * 项目表单草稿：id 为 0 表示新增项目。
 * @Observed + @Track 保证表单内字段修改能即时刷新界面。
 */
@Observed
class EventItemDraft {
  @Track key: string = '';
  @Track itemId: number = 0;
  @Track name: string = '';
  @Track type: string = EventItem.TYPE_INDIVIDUAL;
  @Track maxParticipantsText: string = '';
  @Track teamSizeLimitText: string = '';
}

/**
 * 管理员赛事管理页：赛事列表 + 新建/编辑/发布/关闭。
 * 参考主流管理列表页与表单页，数据读写只走 EventService。
 */
@Entry
@Component
struct AdminEventPage {
  @State viewMode: string = VIEW_MODE_LIST;
  @State isWide: boolean = false;
  private breakpointSystem: BreakpointSystem = new BreakpointSystem();
  @State eventList: Array<Event> = [];
  @State isLoading: boolean = true;
  @State loadError: boolean = false;
  @State isSaving: boolean = false;
  @State listVersion: number = 0;

  @State editingEventId: number = 0;
  @State formName: string = '';
  @State formDescription: string = '';
  @State formRule: string = '';
  @State formGenderGroup: string = '';
  @State formScope: string = Event.SCOPE_ALL;
  @State formScopeValue: string = '';
  @State formStartTime: string = '';
  @State formEndTime: string = '';
  @State formDeadline: string = '';
  @State formStatus: string = Event.STATUS_NOT_STARTED;
  @State formItems: Array<EventItemDraft> = [];
  @State formError: string = '';
  @State formItemsVersion: number = 0;

  @State showDateTimeSheet: boolean = false;
  @State pickingField: string = '';
  @State pickerStartDate: Date = new Date();
  @State pickerEndDate: Date = new Date();
  @State pickerSelectedDate: Date = new Date();
  @State pickerSelectedTime: Date = new Date();
  @State pickerYear: number = 2026;
  @State pickerMonth: number = 1;
  @State pickerDay: number = 1;
  @State pickerHour: number = 9;
  @State pickerMinute: number = 0;

  private currentAdminId: number = 0;
  @State currentUserRole: string = '';
  private nextDraftKey: number = 1;

  private readonly statusOptions: Array<StatusOption> = [
    { label: '未开始', value: Event.STATUS_NOT_STARTED },
    { label: '报名中', value: Event.STATUS_REGISTERING },
    { label: '已截止', value: Event.STATUS_CLOSED },
    { label: '进行中', value: Event.STATUS_ONGOING },
    { label: '已结束', value: Event.STATUS_FINISHED }
  ];

  private readonly genderOptions: Array<GenderOption> = [
    { label: '男子', value: '男子' },
    { label: '女子', value: '女子' },
    { label: '混合', value: '混合' },
    { label: '不限', value: '不限' }
  ];

  private readonly scopeOptions: Array<ScopeOption> = [
    { label: '不限', value: Event.SCOPE_ALL },
    { label: '仅本校', value: Event.SCOPE_SCHOOL },
    { label: '仅指定学院', value: Event.SCOPE_COLLEGE },
    { label: '仅指定班级', value: Event.SCOPE_CLASS }
  ];

  aboutToAppear(): void {
    this.loadAdminInfo();
    this.loadEvents();
    const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
    this.breakpointSystem.register(context, (breakpoint: string): void => {
      this.isWide = this.breakpointSystem.isWideForLayout();
    });
  }

  aboutToDisappear(): void {
    this.breakpointSystem.unregister();
  }

  private async loadAdminInfo(): Promise<void> {
    try {
      const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const user = await AuthService.getCurrentUser(context);
      this.currentAdminId = user === null ? 0 : user.id;
      this.currentUserRole = user === null ? '' : user.role;
    } catch (err) {
      Logger.error(ADMIN_EVENT_TAG, `Load admin info failed: ${JSON.stringify(err)}`);
    }
  }

  private isAdminMode(): boolean {
    return this.currentUserRole === User.ROLE_ADMIN;
  }

  private isTeacherMode(): boolean {
    return this.currentUserRole === User.ROLE_TEACHER;
  }

  private requireAdmin(): boolean {
    if (this.isAdminMode()) {
      return true;
    }
    this.getUIContext().getPromptAction().showToast({ message: '无权限操作，仅管理员可执行' });
    return false;
  }

  private async loadEvents(): Promise<void> {
    this.isLoading = true;
    this.loadError = false;
    try {
      const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      this.eventList = await EventService.getEventList(context);
      this.listVersion++;
    } catch (err) {
      Logger.error(ADMIN_EVENT_TAG, `Load events failed: ${JSON.stringify(err)}`);
      this.loadError = true;
    } finally {
      this.isLoading = false;
    }
  }

  private goBackOrCancel(): void {
    if (this.viewMode === VIEW_MODE_LIST) {
      this.getUIContext().getRouter().back();
    } else {
      this.viewMode = VIEW_MODE_LIST;
      this.formError = '';
    }
  }

  private getTitleText(): string {
    if (this.viewMode === VIEW_MODE_FORM) {
      return this.editingEventId === 0 ? '新建赛事' : '编辑赛事';
    }
    return this.isTeacherMode() ? '赛事管理（只读）' : '赛事管理';
  }

  private startCreate(): void {
    if (!this.requireAdmin()) {
      return;
    }
    this.editingEventId = 0;
    this.formName = '';
    this.formDescription = '';
    this.formRule = '';
    this.formGenderGroup = '不限';
    this.formScope = Event.SCOPE_ALL;
    this.formScopeValue = '';
    this.formStartTime = '';
    this.formEndTime = '';
    this.formDeadline = '';
    this.formStatus = Event.STATUS_NOT_STARTED;
    this.formError = '';
    this.formItems = [this.createEmptyDraft()];
    this.viewMode = VIEW_MODE_FORM;
  }

  private async startEdit(event: Event): Promise<void> {
    if (!this.requireAdmin()) {
      return;
    }
    this.isLoading = true;
    try {
      const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const items = await EventService.getItemsByEvent(context, event.id);
      this.editingEventId = event.id;
      this.formName = event.name;
      this.formDescription = event.description;
      this.formRule = event.rule;
      this.formGenderGroup = event.genderGroup;
      this.formScope = event.scope;
      this.formScopeValue = event.scopeValue;
      this.formStartTime = event.startTime;
      this.formEndTime = event.endTime;
      this.formDeadline = event.registerDeadline;
      this.formStatus = event.status;
      this.formError = '';
      this.formItems = this.buildDraftsFromItems(items);
      this.viewMode = VIEW_MODE_FORM;
    } catch (err) {
      Logger.error(ADMIN_EVENT_TAG, `Load event items failed: ${JSON.stringify(err)}`);
      this.getUIContext().getPromptAction().showToast({ message: '加载赛事项目失败，请重试' });
    } finally {
      this.isLoading = false;
    }
  }

  private buildDraftsFromItems(items: Array<EventItem>): Array<EventItemDraft> {
    const drafts: Array<EventItemDraft> = [];
    for (const item of items) {
      const draft: EventItemDraft = new EventItemDraft();
      draft.key = `draft_${this.nextDraftKey}`;
      this.nextDraftKey++;
      draft.itemId = item.id;
      draft.name = item.name;
      draft.type = item.type;
      draft.maxParticipantsText = item.maxParticipants.toString();
      draft.teamSizeLimitText = item.teamSizeLimit.toString();
      drafts.push(draft);
    }
    return drafts;
  }

  private createEmptyDraft(): EventItemDraft {
    const draft: EventItemDraft = new EventItemDraft();
    draft.key = `draft_${this.nextDraftKey}`;
    this.nextDraftKey++;
    return draft;
  }

  private addItem(): void {
    this.formItems.push(this.createEmptyDraft());
  }

  private removeItem(key: string): void {
    const index: number = this.formItems.findIndex((draft: EventItemDraft): boolean => draft.key === key);
    if (index >= 0) {
      this.formItems.splice(index, 1);
      this.formItemsVersion++;
    }
  }

  /**
   * 切换项目类型：直接改状态数组元素并递增版本号强制项目行重建。
   * （实测 @Builder 内修改 @Observed 对象属性不会触发该 Builder 重渲染）
   */
  private setDraftType(index: number, type: string): void {
    if (index >= 0 && index < this.formItems.length) {
      this.formItems[index].type = type;
      this.formItemsVersion++;
    }
  }

  private isTimeFormatValid(value: string): boolean {
    return DATE_TIME_PATTERN.test(value);
  }

  /**
   * 把表单里的时间文本解析为 Date；格式不对时返回 null。
   */
  private parseDateTimeText(text: string): Date | null {
    const match: RegExpExecArray | null = DATE_TIME_PATTERN.exec(text);
    if (match === null) {
      return null;
    }
    return new Date(
      Number(match[1]), Number(match[2]) - 1, Number(match[3]),
      Number(match[4]), Number(match[5])
    );
  }

  private formatDateParts(year: number, month: number, day: number): string {
    const pad = (value: number): string => (value < 10 ? '0' + value : '' + value);
    return `${year}-${pad(month)}-${pad(day)}`;
  }

  private formatTimeValue(hour: number, minute: number): string {
    const pad = (value: number): string => (value < 10 ? '0' + value : '' + value);
    return `${pad(hour)}:${pad(minute)}`;
  }

  private setFormTime(field: string, value: string): void {
    if (field === FORM_FIELD_START) {
      this.formStartTime = value;
    } else if (field === FORM_FIELD_END) {
      this.formEndTime = value;
    } else if (field === FORM_FIELD_DEADLINE) {
      this.formDeadline = value;
    }
  }

  private getFormTime(field: string): string {
    if (field === FORM_FIELD_START) {
      return this.formStartTime;
    }
    if (field === FORM_FIELD_END) {
      return this.formEndTime;
    }
    return this.formDeadline;
  }

  /**
   * 闹钟式时间选择：先滑日期滚轮，再滑时间滚轮，选完回填表单。
   */
  private openDateTimePicker(field: string): void {
    const currentText: string = this.getFormTime(field);
    const current: Date | null = this.parseDateTimeText(currentText);
    const base: Date = current === null ? new Date() : current;
    // 打开弹层时一次性固定可选范围与初始选中，滚动过程中不再改写，避免滚轮互相跳变。
    this.pickerStartDate = new Date(base.getFullYear() - 5, 0, 1);
    this.pickerEndDate = new Date(base.getFullYear() + 5, 11, 31);
    this.pickerSelectedDate = new Date(base.getFullYear(), base.getMonth(), base.getDate());
    this.pickerSelectedTime = new Date(base.getFullYear(), base.getMonth(), base.getDate(),
      base.getHours(), base.getMinutes());
    this.pickerYear = base.getFullYear();
    this.pickerMonth = base.getMonth() + 1;
    this.pickerDay = base.getDate();
    this.pickerHour = base.getHours();
    this.pickerMinute = base.getMinutes();
    this.pickingField = field;
    this.showDateTimeSheet = true;
  }

  private confirmDateTimePick(): void {
    const value: string = `${this.formatDateParts(this.pickerYear, this.pickerMonth, this.pickerDay)} ` +
      `${this.formatTimeValue(this.pickerHour, this.pickerMinute)}`;
    this.setFormTime(this.pickingField, value);
    this.showDateTimeSheet = false;
  }

  private validateForm(): string {
    if (this.formName.trim() === '') {
      return '请输入赛事名称';
    }
    if (!this.isTimeFormatValid(this.formStartTime)) {
      return '开始时间格式应为 yyyy-MM-dd HH:mm';
    }
    if (!this.isTimeFormatValid(this.formEndTime)) {
      return '结束时间格式应为 yyyy-MM-dd HH:mm';
    }
    if (!this.isTimeFormatValid(this.formDeadline)) {
      return '报名截止时间格式应为 yyyy-MM-dd HH:mm';
    }
    if (this.formItems.length === 0) {
      return '请至少添加一个比赛项目';
    }
    if ((this.formScope === Event.SCOPE_COLLEGE || this.formScope === Event.SCOPE_CLASS) &&
        this.formScopeValue.trim() === '') {
      return this.formScope === Event.SCOPE_COLLEGE ?
        '请填写参赛学院名称（多个用逗号分隔）' : '请填写参赛班级名称（多个用逗号分隔）';
    }
    for (const draft of this.formItems) {
      const itemName: string = draft.name.trim();
      if (itemName === '') {
        return '项目名称不能为空';
      }
      const maxParticipants: number = Number(draft.maxParticipantsText);
      if (Number.isNaN(maxParticipants) || maxParticipants <= 0) {
        return `${itemName} 的人数/队伍上限需大于 0`;
      }
      if (draft.type === EventItem.TYPE_TEAM) {
        const teamSizeLimit: number = Number(draft.teamSizeLimitText);
        if (Number.isNaN(teamSizeLimit) || teamSizeLimit <= 0) {
          return `${itemName} 的每队人数需大于 0`;
        }
      }
    }
    return '';
  }

  private buildItemsFromDrafts(): Array<EventItem> {
    const items: Array<EventItem> = [];
    for (const draft of this.formItems) {
      const item: EventItem = new EventItem();
      item.id = draft.itemId;
      item.eventId = this.editingEventId;
      item.name = draft.name.trim();
      item.type = draft.type;
      item.maxParticipants = Number(draft.maxParticipantsText);
      item.teamSizeLimit = draft.type === EventItem.TYPE_TEAM ? Number(draft.teamSizeLimitText) : 1;
      items.push(item);
    }
    return items;
  }

  private async handleSave(): Promise<void> {
    const error: string = this.validateForm();
    if (error !== '') {
      this.formError = error;
      return;
    }
    this.formError = '';
    this.isSaving = true;
    try {
      const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const event: Event = new Event();
      event.id = this.editingEventId;
      event.name = this.formName.trim();
      event.description = this.formDescription.trim();
      event.rule = this.formRule.trim();
      event.genderGroup = this.formGenderGroup;
      event.scope = this.formScope;
      event.scopeValue = this.formScopeValue.trim();
      event.startTime = this.formStartTime.trim();
      event.endTime = this.formEndTime.trim();
      event.registerDeadline = this.formDeadline.trim();
      event.status = this.formStatus;
      event.createdBy = this.currentAdminId;

      const items: Array<EventItem> = this.buildItemsFromDrafts();
      if (this.editingEventId === 0) {
        await EventService.createEventWithItems(context, event, items);
      } else {
        await EventService.updateEvent(context, event);
        await EventService.saveEventItems(context, this.editingEventId, items);
      }
      const isCreate: boolean = this.editingEventId === 0;
      this.viewMode = VIEW_MODE_LIST;
      this.editingEventId = 0;
      await this.loadEvents();
      this.getUIContext().getPromptAction().showToast({ message: isCreate ? '赛事创建成功' : '赛事保存成功' });
    } catch (err) {
      Logger.error(ADMIN_EVENT_TAG, `Save event failed: ${JSON.stringify(err)}`);
      this.formError = '保存失败，请稍后重试';
    } finally {
      this.isSaving = false;
    }
  }

  private async handleStatusChange(event: Event, status: string, successMessage: string): Promise<void> {
    if (this.isTeacherMode() && status !== Event.STATUS_ONGOING) {
      this.getUIContext().getPromptAction().showToast({ message: '无权限操作，仅管理员可执行' });
      return;
    }
    try {
      const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const updated: boolean = await EventService.updateEventStatus(context, event.id, status);
      if (updated) {
        await this.loadEvents();
        this.getUIContext().getPromptAction().showToast({ message: successMessage });
      } else {
        this.getUIContext().getPromptAction().showToast({ message: '操作失败，请重试' });
      }
    } catch (err) {
      Logger.error(ADMIN_EVENT_TAG, `Update event status failed: ${JSON.stringify(err)}`);
      this.getUIContext().getPromptAction().showToast({ message: '操作失败，请稍后重试' });
    }
  }

  private formatEventTime(event: Event): string {
    if (event.startTime === '' && event.endTime === '') {
      return '未设置';
    }
    if (event.startTime === '') {
      return event.endTime;
    }
    if (event.endTime === '') {
      return event.startTime;
    }
    return `${event.startTime} ~ ${event.endTime}`;
  }

  @Builder
  header() {
    Row() {
      Text(this.viewMode === VIEW_MODE_LIST ? '返回' : '取消')
        .fontSize(FontConstants.FONT_BODY)
        .fontColor(ColorConstants.TEXT_SUB)
        .padding({
          left: SpacingConstants.SPACE_PAGE,
          right: SpacingConstants.SPACE_ITEM
        })
        .onClick(() => {
          this.goBackOrCancel();
        })

      Text(this.getTitleText())
        .fontSize(FontConstants.FONT_TITLE)
        .fontWeight(FontWeight.Medium)
        .fontColor(ColorConstants.TEXT_MAIN)

      Blank()

      if (this.viewMode === VIEW_MODE_LIST && this.isAdminMode()) {
        Text('新建')
          .fontSize(FontConstants.FONT_BODY)
          .fontWeight(FontWeight.Medium)
          .fontColor(ColorConstants.PRIMARY)
          .padding({
            left: SpacingConstants.SPACE_ITEM,
            right: SpacingConstants.SPACE_PAGE
          })
          .onClick(() => {
            this.startCreate();
          })
      }
    }
    .width('100%')
    .padding({
      top: SpacingConstants.SPACE_CARD,
      bottom: SpacingConstants.SPACE_CARD
    })
    .backgroundColor(ColorConstants.BG_CARD)
  }

  @Builder
  smallActionButton(label: string, backgroundColor: ResourceColor, fontColor: ResourceColor, borderColor: ResourceColor,
    action: () => void) {
    Button(label)
      .fontSize(FontConstants.FONT_AUX)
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

  @Builder
  adminEventCard(event: Event) {
    Column() {
      Row() {
        Text(event.name)
          .fontSize(FontConstants.FONT_CARD_TITLE)
          .fontWeight(FontWeight.Medium)
          .fontColor(ColorConstants.TEXT_MAIN)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)

        Text(EventDisplayUtil.getStatusLabel(event.status))
          .fontSize(FontConstants.FONT_SMALL)
          .fontColor(EventDisplayUtil.getStatusColor(event.status))
          .height(SpacingConstants.HEIGHT_TAG)
          .padding({
            left: SpacingConstants.SPACE_ITEM,
            right: SpacingConstants.SPACE_ITEM
          })
          .backgroundColor(ColorConstants.BG_PAGE)
          .borderRadius(SpacingConstants.RADIUS_BUTTON)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Row() {
        Text('报名截止')
          .fontSize(FontConstants.FONT_AUX)
          .fontColor(ColorConstants.TEXT_WEAK)
        Text(event.registerDeadline === '' ? '未设置' : event.registerDeadline)
          .fontSize(FontConstants.FONT_AUX)
          .fontColor(ColorConstants.TEXT_SUB)
          .margin({ left: SpacingConstants.SPACE_ITEM })
          .layoutWeight(1)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .width('100%')
      .margin({ top: SpacingConstants.SPACE_ITEM })

      Row() {
        Text('赛事时间')
          .fontSize(FontConstants.FONT_AUX)
          .fontColor(ColorConstants.TEXT_WEAK)
        Text(this.formatEventTime(event))
          .fontSize(FontConstants.FONT_AUX)
          .fontColor(ColorConstants.TEXT_SUB)
          .margin({ left: SpacingConstants.SPACE_ITEM })
          .layoutWeight(1)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .width('100%')
      .margin({ top: SpacingConstants.SPACE_ITEM })

      if (this.isAdminMode()) {
        Row() {
          Text('赛事公告')
            .fontSize(FontConstants.FONT_BODY)
            .fontColor(ColorConstants.TEXT_MAIN)
            .layoutWeight(1)

          Text('管理')
            .fontSize(FontConstants.FONT_AUX)
            .fontColor(ColorConstants.PRIMARY)
        }
        .width('100%')
        .height(SpacingConstants.HEIGHT_FILTER)
        .margin({ top: SpacingConstants.SPACE_ITEM })
        .padding({
          left: SpacingConstants.SPACE_CARD,
          right: SpacingConstants.SPACE_CARD
        })
        .backgroundColor(ColorConstants.BG_PAGE)
        .borderRadius(SpacingConstants.RADIUS_BUTTON)
        .onClick(() => {
          this.getUIContext().getRouter().pushUrl({
            url: 'pages/AdminAnnouncementPage',
            params: { eventId: event.id, eventName: event.name }
          });
        })
      }

      Row({ space: SpacingConstants.SPACE_ITEM }) {
        this.smallActionButton('赛程', ColorConstants.PRIMARY, ColorConstants.BG_CARD, ColorConstants.PRIMARY,
          (): void => {
            this.getUIContext().getRouter().pushUrl({
              url: 'pages/AdminSchedulePage',
              params: { eventId: event.id, eventName: event.name }
            });
          })

        if (this.isAdminMode()) {
          this.smallActionButton('时间段', ColorConstants.BG_CARD, ColorConstants.TEXT_SUB, ColorConstants.LINE,
            (): void => {
              this.getUIContext().getRouter().pushUrl({
                url: 'pages/AdminEventTimeSlotPage',
                params: { eventId: event.id, eventName: event.name }
              });
            })

          this.smallActionButton('编辑', ColorConstants.BG_CARD, ColorConstants.TEXT_SUB, ColorConstants.LINE,
            (): void => {
              this.startEdit(event);
            })

          if (event.status === Event.STATUS_NOT_STARTED || event.status === Event.STATUS_CLOSED) {
            this.smallActionButton('发布', ColorConstants.PRIMARY, ColorConstants.BG_CARD, ColorConstants.PRIMARY,
              (): void => {
                this.handleStatusChange(event, Event.STATUS_REGISTERING, '赛事已发布');
              })
          }

          if (event.status === Event.STATUS_REGISTERING) {
            this.smallActionButton('关闭', ColorConstants.WARNING, ColorConstants.BG_CARD, ColorConstants.WARNING,
              (): void => {
                this.handleStatusChange(event, Event.STATUS_CLOSED, '赛事已关闭');
              })
          }
        }

        if (this.isAdminMode() || this.isTeacherMode()) {
          if (event.status === Event.STATUS_CLOSED) {
            this.smallActionButton('开始比赛', ColorConstants.SUCCESS, ColorConstants.BG_CARD, ColorConstants.SUCCESS,
              (): void => {
                this.handleStatusChange(event, Event.STATUS_ONGOING, '赛事已开始');
              })
          }
        }
      }
      .width('100%')
      .justifyContent(FlexAlign.End)
      .margin({ top: SpacingConstants.SPACE_CARD })
    }
    .width('100%')
    .padding(SpacingConstants.SPACE_CARD)
    .backgroundColor(ColorConstants.BG_CARD)
    .borderRadius(SpacingConstants.RADIUS_CARD)
    .shadow({
      radius: SpacingConstants.SHADOW_CARD_RADIUS,
      color: SpacingConstants.SHADOW_CARD_COLOR,
      offsetX: SpacingConstants.SHADOW_CARD_OFFSET_X,
      offsetY: SpacingConstants.SHADOW_CARD_OFFSET_Y
    })
  }

  @Builder
  eventListContent() {
    if (this.isLoading) {
      LoadingView({ text: '加载中…' })
        .layoutWeight(1)
    } else if (this.loadError) {
      EmptyState({
        message: '加载失败',
        description: '赛事数据读取异常，请重试',
        actionText: '重试',
        onAction: (): void => {
          this.loadEvents();
        }
      })
        .layoutWeight(1)
    } else if (this.eventList.length === 0) {
      EmptyState({
        message: '暂无赛事',
        description: '点击右上角“新建”发布第一场赛事',
        actionText: '新建赛事',
        onAction: (): void => {
          this.startCreate();
        }
      })
        .layoutWeight(1)
    } else {
      List({ space: SpacingConstants.SPACE_CARD }) {
        ForEach(this.eventList, (event: Event) => {
          ListItem() {
            this.adminEventCard(event)
          }
        }, (event: Event) => `${this.listVersion}_${event.id}`)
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

  @Builder
  fieldLabel(label: string) {
    Text(label)
      .fontSize(FontConstants.FONT_AUX)
      .fontColor(ColorConstants.TEXT_SUB)
      .width('100%')
  }

  @Builder
  inputField(label: string, placeholder: string, value: string, onChange: (value: string) => void) {
    Column({ space: SpacingConstants.SPACE_ITEM }) {
      this.fieldLabel(label)
      TextInput({ placeholder: placeholder, text: value })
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
        .onChange((text: string) => {
          onChange(text);
        })
    }
    .width('100%')
  }

  @Builder
  dateTimeField(label: string, field: string) {
    Column({ space: SpacingConstants.SPACE_ITEM }) {
      this.fieldLabel(label)
      Row() {
        Text(this.getFormTime(field) === '' ? '请选择时间' : this.getFormTime(field))
          .fontSize(FontConstants.FONT_BODY)
          .fontColor(this.getFormTime(field) === '' ? ColorConstants.TEXT_WEAK : ColorConstants.TEXT_MAIN)
          .layoutWeight(1)

        Text('›')
          .fontSize(FontConstants.FONT_CARD_TITLE)
          .fontColor(ColorConstants.TEXT_WEAK)
      }
      .width('100%')
      .height(SpacingConstants.HEIGHT_INPUT)
      .padding({
        left: SpacingConstants.SPACE_CARD_PADDING,
        right: SpacingConstants.SPACE_CARD_PADDING
      })
      .backgroundColor(ColorConstants.BG_CARD)
      .border({
        width: SpacingConstants.LINE_WIDTH,
        color: ColorConstants.LINE
      })
      .borderRadius(SpacingConstants.RADIUS_INPUT)
      .onClick(() => {
        this.openDateTimePicker(field);
      })
    }
    .width('100%')
  }

  @Builder
  dateTimeSheet() {
    Column({ space: SpacingConstants.SPACE_CARD }) {
      Text('选择时间')
        .fontSize(FontConstants.FONT_CARD_TITLE)
        .fontWeight(FontWeight.Medium)
        .fontColor(ColorConstants.TEXT_MAIN)
        .width('100%')

      Text(`${this.formatDateParts(this.pickerYear, this.pickerMonth, this.pickerDay)} ` +
        `${this.formatTimeValue(this.pickerHour, this.pickerMinute)}`)
        .fontSize(FontConstants.FONT_AUX)
        .fontColor(ColorConstants.TEXT_SUB)
        .width('100%')

      DatePicker({
        start: this.pickerStartDate,
        end: this.pickerEndDate,
        selected: this.pickerSelectedDate
      })
        .width('100%')
        .height(SpacingConstants.HEIGHT_DATE_PICKER)
        .onDateChange((date: Date) => {
          this.pickerYear = date.getFullYear();
          this.pickerMonth = date.getMonth() + 1;
          this.pickerDay = date.getDate();
        })

      TimePicker({
        selected: this.pickerSelectedTime
      })
        .useMilitaryTime(true)
        .width('100%')
        .height(SpacingConstants.HEIGHT_TIME_PICKER)
        .onChange((value: TimePickerResult) => {
          if (value.hour !== undefined) {
            this.pickerHour = value.hour;
          }
          if (value.minute !== undefined) {
            this.pickerMinute = value.minute;
          }
        })

      Row({ space: SpacingConstants.SPACE_CARD }) {
        Button('取消')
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
          .onClick(() => {
            this.showDateTimeSheet = false;
          })

        Button('确定')
          .layoutWeight(1)
          .height(SpacingConstants.HEIGHT_BUTTON)
          .fontSize(FontConstants.FONT_BODY)
          .fontWeight(FontWeight.Medium)
          .fontColor(ColorConstants.TEXT_ON_PRIMARY)
          .backgroundColor(ColorConstants.PRIMARY)
          .borderRadius(SpacingConstants.RADIUS_CAPSULE)
          .onClick(() => {
            this.confirmDateTimePick();
          })
      }
      .width('100%')
    }
    .width('100%')
    .padding({
      left: SpacingConstants.SPACE_PAGE,
      right: SpacingConstants.SPACE_PAGE,
      top: SpacingConstants.SPACE_GROUP,
      bottom: SpacingConstants.SPACE_GROUP
    })
  }

  @Builder
  statusSelector() {
    Column({ space: SpacingConstants.SPACE_ITEM }) {
      this.fieldLabel('赛事状态')
      Row({ space: SpacingConstants.SPACE_ITEM }) {
        ForEach(this.statusOptions, (option: StatusOption) => {
          Text(option.label)
            .fontSize(FontConstants.FONT_AUX)
            .fontColor(this.formStatus === option.value ? ColorConstants.TEXT_ON_PRIMARY : ColorConstants.TEXT_SUB)
            .height(SpacingConstants.HEIGHT_FILTER)
            .padding({
              left: SpacingConstants.SPACE_CARD,
              right: SpacingConstants.SPACE_CARD
            })
            .backgroundColor(this.formStatus === option.value ? ColorConstants.PRIMARY : ColorConstants.BG_CARD)
            .borderRadius(SpacingConstants.RADIUS_BUTTON)
            .onClick(() => {
              this.formStatus = option.value;
            })
        }, (option: StatusOption) => option.value)
      }
      .width('100%')
    }
    .width('100%')
  }

  @Builder
  genderSelector() {
    Column({ space: SpacingConstants.SPACE_ITEM }) {
      this.fieldLabel('性别组')
      Row({ space: SpacingConstants.SPACE_ITEM }) {
        ForEach(this.genderOptions, (option: GenderOption) => {
          Text(option.label)
            .fontSize(FontConstants.FONT_AUX)
            .fontColor(this.formGenderGroup === option.value ? ColorConstants.TEXT_ON_PRIMARY : ColorConstants.TEXT_SUB)
            .height(SpacingConstants.HEIGHT_FILTER)
            .padding({
              left: SpacingConstants.SPACE_CARD,
              right: SpacingConstants.SPACE_CARD
            })
            .backgroundColor(this.formGenderGroup === option.value ? ColorConstants.PRIMARY : ColorConstants.BG_CARD)
            .border({
              width: SpacingConstants.LINE_WIDTH,
              color: this.formGenderGroup === option.value ? ColorConstants.PRIMARY : ColorConstants.LINE
            })
            .borderRadius(SpacingConstants.RADIUS_BUTTON)
            .onClick(() => {
              this.formGenderGroup = option.value;
            })
        }, (option: GenderOption) => option.value)
      }
      .width('100%')
    }
    .width('100%')
  }

  @Builder
  scopeSelector() {
    Column({ space: SpacingConstants.SPACE_ITEM }) {
      this.fieldLabel('参赛范围')
      Row({ space: SpacingConstants.SPACE_ITEM }) {
        ForEach(this.scopeOptions, (option: ScopeOption) => {
          Text(option.label)
            .fontSize(FontConstants.FONT_AUX)
            .fontColor(this.formScope === option.value ? ColorConstants.TEXT_ON_PRIMARY : ColorConstants.TEXT_SUB)
            .height(SpacingConstants.HEIGHT_FILTER)
            .padding({
              left: SpacingConstants.SPACE_CARD,
              right: SpacingConstants.SPACE_CARD
            })
            .backgroundColor(this.formScope === option.value ? ColorConstants.PRIMARY : ColorConstants.BG_CARD)
            .border({
              width: SpacingConstants.LINE_WIDTH,
              color: this.formScope === option.value ? ColorConstants.PRIMARY : ColorConstants.LINE
            })
            .borderRadius(SpacingConstants.RADIUS_BUTTON)
            .onClick(() => {
              this.formScope = option.value;
              if (option.value === Event.SCOPE_ALL || option.value === Event.SCOPE_SCHOOL) {
                this.formScopeValue = '';
              }
            })
        }, (option: ScopeOption) => option.value)
      }
      .width('100%')
    }
    .width('100%')
  }

  @Builder
  basicFormSection() {
    Column({ space: SpacingConstants.SPACE_CARD }) {
      this.inputField('赛事名称 *', '请输入赛事名称', this.formName, (value: string): void => {
        this.formName = value;
      })
      this.inputField('赛事说明', '请输入赛事说明/公告', this.formDescription, (value: string): void => {
        this.formDescription = value;
      })
      this.inputField('比赛规则', '请输入比赛规则', this.formRule, (value: string): void => {
        this.formRule = value;
      })
      this.genderSelector()
      this.scopeSelector()
      if (this.formScope === Event.SCOPE_COLLEGE) {
        this.inputField('参赛学院（多个用逗号分隔）', '如：体育学院,信息工程学院', this.formScopeValue,
          (value: string): void => {
            this.formScopeValue = value;
          })
      }
      if (this.formScope === Event.SCOPE_CLASS) {
        this.inputField('参赛班级（多个用逗号分隔）', '如：体教2301班,体教2302班', this.formScopeValue,
          (value: string): void => {
            this.formScopeValue = value;
          })
      }
      this.dateTimeField('开始时间 *', FORM_FIELD_START)
      this.dateTimeField('结束时间 *', FORM_FIELD_END)
      this.dateTimeField('报名截止 *', FORM_FIELD_DEADLINE)
      this.statusSelector()
    }
    .width('100%')
    .padding(SpacingConstants.SPACE_CARD_PADDING)
    .backgroundColor(ColorConstants.BG_CARD)
    .borderRadius(SpacingConstants.RADIUS_CARD)
  }

  @Builder
  typeSelector(index: number, label: string, type: string) {
    Text(label)
      .fontSize(FontConstants.FONT_AUX)
      .fontColor(this.formItems[index].type === type ? ColorConstants.TEXT_ON_PRIMARY : ColorConstants.TEXT_SUB)
      .height(SpacingConstants.HEIGHT_FILTER)
      .padding({
        left: SpacingConstants.SPACE_CARD,
        right: SpacingConstants.SPACE_CARD
      })
      .backgroundColor(this.formItems[index].type === type ? ColorConstants.PRIMARY : ColorConstants.BG_CARD)
      .border({
        width: SpacingConstants.LINE_WIDTH,
        color: this.formItems[index].type === type ? ColorConstants.PRIMARY : ColorConstants.LINE
      })
      .borderRadius(SpacingConstants.RADIUS_BUTTON)
      .onClick(() => {
        this.setDraftType(index, type);
      })
  }

  @Builder
  itemEditor(draft: EventItemDraft, index: number) {
    Column({ space: SpacingConstants.SPACE_ITEM }) {
      Row() {
        Text(`项目 ${index + 1}`)
          .fontSize(FontConstants.FONT_BODY)
          .fontWeight(FontWeight.Medium)
          .fontColor(ColorConstants.TEXT_MAIN)
          .layoutWeight(1)

        Text('删除')
          .fontSize(FontConstants.FONT_AUX)
          .fontColor(ColorConstants.DANGER)
          .onClick(() => {
            this.removeItem(draft.key);
          })
      }
      .width('100%')

      TextInput({ placeholder: '项目名称，如：男子篮球（个人）', text: draft.name })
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
          draft.name = value;
        })

      Row({ space: SpacingConstants.SPACE_ITEM }) {
        this.typeSelector(index, '个人项目', EventItem.TYPE_INDIVIDUAL)
        this.typeSelector(index, '团体项目', EventItem.TYPE_TEAM)
      }
      .width('100%')

      if (draft.type === EventItem.TYPE_TEAM) {
        TextInput({ placeholder: '队伍上限，如：8', text: draft.maxParticipantsText })
          .type(InputType.Number)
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
            draft.maxParticipantsText = value;
          })

        TextInput({ placeholder: '每队人数，如：5', text: draft.teamSizeLimitText })
          .type(InputType.Number)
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
            draft.teamSizeLimitText = value;
          })
      } else {
        TextInput({ placeholder: '人数上限，如：32', text: draft.maxParticipantsText })
          .type(InputType.Number)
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
            draft.maxParticipantsText = value;
          })
      }
    }
    .width('100%')
    .padding(SpacingConstants.SPACE_CARD_PADDING)
    .backgroundColor(ColorConstants.BG_PAGE)
    .borderRadius(SpacingConstants.RADIUS_CARD)
  }

  @Builder
  itemFormSection() {
    Column({ space: SpacingConstants.SPACE_CARD }) {
      Row() {
        Text('比赛项目')
          .fontSize(FontConstants.FONT_CARD_TITLE)
          .fontWeight(FontWeight.Medium)
          .fontColor(ColorConstants.TEXT_MAIN)
          .layoutWeight(1)

        Text('添加项目')
          .fontSize(FontConstants.FONT_AUX)
          .fontColor(ColorConstants.PRIMARY)
          .onClick(() => {
            this.addItem();
          })
      }
      .width('100%')

      ForEach(this.formItems, (draft: EventItemDraft, index: number) => {
        this.itemEditor(draft, index)
      }, (draft: EventItemDraft) => `${this.formItemsVersion}_${draft.key}`)
    }
    .width('100%')
    .padding(SpacingConstants.SPACE_CARD_PADDING)
    .backgroundColor(ColorConstants.BG_CARD)
    .borderRadius(SpacingConstants.RADIUS_CARD)
  }

  @Builder
  formContent() {
    Scroll() {
      Column({ space: SpacingConstants.SPACE_CARD }) {
        this.basicFormSection()
        this.itemFormSection()

        if (this.formError !== '') {
          Text(this.formError)
            .fontSize(FontConstants.FONT_AUX)
            .fontColor(ColorConstants.DANGER)
            .width('100%')
            .padding({ left: SpacingConstants.SPACE_PAGE })
        }
      }
      .width('100%')
      .constraintSize({ maxWidth: this.isWide ? 840 : 10000 })
      .alignSelf(ItemAlign.Center)
      .padding({
        left: SpacingConstants.SPACE_PAGE,
        right: SpacingConstants.SPACE_PAGE,
        top: SpacingConstants.SPACE_CARD,
        bottom: SpacingConstants.SPACE_GROUP
      })
      .bindSheet($$this.showDateTimeSheet, this.dateTimeSheet(), {
        height: SheetSize.LARGE,
        dragBar: false,
        showClose: true,
        backgroundColor: ColorConstants.BG_CARD
      })
    }
    .layoutWeight(1)
    .align(Alignment.TopStart)
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Spring)
  }

  @Builder
  formBottomBar() {
    Row() {
      Button(this.isSaving ? '保存中…' : '保存')
        .width('100%')
        .constraintSize({ maxWidth: this.isWide ? 320 : 10000 })
        .height(SpacingConstants.HEIGHT_BUTTON)
        .fontSize(FontConstants.FONT_BODY)
        .fontWeight(FontWeight.Medium)
        .fontColor(ColorConstants.TEXT_ON_PRIMARY)
        .backgroundColor(this.isSaving ? ColorConstants.PRIMARY_DARK : ColorConstants.PRIMARY)
        .borderRadius(SpacingConstants.RADIUS_BUTTON)
        .enabled(!this.isSaving)
        .onClick(() => {
          this.handleSave();
        })
    }
    .width('100%')
    .constraintSize({ maxWidth: this.isWide ? 840 : 10000 })
    .alignSelf(ItemAlign.Center)
    .padding({
      left: SpacingConstants.SPACE_PAGE,
      right: SpacingConstants.SPACE_PAGE,
      top: SpacingConstants.SPACE_CARD,
      bottom: SpacingConstants.SPACE_CARD
    })
    .backgroundColor(ColorConstants.GLASS)
    .backgroundBlurStyle(BlurStyle.Thick)
    .border({
      width: {
        top: SpacingConstants.LINE_WIDTH
      },
      color: ColorConstants.LINE
    })
  }

  build() {
    Column() {
      this.header()

      if (this.viewMode === VIEW_MODE_FORM) {
        this.formContent()
        this.formBottomBar()
      } else {
        this.eventListContent()
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(ColorConstants.BG_PAGE)
  }
}
