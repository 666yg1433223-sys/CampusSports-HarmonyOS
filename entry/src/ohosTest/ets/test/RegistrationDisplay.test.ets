import { describe, it, expect } from '@ohos/hypium';
import { ColorConstants } from '../../../main/ets/common/theme/ColorConstants';
import { RegistrationDisplayUtil } from '../../../main/ets/common/utils/RegistrationDisplayUtil';
import { Registration } from '../../../main/ets/model/Registration';

/**
 * 模块 3：报名状态文案与颜色映射测试。
 * 待审核=WARNING（橙）、已通过=SUCCESS（绿）、已驳回=DANGER（红）。
 */
export default function registrationDisplayTest() {
  describe('registrationDisplayUtil', () => {
    it('statusLabel_pending', 0, () => {
      expect(RegistrationDisplayUtil.getStatusLabel(Registration.STATUS_PENDING)).assertEqual('待审核');
    });

    it('statusLabel_approved', 0, () => {
      expect(RegistrationDisplayUtil.getStatusLabel(Registration.STATUS_APPROVED)).assertEqual('已通过');
    });

    it('statusLabel_rejected', 0, () => {
      expect(RegistrationDisplayUtil.getStatusLabel(Registration.STATUS_REJECTED)).assertEqual('已驳回');
    });

    it('statusColor_pending_usesWarning', 0, () => {
      expect(RegistrationDisplayUtil.getStatusColor(Registration.STATUS_PENDING)).assertEqual(ColorConstants.WARNING);
    });

    it('statusColor_approved_usesSuccess', 0, () => {
      expect(RegistrationDisplayUtil.getStatusColor(Registration.STATUS_APPROVED)).assertEqual(ColorConstants.SUCCESS);
    });

    it('statusColor_rejected_usesDanger', 0, () => {
      expect(RegistrationDisplayUtil.getStatusColor(Registration.STATUS_REJECTED)).assertEqual(ColorConstants.DANGER);
    });
  });
}
