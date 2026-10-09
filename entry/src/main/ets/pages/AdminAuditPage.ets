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
import { BreakpointSystem } from '../common/utils/BreakpointSystem';
import { RegistrationDisplayUtil } from '../common/utils/RegistrationDisplayUtil';
import { Event } from '../model/Event';
import { Registration } from '../model/Registration';
import { User } from '../model/User';
import { BatchAuditResult, RegistrationAuditItem, RegistrationService } from '../service/RegistrationService';
import { AuthService } from '../service/AuthService';
import { NotificationService } from '../service/NotificationService';

const AUDIT_TAG: string = 'AdminAuditPage';
const ALL_EVENTS_ID: number = 0;

interface AuditStatusOption {
  label: string;
  value: string;
}

/**
 * 管理员报名审核页：按赛事查看报名列表（姓名/账号/项目/队伍/状态），
 * 支持单个通过/驳回（带确认弹窗）与批量通过（复选框 + 批量按钮）。
 * 参考《毕设 UI 风格规范》待办/审核列表模式，数据读写只走 RegistrationService。
 */
@Entry
@Component
struct AdminAuditPage {
  private nativeMediumSheetOptions: SheetOptions = AppSurface.sheetOptions(SheetSize.MEDIUM);
  private pageTitleOptions: NavigationTitleOptions = AppSurface.titleOptions();
  private toolbarSurface: SurfaceModifier = new SurfaceModifier('toolbar');
  @State events: Array<Event> = [];
  @State selectedEventId: number = ALL_EVENTS_ID;
  @State registrations: Array<RegistrationAuditItem> = [];
  @State selectedStatus: string = '';
  @State classKeyword: string = '';
  @State selectedIds: Array<number> = [];
  @State isLoading: boolean = true;
  @State loadError: boolean = false;
  @State isAuditing: boolean = false;
  @State listVersion: number = 0;
  @State showRejectSheet: boolean = false;
  @State rejectRegistrationId: number = 0;
  @State rejectReasonInput: string = '';
  @State rejectError: string = '';
  @State currentUserRole: string = '';
  @State isWide: boolean = false;
  private breakpointSystem: BreakpointSystem = new BreakpointSystem();

  private readonly statusOptions: Array<AuditStatusOption> = [
    { label: '全部', value: '' },
    { label: '待审核', value: Registration.STATUS_PENDING },
    { label: '已通过', value: Registration.STATUS_APPROVED },
    { label: '已驳回', value: Registration.STATUS_REJECTED }
  ];

  aboutToAppear(): void {
    this.loadPageData();
    const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
    this.breakpointSystem.register(context, (breakpoint: string): void => {
      this.isWide = this.breakpointSystem.isWideForLayout();
    });
  }

  aboutToDisappear(): void {
    this.breakpointSystem.unregister();
  }

  private async loadPageData(): Promise<void> {
    this.isLoading = true;
    this.loadError = false;
    try {
      const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const user = await AuthService.getCurrentUser(context);
      this.currentUserRole = user === null ? '' : user.role;
      this.events = await RegistrationService.getEventsForAdmin(context);
      await this.loadRegistrations(context);
    } catch (err) {
      Logger.error(AUDIT_TAG, `Load audit page failed: ${JSON.stringify(err)}`);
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

  private requireAdmin(): boolean {
    if (this.isAdminMode()) {
      return true;
    }
    this.getUIContext().getPromptAction().showToast({ message: '无权限操作，仅管理员可执行' });
    return false;
  }

  private async selectEvent(eventId: number): Promise<void> {
    this.selectedEventId = eventId;
    this.selectedStatus = '';
    await this.reloadRegistrations();
  }

  private async reloadRegistrations(): Promise<void> {
    this.isLoading = true;
    try {
      const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      await this.loadRegistrations(context);
    } catch (err) {
      Logger.error(AUDIT_TAG, `Reload registrations failed: ${JSON.stringify(err)}`);
      this.getUIContext().getPromptAction().showToast({ message: '加载失败，请重试' });
    } finally {
      this.isLoading = false;
    }
  }

  private async loadRegistrations(context: common.UIAbilityContext): Promise<void> {
    this.registrations = await RegistrationService.getRegistrationsByEvent(
      context, this.selectedEventId, this.classKeyword);
    this.selectedIds = [];
    this.listVersion++;
  }

  private onClassKeywordChange(value: string): void {
    this.classKeyword = value;
    this.reloadRegistrations();
  }

  private selectStatus(value: string): void {
    this.selectedStatus = value;
    if (value !== Registration.STATUS_PENDING) {
      this.selectedIds = [];
    }
  }

  private getFilteredRegistrations(): Array<RegistrationAuditItem> {
    if (this.selectedStatus === '') {
      return this.registrations;
    }
    return this.registrations.filter((item: RegistrationAuditItem): boolean => item.status === this.selectedStatus);
  }

  private isSelected(registrationId: number): boolean {
    return this.selectedIds.includes(registrationId);
  }

  private toggleSelected(registrationId: number, checked: boolean): void {
    if (checked && !this.isSelected(registrationId)) {
      this.selectedIds = this.selectedIds.concat([registrationId]);
    }
    if (!checked && this.isSelected(registrationId)) {
      this.selectedIds = this.selectedIds.filter((id: number): boolean => id !== registrationId);
    }
  }

  private getBatchEnabled(): boolean {
    return this.selectedIds.length > 0 && !this.isAuditing;
  }

  private confirmAudit(registrationId: number, approved: boolean): void {
    if (!this.requireAdmin() || this.isAuditing) {
      return;
    }
    if (!approved) {
      this.openRejectSheet(registrationId);
      return;
    }
    this.getUIContext().showAlertDialog({
      title: approved ? '通过报名' : '驳回报名',
      message: approved ? '确认通过该条报名？' : '确认驳回该条报名？',
      autoCancel: true,
      primaryButton: {
        value: '取消',
        action: (): void => {}
      },
      secondaryButton: {
        value: approved ? '确认通过' : '确认驳回',
        fontColor: approved ? ColorConstants.PRIMARY : ColorConstants.DANGER,
        action: (): void => {
          this.submitSingleAudit(registrationId, approved);
        }
      }
    });
  }

  /** 打开驳回原因输入弹层；驳回必须填写原因。 */
  private openRejectSheet(registrationId: number): void {
    this.rejectRegistrationId = registrationId;
    this.rejectReasonInput = '';
    this.rejectError = '';
    this.showRejectSheet = true;
  }

  private async confirmReject(): Promise<void> {
    if (this.isAuditing || this.rejectRegistrationId === 0) {
      return;
    }
    if (this.rejectReasonInput.trim() === '') {
      this.rejectError = '请填写驳回原因';
      return;
    }
    this.rejectError = '';
    this.showRejectSheet = false;
    await this.submitSingleAudit(this.rejectRegistrationId, false, this.rejectReasonInput);
    this.rejectRegistrationId = 0;
  }

  private confirmBatchApprove(): void {
    if (!this.requireAdmin() || !this.getBatchEnabled()) {
      return;
    }
    this.getUIContext().showAlertDialog({
      title: '批量通过',
      message: `确认通过选中的 ${this.selectedIds.length} 条报名？`,
      autoCancel: true,
      primaryButton: {
        value: '取消',
        action: (): void => {}
      },
      secondaryButton: {
        value: '全部通过',
        fontColor: ColorConstants.PRIMARY,
        action: (): void => {
          this.submitBatchApprove();
        }
      }
    });
  }

  private async submitSingleAudit(registrationId: number, approved: boolean,
    rejectReason: string = ''): Promise<void> {
    if (this.isAuditing) {
      return;
    }
    this.isAuditing = true;
    const notificationEpoch: number = NotificationService.getSessionEpoch();
    try {
      const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const updated: boolean =
        await RegistrationService.auditRegistration(context, registrationId, approved, rejectReason);
      if (!updated) {
        const restrictionMessage: string =
          await RegistrationService.getAuditRestrictionMessage(context, registrationId);
        if (restrictionMessage !== '') {
          this.getUIContext().getPromptAction().showToast({ message: restrictionMessage });
          await this.reloadRegistrations();
          return;
        }
      }
      this.getUIContext().getPromptAction().showToast({
        message: updated ? (approved ? '已通过该报名' : '已驳回该报名') : '该报名已审核，无需重复操作'
      });
      if (updated) {
        const item: RegistrationAuditItem | undefined =
          this.registrations.find((row: RegistrationAuditItem): boolean => row.registrationId === registrationId);
        if (item !== undefined) {
          NotificationService.publishAuditResult(context, item.registrationId, item.userName,
            item.itemName, approved, item.eventItemId, notificationEpoch);
        }
      }
      await this.reloadRegistrations();
    } catch (err) {
      Logger.error(AUDIT_TAG, `Single audit failed: ${JSON.stringify(err)}`);
      this.getUIContext().getPromptAction().showToast({ message: '操作失败，请稍后重试' });
    } finally {
      this.isAuditing = false;
    }
  }

  private async submitBatchApprove(): Promise<void> {
    if (this.isAuditing || this.selectedIds.length === 0) {
      return;
    }
    this.isAuditing = true;
    const notificationEpoch: number = NotificationService.getSessionEpoch();
    try {
      const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const ids: Array<number> = this.selectedIds.slice();
      const result: BatchAuditResult = await RegistrationService.batchAuditRegistrations(context, ids, true);
      if (result.failedIds.length === 0) {
        this.getUIContext().getPromptAction().showToast({ message: `已批量通过 ${result.successCount} 条报名` });
      } else {
        this.getUIContext().getPromptAction().showToast({
          message: result.message !== '' ? result.message : `通过 ${result.successCount} 条，失败 ${result.failedIds.length} 条`
        });
      }
      for (const registrationId of ids) {
        if (result.failedIds.includes(registrationId)) {
          continue;
        }
        const item: RegistrationAuditItem | undefined =
          this.registrations.find((row: RegistrationAuditItem): boolean => row.registrationId === registrationId);
        if (item !== undefined) {
          NotificationService.publishAuditResult(context, item.registrationId, item.userName,
            item.itemName, true, item.eventItemId, notificationEpoch);
        }
      }
      await this.reloadRegistrations();
    } catch (err) {
      Logger.error(AUDIT_TAG, `Batch audit failed: ${JSON.stringify(err)}`);
      this.getUIContext().getPromptAction().showToast({ message: '批量操作失败，请稍后重试' });
    } finally {
      this.isAuditing = false;
    }
  }

  private goBack(): void {
    this.getUIContext().getRouter().back();
  }

  @Builder
  header() {
    AppPageHeader({
      title: '报名审核',
      onBack: (): void => { this.goBack(); }
    })
  }

  @Builder
  filterChip(label: string, selected: boolean, action: () => void) {
    Text(label)
      .fontSize(FontConstants.FONT_AUX)
      .fontColor(selected ? ColorConstants.TEXT_ON_PRIMARY : ColorConstants.TEXT_SUB)
      .height(SpacingConstants.HEIGHT_FILTER)
      .padding({
        left: SpacingConstants.SPACE_CARD,
        right: SpacingConstants.SPACE_CARD
      })
      .backgroundColor(selected ? ColorConstants.PRIMARY : ColorConstants.BG_CARD)
      .border({
        width: SpacingConstants.LINE_WIDTH,
        color: selected ? ColorConstants.PRIMARY : ColorConstants.LINE
      })
      .borderRadius(SpacingConstants.RADIUS_BUTTON)
      .constraintSize({ maxWidth: 200 })
      .maxLines(1)
      .textOverflow({ overflow: TextOverflow.Ellipsis })
      .onClick(() => {
        action();
      })
  }

  @Builder
  eventFilterBar() {
    Scroll() {
      Row({ space: SpacingConstants.SPACE_ITEM }) {
        this.filterChip('全部赛事', this.selectedEventId === ALL_EVENTS_ID, (): void => {
          this.selectEvent(ALL_EVENTS_ID);
        })

        ForEach(this.events, (event: Event) => {
          this.filterChip(event.name, this.selectedEventId === event.id, (): void => {
            this.selectEvent(event.id);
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
  statusFilterBar() {
    Scroll() {
      Row({ space: SpacingConstants.SPACE_ITEM }) {
        ForEach(this.statusOptions, (option: AuditStatusOption) => {
          this.filterChip(option.label, this.selectedStatus === option.value, (): void => {
            this.selectStatus(option.value);
          })
        }, (option: AuditStatusOption) => option.value)
      }
    }
    .scrollable(ScrollDirection.Horizontal)
    .scrollBar(BarState.Off)
    .width('100%')
    .padding({
      left: SpacingConstants.SPACE_PAGE,
      right: SpacingConstants.SPACE_PAGE,
      bottom: SpacingConstants.SPACE_CARD
    })
  }

  @Builder
  classFilterBar() {
    Row() {
      TextInput({ placeholder: '筛选班级（如 体教2301班）', text: this.classKeyword })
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
        .width('100%')
        .onChange((value: string) => {
          this.onClassKeywordChange(value);
        })
    }
    .width('100%')
    .padding({
      left: SpacingConstants.SPACE_PAGE,
      right: SpacingConstants.SPACE_PAGE,
      bottom: SpacingConstants.SPACE_CARD
    })
  }

  @Builder
  infoRow(label: string, value: string) {
    Row() {
      Text(label)
        .fontSize(FontConstants.FONT_AUX)
        .fontColor(ColorConstants.TEXT_WEAK)
      Text(value === '' ? '未填写' : value)
        .fontSize(FontConstants.FONT_AUX)
        .fontColor(ColorConstants.TEXT_SUB)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .margin({ left: SpacingConstants.SPACE_ITEM })
        .layoutWeight(1)
    }
    .width('100%')
    .margin({ top: SpacingConstants.SPACE_ITEM })
  }

  @Builder
  smallActionButton(label: string, backgroundColor: ResourceColor, fontColor: ResourceColor, borderColor: ResourceColor,
    enabled: boolean, action: () => void) {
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
      .enabled(enabled)
      .onClick(() => {
        action();
      })
  }

  @Builder
  auditCard(item: RegistrationAuditItem) {
    Column() {
      Row() {
        if (item.status === Registration.STATUS_PENDING && this.isAdminMode()) {
          Checkbox()
            .select(this.isSelected(item.registrationId))
            .selectedColor(ColorConstants.PRIMARY)
            .width(22)
            .height(22)
            .margin({ right: SpacingConstants.SPACE_ITEM })
            .onChange((checked: boolean): void => {
              this.toggleSelected(item.registrationId, checked);
            })
        }

        Column() {
          Row() {
            Text(item.userName === '' ? '未知用户' : item.userName)
              .fontSize(FontConstants.FONT_CARD_TITLE)
              .fontWeight(FontWeight.Medium)
              .fontColor(ColorConstants.TEXT_MAIN)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)

            Text(RegistrationDisplayUtil.getStatusLabel(item.status))
              .fontSize(FontConstants.FONT_SMALL)
              .fontColor(RegistrationDisplayUtil.getStatusColor(item.status))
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

          this.infoRow('账号', item.account)
          this.infoRow('班级', item.className)
          this.infoRow('项目', item.itemName)
          if (item.teamName !== '') {
            this.infoRow('队伍', item.teamName)
          }
          if (item.createdAt !== '') {
            this.infoRow('报名时间', item.createdAt)
          }
          if (item.status === Registration.STATUS_REJECTED && item.rejectReason !== '') {
            Row() {
              Text('驳回原因')
                .fontSize(FontConstants.FONT_AUX)
                .fontColor(ColorConstants.DANGER)
              Text(item.rejectReason)
                .fontSize(FontConstants.FONT_AUX)
                .fontColor(ColorConstants.DANGER)
                .margin({ left: SpacingConstants.SPACE_ITEM })
                .maxLines(3)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .layoutWeight(1)
            }
            .width('100%')
            .margin({ top: SpacingConstants.SPACE_ITEM })
          }
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')
      .alignItems(VerticalAlign.Top)

      if (item.status === Registration.STATUS_PENDING && this.isAdminMode()) {
        Row({ space: SpacingConstants.SPACE_ITEM }) {
          this.smallActionButton('通过', ColorConstants.SUCCESS, ColorConstants.TEXT_ON_PRIMARY, ColorConstants.SUCCESS,
            !this.isAuditing, (): void => {
              this.confirmAudit(item.registrationId, true);
            })
          this.smallActionButton('驳回', ColorConstants.DANGER, ColorConstants.TEXT_ON_PRIMARY, ColorConstants.DANGER,
            !this.isAuditing, (): void => {
              this.confirmAudit(item.registrationId, false);
            })
        }
        .width('100%')
        .justifyContent(FlexAlign.End)
        .margin({ top: SpacingConstants.SPACE_CARD })
      } else if (item.status === Registration.STATUS_PENDING && this.isTeacherMode()) {
        Text('教师只读，审核操作仅管理员可用')
          .fontSize(FontConstants.FONT_AUX)
          .fontColor(ColorConstants.TEXT_WEAK)
          .width('100%')
          .margin({ top: SpacingConstants.SPACE_CARD })
      }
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
  batchBar() {
    Row({ space: SpacingConstants.SPACE_CARD }) {
      Text(this.selectedIds.length === 0 ? '勾选待审核报名后可批量通过' : `已选 ${this.selectedIds.length} 条`)
        .fontSize(FontConstants.FONT_AUX)
        .fontColor(ColorConstants.TEXT_SUB)
        .layoutWeight(1)
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })

      Button(this.isAuditing ? '处理中…' : '批量通过')
        .height(SpacingConstants.HEIGHT_BUTTON)
        .fontSize(FontConstants.FONT_BODY)
        .fontWeight(FontWeight.Medium)
        .fontColor(ColorConstants.TEXT_ON_PRIMARY)
        .backgroundColor(this.getBatchEnabled() ? ColorConstants.PRIMARY : ColorConstants.TEXT_WEAK)
        .borderRadius(SpacingConstants.RADIUS_CAPSULE)
        .padding({
          left: SpacingConstants.SPACE_GROUP,
          right: SpacingConstants.SPACE_GROUP
        })
        .enabled(this.getBatchEnabled())
        .onClick(() => {
          this.confirmBatchApprove();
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

  @Builder
  rejectSheet() {
    Scroll() {
      Column({ space: SpacingConstants.SPACE_CARD }) {
        Text('驳回报名')
          .fontSize(FontConstants.FONT_CARD_TITLE)
          .fontWeight(FontWeight.Medium)
          .fontColor(ColorConstants.TEXT_MAIN)
          .width('100%')

        Text('请填写驳回原因，学生端报名状态将显示该原因')
          .fontSize(FontConstants.FONT_AUX)
          .fontColor(ColorConstants.TEXT_SUB)
          .width('100%')

        TextArea({ placeholder: '请输入驳回原因（必填）', text: this.rejectReasonInput })
          .fontSize(FontConstants.FONT_BODY)
          .fontColor(ColorConstants.TEXT_MAIN)
          .placeholderColor(ColorConstants.TEXT_WEAK)
          .caretColor(ColorConstants.PRIMARY)
          .height(SpacingConstants.HEIGHT_TEXTAREA)
          .backgroundColor(ColorConstants.BG_CARD)
          .border({
            width: SpacingConstants.LINE_WIDTH,
            color: ColorConstants.LINE
          })
          .borderRadius(SpacingConstants.RADIUS_INPUT)
          .padding({
            left: SpacingConstants.SPACE_CARD_PADDING,
            right: SpacingConstants.SPACE_CARD_PADDING,
            top: SpacingConstants.SPACE_ITEM,
            bottom: SpacingConstants.SPACE_ITEM
          })
          .onChange((value: string) => {
            this.rejectReasonInput = value;
          })

        if (this.rejectError !== '') {
          Text(this.rejectError)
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
            .backgroundColor(ColorConstants.BG_CARD)
            .border({
              width: SpacingConstants.LINE_WIDTH,
              color: ColorConstants.LINE
            })
            .borderRadius(SpacingConstants.RADIUS_CAPSULE)
            .enabled(!this.isAuditing)
            .onClick(() => {
              this.showRejectSheet = false;
            })

          Button(this.isAuditing ? '处理中…' : '确认驳回')
            .layoutWeight(1)
            .height(SpacingConstants.HEIGHT_BUTTON)
            .fontSize(FontConstants.FONT_BODY)
            .fontWeight(FontWeight.Medium)
            .fontColor(ColorConstants.TEXT_ON_PRIMARY)
            .backgroundColor(this.isAuditing ? ColorConstants.PRIMARY_DARK : ColorConstants.DANGER)
            .borderRadius(SpacingConstants.RADIUS_CAPSULE)
            .enabled(!this.isAuditing)
            .onClick(() => {
              this.confirmReject();
            })
        }
        .width('100%')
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
    .width('100%')
    .height('100%')
    .align(Alignment.Top)
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Spring)
  }

  build() {
    Navigation() {
      Column() {
        this.eventFilterBar()
        this.statusFilterBar()
        this.classFilterBar()

        if (this.isLoading) {
          LoadingView({ text: '加载中…' })
            .layoutWeight(1)
        } else if (this.loadError) {
          EmptyState({
            message: '加载失败',
            description: '审核数据读取异常，请重试',
            actionText: '重试',
            onAction: (): void => {
              this.loadPageData();
            }
          })
            .layoutWeight(1)
        } else if (this.getFilteredRegistrations().length === 0) {
          EmptyState({
            message: this.registrations.length === 0 ? '暂无报名记录' : '暂无该状态的报名',
            description: this.registrations.length === 0 ? '学生报名后会显示在这里' : '可以切换状态或赛事查看'
          })
            .layoutWeight(1)
        } else if (this.isWide) {
          Scroll() {
            GridRow({
              columns: 2,
              gutter: { x: SpacingConstants.SPACE_CARD, y: SpacingConstants.SPACE_CARD }
            }) {
              ForEach(this.getFilteredRegistrations(), (item: RegistrationAuditItem) => {
                GridCol({ span: 1 }) {
                  this.auditCard(item)
                }
              }, (item: RegistrationAuditItem) => `${this.listVersion}_${item.registrationId}`)
            }
            .width('100%')
            .padding({
              left: SpacingConstants.SPACE_PAGE,
              right: SpacingConstants.SPACE_PAGE,
              bottom: SpacingConstants.SPACE_CARD
            })
          }
          .layoutWeight(1)
          .align(Alignment.TopStart)
          .scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring)
          .alignSelf(ItemAlign.Center)
          .constraintSize({ maxWidth: SpacingConstants.LAYOUT_MAX_WIDTH })

          if (this.isAdminMode()) {
            this.batchBar()
          }
        } else {
          List({ space: SpacingConstants.SPACE_CARD }) {
            ForEach(this.getFilteredRegistrations(), (item: RegistrationAuditItem) => {
              ListItem() {
                this.auditCard(item)
              }
            }, (item: RegistrationAuditItem) => `${this.listVersion}_${item.registrationId}`)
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

          if (this.isAdminMode()) {
            this.batchBar()
          }
        }
      }
      .width('100%')
      .height('100%')
      .backgroundColor(ColorConstants.BG_PAGE)
      .bindSheet($$this.showRejectSheet, this.rejectSheet(), this.nativeMediumSheetOptions)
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
