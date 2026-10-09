import { AppSurface } from '../theme/AppSurface';
import { ColorConstants } from '../theme/ColorConstants';
import { FontConstants } from '../theme/FontConstants';
import { SpacingConstants } from '../theme/SpacingConstants';
import { SurfaceModifier } from '../theme/SurfaceModifier';
import { SoftPressModifier } from '../theme/SoftPressModifier';

/** 作为 Navigation 的标题内容使用，业务动作仍由各页面持有。 */
@Component
export struct AppPageHeader {
  @Prop title: string = '';
  @Prop subtitle: string = '';
  @Prop cancel: boolean = false;
  @Prop actionLabel: string = '';
  public onBack: () => void = (): void => {};
  public onAction: () => void = (): void => {};
  @BuilderParam trailing: () => void = this.emptyTrailing;
  private backSurface: SurfaceModifier = new SurfaceModifier('control', true);
  private softPress: SoftPressModifier = new SoftPressModifier();

  @Builder
  emptyTrailing() {}

  @Builder
  backSymbol() {
    SymbolGlyph(this.cancel ? $r('sys.symbol.xmark') : $r('sys.symbol.chevron_left'))
      .fontSize(AppSurface.ICON_SIZE)
      .fontColor([ColorConstants.TEXT_MAIN])
  }

  @Builder
  backButton() {
    Button({ type: ButtonType.Circle }) { this.backSymbol() }
      .buttonStyle(ButtonStyleMode.NORMAL)
      .width(AppSurface.BACK_SIZE)
      .height(AppSurface.BACK_SIZE)
      .attributeModifier(this.backSurface)
      .responseRegion({ x: -4, y: -4, width: AppSurface.TOUCH_SIZE, height: AppSurface.TOUCH_SIZE })
      .accessibilityText(this.cancel ? '取消编辑' : '返回')
      .onClick(() => { this.onBack(); })
  }

  build() {
    Row({ space: SpacingConstants.SPACE_CARD }) {
      this.backButton()
      Column({ space: 0 }) {
        Text(this.title)
          .fontSize(AppSurface.TITLE_SIZE)
          .fontWeight(FontWeight.Bold)
          .fontColor(ColorConstants.TEXT_MAIN)
          .width('100%')
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        if (this.subtitle !== '') {
          Text(this.subtitle)
            .fontSize(FontConstants.FONT_AUX)
            .fontColor(ColorConstants.TEXT_SUB)
            .width('100%')
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      this.trailing()
      if (this.actionLabel !== '') {
        Button(this.actionLabel)
          .buttonStyle(ButtonStyleMode.TEXTUAL)
          .attributeModifier(this.softPress)
          .fontSize(FontConstants.FONT_BODY)
          .fontWeight(FontWeight.Medium)
          .fontColor(ColorConstants.PRIMARY)
          .height(AppSurface.TOUCH_SIZE)
          .constraintSize({ minWidth: AppSurface.TOUCH_SIZE })
          .padding({ left: SpacingConstants.SPACE_ITEM, right: SpacingConstants.SPACE_ITEM })
          .accessibilityText(this.actionLabel)
          .onClick(() => { this.onAction(); })
      }
    }
    .width('100%')
    .height(AppSurface.HEADER_HEIGHT)
    .padding({ left: SpacingConstants.SPACE_PAGE, right: SpacingConstants.SPACE_PAGE })
  }
}
