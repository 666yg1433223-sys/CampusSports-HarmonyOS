const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const assert = require('node:assert/strict');
const test = require('node:test');
const ts = require('./load-typescript.cjs')();
const file = path.resolve(__dirname, '../entry/src/main/ets/common/components/AnimatedCollapse.ets');
const source = fs.readFileSync(file, 'utf8');
const methodStart = source.indexOf('  aboutToAppear()');
const methodEnd = source.indexOf('  @Builder', methodStart);
assert.ok(methodStart >= 0 && methodEnd > methodStart, 'component lifecycle and height methods must be loaded');
const methods = source.slice(methodStart, methodEnd);

function harness(expanded = true, animateResize = true) {
  let nextTimer = 0;
  const pending = new Map();
  const animations = [];
  const js = ts.transpileModule('class Collapse {\n' + methods + '\n}\nCollapse;', {
    compilerOptions: { target: ts.ScriptTarget.ES2020 }
  }).outputText;
  const Collapse = vm.runInNewContext(js, {
    MotionConstants: {
      EXPAND_RESPONSE: 0.347, EXPAND_DAMPING: 0.99, MEASURE_TOLERANCE: 0.25
    },
    curves: { springMotion: (response, damping) => ({ response, damping }) },
    setTimeout(callback) { const id = ++nextTimer; pending.set(id, callback); return id; },
    clearTimeout(id) { pending.delete(id); }
  });
  const collapse = Object.assign(new Collapse(), {
    expanded, animateResize, viewportHeight: 0, naturalHeight: 0, hasMeasured: false,
    hasCommittedMeasurement: false, expansionChanged: false, heightTask: -1, isMounted: false,
    getUIContext() {
      return {
        animateTo(options, update) { update(); animations.push({ height: collapse.viewportHeight, options }); }
      };
    }
  });
  collapse.aboutToAppear();
  return {
    collapse, pending, animations,
    measure(height) { collapse.onContentSizeChange({ width: 300, height }); },
    expand(value) { collapse.expanded = value; collapse.onExpandedChange(); },
    flush() {
      const callbacks = Array.from(pending.values());
      pending.clear();
      callbacks.forEach(callback => callback());
    }
  };
}

test('first measurement settles immediately; later natural height changes animate in both directions', () => {
  const h = harness();
  h.measure(400);
  assert.equal(h.collapse.viewportHeight, 0);
  h.flush();
  assert.equal(h.collapse.viewportHeight, 400);
  assert.equal(h.animations.length, 0);
  h.measure(640); h.flush();
  h.measure(160); h.flush();
  assert.deepEqual(h.animations.map(item => item.height), [640, 160]);
  assert.equal(h.animations[0].options.curve.response, 0.347);
  assert.equal(h.animations[0].options.curve.damping, 0.99);
});

test('collapsed content retains the latest natural height for its next expansion', () => {
  const h = harness(false);
  h.measure(400); h.flush();
  assert.equal(h.collapse.viewportHeight, 0);
  h.measure(720); h.flush();
  assert.equal(h.animations.length, 0);
  h.expand(true); h.flush();
  assert.equal(h.collapse.viewportHeight, 720);
  assert.deepEqual(h.animations.map(item => item.height), [720]);
});

test('rapid reversals coalesce before layout and retarget running animations without stale completion callbacks', () => {
  const h = harness();
  h.measure(400); h.flush();
  h.expand(false); h.expand(true); h.expand(false);
  assert.equal(h.pending.size, 1);
  h.flush();
  assert.equal(h.collapse.viewportHeight, 0);
  h.expand(true); h.flush();
  h.expand(false); h.flush();
  assert.deepEqual(h.animations.map(item => item.height), [0, 400, 0]);
  assert.ok(h.animations.every(item => item.options.onFinish === undefined));
});

test('layout callbacks coalesce, ignore invalid measurements and do not loop on rounding noise', () => {
  const h = harness();
  h.measure(400); h.flush();
  h.measure(500); h.measure(600); h.measure(700);
  assert.equal(h.pending.size, 1);
  h.flush();
  assert.equal(h.collapse.viewportHeight, 700);
  h.measure(700.1); h.measure(NaN); h.measure(Infinity); h.measure(-1);
  assert.equal(h.pending.size, 0);
});

test('resize animation can be disabled without disabling explicit expansion', () => {
  const h = harness(true, false);
  h.measure(400); h.flush();
  h.measure(600); h.flush();
  assert.equal(h.collapse.viewportHeight, 600);
  assert.equal(h.animations.length, 0);
  h.expand(false); h.flush();
  assert.deepEqual(h.animations.map(item => item.height), [0]);
});

test('destroying the component cancels a pending update and rejects later callbacks', () => {
  const h = harness();
  h.measure(400); h.flush();
  h.expand(false);
  h.collapse.aboutToDisappear();
  assert.equal(h.pending.size, 0);
  h.measure(600); h.flush();
  assert.equal(h.collapse.viewportHeight, 400);
  assert.equal(h.animations.length, 0);
});
