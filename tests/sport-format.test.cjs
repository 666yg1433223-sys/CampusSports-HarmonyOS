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
  const rowsResult = rows => ({
    index: -1,
    goToNextRow() { return ++this.index < rows.length; },
    goToFirstRow() { this.index = 0; return rows.length > 0; },
    getColumnIndex(name) { return name; },
    getString(name) { return String(rows[this.index][name] ?? ''); },
    getLong(name) { return Number(rows[this.index][name] ?? 0); },
    close() {}
  });
  class Predicates {
    constructor(table) { this.table = table; this.filters = []; this.args = []; this.order = ''; }
    equalTo(column, value) { this.filters.push(`"${column}"=?`); this.args.push(value); return this; }
    orderByAsc(column) { this.order = ` ORDER BY "${column}" ASC`; return this; }
    where() { return this.filters.length ? ` WHERE ${this.filters.join(' AND ')}` : ''; }
  }
  const store = {
    executeSql: async sql => sqlite.exec(sql),
    querySql: async sql => rowsResult(sqlite.prepare(sql).all()),
    query: async (p, columns) => rowsResult(sqlite.prepare(
      `SELECT ${columns.map(column => `"${column}"`).join(',')} FROM "${p.table}"${p.where()}${p.order}`).all(...p.args)),
    insert: async (table, row) => {
      const columns = Object.keys(row);
      return Number(sqlite.prepare(`INSERT INTO "${table}" (${columns.map(c => `"${c}"`).join(',')}) ` +
        `VALUES (${columns.map(() => '?').join(',')})`).run(...columns.map(c => row[c])).lastInsertRowid);
    },
    update: async (row, p) => {
      const columns = Object.keys(row);
      return Number(sqlite.prepare(`UPDATE "${p.table}" SET ${columns.map(c => `"${c}"=?`).join(',')}${p.where()}`)
        .run(...columns.map(c => row[c]), ...p.args).changes);
    },
    close: async () => {}
  };
  const mocks = {
    RemoteGateway: { RemoteGateway: { initialize: async () => {}, isEnabled: () => false } },
    '@kit.ArkData': { relationalStore: {
      RdbPredicates: Predicates, SecurityLevel: { S1: 1 }, getRdbStore: async () => store
    } },
    Logger: { Logger: { info() {}, error() {}, warn() {} } }
  };
  const cache = new Map();
  function load(source) {
    const file = path.resolve(root, source.endsWith('.ets') ? source : source + '.ets');
    if (cache.has(file)) return cache.get(file).exports;
    const module = { exports: {} }; cache.set(file, module);
    const js = ts.transpileModule(fs.readFileSync(file, 'utf8'), {
      compilerOptions: { target: ts.ScriptTarget.ES2020, module: ts.ModuleKind.CommonJS }
    }).outputText;
    vm.runInNewContext(`(function(require,module,exports){${js}\n})`)(id => {
      if (Object.hasOwn(mocks, id)) return mocks[id];
      if (Object.hasOwn(mocks, path.basename(id))) return mocks[path.basename(id)];
      if (id.startsWith('.')) return load(path.resolve(path.dirname(file), id));
      throw new Error(`Unexpected module ${id}`);
    }, module, module.exports);
    return module.exports;
  }
  const { EventItem } = load('model/EventItem');
  return { sqlite, load, item: fields => Object.assign(new EventItem(), fields),
    policy: load('common/utils/SportFormatPolicy').SportFormatPolicy };
}

test('all sport templates have valid independent defaults and catalog changes cannot leak', () => {
  const h = harness();
  const templates = h.policy.templates();
  assert.equal(templates.length, 12);
  assert.equal(new Set(templates.map(t => t.code)).size, templates.length);
  for (const t of templates) {
    assert.equal(h.policy.validateConfiguration(t.code, t.type, t.defaultCapacity, t.defaultRosterSize), '', t.code);
  }
  templates[0].name = 'changed';
  assert.equal(h.policy.get('basketball_3v3').name, '篮球 3v3');
  assert.equal(h.policy.get('missing'), null);
});

test('5v5 stays 5v5 with a 12-person roster and rejects fewer players than needed', () => {
  const h = harness();
  const item = h.item({ type: 'team', formatCode: 'basketball_5v5', teamSizeLimit: 12, maxParticipants: 8 });
  assert.equal(h.policy.label(item), '篮球 5v5');
  assert.equal(h.policy.rosterLabel(item), '每队报名名单最多 12 人 · 最多 8 队');
  assert.equal(h.policy.validateConfiguration(item.formatCode, item.type, 8, 12), '');
  assert.match(h.policy.validateConfiguration(item.formatCode, item.type, 8, 4), /不能少于/);
  assert.equal(h.policy.kind(item), 'basketball');
});

test('legacy names identify sports without inventing a format or one-click solo registration', () => {
  const h = harness();
  const old = h.item({ name: '羽毛球单打', type: 'team', teamSizeLimit: 1, maxParticipants: 32 });
  assert.equal(old.formatCode, '');
  assert.equal(h.policy.kind(old), 'badminton');
  assert.equal(h.policy.label(old), '团体项目');
  assert.equal(h.policy.isSoloDuel(old), false);
  assert.equal(h.policy.validateConfiguration('', 'team', 32, 1), '');
  assert.equal(h.policy.kind(h.item({ name: '文化活动' })), 'general');
});

test('singles support only one-person entries while timed events stay individual', () => {
  const h = harness();
  const single = h.item({ formatCode: 'badminton_singles', type: 'team', teamSizeLimit: 1, maxParticipants: 32 });
  assert.equal(h.policy.isSoloDuel(single), true);
  assert.equal(h.policy.rosterLabel(single), '个人报名 · 最多 32 人');
  assert.match(h.policy.validateConfiguration(single.formatCode, 'team', 32, 2), /只能有 1 人/);
  assert.match(h.policy.validateConfiguration(single.formatCode, 'individual', 32, 1), /不一致/);
  const timed = h.item({ formatCode: 'running_individual', type: 'individual', maxParticipants: 128 });
  assert.equal(h.policy.isSoloDuel(timed), false);
  assert.equal(h.policy.rosterLabel(timed), '个人报名 · 最多 128 人');
});

test('participant limits reject decimals, nonfinite values, exponent text and excessive sizes', () => {
  const h = harness();
  for (const invalid of [0, -1, 1.5, Infinity, NaN, 129, Number.MAX_SAFE_INTEGER]) {
    assert.notEqual(h.policy.validateConfiguration('', 'team', invalid, 5), '', String(invalid));
  }
  for (const invalid of ['', '1.5', '-1', 'Infinity', '1e2', '0x10']) {
    assert.notEqual(h.policy.validateFormValues('', 'team', invalid, '5'), '', invalid);
  }
  assert.notEqual(h.policy.validateConfiguration('', 'team', 8, 31), '');
  assert.notEqual(h.policy.validateConfiguration('', 'individual', 513, 1), '');
  assert.notEqual(h.policy.validateConfiguration('obsolete', 'team', 8, 5), '');
  assert.equal(h.policy.validateFormValues('', 'team', ' 8 ', '12'), '');
  assert.equal(h.policy.validateConfiguration('', 'individual', 512, 1), '');
});

test('actual old database migration preserves rows and is idempotent across reopen', async () => {
  const h = harness(sqlite => sqlite.exec(`
    CREATE TABLE event_item (id INTEGER PRIMARY KEY, event_id INTEGER NOT NULL, name TEXT NOT NULL,
      type TEXT NOT NULL, max_participants INTEGER NOT NULL, team_size_limit INTEGER NOT NULL);
    INSERT INTO event_item VALUES (17, 9, 'Original basketball', 'team', 8, 12);
  `));
  const db = h.load('data/DBHelper').DBHelper.getInstance();
  const dao = new (h.load('data/EventItemDao').EventItemDao)();
  await db.init({});
  let item = await dao.findById(17);
  assert.equal(item.formatCode, '');
  assert.equal(item.name, 'Original basketball');
  assert.equal(item.teamSizeLimit, 12);
  assert.equal(item.maxParticipants, 8);
  item.formatCode = 'basketball_5v5';
  await dao.updateEventItem(item);
  await db.closeStore(); await db.init({});
  item = await dao.findById(17);
  assert.equal(item.formatCode, 'basketball_5v5');
  assert.equal(item.teamSizeLimit, 12);
  assert.equal(h.sqlite.prepare('SELECT COUNT(*) AS n FROM event_item').get().n, 1);
  assert.equal(h.sqlite.prepare('PRAGMA table_info(event_item)').all().filter(c => c.name === 'format_code').length, 1);
});

test('new databases and DAO reads/writes keep format separate from editable roster', async () => {
  const h = harness();
  await h.load('data/DBHelper').DBHelper.getInstance().init({});
  const dao = new (h.load('data/EventItemDao').EventItemDao)();
  const id = await dao.insertEventItem(h.item({ eventId: 7, name: 'Open group', type: 'team',
    formatCode: 'football_7v7', maxParticipants: 16, teamSizeLimit: 14 }));
  let item = (await dao.findByEventId(7))[0];
  assert.equal(item.id, id);
  assert.equal(item.formatCode, 'football_7v7');
  assert.equal(item.teamSizeLimit, 14);
  item.teamSizeLimit = 18;
  await dao.updateEventItem(item);
  item = await dao.findById(id);
  assert.equal(h.policy.label(item), '足球 7 人制');
  assert.equal(item.teamSizeLimit, 18);
});
