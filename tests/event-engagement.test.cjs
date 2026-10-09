// Runs the real ArkTS service with deterministic platform/auth boundaries.
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const test = require('node:test');
const assert = require('node:assert/strict');
const ts = require('./load-typescript.cjs')();
const root = path.resolve(__dirname, '../entry/src/main/ets');
const STORE = 'campus_sports_event_engagement';
const DEMO_KEY = 'event_demo_baselines_v1';
const deferred = () => {
  let resolve;
  const promise = new Promise(done => { resolve = done; });
  return { promise, resolve };
};

function harness(stores = new Map()) {
  const h = { stores, now: 1800000000000, auth: 1, app: new Map(), writes: 0,
    failFlush: 0, followers: new Map([[1, 2], [2, 0]]), followerReads: [],
    users: [ { id: 1, account: 'one', enabled: true, role: 'admin' },
      { id: 2, account: 'two', enabled: true, role: 'student' } ],
    events: [ { id: 1, name: '真实篮球赛', hostSchool: '南宁学院', createdBy: 1 },
      { id: 2, name: '[演示]羽毛球赛', hostSchool: '南宁学院', createdBy: 1,
        status: 'ongoing', isInterSchool: true } ] };
  const store = name => {
    if (!stores.has(name)) stores.set(name, new Map());
    return stores.get(name);
  };
  class Clock extends Date { static now() { return h.now; } }
  const mocks = {
    RemoteGateway: { RemoteGateway: { initialize: async () => {}, isEnabled: () => false } },
    '@kit.ArkData': { preferences: { getPreferences: async (_context, name) => ({
      get: async (key, fallback) => store(name).has(key) ? store(name).get(key) : fallback,
      put: async (key, value) => {
        h.writes++; store(name).set(key, value);
        if (h.onPut) await h.onPut(key, value);
      },
      flush: async () => { if (h.failFlush-- > 0) throw new Error('disk unavailable'); }
    }) } },
    AuthService: { AuthService: { getCurrentUser: async () => {
      const user = h.users.find(user => user.id === h.auth);
      return user ? { ...user } : null;
    } } },
    EventService: { EventService: { getEventList: async () => {
      if (h.onEvents) await h.onEvents();
      return structuredClone(h.events);
    } } },
    FollowedEventService: { FollowedEventService: { getFollowerCounts: async (_context, ids) => {
      h.followerReads.push(Array.from(ids));
      return new Map(ids.map(id => [id, h.followers.get(id) || 0]));
    } } }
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
      Date: Clock, AppStorage: {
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
  h.service = load('service/EventEngagementService').EventEngagementService;
  return h;
}

test('real and demo events start at zero views; followers come from the follow service', async () => {
  const h = harness();
  const stats = await h.service.getStatsForEvents({}, [1, 2, 1, -1, 999]);
  assert.deepEqual(Array.from(stats, stat => [stat.eventId, stat.viewCount, stat.followerCount]),
    [[1, 0, 2], [2, 0, 0]]);
  assert.deepEqual(h.followerReads, [[1, 2]]);
  assert.ok(stats.every(stat => stat.hasDemoBaseline === false));
  assert.equal(h.writes, 0);
});

test('concurrent visits deduplicate for one account but keep both event visits', async () => {
  const h = harness();
  await Promise.all([h.service.recordView({}, 1), h.service.recordView({}, 1), h.service.recordView({}, 2)]);
  assert.equal((await h.service.getStats({}, 1)).viewCount, 1);
  assert.equal((await h.service.getStats({}, 2)).viewCount, 1);
  assert.equal(h.app.get('eventEngagementVersion'), 2);
});

test('deduplication persists across restarts and expires exactly after 30 seconds', async () => {
  const h = harness();
  await h.service.recordView({}, 1);
  const restarted = harness(h.stores);
  restarted.now += 29999;
  assert.equal((await restarted.service.recordView({}, 1)).viewCount, 1);
  restarted.now++;
  assert.equal((await restarted.service.recordView({}, 1)).viewCount, 2);
});

test('different accounts contribute independently and reused numeric ids do not share dedupe', async () => {
  const h = harness();
  await h.service.recordView({}, 1);
  h.auth = 2;
  assert.equal((await h.service.recordView({}, 1)).viewCount, 2);
  h.auth = 1; h.users[0].account = 'replacement';
  assert.equal((await h.service.recordView({}, 1)).viewCount, 3);
});

test('disk failure rolls back preferences cache and leaves the queue usable for retry', async () => {
  const h = harness(); h.failFlush = 1;
  await assert.rejects(h.service.recordView({}, 1), /保存失败/);
  assert.equal((await h.service.getStats({}, 1)).viewCount, 0);
  assert.equal(h.app.has('eventEngagementVersion'), false);
  assert.equal((await h.service.recordView({}, 1)).viewCount, 1);
});

test('account change during an in-flight read cannot record against the new login', async () => {
  const h = harness(); const entered = deferred(); const release = deferred();
  h.onEvents = async () => { entered.resolve(); await release.promise; };
  const operation = h.service.recordView({}, 1);
  await entered.promise;
  h.auth = 2;
  release.resolve();
  await assert.rejects(operation, /账号已变化/);
  assert.equal(h.writes, 0);
});

test('invalid, missing and unavailable-session visits never create counts', async () => {
  const h = harness();
  await assert.rejects(h.service.recordView({}, -1));
  await assert.rejects(h.service.recordView({}, 999));
  h.users[0].enabled = false;
  await assert.rejects(h.service.recordView({}, 1));
  assert.equal(h.writes, 0);
  assert.equal((await h.service.getStatsForEvents({}, [1])).length, 0);
});

test('invalid stored data fails without replacing it with invented zero counts', async () => {
  const h = harness();
  h.stores.set(STORE, new Map([['event_views_1', '{broken']]));
  await assert.rejects(h.service.recordView({}, 1));
  assert.equal(h.writes, 0);
  h.stores.get(STORE).set('event_views_1', JSON.stringify([{ accountKey: '1_one', count: -1, lastViewedAt: 0 }]));
  await assert.rejects(h.service.recordView({}, 1));
  assert.equal(h.writes, 0);
});

test('explicit admin seeding creates varied baselines for demo events only without changing real records', async () => {
  const h = harness();
  await h.service.recordView({}, 1);
  await h.service.recordView({}, 2);
  h.events.push({ id: 3, name: '[演示]篮球赛', hostSchool: '广西大学', createdBy: 1, status: 'finished' });
  const realViews = h.stores.get(STORE).get('event_views_1');
  const demoViews = h.stores.get(STORE).get('event_views_2');
  const followers = new Map(h.followers);
  const result = await h.service.seedDemoStats({}, 1);
  assert.equal(result.success, true, result.message);
  assert.equal(result.created, 2); assert.equal(result.skipped, 0);
  assert.equal(h.stores.get(STORE).get('event_views_1'), realViews);
  assert.equal(h.stores.get(STORE).get('event_views_2'), demoViews);
  assert.deepEqual(h.followers, followers, 'no fake follow relationship is created');
  const real = await h.service.getStats({}, 1);
  assert.deepEqual([real.viewCount, real.followerCount, real.hasDemoBaseline], [1, 2, false]);
  const baselines = JSON.parse(h.stores.get(STORE).get(DEMO_KEY));
  assert.deepEqual(baselines.map(row => row.eventId), [2, 3]);
  assert.equal(new Set(baselines.map(row => row.views + ':' + row.followers)).size, 2);
  for (const baseline of baselines) {
    assert.ok(baseline.views >= 200 && baseline.views <= 9000);
    assert.ok(baseline.followers >= 10 && baseline.followers <= 650);
    const stat = await h.service.getStats({}, baseline.eventId);
    assert.equal(stat.hasDemoBaseline, true);
    assert.equal(stat.viewCount, baseline.views + (baseline.eventId === 2 ? 1 : 0));
    assert.equal(stat.followerCount, baseline.followers);
  }
});

test('demo baselines are idempotent across state changes and process restarts', async () => {
  const h = harness(); await h.service.seedDemoStats({}, 1);
  const before = h.stores.get(STORE).get(DEMO_KEY), writes = h.writes;
  h.events[1].status = 'finished'; h.events[1].isInterSchool = false;
  const result = await h.service.seedDemoStats({}, 1);
  assert.equal(result.success, true, result.message);
  assert.equal(result.created, 0); assert.equal(result.skipped, 1);
  assert.equal(h.writes, writes); assert.equal(h.stores.get(STORE).get(DEMO_KEY), before);
  const current = await h.service.getStats({}, 2);
  const restarted = harness(h.stores); restarted.events = structuredClone(h.events);
  const after = await restarted.service.getStats({}, 2);
  assert.deepEqual([after.viewCount, after.followerCount], [current.viewCount, current.followerCount]);
  assert.equal((await restarted.service.seedDemoStats({}, 1)).created, 0);
  assert.equal(restarted.writes, 0);
});

test('real visits and follower increments or removals remain independent of seeded demo baselines', async () => {
  const h = harness(); await h.service.seedDemoStats({}, 1);
  const baseline = await h.service.getStats({}, 2);
  h.auth = 2;
  assert.equal((await h.service.recordView({}, 2)).viewCount, baseline.viewCount + 1);
  assert.equal((await h.service.recordView({}, 2)).viewCount, baseline.viewCount + 1);
  h.now += 30000;
  assert.equal((await h.service.recordView({}, 2)).viewCount, baseline.viewCount + 2);
  h.followers.set(2, 1);
  assert.equal((await h.service.getStats({}, 2)).followerCount, baseline.followerCount + 1);
  h.followers.set(2, 0);
  assert.equal((await h.service.getStats({}, 2)).followerCount, baseline.followerCount);
});

test('student, disabled admin, wrong operator and signed-out session cannot seed', async () => {
  for (const mode of ['student', 'disabled', 'wrong', 'signed-out']) {
    const h = harness();
    if (mode === 'student') h.auth = 2;
    if (mode === 'disabled') h.users[0].enabled = false;
    if (mode === 'signed-out') h.auth = 0;
    const result = await h.service.seedDemoStats({}, mode === 'wrong' ? 99 : 1);
    assert.equal(result.success, false); assert.equal(result.created, 0);
    assert.equal(h.writes, 0); assert.equal(h.app.has('eventEngagementVersion'), false);
  }
});

test('account or role changes during seeding reject before saving, including after preferences put', async () => {
  for (const moment of ['events', 'put']) {
    const h = harness();
    if (moment === 'events') h.onEvents = async () => { h.auth = 2; };
    else h.onPut = async () => { h.users[0].role = 'student'; };
    const result = await h.service.seedDemoStats({}, 1);
    assert.equal(result.success, false); assert.equal(result.created, 0);
    h.onEvents = undefined; h.onPut = undefined; h.auth = 1;
    assert.equal((await h.service.getStats({}, 2)).hasDemoBaseline, false);
    assert.equal((await h.service.getStats({}, 2)).viewCount, 0);
    assert.equal(h.app.has('eventEngagementVersion'), false);
  }
});

test('flush failure rolls back every proposed baseline and can be retried after restart', async () => {
  const h = harness();
  await h.service.recordView({}, 2);
  h.failFlush = 1;
  const result = await h.service.seedDemoStats({}, 1);
  assert.equal(result.success, false); assert.equal(result.created, 0);
  assert.equal((await h.service.getStats({}, 2)).viewCount, 1);
  assert.equal((await h.service.getStats({}, 2)).hasDemoBaseline, false);
  assert.equal(h.app.get('eventEngagementVersion'), 1);
  const restarted = harness(h.stores);
  const retried = await restarted.service.seedDemoStats({}, 1);
  assert.equal(retried.success, true, retried.message); assert.equal(retried.created, 1);
  assert.equal((await restarted.service.getStats({}, 2)).hasDemoBaseline, true);
});

test('concurrent seeding and real visits share the queue without duplicate baselines or lost views', async () => {
  const h = harness();
  const [first, second] = await Promise.all([
    h.service.seedDemoStats({}, 1), h.service.seedDemoStats({}, 1), h.service.recordView({}, 2)
  ]);
  assert.equal(first.success, true, first.message); assert.equal(second.success, true, second.message);
  assert.equal(first.created + second.created, 1);
  assert.equal(first.skipped + second.skipped, 1);
  const records = JSON.parse(h.stores.get(STORE).get(DEMO_KEY));
  assert.equal(records.length, 1);
  assert.equal((await h.service.getStats({}, 2)).viewCount, records[0].views + 1);
  assert.equal(h.app.get('eventEngagementVersion'), 2);
});

test('reused ids with different event identity do not inherit the old demo baseline', async () => {
  for (const field of ['name', 'hostSchool', 'createdBy']) {
    const h = harness(); await h.service.seedDemoStats({}, 1);
    h.events[1][field] = field === 'name' ? '[演示]替代赛事' : field === 'hostSchool' ? '深圳大学' : 77;
    const stats = await h.service.getStats({}, 2);
    assert.deepEqual([stats.viewCount, stats.followerCount, stats.hasDemoBaseline], [0, 0, false]);
    const result = await h.service.seedDemoStats({}, 1);
    assert.equal(result.created, 1); assert.equal(result.skipped, 0);
    assert.equal((await h.service.getStats({}, 2)).hasDemoBaseline, true);
  }
  const h = harness(); await h.service.seedDemoStats({}, 1);
  h.events[1].name = '正式羽毛球赛';
  assert.equal((await h.service.getStats({}, 2)).hasDemoBaseline, false);
  const writes = h.writes;
  assert.equal((await h.service.seedDemoStats({}, 1)).created, 0);
  assert.equal(h.writes, writes);
});

test('corrupt demo storage is preserved and does not block real-event statistics', async () => {
  const h = harness(); h.stores.set(STORE, new Map([[DEMO_KEY, '{broken']]));
  assert.equal((await h.service.seedDemoStats({}, 1)).success, false);
  assert.equal(h.stores.get(STORE).get(DEMO_KEY), '{broken'); assert.equal(h.writes, 0);
  const real = await h.service.getStats({}, 1);
  assert.deepEqual([real.viewCount, real.followerCount, real.hasDemoBaseline], [0, 2, false]);
});
