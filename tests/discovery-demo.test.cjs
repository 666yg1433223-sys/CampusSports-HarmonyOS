// Runs the real fixture orchestration with controlled persistence/service boundaries.
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const test = require('node:test');
const assert = require('node:assert/strict');
const ts = require('./load-typescript.cjs')();
const root = path.resolve(__dirname, '../entry/src/main/ets');
const copy = value => value === undefined ? undefined : structuredClone(value);
function harness(time = new Date(2026, 8, 22, 14, 0).getTime()) {
  const h = { now: time, auth: 7, teamsCreated: 0, authCalls: 0, inTransaction: false,
    data: { events: [], items: [], users: [], teams: [], registrations: [], schedules: [], scores: [], slots: [], venues: [] } };
  const cache = new Map();
  class Clock extends Date {
    constructor(...args) { super(...(args.length ? args : [h.now])); }
    static now() { return h.now; }
  }
  const insert = (table, value) => {
    value.id = Math.max(0, ...h.data[table].map(row => row.id)) + 1;
    h.data[table].push(copy(value)); return value.id;
  };
  const update = (table, value) => {
    const index = h.data[table].findIndex(row => row.id === value.id);
    assert.ok(index >= 0); h.data[table][index] = copy(value); return 1;
  };
  const find = (table, predicate) => copy(h.data[table].find(predicate) || null);
  const select = (table, predicate) => copy(h.data[table].filter(predicate));
  const db = { init: async () => {}, runInTransaction: async run => {
    assert.equal(h.inTransaction, false, 'transactions must not nest');
    const before = copy(h.data); h.inTransaction = true;
    try { return await run(); } catch (error) { h.data = before; throw error; }
    finally { h.inTransaction = false; }
  } };
  const mocks = {
    RemoteGateway: { RemoteGateway: { initialize: async () => {}, isEnabled: () => false } },
    DBHelper: { DBHelper: { getInstance: () => db } },
    Logger: { Logger: { info() {}, error() {}, warn() {} } },
    PasswordUtil: { PasswordUtil: { hashPassword: async () => 'hashed-demo-password' } },
    UiDemoDataService: { UiDemoDataService: { TECH_SCHOOL: '示范理工学院（演示）', SPORTS_SCHOOL: '示范体育学院（演示）' } },
    AuthService: { AuthService: { getCurrentUser: async () => {
      h.authCalls++; if (h.onAuth) h.onAuth();
      return find('users', user => user.id === h.auth);
    } } },
    EventDao: { EventDao: class { async findAll() { return copy(h.data.events); }
      async updateEvent(value) { return update('events', value); } } },
    UserDao: { UserDao: class {
      async findByAccount(account) { return find('users', user => user.account === account); }
      async insertUser(value) { return insert('users', value); }
    } },
    RegistrationDao: { RegistrationDao: class {
      async findByEventItem(id) { return select('registrations', row => row.eventItemId === id); }
      async findByEventItemAndUser(id, user) {
        return find('registrations', row => row.eventItemId === id && row.userId === user);
      }
    } },
    TeamDao: { TeamDao: class { async findById(id) { return find('teams', row => row.id === id); } } },
    ScheduleDao: { ScheduleDao: class { async updateSchedule(value) { return update('schedules', value); } } },
    EventService: { EventService: {
      async createEventWithItems(context, event, items) {
        const id = insert('events', event);
        for (const item of items) { item.eventId = id; insert('items', item); }
        return id;
      },
      async getItemsByEvent(context, id) { return select('items', row => row.eventId === id); },
      async updateEvent(context, event) { return !!update('events', event); },
      async updateEventStatus(context, id, state) { h.data.events.find(row => row.id === id).status = state; return true; }
    } },
    RegistrationService: { RegistrationService: {
      async createTeam(context, itemId, captainId, name) {
        assert.equal(h.inTransaction, false, 'createTeam owns its transaction');
        h.teamsCreated++;
        if (h.failTeam === h.teamsCreated) return { success: false, message: 'injected team write failure' };
        const item = h.data.items.find(row => row.id === itemId);
        const event = h.data.events.find(row => row.id === item.eventId);
        assert.equal(event.status, 'registering');
        assert.ok(new Date(event.registerDeadline.replace(' ', 'T')).getTime() >= h.now);
        const teamId = insert('teams', { eventItemId: itemId, captainId, name });
        const registration = { eventItemId: itemId, userId: captainId, teamId, status: 'pending' };
        insert('registrations', registration);
        return { success: true, registration };
      },
      async batchAuditRegistrations(context, ids) {
        for (const id of ids) h.data.registrations.find(row => row.id === id).status = 'approved';
        return { successCount: ids.length };
      }
    } },
    VenueService: { VenueService: {
      async getVenues() { return copy(h.data.venues); },
      async saveVenue(context, venue) { insert('venues', venue); return { success: true }; },
      async getEventTimeSlots(context, id) { return select('slots', row => row.eventId === id); },
      async saveEventTimeSlot(context, slot) {
        assert.ok(slot.startTime < slot.endTime, 'a slot cannot cross midnight');
        insert('slots', slot); return { success: true };
      }
    } },
    ScheduleService: { ScheduleService: {
      async getScheduleByEvent(context, id) { return select('schedules', row => row.eventId === id); },
      async generateAndSaveScheduleByEventItem(context, eventId, eventItemId, teams, venues, slots) {
        assert.equal(h.inTransaction, false, 'schedule generation owns its transaction');
        for (const id of teams) assert.ok(h.data.registrations.some(row => String(row.teamId) === id && row.status === 'approved'));
        insert('schedules', { eventId, eventItemId, round: 1, teamAId: Number(teams[0]), teamBId: Number(teams[1]),
          venueId: Number(venues[0].id), matchTime: slots[0].date + ' ' + slots[0].startTime, status: 'scheduled' });
        return { success: true };
      }
    } },
    ResultService: { ResultService: {
      async getResultBySchedule(context, id) { return find('scores', row => row.scheduleId === id); },
      async recordMatchResult(context, id, scoreA, scoreB) {
        assert.equal(h.inTransaction, false, 'result advancement needs committed reads');
        const match = h.data.schedules.find(row => row.id === id);
        insert('scores', { scheduleId: id, scoreA, scoreB, winnerTeamId: match.teamAId });
        match.status = 'finished';
        h.data.events.find(row => row.id === match.eventId).status = 'finished';
        return { success: true };
      }
    } }
  };
  const load = relative => {
    const file = path.resolve(root, relative);
    const base = path.basename(file, '.ets');
    if (mocks[base]) return mocks[base];
    if (cache.has(file)) return cache.get(file).exports;
    if (relative.startsWith('@kit.')) return {};
    const mod = { exports: {} }; cache.set(file, mod);
    const source = ts.transpileModule(fs.readFileSync(file, 'utf8'), { compilerOptions: {
      target: ts.ScriptTarget.ES2020, module: ts.ModuleKind.CommonJS
    } }).outputText;
    vm.runInNewContext('(function(require,module,exports){' + source + '\n})', { Date: Clock, Math, console })(
      id => id.startsWith('@kit.') ? {} : load(path.resolve(path.dirname(file), id + '.ets')), mod, mod.exports);
    return mod.exports;
  };
  h.data.users.push({ id: 7, account: 'real-admin', name: '真实管理员', school: '南宁学院', role: 'admin', enabled: true });
  h.data.users.push({ id: 8, account: 'real-student', name: '真实学生', school: '南宁学院', role: 'student', enabled: true });
  h.data.events.push({ id: 1, name: '原篮球赛', description: '正式赛事', hostSchool: '南宁学院', createdBy: 7,
    status: 'registering', registerDeadline: '2030-01-01 18:00' });
  h.data.registrations.push({ id: 1, eventItemId: 999, userId: 8, status: 'approved' });
  h.service = load('service/DiscoveryDemoService.ets').DiscoveryDemoService;
  return h;
}

test('creates 15 school/state fixtures with real orchestration and preserves original data', async () => {
  const h = harness(), original = copy(h.data);
  const result = await h.service.append({}, 7);
  assert.equal(result.success, true, result.message);
  assert.equal(result.created, 15); assert.equal(result.skipped, 0); assert.ok(result.scheduleId > 0);
  assert.equal(h.data.events.length, 16); assert.equal(h.data.users.length, 8);
  assert.equal(h.data.schedules.length, 6); assert.equal(h.data.scores.length, 3);
  assert.equal(h.data.registrations.length, 13);
  assert.deepEqual(h.data.users.slice(0, 2), original.users);
  assert.deepEqual(h.data.events[0], original.events[0]);
  assert.deepEqual(h.data.registrations[0], original.registrations[0]);
  const fixtures = h.data.events.slice(1);
  for (const school of new Set(fixtures.map(row => row.hostSchool))) {
    assert.deepEqual(fixtures.filter(row => row.hostSchool === school).map(row => row.status).sort(),
      ['not_started', 'registering', 'closed', 'ongoing', 'finished'].sort());
  }
  assert.equal(fixtures.filter(row => row.isInterSchool && row.scope === 'all').length, 2);
  for (const event of fixtures) {
    const start = new Date(event.startTime.replace(' ', 'T')).getTime();
    const end = new Date(event.endTime.replace(' ', 'T')).getTime();
    const deadline = new Date(event.registerDeadline.replace(' ', 'T')).getTime();
    assert.ok(deadline < start && start < end);
    if (event.status === 'finished') assert.ok(end < h.now);
    if (event.status === 'ongoing') assert.ok(start < h.now && end > h.now);
    if (event.status === 'closed') assert.ok(deadline < h.now && start > h.now);
    if (event.status === 'registering') assert.ok(deadline > h.now);
  }
});

test('second append reuses all fixtures without another registration, score or schedule', async () => {
  const h = harness(); await h.service.append({}, 7); const before = copy(h.data);
  const result = await h.service.append({}, 7);
  assert.equal(result.success, true, result.message);
  assert.equal(result.created, 0); assert.equal(result.skipped, 15);
  assert.deepEqual(h.data, before);
});

test('student, disabled admin and mismatched session cannot write fixtures', async () => {
  for (const mode of ['student', 'disabled', 'other']) {
    const h = harness();
    if (mode === 'student') h.auth = 8;
    if (mode === 'disabled') h.data.users[0].enabled = false;
    const before = copy(h.data);
    const result = await h.service.append({}, mode === 'other' ? 99 : 7);
    assert.equal(result.success, false); assert.deepEqual(h.data, before);
  }
});

test('interrupted team creation resumes the same event without duplicate teams', async () => {
  const h = harness(); h.failTeam = 2;
  const first = await h.service.append({}, 7);
  assert.equal(first.success, false);
  assert.equal(h.data.events.length, 5); assert.equal(h.data.teams.length, 1);
  h.failTeam = 0;
  const retried = await h.service.append({}, 7);
  assert.equal(retried.success, true, retried.message);
  assert.equal(h.data.events.length, 16); assert.equal(h.data.teams.length, 12);
  assert.equal(h.data.schedules.length, 6); assert.equal(h.data.registrations.length, 13);
});

test('unfinished fixture matches remain followable without rewriting old schedules or finished scores', async () => {
  const h = harness(); await h.service.append({}, 7);
  const before = copy(h.data); h.now += 2 * 24 * 60 * 60 * 1000;
  const result = await h.service.append({}, 7);
  assert.equal(result.success, true, result.message); assert.equal(result.created, 0);
  assert.deepEqual(h.data.scores, before.scores);
  assert.deepEqual(h.data.schedules.map(row => row.id), before.schedules.map(row => row.id));
  for (const match of h.data.schedules) {
    const old = before.schedules.find(row => row.id === match.id);
    assert.deepEqual(match, old);
  }
});

test('a foreign marker owner is preserved and blocks ambiguous reuse', async () => {
  const h = harness(); await h.service.append({}, 7);
  h.data.events[1].createdBy = 98; const before = copy(h.data);
  const result = await h.service.append({}, 7);
  assert.equal(result.success, false); assert.match(result.message, /归属冲突/);
  assert.deepEqual(h.data, before);
});

test('manually finished ongoing demo is never reopened or overwritten', async () => {
  const h = harness(); const first = await h.service.append({}, 7);
  const match = h.data.schedules.find(row => row.id === first.scheduleId);
  match.status = 'finished'; h.data.events.find(row => row.id === match.eventId).status = 'finished';
  h.data.scores.push({ id: 99, scheduleId: match.id, scoreA: 80, scoreB: 70, winnerTeamId: match.teamAId });
  const before = copy(h.data); h.now += 86400000;
  const result = await h.service.append({}, 7);
  assert.equal(result.success, true, result.message);
  assert.deepEqual(h.data.scores, before.scores);
  assert.deepEqual(h.data.schedules.find(row => row.id === match.id), match);
});

test('near midnight followable matches keep their slot within one calendar day', async () => {
  const h = harness(new Date(2026, 8, 22, 23, 50).getTime());
  const result = await h.service.append({}, 7);
  assert.equal(result.success, true, result.message);
  const match = h.data.schedules.find(row => row.id === result.scheduleId);
  assert.equal(match.matchTime, '2026-09-23 00:00');
  assert.ok(h.data.slots.every(row => row.startTime < row.endTime));
});
