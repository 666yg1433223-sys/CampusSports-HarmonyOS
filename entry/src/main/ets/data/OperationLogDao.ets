import { relationalStore } from '@kit.ArkData';
import { OperationLog } from '../model/OperationLog';
import { DBHelper } from './DBHelper';

const TABLE_NAME: string = 'operation_log';
const COLUMNS: Array<string> =
  ['id', 'operator_id', 'operator_name', 'role', 'action', 'target', 'detail', 'create_time'];

/**
 * 操作日志表数据访问对象：只插入与查询（时间倒序），不做修改/删除。
 */
export class OperationLogDao {
  public async insertLog(log: OperationLog): Promise<number> {
    const store: relationalStore.RdbStore = DBHelper.getInstance().getStore();
    const values: relationalStore.ValuesBucket = {
      operator_id: log.operatorId,
      operator_name: log.operatorName,
      role: log.role,
      action: log.action,
      target: log.target,
      detail: log.detail,
      create_time: log.createTime
    };
    return await store.insert(TABLE_NAME, values);
  }

  /**
   * 查询全部操作日志：按时间倒序，同一分钟按 id 倒序（最简版不分页）。
   */
  public async findAll(): Promise<Array<OperationLog>> {
    const store: relationalStore.RdbStore = DBHelper.getInstance().getStore();
    const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates(TABLE_NAME);
    predicates.orderByDesc('create_time');
    predicates.orderByDesc('id');
    const resultSet: relationalStore.ResultSet = await store.query(predicates, COLUMNS);
    const logs: Array<OperationLog> = [];
    try {
      while (resultSet.goToNextRow()) {
        logs.push(this.readCurrentLog(resultSet));
      }
    } finally {
      resultSet.close();
    }
    return logs;
  }

  private readCurrentLog(resultSet: relationalStore.ResultSet): OperationLog {
    const log: OperationLog = new OperationLog();
    log.id = resultSet.getLong(resultSet.getColumnIndex('id'));
    log.operatorId = resultSet.getLong(resultSet.getColumnIndex('operator_id'));
    log.operatorName = resultSet.getString(resultSet.getColumnIndex('operator_name'));
    log.role = resultSet.getString(resultSet.getColumnIndex('role'));
    log.action = resultSet.getString(resultSet.getColumnIndex('action'));
    log.target = resultSet.getString(resultSet.getColumnIndex('target'));
    log.detail = resultSet.getString(resultSet.getColumnIndex('detail'));
    log.createTime = resultSet.getString(resultSet.getColumnIndex('create_time'));
    return log;
  }
}
