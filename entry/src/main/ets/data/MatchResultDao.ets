import { relationalStore } from '@kit.ArkData';
import { MatchResult } from '../model/MatchResult';
import { DBHelper } from './DBHelper';

const TABLE_NAME: string = 'match_result';
const COLUMNS: Array<string> = ['id', 'schedule_id', 'score_a', 'score_b', 'winner_team_id', 'recorded_at'];

/**
 * 比赛结果表数据访问对象。
 */
export class MatchResultDao {
  public async insertMatchResult(result: MatchResult): Promise<number> {
    const store: relationalStore.RdbStore = DBHelper.getInstance().getStore();
    const values: relationalStore.ValuesBucket = {
      schedule_id: result.scheduleId,
      score_a: result.scoreA,
      score_b: result.scoreB,
      winner_team_id: result.winnerTeamId,
      recorded_at: result.recordedAt
    };
    return await store.insert(TABLE_NAME, values);
  }

  public async updateMatchResult(result: MatchResult): Promise<number> {
    const store: relationalStore.RdbStore = DBHelper.getInstance().getStore();
    const values: relationalStore.ValuesBucket = {
      schedule_id: result.scheduleId,
      score_a: result.scoreA,
      score_b: result.scoreB,
      winner_team_id: result.winnerTeamId,
      recorded_at: result.recordedAt
    };
    const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates(TABLE_NAME);
    predicates.equalTo('id', result.id);
    return await store.update(values, predicates);
  }

  public async deleteById(id: number): Promise<number> {
    const store: relationalStore.RdbStore = DBHelper.getInstance().getStore();
    const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates(TABLE_NAME);
    predicates.equalTo('id', id);
    return await store.delete(predicates);
  }

  public async deleteByScheduleIds(scheduleIds: Array<number>): Promise<number> {
    let deletedCount: number = 0;
    for (const scheduleId of scheduleIds) {
      const store: relationalStore.RdbStore = DBHelper.getInstance().getStore();
      const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates(TABLE_NAME);
      predicates.equalTo('schedule_id', scheduleId);
      deletedCount += await store.delete(predicates);
    }
    return deletedCount;
  }

  public async findByScheduleId(scheduleId: number): Promise<MatchResult | null> {
    const store: relationalStore.RdbStore = DBHelper.getInstance().getStore();
    const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates(TABLE_NAME);
    predicates.equalTo('schedule_id', scheduleId);
    const resultSet: relationalStore.ResultSet = await store.query(predicates, COLUMNS);
    let result: MatchResult | null = null;
    try {
      if (resultSet.goToFirstRow()) {
        result = this.readCurrentResult(resultSet);
      }
    } finally {
      resultSet.close();
    }
    return result;
  }

  private readCurrentResult(resultSet: relationalStore.ResultSet): MatchResult {
    const result: MatchResult = new MatchResult();
    result.id = resultSet.getLong(resultSet.getColumnIndex('id'));
    result.scheduleId = resultSet.getLong(resultSet.getColumnIndex('schedule_id'));
    result.scoreA = this.readNullableNumber(resultSet, 'score_a');
    result.scoreB = this.readNullableNumber(resultSet, 'score_b');
    result.winnerTeamId = this.readNullableNumber(resultSet, 'winner_team_id');
    result.recordedAt = resultSet.getString(resultSet.getColumnIndex('recorded_at'));
    return result;
  }

  private readNullableNumber(resultSet: relationalStore.ResultSet, columnName: string): number | null {
    const index: number = resultSet.getColumnIndex(columnName);
    return resultSet.isColumnNull(index) ? null : resultSet.getLong(index);
  }
}
