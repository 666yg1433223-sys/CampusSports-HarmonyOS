import { deviceInfo } from '@kit.BasicServicesKit';
import { uiMaterial } from '@kit.ArkUI';
import { AppSurface } from './AppSurface';
import { ColorConstants } from './ColorConstants';

/**
 * 共用操作区与轻控件表面，不叠加自定义边框、阴影和模糊。
 * 普通正文 Row/Column 不在沉浸光感生效区域，默认使用语义底色。
 * 仅 Navigation/NavDestination 标题栏或底部 TabBar 内可传 nativeRegion=true。
 */
export class SurfaceModifier implements AttributeModifier<CommonAttribute> {
  private kind: 'toolbar' | 'control';
  private material: uiMaterial.ImmersiveMaterial | undefined = undefined;

  constructor(kind: 'toolbar' | 'control' = 'toolbar', nativeRegion: boolean = false) {
    this.kind = kind;
    if (nativeRegion && deviceInfo.sdkApiVersion >= 26) {
      this.material = kind === 'control' ? AppSurface.controlMaterial() : AppSurface.toolbarMaterial();
    }
  }

  public applyNormalAttribute(instance: CommonAttribute): void {
    if (deviceInfo.sdkApiVersion >= 26 && this.material !== undefined) {
      instance.systemMaterial(this.material);
    } else {
      instance.backgroundColor(this.kind === 'toolbar' ? ColorConstants.GLASS : ColorConstants.BG_SECONDARY);
    }
  }
}
