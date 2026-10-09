import { deviceInfo } from '@kit.BasicServicesKit';
import { uiMaterial } from '@kit.ArkUI';
import { Logger } from '../utils/Logger';

/** 手机、平板与折叠屏共用系统悬浮导航；低版本保留兼容的底部 Tabs。 */
export class FloatingTabBarTheme {
  static readonly HEIGHT: number = 52;
  static readonly SIDE_MARGIN: number = 20;
  static readonly BOTTOM_MARGIN: number = 6;
  static readonly CONTENT_INSET: number = 94;
  static readonly ICON_SIZE: number = 20;
  static readonly LABEL_SIZE: number = 11;
  static readonly DOCK_MIN_WIDTH: number = 600;
  static readonly DOCK_DURATION: number = 360;
  static readonly DOCK_TOUCH_GAP: number = 4;
  static readonly DOCK_MIN_TOUCH: number = 44;
  static readonly DOCK_REGION_COUNT: number = 3;
  static readonly SELECTED: Resource = $r('sys.color.brand');
  static readonly UNSELECTED: Resource = $r('sys.color.font_secondary');

  public static options(): FloatingTabBarStyle | undefined {
    // SDK26 构建不代表设备支持；不要在此保护之前读取新枚举或构造材质。
    if (deviceInfo.sdkApiVersion < 26) {
      return undefined;
    }
    try {
      if (!uiMaterial.isImmersiveMaterialSupported() ||
        uiMaterial.getMaterialInfo().state === uiMaterial.MaterialState.DISABLE) {
        return undefined;
      }
      return {
        // 点击底部左、中、右留白由 Index 明确处理，避免硬件跟手位置与控制器位移叠加。
        adaptToHandedness: false,
        barSideMargin: FloatingTabBarTheme.SIDE_MARGIN,
        barBottomMargin: FloatingTabBarTheme.BOTTOM_MARGIN,
        maskHeight: 0,
        systemMaterial: new uiMaterial.ImmersiveMaterial({
          style: uiMaterial.ImmersiveStyle.THIN,
          materialColor: $r('app.color.floating_bar_tint'),
          colorInvert: false,
          applyShadow: false,
          interactive: true,
          lightEffect: {}
        })
      };
    } catch (err) {
      Logger.warn('FloatingTabBarTheme', `Use compatible tab bar: ${JSON.stringify(err)}`);
      return undefined;
    }
  }
}
