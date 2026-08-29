import { common } from '@kit.AbilityKit';
import { EmptyState } from '../common/components/EmptyState';
import { LoadingView } from '../common/components/LoadingView';
import { ColorConstants } from '../common/theme/ColorConstants';
import { FontConstants } from '../common/theme/FontConstants';
import { SpacingConstants } from '../common/theme/SpacingConstants';
import { Logger } from '../common/utils/Logger';
import { BreakpointSystem } from '../common/utils/BreakpointSystem';
import { RegistrationDisplayUtil } from '../common/utils/RegistrationDisplayUtil';
import { Registration } from '../model/Registration';
import { AuthService } from '../service/AuthService';
import { MyRegistrationItem, RegistrationService } from '../service/RegistrationService';

const REG_PAGE_TAG: string = 'RegistrationPage';

interface RegistrationFilterOption {
  label: string;
  value: string;
}

/**
 * 报名 Tab：“我的赛事”页（参考订单列表模式）。
 * 展示我的报名记录：项目名、赛事名、队伍名、状态标签，空数据用 EmptyState。
 * 数据只经 RegistrationService.getMyRegistrationItems 获取，页面不查数据库。
 */
@Component
export struct RegistrationPage {
  /** 首页容器每次页面显示/Tab 切换时 +1，用于刷新报名列表 */
  @Prop @Watch('onRefreshVersionChange') refreshVersion: number = 0;
  @State registrations: Array<MyRegistrationItem> = [];
  @State isLoading: boolean = true;
  @State loadError: boolean = false;
  @State selectedStatus: string = '';
  @State listVersion: number = 0;
  @State isWide: boolean = false;
  private breakpointSystem: BreakpointSystem = new BreakpointSystem();

  private readonly filterOptions: Array<RegistrationFilterOption> = [
    { label: '全部', value: '' },
    { label: '待审核', value: Registration.STATUS_PENDING },
    { label: '已通过', value: Registration.STATUS_APPROVED },
    { label: '已驳回', value: Registration.STATUS_REJECTED }
  ];

  aboutToAppear(): void {
    this.loadMyRegistrations();
    const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
    this.breakpointSystem.register(context, (breakpoint: string): void => {
      this.isWide = this.breakpointSystem.isWideForLayout();
    });
  }

  aboutToDisappear(): void {
    this.breakpointSystem.unregister();
  }

  private onRefreshVersionChange(): void {
    this.loadMyRegistrations();
  }

  private async loadMyRegistrations(): Promise<void> {
    this.isLoading = true;
    this.loadError = false;
    try {
      const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const user = await AuthService.getCurrentUser(context);
      if (user === null) {
        this.registrations = [];
        return;
      }
      this.registrations = await RegistrationService.getMyRegistrationItems(context, user.id);
      this.listVersion++;
    } catch (err) {
      Logger.error(REG_PAGE_TAG, `Load my registrations failed: ${JSON.stringify(err)}`);
      this.loadError = true;
    } finally {
      this.isLoading = false;
    }
  }

  private getFilteredRegistrations(): Array<MyRegistrationItem> {
    if (this.selectedStatus === '') {
      return this.registrations;
    }
    return this.registrations.filter((item: MyRegistrationItem): boolean => item.status === this.selectedStatus);
  }

  @Builder
  statusFilterBar() {
    Scroll() {
      Row({ space: SpacingConstants.SPACE_ITEM }) {
        ForEach(this.filterOptions, (option: RegistrationFilterOption) => {
          Text(option.label)
            .fontSize(FontConstants.FONT_AUX)
            .fontColor(this.selectedStatus === option.value ? ColorConstants.PRIMARY : ColorConstants.TEXT_SUB)
            .height(SpacingConstants.HEIGHT_FILTER)
            .padding({
              left: SpacingConstants.SPACE_CARD,
              right: SpacingConstants.SPACE_CARD
            })
            .border({
              width: {
                bottom: this.selectedStatus === option.value ? 2 : 0
              },
              color: this.selectedStatus === option.value ? ColorConstants.PRIMARY : Color.Transparent
            })
            .onClick(() => {
              this.selectedStatus = option.value;
            })
        }, (option: RegistrationFilterOption) => option.value)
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
  registrationCard(item: MyRegistrationItem) {
    Column() {
      Row() {
        Text(item.itemName === '' ? '未知项目' : item.itemName)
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

      Row() {
        Text('赛事')
          .fontSize(FontConstants.FONT_AUX)
          .fontColor(ColorConstants.TEXT_WEAK)
        Text(item.eventName === '' ? '未知赛事' : item.eventName)
          .fontSize(FontConstants.FONT_AUX)
          .fontColor(ColorConstants.TEXT_SUB)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .margin({ left: SpacingConstants.SPACE_ITEM })
          .layoutWeight(1)
      }
      .width('100%')
      .margin({ top: SpacingConstants.SPACE_ITEM })

      if (item.teamName !== '') {
        Row() {
          Text('队伍')
            .fontSize(FontConstants.FONT_AUX)
            .fontColor(ColorConstants.TEXT_WEAK)
          Text(item.teamName)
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

      if (item.createdAt !== '') {
        Text(`报名时间 ${item.createdAt}`)
          .fontSize(FontConstants.FONT_SMALL)
          .fontColor(ColorConstants.TEXT_WEAK)
          .width('100%')
          .margin({ top: SpacingConstants.SPACE_ITEM })
      }

      if (item.status === Registration.STATUS_REJECTED && item.rejectReason !== '') {
        Row() {
          Text('驳回原因')
            .fontSize(FontConstants.FONT_AUX)
            .fontColor(ColorConstants.DANGER)
          Text(item.rejectReason)
            .fontSize(FontConstants.FONT_AUX)
            .fontColor(ColorConstants.DANGER)
            .maxLines(3)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .margin({ left: SpacingConstants.SPACE_ITEM })
            .layoutWeight(1)
        }
        .width('100%')
        .margin({ top: SpacingConstants.SPACE_ITEM })
        .padding(SpacingConstants.SPACE_ITEM)
        .backgroundColor(ColorConstants.BG_PAGE)
        .borderRadius(SpacingConstants.RADIUS_BUTTON)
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
  emptyRegistrationState(message: string, description: string) {
    Column({ space: SpacingConstants.SPACE_ITEM }) {
      Image($r('app.media.nav_my_events'))
        .width(40)
        .height(40)
        .opacity(0.72)

      Text(message)
        .fontSize(FontConstants.FONT_BODY)
        .fontColor(ColorConstants.TEXT_SUB)

      Text(description)
        .fontSize(FontConstants.FONT_AUX)
        .fontColor(ColorConstants.TEXT_WEAK)
        .textAlign(TextAlign.Center)
  }
  .width('100%')
  .padding({ top: SpacingConstants.SPACE_GROUP, bottom: SpacingConstants.SPACE_GROUP })
  .layoutWeight(1)
  }

  build() {
    Column() {
      Row() {
        Text('我的赛事')
          .fontSize(FontConstants.FONT_TITLE_LARGE)
          .fontWeight(FontWeight.Bold)
          .fontColor(ColorConstants.TEXT_MAIN)
      }
      .width('100%')
      .padding({
        left: SpacingConstants.SPACE_PAGE,
        right: SpacingConstants.SPACE_PAGE,
        top: SpacingConstants.SPACE_GROUP,
        bottom: SpacingConstants.SPACE_CARD
      })

      this.statusFilterBar()

      if (this.isLoading) {
        LoadingView({ text: '加载中…' })
          .layoutWeight(1)
      } else if (this.loadError) {
        EmptyState({
          message: '加载失败',
          description: '报名数据读取异常，请重试',
          actionText: '重试',
          onAction: (): void => {
            this.loadMyRegistrations();
          }
        })
          .layoutWeight(1)
      } else if (this.getFilteredRegistrations().length === 0) {
        this.emptyRegistrationState(
          this.registrations.length === 0 ? '暂无报名记录' : '暂无该状态的报名',
          this.registrations.length === 0 ? '前往赛事详情页报名心仪的项目吧' : '可以切换状态查看其他报名'
  )
      } else if (this.isWide) {
        Scroll() {
          GridRow({
            columns: 2,
            gutter: { x: SpacingConstants.SPACE_CARD, y: SpacingConstants.SPACE_CARD }
          }) {
            ForEach(this.getFilteredRegistrations(), (item: MyRegistrationItem) => {
              GridCol({ span: 1 }) {
                this.registrationCard(item)
              }
            }, (item: MyRegistrationItem) => `${this.listVersion}_${item.registrationId}`)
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
          ForEach(this.getFilteredRegistrations(), (item: MyRegistrationItem) => {
            ListItem() {
              this.registrationCard(item)
            }
          }, (item: MyRegistrationItem) => `${this.listVersion}_${item.registrationId}`)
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
}
