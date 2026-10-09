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
import { RegistrationDisplayUtil } from '../common/utils/RegistrationDisplayUtil';
import { Event } from '../model/Event';
import { EventItem } from '../model/EventItem';
import { EventService } from '../service/EventService';
import { RegistrationService, RosterItem } from '../service/RegistrationService';

const ROSTER_TAG: string = 'AdminRosterPage';
const ALL_EVENTS_ID: number = 0;
const ALL_ITEMS_ID: number = 0;

/**
 * 管理员参赛名单页：只显示已通过报名的记录，支持按赛事/项目筛选与姓名搜索。
 * 参考《毕设 UI 风格规范》表格列表模式，数据读写只走 service。
 */
@Entry
@Component
struct AdminRosterPage {
  private pageTitleOptions: NavigationTitleOptions = AppSurface.titleOptions();
  @State events: Array<Event> = [];
  @State eventItems: Array<EventItem> = [];
  @State selectedEventId: number = ALL_EVENTS_ID;
  @State selectedItemId: number = ALL_ITEMS_ID;
  @State keyword: string = '';
  @State classKeyword: string = '';
  @State rosterItems: Array<RosterItem> = [];
  @State isLoading: boolean = true;
  @State loadError: boolean = false;
  @State listVersion: number = 0;
  @State isWide: boolean = false;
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
  }

  private async loadPageData(): Promise<void> {
    this.isLoading = true;
    this.loadError = false;
    try {
      const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      this.events = await RegistrationService.getEventsForAdmin(context);
      await this.loadEventItems(context);
      await this.loadRoster(context);
    } catch (err) {
      Logger.error(ROSTER_TAG, `Load roster page failed: ${JSON.stringify(err)}`);
      this.loadError = true;
      this.getUIContext().getPromptAction().showToast({ message: '加载失败，请重试' });
    } finally {
      this.isLoading = false;
    }
  }

  private async loadEventItems(context: common.UIAbilityContext): Promise<void> {
    this.eventItems = [];
    if (this.selectedEventId === ALL_EVENTS_ID) {
      return;
    }
    this.eventItems = await EventService.getItemsByEvent(context, this.selectedEventId);
  }

  private async loadRoster(context: common.UIAbilityContext): Promise<void> {
    this.rosterItems = await RegistrationService.getRosterItems(context, this.selectedEventId,
      this.selectedItemId, this.keyword, this.classKeyword);
    this.listVersion++;
  }

  private async selectEvent(eventId: number): Promise<void> {
    this.selectedEventId = eventId;
    this.selectedItemId = ALL_ITEMS_ID;
    this.keyword = '';
    this.classKeyword = '';
    await this.reloadRoster();
  }

  private async selectItem(itemId: number): Promise<void> {
    this.selectedItemId = itemId;
    await this.reloadRoster();
  }

  private async reloadRoster(): Promise<void> {
    this.isLoading = true;
    try {
      const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      await this.loadEventItems(context);
      await this.loadRoster(context);
    } catch (err) {
      Logger.error(ROSTER_TAG, `Reload roster failed: ${JSON.stringify(err)}`);
      this.getUIContext().getPromptAction().showToast({ message: '加载失败，请重试' });
    } finally {
      this.isLoading = false;
    }
  }

  private onKeywordChange(value: string): void {
    this.keyword = value;
    this.reloadRoster();
  }

  private onClassKeywordChange(value: string): void {
    this.classKeyword = value;
    this.reloadRoster();
  }

  private hasActiveFilter(): boolean {
    return this.keyword.trim() !== '' || this.selectedEventId !== ALL_EVENTS_ID ||
      this.selectedItemId !== ALL_ITEMS_ID || this.classKeyword.trim() !== '';
  }

  private goBack(): void {
    this.getUIContext().getRouter().back();
  }

  @Builder
  header() {
    AppPageHeader({
      title: '参赛名单',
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
  itemFilterBar() {
    Scroll() {
      Row({ space: SpacingConstants.SPACE_ITEM }) {
        this.filterChip('全部项目', this.selectedItemId === ALL_ITEMS_ID, (): void => {
          this.selectItem(ALL_ITEMS_ID);
        })

        ForEach(this.eventItems, (item: EventItem) => {
          this.filterChip(item.name, this.selectedItemId === item.id, (): void => {
            this.selectItem(item.id);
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

  @Builder
  searchBar() {
    Column({ space: SpacingConstants.SPACE_ITEM }) {
      TextInput({ placeholder: '搜索姓名/账号', text: this.keyword })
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
          this.onKeywordChange(value);
        })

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
  rosterCard(item: RosterItem) {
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

  build() {
    Navigation() {
      Column() {
        this.eventFilterBar()
        this.itemFilterBar()

        Row() {
          this.searchBar()
        }
        .width('100%')
        .padding({
          left: SpacingConstants.SPACE_PAGE,
          right: SpacingConstants.SPACE_PAGE,
          bottom: SpacingConstants.SPACE_CARD
        })

        if (this.isLoading) {
          LoadingView({ text: '加载中…' })
            .layoutWeight(1)
        } else if (this.loadError) {
          EmptyState({
            message: '加载失败',
            description: '名单数据读取异常，请重试',
            actionText: '重试',
            onAction: (): void => {
              this.loadPageData();
            }
          })
            .layoutWeight(1)
        } else if (this.rosterItems.length === 0) {
          EmptyState({
            message: this.hasActiveFilter() ? '未找到匹配的参赛名单' : '暂无参赛名单',
            description: this.hasActiveFilter() ? '可以更换赛事/项目或搜索关键词' : '报名审核通过后会自动出现在这里'
          })
            .layoutWeight(1)
        } else if (this.isWide) {
          Scroll() {
            GridRow({
              columns: 2,
              gutter: { x: SpacingConstants.SPACE_CARD, y: SpacingConstants.SPACE_CARD }
            }) {
              ForEach(this.rosterItems, (item: RosterItem) => {
                GridCol({ span: 1 }) {
                  this.rosterCard(item)
                }
              }, (item: RosterItem) => `${this.listVersion}_${item.registrationId}`)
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
        } else {
          List({ space: SpacingConstants.SPACE_CARD }) {
            ForEach(this.rosterItems, (item: RosterItem) => {
              ListItem() {
                this.rosterCard(item)
              }
            }, (item: RosterItem) => `${this.listVersion}_${item.registrationId}`)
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
