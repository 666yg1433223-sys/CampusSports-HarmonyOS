import abilityTest from './Ability.test';
import registrationDisplayTest from './RegistrationDisplay.test';
import scheduleDaoTest from './ScheduleDao.test';

export default function testsuite() {
  abilityTest();
  registrationDisplayTest();
  scheduleDaoTest();
}
