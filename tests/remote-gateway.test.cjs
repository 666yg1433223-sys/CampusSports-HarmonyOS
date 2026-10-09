// Executes real gateway/auth sources with platform doubles; no device/network claim.
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const assert = require('node:assert/strict');
const ts = require('./load-typescript.cjs')();
const root = path.resolve(__dirname, '../entry/src/main/ets');
const cases = [];
const test = (name, run) => cases.push({ name, run });
const deferred = () => { let resolve; const promise = new Promise(done => { resolve = done; }); return { promise, resolve }; };
const ok = data => ({ responseCode: 200, result: JSON.stringify({ data }) });
const user = id => ({ id, account: `student-${id}`, password: 'must-be-redacted', enabled: true, role: 'student' });

function harness() {
  const h = { stores: new Map(), requests: [], logs: [], now: 10000, lookups: 0, destroyed: 0 };
  h.store = name => { if (!h.stores.has(name)) h.stores.set(name, new Map()); return h.stores.get(name); };
  h.handler = async url => {
    if (url.endsWith('/api/health')) return ok({ status: 'ok', database: 'mysql' });
    if (url.endsWith('/api/login')) return ok({ token: 'session-test-token', user: user(1) });
    if (url.endsWith('/api/me')) return ok(user(1));
    return ok(true);
  };
  const preferences = { getPreferences: async (_ctx, name) => ({
    get: async (key, fallback) => h.store(name).has(key) ? h.store(name).get(key) : fallback,
    put: async (key, value) => { h.store(name).set(key, value); },
    delete: async key => { h.store(name).delete(key); },
    flush: async () => {}
  }) };
  const http = { RequestMethod: { GET: 'GET', POST: 'POST' }, HttpDataType: { STRING: 0 }, createHttp: () => ({
    request: async (url, options) => { h.requests.push({ url, options }); return h.handler(url, options); },
    destroy: () => { h.destroyed++; }
  }) };
  const mocks = {
    '@kit.AbilityKit': {}, '@kit.ArkData': { preferences }, '@kit.NetworkKit': { http },
    Logger: { Logger: { info: (...args) => h.logs.push(args), warn: (...args) => h.logs.push(args), error: (...args) => h.logs.push(args) } },
    DBHelper: { DBHelper: { getInstance: () => ({ init: async () => {} }) } },
    SeedData: { SeedData: { ensureSeedData: async () => {} } },
    PasswordUtil: { PasswordUtil: { hashPassword: async password => password } },
    UserDao: { UserDao: class { async findByAccount() { h.lookups++; return user(99); } async findById() { h.lookups++; return user(99); } } }
  };
  const cache = new Map();
  function load(relative) {
    const file = path.resolve(root, relative + '.ets');
    if (cache.has(file)) return cache.get(file).exports;
    const mod = { exports: {} }; cache.set(file, mod);
    const source = ts.transpileModule(fs.readFileSync(file, 'utf8'), { compilerOptions: { target: ts.ScriptTarget.ES2022, module: ts.ModuleKind.CommonJS } }).outputText;
    const req = id => mocks[id] || mocks[path.basename(id)] || load(path.relative(root, path.resolve(path.dirname(file), id)));
    const FakeDate = class extends Date { static now() { return h.now; } };
    new vm.Script(`(function(require,module,exports){${source}\n})`).runInNewContext({ Date: FakeDate })(req, mod, mod.exports);
    return mod.exports;
  }
  h.gateway = load('data/RemoteGateway').RemoteGateway;
  h.auth = load('service/AuthService').AuthService;
  h.enable = () => h.gateway.configure({}, 'http://127.0.0.1:8787', true);
  return h;
}

test('defaults offline and changing modes clears local identity', async () => {
  const h = harness(); await h.gateway.initialize({});
  assert.equal(h.gateway.isEnabled(), false);
  h.store('campus_sports_preferences').set('current_user_id', 99);
  await h.enable();
  assert.equal(h.gateway.isEnabled(), true);
  assert.equal(h.store('campus_sports_preferences').has('current_user_id'), false);
});

test('login stores only token and redacts password; cached me avoids a request storm', async () => {
  const h = harness(); await h.enable();
  const result = await h.auth.login({}, 'student', 'secret');
  assert.equal(result.success, true); assert.equal(result.user.password, '');
  const users = await Promise.all([h.auth.getCurrentUser({}), h.auth.getCurrentUser({})]);
  assert.equal(users[0].id, 1); assert.equal(users[1].password, '');
  assert.equal(h.requests.length, 1); assert.equal(h.lookups, 0);
  assert.equal(h.store('campus_sports_remote').get('token'), 'session-test-token');
  assert.equal(JSON.stringify(h.logs).includes('secret'), false);
});

test('online rejected login never falls back to local account', async () => {
  const h = harness(); await h.enable();
  h.handler = async () => ({ responseCode: 401, result: JSON.stringify({ error: '账号或密码错误' }) });
  const result = await h.auth.login({}, 'student', 'secret');
  assert.equal(result.success, false); assert.match(result.message, /账号或密码错误/); assert.equal(h.lookups, 0);
});

test('network failure is explicit and never queries the local account', async () => {
  const h = harness(); await h.enable(); h.handler = async () => { throw new Error('socket closed'); };
  const result = await h.auth.login({}, 'student', 'secret');
  assert.equal(result.success, false); assert.match(result.message, /无法连接服务器/); assert.equal(h.lookups, 0);
});

test('concurrent expired me refreshes are deduplicated', async () => {
  const h = harness(); await h.enable(); await h.gateway.login({}, 'student', 'secret'); h.now += 4000;
  const gate = deferred(); h.handler = async () => { await gate.promise; return ok(user(1)); };
  const first = h.gateway.getCurrentUser({}); const second = h.gateway.getCurrentUser({});
  await new Promise(resolve => setImmediate(resolve));
  assert.equal(h.requests.filter(r => r.url.endsWith('/api/me')).length, 1);
  gate.resolve(); await Promise.all([first, second]);
});

test('disabled account invalidates persisted token when me refreshes', async () => {
  const h = harness(); await h.enable(); await h.gateway.login({}, 'student', 'secret'); h.now += 4000;
  h.handler = async () => ok({ ...user(1), enabled: false });
  assert.equal(await h.gateway.getCurrentUser({}), null);
  assert.equal(h.store('campus_sports_remote').has('token'), false);
});

test('401 clears credentials while authorization-only 403 preserves them', async () => {
  const h = harness(); await h.enable(); await h.gateway.login({}, 'student', 'secret');
  h.handler = async () => ({ responseCode: 403, result: JSON.stringify({ error: '无此权限' }) });
  await assert.rejects(h.gateway.call('EventService', 'deleteEvent', [1]), /无此权限/);
  assert.equal(h.store('campus_sports_remote').has('token'), true);
  h.handler = async () => ({ responseCode: 401, result: JSON.stringify({ error: '登录失效' }) });
  await assert.rejects(h.gateway.call('EventService', 'getEventList', []), /登录失效/);
  assert.equal(h.store('campus_sports_remote').has('token'), false);
  assert.equal(await h.gateway.getCurrentUser({}), null);
});

test('logout succeeds locally even while the backend is offline', async () => {
  const h = harness(); await h.enable(); await h.gateway.login({}, 'student', 'secret');
  h.handler = async () => { throw new Error('offline'); };
  await h.auth.logout({});
  assert.equal(h.store('campus_sports_remote').has('token'), false);
  assert.equal(await h.gateway.getCurrentUser({}), null);
});

test('late login response cannot authenticate after a server or mode switch', async () => {
  const h = harness(); await h.enable();
  const gate = deferred(); h.handler = async () => { await gate.promise; return ok({ token: 'stale', user: user(1) }); };
  const pending = h.gateway.login({}, 'student', 'secret');
  await new Promise(resolve => setImmediate(resolve));
  await h.gateway.configure({}, 'http://127.0.0.1:8788', false);
  gate.resolve(); await assert.rejects(pending, /已切换/);
  assert.equal(h.store('campus_sports_remote').has('token'), false);
});

test('late me response cannot replace the next logged in account', async () => {
  const h = harness(); await h.enable(); await h.gateway.login({}, 'student', 'secret'); h.now += 4000;
  const gate = deferred();
  h.handler = async url => { if (url.endsWith('/api/me')) { await gate.promise; return ok(user(1)); } return ok({ token: 'new-session', user: user(2) }); };
  const pending = h.gateway.getCurrentUser({});
  await new Promise(resolve => setImmediate(resolve));
  await h.gateway.login({}, 'student-2', 'secret');
  gate.resolve(); await assert.rejects(pending, /已切换/);
  assert.equal((await h.gateway.getCurrentUser({})).id, 2);
  assert.equal(h.store('campus_sports_remote').get('token'), 'new-session');
});

test('health probe works before login without changing mode or sending authorization', async () => {
  const h = harness();
  assert.match(await h.gateway.checkConnection('http://127.0.0.1:8787/'), /MySQL/);
  assert.equal(h.gateway.isEnabled(), false);
  assert.equal(h.requests[0].options.header, undefined);
  assert.equal(h.destroyed, 1);
});

test('simultaneous account logins allow only the newest session to become current', async () => {
  const h = harness(); await h.enable();
  h.handler = async (_url, options) => {
    const id = JSON.parse(options.extraData).account === 'second' ? 2 : 1;
    return ok({ token: `session-${id}`, user: user(id) });
  };
  const results = await Promise.allSettled([
    h.gateway.login({}, 'first', 'secret'), h.gateway.login({}, 'second', 'secret')
  ]);
  assert.equal(results[0].status, 'rejected');
  assert.equal(results[1].status, 'fulfilled');
  assert.equal((await h.gateway.getCurrentUser({})).id, 2);
  assert.equal(h.store('campus_sports_remote').get('token'), 'session-2');
});

(async () => {
  for (const item of cases) { await item.run(); console.log(`PASS ${item.name}`); }
  console.log(`${cases.length}/${cases.length} remote gateway checks passed.`);
})().catch(error => { console.error(error); process.exitCode = 1; });
