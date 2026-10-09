// Exercise the real pure routing policy, without platform or UI doubles.
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const test = require('node:test');
const assert = require('node:assert/strict');
const ts = require('./load-typescript.cjs')();
const root = path.resolve(__dirname, '../entry/src/main/ets');
const cache = new Map();
function load(relative) {
  const file = path.resolve(root, relative.endsWith('.ets') ? relative : relative + '.ets');
  if (cache.has(file)) return cache.get(file);
  const module = { exports: {} };
  cache.set(file, module.exports);
  const js = ts.transpileModule(fs.readFileSync(file, 'utf8'), {
    compilerOptions: { target: ts.ScriptTarget.ES2020, module: ts.ModuleKind.CommonJS }
  }).outputText;
  vm.runInNewContext('(function(require,module,exports){' + js + '\n})')(
    id => load(path.relative(root, path.resolve(path.dirname(file), id))), module, module.exports);
  return module.exports;
}
const { EntryRoutePolicy: policy, EntryRouteRequest } = load('common/utils/EntryRoutePolicy');
const { User } = load('model/User');

test('current and legacy personal tabs converge for cards, parameters and notification URIs', () => {
  for (const index of [0, 1, 2, 3]) {
    const expected = index === 3 ? 2 : index;
    const routes = [
      policy.parseFields('pages/Index', '', String(index), '7'),
      policy.parseParameters({ targetPage: 'pages/Index', tabIndex: index, ownerId: 7 }),
      policy.parseParameters({ params: JSON.stringify({ targetPage: 'pages/Index', tabIndex: index, ownerId: 7 }) }),
      policy.parseUri(`campus://notification?page=pages/Index&tabIndex=${index}&ownerId=7`)
    ];
    for (const route of routes) {
      assert.ok(route);
      assert.equal(route.tabIndex, expected);
      assert.equal(route.ownerId, 7);
      const resolved = policy.resolve(route, 7, User.ROLE_STUDENT);
      assert.equal(resolved.status, 'ready');
      assert.equal(resolved.route.tabIndex, expected);
      assert.equal(policy.resolve(resolved.route, 7, User.ROLE_STUDENT).route.tabIndex, expected);
    }
  }
});

test('already stored legacy tab requests are normalized without mutating the request', () => {
  const legacy = Object.assign(new EntryRouteRequest(), { targetPage: 'pages/Index', tabIndex: 3, ownerId: 7 });
  const resolved = policy.resolve(legacy, 7, User.ROLE_STUDENT);
  assert.equal(resolved.status, 'ready');
  assert.equal(resolved.route.tabIndex, 2);
  assert.equal(legacy.tabIndex, 3);
});

test('invalid tab indices still fail closed instead of being clamped to the personal tab', () => {
  for (const index of ['-1', '4', '999', '1.5', 'NaN', 'Infinity', '9007199254740992']) {
    assert.equal(policy.parseFields('pages/Index', '', index), null);
    assert.equal(policy.parseUri(`campus://notification?page=pages/Index&tabIndex=${index}`), null);
  }
  assert.equal(policy.parseParameters({ targetPage: 'pages/Index', tabIndex: true }), null);
  assert.equal(policy.parseFields('pages/EventDetailPage', '1', '3'), null);
  assert.equal(policy.parseUri('campus://notification?page=pages/Index&tabIndex=2&tabIndex=3'), null);
});

test('legacy personal entries retain login, account and role boundaries', () => {
  const route = policy.parseFields('pages/Index', '', '3', '7');
  assert.equal(policy.resolve(route, 0, '').status, 'defer');
  assert.equal(policy.resolve(route, 8, User.ROLE_STUDENT).status, 'reject');
  assert.equal(policy.resolve(route, 7, 'unknown').status, 'reject');
  assert.equal(policy.resolve(route, -1, User.ROLE_STUDENT).status, 'reject');
  for (const role of [User.ROLE_STUDENT, User.ROLE_TEACHER, User.ROLE_ADMIN]) {
    assert.equal(policy.resolve(route, 7, role).route.tabIndex, 2);
  }
});

test('event details, personal schedules and administrator route authorization remain intact', () => {
  assert.equal(policy.parseFields('pages/SettingsPage'), null);
  assert.equal(policy.parseFields('pages/EventDetailPage', '0'), null);
  const schedule = policy.parseFields('pages/MySchedulePage', '', '', '7');
  assert.equal(policy.resolve(schedule, 7, User.ROLE_STUDENT).status, 'ready');
  assert.equal(policy.resolve(schedule, 7, User.ROLE_ADMIN).status, 'reject');
  const admin = policy.parseFields('pages/AdminSchedulePage', '42', '', '7');
  assert.equal(policy.resolve(admin, 7, User.ROLE_STUDENT).route.targetPage, 'pages/EventDetailPage');
  assert.equal(policy.resolve(admin, 7, User.ROLE_TEACHER).route.targetPage, 'pages/AdminSchedulePage');
  assert.equal(policy.resolve(admin, 7, User.ROLE_ADMIN).route.eventId, 42);
});
