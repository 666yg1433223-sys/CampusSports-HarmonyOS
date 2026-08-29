import { relationalStore } from '@kit.ArkData';
import { TeamMember } from '../model/TeamMember';
import { DBHelper } from './DBHelper';

const TABLE_NAME: string = 'team_member';
const COLUMNS: Array<string> = ['id', 'team_id', 'user_id'];

/**
 * 队伍成员表数据访问对象。
 */
export class TeamMemberDao {
  public async insertTeamMember(member: TeamMember): Promise<number> {
    const store: relationalStore.RdbStore = DBHelper.getInstance().getStore();
    const values: relationalStore.ValuesBucket = {
      team_id: member.teamId,
      user_id: member.userId
    };
    return await store.insert(TABLE_NAME, values);
  }

  public async deleteById(id: number): Promise<number> {
    const store: relationalStore.RdbStore = DBHelper.getInstance().getStore();
    const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates(TABLE_NAME);
    predicates.equalTo('id', id);
    return await store.delete(predicates);
  }

  public async findByTeamId(teamId: number): Promise<Array<TeamMember>> {
    const store: relationalStore.RdbStore = DBHelper.getInstance().getStore();
    const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates(TABLE_NAME);
    predicates.equalTo('team_id', teamId);
    const resultSet: relationalStore.ResultSet = await store.query(predicates, COLUMNS);
    const members: Array<TeamMember> = [];
    try {
      while (resultSet.goToNextRow()) {
        members.push(this.readCurrentMember(resultSet));
      }
    } finally {
      resultSet.close();
    }
    return members;
  }

  public async countByTeamId(teamId: number): Promise<number> {
    const store: relationalStore.RdbStore = DBHelper.getInstance().getStore();
    const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates(TABLE_NAME);
    predicates.equalTo('team_id', teamId);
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

  public async countEffectiveByTeamId(teamId: number): Promise<number> {
    const store: relationalStore.RdbStore = DBHelper.getInstance().getStore();
    const resultSet: relationalStore.ResultSet = await store.querySql(
      'SELECT COUNT(*) AS count FROM team_member m WHERE m.team_id = ? AND EXISTS (' +
        'SELECT 1 FROM registration r WHERE r.team_id = m.team_id AND r.user_id = m.user_id ' +
        'AND r.status IN (?, ?))',
      [teamId, 'pending', 'approved']);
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

  public async countEffectiveByTeamIdExcludingUser(teamId: number, userId: number): Promise<number> {
    const store: relationalStore.RdbStore = DBHelper.getInstance().getStore();
    const resultSet: relationalStore.ResultSet = await store.querySql(
      'SELECT COUNT(*) AS count FROM team_member m WHERE m.team_id = ? AND m.user_id != ? AND EXISTS (' +
        'SELECT 1 FROM registration r WHERE r.team_id = m.team_id AND r.user_id = m.user_id ' +
        'AND r.status IN (?, ?))',
      [teamId, userId, 'pending', 'approved']);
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

  public async deleteByTeamAndUser(teamId: number, userId: number): Promise<number> {
    const store: relationalStore.RdbStore = DBHelper.getInstance().getStore();
    const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates(TABLE_NAME);
    predicates.equalTo('team_id', teamId);
    predicates.equalTo('user_id', userId);
    return await store.delete(predicates);
  }

  public async existsByTeamAndUser(teamId: number, userId: number): Promise<boolean> {
    const store: relationalStore.RdbStore = DBHelper.getInstance().getStore();
    const predicates: relationalStore.RdbPredicates = new relationalStore.RdbPredicates(TABLE_NAME);
    predicates.equalTo('team_id', teamId);
    predicates.equalTo('user_id', userId);
    const resultSet: relationalStore.ResultSet = await store.query(predicates, ['id']);
    let exists: boolean = false;
    try {
      exists = resultSet.goToFirstRow();
    } finally {
      resultSet.close();
    }
    return exists;
  }

  private readCurrentMember(resultSet: relationalStore.ResultSet): TeamMember {
    const member: TeamMember = new TeamMember();
    member.id = resultSet.getLong(resultSet.getColumnIndex('id'));
    member.teamId = resultSet.getLong(resultSet.getColumnIndex('team_id'));
    member.userId = resultSet.getLong(resultSet.getColumnIndex('user_id'));
    return member;
  }
}
