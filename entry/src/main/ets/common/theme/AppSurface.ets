import { deviceInfo } from '@kit.BasicServicesKit';
import { uiMaterial } from '@kit.ArkUI';
import { ColorConstants } from './ColorConstants';
import { Logger } from '../utils/Logger';

/** 全局原生表面；API 26 能力只在版本与设备检查通过后访问。 */
export class AppSurface {
  public static readonly HEADER_HEIGHT: number = 56;
  public static readonly BACK_SIZE: number = 40;
  public static readonly TOUCH_SIZE: number = 48;
  public static readonly TITLE_SIZE: number = 24;
  public static readonly ICON_SIZE: number = 20;

  /** 供测试入口读取实际设备能力，不以编译 SDK 代替运行环境。 */
  public static describeSupport(): string {
    const version: number = deviceInfo.sdkApiVersion;
    if (version < 26) {
      return `当前系统 API ${version}；沉浸光感需要 API26，当前使用兼容表面。`;
    }
    try {
      const supported: boolean = uiMaterial.isImmersiveMaterialSupported();
      const state: uiMaterial.MaterialState = uiMaterial.getMaterialInfo().state;
      const stateText: string = state === uiMaterial.MaterialState.ENABLE ? '已开启' :
        (state === uiMaterial.MaterialState.DISABLE ? '已关闭' : '系统默认');
      return `当前系统 API ${version}；应用级沉浸光感${stateText}；设备${supported ? '支持' : '不支持'}；` +
        `系统材质档位 ${uiMaterial.getGlobalMaterialLevel()}。`;
    } catch (err) {
      Logger.warn('AppSurface', `Read material support failed: ${JSON.stringify(err)}`);
      return `当前系统 API ${version}；材质能力读取失败，使用兼容表面。`;
    }
  }

  private static material(kind: 'control' | 'toolbar' | 'title' | 'sheet'): uiMaterial.ImmersiveMaterial | undefined {
    if (deviceInfo.sdkApiVersion < 26) {
      return undefined;
    }
    try {
      if (!uiMaterial.isImmersiveMaterialSupported() ||
        uiMaterial.getMaterialInfo().state === uiMaterial.MaterialState.DISABLE) {
        return undefined;
      }
      if (kind === 'control') {
        return new uiMaterial.ImmersiveMaterial({
          style: uiMaterial.ImmersiveStyle.THIN,
          interactive: true,
          lightEffect: {}
        });
      }
      if (kind === 'sheet') {
        return new uiMaterial.ImmersiveMaterial({ style: uiMaterial.ImmersiveStyle.ULTRA_THICK });
      }
      return new uiMaterial.ImmersiveMaterial({
        style: uiMaterial.ImmersiveStyle.THICK,
        applyShadow: kind === 'toolbar'
      });
    } catch (err) {
      Logger.warn('AppSurface', `Use compatible surface: ${JSON.stringify(err)}`);
      return undefined;
    }
  }

  public static controlMaterial(): uiMaterial.ImmersiveMaterial | undefined {
    return AppSurface.material('control');
  }

  /** 仅供原生标题栏或底部 TabBar 内使用，普通正文容器采用兼容表面。 */
  public static toolbarMaterial(): uiMaterial.ImmersiveMaterial | undefined {
    return AppSurface.material('toolbar');
  }

  public static titleOptions(): NavigationTitleOptions {
    const material: uiMaterial.ImmersiveMaterial | undefined = AppSurface.material('title');
    if (material !== undefined) {
      return { barStyle: BarStyle.STANDARD, systemMaterial: material };
    }
    return { barStyle: BarStyle.STANDARD, backgroundColor: ColorConstants.BG_PAGE };
  }

  public static sheetOptions(height: SheetSize | Length, title: string = ''): SheetOptions {
    const material: uiMaterial.ImmersiveMaterial | undefined = AppSurface.material('sheet');
    let options: SheetOptions;
    if (material !== undefined) {
      options = { height: height, dragBar: true, showClose: true, systemMaterial: material };
    } else {
      options = { height: height, dragBar: true, showClose: true, backgroundColor: ColorConstants.BG_CARD };
    }
    if (title !== '') {
      options.title = { title: title };
    }
    return options;
  }
}
