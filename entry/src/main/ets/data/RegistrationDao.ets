import { relationalStore } from '@kit.ArkData';
import { Registration } from '../model/Registration';
import { DBHelper } from './DBHelper';

const TABLE_NAME: string = 'registration';
const COLUMNS: Array<string> =
  ['id', 'event_item_id', 'user_id', 'team_id', 'status', 'created_at', 'reject_reason'];

/**
 * 报名表数据访问对象。
 */
export class RegistrationDao {
  public async insertRegistration(registration: Registration): Promise<number> {
    const store: relationalStore.RdbStore = DBHelper.getInstance().getStore();
    const values: relationalStore.ValuesBucket = {
      event_item_id: registration.eventItemId,
      user_id: registration.userId,
      team_id: registration.teamId,
      status: registration.status,
      created_at: registration.createdAt,
      reject_reason: registration.rejectReason
    };
    return await store.insert(TABLE_NAME, values);
  }

  public async updateRegistration(registration: Registration): Promise<number> {
    const store: relationalStore.RdbStore = DBHelper.getInstance().getStore();
    const values: relationalStore.ValuesBucket = {
      event_item_id: registration.eventItemId,
      user_id: registration.userId,
      team_id: registration.teamId,
      status: registration.status,
      created_at: registration.createdAt,
      reject_reason: registration.rejectReason
    };
    const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates(TABLE_NAME);
    predicates.equalTo('id', registration.id);
    return await store.update(values, predicates);
  }

  public async deleteById(id: number): Promise<number> {
    const store: relationalStore.RdbStore = DBHelper.getInstance().getStore();
    const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates(TABLE_NAME);
    predicates.equalTo('id', id);
    return await store.delete(predicates);
  }

  public async findById(id: number): Promise<Registration | null> {
    const store: relationalStore.RdbStore = DBHelper.getInstance().getStore();
    const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates(TABLE_NAME);
    predicates.equalTo('id', id);
    const resultSet: relationalStore.ResultSet = await store.query(predicates, COLUMNS);
    return this.readFirstRegistration(resultSet);
  }

  public async findByUser(userId: number): Promise<Array<Registration>> {
    const store: relationalStore.RdbStore = DBHelper.getInstance().getStore();
    const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates(TABLE_NAME);
    predicates.equalTo('user_id', userId);
    predicates.orderByDesc('id');
    return await this.queryRegistrations(predicates);
  }

  public async findByEventItem(eventItemId: number): Promise<Array<Registration>> {
    const store: relationalStore.RdbStore = DBHelper.getInstance().getStore();
    const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates(TABLE_NAME);
    predicates.equalTo('event_item_id', eventItemId);
    predicates.orderByAsc('id');
    return await this.queryRegistrations(predicates);
  }

  public async findByEventItemAndUser(eventItemId: number, userId: number): Promise<Registration | null> {
    const store: relationalStore.RdbStore = DBHelper.getInstance().getStore();
    const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates(TABLE_NAME);
    predicates.equalTo('event_item_id', eventItemId);
    predicates.equalTo('user_id', userId);
    const resultSet: relationalStore.ResultSet = await store.query(predicates, COLUMNS);
    return this.readFirstRegistration(resultSet);
  }

  public async countByEventItem(eventItemId: number): Promise<number> {
    const store: relationalStore.RdbStore = DBHelper.getInstance().getStore();
    const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates(TABLE_NAME);
    predicates.equalTo('event_item_id', eventItemId);
    const resultSet: relationalStore.ResultSet = await store.query(predicates, ['id']);
    let count: number = 0;
    try {
      while (resultSet.goToNextRow()) {
        count++;
      }
    } finally {
      resultSet.close();
    }
    return count;
  }

  public async countEffectiveByEventItem(eventItemId: number): Promise<number> {
    const store: relationalStore.RdbStore = DBHelper.getInstance().getStore();
    const resultSet: relationalStore.ResultSet = await store.querySql(
      'SELECT COUNT(*) AS count FROM registration WHERE event_item_id = ? AND status IN (?, ?)',
      [eventItemId, Registration.STATUS_PENDING, Registration.STATUS_APPROVED]);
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

  private async queryRegistrations(predicates: relationalStore.RdbPredicates): Promise<Array<Registration>> {
    const store: relationalStore.RdbStore = DBHelper.getInstance().getStore();
    const resultSet: relationalStore.ResultSet = await store.query(predicates, COLUMNS);
    const registrations: Array<Registration> = [];
    try {
      while (resultSet.goToNextRow()) {
        registrations.push(this.readCurrentRegistration(resultSet));
      }
    } finally {
      resultSet.close();
    }
    return registrations;
  }

  /** 统计指定状态（pending/approved/rejected）的报名数量，供服务卡片/统计页使用。 */
  public async countByStatus(status: string): Promise<number> {
    const store: relationalStore.RdbStore = DBHelper.getInstance().getStore();
    const resultSet: relationalStore.ResultSet =
      await store.querySql('SELECT COUNT(*) AS count FROM registration WHERE status = ?', [status]);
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

  private readFirstRegistration(resultSet: relationalStore.ResultSet): Registration | null {
    let registration: Registration | null = null;
    try {
      if (resultSet.goToFirstRow()) {
        registration = this.readCurrentRegistration(resultSet);
      }
    } finally {
      resultSet.close();
    }
    return registration;
  }

  private readCurrentRegistration(resultSet: relationalStore.ResultSet): Registration {
    const registration: Registration = new Registration();
    registration.id = resultSet.getLong(resultSet.getColumnIndex('id'));
    registration.eventItemId = resultSet.getLong(resultSet.getColumnIndex('event_item_id'));
    registration.userId = resultSet.getLong(resultSet.getColumnIndex('user_id'));
    const teamIndex: number = resultSet.getColumnIndex('team_id');
    registration.teamId = resultSet.isColumnNull(teamIndex) ? null : resultSet.getLong(teamIndex);
    registration.status = resultSet.getString(resultSet.getColumnIndex('status'));
    registration.createdAt = resultSet.getString(resultSet.getColumnIndex('created_at'));
    registration.rejectReason = resultSet.getString(resultSet.getColumnIndex('reject_reason'));
    return registration;
  }
}
