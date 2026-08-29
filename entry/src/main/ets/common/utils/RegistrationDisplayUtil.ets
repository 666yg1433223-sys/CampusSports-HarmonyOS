import { ColorConstants } from '../theme/ColorConstants';
import { Registration } from '../../model/Registration';

/**
 * 报名展示工具：把报名状态枚举转换为界面文案/颜色。
 * 状态色遵循《毕设 UI 风格规范》：待审核=WARNING，已通过=SUCCESS，已驳回=DANGER。
 */
export class RegistrationDisplayUtil {
  public static getStatusLabel(status: string): string {
    if (status === Registration.STATUS_PENDING) {
      return '待审核';
    }
    if (status === Registration.STATUS_APPROVED) {
      return '已通过';
    }
    if (status === Registration.STATUS_REJECTED) {
      return '已驳回';
    }
    return '未知状态';
  }

  public static getStatusColor(status: string): ResourceColor {
    if (status === Registration.STATUS_PENDING) {
      return ColorConstants.WARNING;
    }
    if (status === Registration.STATUS_APPROVED) {
      return ColorConstants.SUCCESS;
    }
    if (status === Registration.STATUS_REJECTED) {
      return ColorConstants.DANGER;
    }
    return ColorConstants.TEXT_WEAK;
  }
}
