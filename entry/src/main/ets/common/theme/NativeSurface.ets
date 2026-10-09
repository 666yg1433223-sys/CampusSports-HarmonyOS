import { uiMaterial } from '@kit.ArkUI';
import { AppSurface } from './AppSurface';

/** 保留设置页既有入口，所有原生材质与兼容逻辑统一由 AppSurface 管理。 */
export class NativeSurface {
  public static describeSupport(): string {
    return AppSurface.describeSupport();
  }

  public static settingsControlMaterial(): uiMaterial.ImmersiveMaterial | undefined {
    return AppSurface.controlMaterial();
  }

  public static settingsTitleOptions(): NavigationTitleOptions {
    return AppSurface.titleOptions();
  }

  public static passwordSheetOptions(): SheetOptions {
    return AppSurface.sheetOptions(SheetSize.FIT_CONTENT, '修改密码');
  }
}
