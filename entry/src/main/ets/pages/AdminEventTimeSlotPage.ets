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
import { EventTimeSlot } from '../model/EventTimeSlot';
import { Venue } from '../model/Venue';
import { EventTimeSlotItem, TimeSlotSaveResult, VenueService } from '../service/VenueService';

const SLOT_PAGE_TAG: string = 'AdminEventTimeSlotPage';
const PICK_KIND_DATE: string = 'date';
const PICK_KIND_START: string = 'start';
const PICK_KIND_END: string = 'end';
const DATE_PATTERN: RegExp = /^(\d{4})-(\d{2})-(\d{2})$/;
const TIME_PATTERN: RegExp = /^(\d{2}):(\d{2})$/;

/** 路由参数：从赛事管理页进入时携带的赛事信息。 */
class TimeSlotRouteParams {
  public eventId: number = 0;
  public eventName: string = '';
}

/**
 * 管理员赛事时间段配置页：查看/删除已配置时段，新增可用时间段。
 * 时间选择器复用赛事管理页的闹钟式滚轮风格，数据读写只走 VenueService。
 */
@Entry
@Component
struct AdminEventTimeSlotPage {
  private nativeMediumSheetOptions: SheetOptions = AppSurface.sheetOptions(SheetSize.MEDIUM);
  private pageTitleOptions: NavigationTitleOptions = AppSurface.titleOptions();
  private toolbarSurface: SurfaceModifier = new SurfaceModifier('toolbar');
  @State eventId: number = 0;
  @State eventName: string = '';
  @State timeSlots: Array<EventTimeSlotItem> = [];
  @State venueList: Array<Venue> = [];
  @State isLoading: boolean = true;
  @State loadError: boolean = false;
  @State isSaving: boolean = false;
  @State listVersion: number = 0;

  @State selectedVenueId: number = 0;
  @State formDate: string = '';
  @State formStartTime: string = '';
  @State formEndTime: string = '';
  @State formError: string = '';

  @State showPickerSheet: boolean = false;
  @State pickingKind: string = PICK_KIND_DATE;
  @State pickerDate: Date = new Date();
  @State pickerTime: Date = new Date();

  aboutToAppear(): void {
    const params = this.getUIContext().getRouter().getParams() as TimeSlotRouteParams;
    this.eventId = params.eventId;
    this.eventName = params.eventName;
    this.loadPage();
  }

  private async loadPage(): Promise<void> {
    this.isLoading = true;
    this.loadError = false;
    try {
      const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      this.venueList = await VenueService.getVenues(context);
      this.timeSlots = await VenueService.getEventTimeSlots(context, this.eventId);
      this.listVersion++;
    } catch (err) {
      Logger.error(SLOT_PAGE_TAG, `Load time slots failed: ${JSON.stringify(err)}`);
      this.loadError = true;
      this.getUIContext().getPromptAction().showToast({ message: '加载时间段失败，请重试' });
    } finally {
      this.isLoading = false;
    }
  }

  private async reloadTimeSlots(): Promise<void> {
    try {
      const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      this.timeSlots = await VenueService.getEventTimeSlots(context, this.eventId);
      this.listVersion++;
    } catch (err) {
      Logger.error(SLOT_PAGE_TAG, `Reload time slots failed: ${JSON.stringify(err)}`);
      this.getUIContext().getPromptAction().showToast({ message: '刷新失败，请重试' });
    }
  }

  private validateForm(): string {
    if (this.selectedVenueId <= 0) {
      return '请选择场地';
    }
    if (DATE_PATTERN.exec(this.formDate) === null) {
      return '请选择日期';
    }
    if (TIME_PATTERN.exec(this.formStartTime) === null) {
      return '请选择开始时间';
    }
    if (TIME_PATTERN.exec(this.formEndTime) === null) {
      return '请选择结束时间';
    }
    if (this.parseTimeMinutes(this.formStartTime) >= this.parseTimeMinutes(this.formEndTime)) {
      return '开始时间必须早于结束时间';
    }
    return '';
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
      const slot: EventTimeSlot = new EventTimeSlot();
      slot.eventId = this.eventId;
      slot.venueId = this.selectedVenueId;
      slot.slotDate = this.formDate.trim();
      slot.startTime = this.formStartTime.trim();
      slot.endTime = this.formEndTime.trim();
      const result: TimeSlotSaveResult = await VenueService.saveEventTimeSlot(context, slot);
      if (result.success) {
        this.resetForm();
        await this.reloadTimeSlots();
        this.getUIContext().getPromptAction().showToast({ message: '时间段添加成功' });
      } else {
        this.formError = result.message;
      }
    } catch (err) {
      Logger.error(SLOT_PAGE_TAG, `Save time slot failed: ${JSON.stringify(err)}`);
      this.formError = '添加失败，请稍后重试';
    } finally {
      this.isSaving = false;
    }
  }

  private resetForm(): void {
    this.selectedVenueId = 0;
    this.formDate = '';
    this.formStartTime = '';
    this.formEndTime = '';
    this.formError = '';
  }

  private confirmDeleteSlot(item: EventTimeSlotItem): void {
    this.getUIContext().showAlertDialog({
      title: '删除确认',
      message: `确定删除该时间段（${item.slotDate} ${item.startTime} ~ ${item.endTime}）吗？`,
      autoCancel: true,
      primaryButton: {
        value: '取消',
        action: () => {
        }
      },
      secondaryButton: {
        value: '删除',
        fontColor: ColorConstants.DANGER,
        action: () => {
          this.handleDeleteSlot(item.id);
        }
      }
    });
  }

  private async handleDeleteSlot(slotId: number): Promise<void> {
    try {
      const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const deleted: boolean = await VenueService.deleteEventTimeSlot(context, slotId);
      if (deleted) {
        await this.reloadTimeSlots();
        this.getUIContext().getPromptAction().showToast({ message: '时间段已删除' });
      } else {
        this.getUIContext().getPromptAction().showToast({ message: '时间段不存在或已被删除' });
      }
    } catch (err) {
      Logger.error(SLOT_PAGE_TAG, `Delete time slot failed: ${JSON.stringify(err)}`);
      this.getUIContext().getPromptAction().showToast({ message: '删除失败，请稍后重试' });
    }
  }

  private goBack(): void {
    this.getUIContext().getRouter().back();
  }

  private getFormValue(kind: string): string {
    if (kind === PICK_KIND_DATE) {
      return this.formDate;
    }
    if (kind === PICK_KIND_START) {
      return this.formStartTime;
    }
    return this.formEndTime;
  }

  private getPlaceholderText(kind: string): string {
    if (kind === PICK_KIND_DATE) {
      return '请选择日期';
    }
    if (kind === PICK_KIND_START) {
      return '请选择开始时间';
    }
    return '请选择结束时间';
  }

  private openPicker(kind: string): void {
    this.pickingKind = kind;
    if (kind === PICK_KIND_DATE) {
      const current: Date | null = this.parseDateText(this.formDate);
      this.pickerDate = current === null ? new Date() : current;
    } else {
      const currentText: string = kind === PICK_KIND_START ? this.formStartTime : this.formEndTime;
      const current: Date | null = this.parseTimeText(currentText);
      const base: Date = current === null ? new Date() : current;
      this.pickerTime = new Date(
        this.pickerDate.getFullYear(), this.pickerDate.getMonth(), this.pickerDate.getDate(),
        base.getHours(), base.getMinutes());
    }
    this.showPickerSheet = true;
  }

  private confirmPicker(): void {
    if (this.pickingKind === PICK_KIND_DATE) {
      this.formDate = this.formatDateValue(this.pickerDate);
    } else if (this.pickingKind === PICK_KIND_START) {
      this.formStartTime = this.formatTimeValue(this.pickerTime.getHours(), this.pickerTime.getMinutes());
    } else {
      this.formEndTime = this.formatTimeValue(this.pickerTime.getHours(), this.pickerTime.getMinutes());
    }
    this.showPickerSheet = false;
  }

  private parseDateText(text: string): Date | null {
    const match: RegExpExecArray | null = DATE_PATTERN.exec(text);
    if (match === null) {
      return null;
    }
    return new Date(Number(match[1]), Number(match[2]) - 1, Number(match[3]));
  }

  private parseTimeText(text: string): Date | null {
    const match: RegExpExecArray | null = TIME_PATTERN.exec(text);
    if (match === null) {
      return null;
    }
    return new Date(2000, 0, 1, Number(match[1]), Number(match[2]));
  }

  private parseTimeMinutes(text: string): number {
    const match: RegExpExecArray | null = TIME_PATTERN.exec(text);
    if (match === null) {
      return -1;
    }
    return Number(match[1]) * 60 + Number(match[2]);
  }

  private formatDateValue(date: Date): string {
    const pad = (value: number): string => (value < 10 ? '0' + value : '' + value);
    return `${date.getFullYear()}-${pad(date.getMonth() + 1)}-${pad(date.getDate())}`;
  }

  private formatTimeValue(hour: number, minute: number): string {
    const pad = (value: number): string => (value < 10 ? '0' + value : '' + value);
    return `${pad(hour)}:${pad(minute)}`;
  }

  @Builder
  header() {
    AppPageHeader({
      title: '赛事时间段',
      subtitle: this.eventName,
      onBack: (): void => { this.goBack(); }
    })
  }

  @Builder
  fieldLabel(label: string) {
    Text(label)
      .fontSize(FontConstants.FONT_AUX)
      .fontColor(ColorConstants.TEXT_SUB)
      .width('100%')
  }

  @Builder
  pickerField(label: string, kind: string) {
    Column({ space: SpacingConstants.SPACE_ITEM }) {
      this.fieldLabel(label)
      Row() {
        Text(this.getFormValue(kind) === '' ? this.getPlaceholderText(kind) : this.getFormValue(kind))
          .fontSize(FontConstants.FONT_BODY)
          .fontColor(this.getFormValue(kind) === '' ? ColorConstants.TEXT_WEAK : ColorConstants.TEXT_MAIN)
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
        this.openPicker(kind);
      })
    }
    .width('100%')
  }

  @Builder
  venueSelector() {
    Column({ space: SpacingConstants.SPACE_ITEM }) {
      this.fieldLabel('场地 *')
      if (this.venueList.length === 0) {
        Row() {
          Text('暂无场地，请先到“场地管理”添加')
            .fontSize(FontConstants.FONT_AUX)
            .fontColor(ColorConstants.TEXT_WEAK)
            .layoutWeight(1)

          Text('前往')
            .fontSize(FontConstants.FONT_AUX)
            .fontColor(ColorConstants.PRIMARY)
            .onClick(() => {
              this.getUIContext().getRouter().pushUrl({ url: 'pages/AdminVenuePage' });
            })
        }
        .width('100%')
      } else {
        Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Start }) {
          ForEach(this.venueList, (venue: Venue) => {
            Text(venue.name)
              .fontSize(FontConstants.FONT_AUX)
              .fontColor(this.selectedVenueId === venue.id ? ColorConstants.TEXT_ON_PRIMARY : ColorConstants.TEXT_SUB)
              .height(SpacingConstants.HEIGHT_FILTER)
              .padding({
                left: SpacingConstants.SPACE_CARD,
                right: SpacingConstants.SPACE_CARD
              })
              .backgroundColor(this.selectedVenueId === venue.id ? ColorConstants.PRIMARY : ColorConstants.BG_CARD)
              .borderRadius(SpacingConstants.RADIUS_BUTTON)
              .onClick(() => {
                this.selectedVenueId = venue.id;
              })
          }, (venue: Venue) => `${venue.id}`)
        }
        .width('100%')
      }
    }
    .width('100%')
  }

  @Builder
  slotCard(item: EventTimeSlotItem) {
    Column() {
      Row() {
        Text(item.venueName)
          .fontSize(FontConstants.FONT_CARD_TITLE)
          .fontWeight(FontWeight.Medium)
          .fontColor(ColorConstants.TEXT_MAIN)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)

        Text('删除')
          .fontSize(FontConstants.FONT_AUX)
          .fontColor(ColorConstants.DANGER)
          .onClick(() => {
            this.confirmDeleteSlot(item);
          })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Text(`${item.slotDate} ${item.startTime} ~ ${item.endTime}`)
        .fontSize(FontConstants.FONT_BODY)
        .fontColor(ColorConstants.TEXT_SUB)
        .width('100%')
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
  }

  @Builder
  addFormSection() {
    Column({ space: SpacingConstants.SPACE_CARD }) {
      Text('新增时间段')
        .fontSize(FontConstants.FONT_CARD_TITLE)
        .fontWeight(FontWeight.Medium)
        .fontColor(ColorConstants.TEXT_MAIN)
        .width('100%')

      this.venueSelector()
      this.pickerField('日期 *', PICK_KIND_DATE)
      this.pickerField('开始时间 *', PICK_KIND_START)
      this.pickerField('结束时间 *', PICK_KIND_END)

      if (this.formError !== '') {
        Text(this.formError)
          .fontSize(FontConstants.FONT_AUX)
          .fontColor(ColorConstants.DANGER)
          .width('100%')
      }
    }
    .width('100%')
    .padding(SpacingConstants.SPACE_CARD_PADDING)
    .backgroundColor(ColorConstants.BG_CARD)
    .borderRadius(SpacingConstants.RADIUS_CARD)
  }

  @Builder
  contentBody() {
    Column({ space: SpacingConstants.SPACE_CARD }) {
      Text(`已配置时间段（${this.timeSlots.length}）`)
        .fontSize(FontConstants.FONT_BODY)
        .fontWeight(FontWeight.Medium)
        .fontColor(ColorConstants.TEXT_MAIN)
        .width('100%')

      if (this.timeSlots.length === 0) {
        EmptyState({
          message: '暂未配置时间段',
          description: '在下方选择场地、日期与起止时间，为赛事添加可用时段'
        })
      } else {
        ForEach(this.timeSlots, (item: EventTimeSlotItem) => {
          this.slotCard(item)
        }, (item: EventTimeSlotItem) => `${this.listVersion}_${item.id}`)
      }

      this.addFormSection()
    }
    .width('100%')
    .constraintSize({ maxWidth: SpacingConstants.LAYOUT_MAX_WIDTH })
    .padding({
      left: SpacingConstants.SPACE_PAGE,
      right: SpacingConstants.SPACE_PAGE,
      top: SpacingConstants.SPACE_CARD,
      bottom: SpacingConstants.SPACE_GROUP
    })
  }

  @Builder
  pickerSheet() {
    Scroll() {
      Column({ space: SpacingConstants.SPACE_CARD }) {
        Text(this.pickingKind === PICK_KIND_DATE ? '选择日期' : '选择时间')
          .fontSize(FontConstants.FONT_CARD_TITLE)
          .fontWeight(FontWeight.Medium)
          .fontColor(ColorConstants.TEXT_MAIN)
          .width('100%')

        if (this.pickingKind === PICK_KIND_DATE) {
          Text(this.formatDateValue(this.pickerDate))
            .fontSize(FontConstants.FONT_AUX)
            .fontColor(ColorConstants.TEXT_SUB)
            .width('100%')

          DatePicker({
            start: new Date(this.pickerDate.getFullYear() - 1, 0, 1),
            end: new Date(this.pickerDate.getFullYear() + 3, 11, 31),
            selected: this.pickerDate
          })
            .width('100%')
            .height(SpacingConstants.HEIGHT_DATE_PICKER)
            .onChange((value: DatePickerResult) => {
              const pickedYear: number = value.year === undefined ? this.pickerDate.getFullYear() : value.year;
              const pickedMonth: number = value.month === undefined ? this.pickerDate.getMonth() + 1 : value.month;
              const pickedDay: number = value.day === undefined ? this.pickerDate.getDate() : value.day;
              this.pickerDate = new Date(pickedYear, pickedMonth - 1, pickedDay);
            })
        } else {
          Text(this.formatTimeValue(this.pickerTime.getHours(), this.pickerTime.getMinutes()))
            .fontSize(FontConstants.FONT_AUX)
            .fontColor(ColorConstants.TEXT_SUB)
            .width('100%')

          TimePicker({
            selected: this.pickerTime
          })
            .useMilitaryTime(true)
            .width('100%')
            .height(SpacingConstants.HEIGHT_TIME_PICKER)
            .onChange((value: TimePickerResult) => {
              const pickedHour: number = value.hour === undefined ? this.pickerTime.getHours() : value.hour;
              const pickedMinute: number = value.minute === undefined ? this.pickerTime.getMinutes() : value.minute;
              this.pickerTime = new Date(
                this.pickerDate.getFullYear(), this.pickerDate.getMonth(), this.pickerDate.getDate(),
                pickedHour, pickedMinute);
            })
        }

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
              this.showPickerSheet = false;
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
              this.confirmPicker();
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
  formBottomBar() {
    Row() {
      Button(this.isSaving ? '添加中…' : '添加时间段')
        .width('100%')
        .height(SpacingConstants.HEIGHT_BUTTON)
        .fontSize(FontConstants.FONT_BODY)
        .fontWeight(FontWeight.Medium)
        .fontColor(ColorConstants.TEXT_ON_PRIMARY)
        .backgroundColor(this.isSaving ? ColorConstants.PRIMARY_DARK : ColorConstants.PRIMARY)
        .borderRadius(SpacingConstants.RADIUS_CAPSULE)
        .enabled(!this.isSaving)
        .onClick(() => {
          this.handleSave();
        })
    }
    .width('100%')
    .padding({
      left: SpacingConstants.SPACE_PAGE,
      right: SpacingConstants.SPACE_PAGE,
      top: SpacingConstants.SPACE_CARD,
      bottom: SpacingConstants.SPACE_CARD
    })
    .constraintSize({ maxWidth: SpacingConstants.LAYOUT_MAX_WIDTH })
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
        if (this.isLoading) {
          LoadingView({ text: '加载中…' })
            .layoutWeight(1)
        } else if (this.loadError) {
          EmptyState({
            message: '加载失败',
            description: '时间段数据读取异常，请重试',
            actionText: '重试',
            onAction: (): void => {
              this.loadPage();
            }
          })
            .layoutWeight(1)
        } else {
          Scroll() {
            this.contentBody()
          }
          .layoutWeight(1)
          .width('100%')
          .align(Alignment.Top)
          .scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring)
          .bindSheet($$this.showPickerSheet, this.pickerSheet(), this.nativeMediumSheetOptions)

          this.formBottomBar()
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
