const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const ts = require('./load-typescript.cjs')();
const sourceRoot = path.resolve(__dirname, '../entry/src/main/ets');

function harness(serviceName) {
  const calls = [];
  const selection = new Map();
  const forbidden = () => { throw new Error('Local business storage must not be used online'); };
  const events = [{ id: 70, name: '远端比赛', hostSchool: '远端学校', status: 'ongoing', startTime: '2026-10-01 10:00' }];
  const items = [{ id: 80, eventId: 70, type: 'team', name: '远端篮球' }];
  const teams = [{ id: 91, eventItemId: 80, name: '远端甲队' }, { id: 92, eventItemId: 80, name: '远端乙队' }];
  const matches = [{ id: 90, eventId: 70, eventItemId: 80, teamAId: 91, teamBId: 92, status: 'scheduled' },
    { id: 93, eventId: 70, eventItemId: 80, teamAId: 91, teamBId: 92, status: 'finished' }];
  const modelCache = new Map();
  const mocks = {
    RemoteGateway: { RemoteGateway: { initialize: async () => {}, isEnabled: () => true, getBaseUrl: () => 'http://server-a' } },
    DBHelper: { DBHelper: { getInstance: forbidden } },
    AuthService: { AuthService: { getCurrentUser: async () => { calls.push('remote-user'); return { id: 700, enabled: true, school: '账号远端学校' }; } } },
    EventService: { EventService: {
      getEventList: async () => { calls.push('remote-events'); return events; },
      getEventDetail: async (_, id) => events.find(event => event.id === id) || null,
      getItemsByEvent: async () => items
    } },
    ScheduleService: { ScheduleService: {
      getScheduleByEvent: async () => matches,
      getScheduleById: async (_, id) => matches.find(match => match.id === id) || null,
      getTeamsByEventItem: async () => { calls.push('remote-teams'); return teams; }
    } },
    ResultService: { ResultService: { getResultBySchedule: async () => ({ scoreA: 6, scoreB: 3 }) } },
    UiDemoDataService: { UiDemoDataService: { configureSchoolPreview: forbidden, TECH_SCHOOL: 'local-demo-a', SPORTS_SCHOOL: 'local-demo-b' } },
    LiveViewService: { LiveViewService: { stop: forbidden } },
    SchoolCatalog: { SchoolCatalog: { names: () => [] } },
    EventDisplayUtil: { EventDisplayUtil: { getStatusLabel: value => value } },
    DateTimeUtil: { DateTimeUtil: { currentMinuteText: () => '2026-09-29 03:00' } },
    Logger: { Logger: { info() {}, warn() {}, error() {} } },
    '@kit.ArkData': { preferences: {
      getPreferences: async (_, name) => {
        assert.equal(name, 'campus_sports_school_discovery');
        return { get: async (key, fallback) => selection.get(key) || fallback,
          put: async (key, value) => selection.set(key, value), flush: async () => {} };
      }
    } },
    '@kit.CoreFileKit': { fileIo: new Proxy({}, { get: () => forbidden }) }
  };
  function load(filename) {
    if (modelCache.has(filename)) return modelCache.get(filename);
    const module = { exports: {} };
    const source = fs.readFileSync(filename, 'utf8');
    const code = ts.transpileModule(source, { compilerOptions: {
      target: ts.ScriptTarget.ES2022, module: ts.ModuleKind.CommonJS
    }, fileName: filename.replace(/\.ets$/, '.ts') }).outputText;
    const requireMock = name => {
      const base = path.basename(name);
      if (mocks[name] || mocks[base]) return mocks[name] || mocks[base];
      if (name.startsWith('../model/')) return load(path.resolve(path.dirname(filename), name + '.ets'));
      if (base.endsWith('Dao')) return { [base]: class { constructor() { forbidden(); } } };
      // Other platform adapters are unreachable when the online guard is correct.
      return new Proxy({}, { get: () => new Proxy(class {}, { get: () => forbidden }) });
    };
    vm.runInNewContext('(function(require,module,exports){' + code + '\n})', { console, setTimeout, clearTimeout }, { filename })(requireMock, module, module.exports);
    modelCache.set(filename, module.exports);
    return module.exports;
  }
  const loaded = load(path.join(sourceRoot, 'service', serviceName + '.ets'));
  return { service: loaded[serviceName], calls, selection };
}

test('online school discovery uses the remote user and events without local IDs or demo writes', async () => {
  const h = harness('SchoolDiscoveryService');
  const state = await h.service.load({});
  assert.equal(state.userId, 700);
  assert.equal(state.homeSchool, '账号远端学校');
  assert.deepEqual(Array.from(state.schools), ['账号远端学校', '远端学校']);
  await h.service.saveSelection({}, '远端学校', 700);
  assert.equal(h.selection.get('selected_school_online_http://server-a_700'), '远端学校');
  assert.ok(h.calls.includes('remote-user') && h.calls.includes('remote-events'));
});

test('online widget event and overview read service data and count only scheduled matches', async () => {
  const h = harness('WidgetService');
  const event = await h.service.loadEvent({}, 70);
  assert.equal(event.eventName, '远端比赛');
  const overview = await h.service.loadOverview({});
  assert.equal(overview.ongoingCount, '1');
  assert.equal(overview.scheduleCount, '1');
});

test('live match participants and scores come from the same remote event', async () => {
  const h = harness('LiveViewService');
  const match = await h.service.loadMatch({}, 90);
  assert.equal(match.event.id, 70);
  assert.equal(match.item.id, 80);
  assert.equal(match.teamA.name, '远端甲队');
  assert.equal(match.teamB.name, '远端乙队');
  assert.equal(match.scoreA, '6');
  assert.ok(h.calls.includes('remote-teams'));
});

test('online backup and restore never access a local database or backup file', async () => {
  const h = harness('BackupService');
  for (const result of [await h.service.backup({}), await h.service.restore({}, 'old.db')]) {
    assert.equal(result.success, false);
    assert.match(result.message, /本机演示/);
  }
  assert.equal((await h.service.listBackups({})).length, 0);
});

test('every local demo mutation returns an explicit mode hint while online', async () => {
  const factory = harness('TestDataFactory').service;
  for (const method of ['resetData', 'buildFullFlow', 'simulateComplete', 'buildDemoData']) {
    const result = await factory[method]({}, 4);
    assert.equal(result.success, false);
    assert.match(result.message, /本机演示/);
  }
  for (const name of ['UiDemoDataService', 'DiscoveryDemoService', 'InterSchoolDemoService']) {
    const result = await harness(name).service.append({}, 700);
    assert.equal(result.success, false);
    assert.match(result.message, /本机演示/);
  }
  await assert.rejects(harness('UiDemoDataService').service.configureSchoolPreview({}), /本机演示/);
});
