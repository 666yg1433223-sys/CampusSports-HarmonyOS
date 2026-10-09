// Exercises real demo orchestration and page handler with controlled DB/platform boundaries.
// This is a host regression, not proof of device rendering or DAO behavior.
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const assert = require('node:assert/strict');
const ts = require('./load-typescript.cjs')();
const root = path.resolve(__dirname, '../entry/src/main/ets');
const deferred = () => {
  let resolve;
  const promise = new Promise(done => { resolve = done; });
  return { promise, resolve };
};
function harness() {
  const h = { user: { id: 7, role: 'admin', enabled: true }, starts: 0, clears: 0 };
  const Logger = { info() {}, warn() {}, error() {} };
  const AuthService = { getCurrentUser: async () => h.user };
  const User = { ROLE_ADMIN: 'admin' };
  const LiveViewService = { follow: async () => {
    h.starts++;
    if (h.onFollow) await h.onFollow();
    return '已关注比赛';
  } };
  const mocks = { Logger: { Logger }, AuthService: { AuthService }, User: { User }, LiveViewService: { LiveViewService } };
  const js = source => ts.transpileModule(source, { compilerOptions: {
    target: ts.ScriptTarget.ES2020, module: ts.ModuleKind.CommonJS
  } }).outputText;
  const mod = { exports: {} };
  vm.runInNewContext('(function(require,module,exports){' +
    js(fs.readFileSync(path.join(root, 'service/NativeDemoService.ets'), 'utf8')) + '\n})',
    { AppStorage: { get() {} } })(id => mocks[path.basename(id)] || {}, mod, mod.exports);
  const NativeDemoService = mod.exports.NativeDemoService;
  // Controlled persistence boundaries allow deterministic requests that remain in flight.
  NativeDemoService.prepareNow = async () => {
    if (h.onPrepare) await h.onPrepare();
    return { success: true, ownerId: 7, scheduleId: 9, message: '演示赛已准备' };
  };
  NativeDemoService.clearNow = async () => { h.clears++; return { success: true, message: '已清理' }; };
  const pageSource = fs.readFileSync(path.join(root, 'pages/TestDataPage.ets'), 'utf8');
  const start = pageSource.indexOf('  private async runNativeDemo(');
  const end = pageSource.indexOf('  private async loadLatestEvent(', start);
  assert.ok(start >= 0 && end > start);
  const Page = vm.runInNewContext(js('class Page {\n' + pageSource.slice(start, end) + '\n}\nPage;'),
    { NativeDemoService, LiveViewService, AuthService, User, Logger, TEST_DATA_TAG: 'TestDataPage' });
  h.page = () => Object.assign(new Page(), { hasPermission: true, isBusy: false, pageVisible: true,
    nativeDemoText: '', getUIContext: () => ({ getHostContext: () => ({}) }), loadLatestEvent: async () => {} });
  return h;
}
const tests = [];
tests.push(['cleanup cannot delete while a previous page is starting Live View', async () => {
  const h = harness(), entered = deferred(), release = deferred();
  h.onFollow = async () => { entered.resolve(); await release.promise; };
  const oldPage = h.page();
  const starting = oldPage.runNativeDemo(false);
  await entered.promise;
  oldPage.pageVisible = false;
  const newPage = h.page();
  await newPage.runNativeDemo(true);
  const clearedDuringStart = h.clears;
  release.resolve();
  await starting;
  assert.equal(clearedDuringStart, 0, 'cleanup must not race with system start');
  await newPage.runNativeDemo(true);
  assert.equal(h.clears, 1, 'cleanup becomes available after start settles');
}]);
tests.push(['leaving during preparation preserves the demo without auto-follow', async () => {
  const h = harness(), entered = deferred(), release = deferred();
  h.onPrepare = async () => { entered.resolve(); await release.promise; };
  const page = h.page(), preparing = page.runNativeDemo(false);
  await entered.promise; page.pageVisible = false; release.resolve(); await preparing;
  assert.equal(h.starts, 0);
  assert.match(page.nativeDemoText, /未自动关注/);
}]);
tests.push(['a changed account cannot auto-follow a previous administrator demo', async () => {
  const h = harness();
  h.onPrepare = async () => { h.user = { id: 8, role: 'admin', enabled: true }; };
  const page = h.page(); await page.runNativeDemo(false);
  assert.equal(h.starts, 0);
}]);
tests.push(['a failed start releases the demo lock for cleanup', async () => {
  const h = harness(); h.onFollow = async () => { throw new Error('platform unavailable'); };
  await h.page().runNativeDemo(false); await h.page().runNativeDemo(true);
  assert.equal(h.clears, 1);
}]);
(async () => {
  let failures = 0;
  for (const [name, run] of tests) {
    try { await run(); console.log('PASS ' + name); }
    catch (error) { failures++; console.error('FAIL ' + name + '\n' + error.stack); }
  }
  console.log(`${tests.length - failures}/${tests.length} passed`);
  process.exitCode = failures ? 1 : 0;
})();
