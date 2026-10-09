// Real pure follow presentation and page clock methods; no device or Live View calls.
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const assert = require('node:assert/strict');
const test = require('node:test');
const ts = require('./load-typescript.cjs')();
const root = path.resolve(__dirname, '../entry/src/main/ets');
const cache = new Map();
const js = source => ts.transpileModule(source, {
  compilerOptions: { target: ts.ScriptTarget.ES2020, module: ts.ModuleKind.CommonJS }
}).outputText;
function load(relativePath) {
  const file = path.resolve(root, relativePath.endsWith('.ets') ? relativePath : relativePath + '.ets');
  if (cache.has(file)) return cache.get(file);
  const module = { exports: {} };
  cache.set(file, module.exports);
  vm.runInNewContext('(function(require,module,exports){' + js(fs.readFileSync(file, 'utf8')) + '\n})')(
    id => load(path.relative(root, path.resolve(path.dirname(file), id))), module, module.exports);
  return module.exports;
}
const { ScheduleFollowPresentation: p } = load('common/utils/ScheduleFollowPresentation');
const { LiveMatchPolicy } = load('common/utils/LiveMatchPolicy');
const { DateTimeUtil } = load('common/utils/DateTimeUtil');
const { Event } = load('model/Event');
const { Schedule } = load('model/Schedule');
const matchTime = '2026-09-22 12:00';
const start = DateTimeUtil.parseLocalMinuteText(matchTime);

test('entry remains visible before the window and for pending rows; finished cannot start', () => {
  assert.equal(p.showEntry('scheduled', false), true);
  assert.equal(p.showEntry('pending', false), true);
  assert.equal(p.showEntry('finished', false), false);
  assert.equal(p.canStart(matchTime, 'finished', true, start), false);
  assert.equal(p.canStart(matchTime, 'pending', true, start), false);
});

test('follow starts thirty minutes before the match and remains available until actual completion', () => {
  const open = start - LiveMatchPolicy.LEAD_MS;
  assert.equal(p.canStart(matchTime, 'scheduled', true, open - 1), false);
  assert.equal(p.hint(matchTime, 'scheduled', true, false, open - 1), '开赛前30分钟可开启');
  assert.equal(p.canStart(matchTime, 'scheduled', true, open), true);
  assert.equal(p.canStart(matchTime, 'scheduled', true, start + 12 * 60 * 60 * 1000), true);
  assert.equal(p.hint(matchTime, 'scheduled', true, false, start + 12 * 60 * 60 * 1000), '在实况窗查看对阵与比分');
});

test('missing opponents and invalid dates give actionable reasons without enabling follow', () => {
  assert.equal(p.canStart(matchTime, 'scheduled', false, start), false);
  assert.equal(p.hint(matchTime, 'scheduled', false, false, start), '对阵确定后可开启');
  assert.equal(p.hint(matchTime, 'pending', true, false, start), '对阵确定后可开启');
  for (const value of ['', '时间待定', '2026-02-30 12:00']) {
    assert.equal(p.canStart(value, 'scheduled', true, start), false);
    assert.equal(p.hint(value, 'scheduled', true, false, start), '赛程时间确定后可开启');
  }
});

test('an existing follow keeps the stop entry after completion or a long-running match', () => {
  assert.equal(p.showEntry('finished', true), true);
  assert.equal(p.hint(matchTime, 'finished', true, true, start), '实况窗已开启，可随时关闭');
  assert.equal(p.showEntry('scheduled', true), true);
  assert.equal(p.hint(matchTime, 'scheduled', true, true, start + 12 * 60 * 60 * 1000), '实况窗已开启，可随时关闭');
});

function clockHarness() {
  const source = fs.readFileSync(path.join(root, 'pages/OngoingPage.ets'), 'utf8');
  const first = source.indexOf('  private startFollowClock(');
  const end = source.indexOf('  private async loadPageData(', first);
  const finishedFirst = source.indexOf('  private isItemFinished(');
  const finishedEnd = source.indexOf('  private getGroupKey(', finishedFirst);
  assert.ok(first >= 0 && end > first);
  assert.ok(finishedFirst >= 0 && finishedEnd > finishedFirst);
  let now = start - LiveMatchPolicy.LEAD_MS - 60000;
  let sequence = 0;
  const intervals = new Map();
  const Page = vm.runInNewContext(js('class Page {\n' + source.slice(first, end) +
    source.slice(finishedFirst, finishedEnd) + '\n}\nPage;'), {
    ScheduleFollowPresentation: p,
    Event,
    Schedule,
    Date: { now: () => now },
    setInterval(callback, ms) { const id = ++sequence; intervals.set(id, { callback, ms }); return id; },
    clearInterval(id) { intervals.delete(id); }
  });
  const page = Object.assign(new Page(), { followClockTimer: -1, currentTime: 0, groups: [] });
  return { page, intervals, setNow(value) { now = value; } };
}

test('minute refresh changes eligibility and group priority and duplicate starts do not leak timers', () => {
  const h = clockHarness();
  const later = { eventId: 1, eventItemId: 1, eventStatus: Event.STATUS_NOT_STARTED,
    rows: [{ matchTime: '2026-09-23 12:00', status: Schedule.STATUS_SCHEDULED, hasOpponents: true }] };
  const soon = { eventId: 2, eventItemId: 2, eventStatus: Event.STATUS_ONGOING,
    rows: [{ matchTime, status: Schedule.STATUS_SCHEDULED, hasOpponents: true }] };
  const finished = { eventId: 0, eventItemId: 0, eventStatus: Event.STATUS_FINISHED,
    rows: [{ matchTime, status: Schedule.STATUS_FINISHED, hasOpponents: true }] };
  const pending = { eventId: 3, eventItemId: 3, eventStatus: Event.STATUS_ONGOING,
    rows: [{ matchTime, status: Schedule.STATUS_SCHEDULED, hasOpponents: false }] };
  h.page.groups = [finished, later, pending, soon];
  const before = h.page.groups.slice();
  h.page.startFollowClock();
  const initialTimer = h.page.followClockTimer;
  h.page.startFollowClock();
  assert.equal(h.intervals.size, 1);
  assert.equal(h.intervals.has(initialTimer), false);
  const interval = h.intervals.get(h.page.followClockTimer);
  assert.equal(interval.ms, 60000);
  assert.equal(h.page.canFollowGroup(soon), false);
  h.setNow(start - LiveMatchPolicy.LEAD_MS);
  interval.callback();
  assert.equal(h.page.canFollowGroup(soon), true);
  assert.equal(h.page.canFollowGroup(pending), false);
  assert.equal(h.page.groups[0], soon);
  assert.equal(h.page.groups[h.page.groups.length - 1], finished);
  assert.ok(h.page.groups.indexOf(later) > h.page.groups.indexOf(soon));
  assert.deepEqual(before, [finished, later, pending, soon]);
  h.setNow(start + 12 * 60 * 60 * 1000);
  interval.callback();
  assert.equal(h.page.canFollowGroup(soon), true);
  h.page.stopFollowClock();
  assert.equal(h.intervals.size, 0);
  assert.equal(h.page.followClockTimer, -1);
  h.page.stopFollowClock();
  assert.equal(h.intervals.size, 0);
});

test('live groups precede future fixtures and both event and project completion remain at the end', () => {
  const h = clockHarness();
  h.page.currentTime = start;
  const live = { eventId: 9, eventItemId: 1, eventStatus: Event.STATUS_ONGOING,
    rows: [{ matchTime, status: Schedule.STATUS_SCHEDULED, hasOpponents: true }] };
  const upcoming = { eventId: 1, eventItemId: 2, eventStatus: Event.STATUS_NOT_STARTED,
    rows: [{ matchTime: '2026-09-23 12:00', status: Schedule.STATUS_SCHEDULED, hasOpponents: true }] };
  const closed = { eventId: 2, eventItemId: 3, eventStatus: Event.STATUS_CLOSED,
    rows: [{ matchTime: '2026-09-24 12:00', status: Schedule.STATUS_SCHEDULED, hasOpponents: true }] };
  // A completed event must stay last even if an old row still has a scheduled status.
  const finished = { eventId: 3, eventItemId: 4, eventStatus: Event.STATUS_FINISHED,
    rows: [{ matchTime, status: Schedule.STATUS_SCHEDULED, hasOpponents: true }] };
  const completedProject = { eventId: 4, eventItemId: 5, eventStatus: Event.STATUS_ONGOING,
    rows: [{ matchTime, status: Schedule.STATUS_FINISHED, hasOpponents: true }] };
  const groups = [completedProject, closed, finished, upcoming, live];
  const sorted = h.page.orderGroups(groups);
  assert.equal(sorted[0], live);
  for (const group of [upcoming, closed, finished, completedProject]) {
    assert.ok(h.page.groupPriority(group) > h.page.groupPriority(live));
  }
  assert.ok(sorted.indexOf(upcoming) < sorted.indexOf(finished));
  assert.ok(sorted.indexOf(closed) < sorted.indexOf(completedProject));
  assert.equal(h.page.groupStatusText(live), '进行中');
  assert.equal(h.page.groupStatusText(upcoming), '即将开赛');
  assert.equal(h.page.groupStatusText(closed), '即将开赛');
  assert.equal(h.page.groupStatusText(finished), '项目已结束');
  assert.equal(h.page.groupStatusText(completedProject), '项目已结束');
  assert.deepEqual(groups, [completedProject, closed, finished, upcoming, live]);
});
