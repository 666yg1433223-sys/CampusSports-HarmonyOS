import { AppSurface } from '../common/theme/AppSurface';
import { SurfaceModifier } from '../common/theme/SurfaceModifier';
import { AppPageHeader } from '../common/components/AppPageHeader';
import { common } from '@kit.AbilityKit';
import { EmptyState } from '../common/components/EmptyState';
import { LoadingView } from '../common/components/LoadingView';
import { ColorConstants } from '../common/theme/ColorConstants';
import { FontConstants } from '../common/theme/FontConstants';
import { SpacingConstants } from '../common/theme/SpacingConstants';
import { EventCoverTheme, EventCoverOption } from '../common/theme/EventCoverTheme';
import { EventCoverPickerTheme } from '../common/theme/EventCoverPickerTheme';
import { SoftPressModifier } from '../common/theme/SoftPressModifier';
import { Logger } from '../common/utils/Logger';
import { BreakpointSystem } from '../common/utils/BreakpointSystem';
import { EventDisplayUtil } from '../common/utils/EventDisplayUtil';
import { EventPresentation } from '../common/utils/EventPresentation';
import { SportFormatPolicy, SportFormatTemplate } from '../common/utils/SportFormatPolicy';
import { Event } from '../model/Event';
import { EventItem } from '../model/EventItem';
import { User } from '../model/User';
import { AuthService } from '../service/AuthService';
import { EventService } from '../service/EventService';
import { RegistrationService, RegistrationAuditItem } from '../service/RegistrationService';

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
  @Track formatCode: string = '';
  @Track formatLocked: boolean = false;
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
  private nativeLargeSheetOptions: SheetOptions = AppSurface.sheetOptions(SheetSize.LARGE);
  private pageTitleOptions: NavigationTitleOptions = AppSurface.titleOptions();
  private toolbarSurface: SurfaceModifier = new SurfaceModifier('toolbar');
  private controlSurface: SurfaceModifier = new SurfaceModifier('control');
  private softPress: SoftPressModifier = new SoftPressModifier();
  private readonly coverOptions: EventCoverOption[] = EventCoverTheme.options();
  private coverSheetOptions: SheetOptions = AppSurface.sheetOptions(SheetSize.LARGE, '选择赛事封面');
  private readonly formatOptions: SelectOption[] = this.buildFormatOptions();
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
  @State formCoverKey: string = '';
  @State showCoverSheet: boolean = false;
  @State formRule: string = '';
  @State formGenderGroup: string = '';
  @State formScope: string = Event.SCOPE_ALL;
  @State formScopeValue: string = '';
  @State formHostSchool: string = '';
  @State formIsInterSchool: boolean = false;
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
  private currentAdminSchool: string = '';
  private editingCreatedBy: number = 0;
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
      this.currentAdminSchool = user === null ? '' : user.school.trim();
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
    this.editingCreatedBy = this.currentAdminId;
    this.formName = '';
    this.formDescription = '';
    this.formCoverKey = '';
    this.showCoverSheet = false;
    this.formRule = '';
    this.formGenderGroup = '不限';
    this.formScope = Event.SCOPE_ALL;
    this.formScopeValue = '';
    this.formHostSchool = this.currentAdminSchool;
    this.formIsInterSchool = false;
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
      const registrations: RegistrationAuditItem[] =
        await RegistrationService.getRegistrationsByEvent(context, event.id);
      this.editingEventId = event.id;
      this.editingCreatedBy = event.createdBy;
      this.formName = event.name;
      this.formDescription = event.description;
      this.formCoverKey = event.coverKey;
      this.showCoverSheet = false;
      this.formRule = event.rule;
      this.formGenderGroup = event.genderGroup;
      this.formScope = event.scope;
      this.formScopeValue = event.scopeValue;
      this.formHostSchool = event.hostSchool;
      this.formIsInterSchool = event.isInterSchool;
      this.formStartTime = event.startTime;
      this.formEndTime = event.endTime;
      this.formDeadline = event.registerDeadline;
      this.formStatus = event.status;
      this.formError = '';
      this.formItems = this.buildDraftsFromItems(items, registrations);
      this.viewMode = VIEW_MODE_FORM;
    } catch (err) {
      Logger.error(ADMIN_EVENT_TAG, `Load event items failed: ${JSON.stringify(err)}`);
      this.getUIContext().getPromptAction().showToast({ message: '加载赛事项目失败，请重试' });
    } finally {
      this.isLoading = false;
    }
  }

  private buildDraftsFromItems(items: Array<EventItem>, registrations: RegistrationAuditItem[]): Array<EventItemDraft> {
    const drafts: Array<EventItemDraft> = [];
    for (const item of items) {
      const draft: EventItemDraft = new EventItemDraft();
      draft.key = `draft_${this.nextDraftKey}`;
      this.nextDraftKey++;
      draft.itemId = item.id;
      draft.name = item.name;
      draft.type = item.type;
      draft.formatCode = item.formatCode;
      draft.formatLocked = registrations.some((entry: RegistrationAuditItem): boolean => entry.eventItemId === item.id);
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
      if (this.formItems[index].formatLocked) {
        this.getUIContext().getPromptAction().showToast({ message: '已有报名记录的项目不能删除' });
        return;
      }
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
      if (this.formItems[index].formatLocked) {
        return;
      }
      if (this.formItems[index].type !== type) {
        this.formItems[index].formatCode = '';
      }
      this.formItems[index].type = type;
      if (type === EventItem.TYPE_INDIVIDUAL) {
        this.formItems[index].teamSizeLimitText = '1';
      }
      this.formItemsVersion++;
    }
  }

  private buildFormatOptions(): SelectOption[] {
    const options: SelectOption[] = [{ value: '自定义比赛形式' }];
    SportFormatPolicy.templates().forEach((template: SportFormatTemplate): void => {
      options.push({ value: template.name });
    });
    return options;
  }

  private selectedFormatIndex(code: string): number {
    return SportFormatPolicy.templates().findIndex((entry: SportFormatTemplate): boolean => entry.code === code) + 1;
  }

  private selectedFormatName(code: string): string {
    const template: SportFormatTemplate | null = SportFormatPolicy.get(code);
    return template === null ? '自定义比赛形式' : template.name;
  }

  private setDraftFormat(index: number, optionIndex: number): void {
    if (index < 0 || index >= this.formItems.length || this.formItems[index].formatLocked) {
      return;
    }
    const draft: EventItemDraft = this.formItems[index];
    if (optionIndex === 0) {
      draft.formatCode = '';
      this.formItemsVersion++;
      return;
    }
    const templates: SportFormatTemplate[] = SportFormatPolicy.templates();
    if (optionIndex < 1 || optionIndex > templates.length) {
      return;
    }
    const template: SportFormatTemplate = templates[optionIndex - 1];
    if (draft.formatCode === template.code) {
      return;
    }
    const previous: SportFormatTemplate | null = SportFormatPolicy.get(draft.formatCode);
    if (draft.name.trim() === '' || (previous !== null && draft.name === previous.name)) {
      draft.name = template.name;
    }
    draft.formatCode = template.code;
    draft.type = template.type;
    draft.maxParticipantsText = template.defaultCapacity.toString();
    draft.teamSizeLimitText = template.defaultRosterSize.toString();
    this.formItemsVersion++;
  }

  private isSoloDraft(draft: EventItemDraft): boolean {
    const template: SportFormatTemplate | null = SportFormatPolicy.get(draft.formatCode);
    return template !== null && template.type === EventItem.TYPE_TEAM && template.sideSize === 1;
  }

  private formatHint(draft: EventItemDraft): string {
    const template: SportFormatTemplate | null = SportFormatPolicy.get(draft.formatCode);
    if (template === null) {
      return '自定义项目沿用所选报名方式和人数设置。';
    }
    if (this.isSoloDraft(draft)) {
      return '每人独立报名，按选手编排对阵。';
    }
    if (template.type === EventItem.TYPE_INDIVIDUAL) {
      return '支持个人报名与参赛名单；分组、赛道和计时成绩暂未接入。';
    }
    return `每方上场 ${template.sideSize} 人，报名名单上限可另行调整，包含替补。`;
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
    if (this.formHostSchool.trim() === '') {
      return '主办学校未设置，请先补全管理员所属学校';
    }
    if (this.formIsInterSchool && this.formScope !== Event.SCOPE_ALL) {
      return '校际赛事的参赛范围需设为不限';
    }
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
      const configurationError: string = SportFormatPolicy.validateFormValues(draft.formatCode, draft.type,
        draft.maxParticipantsText, draft.teamSizeLimitText);
      if (configurationError !== '') {
        return `${itemName}：${configurationError}`;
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
      item.formatCode = draft.formatCode;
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
      event.coverKey = this.formCoverKey;
      event.rule = this.formRule.trim();
      event.genderGroup = this.formGenderGroup;
      event.scope = this.formScope;
      event.scopeValue = this.formScopeValue.trim();
      event.hostSchool = this.formHostSchool.trim();
      event.isInterSchool = this.formIsInterSchool;
      event.startTime = this.formStartTime.trim();
      event.endTime = this.formEndTime.trim();
      event.registerDeadline = this.formDeadline.trim();
      event.status = this.formStatus;
      event.createdBy = this.editingCreatedBy;

      const items: Array<EventItem> = this.buildItemsFromDrafts();
      if (this.editingEventId === 0) {
        await EventService.createEventWithItems(context, event, items);
      } else {
        const updated: boolean = await EventService.updateEvent(context, event, true);
        if (!updated) {
          throw new Error('赛事不存在，无法保存');
        }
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
    AppPageHeader({
      title: this.getTitleText(),
      cancel: this.viewMode !== VIEW_MODE_LIST,
      actionLabel: this.viewMode === VIEW_MODE_LIST && this.isAdminMode() ? '新建' : '',
      onBack: (): void => { this.goBackOrCancel(); },
      onAction: (): void => { this.startCreate(); }
    })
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
        this.smallActionButton('赛程', ColorConstants.PRIMARY, ColorConstants.TEXT_ON_PRIMARY, ColorConstants.PRIMARY,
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
            this.smallActionButton('发布', ColorConstants.PRIMARY, ColorConstants.TEXT_ON_PRIMARY, ColorConstants.PRIMARY,
              (): void => {
                this.handleStatusChange(event, Event.STATUS_REGISTERING, '赛事已发布');
              })
          }

          if (event.status === Event.STATUS_REGISTERING) {
            this.smallActionButton('关闭', ColorConstants.WARNING, ColorConstants.TEXT_ON_PRIMARY, ColorConstants.WARNING,
              (): void => {
                this.handleStatusChange(event, Event.STATUS_CLOSED, '赛事已关闭');
              })
          }
        }

        if (this.isAdminMode() || this.isTeacherMode()) {
          if (event.status === Event.STATUS_CLOSED) {
            this.smallActionButton('开始比赛', ColorConstants.SUCCESS, ColorConstants.TEXT_ON_PRIMARY, ColorConstants.SUCCESS,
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
    Scroll() {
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
      .constraintSize({ maxWidth: 560 })
    }
    .width('100%')
    .height('100%')
    .align(Alignment.Top)
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Spring)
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
  schoolSection() {
    Column({ space: SpacingConstants.SPACE_CARD }) {
      this.fieldLabel('主办学校')
      Text(this.formHostSchool === '' ? '所属学校未设置' : this.formHostSchool)
        .fontSize(FontConstants.FONT_BODY)
        .fontColor(ColorConstants.TEXT_MAIN)
        .width('100%')
      Row({ space: SpacingConstants.SPACE_CARD }) {
        Column({ space: SpacingConstants.SPACE_ITEM }) {
          Text('校际赛事')
            .fontSize(FontConstants.FONT_BODY)
            .fontColor(ColorConstants.TEXT_MAIN)
          Text('开启后面向各校学生开放报名')
            .fontSize(FontConstants.FONT_AUX)
            .fontColor(ColorConstants.TEXT_SUB)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
        Toggle({ type: ToggleType.Switch, isOn: this.formIsInterSchool })
          .selectedColor(ColorConstants.PRIMARY)
          .accessibilityText('校际赛事')
          .onChange((isOn: boolean): void => {
            this.formIsInterSchool = isOn;
            if (isOn) {
              this.formScope = Event.SCOPE_ALL;
              this.formScopeValue = '';
            }
          })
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
            .enabled(!this.formIsInterSchool || option.value === Event.SCOPE_ALL)
            .opacity(this.formIsInterSchool && option.value !== Event.SCOPE_ALL ? 0.4 : 1)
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

  private coverSport(): string {
    const event: Event = new Event();
    event.name = this.formName;
    return EventPresentation.sportKind(event, this.buildItemsFromDrafts());
  }

  private coverLabel(): string {
    const selected: EventCoverOption | undefined = this.coverOptions.find(
      (option: EventCoverOption): boolean => option.key === this.formCoverKey);
    return selected === undefined ? '按比赛项目自动匹配' : selected.label;
  }

  private chooseCover(key: string): void {
    this.formCoverKey = key;
    this.showCoverSheet = false;
  }

  @Builder
  coverPreview() {
    Column({ space: SpacingConstants.SPACE_ITEM }) {
      this.fieldLabel('赛事封面')
      Button({ type: ButtonType.Normal }) {
        Row({ space: SpacingConstants.SPACE_CARD }) {
          Image(EventCoverTheme.source(this.formCoverKey, this.coverSport(), this.editingEventId))
            .width(EventCoverPickerTheme.PREVIEW_WIDTH)
            .height(EventCoverPickerTheme.PREVIEW_HEIGHT)
            .objectFit(ImageFit.Cover)
            .borderRadius(SpacingConstants.RADIUS_INPUT)
            .draggable(false)
            .accessibilityLevel('no')
          Column({ space: SpacingConstants.SPACE_ITEM }) {
            Text(this.coverLabel())
              .fontSize(FontConstants.FONT_BODY)
              .fontWeight(FontWeight.Medium)
              .fontColor(ColorConstants.TEXT_MAIN)
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            Text('选择封面')
              .fontSize(FontConstants.FONT_AUX)
              .fontColor(ColorConstants.PRIMARY)
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)
          SymbolGlyph($r('sys.symbol.chevron_right'))
            .fontSize(EventCoverPickerTheme.CHECK_SIZE)
            .fontColor([ColorConstants.TEXT_WEAK])
            .accessibilityLevel('no')
        }
        .width('100%')
      }
      .id('adminEventCoverPicker')
      .width('100%')
      .padding(EventCoverPickerTheme.OPTION_PADDING)
      .backgroundColor(ColorConstants.BG_PAGE)
      .borderRadius(SpacingConstants.RADIUS_INPUT)
      .attributeModifier(this.softPress)
      .accessibilityText(`赛事封面，${this.coverLabel()}，点击选择`)
      .onClick((): void => {
        this.showCoverSheet = true;
      })
      .bindSheet($$this.showCoverSheet, this.coverPickerSheet(), this.coverSheetOptions)
      Text(EventCoverTheme.isPhoto(this.formCoverKey, this.coverSport(), this.editingEventId) ?
        '示意封面，非本场赛事现场照片' : '按项目匹配插画，也可选择示意照片')
        .fontSize(FontConstants.FONT_AUX)
        .fontColor(ColorConstants.TEXT_SUB)
        .width('100%')
    }
    .width('100%')
  }

  @Builder
  coverOption(option: EventCoverOption) {
    Button({ type: ButtonType.Normal }) {
      Column() {
        Image(option.image)
          .width('100%')
          .aspectRatio(EventCoverPickerTheme.OPTION_ASPECT)
          .objectFit(ImageFit.Cover)
          .draggable(false)
          .accessibilityLevel('no')
        Row({ space: SpacingConstants.SPACE_ITEM }) {
          Text(option.label)
            .fontSize(FontConstants.FONT_AUX)
            .fontColor(ColorConstants.TEXT_MAIN)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          if (this.formCoverKey === option.key) {
            SymbolGlyph($r('sys.symbol.checkmark'))
              .fontSize(EventCoverPickerTheme.CHECK_SIZE)
              .fontColor([ColorConstants.PRIMARY])
              .accessibilityLevel('no')
          }
        }
        .width('100%')
        .height(EventCoverPickerTheme.OPTION_LABEL_HEIGHT)
        .padding({ left: EventCoverPickerTheme.OPTION_PADDING, right: EventCoverPickerTheme.OPTION_PADDING })
      }
      .width('100%')
    }
    .id(`adminEventCover_${option.key}`)
    .width('100%')
    .padding(0)
    .backgroundColor(ColorConstants.BG_CARD)
    .borderRadius(SpacingConstants.RADIUS_INPUT)
    .border({ width: EventCoverPickerTheme.SELECTION_BORDER,
      color: this.formCoverKey === option.key ? ColorConstants.PRIMARY : Color.Transparent })
    .clip(true)
    .attributeModifier(this.softPress)
    .accessibilityText(`${option.label}，${EventPresentation.sportLabel(option.sport)}示意封面`)
    .accessibilitySelected(this.formCoverKey === option.key)
    .onClick((): void => {
      this.chooseCover(option.key);
    })
  }

  @Builder
  coverPickerSheet() {
    Scroll() {
      Column({ space: SpacingConstants.SPACE_CARD }) {
        Button({ type: ButtonType.Normal }) {
          Row({ space: SpacingConstants.SPACE_CARD }) {
            Column({ space: SpacingConstants.SPACE_ITEM }) {
              Text('按比赛项目自动匹配')
                .fontSize(FontConstants.FONT_BODY)
                .fontColor(ColorConstants.TEXT_MAIN)
              Text('随比赛项目使用对应的示意封面')
                .fontSize(FontConstants.FONT_AUX)
                .fontColor(ColorConstants.TEXT_SUB)
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)
            if (this.formCoverKey === '') {
              SymbolGlyph($r('sys.symbol.checkmark'))
                .fontSize(EventCoverPickerTheme.CHECK_SIZE)
                .fontColor([ColorConstants.PRIMARY])
            }
          }
          .width('100%')
        }
        .id('adminEventCoverAutomatic')
        .width('100%')
        .padding(SpacingConstants.SPACE_CARD_PADDING)
        .backgroundColor(ColorConstants.BG_CARD)
        .borderRadius(SpacingConstants.RADIUS_INPUT)
        .attributeModifier(this.softPress)
        .accessibilityText('按比赛项目自动匹配封面')
        .accessibilitySelected(this.formCoverKey === '')
        .onClick((): void => {
          this.chooseCover('');
        })

        GridRow({ columns: this.isWide ? 3 : 2, gutter: SpacingConstants.SPACE_CARD }) {
          ForEach(this.coverOptions, (option: EventCoverOption) => {
            GridCol() {
              this.coverOption(option)
            }
          }, (option: EventCoverOption): string => option.key)
        }
        .width('100%')
        Text('以下照片均为示意封面，选好后点击表单中的“保存”生效。')
          .fontSize(FontConstants.FONT_AUX)
          .fontColor(ColorConstants.TEXT_SUB)
          .width('100%')
      }
      .width('100%')
      .constraintSize({ maxWidth: EventCoverPickerTheme.SHEET_MAX_WIDTH })
      .padding({ left: EventCoverPickerTheme.SHEET_SIDE_PADDING,
        right: EventCoverPickerTheme.SHEET_SIDE_PADDING,
        top: SpacingConstants.SPACE_CARD, bottom: EventCoverPickerTheme.SHEET_BOTTOM_PADDING })
    }
    .width('100%')
    .height('100%')
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Spring)
  }

  @Builder
  basicFormSection() {
    Column({ space: SpacingConstants.SPACE_CARD }) {
      this.inputField('赛事名称 *', '请输入赛事名称', this.formName, (value: string): void => {
        this.formName = value;
      })
      this.coverPreview()
      this.inputField('赛事说明', '请输入赛事说明/公告', this.formDescription, (value: string): void => {
        this.formDescription = value;
      })
      this.inputField('比赛规则', '请输入比赛规则', this.formRule, (value: string): void => {
        this.formRule = value;
      })
      this.genderSelector()
      this.schoolSection()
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
      .enabled(!this.formItems[index].formatLocked)
      .opacity(this.formItems[index].formatLocked ? 0.5 : 1)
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
          .enabled(!draft.formatLocked)
          .opacity(draft.formatLocked ? 0.4 : 1)
          .onClick(() => {
            this.removeItem(draft.key);
          })
      }
      .width('100%')

      this.fieldLabel('比赛形式')
      Select(this.formatOptions)
        .selected(this.selectedFormatIndex(draft.formatCode))
        .value(this.selectedFormatName(draft.formatCode))
        .font({ size: FontConstants.FONT_BODY })
        .fontColor(ColorConstants.TEXT_MAIN)
        .selectedOptionFontColor(ColorConstants.PRIMARY)
        .width('100%')
        .height(SpacingConstants.HEIGHT_INPUT)
        .attributeModifier(this.controlSurface)
        .borderRadius(SpacingConstants.RADIUS_INPUT)
        .enabled(!draft.formatLocked)
        .accessibilityText(`项目 ${index + 1} 比赛形式`)
        .onSelect((optionIndex: number): void => {
          this.setDraftFormat(index, optionIndex);
        })

      Text(this.formatHint(draft))
        .fontSize(FontConstants.FONT_AUX)
        .fontColor(ColorConstants.TEXT_SUB)
        .width('100%')

      if (draft.formatLocked) {
        Text('已有报名记录，比赛形式与报名方式已锁定。')
          .fontSize(FontConstants.FONT_AUX)
          .fontColor(ColorConstants.TEXT_SUB)
          .width('100%')
      }

      TextInput({ placeholder: '项目名称，如：男子篮球公开组', text: draft.name })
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

      if (draft.formatCode === '') {
        Row({ space: SpacingConstants.SPACE_ITEM }) {
          this.typeSelector(index, '个人报名', EventItem.TYPE_INDIVIDUAL)
          this.typeSelector(index, '组队报名', EventItem.TYPE_TEAM)
        }
        .width('100%')
      }

      if (draft.type === EventItem.TYPE_TEAM && !this.isSoloDraft(draft)) {
        this.fieldLabel('队伍上限')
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

        this.fieldLabel('每队报名名单人数上限（含替补）')
        TextInput({ placeholder: '例如：12', text: draft.teamSizeLimitText })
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
        this.fieldLabel('参赛人数上限')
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
      .bindSheet($$this.showDateTimeSheet, this.dateTimeSheet(), this.nativeLargeSheetOptions)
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
        .id('adminEventSave')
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
    .attributeModifier(this.toolbarSurface)
    .border({
      width: {
        top: SpacingConstants.LINE_WIDTH
      },
      color: ColorConstants.LINE
    })
  }

  build() {
    Navigation() {
      Column() {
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
