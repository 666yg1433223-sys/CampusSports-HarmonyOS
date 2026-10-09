import { ColorConstants } from '../theme/ColorConstants';
import { EventCoverTheme } from '../theme/EventCoverTheme';
import { SportCoverTheme } from '../theme/SportCoverTheme';

/** 首页与详情共用赛事封面；外框比例稳定，摄影按已记录的主体位置裁切。 */
@Component
export struct EventCoverImage {
  @Prop coverKey: string = '';
  @Prop sport: string = 'general';
  @Prop eventId: number = 0;
  @Prop ratio: number = 2;
  @State private frameWidth: number = 0;
  @State private frameHeight: number = 0;

  private imageWidth(): number {
    return Math.max(this.frameWidth, this.frameHeight *
      EventCoverTheme.aspectRatio(this.coverKey, this.sport, this.eventId));
  }

  private imageHeight(): number {
    return this.imageWidth() / EventCoverTheme.aspectRatio(this.coverKey, this.sport, this.eventId);
  }

  private imageTop(): number {
    return EventCoverTheme.alignment(this.coverKey, this.sport, this.eventId) === Alignment.Top ?
      0 : (this.frameHeight - this.imageHeight()) / 2;
  }

  build() {
    Stack() {
      Image(EventCoverTheme.source(this.coverKey, this.sport, this.eventId))
        .alt(SportCoverTheme.cover(this.sport))
        .width(this.frameWidth > 0 ? this.imageWidth() : '100%')
        .height(this.frameHeight > 0 ? this.imageHeight() : '100%')
        .objectFit(ImageFit.Cover)
        .position({ x: (this.frameWidth - this.imageWidth()) / 2, y: this.imageTop() })
        .accessibilityLevel('no')
    }
    .width('100%')
    .aspectRatio(this.ratio > 0 ? this.ratio : 2)
    .backgroundColor(ColorConstants.BG_SECONDARY)
    .clip(true)
    .onAreaChange((oldArea: Area, newArea: Area): void => {
      const width: number = Number(newArea.width);
      const height: number = Number(newArea.height);
      if (width > 0 && height > 0 && (width !== this.frameWidth || height !== this.frameHeight)) {
        this.frameWidth = width;
        this.frameHeight = height;
      }
    })
    .accessibilityLevel('no')
  }
}
