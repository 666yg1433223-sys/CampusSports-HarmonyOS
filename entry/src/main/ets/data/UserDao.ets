import { relationalStore } from '@kit.ArkData';
import { User } from '../model/User';
import { DBHelper } from './DBHelper';

const USER_TABLE_NAME: string = 'user';
const USER_COLUMNS: Array<string> =
  ['id', 'account', 'password', 'name', 'college', 'school', 'role', 'class_name', 'grade_major', 'enabled'];

/**
 * 用户表数据访问对象：增删改查，仅处理数据，不含业务校验。
 */
export class UserDao {
  public async insertUser(user: User): Promise<number> {
    const store: relationalStore.RdbStore = DBHelper.getInstance().getStore();
    const values: relationalStore.ValuesBucket = {
      account: user.account,
      password: user.password,
      name: user.name,
      college: user.college,
      school: user.school,
      role: user.role,
      class_name: user.className,
      grade_major: user.gradeMajor,
      enabled: user.enabled ? 1 : 0
    };
    return await store.insert(USER_TABLE_NAME, values);
  }

  public async updateUser(user: User): Promise<number> {
    const store: relationalStore.RdbStore = DBHelper.getInstance().getStore();
    const values: relationalStore.ValuesBucket = {
      account: user.account,
      password: user.password,
      name: user.name,
      college: user.college,
      school: user.school,
      role: user.role,
      class_name: user.className,
      grade_major: user.gradeMajor,
      enabled: user.enabled ? 1 : 0
    };
    const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates(USER_TABLE_NAME);
    predicates.equalTo('id', user.id);
    return await store.update(values, predicates);
  }

  public async deleteById(id: number): Promise<number> {
    const store: relationalStore.RdbStore = DBHelper.getInstance().getStore();
    const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates(USER_TABLE_NAME);
    predicates.equalTo('id', id);
    return await store.delete(predicates);
  }

  /**
   * 更新账号启用状态（不触碰其他字段）。
   */
  public async updateEnabled(id: number, enabled: boolean): Promise<number> {
    const store: relationalStore.RdbStore = DBHelper.getInstance().getStore();
    const values: relationalStore.ValuesBucket = {
      enabled: enabled ? 1 : 0
    };
    const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates(USER_TABLE_NAME);
    predicates.equalTo('id', id);
    return await store.update(values, predicates);
  }

  public async findById(id: number): Promise<User | null> {
    const store: relationalStore.RdbStore = DBHelper.getInstance().getStore();
    const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates(USER_TABLE_NAME);
    predicates.equalTo('id', id);
    const resultSet: relationalStore.ResultSet = await store.query(predicates, USER_COLUMNS);
    return this.readFirstUser(resultSet);
  }

  public async findByAccount(account: string): Promise<User | null> {
    const store: relationalStore.RdbStore = DBHelper.getInstance().getStore();
    const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates(USER_TABLE_NAME);
    predicates.equalTo('account', account);
    const resultSet: relationalStore.ResultSet = await store.query(predicates, USER_COLUMNS);
    return this.readFirstUser(resultSet);
  }

  public async findAll(): Promise<Array<User>> {
    const store: relationalStore.RdbStore = DBHelper.getInstance().getStore();
    const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates(USER_TABLE_NAME);
    predicates.orderByAsc('id');
    const resultSet: relationalStore.ResultSet = await store.query(predicates, USER_COLUMNS);
    const users: Array<User> = [];
    try {
      while (resultSet.goToNextRow()) {
        users.push(this.readCurrentUser(resultSet));
      }
    } finally {
      resultSet.close();
    }
    return users;
  }

  public async countUsers(): Promise<number> {
    const store: relationalStore.RdbStore = DBHelper.getInstance().getStore();
    const resultSet: relationalStore.ResultSet = await store.querySql('SELECT COUNT(*) AS count FROM user');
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

  private readFirstUser(resultSet: relationalStore.ResultSet): User | null {
    let user: User | null = null;
    try {
      if (resultSet.goToFirstRow()) {
        user = this.readCurrentUser(resultSet);
      }
    } finally {
      resultSet.close();
    }
    return user;
  }

  private readCurrentUser(resultSet: relationalStore.ResultSet): User {
    const user: User = new User();
    user.id = resultSet.getLong(resultSet.getColumnIndex('id'));
    user.account = resultSet.getString(resultSet.getColumnIndex('account'));
    user.password = resultSet.getString(resultSet.getColumnIndex('password'));
    user.name = resultSet.getString(resultSet.getColumnIndex('name'));
    user.college = resultSet.getString(resultSet.getColumnIndex('college'));
    user.school = resultSet.getString(resultSet.getColumnIndex('school'));
    user.role = resultSet.getString(resultSet.getColumnIndex('role'));
    user.className = resultSet.getString(resultSet.getColumnIndex('class_name'));
    user.gradeMajor = resultSet.getString(resultSet.getColumnIndex('grade_major'));
    user.enabled = resultSet.getLong(resultSet.getColumnIndex('enabled')) > 0;
    return user;
  }
}
