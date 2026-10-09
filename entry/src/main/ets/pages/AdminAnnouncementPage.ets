import { AppSurface } from '../common/theme/AppSurface';
import { AppPageHeader } from '../common/components/AppPageHeader';
import { common } from '@kit.AbilityKit';
import { EmptyState } from '../common/components/EmptyState';
import { LoadingView } from '../common/components/LoadingView';
import { ColorConstants } from '../common/theme/ColorConstants';
import { FontConstants } from '../common/theme/FontConstants';
import { SpacingConstants } from '../common/theme/SpacingConstants';
import { Logger } from '../common/utils/Logger';
import { BreakpointSystem } from '../common/utils/BreakpointSystem';
import { EventAnnouncement } from '../model/EventAnnouncement';
import { AnnouncementSaveResult, AnnouncementService } from '../service/AnnouncementService';
import { NotificationService } from '../service/NotificationService';

const ADMIN_ANNOUNCEMENT_TAG: string = 'AdminAnnouncementPage';

/**
 * 管理员公告管理页：发布/编辑/删除某赛事的公告，列表按发布时间倒序。
 * 数据读写只走 AnnouncementService，删除需弹窗确认。
 */
@Entry
@Component
struct AdminAnnouncementPage {
  private nativeLargeSheetOptions: SheetOptions = AppSurface.sheetOptions(SheetSize.LARGE);
  private pageTitleOptions: NavigationTitleOptions = AppSurface.titleOptions();
  @State eventId: number = 0;
  @State eventName: string = '';
  @State announcementList: Array<EventAnnouncement> = [];
  @State isLoading: boolean = true;
  @State loadError: boolean = false;
  @State listVersion: number = 0;

  @State showFormSheet: boolean = false;
  @State editingAnnouncementId: number = 0;
  @State formTitle: string = '';
  @State formContent: string = '';
  @State formError: string = '';
  @State isSaving: boolean = false;
  @State isRemovingAnnouncement: boolean = false;
  @State isWide: boolean = false;
  private breakpointSystem: BreakpointSystem = new BreakpointSystem();

  aboutToAppear(): void {
    this.readParams();
    this.loadAnnouncements();
    const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
    this.breakpointSystem.register(context, (breakpoint: string): void => {
      this.isWide = this.breakpointSystem.isWideForLayout();
    });
  }

  aboutToDisappear(): void {
    this.breakpointSystem.unregister();
  }

  private readParams(): void {
    const params: Record<string, Object> = this.getUIContext().getRouter().getParams() as Record<string, Object>;
    const eventIdValue: Object | undefined = params['eventId'];
    if (typeof eventIdValue === 'number') {
      this.eventId = eventIdValue;
    }
    const eventNameValue: Object | undefined = params['eventName'];
    if (typeof eventNameValue === 'string') {
      this.eventName = eventNameValue;
    }
  }

  private async loadAnnouncements(): Promise<void> {
    this.isLoading = true;
    this.loadError = false;
    try {
      const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      this.announcementList = await AnnouncementService.getAnnouncementsByEvent(context, this.eventId);
      this.listVersion++;
    } catch (err) {
      Logger.error(ADMIN_ANNOUNCEMENT_TAG, `Load announcements failed: ${JSON.stringify(err)}`);
      this.loadError = true;
    } finally {
      this.isLoading = false;
    }
  }

  private getTitleText(): string {
    return this.eventName === '' ? '赛事公告' : `${this.eventName} · 公告`;
  }

  private goBack(): void {
    this.getUIContext().getRouter().back();
  }

  private startCreate(): void {
    this.editingAnnouncementId = 0;
    this.formTitle = '';
    this.formContent = '';
    this.formError = '';
    this.showFormSheet = true;
  }

  private startEdit(announcement: EventAnnouncement): void {
    this.editingAnnouncementId = announcement.id;
    this.formTitle = announcement.title;
    this.formContent = announcement.content;
    this.formError = '';
    this.showFormSheet = true;
  }

  private async handleSave(): Promise<void> {
    if (this.isSaving) {
      return;
    }
    const error: string = AnnouncementService.validate(this.formTitle, this.formContent);
    if (error !== '') {
      this.formError = error;
      return;
    }
    this.formError = '';
    this.isSaving = true;
    const notificationEpoch: number = NotificationService.getSessionEpoch();
    const notificationEventId: number = this.eventId;
    try {
      const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      let result: AnnouncementSaveResult;
      if (this.editingAnnouncementId === 0) {
        result = await AnnouncementService.createAnnouncement(context, this.eventId, this.formTitle, this.formContent);
      } else {
        const announcement: EventAnnouncement = new EventAnnouncement();
        announcement.id = this.editingAnnouncementId;
        announcement.eventId = this.eventId;
        announcement.title = this.formTitle;
        announcement.content = this.formContent;
        result = await AnnouncementService.updateAnnouncement(context, announcement);
      }
      if (result.success) {
        NotificationService.syncAnnouncement(context, notificationEventId, notificationEpoch);
        this.showFormSheet = false;
        await this.loadAnnouncements();
        this.getUIContext().getPromptAction().showToast({ message: result.message });
      } else {
        this.formError = result.message;
      }
    } catch (err) {
      Logger.error(ADMIN_ANNOUNCEMENT_TAG, `Save announcement failed: ${JSON.stringify(err)}`);
      this.formError = '保存失败，请稍后重试';
    } finally {
      this.isSaving = false;
    }
  }

  private confirmDelete(announcement: EventAnnouncement): void {
    if (this.isRemovingAnnouncement) {
      return;
    }
    this.getUIContext().showAlertDialog({
      title: '删除公告',
      message: `确定删除公告「${announcement.title}」吗？删除后不可恢复。`,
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
          this.handleDelete(announcement.id);
        }
      }
    });
  }

  private async handleDelete(announcementId: number): Promise<void> {
    if (this.isRemovingAnnouncement) {
      return;
    }
    this.isRemovingAnnouncement = true;
    const notificationEpoch: number = NotificationService.getSessionEpoch();
    const notificationEventId: number = this.eventId;
    try {
      const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const deleted: boolean = await AnnouncementService.deleteAnnouncement(context, announcementId);
      if (deleted) {
        NotificationService.syncAnnouncement(context, notificationEventId, notificationEpoch);
        await this.loadAnnouncements();
        this.getUIContext().getPromptAction().showToast({ message: '公告已删除' });
      } else {
        this.getUIContext().getPromptAction().showToast({ message: '删除失败，请重试' });
      }
    } catch (err) {
      Logger.error(ADMIN_ANNOUNCEMENT_TAG, `Delete announcement failed: ${JSON.stringify(err)}`);
      this.getUIContext().getPromptAction().showToast({ message: '删除失败，请稍后重试' });
    } finally {
      this.isRemovingAnnouncement = false;
    }
  }

  private async handleToggleTop(announcement: EventAnnouncement): Promise<void> {
    try {
      const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const targetTop: boolean = !announcement.isTop;
      const updated: boolean = await AnnouncementService.setAnnouncementTop(context, announcement.id, targetTop);
      if (updated) {
        await this.loadAnnouncements();
        this.getUIContext().getPromptAction().showToast({ message: targetTop ? '已置顶公告' : '已取消置顶' });
      } else {
        this.getUIContext().getPromptAction().showToast({ message: '操作失败，请重试' });
      }
    } catch (err) {
      Logger.error(ADMIN_ANNOUNCEMENT_TAG, `Toggle top failed: ${JSON.stringify(err)}`);
      this.getUIContext().getPromptAction().showToast({ message: '操作失败，请稍后重试' });
    }
  }

  @Builder
  header() {
    AppPageHeader({
      title: this.getTitleText(),
      actionLabel: '发布',
      onBack: (): void => { this.goBack(); },
      onAction: (): void => { this.startCreate(); }
    })
  }

  @Builder
  smallActionButton(label: string, backgroundColor: ResourceColor, fontColor: ResourceColor,
    borderColor: ResourceColor, action: () => void) {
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
  announcementCard(announcement: EventAnnouncement) {
    Column({ space: SpacingConstants.SPACE_ITEM }) {
      Row() {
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
            .margin({ right: SpacingConstants.SPACE_ITEM })
        }

        Text(announcement.title)
          .fontSize(FontConstants.FONT_CARD_TITLE)
          .fontWeight(FontWeight.Medium)
          .fontColor(ColorConstants.TEXT_MAIN)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)

        Text(announcement.createTime)
          .fontSize(FontConstants.FONT_SMALL)
          .fontColor(ColorConstants.TEXT_WEAK)
          .margin({ left: SpacingConstants.SPACE_ITEM })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Text(announcement.content)
        .fontSize(FontConstants.FONT_BODY)
        .fontColor(ColorConstants.TEXT_SUB)
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')

      Row({ space: SpacingConstants.SPACE_ITEM }) {
        this.smallActionButton(announcement.isTop ? '取消置顶' : '置顶',
          ColorConstants.BG_CARD, ColorConstants.WARNING, ColorConstants.WARNING,
          (): void => {
            this.handleToggleTop(announcement);
          })

        this.smallActionButton('编辑', ColorConstants.BG_CARD, ColorConstants.TEXT_SUB, ColorConstants.LINE,
          (): void => {
            this.startEdit(announcement);
          })

        this.smallActionButton('删除', ColorConstants.BG_CARD, ColorConstants.DANGER, ColorConstants.DANGER,
          (): void => {
            this.confirmDelete(announcement);
          })
      }
      .width('100%')
      .justifyContent(FlexAlign.End)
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
  listContent() {
    if (this.isLoading) {
      LoadingView({ text: '加载中…' })
        .layoutWeight(1)
    } else if (this.loadError) {
      EmptyState({
        message: '加载失败',
        description: '公告数据读取异常，请重试',
        actionText: '重试',
        onAction: (): void => {
          this.loadAnnouncements();
        }
      })
        .layoutWeight(1)
    } else if (this.announcementList.length === 0) {
      EmptyState({
        message: '暂无公告',
        description: '点击右上角“发布”发布第一条公告',
        actionText: '发布公告',
        onAction: (): void => {
          this.startCreate();
        }
      })
        .layoutWeight(1)
    } else if (this.isWide) {
      Scroll() {
        GridRow({
          columns: 2,
          gutter: { x: SpacingConstants.SPACE_CARD, y: SpacingConstants.SPACE_CARD }
        }) {
          ForEach(this.announcementList, (announcement: EventAnnouncement) => {
            GridCol({ span: 1 }) {
              this.announcementCard(announcement)
            }
          }, (announcement: EventAnnouncement) => `${this.listVersion}_${announcement.id}`)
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
        ForEach(this.announcementList, (announcement: EventAnnouncement) => {
          ListItem() {
            this.announcementCard(announcement)
          }
        }, (announcement: EventAnnouncement) => `${this.listVersion}_${announcement.id}`)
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
  formSheet() {
    Scroll() {
      Column({ space: SpacingConstants.SPACE_CARD }) {
        Text(this.editingAnnouncementId === 0 ? '发布公告' : '编辑公告')
          .fontSize(FontConstants.FONT_CARD_TITLE)
          .fontWeight(FontWeight.Medium)
          .fontColor(ColorConstants.TEXT_MAIN)
          .width('100%')

        Column({ space: SpacingConstants.SPACE_ITEM }) {
          this.fieldLabel('公告标题 *')
          TextInput({ placeholder: '请输入公告标题', text: this.formTitle })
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
              this.formTitle = value;
            })
        }
        .width('100%')

        Column({ space: SpacingConstants.SPACE_ITEM }) {
          this.fieldLabel('公告内容 *')
          TextArea({ placeholder: '请输入公告内容', text: this.formContent })
            .fontSize(FontConstants.FONT_BODY)
            .fontColor(ColorConstants.TEXT_MAIN)
            .placeholderColor(ColorConstants.TEXT_WEAK)
            .caretColor(ColorConstants.PRIMARY)
            .height(SpacingConstants.HEIGHT_TEXTAREA * 2)
            .backgroundColor(ColorConstants.BG_CARD)
            .border({
              width: SpacingConstants.LINE_WIDTH,
              color: ColorConstants.LINE
            })
            .borderRadius(SpacingConstants.RADIUS_INPUT)
            .padding({
              left: SpacingConstants.SPACE_CARD_PADDING,
              right: SpacingConstants.SPACE_CARD_PADDING,
              top: SpacingConstants.SPACE_CARD,
              bottom: SpacingConstants.SPACE_CARD
            })
            .onChange((value: string) => {
              this.formContent = value;
            })
        }
        .width('100%')

        if (this.formError !== '') {
          Text(this.formError)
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
            .enabled(!this.isSaving)
            .onClick(() => {
              this.showFormSheet = false;
            })

          Button(this.isSaving ? '保存中…' : '保存')
            .layoutWeight(1)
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
        this.listContent()
      }
      .width('100%')
      .height('100%')
      .backgroundColor(ColorConstants.BG_PAGE)
      .bindSheet($$this.showFormSheet, this.formSheet(), this.nativeLargeSheetOptions)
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
