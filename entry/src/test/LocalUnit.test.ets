import { describe, beforeAll, beforeEach, afterEach, afterAll, it, expect } from '@ohos/hypium';
import { ColorConstants } from '../main/ets/common/theme/ColorConstants';
import { RegistrationDisplayUtil } from '../main/ets/common/utils/RegistrationDisplayUtil';
import { Registration } from '../main/ets/model/Registration';

export default function localUnitTest() {
  describe('localUnitTest', () => {
    // Defines a test suite. Two parameters are supported: test suite name and test suite function.
    beforeAll(() => {
      // Presets an action, which is performed only once before all test cases of the test suite start.
      // This API supports only one parameter: preset action function.
    });
    beforeEach(() => {
      // Presets an action, which is performed before each unit test case starts.
      // The number of execution times is the same as the number of test cases defined by **it**.
      // This API supports only one parameter: preset action function.
    });
    afterEach(() => {
      // Presets a clear action, which is performed after each unit test case ends.
      // The number of execution times is the same as the number of test cases defined by **it**.
      // This API supports only one parameter: clear action function.
    });
    afterAll(() => {
      // Presets a clear action, which is performed after all test cases of the test suite end.
      // This API supports only one parameter: clear action function.
    });
    it('assertContain', 0, () => {
      // Defines a test case. This API supports three parameters: test case name, filter parameter, and test case function.
      let a = 'abc';
      let b = 'b';
      // Defines a variety of assertion methods, which are used to declare expected boolean conditions.
      expect(a).assertContain(b);
      expect(a).assertEqual(a);
    });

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
  });
}
