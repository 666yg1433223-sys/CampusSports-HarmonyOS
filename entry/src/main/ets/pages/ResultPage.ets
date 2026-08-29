import { common } from '@kit.AbilityKit';
import { EmptyState } from '../common/components/EmptyState';
import { LoadingView } from '../common/components/LoadingView';
import { ColorConstants } from '../common/theme/ColorConstants';
import { FontConstants } from '../common/theme/FontConstants';
import { SpacingConstants } from '../common/theme/SpacingConstants';
import { MotionConstants } from '../common/theme/MotionConstants';
import { Logger } from '../common/utils/Logger';
import { BreakpointSystem } from '../common/utils/BreakpointSystem';
import { Schedule } from '../model/Schedule';
import {
  EventRanking,
  RankingMatchView,
  ResultService,
  TeamResultEntry
} from '../service/ResultService';

const RESULT_PAGE_TAG: string = 'ResultPage';

/**
 * 学生端结果/排名页：展示已结束团体项目的冠军、亚军、并列季军与全部赛果比分。
 * 参考《毕设UI风格规范》分组列表模式；数据只走 ResultService。
 */
@Entry
@Component
struct ResultPage {
  @State rankings: Array<EventRanking> = [];
  @State selectedEventItemId: number = 0;
  @State isLoading: boolean = true;
  @State loadError: boolean = false;
  @State isWide: boolean = false;
  @State listVersion: number = 0;
  private breakpointSystem: BreakpointSystem = new BreakpointSystem();

  aboutToAppear(): void {
    this.loadRankings();
    const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
    this.breakpointSystem.register(context, (breakpoint: string): void => {
      this.isWide = this.breakpointSystem.isWideForLayout();
    });
  }

  aboutToDisappear(): void {
    this.breakpointSystem.unregister();
  }

  private async loadRankings(): Promise<void> {
    this.isLoading = true;
    this.loadError = false;
    try {
      const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      this.rankings = await ResultService.getFinishedEventItemRankings(context);
      if (this.selectedEventItemId === 0 && this.rankings.length > 0) {
        this.selectedEventItemId = this.rankings[0].eventItemId;
      }
      this.listVersion++;
    } catch (err) {
      Logger.error(RESULT_PAGE_TAG, `Load rankings failed: ${JSON.stringify(err)}`);
      this.loadError = true;
      this.getUIContext().getPromptAction().showToast({ message: '加载失败，请重试' });
    } finally {
      this.isLoading = false;
    }
  }

  private getSelectedRanking(): EventRanking | null {
    if (this.selectedEventItemId === 0) {
      return null;
    }
    for (const ranking of this.rankings) {
      if (ranking.eventItemId === this.selectedEventItemId) {
        return ranking;
      }
    }
    return null;
  }

  private goBack(): void {
    if (this.selectedEventItemId !== 0) {
      this.selectedEventItemId = 0;
    } else {
      this.getUIContext().getRouter().back();
    }
  }

  private getTitle(): string {
    return this.selectedEventItemId === 0 ? '结果与排名' : '项目结果';
  }

  private getRounds(matches: Array<RankingMatchView>): Array<number> {
    const rounds: Array<number> = [];
    for (const match of matches) {
      if (!rounds.includes(match.round)) {
        rounds.push(match.round);
      }
    }
    rounds.sort((first: number, second: number): number => first - second);
    return rounds;
  }

  private getMatchesByRound(matches: Array<RankingMatchView>, round: number): Array<RankingMatchView> {
    return matches.filter((match: RankingMatchView): boolean => match.round === round);
  }

  private getScoreText(match: RankingMatchView): string {
    if (match.scoreA === null || match.scoreB === null) {
      return '待定';
    }
    return `${match.scoreA} : ${match.scoreB}`;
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

      Text(this.getTitle())
        .fontSize(FontConstants.FONT_PAGE_LARGE)
        .fontWeight(FontWeight.Medium)
        .fontColor(ColorConstants.TEXT_MAIN)
    }
    .width('100%')
    .padding({
      top: SpacingConstants.SPACE_CARD,
      bottom: SpacingConstants.SPACE_CARD
    })
    .backgroundColor(ColorConstants.BG_CARD)
  }

  @Builder
  rankingCard(ranking: EventRanking) {
    Column() {
      Row() {
        Column({ space: SpacingConstants.SPACE_ITEM }) {
          Text(ranking.eventItemName)
            .fontSize(FontConstants.FONT_CARD_TITLE)
            .fontWeight(FontWeight.Medium)
            .fontColor(ColorConstants.TEXT_MAIN)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
          Text(ranking.eventName)
            .fontSize(FontConstants.FONT_AUX)
            .fontColor(ColorConstants.TEXT_SUB)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
        }
          .layoutWeight(1)

        Text('项目已结束')
          .fontSize(FontConstants.FONT_SMALL)
          .fontColor(ColorConstants.TEXT_WEAK)
          .height(SpacingConstants.HEIGHT_TAG)
          .padding({
            left: SpacingConstants.SPACE_ITEM,
            right: SpacingConstants.SPACE_ITEM
          })
          .backgroundColor(ColorConstants.BG_SECONDARY)
          .borderRadius(SpacingConstants.RADIUS_BUTTON)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Row() {
        Text('冠军')
          .fontSize(FontConstants.FONT_AUX)
          .fontColor(ColorConstants.TEXT_WEAK)
        Text(ranking.champion === null ? '待定' : ranking.champion.teamName)
          .fontSize(FontConstants.FONT_BODY)
          .fontWeight(FontWeight.Medium)
          .fontColor(ColorConstants.TEXT_MAIN)
          .margin({ left: SpacingConstants.SPACE_ITEM })
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
      }
      .width('100%')
      .margin({ top: SpacingConstants.SPACE_ITEM })

      Row() {
        Text('亚军')
          .fontSize(FontConstants.FONT_AUX)
          .fontColor(ColorConstants.TEXT_WEAK)
        Text(ranking.runnerUp === null ? '待定' : ranking.runnerUp.teamName)
          .fontSize(FontConstants.FONT_AUX)
          .fontColor(ColorConstants.TEXT_SUB)
          .margin({ left: SpacingConstants.SPACE_ITEM })
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
      }
      .width('100%')
      .margin({ top: SpacingConstants.SPACE_ITEM })

      Row() {
        Text('查看项目结果 ›')
          .fontSize(FontConstants.FONT_AUX)
          .fontColor(ColorConstants.PRIMARY)
      }
      .width('100%')
      .justifyContent(FlexAlign.End)
      .margin({ top: SpacingConstants.SPACE_CARD })
    }
    .width('100%')
    .padding(SpacingConstants.SPACE_CARD_PADDING)
    .backgroundColor(ColorConstants.BG_CARD)
    .onClick(() => {
      this.selectedEventItemId = ranking.eventItemId;
    })
  }

  @Builder
  podiumCard(title: string, teamName: string, color: ResourceColor) {
    Column({ space: SpacingConstants.SPACE_ITEM }) {
        Text(title)
        .fontSize(FontConstants.FONT_AUX)
        .fontColor(color)
      Text(teamName === '' ? '待定' : teamName)
        .fontSize(FontConstants.FONT_TITLE)
        .fontWeight(FontWeight.Bold)
        .fontColor(ColorConstants.TEXT_MAIN)
        .textAlign(TextAlign.Center)
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .width('100%')
    .padding(SpacingConstants.SPACE_CARD_PADDING)
    .animation({ duration: MotionConstants.STANDARD, curve: Curve.EaseOut })
  }

  private getThirdPlaceText(ranking: EventRanking): string {
    if (ranking.thirdPlaceTeams.length === 0) {
      return '待定';
    }
    if (ranking.thirdPlaceTeams.length === 1) {
      return ranking.thirdPlaceTeams[0].teamName;
    }
    return `${ranking.thirdPlaceTeams[0].teamName} 等 ${ranking.thirdPlaceTeams.length} 队`;
  }

  @Builder
  podiumRow(ranking: EventRanking) {
    Row({ space: SpacingConstants.SPACE_CARD }) {
      Column() {
        this.podiumCard('冠军', ranking.champion === null ? '' : ranking.champion.teamName,
          ColorConstants.WARNING)
      }
      .layoutWeight(1)

      Column() {
        this.podiumCard('亚军', ranking.runnerUp === null ? '' : ranking.runnerUp.teamName,
          ColorConstants.TEXT_SUB)
      }
      .layoutWeight(1)

      Column() {
        this.podiumCard('季军', this.getThirdPlaceText(ranking), ColorConstants.TEXT_WEAK)
      }
      .layoutWeight(1)
    }
    .width('100%')
  }

  @Builder
  matchRow(match: RankingMatchView) {
    Column() {
      Row() {
        Text(match.teamAName)
          .fontSize(FontConstants.FONT_BODY)
          .fontWeight(FontWeight.Medium)
          .fontColor(ColorConstants.TEXT_MAIN)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        Text(this.getScoreText(match))
          .fontSize(FontConstants.FONT_BODY)
          .fontWeight(FontWeight.Bold)
          .fontColor(match.status === Schedule.STATUS_FINISHED ? ColorConstants.TEXT_MAIN : ColorConstants.TEXT_WEAK)
          .margin({ left: SpacingConstants.SPACE_ITEM, right: SpacingConstants.SPACE_ITEM })
        Text(match.teamBName)
          .fontSize(FontConstants.FONT_BODY)
          .fontWeight(FontWeight.Medium)
          .fontColor(ColorConstants.TEXT_MAIN)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
          .textAlign(TextAlign.End)
      }
      .width('100%')
      Text(match.status === Schedule.STATUS_FINISHED ? '已完赛' : '待赛')
        .fontSize(FontConstants.FONT_SMALL)
        .fontColor(match.status === Schedule.STATUS_FINISHED ? ColorConstants.SUCCESS : ColorConstants.TEXT_WEAK)
        .width('100%')
        .textAlign(TextAlign.Center)
        .margin({ top: SpacingConstants.SPACE_ITEM })
    }
    .width('100%')
    .padding({
      top: SpacingConstants.SPACE_CARD_PADDING,
      bottom: SpacingConstants.SPACE_CARD_PADDING
    })
  }

  @Builder
  roundSection(matches: Array<RankingMatchView>, round: number) {
    Column({ space: SpacingConstants.SPACE_CARD }) {
      Row() {
        Text(`第 ${round} 轮`)
          .fontSize(FontConstants.FONT_CARD_TITLE)
          .fontWeight(FontWeight.Medium)
          .fontColor(ColorConstants.TEXT_MAIN)
        Blank()
        Text(`共 ${this.getMatchesByRound(matches, round).length} 场`)
          .fontSize(FontConstants.FONT_AUX)
          .fontColor(ColorConstants.TEXT_WEAK)
      }
      .width('100%')

      ForEach(this.getMatchesByRound(matches, round), (match: RankingMatchView, matchIndex: number) => {
        this.matchRow(match)
        if (matchIndex < this.getMatchesByRound(matches, round).length - 1) {
          Divider().color(ColorConstants.LINE).strokeWidth(SpacingConstants.LINE_WIDTH)
        }
      }, (match: RankingMatchView) => `${this.listVersion}_${match.scheduleId}`)
    }
    .width('100%')
    .padding(SpacingConstants.SPACE_CARD_PADDING)
    .backgroundColor(ColorConstants.BG_CARD)
    .animation({ duration: MotionConstants.STANDARD, curve: Curve.EaseOut })
    .borderRadius(SpacingConstants.RADIUS_CARD)
  }

  @Builder
  detailContent(ranking: EventRanking) {
    Scroll() {
      Column({ space: SpacingConstants.SPACE_CARD }) {
        Row() {
          Column({ space: SpacingConstants.SPACE_ITEM }) {
            Text(ranking.eventItemName)
              .fontSize(FontConstants.FONT_CARD_TITLE)
              .fontWeight(FontWeight.Medium)
              .fontColor(ColorConstants.TEXT_MAIN)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')
            Text(ranking.eventName)
              .fontSize(FontConstants.FONT_AUX)
              .fontColor(ColorConstants.TEXT_SUB)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')
          }
            .layoutWeight(1)

          Text('项目已结束')
            .fontSize(FontConstants.FONT_SMALL)
            .fontColor(ColorConstants.TEXT_WEAK)
        }
        .width('100%')

        Column({ space: SpacingConstants.SPACE_CARD }) {
          if (this.isWide) {
            this.podiumRow(ranking)
          } else {
            this.podiumCard('冠军', ranking.champion === null ? '' : ranking.champion.teamName,
              ColorConstants.WARNING)
            this.podiumCard('亚军', ranking.runnerUp === null ? '' : ranking.runnerUp.teamName,
              ColorConstants.TEXT_SUB)

            if (ranking.thirdPlaceTeams.length > 0) {
              Column({ space: SpacingConstants.SPACE_ITEM }) {
                Text('季军（并列）')
                  .fontSize(FontConstants.FONT_AUX)
                  .fontColor(ColorConstants.TEXT_WEAK)
                ForEach(ranking.thirdPlaceTeams, (team: TeamResultEntry) => {
                  Text(team.teamName)
                    .fontSize(FontConstants.FONT_BODY)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(ColorConstants.TEXT_MAIN)
                    .width('100%')
                    .textAlign(TextAlign.Center)
                }, (team: TeamResultEntry) => `${this.listVersion}_third_${team.teamId}`)
              }
              .width('100%')
              .padding(SpacingConstants.SPACE_CARD_PADDING)
            }
          }
        }
        .width('100%')
        .padding(SpacingConstants.SPACE_CARD_PADDING)
        .backgroundColor(ColorConstants.BG_CARD)

        if (this.isWide) {
          GridRow({
            columns: 2,
            gutter: { x: SpacingConstants.SPACE_CARD, y: SpacingConstants.SPACE_CARD }
          }) {
            ForEach(this.getRounds(ranking.matches), (round: number) => {
              GridCol({ span: 1 }) {
                this.roundSection(ranking.matches, round)
              }
            }, (round: number) => `${this.listVersion}_detail_round_${round}`)
          }
          .width('100%')
        } else {
          ForEach(this.getRounds(ranking.matches), (round: number) => {
            this.roundSection(ranking.matches, round)
          }, (round: number) => `${this.listVersion}_detail_round_${round}`)
        }
      }
      .width('100%')
      .alignSelf(ItemAlign.Center)
      .constraintSize({ maxWidth: SpacingConstants.LAYOUT_MAX_WIDTH })
      .padding({
        left: SpacingConstants.SPACE_PAGE,
        right: SpacingConstants.SPACE_PAGE,
        top: SpacingConstants.SPACE_CARD,
        bottom: SpacingConstants.SPACE_GROUP
      })
    }
    .layoutWeight(1)
    .align(Alignment.TopStart)
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Spring)
  }

  @Builder
  rankingList() {
    Scroll() {
      Column() {
        ForEach(this.rankings, (ranking: EventRanking, rankingIndex: number) => {
          this.rankingCard(ranking)
          if (rankingIndex < this.rankings.length - 1) {
            Divider().color(ColorConstants.LINE).strokeWidth(SpacingConstants.LINE_WIDTH)
          }
        }, (ranking: EventRanking) => `${this.listVersion}_${ranking.eventId}_${ranking.eventItemId}`)
      }
      .width('100%')
      .padding(SpacingConstants.SPACE_CARD_PADDING)
    }
    .layoutWeight(1)
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Spring)
  }

  @Builder
  wideResultLayout() {
    Row({ space: SpacingConstants.SPACE_GROUP }) {
      Column() {
        this.rankingList()
      }
      .width('36%')
      .height('100%')

      Column() {
        if (this.selectedEventItemId === 0) {
          EmptyState({
            message: '请选择项目',
            description: '从左侧项目列表查看对应排名与赛果'
          })
        } else if (this.getSelectedRanking() === null) {
          EmptyState({
            message: '项目结果不存在',
            description: '该项目可能已重新编排或结果被清空'
          })
        } else {
          this.detailContent(this.getSelectedRanking() as EventRanking)
        }
      }
      .layoutWeight(1)
      .height('100%')
      .backgroundColor(ColorConstants.BG_CARD)
      .borderRadius(SpacingConstants.RADIUS_GROUP)
      .animation({ duration: MotionConstants.PAGE, curve: Curve.EaseOut })
    }
    .width('100%')
    .height('100%')
    .padding({
      left: SpacingConstants.SPACE_PAGE,
      right: SpacingConstants.SPACE_PAGE,
      bottom: SpacingConstants.SPACE_PAGE
    })
  }

  build() {
    Column() {
      this.header()

      if (this.isLoading) {
        LoadingView({ text: '加载中…' })
          .layoutWeight(1)
      } else if (this.loadError) {
        EmptyState({
          message: '加载失败',
          description: '结果数据读取异常，请重试',
          actionText: '重试',
          onAction: (): void => {
            this.loadRankings();
          }
        })
          .layoutWeight(1)
      } else if (this.isWide && this.rankings.length > 0) {
        this.wideResultLayout()
      } else if (this.selectedEventItemId !== 0) {
        if (this.getSelectedRanking() === null) {
          EmptyState({
            message: '项目结果不存在',
            description: '该项目可能已重新编排或结果被清空'
          })
            .layoutWeight(1)
        } else {
          this.detailContent(this.getSelectedRanking() as EventRanking)
        }
      } else if (this.rankings.length === 0) {
        EmptyState({
          message: '暂无已完成的团体项目',
          description: '项目决赛比分录入后，这里会显示冠军、亚军和排名'
        })
          .layoutWeight(1)
      } else {
        List({ space: SpacingConstants.SPACE_CARD }) {
          ForEach(this.rankings, (ranking: EventRanking) => {
            ListItem() {
              this.rankingCard(ranking)
            }
          }, (ranking: EventRanking) => `${this.listVersion}_${ranking.eventId}_${ranking.eventItemId}`)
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
