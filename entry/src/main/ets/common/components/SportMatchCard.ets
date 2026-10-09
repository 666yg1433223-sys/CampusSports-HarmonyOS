import { ColorConstants } from '../theme/ColorConstants';
import { FontConstants } from '../theme/FontConstants';
import { SpacingConstants } from '../theme/SpacingConstants';
import { SportMatchTheme } from '../theme/SportMatchTheme';
import { Schedule } from '../../model/Schedule';
import { SchoolBadge } from './SchoolBadge';
import { SchoolCatalog } from '../utils/SchoolCatalog';

/** 球队横向对阵；持拍项目用上下两行，给个人／双打姓名留出完整空间。 */
@Component
export struct SportMatchCard {
  @Prop kind: string = 'general';
  @Prop teamAName: string = '';
  @Prop teamBName: string = '';
  @Prop scoreText: string = '待定';
  @Prop status: string = Schedule.STATUS_SCHEDULED;
  @Prop timeText: string = '';
  @Prop venueName: string = '';
  @Prop hasOpponents: boolean = false;

  private isRacket(): boolean {
    return ['badminton', 'table_tennis', 'tennis'].includes(this.kind);
  }

  private score(side: number): string {
    if (this.status !== Schedule.STATUS_FINISHED) {
      return '—';
    }
    const parts: string[] = this.scoreText.split(':');
    return parts.length === 2 ? parts[side].trim() : '—';
  }

  private participantLabel(name: string): string {
    const school: string = SchoolCatalog.fromTeamName(name);
    return school !== '' && name === `${school}·演示队` ? school : name;
  }

  @Builder
  participant(name: string, side: number) {
    Row({ space: SpacingConstants.SPACE_ITEM }) {
      if (SchoolCatalog.fromTeamName(name) !== '') {
        SchoolBadge({ school: SchoolCatalog.fromTeamName(name), badgeSize: SportMatchTheme.SCHOOL_BADGE_SIZE })
          .accessibilityLevel('no-hide-descendants')
      }
      Text(this.participantLabel(name))
        .fontSize(FontConstants.FONT_BODY)
        .fontWeight(FontWeight.Medium)
        .fontColor(ColorConstants.TEXT_MAIN)
        .layoutWeight(1)
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .accessibilityText(name)
      Text(this.score(side))
        .fontSize(SportMatchTheme.SCORE_FONT)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.status === Schedule.STATUS_FINISHED ? ColorConstants.PRIMARY : ColorConstants.TEXT_WEAK)
        .width(SportMatchTheme.SCORE_WIDTH)
        .textAlign(TextAlign.End)
    }
    .width('100%')
    .constraintSize({ minHeight: SportMatchTheme.PARTICIPANT_ROW_HEIGHT })
  }

  @Builder
  teamName(name: string, trailing: boolean) {
    Row({ space: SportMatchTheme.SCHOOL_BADGE_GAP }) {
      if (!trailing && SchoolCatalog.fromTeamName(name) !== '') {
        SchoolBadge({ school: SchoolCatalog.fromTeamName(name), badgeSize: SportMatchTheme.SCHOOL_BADGE_SIZE })
          .accessibilityLevel('no-hide-descendants')
      }
      Text(this.participantLabel(name))
        .fontSize(FontConstants.FONT_BODY)
        .fontWeight(FontWeight.Medium)
        .fontColor(ColorConstants.TEXT_MAIN)
        .layoutWeight(1)
        .maxLines(3)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .textAlign(trailing ? TextAlign.End : TextAlign.Start)
        .accessibilityText(name)
      if (trailing && SchoolCatalog.fromTeamName(name) !== '') {
        SchoolBadge({ school: SchoolCatalog.fromTeamName(name), badgeSize: SportMatchTheme.SCHOOL_BADGE_SIZE })
          .accessibilityLevel('no-hide-descendants')
      }
    }
    .layoutWeight(1)
  }

  @Builder
  teamDuel() {
    Row({ space: SpacingConstants.SPACE_ITEM }) {
      this.teamName(this.teamAName, false)
      Text(this.status === Schedule.STATUS_FINISHED ? this.scoreText.replace(/\s/g, '') : 'VS')
        .fontSize(this.status === Schedule.STATUS_FINISHED ? SportMatchTheme.SCORE_FONT : FontConstants.FONT_AUX)
        .minFontSize(FontConstants.FONT_AUX)
        .maxFontSize(this.status === Schedule.STATUS_FINISHED ? SportMatchTheme.SCORE_FONT : FontConstants.FONT_AUX)
        .heightAdaptivePolicy(TextHeightAdaptivePolicy.MIN_FONT_SIZE_FIRST)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.status === Schedule.STATUS_FINISHED ? ColorConstants.PRIMARY : ColorConstants.TEXT_WEAK)
        .width(SportMatchTheme.SCORE_WIDTH)
        .maxLines(1)
        .textAlign(TextAlign.Center)
      this.teamName(this.teamBName, true)
    }
    .width('100%')
  }

  build() {
    Column({ space: SpacingConstants.SPACE_ITEM }) {
      if (this.isRacket()) {
        Column() {
          this.participant(this.teamAName, 0)
          Divider().color(ColorConstants.LINE).strokeWidth(SpacingConstants.LINE_WIDTH)
          this.participant(this.teamBName, 1)
        }
        .width('100%')
      } else {
        this.teamDuel()
      }
      Row({ space: SpacingConstants.SPACE_ITEM }) {
        Text(this.timeText)
          .fontSize(FontConstants.FONT_AUX)
          .fontColor(ColorConstants.TEXT_SUB)
          .layoutWeight(1)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(this.status === Schedule.STATUS_FINISHED ? '已完赛' : (this.hasOpponents ? '未完赛' : '对阵待定'))
          .fontSize(FontConstants.FONT_SMALL)
          .fontColor(this.status === Schedule.STATUS_FINISHED ? ColorConstants.SUCCESS : ColorConstants.TEXT_WEAK)
      }
      .width('100%')
      Text(this.venueName)
        .fontSize(FontConstants.FONT_AUX)
        .fontColor(ColorConstants.TEXT_WEAK)
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')
    }
    .width('100%')
    .padding({ top: SpacingConstants.SPACE_ITEM, bottom: SpacingConstants.SPACE_ITEM })
  }
}
