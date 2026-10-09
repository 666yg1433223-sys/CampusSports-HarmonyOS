// Runs the real service source with in-memory platform doubles. This is not a device test.
// node tests/native-services.test.cjs [path-to-typescript.js]
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const assert = require('node:assert/strict');
const ts = require('./load-typescript.cjs')();
const root = path.resolve(__dirname, '../entry/src/main/ets');
const LIVE = 'campus_sports_live_match';
const NOTIFY = 'campus_sports_notifications';
const RECORD = 'followed_match';
const FOLLOW = 'liveFollowScheduleId';
const PENDING = 'liveFollowStopPending';
const cases = [];
const test = (name, run) => cases.push({ name, run });
const deferred = () => {
  let resolve;
  const promise = new Promise(done => { resolve = done; });
  return { promise, resolve };
};
function minuteText() {
  const d = new Date();
  const pad = n => String(n).padStart(2, '0');
  return `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())} ${pad(d.getHours())}:${pad(d.getMinutes())}`;
}
function harness(existingStores) {
  const h = {
    stores: existingStores || new Map(), app: new Map(), writes: [], calls: [], active: new Map(),
    user: { id: 7, account: 'admin', role: 'admin', enabled: true }, stopCode: 0, enabled: true, supported: true,
    readError: false, flushFailures: 0, flushes: 0, permissionError: false, api: 24,
    materialCalls: 0, immersiveSupported: true, materialState: 'enable', announcements: [], now: Date.now(),
    schedule: { id: 5, eventId: 1, eventItemId: 2, teamAId: 3, teamBId: 4,
      round: 1, matchTime: minuteText(), status: 'scheduled' }
  };
  h.store = name => {
    if (!h.stores.has(name)) h.stores.set(name, new Map());
    return h.stores.get(name);
  };
  const preferences = { getPreferences: async (_ctx, name) => {
    if (h.readError) throw new Error('read failed');
    return {
      get: async (key, fallback) => h.store(name).has(key) ? h.store(name).get(key) : fallback,
      put: async (key, value) => { h.store(name).set(key, value); },
      delete: async key => { h.store(name).delete(key); },
      flush: async () => { h.flushes++; if (h.flushFailures-- > 0) throw new Error('flush failed'); }
    };
  } };
  const liveViewManager = {
    LayoutType: { LAYOUT_TYPE_SCORE: 1 }, CapsuleType: { CAPSULE_TYPE_TEXT: 1, CAPSULE_TYPE_TIMER: 2 },
    isLiveViewEnabled: async () => h.liveEnabled !== false,
    getActiveLiveView: async id => {
      if (h.onGetActive) await h.onGetActive();
      if (!h.active.has(id)) throw { code: 1003500009, message: 'absent' };
      return h.active.get(id);
    },
    startLiveView: async view => {
      h.calls.push('start');
      if (h.onStart) await h.onStart(view);
      h.active.set(view.id, view); return { resultCode: 0 };
    },
    updateLiveView: async view => {
      h.calls.push('update');
      if (h.onUpdate) await h.onUpdate();
      h.active.set(view.id, view);
      return { resultCode: 0 };
    },
    stopLiveView: async view => {
      h.lastStoppedView = view;
      h.calls.push('stop');
      if (h.stopError || h.stopErrorIds?.has(view.id)) throw { code: 1003500001, message: 'temporary failure' };
      if (h.stopCode === 0) h.active.delete(view.id);
      return { resultCode: h.stopCode };
    }
  };
  const wantAgent = { OperationType: { START_ABILITY: 1 }, getWantAgent: async info => {
    if (h.onWant) await h.onWant();
    return info;
  } };
  const notificationManager = {
    ContentType: { NOTIFICATION_CONTENT_BASIC_TEXT: 1 },
    isNotificationEnabled: async () => {
      if (h.permissionError) throw new Error('permission query failed');
      return h.enabled;
    },
    publish: async request => { h.calls.push('notify'); h.lastNotification = request; },
    cancelAll: async () => { h.calls.push('cancelAll'); if (h.cancelError) throw new Error('cancel failed'); },
    cancel: async (id, label) => { h.calls.push(`cancel:${label}:${id}`); }
  };
  const mocks = {
    RemoteGateway: { RemoteGateway: { initialize: async () => {}, isEnabled: () => false } },
    '@kit.CoreFileKit': { fileIo: {
      access: async () => true,
      unlink: async () => { h.calls.push('unlink'); },
      copyFile: async () => { h.calls.push('copyFile'); }
    } },
    '@kit.ArkData': { preferences }, '@kit.LiveViewKit': { liveViewManager },
    '@kit.NotificationKit': { notificationManager },
    '@ohos.app.ability.wantAgent': { default: wantAgent },
    '@kit.BasicServicesKit': { deviceInfo: { get sdkApiVersion() { return h.api; } } },
    '@kit.ArkUI': { uiMaterial: {
      isImmersiveMaterialSupported: () => {
        h.materialCalls++;
        if (h.materialError) throw new Error('material capability query failed');
        return h.immersiveSupported;
      },
      getMaterialInfo: () => {
        h.materialCalls++;
        if (h.materialInfoError) throw new Error('application material state query failed');
        return { state: h.materialState };
      },
      MaterialState: { ENABLE: 'enable', DISABLE: 'disable', DEFAULT: 'default' },
      ImmersiveStyle: { THIN: 1, THICK: 3, ULTRA_THICK: 4 },
      ImmersiveMaterial: class { constructor() { h.materialCalls++; } }
    } },
    'Logger': { Logger: { warn() {}, info() {}, error() {} } },
    'DBHelper': { DBHelper: { getInstance: () => ({
      init: async () => {}, getDatabaseFilePath: () => 'fake.db',
      closeStore: async () => { h.calls.push('closeDB'); }
    }) } },
    'AuthService': { AuthService: { getCurrentUser: async () => h.user } },
    'EventService': { EventService: {
      getEventDetail: async (_ctx, id) => (h.events || [{ id: 1, name: '校园杯', status: 'ongoing' }]).find(e => e.id === id) || null,
      getEventList: async () => h.events || [{ id: 1, name: '校园杯', status: 'ongoing' }],
      getItemsByEvent: async (_ctx, eventId) => (h.schedules || [h.schedule])
        .filter(schedule => schedule.eventId === eventId)
        .map(schedule => ({ id: schedule.eventItemId, eventId, type: 'team', name: '篮球' }))
    } },
    'ScheduleService': { ScheduleService: {
      getScheduleById: async (_ctx, id) => (h.schedules || [h.schedule]).find(s => s.id === id) || null,
      getScheduleByEvent: async (_ctx, id) => (h.schedules || [h.schedule]).filter(s => s.eventId === id),
      getTeamsByEventItem: async (_ctx, eventItemId) => (h.schedules || [h.schedule])
        .filter(schedule => schedule.eventItemId === eventItemId)
        .flatMap(schedule => [schedule.teamAId, schedule.teamBId])
        .map(id => ({ id, eventItemId, name: `队伍${id}` }))
    } },
    'ResultService': { ResultService: { getResultBySchedule: async () => h.result || null } },
    'AnnouncementService': { AnnouncementService: { getAnnouncementsByEvent: async () => {
      if (h.onAnnouncements) await h.onAnnouncements();
      return h.announcements;
    } } },
    'UserDao': { UserDao: class { async findAll() { return h.users || [h.user].filter(Boolean); } } }
  };
  const cache = new Map();
  const globals = {
    Date: class extends Date { static now() { return h.now; } },
    AppStorage: { get: key => h.app.get(key),
      setOrCreate: (key, value) => { h.app.set(key, value); h.writes.push({ key, value }); } },
    canIUse: () => h.supported,
    SheetSize: { FIT_CONTENT: 'fit-content' }, Color: { Transparent: 'transparent' }, $r: value => value,
    BlurStyle: { Thick: 'thick' }, BarStyle: { STANDARD: 'standard', STACK: 'stack' },
    console
  };
  function load(file) {
    const full = path.resolve(root, file.endsWith('.ets') ? file : file + '.ets');
    if (cache.has(full)) return cache.get(full).exports;
    const module = { exports: {} };
    cache.set(full, module);
    const source = fs.readFileSync(full, 'utf8');
    const js = ts.transpileModule(source, { compilerOptions: { target: ts.ScriptTarget.ES2020,
      module: ts.ModuleKind.CommonJS }, fileName: full.replace(/\.ets$/, '.ts') }).outputText;
    const requireMock = id => {
      const key = path.basename(id);
      if (Object.hasOwn(mocks, id)) return mocks[id];
      if (Object.hasOwn(mocks, key)) return mocks[key];
      if (id.startsWith('.')) return load(path.resolve(path.dirname(full), id));
      throw new Error(`Unmocked module ${id}`);
    };
    vm.runInNewContext('(function(require,module,exports){' + js + '\n})', globals, { filename: full })(requireMock, module, module.exports);
    return module.exports;
  }
  h.live = load('service/LiveViewService').LiveViewService;
  h.followed = load('service/FollowedEventService').FollowedEventService;
  h.followPolicy = load('common/utils/FollowedLiveMatchPolicy').FollowedLiveMatchPolicy;
  h.notify = load('service/NotificationService').NotificationService;
  h.material = load('common/theme/NativeSurface').NativeSurface;
  h.colors = load('common/theme/ColorConstants').ColorConstants;
  h.floatingTabs = load('common/theme/FloatingTabBarTheme').FloatingTabBarTheme;
  h.backup = load('service/BackupService').BackupService;
  h.seed = () => {
    const record = { id: 99, ownerId: 7, scheduleId: 5, matchTime: h.schedule.matchTime,
      identity: '1|2|3|4|1', expiresAt: Date.now() + 3600000 };
    h.store(LIVE).set(RECORD, JSON.stringify(record));
    h.active.set(99, { id: 99, liveViewData: { primary: {}, capsule: { status: 1 } } });
    h.app.set(FOLLOW, 5);
  };
  return h;
}

test('SCORE creation supplies bundled icons required by API 24 devices', async () => {
  const h = harness(); await h.live.follow({}, 5);
  const view = Array.from(h.active.values())[0];
  const layout = view.liveViewData.primary.layoutData;
  for (const key of ['hostIcon', 'guestIcon']) {
    assert.equal(typeof layout[key], 'string', `${key} is required when creating SCORE`);
    assert.ok(fs.existsSync(path.resolve(root, '../resources/rawfile', layout[key])));
  }
  assert.equal(typeof view.liveViewData.capsule.icon, 'string', 'capsule icon is required on creation');
  assert.ok(fs.existsSync(path.resolve(root, '../resources/rawfile', view.liveViewData.capsule.icon)));
  assert.match(view.liveViewData.capsule.backgroundColor, /^#[0-9A-F]{8}$/i);
});

test('stop omits placeholder cover-screen data returned by system queries', async () => {
  const h = harness(); h.seed(); h.active.get(99).liveViewData.external = {};
  await h.live.stop({});
  assert.equal(Object.hasOwn(h.lastStoppedView.liveViewData, 'external'), false);
  assert.equal(h.lastStoppedView.liveViewData.primary.keepTime, 0);
  assert.equal(h.lastStoppedView.liveViewData.capsule.status, -1);
});

test('partial stop remains pending and refresh retries stop without update', async () => {
  const h = harness(); h.seed(); h.stopCode = 1;
  await h.live.stop({});
  assert.equal(JSON.parse(h.store(LIVE).get(RECORD)).stopRequested, true);
  assert.equal(h.app.get(FOLLOW), 0);
  await h.live.refresh({});
  assert.deepEqual(h.calls, ['stop', 'stop']);
  assert.equal(h.app.get(PENDING), true);
  h.stopCode = 0; await h.live.refresh({});
  assert.equal(h.store(LIVE).has(RECORD), false);
  assert.equal(h.app.get(PENDING), false);
});
test('restart preserves stop intent after a platform exception', async () => {
  const h = harness(); h.seed(); h.stopError = true; await h.live.stop({});
  const restarted = harness(h.stores); restarted.active = h.active;
  await restarted.live.refresh({});
  assert.deepEqual(restarted.calls, ['stop']);
  assert.equal(restarted.store(LIVE).has(RECORD), false);
});
test('failed flush is retried even if preference cache already contains stopRequested', async () => {
  const h = harness(); h.seed(); h.flushFailures = 1; h.stopCode = 1;
  await h.live.stop({}); assert.equal(h.calls.length, 0);
  const firstFlushes = h.flushes;
  await h.live.refresh({});
  assert.ok(h.flushes > firstFlushes);
  assert.deepEqual(h.calls, ['stop']);
});
test('new explicit follow recovers after stop could not read empty storage', async () => {
  const h = harness(); h.readError = true; await h.live.stop({}); h.readError = false;
  await h.live.follow({}, 5); await h.live.refresh({});
  assert.deepEqual(h.calls, ['start', 'update']);
  assert.equal(h.app.get(FOLLOW), 5);
});
test('logout during getActive prevents old refresh from updating or restoring a badge', async () => {
  const h = harness(); h.seed(); const entered = deferred(); const release = deferred();
  h.onGetActive = async () => { h.onGetActive = null; entered.resolve(); await release.promise; };
  const refreshing = h.live.refresh({}); await entered.promise;
  const stopping = h.live.stop({}); h.user = null; release.resolve();
  await Promise.all([refreshing, stopping]);
  assert.equal(h.calls.includes('update'), false);
  assert.equal(h.app.get(FOLLOW), 0);
});
test('logout while constructing Want prevents startLiveView', async () => {
  const h = harness(); const entered = deferred(); const release = deferred();
  h.onWant = async () => { h.onWant = null; entered.resolve(); await release.promise; };
  const following = h.live.follow({}, 5); await entered.promise;
  const stopping = h.live.stop({}); h.user = null; release.resolve();
  await Promise.all([following, stopping]);
  assert.equal(h.calls.includes('start'), false);
  assert.equal(h.app.get(FOLLOW), 0);
});
test('logout during an in-flight update cannot write a positive follow badge afterward', async () => {
  const h = harness(); h.seed(); const entered = deferred(); const release = deferred();
  h.onUpdate = async () => { entered.resolve(); await release.promise; };
  const refreshing = h.live.refresh({}); await entered.promise;
  const stopping = h.live.stop({}); const mark = h.writes.length; h.user = null; release.resolve();
  await Promise.all([refreshing, stopping]);
  assert.equal(h.writes.slice(mark).some(w => w.key === FOLLOW && w.value > 0), false);
});
test('corrupted local records are recoverable and never claim system cleanup succeeded', async () => {
  for (const value of ['{broken', 'null', '[]', '{}', JSON.stringify({ id: 2147483648 })]) {
    const h = harness(); h.store(LIVE).set(RECORD, value);
    const message = await h.live.stop({});
    assert.ok(message.includes('如系统仍有旧实况窗'));
    assert.equal(h.store(LIVE).has(RECORD), false);
    await h.live.follow({}, 5); assert.equal(h.calls.includes('start'), true);
  }
});
test('natural completion closes the view and clears the followed match', async () => {
  const h = harness(); h.seed(); h.schedule.status = 'finished';
  await h.live.refresh({});
  assert.deepEqual(h.calls, ['stop']);
  assert.equal(h.app.get(FOLLOW), 0);
});

function seedTwoEvents(h) {
  h.events = [{ id: 1, name: '校园杯', status: 'ongoing' }, { id: 8, name: '校际杯', status: 'ongoing' }];
  h.schedules = [h.schedule, { ...h.schedule, id: 9, eventId: 8, eventItemId: 10, teamAId: 11, teamBId: 12 }];
}
function savedLiveRecords(h) {
  const value = h.store(LIVE).get(RECORD);
  if (!value) return [];
  const parsed = JSON.parse(value);
  return Array.isArray(parsed) ? parsed : [parsed];
}
test('two followed events create independent SCORE instances and repeated sync retains their IDs', async () => {
  const h = harness(); seedTwoEvents(h);
  await h.live.synchronize({}, h.events);
  const ids = [...h.active.keys()];
  assert.equal(ids.length, 2);
  assert.equal(new Set(savedLiveRecords(h).map(r => r.eventId)).size, 2);
  assert.equal(h.app.get('liveViewActiveCount'), 2);
  await h.live.synchronize({}, h.events);
  assert.deepEqual([...h.active.keys()], ids);
  assert.equal(h.calls.filter(c => c === 'start').length, 2);
  assert.equal(h.calls.includes('stop'), false);
});
test('unfollowing one event stops only its instance and retains the other persistent follow', async () => {
  const h = harness(); seedTwoEvents(h);
  assert.equal((await h.followed.setFollowing({}, 1, true)).success, true);
  assert.equal((await h.followed.setFollowing({}, 8, true)).success, true);
  const retainedId = savedLiveRecords(h).find(r => r.eventId === 8).id;
  assert.equal((await h.followed.setFollowing({}, 1, false)).success, true);
  assert.deepEqual([...h.active.keys()], [retainedId]);
  assert.equal(await h.followed.isFollowing({}, 1), false);
  assert.equal(await h.followed.isFollowing({}, 8), true);
});
test('legacy single-record migration adopts the existing system ID without a duplicate start', async () => {
  const h = harness(); h.seed();
  await h.live.synchronize({}, [{ id: 1, name: '校园杯', status: 'ongoing' }]);
  assert.deepEqual([...h.active.keys()], [99]);
  assert.equal(savedLiveRecords(h)[0].automatic, true);
  assert.equal(savedLiveRecords(h)[0].ownerAccount, 'admin');
  assert.equal(h.calls.includes('start'), false);
  await h.live.synchronize({}, []);
  assert.equal(h.active.size, 0);
});
test('system dismissal persists across restart until unfollow and follow again', async () => {
  const h = harness(); seedTwoEvents(h);
  await h.followed.setFollowing({}, 1, true); await h.followed.setFollowing({}, 8, true);
  const removedId = savedLiveRecords(h).find(r => r.eventId === 1).id;
  h.active.delete(removedId);
  h.live.setFollowedEventsProvider(ctx => h.followed.getFollowedEvents(ctx));
  await h.live.refresh({}); await h.live.refresh({});
  assert.equal(h.active.size, 1);
  assert.equal(savedLiveRecords(h).find(r => r.eventId === 1).dismissed, true);
  const restarted = harness(h.stores); seedTwoEvents(restarted); restarted.active = h.active;
  restarted.live.setFollowedEventsProvider(ctx => restarted.followed.getFollowedEvents(ctx));
  await restarted.live.refresh({});
  assert.equal(restarted.active.size, 1);
  assert.equal(restarted.calls.includes('start'), false);
  await restarted.followed.setFollowing({}, 1, false);
  await restarted.followed.setFollowing({}, 1, true);
  assert.equal(restarted.active.size, 2);
  assert.notEqual(savedLiveRecords(restarted).find(r => r.eventId === 1).id, removedId);
});
test('stop all isolates platform failure and retries the remaining instance after restart', async () => {
  const h = harness(); seedTwoEvents(h); await h.live.synchronize({}, h.events);
  const firstId = [...h.active.keys()][0]; h.stopErrorIds = new Set([firstId]);
  await h.live.stop({});
  assert.deepEqual([...h.active.keys()], [firstId]);
  assert.equal(savedLiveRecords(h)[0].stopRequested, true);
  assert.equal(h.app.get('liveViewActiveCount'), 0);
  const restarted = harness(h.stores); seedTwoEvents(restarted); restarted.active = h.active;
  await restarted.live.refresh({});
  assert.deepEqual(restarted.calls, ['stop']);
  assert.equal(restarted.active.size, 0);
});
test('one rate-limited SCORE start does not prevent another followed event from starting', async () => {
  const h = harness(); seedTwoEvents(h);
  h.onStart = async view => {
    if (view.liveViewData.primary.title.includes('校园杯')) throw { code: 1003500008, message: 'rate limited' };
  };
  await h.live.synchronize({}, h.events);
  assert.equal(h.active.size, 1);
  assert.equal(savedLiveRecords(h)[0].eventId, 8);
  assert.equal(h.app.get('liveViewActiveCount'), 1);
});
test('authorization failure keeps the persistent follow and never reports an active live view', async () => {
  const h = harness(); h.liveEnabled = false;
  const result = await h.followed.setFollowing({}, 1, true);
  assert.equal(result.success, true);
  assert.equal(await h.followed.isFollowing({}, 1), true);
  assert.equal(h.active.size, 0);
  assert.match(result.message, /实况窗未开启/);
  assert.equal(h.app.get('liveViewActiveCount'), 0);
});
test('interrupted unconfirmed creation is not mislabeled as user dismissal or duplicated immediately', async () => {
  const h = harness(); h.flushFailures = 1;
  const events = [{ id: 1, name: '校园杯', status: 'ongoing' }];
  await h.live.synchronize({}, events);
  assert.equal(h.active.size, 0);
  assert.equal(savedLiveRecords(h)[0].started, false);
  await h.live.synchronize({}, events);
  assert.equal(savedLiveRecords(h).length, 0);
  assert.equal(h.calls.includes('start'), false);
});
test('logout fences queued automatic synchronization and active count stays zero', async () => {
  const h = harness(); seedTwoEvents(h); const entered = deferred(); const release = deferred();
  h.onWant = async () => { h.onWant = null; entered.resolve(); await release.promise; };
  const syncing = h.live.synchronize({}, h.events); await entered.promise;
  const stopping = h.live.stop({}); h.user = null;
  const queued = h.live.synchronize({}, h.events); release.resolve();
  await Promise.all([syncing, stopping, queued]);
  assert.equal(h.calls.includes('start'), false);
  assert.equal(h.app.get('liveViewActiveCount'), 0);
});
test('new login reactivates automatic synchronization after logout cleanup', async () => {
  const h = harness(); seedTwoEvents(h); await h.live.synchronize({}, h.events);
  const oldUser = h.user; const stopping = h.live.stop({}); h.user = null; await stopping;
  h.user = oldUser; h.live.activateSession(h.user.id);
  await h.live.synchronize({}, h.events);
  assert.equal(h.active.size, 2);
});
test('future matches, undetermined opponents and unarranged events stay followed without SCORE creation', async () => {
  for (const kind of ['future', 'undetermined', 'registering', 'not_started']) {
    const h = harness();
    if (kind === 'future') h.schedule.matchTime = '2099-10-10 10:00';
    if (kind === 'undetermined') h.schedule.teamBId = null;
    if (kind === 'registering' || kind === 'not_started') h.events = [{ id: 1, name: '校园杯', status: kind }];
    const result = await h.followed.setFollowing({}, 1, true);
    assert.equal(result.success, true);
    assert.equal(h.active.size, 0);
    assert.equal(await h.followed.isFollowing({}, 1), true);
  }
});
test('scheduled closed events can remind near kickoff and old uncompleted matches remain eligible', async () => {
  for (const status of ['closed', 'ongoing']) {
    const h = harness();
    h.events = [{ id: 1, name: '校园杯', status }];
    h.schedule.matchTime = minuteText();
    h.now += 12 * 60 * 60 * 1000;
    await h.live.synchronize({}, h.events);
    assert.equal(h.active.size, 1);
    const view = Array.from(h.active.values())[0];
    assert.equal(view.liveViewData.primary.aliveTime, 28800);
    assert.equal(view.liveViewData.primary.layoutData.competitionDesc, '第1轮');
    assert.equal(view.liveViewData.primary.title, '校园杯');
    assert.equal(view.liveViewData.primary.content[0].text, '待更新 · 第1轮');
    assert.doesNotMatch(view.liveViewData.primary.content[0].text, /正在比赛|比赛进行中/);
    assert.equal(view.liveViewData.capsule.title, '等待比分');
    assert.equal(view.liveViewData.capsule.content, '第1轮');
    assert.equal(view.liveViewData.capsule.isContentDisplayed, true);
    assert.doesNotMatch(view.liveViewData.primary.content[0].text, /0:0|—:—/);
    const id = view.id;
    h.now += 5 * 60 * 60 * 1000;
    await h.live.synchronize({}, h.events);
    assert.equal(h.active.has(id), true);
    assert.equal(h.calls.filter(call => call === 'start').length, 1);
  }
});
test('the native countdown starts at the thirty-minute boundary then changes to real scores and round', async () => {
  const h = harness();
  h.events = [{ id: 1, name: '校园杯', status: 'closed' }];
  h.schedule.matchTime = '2026-09-23 18:00';
  const start = new Date('2026-09-23T18:00:00').getTime();
  h.now = start - 30 * 60 * 1000 - 1;
  await h.live.synchronize({}, h.events);
  assert.equal(h.active.size, 0);
  h.now++;
  await h.live.synchronize({}, h.events);
  const id = Array.from(h.active.keys())[0];
  let view = h.active.get(id);
  assert.equal(view.liveViewData.capsule.type, 2);
  assert.equal(view.liveViewData.capsule.time, 30 * 60 * 1000);
  assert.equal(view.liveViewData.capsule.isCountdown, true);
  assert.equal(view.liveViewData.capsule.isPaused, false);
  assert.equal(view.timer.time, 30 * 60 * 1000);
  assert.equal(view.timer.capsuleCountdownPreset.presetTitle, '赛程时间已到');
  assert.equal(view.liveViewData.primary.layoutData.competitionTime, '${placeholder.timer}');
  assert.equal(view.liveViewData.primary.layoutData.competitionDesc, '第1轮');
  assert.equal(view.liveViewData.primary.title, '校园杯');
  assert.equal(view.liveViewData.primary.content[0].text, '${placeholder.timer} · 开赛倒计时');
  assert.doesNotMatch(view.liveViewData.primary.content[0].text, /待开赛/,
    'static text must remain accurate when the system countdown reaches zero in the background');
  assert.equal(view.liveViewData.primary.layoutData.hostScore, '—');

  h.now = start - 10 * 60 * 1000;
  await h.live.synchronize({}, h.events);
  assert.equal(h.active.get(id).timer.time, 10 * 60 * 1000, 'updates must not restart the thirty-minute timer');
  h.now = start;
  h.result = { scoreA: 21, scoreB: 19 };
  await h.live.synchronize({}, h.events);
  view = h.active.get(id);
  assert.equal(view.liveViewData.capsule.type, 1);
  assert.equal(view.liveViewData.capsule.title, '21:19');
  assert.equal(view.liveViewData.capsule.content, '第1轮');
  assert.equal(view.liveViewData.primary.layoutData.hostScore, '21');
  assert.equal(view.liveViewData.primary.layoutData.guestScore, '19');
  assert.equal(view.liveViewData.primary.layoutData.competitionTime, '18:00');
  assert.equal(view.liveViewData.primary.layoutData.competitionDesc, '第1轮');
  assert.equal(view.liveViewData.primary.content[0].text, '21:19 · 第1轮');
  assert.equal(view.timer.isPaused, true);
  assert.equal(view.timer.time, 0);
  assert.equal(h.calls.filter(call => call === 'start').length, 1, 'kickoff must update the same system instance');
  h.schedule.status = 'finished';
  await h.live.synchronize({}, h.events);
  assert.equal(h.lastStoppedView.liveViewData.primary.content[0].text, '已完赛 · 21:19');
  assert.equal(h.lastStoppedView.liveViewData.primary.layoutData.competitionDesc, '第1轮');
  assert.equal(h.lastStoppedView.liveViewData.primary.layoutData.competitionTime, '18:00');
});
test('lock-screen summaries distinguish unrecorded results from a real zero-zero score', async () => {
  const h = harness();
  h.events = [{ id: 1, name: '校园杯', status: 'ongoing' }];
  h.schedule.round = 12;
  h.result = { scoreA: 21, scoreB: null };
  await h.live.synchronize({}, h.events);
  const id = Array.from(h.active.keys())[0];
  assert.equal(h.active.get(id).liveViewData.primary.content[0].text, '待更新 · 第12轮');
  assert.equal(h.active.get(id).liveViewData.capsule.title, '等待比分');
  h.result = { scoreA: 0, scoreB: 0 };
  await h.live.synchronize({}, h.events);
  assert.equal(h.active.get(id).liveViewData.primary.content[0].text, '0:0 · 第12轮');
  assert.equal(h.active.get(id).liveViewData.capsule.title, '0:0');
  h.result = null;
  h.schedule.status = 'finished';
  await h.live.synchronize({}, h.events);
  assert.equal(h.lastStoppedView.liveViewData.primary.content[0].text, '已完赛 · 第12轮');
  assert.equal(h.lastStoppedView.liveViewData.capsule.title, '已完赛');
});
test('an instance still present at its fixed platform deadline is stopped before replacement', async () => {
  const h = harness();
  h.events = [{ id: 1, name: '校园杯', status: 'ongoing' }];
  await h.live.synchronize({}, h.events);
  const original = savedLiveRecords(h)[0];
  h.now += 3 * 60 * 60 * 1000;
  await h.live.synchronize({}, h.events);
  assert.equal(savedLiveRecords(h)[0].expiresAt, original.expiresAt, 'updates cannot claim to extend the fixed lifetime');
  assert.equal(h.active.get(original.id).liveViewData.primary.aliveTime, 5 * 60 * 60);
  h.now = original.expiresAt;
  await h.live.synchronize({}, h.events);
  assert.equal(h.active.size, 1);
  assert.equal(h.active.has(original.id), false);
  assert.notEqual(savedLiveRecords(h)[0].id, original.id);
  assert.deepEqual(h.calls.slice(-2), ['stop', 'start']);
});
test('closing one round suppresses that schedule across restart while another round can display', async () => {
  const h = harness();
  h.events = [{ id: 1, name: '校园杯', status: 'ongoing' }];
  await h.live.synchronize({}, h.events);
  const oldId = savedLiveRecords(h)[0].id;
  h.active.delete(oldId);
  await h.live.synchronize({}, h.events);
  assert.equal(savedLiveRecords(h)[0].dismissed, true);
  assert.equal(h.active.size, 0);
  h.schedules = [h.schedule, { ...h.schedule, id: 6, round: 2 }];
  await h.live.synchronize({}, h.events);
  assert.equal(h.active.size, 1);
  assert.equal(savedLiveRecords(h).find(record => !record.dismissed).scheduleId, 6);
  assert.equal(savedLiveRecords(h).find(record => record.scheduleId === 5).dismissed, true);

  const restarted = harness(h.stores);
  restarted.events = h.events; restarted.schedules = h.schedules; restarted.active = h.active;
  await restarted.live.synchronize({}, restarted.events);
  assert.equal(restarted.active.size, 1);
  assert.equal(restarted.calls.includes('start'), false);
  restarted.schedules[0].status = 'finished';
  await restarted.live.synchronize({}, restarted.events);
  assert.equal(savedLiveRecords(restarted).some(record => record.scheduleId === 5), false);
});
test('event completion clears active views and old closed-schedule records together', async () => {
  const h = harness();
  h.events = [{ id: 1, name: '校园杯', status: 'ongoing' }];
  await h.live.synchronize({}, h.events);
  h.active.clear();
  await h.live.synchronize({}, h.events);
  h.schedules = [h.schedule, { ...h.schedule, id: 6, round: 2 }];
  await h.live.synchronize({}, h.events);
  assert.equal(savedLiveRecords(h).length, 2);
  h.events[0].status = 'finished';
  await h.live.synchronize({}, h.events);
  assert.equal(savedLiveRecords(h).length, 0);
  assert.equal(h.active.size, 0);
  assert.equal(h.app.get('liveViewActiveCount'), 0);
});
test('an already absent finished round clears immediately and does not delay its next round', async () => {
  const h = harness();
  h.events = [{ id: 1, name: '校园杯', status: 'ongoing' }];
  await h.live.synchronize({}, h.events);
  h.active.clear();
  h.schedule.status = 'finished';
  h.schedules = [h.schedule, { ...h.schedule, id: 6, round: 2, status: 'scheduled' }];
  await h.live.synchronize({}, h.events);
  assert.equal(h.active.size, 1);
  assert.equal(savedLiveRecords(h).length, 1);
  assert.equal(savedLiveRecords(h)[0].scheduleId, 6);
  assert.equal(savedLiveRecords(h)[0].dismissed, false);
});
test('an absent expired instance is not mistaken for permission to resurrect the same match', async () => {
  const h = harness();
  h.events = [{ id: 1, name: '校园杯', status: 'ongoing' }];
  await h.live.synchronize({}, h.events);
  const record = savedLiveRecords(h)[0];
  h.active.clear();
  h.now = record.expiresAt + 1000;
  await h.live.synchronize({}, h.events);
  const message = await h.live.synchronize({}, h.events, 1);
  assert.equal(h.active.size, 0);
  assert.equal(h.calls.filter(call => call === 'start').length, 1);
  assert.equal(savedLiveRecords(h)[0].dismissed, true);
  assert.doesNotMatch(message, /你已|用户关闭/);
  assert.match(message, /重新关注可恢复/);
});
test('same event selects one eligible complete opponent pair, preferring already-started schedules', async () => {
  const h = harness();
  const now = Date.now();
  const text = time => {
    const d = new Date(time), pad = n => String(n).padStart(2, '0');
    return `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())} ${pad(d.getHours())}:${pad(d.getMinutes())}`;
  };
  const future = { ...h.schedule, id: 10, matchTime: text(now + 600000) };
  const started = { ...h.schedule, id: 11, matchTime: text(now - 600000) };
  const unfinished = { ...h.schedule, id: 12, teamBId: null };
  const finished = { ...h.schedule, id: 13, status: 'finished' };
  h.schedules = [future, unfinished, finished, started];
  assert.equal(h.followPolicy.eligible(h.schedules, now)[0].id, 11);
  await h.live.synchronize({}, [{ id: 1, name: '校园杯', status: 'ongoing' }]);
  assert.equal(h.active.size, 1);
  assert.equal(savedLiveRecords(h)[0].scheduleId, 11);
});
test('follower counts ignore duplicate IDs, disabled/deleted users and malformed records', async () => {
  const h = harness();
  h.users = [h.user, { id: 8, account: 'student', enabled: true }, { id: 9, account: 'disabled', enabled: false },
    { id: 10, account: 'broken', enabled: true }, { id: 11, account: 'student', enabled: true }];
  const store = h.store('campus_sports_followed_events');
  store.set('followed_events_7_admin', '[1,1,8]');
  store.set('followed_events_8_student', '[1,1]');
  store.set('followed_events_9_disabled', '[1,8]');
  store.set('followed_events_10_broken', '{broken');
  store.set('followed_events_11_student', '[1,8]');
  store.set('followed_events_12_deleted', '[1,8]');
  const counts = await h.followed.getFollowerCounts({}, [1, 8, -1]);
  assert.equal(counts.get(1), 2); assert.equal(counts.get(8), 1); assert.equal(counts.has(-1), false);
});
test('notification settings distinguish off, blocked, ready, unsupported and query failure', async () => {
  const h = harness();
  assert.equal((await h.notify.getSettings({})).status, 'ready');
  h.enabled = false; assert.equal((await h.notify.getSettings({})).status, 'blocked');
  h.store(NOTIFY).set('enabled', false); assert.equal((await h.notify.getSettings({})).status, 'off');
  h.supported = false; assert.equal((await h.notify.getSettings({})).status, 'unsupported');
  h.supported = true; h.permissionError = true;
  assert.equal((await h.notify.getSettings({})).status, 'unavailable');
});
test('logout while creating a notification Want prevents old-account publishing', async () => {
  const h = harness(); h.notify.activateSession(7); const entered = deferred(); const release = deferred();
  h.onWant = async () => { entered.resolve(); await release.promise; };
  const publishing = h.notify.publishScoreRecorded({}, 1, 5, '校园杯', 1, 0);
  await entered.promise; h.notify.invalidateSession(); h.user = null; release.resolve();
  await publishing; assert.equal(h.calls.includes('notify'), false);
});
test('announcement edits replace content and deleting an older pinned item retains the newest notice', async () => {
  const h = harness(); h.notify.activateSession(7);
  h.announcements = [{ id: 1, createTime: '2026-09-20 10:00', title: 'A' }];
  await h.notify.syncAnnouncement({}, 1);
  assert.equal(h.lastNotification.content.normal.text, 'A');
  h.announcements[0].title = 'A edited'; await h.notify.syncAnnouncement({}, 1);
  assert.equal(h.lastNotification.content.normal.text, 'A edited');
  h.announcements.push({ id: 2, createTime: '2026-09-20 10:00', title: 'B newer' });
  await h.notify.syncAnnouncement({}, 1);
  assert.equal(h.lastNotification.content.normal.text, 'B newer');
  h.announcements.shift(); await h.notify.syncAnnouncement({}, 1);
  assert.equal(h.lastNotification.content.normal.text, 'B newer');
  assert.equal(h.calls.some(c => c.startsWith('cancel:')), false);
  h.announcements = []; await h.notify.syncAnnouncement({}, 1);
  assert.equal(h.calls.at(-1), 'cancel:announcement:1');
});
test('logout during announcement loading cannot cancel a new session notice', async () => {
  const h = harness(); h.notify.activateSession(7); const entered = deferred(); const release = deferred();
  h.onAnnouncements = async () => { entered.resolve(); await release.promise; };
  const syncing = h.notify.syncAnnouncement({}, 1); await entered.promise;
  h.notify.invalidateSession(); h.notify.activateSession(8); release.resolve(); await syncing;
  assert.equal(h.calls.length, 0);
});
test('API 24 title and sheet fallbacks never invoke any API 26 material function', async () => {
  const h = harness(); const options = h.material.passwordSheetOptions();
  const title = h.material.settingsTitleOptions();
  assert.equal(h.material.settingsControlMaterial(), undefined);
  assert.equal(h.materialCalls, 0);
  assert.equal(Object.hasOwn(options, 'systemMaterial'), false);
  assert.equal(Object.hasOwn(title, 'systemMaterial'), false);
  assert.equal(options.backgroundColor, h.colors.BG_CARD);
  assert.equal(title.backgroundColor, h.colors.BG_PAGE);
});
test('backup restore aborts before database replacement if notification cleanup fails', async () => {
  const h = harness(); h.notify.activateSession(7); h.cancelError = true;
  const result = await h.backup.restore({ filesDir: 'fake' }, 'backup.db');
  assert.equal(result.success, false);
  assert.equal(h.calls.includes('closeDB'), false);
  assert.equal(h.calls.includes('unlink'), false);
  assert.equal(h.calls.includes('copyFile'), false);
  h.cancelError = false;
  await h.notify.publishScoreRecorded({}, 1, 5, '校园杯', 1, 0);
  assert.equal(h.calls.includes('notify'), true);
});
test('backup restore fences old messages and clears native routes before reusing database IDs', async () => {
  const h = harness(); h.notify.activateSession(7); const oldEpoch = h.notify.getSessionEpoch();
  const result = await h.backup.restore({ filesDir: 'fake' }, 'backup.db');
  assert.equal(result.success, true);
  assert.ok(h.calls.indexOf('cancelAll') < h.calls.indexOf('closeDB'));
  assert.ok(h.calls.indexOf('closeDB') < h.calls.indexOf('copyFile'));
  assert.equal(h.app.get('entryRouteRequest').targetPage, '');
  await h.notify.publishScoreRecorded({}, 1, 5, '旧赛事', 1, 0, oldEpoch);
  assert.equal(h.calls.includes('notify'), false);
  await h.notify.publishScoreRecorded({}, 1, 5, '新赛事', 1, 0);
  assert.equal(h.lastNotification.content.normal.text.includes('新赛事'), true);
});
test('API 26 unsupported devices preserve semantic backgrounds; enabled supported devices receive material', async () => {
  const h = harness(); h.api = 26; h.immersiveSupported = false;
  const unsupportedSheet = h.material.passwordSheetOptions();
  const unsupportedTitle = h.material.settingsTitleOptions();
  assert.equal(Object.hasOwn(unsupportedSheet, 'systemMaterial'), false);
  assert.equal(Object.hasOwn(unsupportedTitle, 'systemMaterial'), false);
  assert.equal(unsupportedSheet.backgroundColor, h.colors.BG_CARD);
  assert.equal(unsupportedTitle.backgroundColor, h.colors.BG_PAGE);
  assert.equal(h.material.settingsControlMaterial(), undefined);
  h.immersiveSupported = true;
  const options = h.material.passwordSheetOptions();
  const title = h.material.settingsTitleOptions();
  assert.ok(options.systemMaterial); assert.ok(title.systemMaterial);
  assert.ok(h.material.settingsControlMaterial());
  // Native materials own their background/blur; do not combine competing effects.
  assert.equal(Object.hasOwn(options, 'backgroundColor'), false);
  assert.equal(Object.hasOwn(options, 'blurStyle'), false);
  assert.equal(Object.hasOwn(title, 'backgroundColor'), false);
  assert.equal(Object.hasOwn(title, 'backgroundBlurStyle'), false);
});
test('API 26 application-level DISABLE restores semantic backgrounds and omits native controls', async () => {
  const h = harness(); h.api = 26; h.materialState = 'disable';
  assert.equal(h.floatingTabs.options(), undefined);
  const sheet = h.material.passwordSheetOptions();
  const title = h.material.settingsTitleOptions();
  assert.equal(Object.hasOwn(sheet, 'systemMaterial'), false);
  assert.equal(Object.hasOwn(title, 'systemMaterial'), false);
  assert.equal(sheet.backgroundColor, h.colors.BG_CARD);
  assert.equal(title.backgroundColor, h.colors.BG_PAGE);
  assert.equal(h.material.settingsControlMaterial(), undefined);
});
test('device capability and application material state errors preserve compatible surfaces', async () => {
  for (const error of ['materialError', 'materialInfoError']) {
    const h = harness(); h.api = 26; h[error] = true;
    assert.equal(h.material.passwordSheetOptions().backgroundColor, h.colors.BG_CARD);
    assert.equal(h.material.settingsTitleOptions().backgroundColor, h.colors.BG_PAGE);
    assert.equal(h.material.settingsControlMaterial(), undefined);
  }
});

test('floating tab bar uses the legacy branch on API 24, unsupported devices and capability errors', async () => {
  const h = harness();
  assert.equal(h.floatingTabs.options(), undefined);
  assert.equal(h.materialCalls, 0);
  h.api = 26; h.immersiveSupported = false;
  assert.equal(h.floatingTabs.options(), undefined);
  h.immersiveSupported = true; h.materialError = true;
  assert.equal(h.floatingTabs.options(), undefined);
  h.materialError = false;
  assert.ok(h.floatingTabs.options().systemMaterial);
});

(async () => {
  let failed = 0;
  for (const entry of cases) {
    try { await entry.run(); console.log(`PASS ${entry.name}`); }
    catch (error) { failed++; console.error(`FAIL ${entry.name}\n${error.stack}`); }
  }
  console.log(`${cases.length - failed}/${cases.length} host service checks passed; platform doubles, not device evidence.`);
  process.exitCode = failed ? 1 : 0;
})();
