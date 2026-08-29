import { common } from '@kit.AbilityKit';
import { EmptyState } from '../common/components/EmptyState';
import { LoadingView } from '../common/components/LoadingView';
import { ColorConstants } from '../common/theme/ColorConstants';
import { FontConstants } from '../common/theme/FontConstants';
import { SpacingConstants } from '../common/theme/SpacingConstants';
import { MotionConstants } from '../common/theme/MotionConstants';
import { Logger } from '../common/utils/Logger';
import { BreakpointSystem } from '../common/utils/BreakpointSystem';
import { EventDisplayUtil } from '../common/utils/EventDisplayUtil';
import { Event } from '../model/Event';
import { EventService } from '../service/EventService';

const EVENTS_TAG: string = 'EventsPage';

interface EventFilterOption {
  label: string;
  value: string;
}

/**
 * 赛事 Tab 页面：状态筛选 + 赛事卡片列表（参考美团/携程列表模式）。
 * 数据来自 EventService.getEventList，空数据显示 EmptyState。
 */
@Component
export struct EventsPage {
  /** 首页容器在每次页面显示时 +1，用于返回后刷新列表 */
  @Prop @Watch('onRefreshVersionChange') refreshVersion: number = 0;
  @State eventList: Array<Event> = [];
  @State isLoading: boolean = true;
  @State loadError: boolean = false;
  @State selectedStatus: string = '';
  @State listVersion: number = 0;
  @State isWide: boolean = false;
  private breakpointSystem: BreakpointSystem = new BreakpointSystem();

  private readonly filterOptions: Array<EventFilterOption> = [
    { label: '全部', value: '' },
    { label: '报名中', value: Event.STATUS_REGISTERING },
    { label: '未开始', value: Event.STATUS_NOT_STARTED },
    { label: '已截止', value: Event.STATUS_CLOSED },
    { label: '进行中', value: Event.STATUS_ONGOING },
    { label: '已结束', value: Event.STATUS_FINISHED }
  ];

  aboutToAppear(): void {
    this.loadEvents();
    const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
    this.breakpointSystem.register(context, (breakpoint: string): void => {
      this.isWide = this.breakpointSystem.isWideForLayout();
    });
  }

  aboutToDisappear(): void {
    this.breakpointSystem.unregister();
  }

  private onRefreshVersionChange(): void {
    this.loadEvents();
  }

  private async loadEvents(): Promise<void> {
    this.isLoading = true;
    this.loadError = false;
    try {
      const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      this.eventList = await EventService.getEventList(context);
      this.listVersion++;
    } catch (err) {
      Logger.error(EVENTS_TAG, `Load events failed: ${JSON.stringify(err)}`);
      this.loadError = true;
    } finally {
      this.isLoading = false;
    }
  }

  private getFilteredEvents(): Array<Event> {
    if (this.selectedStatus === '') {
      return this.eventList;
    }
    return this.eventList.filter((event: Event): boolean => event.status === this.selectedStatus);
  }

  private selectStatus(value: string): void {
    this.selectedStatus = value;
  }

  private openEventDetail(eventId: number): void {
    this.getUIContext().getRouter().pushUrl({
      url: 'pages/EventDetailPage',
      params: { eventId: eventId }
    });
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
  statusFilterBar() {
    Scroll() {
      Row({ space: SpacingConstants.SPACE_ITEM }) {
        ForEach(this.filterOptions, (option: EventFilterOption) => {
          Text(option.label)
            .fontSize(FontConstants.FONT_AUX)
          .fontColor(this.selectedStatus === option.value ? ColorConstants.PRIMARY : ColorConstants.TEXT_SUB)
          .height(SpacingConstants.HEIGHT_FILTER)
            .padding({
              left: SpacingConstants.SPACE_CARD,
              right: SpacingConstants.SPACE_CARD
            })
            .backgroundColor(this.selectedStatus === option.value ? ColorConstants.BG_SECONDARY : Color.Transparent)
            .borderRadius(SpacingConstants.RADIUS_CONTROL)
            .onClick(() => {
              this.selectStatus(option.value);
            })
        }, (option: EventFilterOption) => option.value)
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
  eventCard(event: Event) {
    Column() {
      Text(event.name)
        .fontSize(FontConstants.FONT_CARD_TITLE)
        .fontWeight(FontWeight.Medium)
        .fontColor(ColorConstants.TEXT_MAIN)
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')

      Row() {
        Text(EventDisplayUtil.getStatusLabel(event.status))
          .fontSize(FontConstants.FONT_SMALL)
          .fontColor(EventDisplayUtil.getStatusColor(event.status))
          .height(SpacingConstants.HEIGHT_TAG)
          .padding({
            left: SpacingConstants.SPACE_ITEM,
            right: SpacingConstants.SPACE_ITEM
          })
          .backgroundColor(ColorConstants.BG_SECONDARY)
          .borderRadius(SpacingConstants.RADIUS_CONTROL)
        Blank()
        Text('去报名 ›')
          .fontSize(FontConstants.FONT_AUX)
          .fontColor(ColorConstants.PRIMARY)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      .margin({ top: SpacingConstants.SPACE_ITEM })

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

    }
    .width('100%')
    .padding(SpacingConstants.SPACE_CARD_PADDING)
    .backgroundColor(ColorConstants.BG_CARD)
    .borderRadius(SpacingConstants.RADIUS_CARD)
    .animation({ duration: MotionConstants.PAGE, curve: Curve.EaseOut })
    .onClick(() => {
      this.openEventDetail(event.id);
    })
  }

  build() {
    Column() {
      Row() {
        Text('赛事')
          .fontSize(FontConstants.FONT_PAGE_LARGE)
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
          description: '赛事数据读取异常，请重试',
          actionText: '重试',
          onAction: (): void => {
            this.loadEvents();
          }
        })
          .layoutWeight(1)
      } else if (this.getFilteredEvents().length === 0) {
        EmptyState({
          message: this.eventList.length === 0 ? '暂无赛事' : '暂无该状态的赛事',
          description: this.eventList.length === 0 ? '管理员发布赛事后会展示在这里' : '可以切换到其他状态查看'
        })
          .layoutWeight(1)
      } else if (this.isWide) {
        Scroll() {
          GridRow({
            columns: 2,
            gutter: { x: SpacingConstants.SPACE_CARD, y: SpacingConstants.SPACE_CARD }
          }) {
            ForEach(this.getFilteredEvents(), (event: Event) => {
              GridCol({ span: 1 }) {
                this.eventCard(event)
              }
            }, (event: Event) => `${this.listVersion}_${event.id}`)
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
          ForEach(this.getFilteredEvents(), (event: Event) => {
            ListItem() {
              this.eventCard(event)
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
          bottom: SpacingConstants.SPACE_CARD
        })
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(ColorConstants.BG_PAGE)
  }
}
