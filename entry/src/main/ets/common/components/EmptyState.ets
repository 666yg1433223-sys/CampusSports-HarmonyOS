import { ColorConstants } from '../theme/ColorConstants';
import { FontConstants } from '../theme/FontConstants';
import { SpacingConstants } from '../theme/SpacingConstants';

/**
 * 空状态组件：系统符号 + 主文案 + 辅助说明 + 可选操作按钮。
 * 列表页无数据时统一使用，样式全部来自 theme。
 */
@Component
export struct EmptyState {
  /** 主文案 */
  @Prop message: string = '';
  /** 辅助说明，为空则不显示 */
  @Prop description: string = '';
  /** 操作按钮文案，为空则不显示按钮 */
  @Prop actionText: string = '';
  /** 操作按钮点击回调 */
  onAction: () => void = () => {};

  build() {
    Column() {
      Column({ space: SpacingConstants.SPACE_ITEM }) {
        SymbolGlyph($r('sys.symbol.doc_text'))
          .fontSize(SpacingConstants.EMPTY_ICON_SIZE)
          .fontColor([ColorConstants.TEXT_WEAK])
          .margin({ bottom: SpacingConstants.SPACE_ITEM })
          .accessibilityLevel('no')
        Text(this.message)
          .fontSize(FontConstants.FONT_CARD_TITLE)
          .fontWeight(FontWeight.Medium)
          .fontColor(ColorConstants.TEXT_MAIN)
          .textAlign(TextAlign.Center)
          .width('100%')
        if (this.description !== '') {
          Text(this.description)
            .fontSize(FontConstants.FONT_AUX)
            .fontColor(ColorConstants.TEXT_SUB)
            .textAlign(TextAlign.Center)
            .width('100%')
        }
        if (this.actionText !== '') {
          Button(this.actionText, { type: ButtonType.ROUNDED_RECTANGLE })
            .buttonStyle(ButtonStyleMode.EMPHASIZED)
            .fontSize(FontConstants.FONT_BODY)
            .height(SpacingConstants.HEIGHT_BUTTON)
            .padding({ left: SpacingConstants.SPACE_GROUP, right: SpacingConstants.SPACE_GROUP })
            .margin({ top: SpacingConstants.SPACE_CARD })
            .onClick(() => {
              this.onAction();
            })
        }
      }
      .width('100%')
      .constraintSize({ maxWidth: SpacingConstants.STATE_CONTENT_MAX_WIDTH })
    }
    .width('100%')
    .padding({
      left: SpacingConstants.SPACE_PAGE,
      right: SpacingConstants.SPACE_PAGE,
      top: SpacingConstants.SPACE_CARD_PADDING,
      bottom: SpacingConstants.SPACE_CARD_PADDING
    })
    .justifyContent(FlexAlign.Center)
  }
}
