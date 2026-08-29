import { ColorConstants } from '../theme/ColorConstants';
import { FontConstants } from '../theme/FontConstants';
import { SpacingConstants } from '../theme/SpacingConstants';

/**
 * 加载状态组件：转圈 + 可选文字。
 * 列表页加载时统一使用，样式全部来自 theme。
 */
@Component
export struct LoadingView {
  /** 加载文案，为空则不显示 */
  @Prop text: string = '加载中…';

  build() {
    Column({ space: SpacingConstants.SPACE_ITEM }) {
      LoadingProgress()
        .width(32)
        .height(32)
        .color(ColorConstants.PRIMARY)
      if (this.text !== '') {
        Text(this.text)
          .fontSize(FontConstants.FONT_AUX)
          .fontColor(ColorConstants.TEXT_SUB)
      }
    }
    .width('100%')
    .justifyContent(FlexAlign.Center)
  }
}