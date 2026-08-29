import { relationalStore } from '@kit.ArkData';
import { Team } from '../model/Team';
import { DBHelper } from './DBHelper';

const TABLE_NAME: string = 'team';
const COLUMNS: Array<string> = ['id', 'event_item_id', 'name', 'captain_id'];

/**
 * 队伍表数据访问对象。
 */
export class TeamDao {
  public async insertTeam(team: Team): Promise<number> {
    const store: relationalStore.RdbStore = DBHelper.getInstance().getStore();
    const values: relationalStore.ValuesBucket = {
      event_item_id: team.eventItemId,
      name: team.name,
      captain_id: team.captainId
    };
    return await store.insert(TABLE_NAME, values);
  }

  public async updateTeam(team: Team): Promise<number> {
    const store: relationalStore.RdbStore = DBHelper.getInstance().getStore();
    const values: relationalStore.ValuesBucket = {
      event_item_id: team.eventItemId,
      name: team.name,
      captain_id: team.captainId
    };
    const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates(TABLE_NAME);
    predicates.equalTo('id', team.id);
    return await store.update(values, predicates);
  }

  public async deleteById(id: number): Promise<number> {
    const store: relationalStore.RdbStore = DBHelper.getInstance().getStore();
    const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates(TABLE_NAME);
    predicates.equalTo('id', id);
    return await store.delete(predicates);
  }

  public async findById(id: number): Promise<Team | null> {
    const store: relationalStore.RdbStore = DBHelper.getInstance().getStore();
    const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates(TABLE_NAME);
    predicates.equalTo('id', id);
    const resultSet: relationalStore.ResultSet = await store.query(predicates, COLUMNS);
    return this.readFirstTeam(resultSet);
  }

  public async findByEventItemId(eventItemId: number): Promise<Array<Team>> {
    const store: relationalStore.RdbStore = DBHelper.getInstance().getStore();
    const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates(TABLE_NAME);
    predicates.equalTo('event_item_id', eventItemId);
    predicates.orderByAsc('id');
    const resultSet: relationalStore.ResultSet = await store.query(predicates, COLUMNS);
    const teams: Array<Team> = [];
    try {
      while (resultSet.goToNextRow()) {
        teams.push(this.readCurrentTeam(resultSet));
      }
    } finally {
      resultSet.close();
    }
    return teams;
  }

  public async countByEventItemId(eventItemId: number): Promise<number> {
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

  public async countEffectiveByEventItemId(eventItemId: number): Promise<number> {
    const store: relationalStore.RdbStore = DBHelper.getInstance().getStore();
    const resultSet: relationalStore.ResultSet = await store.querySql(
      'SELECT COUNT(*) AS count FROM team t WHERE t.event_item_id = ? AND EXISTS (' +
        'SELECT 1 FROM registration r WHERE r.team_id = t.id AND r.status IN (?, ?))',
      [eventItemId, 'pending', 'approved']);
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

  private readFirstTeam(resultSet: relationalStore.ResultSet): Team | null {
    let team: Team | null = null;
    try {
      if (resultSet.goToFirstRow()) {
        team = this.readCurrentTeam(resultSet);
      }
    } finally {
      resultSet.close();
    }
    return team;
  }

  private readCurrentTeam(resultSet: relationalStore.ResultSet): Team {
    const team: Team = new Team();
    team.id = resultSet.getLong(resultSet.getColumnIndex('id'));
    team.eventItemId = resultSet.getLong(resultSet.getColumnIndex('event_item_id'));
    team.name = resultSet.getString(resultSet.getColumnIndex('name'));
    team.captainId = resultSet.getLong(resultSet.getColumnIndex('captain_id'));
    return team;
  }
}
