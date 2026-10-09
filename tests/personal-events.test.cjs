// Executes the actual ArkTS services, including existing student schedule visibility rules.
// Platform preferences/auth and DAO boundaries use deterministic in-memory fixtures.
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const test = require('node:test');
const assert = require('node:assert/strict');
const ts = require('./load-typescript.cjs')();
const root = path.resolve(__dirname, '../entry/src/main/ets');
const copy = value => value === undefined ? undefined : structuredClone(value);
const deferred = () => {
  let resolve;
  const promise = new Promise(done => { resolve = done; });
  return { promise, resolve };
};

function harness(stores = new Map()) {
  const h = { now: new Date(2026, 8, 22, 14, 0).getTime(), stores, app: new Map(), puts: 0,
    flushFailures: 0, eventReads: 0, auth: 1,
    data: { events: [], items: [], registrations: [], teams: [], schedules: [], venues: [], scores: [], users: [
      { id: 1, account: 'student-one', school: '南宁学院', role: 'student', enabled: true },
      { id: 2, account: 'student-two', school: '其他学校', role: 'student', enabled: true }
    ] } };
  class Clock extends Date {
    constructor(...args) { super(...(args.length ? args : [h.now])); }
    static now() { return h.now; }
  }
  const find = (table, predicate) => copy(h.data[table].find(predicate) || null);
  const select = (table, predicate) => copy(h.data[table].filter(predicate));
  const getStore = name => {
    if (!stores.has(name)) stores.set(name, new Map());
    return stores.get(name);
  };
  const mocks = {
    RemoteGateway: { RemoteGateway: { initialize: async () => {}, isEnabled: () => false } },
    LiveViewService: { LiveViewService: { synchronize: async () => '' } },
    '@kit.ArkData': { preferences: { getPreferences: async (_, name) => ({
      get: async (key, fallback) => getStore(name).has(key) ? getStore(name).get(key) : fallback,
      put: async (key, value) => { h.puts++; getStore(name).set(key, value); },
      flush: async () => { if (h.flushFailures-- > 0) throw new Error('disk unavailable'); }
    }) } },
    DBHelper: { DBHelper: { getInstance: () => ({ init: async () => {} }) } },
    Logger: { Logger: { info() {}, error() {}, warn() {} } },
    OperationLogService: { OperationLogService: {} },
    AuthService: { AuthService: { getCurrentUser: async () => find('users', user => user.id === h.auth) } },
    EventDao: { EventDao: class {
      async findAll() { h.eventReads++; if (h.onEvents) await h.onEvents(); return copy(h.data.events); }
      async findById(id) { return find('events', row => row.id === id); }
      async findByStatus(status) { return select('events', row => row.status === status); }
      async updateEvent() { throw new Error('unexpected event mutation'); }
    } },
    EventItemDao: { EventItemDao: class {
      async findById(id) { return find('items', row => row.id === id); }
      async findByEventId(id) { return select('items', row => row.eventId === id); }
    } },
    RegistrationDao: { RegistrationDao: class {
      async findByUser(id) { return select('registrations', row => row.userId === id); }
    } },
    TeamDao: { TeamDao: class { async findById(id) { return find('teams', row => row.id === id); } } },
    ScheduleDao: { ScheduleDao: class {
      async findByEventItemId(id) { return select('schedules', row => row.eventItemId === id); }
    } },
    VenueDao: { VenueDao: class { async findById(id) { return find('venues', row => row.id === id); } } },
    MatchResultDao: { MatchResultDao: class {
      async findByScheduleId(id) { return find('scores', row => row.scheduleId === id); }
    } }
  };
  const cache = new Map();
  const load = source => {
    const file = path.resolve(root, source.endsWith('.ets') ? source : source + '.ets');
    if (cache.has(file)) return cache.get(file).exports;
    const mod = { exports: {} }; cache.set(file, mod);
    const js = ts.transpileModule(fs.readFileSync(file, 'utf8'), { compilerOptions: {
      target: ts.ScriptTarget.ES2020, module: ts.ModuleKind.CommonJS
    } }).outputText;
    vm.runInNewContext('(function(require,module,exports){' + js + '\n})', {
      Date: Clock, console, AppStorage: {
        get: key => h.app.get(key), setOrCreate: (key, value) => h.app.set(key, value)
      }
    })(id => {
      if (mocks[id]) return mocks[id];
      if (mocks[path.basename(id)]) return mocks[path.basename(id)];
      if (id.startsWith('@kit.')) return {};
      return load(path.resolve(path.dirname(file), id));
    }, mod, mod.exports);
    return mod.exports;
  };
  h.follow = load('service/FollowedEventService').FollowedEventService;
  h.personal = load('service/PersonalEventsService').PersonalEventsService;
  h.registration = load('service/RegistrationService').RegistrationService;
  h.addEvent = (id, status = 'ongoing', extra = {}) => {
    const { Event } = load('model/Event');
    h.data.events.push(Object.assign(new Event(), { id, name: `篮球赛${id}`, status,
      hostSchool: '南宁学院', startTime: '2026-09-22 08:00', endTime: '2026-09-30 18:00',
      registerDeadline: '2099-01-01 10:00' }, extra));
  };
  h.addRegistration = (id, eventId, status = 'approved', extra = {}) => {
    const { Registration } = load('model/Registration');
    const { EventItem } = load('model/EventItem');
    h.data.items.push(Object.assign(new EventItem(), { id, eventId, name: '男子篮球', type: 'team' }));
    h.data.registrations.push(Object.assign(new Registration(), { id, eventItemId: id,
      userId: 1, status, teamId: id }, extra));
    h.data.teams.push({ id, name: `原始队名${id}`, eventItemId: id });
  };
  h.addMatch = (id, eventId, itemId, time, status = 'scheduled') => {
    h.data.teams.push({ id: 1000 + id, name: '对手', eventItemId: itemId });
    h.data.schedules.push({ id, eventId, eventItemId: itemId, round: 1, teamAId: itemId,
      teamBId: 1000 + id, matchTime: time, status, venueId: 1 });
    if (!h.data.venues.length) h.data.venues.push({ id: 1, name: '真实体育馆' });
  };
  return h;
}

test('multiple follows persist across service restart and stay isolated by account; unfollow is explicit', async () => {
  const h = harness(); h.addEvent(1); h.addEvent(2, 'closed', { hostSchool: '另一学校', scope: 'school' });
  await Promise.all([h.follow.setFollowing({}, 1, true), h.follow.setFollowing({}, 2, true)]);
  assert.deepEqual(Array.from(await h.follow.getFollowedEvents({}), e => e.id).sort(), [1, 2]);
  assert.equal(h.app.get('eventFollowVersion'), 2);
  h.auth = 2;
  assert.equal((await h.follow.getFollowedEvents({})).length, 0);
  await h.follow.setFollowing({}, 2, true);
  h.auth = 1;
  await h.follow.setFollowing({}, 1, false);
  const restarted = harness(h.stores); restarted.addEvent(1); restarted.addEvent(2);
  assert.deepEqual(Array.from(await restarted.follow.getFollowedEvents({}), e => e.id), [2]);
  restarted.auth = 2;
  assert.equal(await restarted.follow.isFollowing({}, 2), true);
  assert.equal(await restarted.follow.isFollowing({}, 1), false);
});

test('deleted events are omitted without rewriting preferences; explicit unfollow removes stale ids', async () => {
  const h = harness(); h.addEvent(1); await h.follow.setFollowing({}, 1, true);
  const puts = h.puts; h.data.events = [];
  assert.equal((await h.follow.getFollowedEvents({})).length, 0);
  assert.equal(await h.follow.isFollowing({}, 1), false);
  assert.equal(h.puts, puts, 'reading should not silently alter saved follows');
  assert.equal((await h.follow.setFollowing({}, 1, true)).success, false);
  assert.equal((await h.follow.setFollowing({}, 1, false)).success, true);
  h.addEvent(1);
  assert.equal((await h.follow.getFollowedEvents({})).length, 0);
});

test('account switch during queued write cannot attach an old request to the new account', async () => {
  const h = harness(); h.addEvent(1); h.addEvent(2);
  const started = deferred(), release = deferred();
  h.onEvents = async () => { h.onEvents = null; started.resolve(); await release.promise; };
  const first = h.follow.setFollowing({}, 1, true);
  await started.promise; h.auth = 2;
  const second = h.follow.setFollowing({}, 2, true);
  release.resolve();
  assert.equal((await first).success, false);
  assert.equal((await second).success, true);
  assert.deepEqual(Array.from(await h.follow.getFollowedEvents({}), e => e.id), [2]);
  h.auth = 1;
  assert.equal((await h.follow.getFollowedEvents({})).length, 0);
});

test('in-flight read is discarded after account switch and reused user ids cannot inherit another account', async () => {
  const h = harness(); h.addEvent(1); await h.follow.setFollowing({}, 1, true);
  const started = deferred(), release = deferred();
  h.onEvents = async () => { h.onEvents = null; started.resolve(); await release.promise; };
  const pending = h.follow.getFollowedEvents({}); await started.promise;
  h.auth = 2; release.resolve();
  assert.equal((await pending).length, 0);
  h.auth = 1; h.data.users[0].account = 'replacement-account';
  assert.equal((await h.follow.getFollowedEvents({})).length, 0);
});

test('disabled or logged-out accounts cannot read or change follows and a failed flush rolls back visible state', async () => {
  const h = harness(); h.addEvent(1); h.flushFailures = 1;
  assert.equal((await h.follow.setFollowing({}, 1, true)).success, false);
  assert.equal(await h.follow.isFollowing({}, 1), false);
  assert.equal(h.app.has('eventFollowVersion'), false);
  await h.follow.setFollowing({}, 1, true);
  h.data.users[0].enabled = false;
  assert.equal((await h.follow.getFollowedEvents({})).length, 0);
  assert.equal((await h.follow.setFollowing({}, 1, false)).success, false);
  h.auth = 0;
  assert.equal((await h.follow.setFollowing({}, 1, true)).success, false);
});

test('registration status takes precedence and all records including rejected/missing/unknown remain visible', async () => {
  const h = harness();
  for (const [id, status] of [[1, 'finished'], [2, 'ongoing'], [3, 'closed'], [4, 'unexpected']]) h.addEvent(id, status);
  h.addRegistration(11, 1, 'pending');
  h.addRegistration(12, 1, 'rejected', { rejectReason: '资料不全' });
  h.addRegistration(13, 1); h.addRegistration(14, 2); h.addRegistration(15, 3);
  h.addRegistration(16, 4); h.addRegistration(17, 99);
  h.addRegistration(18, 2, 'cancelled');
  const before = JSON.stringify(h.data);
  const rows = await h.personal.getMyEvents({});
  assert.deepEqual(Array.from(rows, row => row.status),
    ['pending', 'rejected', 'finished', 'ongoing', 'upcoming', 'unknown', 'unknown', 'unknown']);
  assert.deepEqual(Array.from(rows, row => row.statusLabel),
    ['审核中', '已驳回', '已结束', '进行中', '待参赛', '状态待确认', '状态待确认', '状态待确认']);
  assert.equal(rows[1].rejectReason, '资料不全'); assert.equal(rows[4].projectType, 'basketball');
  assert.equal(rows[4].teamName, '原始队名15');
  assert.equal(JSON.stringify(h.data), before, 'aggregation must not mutate registrations/events');
});

test('upcoming uses closest real visible future match, never finished/expired/pending matches', async () => {
  const h = harness(); h.addEvent(1); h.addRegistration(1, 1);
  h.addMatch(1, 1, 1, '2026-09-22 12:00');
  h.addMatch(2, 1, 1, '2026-09-22 14:10', 'finished');
  h.addMatch(3, 1, 1, '2026-09-22 14:20', 'pending');
  h.addMatch(4, 1, 1, '2026-09-22 15:30');
  h.addMatch(5, 1, 1, '2026-09-22 15:00');
  const next = await h.personal.getUpcomingMatch({});
  assert.equal(next.scheduleId, 5); assert.equal(next.timeText, '2026-09-22 15:00');
  assert.equal(next.venueName, '真实体育馆'); assert.equal(next.teamName, '原始队名1');
  assert.equal(next.projectType, 'basketball'); assert.equal(next.statusLabel, '待参赛');
  h.data.schedules = h.data.schedules.slice(0, 3);
  assert.equal(await h.personal.getUpcomingMatch({}), null, 'stale/completed matches cannot become pending publication');
});

test('unstarted event keeps underlying generated schedule hidden and fallback contains no invented time or venue', async () => {
  const h = harness(); h.addEvent(1, 'closed'); h.addRegistration(1, 1);
  h.addMatch(1, 1, 1, '2026-09-22 16:00');
  assert.equal((await h.registration.getMyScheduledMatches({}, 1)).length, 0);
  const next = await h.personal.getUpcomingMatch({});
  assert.equal(next.scheduleId, 0); assert.equal(next.timeText, '赛程待公布');
  assert.equal(next.venueName, '');
  assert.equal((await h.personal.getMyEvents({}))[0].venueName, '');
  h.data.events[0].endTime = '2026-09-21 18:00';
  assert.equal(await h.personal.getUpcomingMatch({}), null);
});

test('pending/rejected registrations never create upcoming entry and account switch clears personal reads', async () => {
  const h = harness(); h.addEvent(1); h.addRegistration(1, 1, 'pending');
  h.addRegistration(2, 1, 'rejected'); h.addMatch(1, 1, 1, '2026-09-22 16:00');
  assert.equal(await h.personal.getUpcomingMatch({}), null);
  const started = deferred(), release = deferred();
  h.onEvents = async () => { h.onEvents = null; started.resolve(); await release.promise; };
  const pending = h.personal.getMyEvents({}); await started.promise;
  h.auth = 2; release.resolve();
  assert.equal((await pending).length, 0);
  assert.equal((await h.personal.getMyEvents({})).length, 0);
  h.data.users[1].enabled = false;
  assert.equal(await h.personal.getUpcomingMatch({}), null);
});
