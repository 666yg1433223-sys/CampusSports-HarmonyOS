import { SchoolCatalog } from '../utils/SchoolCatalog';
import { SchoolBadgeTheme } from '../theme/SchoolBadgeTheme';

/** Official crest when available; otherwise a neutral school abbreviation, never an invented crest. */
@Component
export struct SchoolBadge {
  @Prop school: string = '';
  @Prop badgeSize: number = 24;

  build() {
    Stack() {
      if (SchoolCatalog.logo(this.school) !== undefined) {
        Image(SchoolCatalog.logo(this.school))
          .width('100%')
          .height('100%')
          .objectFit(ImageFit.Contain)
          .accessibilityLevel('no')
      } else {
        Text(SchoolCatalog.shortName(this.school))
          .fontSize(this.badgeSize * SchoolBadgeTheme.FONT_RATIO)
          .fontWeight(FontWeight.Medium)
          .fontColor(SchoolBadgeTheme.FALLBACK_TEXT)
          .maxLines(1)
          .accessibilityLevel('no')
      }
    }
    .width(this.badgeSize)
    .height(this.badgeSize)
    .padding(this.badgeSize * SchoolBadgeTheme.PADDING_RATIO)
    .backgroundColor(SchoolBadgeTheme.BACKGROUND)
    .borderRadius(this.badgeSize / 2)
    .border({ width: SchoolBadgeTheme.BORDER_WIDTH, color: SchoolBadgeTheme.BORDER })
    .clip(true)
    .accessibilityText(this.school + (SchoolCatalog.logo(this.school) === undefined ? '简称' : '校徽'))
  }
}
