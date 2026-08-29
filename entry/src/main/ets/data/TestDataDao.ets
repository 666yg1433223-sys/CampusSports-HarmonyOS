import { DBHelper } from './DBHelper';

/**
 * 测试数据清理访问对象：仅被测试造数服务使用。
 * 清空业务表（保留 user 表，账号与登录态不受影响）。
 */
export class TestDataDao {
  private static readonly BUSINESS_TABLES: Array<string> = [
    'match_result',
    'schedule',
    'event_time_slot',
    'registration',
    'team_member',
    'team',
    'event_item',
    'event',
    'venue'
  ];

  public async resetBusinessData(): Promise<void> {
    const store = DBHelper.getInstance().getStore();
    for (const table of TestDataDao.BUSINESS_TABLES) {
      await store.executeSql(`DELETE FROM ${table}`);
    }
  }
}
