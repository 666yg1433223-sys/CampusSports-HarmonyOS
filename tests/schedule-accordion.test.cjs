const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const assert = require('node:assert/strict');
const test = require('node:test');
const ts = require('./load-typescript.cjs')();

const file = path.resolve(__dirname, '../entry/src/main/ets/common/components/ScheduleAccordion.ets');
const source = fs.readFileSync(file, 'utf8');
const sizeStart = source.indexOf('class SectionSize');
const sizeEnd = source.indexOf('@Component', sizeStart);
const methodStart = source.indexOf('  aboutToAppear()');
const methodEnd = source.indexOf('  @Builder', methodStart);
assert.ok(sizeStart >= 0 && sizeEnd > sizeStart, 'the real section-size model must be loaded');
assert.ok(methodStart >= 0 && methodEnd > methodStart, 'the real lifecycle and height methods must be loaded');
const js = ts.transpileModule(source.slice(sizeStart, sizeEnd) +
  '\nclass Accordion {\n' + source.slice(methodStart, methodEnd) + '\n}\nAccordion;', {
  compilerOptions: { target: ts.ScriptTarget.ES2020 }
}).outputText;

function harness(sections = [1, 2, 3], expandedSections = [1, 3]) {
  let nextTimer = 0;
  const pending = new Map();
  const reportedSizes = [];
  const Accordion = vm.runInNewContext(js, {
    MotionConstants: { MEASURE_TOLERANCE: 0.25 },
    SpacingConstants: { SPACE_CARD_PADDING: 16, SPACE_CARD: 12 },
    setTimeout(callback) { const id = ++nextTimer; pending.set(id, callback); return id; },
    clearTimeout(id) { pending.delete(id); }
  });
  const accordion = Object.assign(new Accordion(), {
    expanded: true, sections, expandedSections, headerHeight: 0, sectionSizes: [],
    measuredHeader: 0, measuredSections: new Map(), measurementTask: -1, mounted: false,
    onContentMeasured(sizes) { reportedSizes.push(sizes); }
  });
  accordion.aboutToAppear();
  return {
    accordion, pending, reportedSizes,
    header(height, width = 300) { accordion.measureHeader({ width, height }); },
    section(key, header, body, width = 300) {
      accordion.measureSection(key, { width, height: header }, true);
      accordion.measureSection(key, { width, height: body }, false);
    },
    flush() {
      const callbacks = Array.from(pending.values());
      pending.clear();
      callbacks.forEach(callback => callback());
    }
  };
}

function measureThreeRounds(h) {
  h.header(120);
  h.section(1, 48, 300);
  h.section(2, 52, 200);
  h.section(3, 44, 100);
  h.flush();
}

test('round targets and full card target change synchronously from the same selected rounds', () => {
  const h = harness();
  measureThreeRounds(h);
  assert.deepEqual([1, 2, 3].map(key => h.accordion.bodyHeight(key)), [300, 0, 100]);
  assert.equal(h.accordion.cardHeight(), 704);

  // This models a parent changing its props inside one native animateTo transaction.
  h.accordion.expandedSections = [2];
  assert.deepEqual([1, 2, 3].map(key => h.accordion.bodyHeight(key)), [0, 200, 0]);
  assert.equal(h.accordion.cardHeight(), 504);
  assert.equal(h.pending.size, 0, 'a round toggle must not wait for a measurement relay');
  assert.equal(h.reportedSizes.length, 1, 'expansion must reuse measurements instead of reporting every animation frame');

  h.accordion.expandedSections = [1, 2, 3];
  assert.equal(h.accordion.cardHeight(), 904);
  h.accordion.expandedSections = [];
  assert.equal(h.accordion.cardHeight(), 304);
});

test('collapsing a card leaves only its measured header and retains the round selection', () => {
  const h = harness();
  measureThreeRounds(h);
  const selected = h.accordion.expandedSections;
  h.accordion.expanded = false;
  assert.equal(h.accordion.cardHeight(), 120);
  assert.equal(h.accordion.expandedSections, selected);
  assert.equal(h.accordion.bodyHeight(1), 300, 'the clipped card keeps its leaf target ready for reopening');

  h.accordion.expanded = true;
  assert.equal(h.accordion.cardHeight(), 704);
  assert.equal(h.pending.size, 0);
  h.accordion.sections = [];
  assert.equal(h.accordion.cardHeight(), 120, 'no rounds must not leave padding or spacing below the header');
});

test('natural measurements coalesce into an immutable snapshot and ignore invalid or rounded sizes', () => {
  const h = harness([1], [1]);
  h.header(120);
  h.section(1, 48, 300);
  h.section(1, 52, 420);
  assert.equal(h.pending.size, 1);
  assert.equal(h.accordion.headerHeight, 0);
  assert.equal(h.accordion.sectionSizes.length, 0);
  h.flush();
  assert.equal(h.accordion.cardHeight(), 608);

  const snapshot = h.accordion.sectionSizes[0];
  h.section(1, 60, 500);
  assert.equal(snapshot.header, 52);
  assert.equal(snapshot.body, 420);
  assert.equal(h.accordion.cardHeight(), 608, 'cached updates cannot partly change the current target');
  h.flush();
  assert.equal(h.accordion.cardHeight(), 696);

  h.header(120.1);
  h.section(1, 60.1, 500.1);
  for (const height of [NaN, Infinity, -1]) {
    h.header(height);
    h.section(1, height, height);
  }
  assert.equal(h.pending.size, 0);
  assert.equal(h.accordion.cardHeight(), 696);
});

test('changed width or font measurements update the shared targets without estimating row heights', () => {
  const h = harness([1, 2], [1]);
  h.header(120, 600);
  h.section(1, 48, 300, 600);
  h.section(2, 48, 200, 600);
  h.flush();
  assert.equal(h.accordion.cardHeight(), 544);

  // Narrower width and larger text cause actual layout callbacks with new natural heights.
  h.header(152, 300);
  h.section(1, 72, 420, 300);
  h.section(2, 60, 260, 300);
  assert.equal(h.pending.size, 1);
  assert.equal(h.accordion.cardHeight(), 544);
  h.flush();
  assert.equal(h.accordion.cardHeight(), 732);
  assert.equal(h.accordion.bodyHeight(1), 420);
  h.accordion.expandedSections = [2];
  assert.equal(h.accordion.cardHeight(), 572);
  assert.equal(h.accordion.bodyHeight(2), 260);

  h.header(152, 320);
  h.section(1, 72, 420, 320);
  h.section(2, 60, 260, 320);
  assert.equal(h.pending.size, 0, 'a width change with identical natural heights needs no height update');
});

test('destroying the accordion clears pending measurements and rejects queued or later callbacks', () => {
  const h = harness([1], [1]);
  h.header(120);
  h.section(1, 48, 300);
  h.flush();
  const settledHeight = h.accordion.cardHeight();
  h.header(160);
  h.section(1, 60, 480);
  const staleCallback = Array.from(h.pending.values())[0];
  h.accordion.aboutToDisappear();
  assert.equal(h.pending.size, 0);
  assert.equal(h.accordion.measurementTask, -1);
  staleCallback();
  h.header(200);
  h.section(1, 80, 600);
  h.flush();
  assert.equal(h.pending.size, 0);
  assert.equal(h.accordion.cardHeight(), settledHeight);
  assert.equal(h.accordion.bodyHeight(1), 300);
});
