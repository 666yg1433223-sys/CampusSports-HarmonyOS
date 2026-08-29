import localUnitTest from './LocalUnit.test';
import scheduleAlgorithmTest from './ScheduleAlgorithm.test';

export default function testsuite() {
  localUnitTest();
  scheduleAlgorithmTest();
}
