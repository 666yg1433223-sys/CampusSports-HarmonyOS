import { common } from '@kit.AbilityKit';
import { relationalStore } from '@kit.ArkData';
import { Logger } from '../common/utils/Logger';

const DB_NAME: string = 'CampusSports.db';
const DB_TAG: string = 'DBHelper';
const USER_TABLE_NAME: string = 'user';
const REGISTRATION_TABLE_NAME: string = 'registration';
const EVENT_TABLE_NAME: string = 'event';
const EVENT_ITEM_TABLE_NAME: string = 'event_item';
const ANNOUNCEMENT_TABLE_NAME: string = 'event_announcement';
const OPERATION_LOG_TABLE_NAME: string = 'operation_log';
const SCHEDULE_TABLE_NAME: string = 'schedule';

const CREATE_TABLE_SQLS: Array<string> = [
  `CREATE TABLE IF NOT EXISTS user (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    account TEXT NOT NULL UNIQUE,
    password TEXT NOT NULL,
    name TEXT NOT NULL,
    college TEXT NOT NULL DEFAULT '',
    school TEXT NOT NULL DEFAULT '南宁学院',
    role TEXT NOT NULL,
    class_name TEXT NOT NULL DEFAULT '',
    grade_major TEXT NOT NULL DEFAULT '',
    enabled INTEGER NOT NULL DEFAULT 1
  )`,
  `CREATE TABLE IF NOT EXISTS event (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    name TEXT NOT NULL,
    description TEXT NOT NULL DEFAULT '',
    cover_key TEXT NOT NULL DEFAULT '',
    rule TEXT NOT NULL DEFAULT '',
    gender_group TEXT NOT NULL DEFAULT '',
    scope TEXT NOT NULL DEFAULT 'all',
    scope_value TEXT NOT NULL DEFAULT '',
    host_school TEXT NOT NULL DEFAULT '',
    is_inter_school INTEGER NOT NULL DEFAULT 0,
    start_time TEXT NOT NULL DEFAULT '',
    end_time TEXT NOT NULL DEFAULT '',
    register_deadline TEXT NOT NULL DEFAULT '',
    status TEXT NOT NULL,
    created_by INTEGER NOT NULL DEFAULT 0
  )`,
  `CREATE TABLE IF NOT EXISTS event_item (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    event_id INTEGER NOT NULL,
    name TEXT NOT NULL,
    type TEXT NOT NULL,
    format_code TEXT NOT NULL DEFAULT '',
    max_participants INTEGER NOT NULL DEFAULT 0,
    team_size_limit INTEGER NOT NULL DEFAULT 1
  )`,
  `CREATE TABLE IF NOT EXISTS team (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    event_item_id INTEGER NOT NULL,
    name TEXT NOT NULL,
    captain_id INTEGER NOT NULL
  )`,
  `CREATE TABLE IF NOT EXISTS team_member (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    team_id INTEGER NOT NULL,
    user_id INTEGER NOT NULL,
    UNIQUE(team_id, user_id)
  )`,
  `CREATE TABLE IF NOT EXISTS registration (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    event_item_id INTEGER NOT NULL,
    user_id INTEGER NOT NULL,
    team_id INTEGER,
    status TEXT NOT NULL,
    created_at TEXT NOT NULL DEFAULT '',
    reject_reason TEXT NOT NULL DEFAULT '',
    UNIQUE(event_item_id, user_id)
  )`,
  `CREATE TABLE IF NOT EXISTS venue (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    name TEXT NOT NULL,
    location TEXT NOT NULL DEFAULT ''
  )`,
  `CREATE TABLE IF NOT EXISTS event_time_slot (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    event_id INTEGER NOT NULL,
    venue_id INTEGER NOT NULL,
    slot_date TEXT NOT NULL,
    start_time TEXT NOT NULL,
    end_time TEXT NOT NULL
  )`,
  `CREATE TABLE IF NOT EXISTS schedule (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    event_id INTEGER NOT NULL,
    event_item_id INTEGER,
    round INTEGER NOT NULL,
    team_a_id INTEGER,
    team_b_id INTEGER,
    venue_id INTEGER,
    match_time TEXT NOT NULL DEFAULT '',
    status TEXT NOT NULL
  )`,
  `CREATE TABLE IF NOT EXISTS match_result (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    schedule_id INTEGER NOT NULL UNIQUE,
    score_a INTEGER,
    score_b INTEGER,
    winner_team_id INTEGER,
    recorded_at TEXT NOT NULL DEFAULT ''
  )`,
  `CREATE TABLE IF NOT EXISTS event_announcement (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    event_id INTEGER NOT NULL,
    title TEXT NOT NULL,
    content TEXT NOT NULL DEFAULT '',
    create_time TEXT NOT NULL DEFAULT '',
    is_top INTEGER NOT NULL DEFAULT 0
  )`,
  `CREATE TABLE IF NOT EXISTS operation_log (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    operator_id INTEGER NOT NULL DEFAULT 0,
    operator_name TEXT NOT NULL DEFAULT '',
    role TEXT NOT NULL DEFAULT '',
    action TEXT NOT NULL DEFAULT '',
    target TEXT NOT NULL DEFAULT '',
    detail TEXT NOT NULL DEFAULT '',
    create_time TEXT NOT NULL DEFAULT ''
  )`
];

/**
 * 本地 RDB 初始化单例：负责创建数据库与用户表。
 * 其他模块后续可复用 init() 继续建表。
 */
export class DBHelper {
  private static instance: DBHelper | null = null;
  private rdbStore: relationalStore.RdbStore | null = null;
  private initPromise: Promise<void> | null = null;

  public static getInstance(): DBHelper {
    if (DBHelper.instance === null) {
      DBHelper.instance = new DBHelper();
    }
    return DBHelper.instance;
  }

  /**
   * 初始化数据库，重复调用只执行一次。
   */
  public init(context: common.Context): Promise<void> {
    if (this.initPromise === null) {
      this.initPromise = this.doInit(context);
    }
    return this.initPromise;
  }

  /**
   * 获取 RdbStore，必须在 init 成功后调用。
   */
  public getStore(): relationalStore.RdbStore {
    if (this.rdbStore === null) {
      throw new Error('DBHelper has not been initialized.');
    }
    return this.rdbStore;
  }

  public async runInTransaction<T>(operation: () => Promise<T>): Promise<T> {
    const store: relationalStore.RdbStore = this.getStore();
    store.beginTransaction();
    try {
      const result: T = await operation();
      store.commit();
      return result;
    } catch (err) {
      const originalError: Error = err instanceof Error ? err : new Error(`${err}`);
      try {
        store.rollBack();
      } catch (rollbackErr) {
        Logger.error(DB_TAG, `RDB rollback failed: ${JSON.stringify(rollbackErr)}`);
      }
      throw originalError;
    }
  }

  /**
   * 当前数据库文件完整路径（关系型数据库固定存放在 databaseDir/rdb 下）。
   */
  public getDatabaseFilePath(context: common.Context): string {
    return `${context.databaseDir}/rdb/${DB_NAME}`;
  }

  /**
   * 关闭当前数据库连接并重置初始化状态，供备份/恢复整库文件时使用；
   * 之后再次调用 init() 会重新打开数据库。
   */
  public async closeStore(): Promise<void> {
    if (this.rdbStore !== null) {
      await this.rdbStore.close();
    }
    this.rdbStore = null;
    this.initPromise = null;
    Logger.info(DB_TAG, 'RDB store closed for file maintenance.');
  }

  private async doInit(context: common.Context): Promise<void> {
    try {
      const config: relationalStore.StoreConfig = {
        name: DB_NAME,
        securityLevel: relationalStore.SecurityLevel.S1
      };
      this.rdbStore = await relationalStore.getRdbStore(context, config);
      for (const sql of CREATE_TABLE_SQLS) {
        await this.rdbStore.executeSql(sql);
      }
      await this.ensureUserColumns();
      await this.ensureRegistrationColumns();
      await this.ensureEventColumns();
      await this.ensureEventItemColumns();
      await this.ensureAnnouncementColumns();
      await this.ensureScheduleColumns();
      Logger.info(DB_TAG, 'RDB initialized, all tables ready.');
    } catch (err) {
      this.rdbStore = null;
      this.initPromise = null;
      Logger.error(DB_TAG, `Init RDB failed: ${JSON.stringify(err)}`);
      throw new Error(`Init RDB failed: ${JSON.stringify(err)}`);
    }
  }

  /**
   * 旧项目保留自定义形式，只新增字段，不根据名称或名单人数改写赛制。
   */
  private async ensureEventItemColumns(): Promise<void> {
    const resultSet: relationalStore.ResultSet =
      await this.getStore().querySql(`PRAGMA table_info(${EVENT_ITEM_TABLE_NAME})`);
    let hasFormatCode: boolean = false;
    try {
      while (resultSet.goToNextRow()) {
        if (resultSet.getString(resultSet.getColumnIndex('name')) === 'format_code') {
          hasFormatCode = true;
        }
      }
    } finally {
      resultSet.close();
    }
    if (!hasFormatCode) {
      await this.getStore().executeSql(
        `ALTER TABLE ${EVENT_ITEM_TABLE_NAME} ADD COLUMN format_code TEXT NOT NULL DEFAULT ''`);
      Logger.info(DB_TAG, 'Migrated event item table: added format_code, existing items remain custom.');
    }
  }

  /** 旧库 user 表缺少的列通过 ALTER TABLE 补齐，保留已有用户。 */
  private async ensureUserColumns(): Promise<void> {
    const requiredColumns: Map<string, string> = new Map([
      ['name', 'TEXT NOT NULL DEFAULT \'\''],
      ['college', 'TEXT NOT NULL DEFAULT \'\''],
      ['school', 'TEXT NOT NULL DEFAULT \'南宁学院\''],
      ['class_name', 'TEXT NOT NULL DEFAULT \'\''],
      ['grade_major', 'TEXT NOT NULL DEFAULT \'\''],
      ['enabled', 'INTEGER NOT NULL DEFAULT 1']
    ]);
    const existingColumns: Set<string> = new Set();
    const resultSet: relationalStore.ResultSet =
      await this.getStore().querySql(`PRAGMA table_info(${USER_TABLE_NAME})`);
    try {
      while (resultSet.goToNextRow()) {
        const columnName: string = resultSet.getString(resultSet.getColumnIndex('name'));
        existingColumns.add(columnName);
      }
    } finally {
      resultSet.close();
    }
    const missingColumns: Array<string> = [];
    requiredColumns.forEach((definition: string, columnName: string): void => {
      if (!existingColumns.has(columnName)) {
        missingColumns.push(`${columnName} ${definition}`);
      }
    });
    for (const columnSql of missingColumns) {
      await this.getStore().executeSql(`ALTER TABLE ${USER_TABLE_NAME} ADD COLUMN ${columnSql}`);
      Logger.info(DB_TAG, `Migrated user table: added column ${columnSql}`);
    }
    if (missingColumns.length === 0) {
      Logger.info(DB_TAG, 'User table columns are up to date.');
    }
  }

  /**
   * 旧库升级：老版本 registration 表缺少的列通过 ALTER TABLE 补齐，已有数据不丢失。
   */
  private async ensureRegistrationColumns(): Promise<void> {
    const requiredColumns: Map<string, string> = new Map([
      ['reject_reason', 'TEXT NOT NULL DEFAULT \'\'']
    ]);
    const existingColumns: Set<string> = new Set();
    const resultSet: relationalStore.ResultSet =
      await this.getStore().querySql(`PRAGMA table_info(${REGISTRATION_TABLE_NAME})`);
    try {
      while (resultSet.goToNextRow()) {
        const columnName: string = resultSet.getString(resultSet.getColumnIndex('name'));
        existingColumns.add(columnName);
      }
    } finally {
      resultSet.close();
    }
    const missingColumns: Array<string> = [];
    requiredColumns.forEach((definition: string, columnName: string): void => {
      if (!existingColumns.has(columnName)) {
        missingColumns.push(`${columnName} ${definition}`);
      }
    });
    for (const columnSql of missingColumns) {
      await this.getStore().executeSql(`ALTER TABLE ${REGISTRATION_TABLE_NAME} ADD COLUMN ${columnSql}`);
      Logger.info(DB_TAG, `Migrated registration table: added column ${columnSql}`);
    }
    if (missingColumns.length === 0) {
      Logger.info(DB_TAG, 'Registration table columns are up to date.');
    }
  }

  /**
   * 旧库升级：老版本 event 表缺少的列通过 ALTER TABLE 补齐，已有数据不丢失。
   */
  private async ensureEventColumns(): Promise<void> {
    const requiredColumns: Map<string, string> = new Map([
      ['cover_key', 'TEXT NOT NULL DEFAULT \'\''],
      ['rule', 'TEXT NOT NULL DEFAULT \'\''],
      ['gender_group', 'TEXT NOT NULL DEFAULT \'\''],
      ['scope', 'TEXT NOT NULL DEFAULT \'all\''],
      ['scope_value', 'TEXT NOT NULL DEFAULT \'\''],
      ['host_school', 'TEXT NOT NULL DEFAULT \'\''],
      ['is_inter_school', 'INTEGER NOT NULL DEFAULT 0']
    ]);
    const existingColumns: Set<string> = new Set();
    const resultSet: relationalStore.ResultSet =
      await this.getStore().querySql(`PRAGMA table_info(${EVENT_TABLE_NAME})`);
    try {
      while (resultSet.goToNextRow()) {
        const columnName: string = resultSet.getString(resultSet.getColumnIndex('name'));
        existingColumns.add(columnName);
      }
    } finally {
      resultSet.close();
    }
    const missingColumns: Array<string> = [];
    requiredColumns.forEach((definition: string, columnName: string): void => {
      if (!existingColumns.has(columnName)) {
        missingColumns.push(`${columnName} ${definition}`);
      }
    });
    for (const columnSql of missingColumns) {
      await this.getStore().executeSql(`ALTER TABLE ${EVENT_TABLE_NAME} ADD COLUMN ${columnSql}`);
      Logger.info(DB_TAG, `Migrated event table: added column ${columnSql}`);
    }
    if (missingColumns.length === 0) {
      Logger.info(DB_TAG, 'Event table columns are up to date.');
    }
    // 仅按真实创建者补齐空归属；无法关联的旧记录保留未知，避免落入任意学校。
    await this.getStore().executeSql(`
      UPDATE ${EVENT_TABLE_NAME}
      SET host_school = (
        SELECT TRIM(school) FROM ${USER_TABLE_NAME} WHERE ${USER_TABLE_NAME}.id = ${EVENT_TABLE_NAME}.created_by)
      WHERE TRIM(COALESCE(host_school, '')) = ''
        AND EXISTS (SELECT 1 FROM ${USER_TABLE_NAME}
          WHERE ${USER_TABLE_NAME}.id = ${EVENT_TABLE_NAME}.created_by
            AND TRIM(COALESCE(school, '')) != '')`);
  }

  /**
   * 旧库升级：老版本 event_announcement 表缺少的列通过 ALTER TABLE 补齐，已有数据不丢失。
   */
  private async ensureAnnouncementColumns(): Promise<void> {
    const requiredColumns: Map<string, string> = new Map([
      ['is_top', 'INTEGER NOT NULL DEFAULT 0']
    ]);
    const existingColumns: Set<string> = new Set();
    const resultSet: relationalStore.ResultSet =
      await this.getStore().querySql(`PRAGMA table_info(${ANNOUNCEMENT_TABLE_NAME})`);
    try {
      while (resultSet.goToNextRow()) {
        const columnName: string = resultSet.getString(resultSet.getColumnIndex('name'));
        existingColumns.add(columnName);
      }
    } finally {
      resultSet.close();
    }
    const missingColumns: Array<string> = [];
    requiredColumns.forEach((definition: string, columnName: string): void => {
      if (!existingColumns.has(columnName)) {
        missingColumns.push(`${columnName} ${definition}`);
      }
    });
    for (const columnSql of missingColumns) {
      await this.getStore().executeSql(`ALTER TABLE ${ANNOUNCEMENT_TABLE_NAME} ADD COLUMN ${columnSql}`);
      Logger.info(DB_TAG, `Migrated announcement table: added column ${columnSql}`);
    }
    if (missingColumns.length === 0) {
      Logger.info(DB_TAG, 'Announcement table columns are up to date.');
    }
  }

  /**
   * 旧库升级：为 schedule 增加可空项目归属，并按真实队伍、项目和赛事关系回填。
   * 迁移可重复执行，且只处理尚未归属项目的赛程。
   */
  private async ensureScheduleColumns(): Promise<void> {
    const existingColumns: Set<string> = new Set();
    const resultSet: relationalStore.ResultSet =
      await this.getStore().querySql(`PRAGMA table_info(${SCHEDULE_TABLE_NAME})`);
    try {
      while (resultSet.goToNextRow()) {
        existingColumns.add(resultSet.getString(resultSet.getColumnIndex('name')));
      }
    } finally {
      resultSet.close();
    }
    if (!existingColumns.has('event_item_id')) {
      await this.getStore().executeSql(
        `ALTER TABLE ${SCHEDULE_TABLE_NAME} ADD COLUMN event_item_id INTEGER`);
      Logger.info(DB_TAG, 'Migrated schedule table: added nullable event_item_id column.');
    }

    const migrationCounts: Map<string, number> = await this.queryScheduleMigrationCounts();
    const emptyMatchCount: number = await this.queryScheduleCount(
      'team_a_id IS NULL AND team_b_id IS NULL');
    const teamReferenceMissingCount: number = await this.queryScheduleCount(
      `((team_a_id IS NOT NULL AND NOT EXISTS
          (SELECT 1 FROM team WHERE team.id = schedule.team_a_id))
        OR (team_b_id IS NOT NULL AND NOT EXISTS
          (SELECT 1 FROM team WHERE team.id = schedule.team_b_id)))`);
    const eventItemMissingCount: number = await this.queryScheduleCount(
      `((team_a_id IS NOT NULL AND EXISTS
          (SELECT 1 FROM team WHERE team.id = schedule.team_a_id) AND NOT EXISTS
          (SELECT 1 FROM event_item item JOIN team ON team.event_item_id = item.id
           WHERE team.id = schedule.team_a_id))
        OR (team_b_id IS NOT NULL AND EXISTS
          (SELECT 1 FROM team WHERE team.id = schedule.team_b_id) AND NOT EXISTS
          (SELECT 1 FROM event_item item JOIN team ON team.event_item_id = item.id
           WHERE team.id = schedule.team_b_id)))`);
    const eventMismatchCount: number = await this.queryScheduleCount(
      `((team_a_id IS NOT NULL AND EXISTS
          (SELECT 1 FROM team WHERE team.id = schedule.team_a_id) AND EXISTS
          (SELECT 1 FROM event_item item JOIN team ON team.event_item_id = item.id
           WHERE team.id = schedule.team_a_id) AND
          (SELECT item.event_id FROM event_item item JOIN team ON team.event_item_id = item.id
           WHERE team.id = schedule.team_a_id) != schedule.event_id)
        OR (team_b_id IS NOT NULL AND EXISTS
          (SELECT 1 FROM team WHERE team.id = schedule.team_b_id) AND EXISTS
          (SELECT 1 FROM event_item item JOIN team ON team.event_item_id = item.id
           WHERE team.id = schedule.team_b_id) AND
          (SELECT item.event_id FROM event_item item JOIN team ON team.event_item_id = item.id
           WHERE team.id = schedule.team_b_id) != schedule.event_id))`);
    const crossItemConflictCount: number = await this.queryScheduleCount(
      `team_a_id IS NOT NULL AND team_b_id IS NOT NULL AND
       EXISTS (SELECT 1 FROM team team_a JOIN event_item item_a ON item_a.id = team_a.event_item_id
               JOIN event event_a ON event_a.id = item_a.event_id
               WHERE team_a.id = schedule.team_a_id AND event_a.id = schedule.event_id) AND
       EXISTS (SELECT 1 FROM team team_b JOIN event_item item_b ON item_b.id = team_b.event_item_id
               JOIN event event_b ON event_b.id = item_b.event_id
               WHERE team_b.id = schedule.team_b_id AND event_b.id = schedule.event_id) AND
       (SELECT team_a.event_item_id FROM team team_a WHERE team_a.id = schedule.team_a_id) !=
       (SELECT team_b.event_item_id FROM team team_b WHERE team_b.id = schedule.team_b_id)`);
    const oneTeamSuccessCount: number = await this.queryScheduleCount(
      `((team_a_id IS NOT NULL AND team_b_id IS NULL AND
          EXISTS (SELECT 1 FROM team team_a JOIN event_item item ON item.id = team_a.event_item_id
                  JOIN event event_row ON event_row.id = item.event_id
                  WHERE team_a.id = schedule.team_a_id AND event_row.id = schedule.event_id))
        OR (team_a_id IS NULL AND team_b_id IS NOT NULL AND
          EXISTS (SELECT 1 FROM team team_b JOIN event_item item ON item.id = team_b.event_item_id
                  JOIN event event_row ON event_row.id = item.event_id
                  WHERE team_b.id = schedule.team_b_id AND event_row.id = schedule.event_id)))`);
    const bothTeamsSuccessCount: number = await this.queryScheduleCount(
      `team_a_id IS NOT NULL AND team_b_id IS NOT NULL AND
       EXISTS (SELECT 1 FROM team team_a JOIN event_item item_a ON item_a.id = team_a.event_item_id
               JOIN event event_a ON event_a.id = item_a.event_id
               WHERE team_a.id = schedule.team_a_id AND event_a.id = schedule.event_id) AND
       EXISTS (SELECT 1 FROM team team_b JOIN event_item item_b ON item_b.id = team_b.event_item_id
               JOIN event event_b ON event_b.id = item_b.event_id
               WHERE team_b.id = schedule.team_b_id AND event_b.id = schedule.event_id) AND
       (SELECT team_a.event_item_id FROM team team_a WHERE team_a.id = schedule.team_a_id) =
       (SELECT team_b.event_item_id FROM team team_b WHERE team_b.id = schedule.team_b_id)`);

    await this.getStore().executeSql(`
      UPDATE ${SCHEDULE_TABLE_NAME}
      SET event_item_id = COALESCE(
        (SELECT event_item_id FROM team WHERE team.id = schedule.team_a_id),
        (SELECT event_item_id FROM team WHERE team.id = schedule.team_b_id))
      WHERE event_item_id IS NULL
        AND ((team_a_id IS NOT NULL AND team_b_id IS NULL AND
              EXISTS (SELECT 1 FROM team team_a JOIN event_item item ON item.id = team_a.event_item_id
                      JOIN event event_row ON event_row.id = item.event_id
                      WHERE team_a.id = schedule.team_a_id AND event_row.id = schedule.event_id))
          OR (team_a_id IS NULL AND team_b_id IS NOT NULL AND
              EXISTS (SELECT 1 FROM team team_b JOIN event_item item ON item.id = team_b.event_item_id
                  JOIN event event_row ON event_row.id = item.event_id
                  WHERE team_b.id = schedule.team_b_id AND event_row.id = schedule.event_id)))`);

    await this.getStore().executeSql(`
      UPDATE ${SCHEDULE_TABLE_NAME}
      SET event_item_id = (SELECT team_a.event_item_id FROM team team_a
                           WHERE team_a.id = schedule.team_a_id)
      WHERE event_item_id IS NULL
        AND team_a_id IS NOT NULL AND team_b_id IS NOT NULL
        AND EXISTS (SELECT 1 FROM team team_a JOIN event_item item_a ON item_a.id = team_a.event_item_id
                    JOIN event event_a ON event_a.id = item_a.event_id
                    WHERE team_a.id = schedule.team_a_id AND event_a.id = schedule.event_id)
        AND EXISTS (SELECT 1 FROM team team_b JOIN event_item item_b ON item_b.id = team_b.event_item_id
                    JOIN event event_b ON event_b.id = item_b.event_id
                    WHERE team_b.id = schedule.team_b_id AND event_b.id = schedule.event_id)
        AND (SELECT team_a.event_item_id FROM team team_a WHERE team_a.id = schedule.team_a_id) =
            (SELECT team_b.event_item_id FROM team team_b WHERE team_b.id = schedule.team_b_id)`);

    Logger.info(DB_TAG,
      `Schedule migration: emptyMatch=${migrationCounts.get('emptyMatch') ?? 0}, ` +
      `teamReferenceMissing=${migrationCounts.get('teamReferenceMissing') ?? 0}, ` +
      `eventItemMissing=${migrationCounts.get('eventItemMissing') ?? 0}, ` +
      `eventReferenceMissing=${migrationCounts.get('eventReferenceMissing') ?? 0}, ` +
      `crossItemConflict=${migrationCounts.get('crossItemConflict') ?? 0}, ` +
      `success=${migrationCounts.get('success') ?? 0}, ` +
      `classifiedTotal=${(migrationCounts.get('emptyMatch') ?? 0) +
        (migrationCounts.get('teamReferenceMissing') ?? 0) +
        (migrationCounts.get('eventItemMissing') ?? 0) +
        (migrationCounts.get('eventReferenceMissing') ?? 0) +
        (migrationCounts.get('crossItemConflict') ?? 0) +
        (migrationCounts.get('success') ?? 0)}.`);
  }

  private async queryScheduleCount(condition: string): Promise<number> {
    const resultSet: relationalStore.ResultSet = await this.getStore().querySql(
      `SELECT COUNT(*) AS count FROM ${SCHEDULE_TABLE_NAME}
       WHERE event_item_id IS NULL AND ${condition}`);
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

  private async queryScheduleMigrationCounts(): Promise<Map<string, number>> {
    const counts: Map<string, number> = new Map();
    const resultSet: relationalStore.ResultSet = await this.getStore().querySql(`
      SELECT category, COUNT(*) AS count FROM (
        SELECT CASE
          WHEN team_a_id IS NULL AND team_b_id IS NULL THEN 'emptyMatch'
          WHEN (team_a_id IS NOT NULL AND NOT EXISTS
                  (SELECT 1 FROM team WHERE team.id = schedule.team_a_id))
            OR (team_b_id IS NOT NULL AND NOT EXISTS
                  (SELECT 1 FROM team WHERE team.id = schedule.team_b_id))
            THEN 'teamReferenceMissing'
          WHEN (team_a_id IS NOT NULL AND EXISTS
                  (SELECT 1 FROM team WHERE team.id = schedule.team_a_id)
                AND NOT EXISTS
                  (SELECT 1 FROM event_item item JOIN team
                   ON team.event_item_id = item.id
                   WHERE team.id = schedule.team_a_id))
            OR (team_b_id IS NOT NULL AND EXISTS
                  (SELECT 1 FROM team WHERE team.id = schedule.team_b_id)
                AND NOT EXISTS
                  (SELECT 1 FROM event_item item JOIN team
                   ON team.event_item_id = item.id
                   WHERE team.id = schedule.team_b_id))
            THEN 'eventItemMissing'
          WHEN (team_a_id IS NOT NULL AND EXISTS
                  (SELECT 1 FROM team team_a JOIN event_item item_a
                   ON item_a.id = team_a.event_item_id
                   WHERE team_a.id = schedule.team_a_id)
                AND (NOT EXISTS
                  (SELECT 1 FROM event WHERE event.id = schedule.event_id)
                  OR (SELECT item_a.event_id FROM event_item item_a JOIN team team_a
                      ON team_a.event_item_id = item_a.id
                      WHERE team_a.id = schedule.team_a_id) != schedule.event_id))
            OR (team_b_id IS NOT NULL AND EXISTS
                  (SELECT 1 FROM team team_b JOIN event_item item_b
                   ON item_b.id = team_b.event_item_id
                   WHERE team_b.id = schedule.team_b_id)
                AND (NOT EXISTS
                  (SELECT 1 FROM event WHERE event.id = schedule.event_id)
                  OR (SELECT item_b.event_id FROM event_item item_b JOIN team team_b
                      ON team_b.event_item_id = item_b.id
                      WHERE team_b.id = schedule.team_b_id) != schedule.event_id))
            THEN 'eventReferenceMissing'
          WHEN team_a_id IS NOT NULL AND team_b_id IS NOT NULL
            AND EXISTS (SELECT 1 FROM team team_a JOIN event_item item_a
                        ON item_a.id = team_a.event_item_id
                        JOIN event event_a ON event_a.id = item_a.event_id
                        WHERE team_a.id = schedule.team_a_id
                          AND event_a.id = schedule.event_id)
            AND EXISTS (SELECT 1 FROM team team_b JOIN event_item item_b
                        ON item_b.id = team_b.event_item_id
                        JOIN event event_b ON event_b.id = item_b.event_id
                        WHERE team_b.id = schedule.team_b_id
                          AND event_b.id = schedule.event_id)
            AND (SELECT team_a.event_item_id FROM team team_a
                 WHERE team_a.id = schedule.team_a_id) !=
                (SELECT team_b.event_item_id FROM team team_b
                 WHERE team_b.id = schedule.team_b_id)
            THEN 'crossItemConflict'
          ELSE 'success'
        END AS category
        FROM schedule
        WHERE event_item_id IS NULL
      ) GROUP BY category`);
    try {
      while (resultSet.goToNextRow()) {
        counts.set(resultSet.getString(resultSet.getColumnIndex('category')),
          resultSet.getLong(resultSet.getColumnIndex('count')));
      }
    } finally {
      resultSet.close();
    }
    return counts;
  }
}
