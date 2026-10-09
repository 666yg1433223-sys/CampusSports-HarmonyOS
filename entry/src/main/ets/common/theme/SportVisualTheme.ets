import { ColorMetrics } from '@kit.ArkUI';
import { common2D, drawing } from '@kit.ArkGraphics2D';

/** Single-colour sport artwork. Keep SVG strokes and tint the rendered alpha mask. */
export class SportVisualTheme {
  public static readonly fieldLines: Resource = $r('app.media.sport_field_lines');

  /** Use with Image.supportSvg2(true).colorFilter(...); fillColor fills open stroke shapes. */
  public static tint(color: ResourceColor): drawing.ColorFilter {
    const resolved: ColorMetrics = ColorMetrics.resourceColor(color);
    const channels: common2D.Color = {
      alpha: resolved.alpha,
      red: resolved.red,
      green: resolved.green,
      blue: resolved.blue
    };
    return drawing.ColorFilter.createBlendModeColorFilter(channels, drawing.BlendMode.SRC_IN);
  }

  public static icon(kind: string): Resource {
    switch (kind) {
      case 'basketball':
        return $r('app.media.sport_basketball');
      case 'football':
        return $r('app.media.sport_football');
      case 'badminton':
        return $r('app.media.sport_badminton');
      case 'table_tennis':
        return $r('app.media.sport_table_tennis');
      case 'volleyball':
        return $r('app.media.sport_volleyball');
      case 'tennis':
        return $r('app.media.sport_tennis');
      case 'running':
        return $r('app.media.sport_running');
      case 'swimming':
        return $r('app.media.sport_swimming');
      case 'skipping':
        return $r('app.media.sport_skipping');
      default:
        return $r('app.media.sport_general');
    }
  }
}
