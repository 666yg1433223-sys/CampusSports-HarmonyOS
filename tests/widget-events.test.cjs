// Exercise the real widget service with system APIs and storage replaced in memory.
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const assert = require('node:assert/strict');
const ts = require('./load-typescript.cjs')();
const root = path.resolve(__dirname, '../entry/src/main/ets');
const EVENT_FORM = 'campus_sports_event';
const OVERVIEW = 'campus_sports_overview';
const ID = 'ohos.extra.param.key.form_identity';
const NAME = 'ohos.extra.param.key.form_name';
const CUSTOM = 'ohos.extra.param.key.form_customize';
const PENDING = 'campus_sports_widget_pending';
function harness() {
  const h = { stores: new Map(), forms: [], updates: new Map(), opened: [], now: Date.now() };
  h.store = name => {
    if (!h.stores.has(name)) h.stores.set(name, new Map());
    return h.stores.get(name);
  };
  h.events = new Map([
    [1, { id: 1, name: '篮球校园赛', hostSchool: '甲学校', startTime: '2026-10-01 09:00', status: 'registering' }],
    [2, { id: 2, name: '羽毛球联赛', hostSchool: '乙学校', startTime: '2026-10-02 09:00', status: 'ongoing' }]
  ]);
  const mocks = {
    RemoteGateway: { RemoteGateway: { initialize: async () => {}, isEnabled: () => false } },
    '@kit.ArkData': { preferences: {
      removePreferencesFromCacheSync() {},
      getPreferencesSync(_ctx, { name }) {
        const store = h.store(name);
        return {
          getSync: (key, fallback) => store.has(key) ? store.get(key) : fallback,
          putSync: (key, value) => store.set(key, value), deleteSync: key => store.delete(key),
          clearSync: () => store.clear(), flushSync() {}
        };
      }
    } },
    '@kit.FormKit': {
      formBindingData: { createFormBindingData: data => data },
      formInfo: { FormDimension: { Dimension_2_2: 2 }, FormLocation: { FORM_MANAGER: 2, DESKTOP: 0 } },
      formProvider: {
        getPublishedRunningFormInfos: async () => h.forms,
        openFormManager: want => { if (h.openError) throw new Error('system unavailable'); h.opened.push(want); },
        updateForm: async (id, data) => h.updates.set(id, data)
      }
    },
    EventService: { EventService: {
      getEventDetail: async (_ctx, id) => h.events.get(id) || null,
      getEventList: async () => [...h.events.values()]
    } },
    ScheduleService: { ScheduleService: {
      getScheduleByEvent: async (_ctx, eventId) => Array.from({ length: 7 }, (_, index) => ({
        id: index + 1, eventId: index < 4 ? 1 : 2, status: 'scheduled'
      })).filter(schedule => schedule.eventId === eventId)
    } },
    EventDisplayUtil: { EventDisplayUtil: { getStatusLabel: status => ({ registering: '报名中', ongoing: '进行中' }[status] || status) } },
    DateTimeUtil: { DateTimeUtil: { currentMinuteText: () => '2026-09-22 20:00' } },
    Logger: { Logger: { info() {}, warn() {}, error() {} } }
  };
  const cache = new Map();
  function load(file) {
    const full = path.resolve(root, file.endsWith('.ets') ? file : file + '.ets');
    if (cache.has(full)) return cache.get(full);
    const mod = { exports: {} };
    const js = ts.transpileModule(fs.readFileSync(full, 'utf8'), {
      compilerOptions: { target: ts.ScriptTarget.ES2020, module: ts.ModuleKind.CommonJS },
      fileName: full.replace(/\.ets$/, '.ts')
    }).outputText;
    const requireMock = id => {
      const mock = mocks[id] || mocks[path.basename(id)];
      if (mock) return mock;
      if (id.startsWith('.')) return load(path.resolve(path.dirname(full), id));
      throw new Error(`Unexpected module ${id}`);
    };
    vm.runInNewContext('(function(require,module,exports){' + js + '\n})', {
      Date: class extends Date { static now() { return h.now; } }, console
    }, { filename: full })(requireMock, mod, mod.exports);
    cache.set(full, mod.exports);
    return mod.exports;
  }
  h.service = load('service/WidgetService').WidgetService;
  h.want = (id, eventId, name = EVENT_FORM) => {
    const want = { parameters: { [ID]: id, [NAME]: name } };
    if (eventId !== undefined) want.parameters[CUSTOM] = { eventId };
    return want;
  };
  h.publish = (id, name = EVENT_FORM) => h.forms.push({
    formId: id, formName: name, bundleName: 'com.campus.sports', moduleName: 'entry', abilityName: 'EntryFormAbility'
  });
  return h;
}
const cases = [];
const test = (name, run) => cases.push({ name, run });

test('two published cards keep separate event school, status, date and target', async () => {
  const h = harness();
  h.service.addForm({}, h.want('101', 1)); h.publish('101');
  h.service.addForm({}, h.want('102', 2)); h.publish('102');
  const result = await h.service.refreshAll({});
  assert.equal(result.refreshed, 2);
  assert.equal(h.updates.get('101').eventId, 1);
  assert.equal(h.updates.get('101').eventSchool, '甲学校');
  assert.equal(h.updates.get('101').eventStatus, '报名中');
  assert.equal(h.updates.get('102').eventId, 2);
  assert.equal(h.updates.get('102').eventDate, '2026-10-02 09:00');
  assert.equal(await h.service.getEventWidgetCount({}, 1), 1);
  assert.equal(await h.service.getEventWidgetCount({}, 2), 1);
});

test('opening or previewing a card never counts as published', async () => {
  const h = harness();
  await h.service.openEventManager({}, 1);
  assert.equal(h.opened[0].parameters[CUSTOM].eventId, 1);
  h.service.addForm({}, h.want('201', 1));
  assert.equal(await h.service.getEventWidgetCount({}, 1), 0);
  h.publish('201');
  assert.equal(await h.service.getEventWidgetCount({}, 1), 1);
});

test('cancel cleanup prevents later desktop add from inheriting an event', async () => {
  const h = harness();
  await h.service.openEventManager({}, 1);
  h.service.clearPendingEvent({}, 1);
  h.service.addForm({}, h.want('301'));
  h.publish('301');
  await h.service.refreshAll({});
  assert.equal(h.updates.get('301').isEventCard, true);
  assert.equal(h.updates.get('301').eventId, 0);
  assert.equal(await h.service.getEventWidgetCount({}, 1), 0);
});

test('compatibility request is consumed once and expires after two minutes', async () => {
  const h = harness();
  await h.service.openEventManager({}, 1);
  assert.equal(h.service.addForm({}, h.want('401')).eventId, 1);
  assert.equal(h.service.addForm({}, h.want('402')).eventId, 0);
  await h.service.openEventManager({}, 2);
  h.now += 120001;
  assert.equal(h.service.addForm({}, h.want('403')).eventId, 0);
});

test('repeat lifecycle callback retains its binding while another add is pending', async () => {
  const h = harness();
  h.service.addForm({}, h.want('501', 1));
  await h.service.openEventManager({}, 2);
  h.service.addForm({}, h.want('501'));
  h.publish('501');
  await h.service.refreshAll({});
  assert.equal(h.updates.get('501').eventId, 1);
  assert.equal(h.service.addForm({}, h.want('502')).eventId, 2);
});

test('manager preview leaves the request available for a different desktop form id', async () => {
  const h = harness();
  await h.service.openEventManager({}, 1);
  const preview = h.want('550');
  preview.parameters['ohos.extra.param.key.form_location'] = 2;
  assert.equal(h.service.addForm({}, preview).eventId, 1);
  assert.equal(await h.service.getEventWidgetCount({}, 1), 0);
  const desktop = h.want('551');
  desktop.parameters['ohos.extra.param.key.form_location'] = 0;
  assert.equal(h.service.addForm({}, desktop).eventId, 1);
  h.publish('551');
  assert.equal(await h.service.getEventWidgetCount({}, 1), 1);
  assert.equal(h.service.addForm({}, h.want('552')).eventId, 0);
});

test('cancelling after a manager preview does not bind a later desktop add', async () => {
  const h = harness();
  await h.service.openEventManager({}, 1);
  const preview = h.want('560');
  preview.parameters['ohos.extra.param.key.form_temporary'] = true;
  assert.equal(h.service.addForm({}, preview).eventId, 1);
  h.service.clearPendingEvent({}, 1);
  assert.equal(h.service.addForm({}, h.want('561')).eventId, 0);
});

test('empty system customize payload does not block the current event request', async () => {
  const h = harness();
  await h.service.openEventManager({}, 1);
  const preview = h.want('570');
  preview.parameters[CUSTOM] = {};
  preview.parameters['ohos.extra.param.key.form_location'] = 2;
  assert.equal(h.service.addForm({}, preview).eventId, 1);
});

test('a cached manager preview can switch events without changing published cards', async () => {
  const h = harness();
  const preview = h.want('580');
  preview.parameters['ohos.extra.param.key.form_location'] = 2;
  h.service.addForm({}, preview);
  await h.service.openEventManager({}, 1);
  assert.equal(h.service.addForm({}, preview).eventId, 1);
  h.service.addForm({}, h.want('581', 1)); h.publish('581');
  await h.service.openEventManager({}, 2);
  assert.equal(h.service.addForm({}, preview).eventId, 2);
  await h.service.refreshAll({});
  assert.equal(h.updates.get('581').eventId, 1);
});

test('deleted events fall back to discovery instead of an invalid detail target', async () => {
  const h = harness();
  h.service.addForm({}, h.want('601', 1)); h.publish('601');
  h.events.delete(1);
  await h.service.refreshAll({});
  assert.equal(h.updates.get('601').eventId, 0);
  assert.equal(h.updates.get('601').eventName, '赛事已下架');
});

test('existing overview remains an overview beside new event cards', async () => {
  const h = harness();
  await h.service.openEventManager({}, 1);
  h.service.addForm({}, h.want('701', undefined, OVERVIEW)); h.publish('701', OVERVIEW);
  await h.service.refreshAll({});
  assert.equal(h.updates.get('701').isEventCard, false);
  assert.equal(h.updates.get('701').scheduleCount, '7');
  assert.equal(h.service.addForm({}, h.want('702')).eventId, 1);
});

test('system launch failures clear pending requests and removed instances stop counting', async () => {
  const h = harness(); h.openError = true;
  await assert.rejects(h.service.openEventManager({}, 1));
  assert.equal(h.store(PENDING).has('event'), false);
  h.service.addForm({}, h.want('801', 1)); h.publish('801');
  h.service.removeForm({}, '801');
  assert.equal(await h.service.getEventWidgetCount({}, 1), 0);
});

(async () => {
  for (const item of cases) {
    await item.run();
    console.log('PASS ' + item.name);
  }
  console.log(`${cases.length} widget tests passed`);
})().catch(error => { console.error(error); process.exitCode = 1; });
