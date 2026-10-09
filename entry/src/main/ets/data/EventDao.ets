import { relationalStore } from '@kit.ArkData';
import { Event } from '../model/Event';
import { DBHelper } from './DBHelper';

const TABLE_NAME: string = 'event';
const COLUMNS: Array<string> = [
  'id', 'name', 'description', 'rule', 'gender_group', 'scope', 'scope_value', 'start_time', 'end_time',
  'register_deadline', 'status', 'created_by', 'host_school', 'is_inter_school', 'cover_key'
];

/**
 * 赛事表数据访问对象。
 */
export class EventDao {
  public async insertEvent(event: Event): Promise<number> {
    const store: relationalStore.RdbStore = DBHelper.getInstance().getStore();
    const values: relationalStore.ValuesBucket = {
      name: event.name,
      description: event.description,
      cover_key: event.coverKey,
      rule: event.rule,
      gender_group: event.genderGroup,
      scope: event.scope,
      scope_value: event.scopeValue,
      host_school: event.hostSchool,
      is_inter_school: event.isInterSchool ? 1 : 0,
      start_time: event.startTime,
      end_time: event.endTime,
      register_deadline: event.registerDeadline,
      status: event.status,
      created_by: event.createdBy
    };
    return await store.insert(TABLE_NAME, values);
  }

  /** 封面只有显式编辑时才写入，避免状态更新或旧表单覆盖管理员的选择。 */
  public async updateEvent(event: Event, updateCover: boolean = false): Promise<number> {
    const store: relationalStore.RdbStore = DBHelper.getInstance().getStore();
    const values: relationalStore.ValuesBucket = {
      name: event.name,
      description: event.description,
      rule: event.rule,
      gender_group: event.genderGroup,
      scope: event.scope,
      scope_value: event.scopeValue,
      host_school: event.hostSchool,
      is_inter_school: event.isInterSchool ? 1 : 0,
      start_time: event.startTime,
      end_time: event.endTime,
      register_deadline: event.registerDeadline,
      status: event.status,
      created_by: event.createdBy
    };
    if (updateCover) {
      values.cover_key = event.coverKey;
    }
    const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates(TABLE_NAME);
    predicates.equalTo('id', event.id);
    return await store.update(values, predicates);
  }

  public async deleteById(id: number): Promise<number> {
    const store: relationalStore.RdbStore = DBHelper.getInstance().getStore();
    const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates(TABLE_NAME);
    predicates.equalTo('id', id);
    return await store.delete(predicates);
  }

  /** 演示学校配置只写归属元数据，不回写可能已变化的报名状态等业务字段。 */
  public async updateSchoolMetadata(id: number, hostSchool: string, isInterSchool: boolean): Promise<number> {
    const store: relationalStore.RdbStore = DBHelper.getInstance().getStore();
    const values: relationalStore.ValuesBucket = {
      host_school: hostSchool,
      is_inter_school: isInterSchool ? 1 : 0
    };
    const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates(TABLE_NAME);
    predicates.equalTo('id', id);
    return await store.update(values, predicates);
  }

  public async findById(id: number): Promise<Event | null> {
    const store: relationalStore.RdbStore = DBHelper.getInstance().getStore();
    const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates(TABLE_NAME);
    predicates.equalTo('id', id);
    const resultSet: relationalStore.ResultSet = await store.query(predicates, COLUMNS);
    return this.readFirstEvent(resultSet);
  }

  public async findAll(): Promise<Array<Event>> {
    const store: relationalStore.RdbStore = DBHelper.getInstance().getStore();
    const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates(TABLE_NAME);
    predicates.orderByDesc('id');
    return await this.queryEvents(predicates);
  }

  public async findByStatus(status: string): Promise<Array<Event>> {
    const store: relationalStore.RdbStore = DBHelper.getInstance().getStore();
    const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates(TABLE_NAME);
    predicates.equalTo('status', status);
    predicates.orderByDesc('id');
    return await this.queryEvents(predicates);
  }

  public async countEvents(): Promise<number> {
    const store: relationalStore.RdbStore = DBHelper.getInstance().getStore();
    const resultSet: relationalStore.ResultSet = await store.querySql('SELECT COUNT(*) AS count FROM event');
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

  private async queryEvents(predicates: relationalStore.RdbPredicates): Promise<Array<Event>> {
    const store: relationalStore.RdbStore = DBHelper.getInstance().getStore();
    const resultSet: relationalStore.ResultSet = await store.query(predicates, COLUMNS);
    const events: Array<Event> = [];
    try {
      while (resultSet.goToNextRow()) {
        events.push(this.readCurrentEvent(resultSet));
      }
    } finally {
      resultSet.close();
    }
    return events;
  }

  private readFirstEvent(resultSet: relationalStore.ResultSet): Event | null {
    let event: Event | null = null;
    try {
      if (resultSet.goToFirstRow()) {
        event = this.readCurrentEvent(resultSet);
      }
    } finally {
      resultSet.close();
    }
    return event;
  }

  private readCurrentEvent(resultSet: relationalStore.ResultSet): Event {
    const event: Event = new Event();
    event.id = resultSet.getLong(resultSet.getColumnIndex('id'));
    event.name = resultSet.getString(resultSet.getColumnIndex('name'));
    event.description = resultSet.getString(resultSet.getColumnIndex('description'));
    event.coverKey = resultSet.getString(resultSet.getColumnIndex('cover_key'));
    event.rule = resultSet.getString(resultSet.getColumnIndex('rule'));
    event.genderGroup = resultSet.getString(resultSet.getColumnIndex('gender_group'));
    event.scope = resultSet.getString(resultSet.getColumnIndex('scope'));
    event.scopeValue = resultSet.getString(resultSet.getColumnIndex('scope_value'));
    event.hostSchool = resultSet.getString(resultSet.getColumnIndex('host_school'));
    event.isInterSchool = resultSet.getLong(resultSet.getColumnIndex('is_inter_school')) === 1;
    event.startTime = resultSet.getString(resultSet.getColumnIndex('start_time'));
    event.endTime = resultSet.getString(resultSet.getColumnIndex('end_time'));
    event.registerDeadline = resultSet.getString(resultSet.getColumnIndex('register_deadline'));
    event.status = resultSet.getString(resultSet.getColumnIndex('status'));
    event.createdBy = resultSet.getLong(resultSet.getColumnIndex('created_by'));
    return event;
  }
}
