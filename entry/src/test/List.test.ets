import localUnitTest from './LocalUnit.test';
import scheduleAlgorithmTest from './ScheduleAlgorithm.test';
import nativeTimePolicyTest from './NativeTimePolicy.test';
import entryRoutePolicyTest from './EntryRoutePolicy.test';

export default function testsuite() {
  localUnitTest();
  scheduleAlgorithmTest();
  nativeTimePolicyTest();
  entryRoutePolicyTest();
}
