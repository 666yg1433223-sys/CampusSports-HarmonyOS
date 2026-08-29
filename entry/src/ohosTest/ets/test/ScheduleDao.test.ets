import { abilityDelegatorRegistry } from '@kit.TestKit';
import { describe, beforeAll, afterAll, it, expect } from '@ohos/hypium';
import { DBHelper } from '../../../main/ets/data/DBHelper';
import { ScheduleDao } from '../../../main/ets/data/ScheduleDao';
import { Schedule } from '../../../main/ets/model/Schedule';

const TEST_EVENT_ID: number = 987654321;
const TEST_EVENT_ITEM_ID: number = 987654322;
const UPDATED_EVENT_ITEM_ID: number = 987654323;

export default function scheduleDaoTest() {
  describe('ScheduleDaoProjectDimension', () => {
    const dao: ScheduleDao = new ScheduleDao();
    let insertedId: number = 0;

    beforeAll(async () => {
      const context = abilityDelegatorRegistry.getAbilityDelegator().getAppContext();
      await DBHelper.getInstance().init(context);
      await dao.deleteByEventItemId(TEST_EVENT_ITEM_ID);
      await dao.deleteByEventItemId(UPDATED_EVENT_ITEM_ID);
    });

    afterAll(async () => {
      await dao.deleteByEventItemId(TEST_EVENT_ITEM_ID);
      await dao.deleteByEventItemId(UPDATED_EVENT_ITEM_ID);
    });

    it('insertReadUpdateFindAndDeleteByEventItem', 0, async () => {
      const schedule: Schedule = new Schedule();
      schedule.eventId = TEST_EVENT_ID;
      schedule.eventItemId = TEST_EVENT_ITEM_ID;
      schedule.round = 1;
      schedule.matchTime = '2099-01-01 00:00';
      schedule.status = Schedule.STATUS_PENDING;

      insertedId = await dao.insertSchedule(schedule);
  expect(insertedId > 0).assertTrue();

      const readSchedule: Schedule | null = await dao.findById(insertedId);
      expect(readSchedule?.eventItemId).assertEqual(TEST_EVENT_ITEM_ID);

      schedule.id = insertedId;
      schedule.eventItemId = UPDATED_EVENT_ITEM_ID;
      const updateCount: number = await dao.updateSchedule(schedule);
      expect(updateCount).assertEqual(1);

      const updatedSchedule: Schedule | null = await dao.findById(insertedId);
      expect(updatedSchedule?.eventItemId).assertEqual(UPDATED_EVENT_ITEM_ID);

      const projectSchedules: Array<Schedule> = await dao.findByEventItemId(UPDATED_EVENT_ITEM_ID);
      expect(projectSchedules.length).assertEqual(1);
      expect(projectSchedules[0].id).assertEqual(insertedId);

      const deleteCount: number = await dao.deleteByEventItemId(UPDATED_EVENT_ITEM_ID);
      expect(deleteCount).assertEqual(1);
      const deletedSchedule: Schedule | null = await dao.findById(insertedId);
      expect(deletedSchedule).assertNull();
    });
  });
}
