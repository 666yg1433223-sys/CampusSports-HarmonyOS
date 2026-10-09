import { ColorMetrics, window } from '@kit.ArkUI';
import { ColorConstants } from './ColorConstants';
import { Logger } from '../utils/Logger';

/** 将窗口安全区与页面表面接续；只改颜色，不挤占状态栏的内容安全区。 */
export class WindowSurfaceTheme {
  public static apply(mainWindow: window.Window): void {
    try {
      mainWindow.getUIContext().runScopedTask(() => {
        const background: ColorMetrics = ColorMetrics.resourceColor(ColorConstants.BG_PAGE);
        const foreground: ColorMetrics = ColorMetrics.resourceColor(ColorConstants.TEXT_MAIN);
        mainWindow.setWindowBackgroundColor(background);
        mainWindow.setWindowSystemBarProperties({
          statusBarColor: WindowSurfaceTheme.toArgb(background),
          statusBarContentColor: WindowSurfaceTheme.toArgb(foreground),
          navigationBarColor: WindowSurfaceTheme.toArgb(background),
          navigationBarContentColor: WindowSurfaceTheme.toArgb(foreground)
        }).catch((err: Error) => {
          Logger.warn('WindowSurfaceTheme', `Update status bar colors failed: ${JSON.stringify(err)}`);
        });
      });
    } catch (err) {
      Logger.warn('WindowSurfaceTheme', `Update window surface failed: ${JSON.stringify(err)}`);
    }
  }

  private static toArgb(color: ColorMetrics): string {
    // ColorMetrics.color 返回 rgba(...)；系统栏接口只接受 #RGB/#ARGB 十六进制。
    return '#' + color.alpha.toString(16).padStart(2, '0') +
      color.red.toString(16).padStart(2, '0') +
      color.green.toString(16).padStart(2, '0') +
      color.blue.toString(16).padStart(2, '0');
  }
}
