import { common } from '@kit.AbilityKit';
import { EmptyState } from '../common/components/EmptyState';
import { LoadingView } from '../common/components/LoadingView';
import { ColorConstants } from '../common/theme/ColorConstants';
import { FontConstants } from '../common/theme/FontConstants';
import { SpacingConstants } from '../common/theme/SpacingConstants';
import { Logger } from '../common/utils/Logger';
import { Venue } from '../model/Venue';
import { VenueDeleteResult, VenueSaveResult, VenueService } from '../service/VenueService';

const ADMIN_VENUE_TAG: string = 'AdminVenuePage';
const VIEW_MODE_LIST: string = 'list';
const VIEW_MODE_FORM: string = 'form';

/**
 * 管理员场地管理页：场地列表 + 新增/编辑/删除。
 * 参考管理列表页与表单页，数据读写只走 VenueService。
 */
@Entry
@Component
struct AdminVenuePage {
  @State viewMode: string = VIEW_MODE_LIST;
  @State venueList: Array<Venue> = [];
  @State isLoading: boolean = true;
  @State loadError: boolean = false;
  @State isSaving: boolean = false;
  @State listVersion: number = 0;

  @State editingVenueId: number = 0;
  @State formName: string = '';
  @State formLocation: string = '';
  @State formError: string = '';

  aboutToAppear(): void {
    this.loadVenues();
  }

  private async loadVenues(): Promise<void> {
    this.isLoading = true;
    this.loadError = false;
    try {
      const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      this.venueList = await VenueService.getVenues(context);
      this.listVersion++;
    } catch (err) {
      Logger.error(ADMIN_VENUE_TAG, `Load venues failed: ${JSON.stringify(err)}`);
      this.loadError = true;
      this.getUIContext().getPromptAction().showToast({ message: '加载场地失败，请重试' });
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
      return this.editingVenueId === 0 ? '新增场地' : '编辑场地';
    }
    return '场地管理';
  }

  private startCreate(): void {
    this.editingVenueId = 0;
    this.formName = '';
    this.formLocation = '';
    this.formError = '';
    this.viewMode = VIEW_MODE_FORM;
  }

  private startEdit(venue: Venue): void {
    this.editingVenueId = venue.id;
    this.formName = venue.name;
    this.formLocation = venue.location;
    this.formError = '';
    this.viewMode = VIEW_MODE_FORM;
  }

  private validateForm(): string {
    if (this.formName.trim() === '') {
      return '场地名称不能为空';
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
      const venue: Venue = new Venue();
      venue.id = this.editingVenueId;
      venue.name = this.formName.trim();
      venue.location = this.formLocation.trim();
      const result: VenueSaveResult = await VenueService.saveVenue(context, venue);
      if (result.success) {
        const isCreate: boolean = this.editingVenueId === 0;
        this.viewMode = VIEW_MODE_LIST;
        this.editingVenueId = 0;
        await this.loadVenues();
        this.getUIContext().getPromptAction().showToast({ message: isCreate ? '场地新增成功' : '场地保存成功' });
      } else {
        this.formError = result.message;
      }
    } catch (err) {
      Logger.error(ADMIN_VENUE_TAG, `Save venue failed: ${JSON.stringify(err)}`);
      this.formError = '保存失败，请稍后重试';
    } finally {
      this.isSaving = false;
    }
  }

  private confirmDeleteVenue(venue: Venue): void {
    this.getUIContext().showAlertDialog({
      title: '删除确认',
      message: `确定删除场地「${venue.name}」吗？删除后不可恢复。`,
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
          this.handleDeleteVenue(venue.id);
        }
      }
    });
  }

  private async handleDeleteVenue(venueId: number): Promise<void> {
    try {
      const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const result: VenueDeleteResult = await VenueService.deleteVenue(context, venueId);
      if (result.success) {
        await this.loadVenues();
        this.getUIContext().getPromptAction().showToast({ message: '场地已删除' });
      } else {
        this.getUIContext().getPromptAction().showToast({ message: result.message });
      }
    } catch (err) {
      Logger.error(ADMIN_VENUE_TAG, `Delete venue failed: ${JSON.stringify(err)}`);
      this.getUIContext().getPromptAction().showToast({ message: '删除失败，请稍后重试' });
    }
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

      if (this.viewMode === VIEW_MODE_LIST) {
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
  venueCard(venue: Venue) {
    Column() {
      Row() {
        Text(venue.name)
          .fontSize(FontConstants.FONT_CARD_TITLE)
          .fontWeight(FontWeight.Medium)
          .fontColor(ColorConstants.TEXT_MAIN)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Row() {
        Text('位置')
          .fontSize(FontConstants.FONT_AUX)
          .fontColor(ColorConstants.TEXT_WEAK)
        Text(venue.location === '' ? '未设置' : venue.location)
          .fontSize(FontConstants.FONT_AUX)
          .fontColor(ColorConstants.TEXT_SUB)
          .margin({ left: SpacingConstants.SPACE_ITEM })
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
      }
      .width('100%')
      .margin({ top: SpacingConstants.SPACE_ITEM })

      Row({ space: SpacingConstants.SPACE_ITEM }) {
        this.smallActionButton('编辑', ColorConstants.BG_CARD, ColorConstants.TEXT_SUB, ColorConstants.LINE,
          (): void => {
            this.startEdit(venue);
          })

        this.smallActionButton('删除', ColorConstants.BG_CARD, ColorConstants.DANGER, ColorConstants.DANGER,
          (): void => {
            this.confirmDeleteVenue(venue);
          })
      }
      .width('100%')
      .justifyContent(FlexAlign.End)
      .margin({ top: SpacingConstants.SPACE_CARD })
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
  venueListContent() {
    if (this.isLoading) {
      LoadingView({ text: '加载中…' })
        .layoutWeight(1)
    } else if (this.loadError) {
      EmptyState({
        message: '加载失败',
        description: '场地数据读取异常，请重试',
        actionText: '重试',
        onAction: (): void => {
          this.loadVenues();
        }
      })
        .layoutWeight(1)
    } else if (this.venueList.length === 0) {
      EmptyState({
        message: '暂无场地',
        description: '点击右上角“新建”添加第一个场地',
        actionText: '新增场地',
        onAction: (): void => {
          this.startCreate();
        }
      })
        .layoutWeight(1)
    } else {
      List({ space: SpacingConstants.SPACE_CARD }) {
        ForEach(this.venueList, (venue: Venue) => {
          ListItem() {
            this.venueCard(venue)
          }
        }, (venue: Venue) => `${this.listVersion}_${venue.id}`)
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
  formContent() {
    Scroll() {
      Column({ space: SpacingConstants.SPACE_CARD }) {
        Column({ space: SpacingConstants.SPACE_CARD }) {
          this.inputField('场地名称 *', '请输入场地名称，如：1 号篮球场', this.formName,
            (value: string): void => {
              this.formName = value;
            })
          this.inputField('位置描述', '请输入位置描述，如：东区操场', this.formLocation,
            (value: string): void => {
              this.formLocation = value;
            })
        }
        .width('100%')
        .padding(SpacingConstants.SPACE_CARD_PADDING)
        .backgroundColor(ColorConstants.BG_CARD)
        .borderRadius(SpacingConstants.RADIUS_CARD)

        if (this.formError !== '') {
          Text(this.formError)
            .fontSize(FontConstants.FONT_AUX)
            .fontColor(ColorConstants.DANGER)
            .width('100%')
            .padding({ left: SpacingConstants.SPACE_PAGE })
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

  @Builder
  formBottomBar() {
    Row() {
      Button(this.isSaving ? '保存中…' : '保存')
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
        this.venueListContent()
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(ColorConstants.BG_PAGE)
  }
}
