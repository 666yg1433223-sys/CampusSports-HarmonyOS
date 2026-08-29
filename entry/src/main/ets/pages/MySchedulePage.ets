import { common } from '@kit.AbilityKit';
import { EmptyState } from '../common/components/EmptyState';
import { LoadingView } from '../common/components/LoadingView';
import { ColorConstants } from '../common/theme/ColorConstants';
import { FontConstants } from '../common/theme/FontConstants';
import { SpacingConstants } from '../common/theme/SpacingConstants';
import { Logger } from '../common/utils/Logger';
import { BreakpointSystem } from '../common/utils/BreakpointSystem';
import { User } from '../model/User';
import { Schedule } from '../model/Schedule';
import { AuthService } from '../service/AuthService';
import { MyScheduledMatch, RegistrationService } from '../service/RegistrationService';

const MY_SCHEDULE_TAG: string = 'MySchedulePage';

/** 按日期分组的“我的赛程”视图。 */
class MyScheduleDateGroup {
  public date: string = '';
  public matches: Array<MyScheduledMatch> = [];
}

/**
 * 我的赛程日历：按日期分组展示当前学生已报名且已排期的比赛
 * （比赛时间、场地、对阵双方、比赛状态），点击跳转赛事详情页。
 * 只读展示；沿用现有规则：学生端赛程/比分须管理员“开始比赛”后才显示内容。
 */
@Entry
@Component
struct MySchedulePage {
  @State matchList: Array<MyScheduledMatch> = [];
  @State isLoading: boolean = true;
  @State loadError: boolean = false;
  @State hasPermission: boolean = false;
  @State isCheckingPermission: boolean = true;
  @State listVersion: number = 0;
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
      this.hasPermission = user !== null && user.role === User.ROLE_STUDENT;
      if (this.hasPermission) {
        await this.loadMatches();
      }
    } catch (err) {
      Logger.error(MY_SCHEDULE_TAG, `Check permission failed: ${JSON.stringify(err)}`);
      this.hasPermission = false;
    } finally {
      this.isCheckingPermission = false;
    }
  }

  private async loadMatches(): Promise<void> {
    this.isLoading = true;
    this.loadError = false;
    try {
      const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const user = await AuthService.getCurrentUser(context);
      this.matchList = await RegistrationService.getMyScheduledMatches(context, user === null ? 0 : user.id);
      this.listVersion++;
    } catch (err) {
      Logger.error(MY_SCHEDULE_TAG, `Load my schedule failed: ${JSON.stringify(err)}`);
      this.loadError = true;
      this.getUIContext().getPromptAction().showToast({ message: '加载失败，请重试' });
    } finally {
      this.isLoading = false;
    }
  }

  private goBack(): void {
    this.getUIContext().getRouter().back();
  }

  private openEventDetail(eventId: number): void {
    this.getUIContext().getRouter().pushUrl({
      url: 'pages/EventDetailPage',
      params: { eventId: eventId }
    });
  }

  private buildGroups(): Array<MyScheduleDateGroup> {
    const groups: Array<MyScheduleDateGroup> = [];
    for (const match of this.matchList) {
      const date: string = match.matchTime.length >= 10 ? match.matchTime.substring(0, 10) : match.matchTime;
      let group: MyScheduleDateGroup | undefined =
        groups.find((item: MyScheduleDateGroup): boolean => item.date === date);
      if (group === undefined) {
        group = new MyScheduleDateGroup();
        group.date = date;
        groups.push(group);
      }
      group.matches.push(match);
    }
    return groups;
  }

  private getMatchTimeText(matchTime: string): string {
    return matchTime.length >= 16 ? matchTime.substring(11, 16) : matchTime;
  }

  private getStatusLabel(status: string): string {
    if (status === Schedule.STATUS_FINISHED) {
      return '已完赛';
    }
    if (status === Schedule.STATUS_SCHEDULED) {
      return '已排期';
    }
    return '未排期';
  }

  private getStatusColor(status: string): ResourceColor {
    if (status === Schedule.STATUS_FINISHED) {
      return ColorConstants.SUCCESS;
    }
    if (status === Schedule.STATUS_SCHEDULED) {
      return ColorConstants.TEXT_SUB;
    }
    return ColorConstants.WARNING;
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

      Text('我的赛程')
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
  matchRow(match: MyScheduledMatch) {
    Column({ space: SpacingConstants.SPACE_ITEM }) {
      Row() {
        Text(match.eventItemName)
          .fontSize(FontConstants.FONT_AUX)
          .fontWeight(FontWeight.Medium)
          .fontColor(ColorConstants.PRIMARY)
          .layoutWeight(1)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })

        Text(match.eventName)
          .fontSize(FontConstants.FONT_AUX)
          .fontColor(ColorConstants.TEXT_SUB)
          .layoutWeight(1)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .width('100%')

      Row() {
        Text(`${match.teamAName} vs ${match.teamBName}`)
          .fontSize(FontConstants.FONT_BODY)
          .fontWeight(FontWeight.Medium)
          .fontColor(ColorConstants.TEXT_MAIN)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)

        Text(this.getStatusLabel(match.status))
          .fontSize(FontConstants.FONT_SMALL)
          .fontColor(this.getStatusColor(match.status))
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
        Text(`第 ${match.round} 轮 · ${this.getMatchTimeText(match.matchTime)}`)
          .fontSize(FontConstants.FONT_AUX)
          .fontColor(ColorConstants.TEXT_SUB)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })

        Blank()

        Text('场地')
          .fontSize(FontConstants.FONT_AUX)
          .fontColor(ColorConstants.TEXT_WEAK)
        Text(match.venueName)
          .fontSize(FontConstants.FONT_AUX)
          .fontColor(ColorConstants.TEXT_SUB)
          .margin({ left: SpacingConstants.SPACE_ITEM })
          .layoutWeight(1)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .width('100%')

      if (match.status === Schedule.STATUS_FINISHED) {
        Row() {
          Text('比分')
            .fontSize(FontConstants.FONT_AUX)
            .fontColor(ColorConstants.TEXT_WEAK)
          Text(match.scoreText)
            .fontSize(FontConstants.FONT_BODY)
            .fontWeight(FontWeight.Medium)
            .fontColor(ColorConstants.TEXT_MAIN)
            .margin({ left: SpacingConstants.SPACE_ITEM })
            .layoutWeight(1)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .width('100%')
      }
    }
    .width('100%')
    .padding(SpacingConstants.SPACE_CARD_PADDING)
    .backgroundColor(ColorConstants.BG_PAGE)
    .borderRadius(SpacingConstants.RADIUS_BUTTON)
    .onClick(() => {
      this.openEventDetail(match.eventId);
    })
  }

  @Builder
  dateGroup(group: MyScheduleDateGroup) {
    Column({ space: SpacingConstants.SPACE_CARD }) {
      Row() {
        Text(group.date)
          .fontSize(FontConstants.FONT_CARD_TITLE)
          .fontWeight(FontWeight.Medium)
          .fontColor(ColorConstants.PRIMARY)

        Blank()

        Text(`共 ${group.matches.length} 场`)
          .fontSize(FontConstants.FONT_AUX)
          .fontColor(ColorConstants.TEXT_WEAK)
      }
      .width('100%')

      ForEach(group.matches, (match: MyScheduledMatch) => {
        this.matchRow(match)
      }, (match: MyScheduledMatch) => `${this.listVersion}_${match.eventItemId}_${match.scheduleId}`)
    }
    .width('100%')
    .padding(SpacingConstants.SPACE_CARD_PADDING)
    .backgroundColor(ColorConstants.BG_CARD)
    .borderRadius(SpacingConstants.RADIUS_CARD)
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
          description: '我的赛程入口仅学生可用',
          actionText: '返回',
          onAction: (): void => {
            this.goBack();
          }
        })
          .layoutWeight(1)
      } else if (this.isLoading) {
        LoadingView({ text: '加载中…' })
          .layoutWeight(1)
      } else if (this.loadError) {
        EmptyState({
          message: '加载失败',
          description: '赛程数据读取异常，请重试',
          actionText: '重试',
          onAction: (): void => {
            this.loadMatches();
          }
        })
          .layoutWeight(1)
      } else if (this.matchList.length === 0) {
        EmptyState({
          message: '暂无赛程安排',
          description: '报名审核通过且赛事开始后，这里会按日期展示你的比赛'
        })
          .layoutWeight(1)
      } else if (this.isWide) {
        Scroll() {
          GridRow({
            columns: 2,
            gutter: { x: SpacingConstants.SPACE_CARD, y: SpacingConstants.SPACE_CARD }
          }) {
            ForEach(this.buildGroups(), (group: MyScheduleDateGroup) => {
              GridCol({ span: 1 }) {
                this.dateGroup(group)
              }
            }, (group: MyScheduleDateGroup) => `${this.listVersion}_${group.date}`)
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
          ForEach(this.buildGroups(), (group: MyScheduleDateGroup) => {
            ListItem() {
              this.dateGroup(group)
            }
          }, (group: MyScheduleDateGroup) => `${this.listVersion}_${group.date}`)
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
    .width('100%')
    .height('100%')
    .backgroundColor(ColorConstants.BG_PAGE)
  }
}
