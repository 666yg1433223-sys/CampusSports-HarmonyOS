const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const assert = require('node:assert/strict');
const test = require('node:test');
const ts = require('./load-typescript.cjs')();
const file = path.resolve(__dirname, '../entry/src/main/ets/common/utils/ScheduleGroupExpansion.ets');
const source = ts.transpileModule(fs.readFileSync(file, 'utf8'), {
  compilerOptions: { target: ts.ScriptTarget.ES2020, module: ts.ModuleKind.CommonJS }
}).outputText;
const moduleUnderTest = { exports: {} };
vm.runInNewContext('(function(module,exports){' + source + '\n})')(moduleUnderTest, moduleUnderTest.exports);
const { ScheduleGroupExpansion: expansion } = moduleUnderTest.exports;
const plain = value => Array.from(value);

test('first load expands only the preferred group and tolerates an empty schedule', () => {
  assert.deepEqual(plain(expansion.reconcile(['basketball', 'badminton'], [], [], 'basketball')), ['basketball']);
  assert.deepEqual(plain(expansion.reconcile([], [], [], '')), []);
});

test('refresh and priority changes preserve multiple choices and an intentionally collapsed list', () => {
  const prior = ['basketball', 'badminton'];
  assert.deepEqual(plain(expansion.reconcile(['badminton', 'basketball', 'tennis'], prior, prior, 'tennis')), prior);
  assert.deepEqual(plain(expansion.reconcile(['badminton', 'basketball'], prior, [], 'badminton')), []);
  assert.deepEqual(prior, ['basketball', 'badminton']);
});

test('removed groups are dropped and a completely replaced schedule gets a new default', () => {
  assert.deepEqual(plain(expansion.reconcile(['badminton'], ['basketball', 'badminton'], ['basketball'], 'badminton')), []);
  assert.deepEqual(plain(expansion.reconcile(['tennis'], ['basketball'], [], 'tennis')), ['tennis']);
});

test('independent toggles do not close another group or mutate previous state', () => {
  const prior = ['basketball'];
  const both = expansion.toggle(prior, 'badminton');
  assert.deepEqual(plain(both), ['basketball', 'badminton']);
  assert.deepEqual(plain(expansion.toggle(both, 'basketball')), ['badminton']);
  assert.deepEqual(prior, ['basketball']);
});

test('date defaults prefer today, nearest future, then latest past regardless of sort order', () => {
  const dates = ['2026-09-28', '2026-09-20', '2026-09-22', '2026-09-24'];
  assert.equal(expansion.preferredDate(dates, '2026-09-22'), '2026-09-22');
  assert.equal(expansion.preferredDate(dates, '2026-09-23'), '2026-09-24');
  assert.equal(expansion.preferredDate(dates, '2026-10-01'), '2026-09-28');
  assert.equal(expansion.preferredDate(['时间待定'], '2026-09-22'), '时间待定');
  assert.equal(expansion.preferredDate([], '2026-09-22'), '');
  assert.deepEqual(dates, ['2026-09-28', '2026-09-20', '2026-09-22', '2026-09-24']);
});
