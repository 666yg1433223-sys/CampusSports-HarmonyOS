import { ColorMetrics, Theme } from '@kit.ArkUI';
import { ColorConstants } from './ColorConstants';

/** Canvas 使用已解析颜色；主题变化时与图例一同重新取色。 */
export class StatsChartTheme {
  public static readonly ITEM_WIDTH: number = 72;
  public static readonly SELECTOR_MAX_WIDTH: number = 280;
  public track: ResourceColor = ColorConstants.LINE;
  public waiting: ResourceColor = ColorConstants.TEXT_WEAK;
  public registering: ResourceColor = ColorConstants.PRIMARY;
  public closed: ResourceColor = ColorConstants.WARNING;
  public ongoing: ResourceColor = ColorConstants.SUCCESS;
  public finished: ResourceColor = ColorConstants.TEXT_SUB;

  public static fromTheme(theme: Theme): StatsChartTheme {
    const palette: StatsChartTheme = new StatsChartTheme();
    palette.track = theme.colors.compBackgroundSecondary;
    palette.waiting = theme.colors.iconTertiary;
    palette.registering = theme.colors.brand;
    palette.closed = theme.colors.warning;
    palette.ongoing = theme.colors.confirm;
    palette.finished = theme.colors.iconSecondary;
    return palette;
  }

  public static canvasColor(color: ResourceColor): string {
    return ColorMetrics.resourceColor(color).color;
  }
}
