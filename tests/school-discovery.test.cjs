// Runs the actual migrations, DAOs and services against SQLite; preferences are an in-memory platform boundary.
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const assert = require('node:assert/strict');
const test = require('node:test');
const { DatabaseSync } = require('node:sqlite');
const ts = require('./load-typescript.cjs')();
const root = path.resolve(__dirname, '../entry/src/main/ets');

function harness(before = () => {}) {
  const sqlite = new DatabaseSync(':memory:');
  before(sqlite);
  let writes = 0;
  const preferences = new Map();
  const values = name => {
    if (!preferences.has(name)) preferences.set(name, new Map());
    return preferences.get(name);
  };
  const resultSet = rows => ({
    index: -1,
    goToFirstRow() { this.index = 0; return rows.length > 0; },
    goToNextRow() { return ++this.index < rows.length; },
    getColumnIndex(name) { return name; },
    getString(name) { return String(rows[this.index][name] ?? ''); },
    getLong(name) { return Number(rows[this.index][name] ?? 0); },
    close() {}
  });
  class Predicates {
    constructor(table) { this.table = table; this.filters = []; this.args = []; this.order = ''; }
    equalTo(key, value) { this.filters.push(`"${key}" = ?`); this.args.push(value); return this; }
    orderByDesc(key) { this.order = ` ORDER BY "${key}" DESC`; return this; }
    orderByAsc(key) { this.order = ` ORDER BY "${key}" ASC`; return this; }
    where() { return this.filters.length ? ' WHERE ' + this.filters.join(' AND ') : ''; }
  }
  const store = {
    executeSql: async sql => { sqlite.exec(sql); },
    querySql: async sql => resultSet(sqlite.prepare(sql).all()),
    query: async (p, columns) => resultSet(sqlite.prepare(`SELECT ${columns.map(c => `"${c}"`).join(',')} FROM "${p.table}"${p.where()}${p.order}`).all(...p.args)),
    insert: async (table, row) => {
      const keys = Object.keys(row); writes++;
      return Number(sqlite.prepare(`INSERT INTO "${table}" (${keys.map(k => `"${k}"`).join(',')}) VALUES (${keys.map(() => '?').join(',')})`).run(...keys.map(k => row[k])).lastInsertRowid);
    },
    update: async (row, p) => {
      const keys = Object.keys(row); writes++;
      return Number(sqlite.prepare(`UPDATE "${p.table}" SET ${keys.map(k => `"${k}"=?`).join(',')}${p.where()}`).run(...keys.map(k => row[k]), ...p.args).changes);
    },
    beginTransaction: () => sqlite.exec('BEGIN'), commit: () => sqlite.exec('COMMIT'),
    rollBack: () => sqlite.exec('ROLLBACK'), close: async () => {}
  };
  const mocks = {
    RemoteGateway: { RemoteGateway: { initialize: async () => {}, isEnabled: () => false } },
    '@kit.ArkData': {
      relationalStore: { RdbPredicates: Predicates, SecurityLevel: { S1: 1 }, getRdbStore: async () => store },
      preferences: { getPreferences: async (_, name) => ({
        get: async (key, fallback) => values(name).has(key) ? values(name).get(key) : fallback,
        put: async (key, value) => values(name).set(key, value), flush: async () => {}
      }) }
    },
    Logger: { Logger: { info() {}, error() {}, warn() {} } },
    AuthService: { AuthService: {} },
    OperationLogService: { OperationLogService: {} }
  };
  const cache = new Map();
  const load = source => {
    const file = path.resolve(root, source.endsWith('.ets') ? source : source + '.ets');
    if (cache.has(file)) return cache.get(file).exports;
    const module = { exports: {} }; cache.set(file, module);
    const js = ts.transpileModule(fs.readFileSync(file, 'utf8'), { compilerOptions: {
      target: ts.ScriptTarget.ES2020, module: ts.ModuleKind.CommonJS
    } }).outputText;
    const requireMock = id => {
      if (Object.hasOwn(mocks, id)) return mocks[id];
      if (Object.hasOwn(mocks, path.basename(id))) return mocks[path.basename(id)];
      if (id.startsWith('.')) return load(path.resolve(path.dirname(file), id));
      throw new Error(`Unexpected module ${id}`);
    };
    vm.runInNewContext('(function(require,module,exports){' + js + '\n})', { console })(requireMock, module, module.exports);
    return module.exports;
  };
  const { DBHelper } = load('data/DBHelper');
  const { Event } = load('model/Event');
  const { User } = load('model/User');
  const { EventDao } = load('data/EventDao');
  const { UserDao } = load('data/UserDao');
  return {
    sqlite, load, db: DBHelper.getInstance(), event: data => Object.assign(new Event(), data),
    user: data => Object.assign(new User(), data), eventDao: new EventDao(), userDao: new UserDao(),
    writes: () => writes,
    login: id => values('campus_sports_preferences').set('current_user_id', id)
  };
}

test('old database gains school metadata without changing users or guessing an orphan event school', async () => {
  const h = harness(sqlite => sqlite.exec(`
    CREATE TABLE user (id INTEGER PRIMARY KEY, account TEXT, password TEXT, name TEXT, role TEXT);
    INSERT INTO user VALUES (1, 'old', 'hash', 'Existing', 'student');
    CREATE TABLE event (id INTEGER PRIMARY KEY, name TEXT, description TEXT, start_time TEXT,
      end_time TEXT, register_deadline TEXT, status TEXT, created_by INTEGER);
    INSERT INTO event VALUES (1, 'Old event', '', '', '', '', 'not_started', 1);
    INSERT INTO event VALUES (2, 'Orphan', '', '', '', '', 'not_started', 99);
  `));
  await h.db.init({});
  assert.equal((await h.userDao.findById(1)).school, '南宁学院');
  assert.equal((await h.eventDao.findById(1)).hostSchool, '南宁学院');
  assert.equal((await h.eventDao.findById(2)).hostSchool, '');
  assert.equal((await h.eventDao.findById(1)).isInterSchool, false);
  await h.eventDao.updateSchoolMetadata(1, 'Existing host', true);
  h.sqlite.exec("UPDATE user SET school='Existing user school' WHERE id=1");
  await h.db.closeStore(); await h.db.init({});
  assert.equal((await h.eventDao.findById(1)).hostSchool, 'Existing host');
  assert.equal((await h.eventDao.findById(1)).isInterSchool, true);
  assert.equal((await h.userDao.findById(1)).school, 'Existing user school');
  assert.equal(h.sqlite.prepare('SELECT COUNT(*) AS n FROM event').get().n, 2);
});

test('DAO round trips school fields and legacy event edits preserve stored metadata', async () => {
  const h = harness(); await h.db.init({});
  const creatorId = await h.userDao.insertUser(h.user({ account: 'admin', school: 'Creator school' }));
  const { EventService } = h.load('service/EventService');
  const id = await EventService.createEvent({}, h.event({ name: 'Tournament', createdBy: creatorId }));
  assert.equal((await h.eventDao.findById(id)).hostSchool, 'Creator school');
  const loaded = await h.eventDao.findById(id);
  loaded.hostSchool = 'Host school'; loaded.isInterSchool = true;
  await h.eventDao.updateEvent(loaded);
  assert.equal((await h.eventDao.findById(id)).isInterSchool, true);
  await EventService.updateEvent({}, h.event({ id, name: 'Edited', createdBy: creatorId }));
  const edited = await h.eventDao.findById(id);
  assert.equal(edited.name, 'Edited');
  assert.equal(edited.hostSchool, 'Host school');
  assert.equal(edited.isInterSchool, true);
  edited.isInterSchool = false;
  await EventService.updateEvent({}, edited);
  assert.equal((await h.eventDao.findById(id)).isInterSchool, false);
});

test('preview configuration touches only exact existing demo records and is idempotent', async () => {
  const h = harness(); await h.db.init({});
  const operatorId = await h.userDao.insertUser(h.user({ account: 'admin', school: '南宁学院', role: 'admin' }));
  const formalId = await h.eventDao.insertEvent(h.event({ name: '正式赛事', hostSchool: '南宁学院', createdBy: operatorId }));
  const { UiDemoDataService: demos } = h.load('service/UiDemoDataService');
  const result = await demos.append({}, operatorId);
  assert.equal(result.success, true); assert.equal(result.created, 9);
  const lookalikeId = await h.eventDao.insertEvent(h.event({ name: '[演示]校园三人篮球邀请赛',
    description: 'Not the generated demo marker', hostSchool: 'Other host', createdBy: operatorId }));
  h.sqlite.prepare("UPDATE event SET host_school='南宁学院', is_inter_school=0 WHERE id != ? AND id != ?").run(formalId, lookalikeId);
  const usersBefore = JSON.stringify(h.sqlite.prepare('SELECT * FROM user').all());
  await demos.configureSchoolPreview({});
  const rows = (await h.eventDao.findAll()).filter(e => e.id !== formalId && e.id !== lookalikeId);
  assert.equal(rows.filter(e => e.hostSchool === '南宁学院').length, 6);
  assert.equal(rows.filter(e => e.hostSchool === demos.TECH_SCHOOL).length, 2);
  assert.equal(rows.filter(e => e.hostSchool === demos.SPORTS_SCHOOL).length, 1);
  assert.equal(rows.filter(e => e.isInterSchool && e.scope === 'all').length, 2);
  assert.equal((await h.eventDao.findById(formalId)).isInterSchool, false);
  assert.equal((await h.eventDao.findById(lookalikeId)).hostSchool, 'Other host');
  const writes = h.writes();
  await demos.configureSchoolPreview({});
  assert.equal(h.writes(), writes);
  assert.equal(JSON.stringify(h.sqlite.prepare('SELECT * FROM user').all()), usersBefore);
  assert.equal(h.sqlite.prepare('SELECT COUNT(*) AS n FROM registration').get().n, 0);
});

test('school selection is persisted per account without changing student affiliation or adding demo events', async () => {
  const h = harness(); await h.db.init({});
  const first = await h.userDao.insertUser(h.user({ account: 'one', school: 'First school' }));
  const second = await h.userDao.insertUser(h.user({ account: 'two', school: 'Second school' }));
  const { SchoolDiscoveryService: service } = h.load('service/SchoolDiscoveryService');
  h.login(first);
  const initial = await service.load({});
  assert.equal(initial.selectedSchool, 'First school');
  for (const school of ['南宁学院', '广西大学', '广西民族大学', '南宁师范大学', '广西医科大学', '桂林电子科技大学', '深圳大学']) {
    assert.ok(initial.schools.includes(school), `missing real school ${school}`);
  }
  assert.ok(initial.schools.includes('Second school'));
  await service.saveSelection({}, 'Second school', first);
  assert.equal((await service.load({})).selectedSchool, 'Second school');
  assert.equal((await service.load({})).homeSchool, 'First school');
  assert.equal((await h.userDao.findById(first)).school, 'First school');
  h.login(second);
  assert.equal((await service.load({})).selectedSchool, 'Second school');
  await service.saveSelection({}, 'First school', second);
  h.login(first);
  assert.equal((await service.load({})).selectedSchool, 'Second school');
  await assert.rejects(service.saveSelection({}, '', first), /请选择学校/);
  await assert.rejects(service.saveSelection({}, 'Unknown', first), /此学校当前不可选/);
  h.login(second);
  await assert.rejects(service.saveSelection({}, 'First school', first), /登录账号已变化/);
  assert.equal(h.sqlite.prepare('SELECT COUNT(*) AS n FROM event').get().n, 0);
});

test('school team recognition accepts known school identities and avoids falsely branding unknown teams', () => {
  const h = harness();
  const { SchoolCatalog: catalog } = h.load('common/utils/SchoolCatalog');
  assert.equal(catalog.fromTeamName(' 广西大学·演示队 '), '广西大学');
  assert.equal(catalog.fromTeamName('深圳大学'), '深圳大学');
  assert.equal(catalog.fromTeamName('广西大学附属中学'), '');
  assert.equal(catalog.fromTeamName('未知高校·演示队'), '');
  assert.equal(catalog.fromTeamName(''), '');
  assert.equal(catalog.city('南宁师范大学'), '南宁');
  assert.equal(catalog.city('桂林电子科技大学'), '桂林');
  assert.equal(catalog.city('深圳大学'), '深圳');
  assert.equal(catalog.city('未知高校'), '');
  assert.equal(catalog.logo('未知高校'), undefined);
  const copiedNames = catalog.names();
  copiedNames.length = 0;
  assert.equal(catalog.names().length, 7);
});

test('campus and inter-school filters are explicit and blank affiliation never matches everything', () => {
  const h = harness();
  const { SchoolDiscoveryPolicy: policy } = h.load('common/utils/SchoolDiscoveryPolicy');
  const campus = h.event({ hostSchool: 'School A', scope: 'all' });
  assert.equal(policy.matches(campus, 'School A', 'campus'), true);
  assert.equal(policy.matches(campus, 'School B', 'campus'), false);
  assert.equal(policy.matches(campus, 'School A', 'inter'), false);
  const cross = h.event({ hostSchool: 'School B', isInterSchool: true, scope: 'all' });
  assert.equal(policy.matches(cross, 'School A', 'inter'), true);
  assert.equal(policy.matches(cross, 'School B', 'campus'), false);
  for (const scope of ['school', 'college', 'class']) {
    assert.equal(policy.matches(h.event({ ...cross, scope }), 'School A', 'inter'), false);
  }
  assert.equal(policy.matches(h.event(), '', 'campus'), false);
  assert.equal(policy.matches(h.event({ isInterSchool: true }), 'School A', 'inter'), false);
  assert.equal(policy.matches(cross, ' ', 'inter'), false);
});
