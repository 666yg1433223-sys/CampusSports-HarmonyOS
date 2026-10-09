const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const test = require('node:test');
const assert = require('node:assert/strict');
const ts = require('./load-typescript.cjs')();
const root = path.resolve(__dirname, '../entry/src/main/ets');
const copy = value => value === undefined ? undefined : structuredClone(value);

// Execute the actual fixture and bracket algorithm with controlled persistence boundaries.
function harness(time = new Date(2026, 8, 29, 14, 0).getTime()) {
  const h = { now: time, auth: 7, writes: 0, joins: 0, authCalls: 0, inTransaction: false,
    data: { events: [], items: [], users: [], teams: [], members: [], registrations: [],
      schedules: [], scores: [], slots: [], venues: [] } };
  class Clock extends Date {
    constructor(...args) { super(...(args.length ? args : [h.now])); }
    static now() { return h.now; }
  }
  const cache = new Map();
  const insert = (table, value) => {
    h.writes++;
    value.id = Math.max(0, ...h.data[table].map(row => row.id)) + 1;
    h.data[table].push(copy(value)); return value.id;
  };
  const update = (table, value) => {
    h.writes++;
    const index = h.data[table].findIndex(row => row.id === value.id);
    assert.ok(index >= 0); h.data[table][index] = copy(value); return 1;
  };
  const find = (table, predicate) => copy(h.data[table].find(predicate) || null);
  const select = (table, predicate) => copy(h.data[table].filter(predicate));
  const db = { init: async () => {}, runInTransaction: async run => {
    assert.equal(h.inTransaction, false, 'service transactions must not nest');
    const before = copy(h.data); h.inTransaction = true;
    try { return await run(); } catch (error) { h.data = before; throw error; }
    finally { h.inTransaction = false; }
  } };
  function register(itemId, userId, teamId) {
    assert.equal(h.inTransaction, false, 'registration service owns its transaction');
    const item = h.data.items.find(row => row.id === itemId);
    const event = h.data.events.find(row => row.id === item.eventId);
    assert.equal(event.status, 'registering');
    assert.ok(new Date(event.registerDeadline.replace(' ', 'T')).getTime() >= h.now);
    assert.ok(h.data.users.some(row => row.id === userId));
    assert.equal(h.data.registrations.some(row => row.userId === userId && row.eventItemId === itemId), false);
    const registration = { eventItemId: itemId, userId, teamId, status: 'pending' };
    insert('registrations', registration);
    insert('members', { teamId, userId });
    return { success: true, registration };
  }
  const mocks = {
    RemoteGateway: { RemoteGateway: { initialize: async () => {}, isEnabled: () => false } },
    DBHelper: { DBHelper: { getInstance: () => db } },
    Logger: { Logger: { info() {}, error() {}, warn() {} } },
    PasswordUtil: { PasswordUtil: { hashPassword: async () => 'hashed-local-demo-password' } },
    AuthService: { AuthService: { getCurrentUser: async () => {
      h.authCalls++; if (h.onAuth) h.onAuth();
      return find('users', row => row.id === h.auth);
    } } },
    EventDao: { EventDao: class {
      async findAll() { return copy(h.data.events); }
      async findById(id) { return find('events', row => row.id === id); }
    } },
    UserDao: { UserDao: class {
      async findByAccount(account) { return find('users', row => row.account === account); }
      async insertUser(value) { return insert('users', value); }
    } },
    RegistrationDao: { RegistrationDao: class {
      async findByEventItem(id) { return select('registrations', row => row.eventItemId === id); }
      async findByEventItemAndUser(id, userId) {
        return find('registrations', row => row.eventItemId === id && row.userId === userId);
      }
    } },
    TeamDao: { TeamDao: class { async findById(id) { return find('teams', row => row.id === id); } } },
    TeamMemberDao: { TeamMemberDao: class {
      async findByTeamId(id) { return select('members', row => row.teamId === id); }
    } },
    EventService: { EventService: {
      async createEventWithItems(context, event, items) {
        const policy = load('common/utils/SportFormatPolicy.ets').SportFormatPolicy;
        for (const item of items) assert.equal(policy.validateConfiguration(item.formatCode, item.type,
          item.maxParticipants, item.teamSizeLimit), '');
        const id = insert('events', event);
        for (const item of items) { item.eventId = id; insert('items', item); }
        return id;
      },
      async getItemsByEvent(context, id) { return select('items', row => row.eventId === id); },
      async updateEvent(context, event) {
        if (h.failReady && event.description.endsWith('[校际演示-v1:已完成]')) {
          h.failReady = false; throw new Error('injected completion marker failure');
        }
        return !!update('events', event);
      },
      async updateEventStatus(context, id, status) {
        h.writes++; h.data.events.find(row => row.id === id).status = status; return true;
      }
    } },
    RegistrationService: { RegistrationService: {
      async createTeam(context, itemId, captainId, name) {
        const teamId = insert('teams', { eventItemId: itemId, captainId, name });
        return register(itemId, captainId, teamId);
      },
      async joinTeam(context, teamId, userId) {
        h.joins++;
        if (h.failJoin === h.joins) return { success: false, message: 'injected join failure' };
        const team = h.data.teams.find(row => row.id === teamId);
        const item = h.data.items.find(row => row.id === team.eventItemId);
        assert.ok(h.data.members.filter(row => row.teamId === teamId).length < item.teamSizeLimit);
        return register(item.id, userId, teamId);
      },
      async batchAuditRegistrations(context, ids) {
        for (const id of ids) { h.writes++; h.data.registrations.find(row => row.id === id).status = 'approved'; }
        return { successCount: ids.length };
      }
    } },
    VenueService: { VenueService: {
      async getVenues() { return copy(h.data.venues); },
      async saveVenue(context, venue) { insert('venues', venue); return { success: true }; },
      async getEventTimeSlots(context, id) { return select('slots', row => row.eventId === id); },
      async saveEventTimeSlot(context, slot) {
        assert.ok(slot.startTime < slot.endTime, 'each slot stays within its calendar day');
        insert('slots', slot); return { success: true };
      }
    } },
    ScheduleService: { ScheduleService: {
      async getScheduleByEvent(context, id) { return select('schedules', row => row.eventId === id); },
      async generateAndSaveScheduleByEventItem(context, eventId, eventItemId, teams, venues, slots) {
        assert.equal(h.inTransaction, false, 'schedule service owns its transaction');
        const item = h.data.items.find(row => row.id === eventItemId);
        for (const teamId of teams) {
          const members = h.data.registrations.filter(row => String(row.teamId) === teamId && row.status === 'approved');
          assert.equal(members.length, item.teamSizeLimit);
          assert.equal(new Set(members.map(row => h.data.users.find(user => user.id === row.userId).school)).size, 1);
        }
        const algorithm = load('service/ScheduleAlgorithm.ets').ScheduleAlgorithm;
        const bracket = algorithm.generateBracket(teams);
        const planned = algorithm.scheduleBracket(bracket, venues, slots);
        assert.equal(planned.unscheduled.length, 0);
        assert.equal(algorithm.detectConflicts(planned.scheduled).length, 0);
        assert.equal(h.data.schedules.filter(row => row.eventId === eventId).length, 0, 'never replace existing schedules');
        for (const match of planned.scheduled) insert('schedules', { eventId, eventItemId, round: match.round,
          teamAId: match.teamAId === null ? null : Number(match.teamAId),
          teamBId: match.teamBId === null ? null : Number(match.teamBId),
          venueId: Number(match.venueId), matchTime: match.date + ' ' + match.startTime, status: 'scheduled' });
        return { success: true };
      }
    } },
    ResultService: { ResultService: {
      async getResultBySchedule(context, id) { return find('scores', row => row.scheduleId === id); },
      async recordMatchResult(context, id, scoreA, scoreB) {
        assert.equal(h.inTransaction, false, 'result advancement requires committed reads');
        const match = h.data.schedules.find(row => row.id === id);
        assert.ok(match.teamAId && match.teamBId);
        assert.equal(h.data.scores.some(row => row.scheduleId === id), false);
        insert('scores', { scheduleId: id, scoreA, scoreB, winnerTeamId: scoreA > scoreB ? match.teamAId : match.teamBId });
        match.status = 'finished';
        const schedules = h.data.schedules.filter(row => row.eventId === match.eventId);
        const round = schedules.filter(row => row.round === match.round);
        if (round.every(row => row.status === 'finished')) {
          const next = schedules.find(row => row.round === match.round + 1);
          if (next) {
            const winners = round.map(row => h.data.scores.find(score => score.scheduleId === row.id).winnerTeamId);
            next.teamAId = winners[0]; next.teamBId = winners[1];
          }
        }
        if (schedules.every(row => row.status === 'finished')) {
          h.data.events.find(row => row.id === match.eventId).status = 'finished';
        }
        return { success: true };
      }
    } }
  };
  function load(relative) {
    const file = path.resolve(root, relative);
    const base = path.basename(file, '.ets');
    if (mocks[base]) return mocks[base];
    if (cache.has(file)) return cache.get(file).exports;
    const mod = { exports: {} }; cache.set(file, mod);
    const output = ts.transpileModule(fs.readFileSync(file, 'utf8'), { compilerOptions: {
      target: ts.ScriptTarget.ES2020, module: ts.ModuleKind.CommonJS
    } }).outputText;
    vm.runInNewContext('(function(require,module,exports){' + output + '\n})', { Date: Clock, Math, console })(
      id => id.startsWith('@kit.') ? {} : load(path.resolve(path.dirname(file), id + '.ets')), mod, mod.exports);
    return mod.exports;
  }
  h.data.users.push({ id: 7, account: 'real-admin', name: '真实管理员', school: '南宁学院', role: 'admin', enabled: true });
  h.data.users.push({ id: 8, account: 'real-student', name: '真实学生', school: '南宁学院', role: 'student', enabled: true });
  h.data.events.push({ id: 1, name: '原赛事', description: '正式赛事', hostSchool: '南宁学院', createdBy: 7,
    status: 'registering', registerDeadline: '2030-01-01 18:00' });
  h.data.registrations.push({ id: 1, eventItemId: 999, userId: 8, status: 'approved' });
  h.service = load('service/InterSchoolDemoService.ets').InterSchoolDemoService;
  return h;
}

test('five cross-school fixtures have complete sport rosters, real brackets and preserve unrelated data', async () => {
  const h = harness(), before = copy(h.data);
  const result = await h.service.append({}, 7);
  assert.equal(result.success, true, result.message);
  assert.equal(result.created, 5); assert.equal(result.skipped, 0); assert.equal(result.scheduleCount, 15);
  assert.equal(h.data.scores.length, 5);
  assert.deepEqual(h.data.events[0], before.events[0]);
  assert.deepEqual(h.data.users.slice(0, 2), before.users);
  assert.deepEqual(h.data.registrations[0], before.registrations[0]);
  assert.equal(h.auth, 7, 'no automatic account switch');
  const schools = new Set(h.data.users.slice(2).map(row => row.school));
  assert.deepEqual([...schools].sort(), ['南宁学院', '广西大学', '广西民族大学', '南宁师范大学',
    '广西医科大学', '桂林电子科技大学', '深圳大学'].sort());
  assert.deepEqual(h.data.events.slice(1).map(row => row.status).sort(), ['ongoing', 'ongoing', 'closed', 'closed', 'finished'].sort());
  assert.equal(h.data.registrations.length, 57);
  for (const event of h.data.events.slice(1)) {
    assert.ok(event.isInterSchool && event.scope === 'all' && event.name.startsWith('[演示]'));
    assert.match(event.description, /均为本地模拟/);
    const item = h.data.items.find(row => row.eventId === event.id);
    const teams = h.data.teams.filter(row => row.eventItemId === item.id);
    assert.equal(teams.length, 4);
    assert.equal(new Set(teams.map(team => h.data.users.find(user => user.id === team.captainId).school)).size, 4);
    assert.ok(teams.every(team => team.name.startsWith(h.data.users.find(user => user.id === team.captainId).school + '·')));
    const schedules = h.data.schedules.filter(row => row.eventId === event.id);
    assert.equal(schedules.length, 3); assert.equal(Math.max(...schedules.map(row => row.round)), 2);
    const timestamp = text => new Date(text.replace(' ', 'T')).getTime();
    assert.ok(timestamp(event.registerDeadline) < timestamp(event.startTime));
    assert.ok(timestamp(event.startTime) < timestamp(event.endTime));
    if (event.status === 'closed') assert.ok(timestamp(event.startTime) > h.now);
    if (event.status === 'ongoing') assert.ok(timestamp(event.startTime) < h.now && timestamp(event.endTime) > h.now);
    if (event.status === 'finished') assert.ok(timestamp(event.endTime) < h.now);
  }
  const basketball = h.data.events.find(row => row.description.startsWith('[校际演示-v1:nanning-basketball]'));
  const final = h.data.schedules.find(row => row.eventId === basketball.id && row.round === 2);
  assert.ok(final.teamAId && final.teamBId, 'semifinal scores must resolve the final opponents');
});

test('repeat append writes nothing, including when generated scores have been manually edited', async () => {
  const h = harness(); await h.service.append({}, 7);
  h.data.scores[0].scoreA = 26;
  const before = copy(h.data), writes = h.writes;
  h.now += 5 * 86400000;
  const result = await h.service.append({}, 7);
  assert.equal(result.success, true, result.message);
  assert.equal(result.created, 0); assert.equal(result.skipped, 5);
  assert.deepEqual(h.data, before); assert.equal(h.writes, writes);
});

test('student, disabled admin, wrong operator and signed-out session cannot create data', async () => {
  for (const kind of ['student', 'disabled', 'wrong', 'signed-out']) {
    const h = harness();
    if (kind === 'student') h.auth = 8;
    if (kind === 'disabled') h.data.users[0].enabled = false;
    if (kind === 'signed-out') h.auth = 0;
    const before = copy(h.data);
    const result = await h.service.append({}, kind === 'wrong' ? 99 : 7);
    assert.equal(result.success, false); assert.deepEqual(h.data, before); assert.equal(h.writes, 0);
  }
});

test('interrupted member registration resumes the existing teams without duplicate members or matches', async () => {
  const h = harness(); h.failJoin = 3;
  const first = await h.service.append({}, 7);
  assert.equal(first.success, false);
  const originalTeams = copy(h.data.teams);
  h.failJoin = 0;
  const result = await h.service.append({}, 7);
  assert.equal(result.success, true, result.message);
  assert.equal(h.data.events.length, 6); assert.equal(h.data.teams.length, 20);
  assert.equal(h.data.registrations.length, 57); assert.equal(h.data.members.length, 56);
  assert.equal(h.data.schedules.length, 15);
  assert.deepEqual(h.data.teams.slice(0, originalTeams.length), originalTeams);
  assert.equal(new Set(h.data.members.map(row => row.teamId + ':' + row.userId)).size, 56);
});

test('retry after final completion marker failure preserves recorded results and advanced opponents', async () => {
  const h = harness(); h.failReady = true;
  assert.equal((await h.service.append({}, 7)).success, false);
  const scores = copy(h.data.scores), firstSchedules = copy(h.data.schedules);
  const result = await h.service.append({}, 7);
  assert.equal(result.success, true, result.message);
  assert.deepEqual(h.data.scores.slice(0, scores.length), scores);
  assert.deepEqual(h.data.schedules.slice(0, firstSchedules.length), firstSchedules);
  assert.equal(h.data.schedules.length, 15);
});

test('a finished fixture missing only its marker is not reopened on retry', async () => {
  const h = harness(); await h.service.append({}, 7);
  const finished = h.data.events.find(row => row.status === 'finished');
  finished.description = finished.description.replace('\n[校际演示-v1:已完成]', '');
  const scores = copy(h.data.scores);
  const result = await h.service.append({}, 7);
  assert.equal(result.success, true, result.message);
  assert.equal(h.data.events.find(row => row.id === finished.id).status, 'finished');
  assert.deepEqual(h.data.scores, scores);
});

test('foreign marker owner and foreign registration stop repair without replacing their data', async () => {
  for (const kind of ['owner', 'roster']) {
    const h = harness(); h.failJoin = 1;
    await h.service.append({}, 7); h.failJoin = 0;
    if (kind === 'owner') h.data.events[1].createdBy = 99;
    else h.data.registrations.push({ id: 99, eventItemId: h.data.items[0].id, userId: 8, status: 'pending' });
    const before = copy(h.data);
    const result = await h.service.append({}, 7);
    assert.equal(result.success, false); assert.deepEqual(h.data, before);
  }
});

test('near midnight schedules keep legal dates, chronological rounds and nonempty opponents', async () => {
  for (const hour of [0, 23]) {
    const h = harness(new Date(2026, 8, 29, hour, 55).getTime());
    const result = await h.service.append({}, 7);
    assert.equal(result.success, true, result.message);
    assert.ok(h.data.slots.every(row => row.startTime < row.endTime));
    for (const event of h.data.events.slice(1)) {
      const schedules = h.data.schedules.filter(row => row.eventId === event.id);
      const first = schedules.filter(row => row.round === 1);
      const final = schedules.find(row => row.round === 2);
      assert.ok(first.every(row => row.teamAId && row.teamBId && row.matchTime < final.matchTime));
    }
  }
});
