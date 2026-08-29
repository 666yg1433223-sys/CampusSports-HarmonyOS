import { common } from '@kit.AbilityKit';
import { ColorConstants } from '../common/theme/ColorConstants';
import { FontConstants } from '../common/theme/FontConstants';
import { SpacingConstants } from '../common/theme/SpacingConstants';
import { EmptyState } from '../common/components/EmptyState';
import { LoadingView } from '../common/components/LoadingView';
import { Logger } from '../common/utils/Logger';
import { BreakpointSystem } from '../common/utils/BreakpointSystem';
import { Event } from '../model/Event';
import {
  EventDetailStat,
  EventStatusStat,
  ItemDistributionItem,
  ClassDistributionItem,
  StatsService
} from '../service/StatsService';

const STATS_PAGE_TAG: string = 'StatsPage';
const DONUT_SIZE: number = 160;
const DONUT_RADIUS: number = 54;
const DONUT_LINE_WIDTH: number = 22;
const BAR_AREA_HEIGHT: number = 120;

/** 环形图分段：状态值 + 颜色。 */
class DonutSegment {
  public value: number = 0;
  public color: string = '#000000';
}

/** 详情统计单元格：标签 + 展示值。 */
class DetailCell {
  public label: string = '';
  public value: string = '';
}

/**
 * 数据统计页：赛事总览（Canvas 环形图）、单赛事统计、项目分布柱状图。
 * 数据全部来自 StatsService 实时聚合。
 */
@Entry
@Component
struct StatsPage {
  @State events: Array<Event> = [];
  @State selectedEventId: number = 0;
  @State statusStat: EventStatusStat = new EventStatusStat();
  @State detailStat: EventDetailStat = new EventDetailStat();
  @State detailCells: Array<DetailCell> = [];
  @State distribution: Array<ItemDistributionItem> = [];
  @State classDistribution: Array<ClassDistributionItem> = [];
  @State classKeyword: string = '';
  @State isLoading: boolean = true;
  @State hasEvents: boolean = false;

  private canvasSettings: RenderingContextSettings = new RenderingContextSettings(true);
  private canvasCtx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.canvasSettings);
  private canvasReady: boolean = false;
  @State isWide: boolean = false;
  private breakpointSystem: BreakpointSystem = new BreakpointSystem();

  aboutToAppear(): void {
    this.loadData();
    const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
    this.breakpointSystem.register(context, (breakpoint: string): void => {
      this.isWide = this.breakpointSystem.isWideForLayout();
    });
  }

  aboutToDisappear(): void {
    this.breakpointSystem.unregister();
  }

  private async loadData(): Promise<void> {
    const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
    this.isLoading = true;
    try {
      this.statusStat = await StatsService.getEventStatusOverview(context);
      this.events = await StatsService.getEventOptions(context);
      this.hasEvents = this.statusStat.total > 0;
      if (this.events.length > 0 && this.selectedEventId === 0) {
        this.selectedEventId = this.events[0].id;
        await this.loadEventStats(context, this.selectedEventId);
      }
      this.drawDonut();
    } catch (err) {
      Logger.error(STATS_PAGE_TAG, `Load stats failed: ${JSON.stringify(err)}`);
      this.getUIContext().getPromptAction().showToast({ message: '加载失败，请重试' });
    } finally {
      this.isLoading = false;
    }
  }

  private async selectEvent(eventId: number): Promise<void> {
    if (this.selectedEventId === eventId) {
      return;
    }
    this.selectedEventId = eventId;
    const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
    await this.loadEventStats(context, eventId);
  }

  private async loadEventStats(context: common.UIAbilityContext, eventId: number): Promise<void> {
    try {
      this.detailStat = await StatsService.getEventDetailStat(context, eventId, this.classKeyword);
      this.detailCells = this.buildDetailCells(this.detailStat);
      this.distribution = await StatsService.getItemDistribution(context, eventId, this.classKeyword);
      this.classDistribution = await StatsService.getClassDistribution(context, eventId, this.classKeyword);
    } catch (err) {
      Logger.error(STATS_PAGE_TAG, `Load event stats failed: ${JSON.stringify(err)}`);
      this.getUIContext().getPromptAction().showToast({ message: '赛事统计加载失败' });
    }
  }

  private async onClassKeywordChange(value: string): Promise<void> {
    this.classKeyword = value;
    const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
    await this.loadEventStats(context, this.selectedEventId);
  }

  private drawDonut(): void {
    if (!this.canvasReady) {
      return;
    }
    const ctx: CanvasRenderingContext2D = this.canvasCtx;
    const stat: EventStatusStat = this.statusStat;
    ctx.clearRect(0, 0, DONUT_SIZE, DONUT_SIZE);
    ctx.lineWidth = DONUT_LINE_WIDTH;
    ctx.strokeStyle = '#EBEDF0';
    ctx.beginPath();
    ctx.arc(DONUT_SIZE / 2, DONUT_SIZE / 2, DONUT_RADIUS, 0, Math.PI * 2);
    ctx.stroke();
    if (stat.total === 0) {
      return;
    }
    const segments: Array<DonutSegment> = [
      this.buildSegment(stat.registering, '#2E6BE6'),
      this.buildSegment(stat.closed, '#F5A623'),
      this.buildSegment(stat.ongoing, '#07C160'),
      this.buildSegment(stat.finished, '#999999')
    ];
    let startAngle: number = -Math.PI / 2;
    for (const segment of segments) {
      if (segment.value <= 0) {
        continue;
      }
      const sweep: number = segment.value / stat.total * Math.PI * 2;
      ctx.strokeStyle = segment.color;
      ctx.beginPath();
      ctx.arc(DONUT_SIZE / 2, DONUT_SIZE / 2, DONUT_RADIUS, startAngle, startAngle + sweep);
      ctx.stroke();
      startAngle += sweep;
    }
  }

  private buildSegment(value: number, color: string): DonutSegment {
    const segment: DonutSegment = new DonutSegment();
    segment.value = value;
    segment.color = color;
    return segment;
  }

  private getBarHeight(count: number): number {
    let maxCount: number = 0;
    for (const item of this.distribution) {
      if (item.count > maxCount) {
        maxCount = item.count;
      }
    }
    if (maxCount <= 0) {
      return 8;
    }
    return Math.max(8, Math.round(count / maxCount * BAR_AREA_HEIGHT));
  }

  private hasDistributionData(): boolean {
    return this.distribution.some((item: ItemDistributionItem): boolean => item.count > 0);
  }

  private getBarColor(index: number): ResourceColor {
    const colors: Array<ResourceColor> = [
      ColorConstants.PRIMARY,
      ColorConstants.SUCCESS,
      ColorConstants.WARNING,
      ColorConstants.DANGER
    ];
    return colors[index % colors.length];
  }

  private buildDetailCells(stat: EventDetailStat): Array<DetailCell> {
    const cells: Array<DetailCell> = [];
    cells.push(this.buildDetailCell('报名人数', `${stat.registrationCount}`));
    cells.push(this.buildDetailCell('团队数', `${stat.teamCount}`));
    cells.push(this.buildDetailCell('待审核', `${stat.pendingCount}`));
    cells.push(this.buildDetailCell('已通过', `${stat.approvedCount}`));
    cells.push(this.buildDetailCell('已驳回', `${stat.rejectedCount}`));
    cells.push(this.buildDetailCell('已完赛/总场次',
      `${stat.finishedMatchCount}/${stat.totalMatchCount}`));
    return cells;
  }

  private buildDetailCell(label: string, value: string): DetailCell {
    const cell: DetailCell = new DetailCell();
    cell.label = label;
    cell.value = value;
    return cell;
  }

  build() {
    Column() {
      Row() {
        Text('‹')
          .fontSize(FontConstants.FONT_TITLE_LARGE)
          .fontColor(ColorConstants.TEXT_MAIN)
          .width(44)
          .onClick(() => {
            this.getUIContext().getRouter().back();
          })
        Text('数据统计')
          .fontSize(FontConstants.FONT_TITLE_LARGE)
          .fontWeight(FontWeight.Bold)
          .fontColor(ColorConstants.TEXT_MAIN)
      }
      .width('100%')
      .height(64)
      .padding({ left: SpacingConstants.SPACE_PAGE, right: SpacingConstants.SPACE_PAGE })
      .alignItems(VerticalAlign.Center)
      .backgroundColor(ColorConstants.BG_PAGE)

      if (this.isLoading) {
        LoadingView()
          .margin({ top: SpacingConstants.SPACE_GROUP * 4 })
      } else if (!this.hasEvents) {
        EmptyState({
          message: '暂无赛事数据',
          description: '管理员发布赛事后，这里会展示实时统计'
        })
        .margin({ top: SpacingConstants.SPACE_GROUP * 4 })
      } else {
        Scroll() {
          Column({ space: SpacingConstants.SPACE_CARD }) {
            if (this.isWide) {
              GridRow({
                columns: 2,
                gutter: { x: SpacingConstants.SPACE_CARD, y: SpacingConstants.SPACE_CARD }
              }) {
                GridCol({ span: 2 }) {
                  this.overviewCard()
                }
                GridCol({ span: 2 }) {
                  this.eventSelectorCard()
                }
                GridCol({ span: 2 }) {
                  this.detailCard()
                }
                GridCol({ span: 1 }) {
                  this.distributionCard()
                }
                GridCol({ span: 2 }) {
                  this.classDistributionCard()
                }
              }
              .width('100%')
            } else {
              this.overviewCard()
              this.eventSelectorCard()
              this.detailCard()
              this.distributionCard()
              this.classDistributionCard()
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
        .width('100%')
        .height('100%')
        .align(Alignment.TopStart)
        .scrollBar(BarState.Off)
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(ColorConstants.BG_PAGE)
  }

  @Builder
  overviewCard() {
    Column({ space: SpacingConstants.SPACE_ITEM }) {
      Text('赛事总览')
        .fontSize(FontConstants.FONT_CARD_TITLE)
        .fontWeight(FontWeight.Bold)
        .fontColor(ColorConstants.TEXT_MAIN)

      Row({ space: SpacingConstants.SPACE_GROUP }) {
        Canvas(this.canvasCtx)
          .width(DONUT_SIZE)
          .height(DONUT_SIZE)
          .onReady(() => {
            this.canvasReady = true;
            this.drawDonut();
          })

        Column({ space: SpacingConstants.SPACE_ITEM }) {
          this.legendItem('报名中', this.statusStat.registering, ColorConstants.PRIMARY)
          this.legendItem('已截止', this.statusStat.closed, ColorConstants.WARNING)
          this.legendItem('进行中', this.statusStat.ongoing, ColorConstants.SUCCESS)
          this.legendItem('已结束', this.statusStat.finished, '#999999')
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .padding(SpacingConstants.SPACE_CARD_PADDING)
    .backgroundColor(ColorConstants.BG_CARD)
    .borderRadius(SpacingConstants.RADIUS_CARD)
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  legendItem(label: string, count: number, color: ResourceColor) {
    Row({ space: SpacingConstants.SPACE_ITEM }) {
      Circle()
        .width(10)
        .height(10)
        .fill(color)
      Text(`${label} ${count}`)
        .fontSize(FontConstants.FONT_AUX)
        .fontColor(ColorConstants.TEXT_SUB)
    }
  }

  @Builder
  eventSelectorCard() {
    Column({ space: SpacingConstants.SPACE_ITEM }) {
      Text('选择赛事')
        .fontSize(FontConstants.FONT_CARD_TITLE)
        .fontWeight(FontWeight.Bold)
        .fontColor(ColorConstants.TEXT_MAIN)

      Scroll() {
        Row({ space: SpacingConstants.SPACE_ITEM }) {
          ForEach(this.events, (event: Event) => {
            Text(event.name)
              .fontSize(FontConstants.FONT_AUX)
              .fontColor(this.selectedEventId === event.id ? ColorConstants.TEXT_ON_PRIMARY : ColorConstants.TEXT_SUB)
              .height(SpacingConstants.HEIGHT_FILTER)
              .padding({
                left: SpacingConstants.SPACE_CARD,
                right: SpacingConstants.SPACE_CARD
              })
              .backgroundColor(this.selectedEventId === event.id ? ColorConstants.PRIMARY : ColorConstants.BG_CARD)
              .border({
                width: SpacingConstants.LINE_WIDTH,
                color: this.selectedEventId === event.id ? ColorConstants.PRIMARY : ColorConstants.LINE
              })
              .borderRadius(SpacingConstants.RADIUS_BUTTON)
              .maxLines(1)
              .onClick(() => {
                this.selectEvent(event.id);
              })
          }, (event: Event) => `${event.id}`)
        }
      }
      .width('100%')
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
    }
    .width('100%')
    .padding(SpacingConstants.SPACE_CARD_PADDING)
    .backgroundColor(ColorConstants.BG_SECONDARY)
    .borderRadius(SpacingConstants.RADIUS_CARD)
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  detailCard() {
    Column({ space: SpacingConstants.SPACE_ITEM }) {
      Text('单赛事统计')
        .fontSize(FontConstants.FONT_CARD_TITLE)
        .fontWeight(FontWeight.Bold)
        .fontColor(ColorConstants.TEXT_MAIN)

      TextInput({ placeholder: '筛选班级（如 体教2301班）', text: this.classKeyword })
        .type(InputType.Normal)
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
        .padding({
          left: SpacingConstants.SPACE_CARD_PADDING,
          right: SpacingConstants.SPACE_CARD_PADDING
        })
        .width('100%')
        .onChange((value: string) => {
          this.onClassKeywordChange(value);
        })

      Row() {
        ForEach(this.detailCells.filter((cell: DetailCell): boolean =>
          cell.label === '报名人数' || cell.label === '团队数' || cell.label === '待审核'), (cell: DetailCell) => {
          this.detailCell(cell.label, cell.value)
        }, (cell: DetailCell) => `${cell.label}_${cell.value}`)
      }
      .width('100%')

      Row() {
        ForEach(this.detailCells.filter((cell: DetailCell): boolean =>
          cell.label === '已通过' || cell.label === '已驳回' || cell.label === '已完赛/总场次'),
        (cell: DetailCell) => {
          this.detailCell(cell.label, cell.value)
        }, (cell: DetailCell) => `${cell.label}_${cell.value}`)
      }
      .width('100%')
    }
    .width('100%')
    .padding(SpacingConstants.SPACE_CARD_PADDING)
    .backgroundColor(ColorConstants.BG_CARD)
    .borderRadius(SpacingConstants.RADIUS_CARD)
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  classDistributionCard() {
    Column({ space: SpacingConstants.SPACE_ITEM }) {
      Text('班级分布')
        .fontSize(FontConstants.FONT_CARD_TITLE)
        .fontWeight(FontWeight.Bold)
        .fontColor(ColorConstants.TEXT_MAIN)

      if (this.classDistribution.length === 0) {
        Text('暂无班级数据，请先在“我的-个人资料”完善班级信息')
          .fontSize(FontConstants.FONT_AUX)
          .fontColor(ColorConstants.TEXT_WEAK)
          .width('100%')
      } else {
        ForEach(this.classDistribution, (item: ClassDistributionItem, index: number) => {
          Row({ space: SpacingConstants.SPACE_ITEM }) {
            Text(item.className)
              .fontSize(FontConstants.FONT_BODY)
              .fontColor(ColorConstants.TEXT_MAIN)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)

            Row({ space: SpacingConstants.SPACE_ITEM }) {
              Column()
                .width(Math.min(360, Math.max(8, item.count * 18)))
                .height(14)
                .backgroundColor(this.getBarColor(index))
                .borderRadius(SpacingConstants.RADIUS_BUTTON)

              Text(`${item.count} 人`)
                .fontSize(FontConstants.FONT_AUX)
                .fontColor(ColorConstants.TEXT_SUB)
            }
          }
          .width('100%')
          .height(SpacingConstants.HEIGHT_FILTER)
        }, (item: ClassDistributionItem) => `${item.className}_${item.count}`)
      }
    }
    .width('100%')
    .padding(SpacingConstants.SPACE_CARD_PADDING)
    .backgroundColor(ColorConstants.BG_CARD)
    .borderRadius(SpacingConstants.RADIUS_CARD)
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  detailCell(label: string, value: number | string) {
    Column({ space: SpacingConstants.SPACE_ITEM / 2 }) {
      Text(`${value}`)
        .fontSize(FontConstants.FONT_TITLE)
        .fontWeight(FontWeight.Bold)
        .fontColor(ColorConstants.PRIMARY)
      Text(label)
        .fontSize(FontConstants.FONT_SMALL)
        .fontColor(ColorConstants.TEXT_WEAK)
    }
    .layoutWeight(1)
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  distributionCard() {
    Column({ space: SpacingConstants.SPACE_ITEM }) {
      Text('项目分布')
        .fontSize(FontConstants.FONT_CARD_TITLE)
        .fontWeight(FontWeight.Bold)
        .fontColor(ColorConstants.TEXT_MAIN)

      if (this.distribution.length === 0) {
        EmptyState({
          message: '该赛事暂无项目',
          description: '请先在赛事管理中配置比赛项目'
        })
        .margin({ top: SpacingConstants.SPACE_ITEM })
      } else if (!this.hasDistributionData()) {
        EmptyState({
          message: '暂无报名数据',
          description: '学生报名后这里会展示各项目报名人数'
        })
        .margin({ top: SpacingConstants.SPACE_ITEM })
      } else {
        Row({ space: SpacingConstants.SPACE_ITEM }) {
          ForEach(this.distribution, (item: ItemDistributionItem, index: number) => {
            Column({ space: SpacingConstants.SPACE_ITEM / 2 }) {
              Text(`${item.count}`)
                .fontSize(FontConstants.FONT_AUX)
                .fontColor(ColorConstants.TEXT_MAIN)
              Column()
                .width(26)
                .height(this.getBarHeight(item.count))
                .backgroundColor(this.getBarColor(index))
                .borderRadius(SpacingConstants.RADIUS_BUTTON)
              Text(item.itemName)
                .fontSize(FontConstants.FONT_SMALL)
                .fontColor(ColorConstants.TEXT_SUB)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            }
            .layoutWeight(1)
            .justifyContent(FlexAlign.End)
            .alignItems(HorizontalAlign.Center)
          }, (item: ItemDistributionItem, index: number) => `${index}_${item.itemName}`)
        }
        .width('100%')
        .height(BAR_AREA_HEIGHT + 48)
        .alignItems(VerticalAlign.Bottom)
      }
    }
    .width('100%')
    .padding(SpacingConstants.SPACE_CARD_PADDING)
    .backgroundColor(ColorConstants.BG_CARD)
    .borderRadius(SpacingConstants.RADIUS_CARD)
    .alignItems(HorizontalAlign.Start)
  }
}
