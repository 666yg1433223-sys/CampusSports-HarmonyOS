import { ColorConstants } from '../theme/ColorConstants';
import { FontConstants } from '../theme/FontConstants';
import { SpacingConstants } from '../theme/SpacingConstants';

/**
 * 空状态组件：插画占位 + 主文案 + 辅助说明 + 可选操作按钮。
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
    Column({ space: SpacingConstants.SPACE_ITEM }) {
      Text('📭')
        .fontSize(48)
      Text(this.message)
        .fontSize(FontConstants.FONT_BODY)
        .fontColor(ColorConstants.TEXT_SUB)
        .textAlign(TextAlign.Center)
      if (this.description !== '') {
        Text(this.description)
          .fontSize(FontConstants.FONT_AUX)
          .fontColor(ColorConstants.TEXT_WEAK)
          .textAlign(TextAlign.Center)
      }
      if (this.actionText !== '') {
        Button(this.actionText)
          .fontSize(FontConstants.FONT_BODY)
          .fontColor(ColorConstants.TEXT_ON_PRIMARY)
          .backgroundColor(ColorConstants.PRIMARY)
          .borderRadius(SpacingConstants.RADIUS_BUTTON)
          .height(40)
          .margin({ top: SpacingConstants.SPACE_CARD })
          .onClick(() => {
            this.onAction();
          })
      }
    }
    .width('100%')
    .padding({ left: SpacingConstants.SPACE_PAGE, right: SpacingConstants.SPACE_PAGE })
    .justifyContent(FlexAlign.Center)
  }
}