import { relationalStore } from '@kit.ArkData';
import { EventTimeSlot } from '../model/EventTimeSlot';
import { DBHelper } from './DBHelper';

const TABLE_NAME: string = 'event_time_slot';
const COLUMNS: Array<string> = ['id', 'event_id', 'venue_id', 'slot_date', 'start_time', 'end_time'];

/**
 * 赛事可用时间段表数据访问对象。
 */
export class EventTimeSlotDao {
  public async insertTimeSlot(slot: EventTimeSlot): Promise<number> {
    const store: relationalStore.RdbStore = DBHelper.getInstance().getStore();
    const values: relationalStore.ValuesBucket = {
      event_id: slot.eventId,
      venue_id: slot.venueId,
      slot_date: slot.slotDate,
      start_time: slot.startTime,
      end_time: slot.endTime
    };
    return await store.insert(TABLE_NAME, values);
  }

  public async deleteById(id: number): Promise<number> {
    const store: relationalStore.RdbStore = DBHelper.getInstance().getStore();
    const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates(TABLE_NAME);
    predicates.equalTo('id', id);
    return await store.delete(predicates);
  }

  public async deleteByEventId(eventId: number): Promise<number> {
    const store: relationalStore.RdbStore = DBHelper.getInstance().getStore();
    const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates(TABLE_NAME);
    predicates.equalTo('event_id', eventId);
    return await store.delete(predicates);
  }

  public async findById(id: number): Promise<EventTimeSlot | null> {
    const store: relationalStore.RdbStore = DBHelper.getInstance().getStore();
    const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates(TABLE_NAME);
    predicates.equalTo('id', id);
    const resultSet: relationalStore.ResultSet = await store.query(predicates, COLUMNS);
    return this.readFirstTimeSlot(resultSet);
  }

  public async findByEventId(eventId: number): Promise<Array<EventTimeSlot>> {
    const store: relationalStore.RdbStore = DBHelper.getInstance().getStore();
    const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates(TABLE_NAME);
    predicates.equalTo('event_id', eventId);
    predicates.orderByAsc('slot_date');
    predicates.orderByAsc('start_time');
    predicates.orderByAsc('id');
    const resultSet: relationalStore.ResultSet = await store.query(predicates, COLUMNS);
    const slots: Array<EventTimeSlot> = [];
    try {
      while (resultSet.goToNextRow()) {
        slots.push(this.readCurrentTimeSlot(resultSet));
      }
    } finally {
      resultSet.close();
    }
    return slots;
  }

  public async countByEventId(eventId: number): Promise<number> {
    const store: relationalStore.RdbStore = DBHelper.getInstance().getStore();
    const resultSet: relationalStore.ResultSet = await store.querySql(
      'SELECT COUNT(*) AS count FROM event_time_slot WHERE event_id = ?', [eventId]);
    return this.readCount(resultSet);
  }

  public async countByVenueId(venueId: number): Promise<number> {
    const store: relationalStore.RdbStore = DBHelper.getInstance().getStore();
    const resultSet: relationalStore.ResultSet = await store.querySql(
      'SELECT COUNT(*) AS count FROM event_time_slot WHERE venue_id = ?', [venueId]);
    return this.readCount(resultSet);
  }

  private readCount(resultSet: relationalStore.ResultSet): number {
    let count: number = 0;
    try {
      if (resultSet.goToFirstRow()) {
        count = resultSet.getLong(resultSet.getColumnIndex('count'));
      }
    } finally {
      resultSet.close();
    }
    return count;
  }

  private readFirstTimeSlot(resultSet: relationalStore.ResultSet): EventTimeSlot | null {
    let slot: EventTimeSlot | null = null;
    try {
      if (resultSet.goToFirstRow()) {
        slot = this.readCurrentTimeSlot(resultSet);
      }
    } finally {
      resultSet.close();
    }
    return slot;
  }

  private readCurrentTimeSlot(resultSet: relationalStore.ResultSet): EventTimeSlot {
    const slot: EventTimeSlot = new EventTimeSlot();
    slot.id = resultSet.getLong(resultSet.getColumnIndex('id'));
    slot.eventId = resultSet.getLong(resultSet.getColumnIndex('event_id'));
    slot.venueId = resultSet.getLong(resultSet.getColumnIndex('venue_id'));
    slot.slotDate = resultSet.getString(resultSet.getColumnIndex('slot_date'));
    slot.startTime = resultSet.getString(resultSet.getColumnIndex('start_time'));
    slot.endTime = resultSet.getString(resultSet.getColumnIndex('end_time'));
    return slot;
  }
}
