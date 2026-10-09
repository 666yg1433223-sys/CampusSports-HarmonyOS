// Executes the actual service methods. DAO/platform boundaries are in memory;
// SoloDuel's pre-existing createTeam implementation is an explicit downstream mock.
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const assert = require('node:assert/strict');
const test = require('node:test');
const ts = require('./load-typescript.cjs')();
const root = path.resolve(__dirname, '../entry/src/main/ets');

function loader(mocks) {
  mocks.RemoteGateway = { RemoteGateway: { initialize: async () => {}, isEnabled: () => false } };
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
  return load;
}

function eventHarness() {
  const state = {
    items: [], registrations: new Map(), schedules: new Map(), teams: new Map(),
    activeTeams: new Map(), members: new Map(), writes: []
  };
  class EventItemDao {
    async findByEventId(eventId) { return state.items.filter(i => i.eventId === eventId).map(i => ({ ...i })); }
    async insertEventItem(item) { state.writes.push(['insertItem', { ...item }]); return 77; }
    async updateEventItem(item) { state.writes.push(['updateItem', { ...item }]); return 1; }
    async deleteById(id) { state.writes.push(['deleteItem', id]); return 1; }
  }
  class RegistrationDao {
    async findByEventItem(id) { return state.registrations.get(id) ?? []; }
  }
  class ScheduleDao {
    async findByEventItemId(id) { return state.schedules.get(id) ?? []; }
  }
  class TeamDao {
    async findByEventItemId(id) { return state.teams.get(id) ?? []; }
    async countEffectiveByEventItemId(id) { return state.activeTeams.get(id) ?? 0; }
  }
  class TeamMemberDao {
    async countEffectiveByTeamId(id) { return state.members.get(id) ?? 0; }
  }
  class EventDao {
    async insertEvent(event) { state.writes.push(['insertEvent', { ...event }]); return 5; }
  }
  const mocks = {
    RemoteGateway: { RemoteGateway: { initialize: async () => {}, isEnabled: () => false } },
    DBHelper: { DBHelper: { getInstance: () => ({ init: async () => {} }) } },
    Logger: { Logger: { info() {}, error() {}, warn() {} } },
    EventItemDao: { EventItemDao }, RegistrationDao: { RegistrationDao }, ScheduleDao: { ScheduleDao },
    TeamDao: { TeamDao }, TeamMemberDao: { TeamMemberDao }, EventDao: { EventDao },
    AuthService: { AuthService: {} }, OperationLogService: { OperationLogService: {} }
  };
  for (const name of ['EventAnnouncementDao', 'EventTimeSlotDao', 'MatchResultDao', 'VenueDao', 'UserDao']) {
    mocks[name] = { [name]: class {} };
  }
  const load = loader(mocks);
  const { EventItem } = load('model/EventItem');
  const { Event } = load('model/Event');
  return { ...state, service: load('service/EventService').EventService,
    item: fields => Object.assign(new EventItem(), { id: 1, eventId: 5, name: '比赛项目',
      type: 'team', formatCode: 'basketball_5v5', maxParticipants: 8, teamSizeLimit: 12 }, fields),
    event: () => Object.assign(new Event(), { id: 5, name: '赛事', hostSchool: '学校' }) };
}

test('invalid item configurations reject before a new event or any item is written', async () => {
  const cases = [[], [{ name: '' }], [{ maxParticipants: 1.5 }], [{ teamSizeLimit: Infinity }],
    [{ formatCode: 'basketball_5v5', type: 'individual', teamSizeLimit: 1 }],
    [{ id: 1 }, { id: 1 }], [{ formatCode: 'unknown' }]];
  for (const fields of cases) {
    const h = eventHarness();
    await assert.rejects(h.service.createEventWithItems({}, h.event(), fields.map(f => h.item(f))));
    assert.equal(h.writes.length, 0);
  }
});

test('existing registration or schedule independently locks format, type and project removal', async () => {
  for (const boundary of ['registrations', 'schedules']) {
    for (const change of ['format', 'type', 'delete']) {
      const h = eventHarness(); const existing = h.item(); h.items.push(existing);
      h[boundary].set(1, [{ status: 'rejected' }]);
      const updated = h.item(change === 'format' ? { formatCode: 'basketball_3v3' } :
        change === 'type' ? { type: 'individual', formatCode: 'running_individual', teamSizeLimit: 1 } : {});
      const next = change === 'delete' ? [h.item({ id: 0, name: '新项目' })] : [updated];
      await assert.rejects(h.service.saveEventItems({}, 5, next), /已有报名或赛程/);
      assert.equal(h.writes.length, 0, `${boundary}/${change}`);
      assert.equal(existing.formatCode, 'basketball_5v5');
    }
  }
});

test('individual capacity includes pending and approved entries and excludes rejected entries', async () => {
  const h = eventHarness();
  h.items.push(h.item({ type: 'individual', formatCode: 'running_individual', teamSizeLimit: 1 }));
  h.registrations.set(1, [{ status: 'pending' }, { status: 'approved' }, { status: 'rejected' }]);
  const updated = h.item({ type: 'individual', formatCode: 'running_individual', teamSizeLimit: 1,
    maxParticipants: 1 });
  await assert.rejects(h.service.saveEventItems({}, 5, [updated]), /不能少于已报名的 2 人/);
  assert.equal(h.writes.length, 0);
  updated.maxParticipants = 2;
  await h.service.saveEventItems({}, 5, [updated]);
  assert.equal(h.writes.length, 1);
  assert.equal(h.writes[0][1].maxParticipants, 2);
});

test('team capacity and roster cannot shrink below effective teams and members', async () => {
  const h = eventHarness(); h.items.push(h.item());
  h.activeTeams.set(1, 3);
  h.teams.set(1, [{ id: 20 }, { id: 21 }]);
  h.members.set(20, 7); h.members.set(21, 11);
  await assert.rejects(h.service.saveEventItems({}, 5, [h.item({ maxParticipants: 2 })]), /3 组/);
  assert.equal(h.writes.length, 0);
  await assert.rejects(h.service.saveEventItems({}, 5, [h.item({ teamSizeLimit: 10 })]), /已有成员人数/);
  assert.equal(h.writes.length, 0);
  await h.service.saveEventItems({}, 5, [h.item({ maxParticipants: 3, teamSizeLimit: 11 })]);
  assert.equal(h.writes.length, 1);
  assert.equal(h.writes[0][1].formatCode, 'basketball_5v5');
});

test('a later invalid project prevents partial writes to an earlier valid edit or added project', async () => {
  const h = eventHarness();
  h.items.push(h.item(), h.item({ id: 2, name: '第二项目' }));
  h.registrations.set(2, [{ status: 'approved' }]);
  const inputs = [h.item({ name: '合法改名' }), h.item({ id: 0, name: '合法新项目' }),
    h.item({ id: 2, name: '第二项目', formatCode: 'basketball_3v3' })];
  await assert.rejects(h.service.saveEventItems({}, 5, inputs), /已有报名或赛程/);
  assert.equal(h.writes.length, 0);
});

test('project ids owned by another event reject the entire request before writes', async () => {
  const h = eventHarness(); h.items.push(h.item(), h.item({ id: 8, eventId: 99 }));
  await assert.rejects(h.service.saveEventItems({}, 5, [h.item({ name: '合法改名' }),
    h.item({ id: 8, eventId: 5 })]), /不属于当前赛事/);
  assert.equal(h.writes.length, 0);
});

test('an existing project cannot be moved by changing only its eventId', async () => {
  const h = eventHarness(); h.items.push(h.item());
  await h.service.saveEventItems({}, 5, [h.item({ eventId: 99 })]);
  assert.equal(h.writes.length, 1);
  assert.equal(h.writes[0][0], 'updateItem');
  assert.equal(h.writes[0][1].id, 1);
  assert.equal(h.writes[0][1].eventId, 5);
});

function soloHarness() {
  const state = { current: null, item: null, calls: [], accepted: new Set(), active: 0, peak: 0,
    detailHook: async () => {}, downstreamMessage: '' };
  class RegistrationResult {
    constructor() { this.success = false; this.message = ''; this.registration = null; }
  }
  const mocks = {
    RemoteGateway: { RemoteGateway: { initialize: async () => {}, isEnabled: () => false } },
    AuthService: { AuthService: { getCurrentUser: async () => state.current } },
    DBHelper: { DBHelper: { getInstance: () => ({ init: async () => {} }) } },
    EventItemDao: { EventItemDao: class { async findById() { return state.item; } } },
    EventService: { EventService: { getEventDetail: async () => state.detailHook() } },
    RegistrationService: { RegistrationResult, RegistrationService: {
      // Contract boundary: existing createTeam rejects duplicates and persists one pending request.
      createTeam: async (context, itemId, userId, name) => {
        state.calls.push({ itemId, userId, name });
        state.active++; state.peak = Math.max(state.peak, state.active);
        await new Promise(resolve => setTimeout(resolve, 0));
        state.active--;
        const result = new RegistrationResult(); const key = `${itemId}/${userId}`;
        if (state.downstreamMessage) { result.message = state.downstreamMessage; return result; }
        if (state.accepted.has(key)) { result.message = '已报名，请勿重复报名'; return result; }
        state.accepted.add(key); result.success = true; result.message = '创建成功';
        result.registration = { id: 40, eventItemId: itemId, userId, status: 'pending' };
        return result;
      }
    } }
  };
  const load = loader(mocks);
  const { EventItem } = load('model/EventItem'); const { User } = load('model/User');
  state.current = Object.assign(new User(), { id: 3, account: 'student3', name: '报名姓名',
    role: 'student', enabled: true });
  state.item = Object.assign(new EventItem(), { id: 1, eventId: 5, type: 'team',
    formatCode: 'badminton_singles', maxParticipants: 32, teamSizeLimit: 1 });
  state.service = load('service/SoloDuelRegistrationService').SoloDuelRegistrationService;
  return state;
}

test('solo entry uses the current student name and returns the real pending registration', async () => {
  const h = soloHarness();
  const result = await h.service.register({}, 1, 3);
  assert.equal(result.success, true);
  assert.equal(result.message, '报名成功，等待审核');
  assert.equal(result.registration.status, 'pending');
  assert.deepEqual(h.calls, [{ itemId: 1, userId: 3, name: '报名姓名' }]);
});

test('simultaneous repeated solo taps are serialized and preserve downstream duplicate rejection', async () => {
  const h = soloHarness();
  const results = await Promise.all([h.service.register({}, 1, 3), h.service.register({}, 1, 3)]);
  assert.equal(results.filter(r => r.success).length, 1);
  assert.equal(results[1].message, '已报名，请勿重复报名');
  assert.equal(h.accepted.size, 1);
  assert.equal(h.peak, 1);
});

test('missing name, wrong user, nonstudent, disabled and logged-out users never reach registration', async () => {
  const scenarios = [user => { user.name = ' '; }, user => { user.id = 4; },
    user => { user.role = 'teacher'; }, user => { user.enabled = false; }, () => null];
  for (const mutate of scenarios) {
    const h = soloHarness(); if (mutate(h.current) === null) h.current = null;
    const result = await h.service.register({}, 1, 3);
    assert.equal(result.success, false); assert.equal(h.calls.length, 0);
  }
});

test('switching account during the async preflight aborts solo registration', async () => {
  for (const change of [{ id: 4, account: 'student4' }, { id: 3, account: 'replacement' }]) {
    const h = soloHarness(); h.detailHook = async () => { h.current = { ...h.current, ...change }; };
    const result = await h.service.register({}, 1, 3);
    assert.equal(result.success, false); assert.match(result.message, /账号已切换/);
    assert.equal(h.calls.length, 0);
  }
});

test('non-solo formats, malformed singles rosters and missing projects reject without creating teams', async () => {
  const changes = [{ formatCode: '' }, { formatCode: 'badminton_doubles', teamSizeLimit: 2 },
    { formatCode: 'running_individual', type: 'individual' }, { teamSizeLimit: 2 }, null];
  for (const change of changes) {
    const h = soloHarness(); h.item = change === null ? null : { ...h.item, ...change };
    const result = await h.service.register({}, 1, 3);
    assert.equal(result.success, false); assert.match(result.message, /不支持单打报名/);
    assert.equal(h.calls.length, 0);
  }
});

test('downstream eligibility/capacity rejection remains visible and never becomes fake success', async () => {
  const h = soloHarness(); h.downstreamMessage = '报名已经截止';
  const result = await h.service.register({}, 1, 3);
  assert.equal(result.success, false); assert.equal(result.message, '报名已经截止');
  assert.equal(h.accepted.size, 0);
});
