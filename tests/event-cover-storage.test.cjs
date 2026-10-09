// Executes the actual ArkTS model, migration, DAO and service against SQLite.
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
    executeSql: async sql => sqlite.exec(sql),
    querySql: async sql => resultSet(sqlite.prepare(sql).all()),
    query: async (p, columns) => resultSet(sqlite.prepare(`SELECT ${columns.map(c => `"${c}"`).join(',')} FROM "${p.table}"${p.where()}${p.order}`).all(...p.args)),
    insert: async (table, row) => {
      const keys = Object.keys(row);
      return Number(sqlite.prepare(`INSERT INTO "${table}" (${keys.map(k => `"${k}"`).join(',')}) VALUES (${keys.map(() => '?').join(',')})`).run(...keys.map(k => row[k])).lastInsertRowid);
    },
    update: async (row, p) => {
      const keys = Object.keys(row);
      return Number(sqlite.prepare(`UPDATE "${p.table}" SET ${keys.map(k => `"${k}"=?`).join(',')}${p.where()}`).run(...keys.map(k => row[k]), ...p.args).changes);
    },
    beginTransaction: () => sqlite.exec('BEGIN'), commit: () => sqlite.exec('COMMIT'),
    rollBack: () => sqlite.exec('ROLLBACK'), close: async () => {}
  };
  const mocks = {
    RemoteGateway: { RemoteGateway: { initialize: async () => {}, isEnabled: () => false } },
    '@kit.ArkData': { relationalStore: { RdbPredicates: Predicates, SecurityLevel: { S1: 1 },
      getRdbStore: async () => store } },
    Logger: { Logger: { info() {}, error() {}, warn() {} } },
    AuthService: { AuthService: {} }, OperationLogService: { OperationLogService: {} }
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
    vm.runInNewContext('(function(require,module,exports){' + js + '\n})')(requireMock, module, module.exports);
    return module.exports;
  };
  const { DBHelper } = load('data/DBHelper');
  const { Event } = load('model/Event');
  const { EventDao } = load('data/EventDao');
  return { sqlite, db: DBHelper.getInstance(), eventDao: new EventDao(),
    event: fields => Object.assign(new Event(), { name: '校园篮球赛', hostSchool: '测试学校' }, fields),
    service: load('service/EventService').EventService };
}

test('legacy database gains an automatic cover without losing its event; reopening preserves chosen cover', async t => {
  const h = harness(sqlite => sqlite.exec(`
    CREATE TABLE event (id INTEGER PRIMARY KEY, name TEXT, description TEXT, start_time TEXT,
      end_time TEXT, register_deadline TEXT, status TEXT, created_by INTEGER);
    INSERT INTO event VALUES (7, '已有赛事', '原说明', '2026-10-01 08:00', '', '', 'ongoing', 99);
  `));
  t.after(() => h.sqlite.close());
  await h.db.init({});
  const event = await h.eventDao.findById(7);
  assert.equal(event.name, '已有赛事');
  assert.equal(event.description, '原说明');
  assert.equal(event.startTime, '2026-10-01 08:00');
  assert.equal(event.status, 'ongoing');
  assert.equal(event.coverKey, '');
  const column = h.sqlite.prepare('PRAGMA table_info(event)').all().find(c => c.name === 'cover_key');
  assert.equal(column.notnull, 1);
  assert.equal(column.dflt_value, "''");
  event.coverKey = 'basketball_team';
  await h.service.updateEvent({}, event, true);
  await h.db.closeStore();
  await h.db.init({});
  assert.equal((await h.eventDao.findById(7)).coverKey, 'basketball_team');
  assert.equal(h.sqlite.prepare('SELECT COUNT(*) AS n FROM event').get().n, 1);
});

test('new events round-trip chosen and automatic covers through detail, list and status queries', async t => {
  const h = harness(); t.after(() => h.sqlite.close()); await h.db.init({});
  const selected = await h.service.createEvent({}, h.event({ coverKey: 'football_match', status: 'ongoing' }));
  const automatic = await h.service.createEvent({}, h.event());
  assert.equal((await h.eventDao.findById(selected)).coverKey, 'football_match');
  assert.equal((await h.eventDao.findById(automatic)).coverKey, '');
  assert.deepEqual(Array.from(await h.eventDao.findAll(), e => e.coverKey), ['', 'football_match']);
  assert.equal((await h.eventDao.findByStatus('ongoing'))[0].coverKey, 'football_match');
});

test('old and stale event updates leave the current cover untouched; explicit edit may reset to automatic', async t => {
  const h = harness(); t.after(() => h.sqlite.close()); await h.db.init({});
  const id = await h.service.createEvent({}, h.event({ coverKey: 'basketball_court' }));
  const stale = await h.eventDao.findById(id);
  const changed = await h.eventDao.findById(id);
  changed.coverKey = 'basketball_team';
  assert.equal(await h.service.updateEvent({}, changed, true), true);
  stale.status = 'ongoing';
  await h.eventDao.updateEvent(stale);
  assert.equal((await h.eventDao.findById(id)).coverKey, 'basketball_team');
  await h.service.updateEvent({}, h.event({ id, name: '旧表单更新', hostSchool: '' }));
  const afterLegacy = await h.eventDao.findById(id);
  assert.equal(afterLegacy.coverKey, 'basketball_team');
  assert.equal(afterLegacy.hostSchool, '测试学校');
  afterLegacy.coverKey = '';
  await h.service.updateEvent({}, afterLegacy, true);
  assert.equal((await h.eventDao.findById(id)).coverKey, '');
});

test('automatic registration closure and explicit match status transitions preserve chosen covers', async t => {
  const h = harness(); t.after(() => h.sqlite.close()); await h.db.init({});
  const id = await h.service.createEvent({}, h.event({ coverKey: 'running_track',
    status: 'registering', registerDeadline: '2000-01-01 00:00' }));
  const closed = (await h.service.getEventList({})).find(e => e.id === id);
  assert.equal(closed.status, 'closed');
  assert.equal(closed.coverKey, 'running_track');
  for (const status of ['ongoing', 'finished']) {
    assert.equal(await h.service.updateEventStatus({}, id, status), true);
    assert.equal((await h.eventDao.findById(id)).coverKey, 'running_track');
  }
});

test('editing a deleted event cannot create a cover record or another event', async t => {
  const h = harness(); t.after(() => h.sqlite.close()); await h.db.init({});
  assert.equal(await h.service.updateEvent({}, h.event({ id: 999, coverKey: 'football_match' }), true), false);
  assert.equal(await h.eventDao.countEvents(), 0);
});
