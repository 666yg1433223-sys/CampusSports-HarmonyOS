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
import { User } from '../model/User';
import { AuthService } from '../service/AuthService';
import { EventService } from '../service/EventService';
import { ExportResult, ExportService } from '../service/ExportService';

const EXPORT_PAGE_TAG: string = 'ExportPage';

/**
 * 成绩导出页（仅管理员）：选择赛事 → 导出成绩表（项目/参赛队伍/名次/比分结果）到应用文档目录；
 * 无比赛结果时提示“暂无成绩可导出”。
 */
@Entry
@Component
struct ExportPage {
  @State events: Array<Event> = [];
  @State selectedEventId: number = 0;
  @State isBusy: boolean = false;
  @State resultText: string = '';
  @State hasPermission: boolean = false;
  @State isCheckingPermission: boolean = true;
  @State isLoading: boolean = false;
  @State isWide: boolean = false;
  private breakpointSystem: BreakpointSystem = new BreakpointSystem();

  aboutToAppear(): void {
    this.checkPermission();
    const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
    this.breakpointSystem.register(context, (breakpoint: string): void => {
      this.isWide = this.breakpointSystem.isWideForLayout();
    });
  }

  aboutToDisappear(): void {
    this.breakpointSystem.unregister();
  }

  private async checkPermission(): Promise<void> {
    try {
      const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const user = await AuthService.getCurrentUser(context);
      this.hasPermission = user !== null && user.role === User.ROLE_ADMIN;
      if (this.hasPermission) {
        await this.loadEvents();
      }
    } catch (err) {
      Logger.error(EXPORT_PAGE_TAG, `Check permission failed: ${JSON.stringify(err)}`);
      this.hasPermission = false;
    } finally {
      this.isCheckingPermission = false;
    }
  }

  private async loadEvents(): Promise<void> {
    this.isLoading = true;
    try {
      const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      this.events = await EventService.getEventList(context);
      if (this.selectedEventId === 0 && this.events.length > 0) {
        this.selectedEventId = this.events[0].id;
      }
    } catch (err) {
      Logger.error(EXPORT_PAGE_TAG, `Load events failed: ${JSON.stringify(err)}`);
      this.getUIContext().getPromptAction().showToast({ message: '赛事列表加载失败' });
    } finally {
      this.isLoading = false;
    }
  }

  private getSelectedEvent(): Event | null {
    for (const event of this.events) {
      if (event.id === this.selectedEventId) {
        return event;
      }
    }
    return null;
  }

  private getSelectedEventName(): string {
    const event: Event | null = this.getSelectedEvent();
    return event === null ? '' : event.name;
  }

  private getSelectedEventStatus(): string {
    const event: Event | null = this.getSelectedEvent();
    return event === null ? '' : event.status;
  }

  private async handleExport(): Promise<void> {
    if (this.isBusy || this.selectedEventId === 0) {
      return;
    }
    this.isBusy = true;
    this.resultText = '';
    try {
      const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const result: ExportResult = await ExportService.exportEventResults(context, this.selectedEventId);
      this.resultText = result.success ? `已保存：${result.filePath}` : result.message;
      this.getUIContext().getPromptAction().showToast({ message: result.message });
    } catch (err) {
      Logger.error(EXPORT_PAGE_TAG, `Export failed: ${JSON.stringify(err)}`);
      this.resultText = '导出失败，请稍后重试';
    } finally {
      this.isBusy = false;
    }
  }

  private goBack(): void {
    this.getUIContext().getRouter().back();
  }

  @Builder
  header() {
    Row() {
      Text('返回')
        .fontSize(FontConstants.FONT_BODY)
        .fontColor(ColorConstants.TEXT_SUB)
        .padding({
          left: SpacingConstants.SPACE_PAGE,
          right: SpacingConstants.SPACE_ITEM
        })
        .onClick(() => {
          this.goBack();
        })

      Text('成绩导出')
        .fontSize(FontConstants.FONT_TITLE)
        .fontWeight(FontWeight.Medium)
        .fontColor(ColorConstants.TEXT_MAIN)

      Blank()
    }
    .width('100%')
    .padding({
      top: SpacingConstants.SPACE_CARD,
      bottom: SpacingConstants.SPACE_CARD
    })
    .backgroundColor(ColorConstants.BG_CARD)
  }

  @Builder
  eventChip(event: Event) {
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
      .constraintSize({ maxWidth: 320 })
      .maxLines(1)
      .textOverflow({ overflow: TextOverflow.Ellipsis })
      .onClick(() => {
        this.selectedEventId = event.id;
        this.resultText = '';
      })
  }

  build() {
    Column() {
      this.header()

      if (this.isCheckingPermission) {
        LoadingView({ text: '校验权限中…' })
          .layoutWeight(1)
      } else if (!this.hasPermission) {
        EmptyState({
          message: '无权限访问',
          description: '成绩导出入口仅管理员可用',
          actionText: '返回',
          onAction: (): void => {
            this.goBack();
          }
        })
          .layoutWeight(1)
      } else {
        Column({ space: SpacingConstants.SPACE_CARD }) {
          Column({ space: SpacingConstants.SPACE_ITEM }) {
            Text('选择赛事')
              .fontSize(FontConstants.FONT_CARD_TITLE)
              .fontWeight(FontWeight.Medium)
              .fontColor(ColorConstants.TEXT_MAIN)
              .width('100%')

            if (this.isLoading) {
              LoadingView({ text: '加载中…' })
                .width('100%')
            } else if (this.events.length === 0) {
              Text('暂无赛事')
                .fontSize(FontConstants.FONT_AUX)
                .fontColor(ColorConstants.TEXT_WEAK)
                .width('100%')
            } else {
              Scroll() {
                Row({ space: SpacingConstants.SPACE_ITEM }) {
                  ForEach(this.events, (event: Event) => {
                    this.eventChip(event)
                  }, (event: Event) => event.id.toString())
                }
              }
              .scrollable(ScrollDirection.Horizontal)
              .scrollBar(BarState.Off)
              .width('100%')
            }

            if (this.getSelectedEvent() !== null) {
              Row() {
                Text(`当前赛事：${this.getSelectedEventName()}`)
                  .fontSize(FontConstants.FONT_AUX)
                  .fontColor(ColorConstants.TEXT_SUB)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .layoutWeight(1)

                Text(EventDisplayUtil.getStatusLabel(this.getSelectedEventStatus()))
                  .fontSize(FontConstants.FONT_SMALL)
                  .fontColor(EventDisplayUtil.getStatusColor(this.getSelectedEventStatus()))
              }
              .width('100%')
            }
          }
          .width('100%')
          .padding(SpacingConstants.SPACE_CARD_PADDING)
          .backgroundColor(ColorConstants.BG_CARD)
          .borderRadius(SpacingConstants.RADIUS_CARD)

          Column({ space: SpacingConstants.SPACE_ITEM }) {
            Text('导出说明')
              .fontSize(FontConstants.FONT_CARD_TITLE)
              .fontWeight(FontWeight.Medium)
              .fontColor(ColorConstants.TEXT_MAIN)
              .width('100%')

            Text('导出指定赛事的成绩表（项目、参赛队伍/姓名、名次、比分/结果），' +
              '保存为 CSV 文件到应用文档目录（documents/exports）；仅已结束且录入比分的赛事可导出。')
              .fontSize(FontConstants.FONT_AUX)
              .fontColor(ColorConstants.TEXT_SUB)
              .width('100%')

            Button(this.isBusy ? '导出中…' : '导出成绩表')
              .width('100%')
              .height(SpacingConstants.HEIGHT_BUTTON)
              .fontSize(FontConstants.FONT_BODY)
              .fontWeight(FontWeight.Medium)
              .fontColor(ColorConstants.TEXT_ON_PRIMARY)
              .backgroundColor(this.isBusy ? ColorConstants.TEXT_WEAK : ColorConstants.PRIMARY)
              .borderRadius(SpacingConstants.RADIUS_CAPSULE)
              .enabled(!this.isBusy && this.selectedEventId !== 0)
              .margin({ top: SpacingConstants.SPACE_CARD })
              .onClick(() => {
                this.handleExport();
              })
          }
          .width('100%')
          .padding(SpacingConstants.SPACE_CARD_PADDING)
          .backgroundColor(ColorConstants.BG_CARD)
          .borderRadius(SpacingConstants.RADIUS_CARD)

          if (this.resultText !== '') {
            Text(this.resultText)
              .fontSize(FontConstants.FONT_AUX)
              .fontColor(ColorConstants.TEXT_SUB)
              .width('100%')
              .padding(SpacingConstants.SPACE_CARD_PADDING)
              .backgroundColor(ColorConstants.BG_CARD)
              .borderRadius(SpacingConstants.RADIUS_CARD)
          }
        }
        .width('100%')
        .constraintSize({ maxWidth: this.isWide ? 720 : 10000 })
        .alignSelf(ItemAlign.Center)
        .padding({
          left: SpacingConstants.SPACE_PAGE,
          right: SpacingConstants.SPACE_PAGE,
          top: SpacingConstants.SPACE_CARD
        })
        .layoutWeight(1)
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(ColorConstants.BG_PAGE)
  }
}
