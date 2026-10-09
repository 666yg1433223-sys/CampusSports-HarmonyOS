const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const assert = require('node:assert/strict');
const test = require('node:test');
const ts = require('./load-typescript.cjs')();
const root = path.resolve(__dirname, '../entry/src/main/ets/common');

function load(file) {
  const source = ts.transpileModule(fs.readFileSync(file, 'utf8'), {
    compilerOptions: { target: ts.ScriptTarget.ES2020, module: ts.ModuleKind.CommonJS }
  }).outputText;
  const mod = { exports: {} };
  vm.runInNewContext('(function(module,exports,require){' + source + '\n})')(
    mod, mod.exports, name => load(path.resolve(path.dirname(file), name + '.ets')));
  return mod.exports;
}
const { ScheduleMotionPolicy: motion } = load(path.join(root, 'utils/ScheduleMotionPolicy.ets'));
const { MotionConstants: theme } = load(path.join(root, 'theme/MotionConstants.ets'));

function revealedAt(distance, elapsed) {
  const points = theme.SCHEDULE_EXPAND_EASING.match(/[\d.]+/g).map(Number);
  const value = (t, a, b) => 3 * (1 - t) ** 2 * t * a + 3 * (1 - t) * t ** 2 * b + t ** 3;
  const time = Math.min(1, elapsed / motion.duration(distance));
  let low = 0; let high = 1;
  for (let iteration = 0; iteration < 32; iteration++) {
    const mid = (low + high) / 2;
    if (value(mid, points[0], points[2]) < time) low = mid; else high = mid;
  }
  return distance * value((low + high) / 2, points[1], points[3]);
}

test('longer content gets additional time while invalid and extreme measurements remain bounded', () => {
  assert.equal(motion.duration(100), theme.SCHEDULE_EXPAND_DURATION);
  assert.ok(motion.duration(900) > motion.duration(400));
  assert.ok(motion.duration(3000) > motion.duration(900));
  for (const value of [0, -1, NaN, Infinity]) {
    assert.equal(motion.duration(value), theme.SCHEDULE_EXPAND_DURATION);
  }
  assert.equal(motion.duration(Number.MAX_VALUE), theme.SCHEDULE_MAX_DURATION);
});

test('a long card cannot fill the first screen in the first few animation frames', () => {
  for (const height of [900, 3000, 6000]) {
    assert.ok(revealedAt(height, 150) < 110, `${height}vp must reveal only the leading portion at 150ms`);
    assert.ok(revealedAt(height, 350) > 240, `${height}vp must make visible progress at 350ms`);
    assert.ok(revealedAt(height, 350) < 410, `${height}vp must not race through the viewport at 350ms`);
    assert.ok(Math.abs(revealedAt(height, motion.duration(height)) - height) < 0.001);
  }
});
