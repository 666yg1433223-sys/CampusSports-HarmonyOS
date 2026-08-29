import { relationalStore } from '@kit.ArkData';
import { Schedule } from '../model/Schedule';
import { DBHelper } from './DBHelper';

const TABLE_NAME: string = 'schedule';
const COLUMNS: Array<string> = [
  'id', 'event_id', 'event_item_id', 'round', 'team_a_id', 'team_b_id', 'venue_id', 'match_time', 'status'
];

/**
 * 赛程表数据访问对象。
 */
export class ScheduleDao {
  public async insertSchedule(schedule: Schedule): Promise<number> {
    const store: relationalStore.RdbStore = DBHelper.getInstance().getStore();
    const values: relationalStore.ValuesBucket = {
      event_id: schedule.eventId,
      event_item_id: schedule.eventItemId,
      round: schedule.round,
      team_a_id: schedule.teamAId,
      team_b_id: schedule.teamBId,
      venue_id: schedule.venueId,
      match_time: schedule.matchTime,
      status: schedule.status
    };
    return await store.insert(TABLE_NAME, values);
  }

  public async updateSchedule(schedule: Schedule): Promise<number> {
    const store: relationalStore.RdbStore = DBHelper.getInstance().getStore();
    const values: relationalStore.ValuesBucket = {
      event_id: schedule.eventId,
      event_item_id: schedule.eventItemId,
      round: schedule.round,
      team_a_id: schedule.teamAId,
      team_b_id: schedule.teamBId,
      venue_id: schedule.venueId,
      match_time: schedule.matchTime,
      status: schedule.status
    };
    const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates(TABLE_NAME);
    predicates.equalTo('id', schedule.id);
    return await store.update(values, predicates);
  }

  public async deleteById(id: number): Promise<number> {
    const store: relationalStore.RdbStore = DBHelper.getInstance().getStore();
    const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates(TABLE_NAME);
    predicates.equalTo('id', id);
    return await store.delete(predicates);
  }

  public async findById(id: number): Promise<Schedule | null> {
    const store: relationalStore.RdbStore = DBHelper.getInstance().getStore();
    const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates(TABLE_NAME);
    predicates.equalTo('id', id);
    const resultSet: relationalStore.ResultSet = await store.query(predicates, COLUMNS);
    return this.readFirstSchedule(resultSet);
  }

  public async findByEventId(eventId: number): Promise<Array<Schedule>> {
    const store: relationalStore.RdbStore = DBHelper.getInstance().getStore();
    const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates(TABLE_NAME);
    predicates.equalTo('event_id', eventId);
    predicates.orderByAsc('round');
    const resultSet: relationalStore.ResultSet = await store.query(predicates, COLUMNS);
    const schedules: Array<Schedule> = [];
    try {
      while (resultSet.goToNextRow()) {
        schedules.push(this.readCurrentSchedule(resultSet));
      }
    } finally {
      resultSet.close();
    }
    return schedules;
  }

  public async findByEventItemId(eventItemId: number): Promise<Array<Schedule>> {
    const store: relationalStore.RdbStore = DBHelper.getInstance().getStore();
    const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates(TABLE_NAME);
    predicates.equalTo('event_item_id', eventItemId);
    predicates.orderByAsc('round');
    const resultSet: relationalStore.ResultSet = await store.query(predicates, COLUMNS);
    const schedules: Array<Schedule> = [];
    try {
      while (resultSet.goToNextRow()) {
        schedules.push(this.readCurrentSchedule(resultSet));
      }
    } finally {
      resultSet.close();
    }
    return schedules;
  }

  public async deleteByEventItemId(eventItemId: number): Promise<number> {
    const store: relationalStore.RdbStore = DBHelper.getInstance().getStore();
    const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates(TABLE_NAME);
    predicates.equalTo('event_item_id', eventItemId);
    return await store.delete(predicates);
  }

  /** 统计已排期（scheduled）的赛程场次，供服务卡片/统计页使用。 */
  public async countScheduled(): Promise<number> {
    const store: relationalStore.RdbStore = DBHelper.getInstance().getStore();
    const resultSet: relationalStore.ResultSet =
      await store.querySql('SELECT COUNT(*) AS count FROM schedule WHERE status = ?', ['scheduled']);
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

  private readFirstSchedule(resultSet: relationalStore.ResultSet): Schedule | null {
    let schedule: Schedule | null = null;
    try {
      if (resultSet.goToFirstRow()) {
        schedule = this.readCurrentSchedule(resultSet);
      }
    } finally {
      resultSet.close();
    }
    return schedule;
  }

  private readCurrentSchedule(resultSet: relationalStore.ResultSet): Schedule {
    const schedule: Schedule = new Schedule();
    schedule.id = resultSet.getLong(resultSet.getColumnIndex('id'));
    schedule.eventId = resultSet.getLong(resultSet.getColumnIndex('event_id'));
    schedule.eventItemId = this.readNullableId(resultSet, 'event_item_id');
    schedule.round = resultSet.getLong(resultSet.getColumnIndex('round'));
    schedule.teamAId = this.readNullableId(resultSet, 'team_a_id');
    schedule.teamBId = this.readNullableId(resultSet, 'team_b_id');
    schedule.venueId = this.readNullableId(resultSet, 'venue_id');
    schedule.matchTime = resultSet.getString(resultSet.getColumnIndex('match_time'));
    schedule.status = resultSet.getString(resultSet.getColumnIndex('status'));
    return schedule;
  }

  private readNullableId(resultSet: relationalStore.ResultSet, columnName: string): number | null {
    const index: number = resultSet.getColumnIndex(columnName);
    return resultSet.isColumnNull(index) ? null : resultSet.getLong(index);
  }
}
