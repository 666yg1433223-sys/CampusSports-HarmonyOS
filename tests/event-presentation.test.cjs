// Pure presentation behavior using the actual ArkTS utility and models.
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const assert = require('node:assert/strict');
const test = require('node:test');
const ts = require('./load-typescript.cjs')();
const root = path.resolve(__dirname, '../entry/src/main/ets');
const cache = new Map();

function load(relativePath) {
  const file = path.resolve(root, relativePath.endsWith('.ets') ? relativePath : relativePath + '.ets');
  if (cache.has(file)) return cache.get(file);
  const module = { exports: {} };
  cache.set(file, module.exports);
  const source = ts.transpileModule(fs.readFileSync(file, 'utf8'), {
    compilerOptions: { target: ts.ScriptTarget.ES2020, module: ts.ModuleKind.CommonJS }
  }).outputText;
  vm.runInNewContext('(function(require,module,exports){' + source + '\n})')(
    id => load(path.relative(root, path.resolve(path.dirname(file), id))), module, module.exports);
  return module.exports;
}

const { Event } = load('model/Event');
const { EventItem } = load('model/EventItem');
const { EventPresentation: p } = load('common/utils/EventPresentation');
const event = values => Object.assign(new Event(), values);
const item = name => Object.assign(new EventItem(), { name });
const dated = (startTime, endTime) => event({ startTime, endTime });

test('demo label is presentation-only and only a leading marker is removed', () => {
  const original = event({ name: ' [演示] 校园篮球赛' });
  assert.equal(p.isDemo(original), true);
  assert.equal(p.displayName(original), '校园篮球赛');
  assert.equal(original.name, ' [演示] 校园篮球赛');
  assert.equal(p.isDemo(event({ name: '校园[演示]邀请赛' })), false);
  assert.equal(p.displayName(event({ name: '[演示] ' })), '未命名赛事');
});

test('sport identity uses event or real project names and never defaults to basketball', () => {
  const cases = [
    ['三人篮球邀请赛', 'basketball', '篮球'], ['五人制足球', 'football', '足球'],
    ['羽毛球单打', 'badminton', '羽毛球'], ['乒乓球新秀赛', 'table_tennis', '乒乓球'],
    ['女子排球', 'volleyball', '排球'], ['网球双打', 'tennis', '网球'],
    ['田径800米', 'running', '田径'], ['自由泳50米', 'swimming', '游泳'],
    ['一分钟跳绳', 'skipping', '跳绳']
  ];
  for (const [name, kind, label] of cases) {
    assert.equal(p.sportKind(event({ name }), []), kind);
    assert.equal(p.sportKind(event({ name: '校园邀请赛' }), [item(name)]), kind);
    assert.equal(p.sportLabel(kind), label);
  }
  assert.equal(p.sportKind(event({ name: '校园运动会' }), []), 'general');
  assert.equal(p.sportKind(event({ name: '校园邀请赛' }), [item('男子组')]), 'general');
  assert.equal(p.sportLabel('unknown'), '体育赛事');
});

test('multiple sports use the generic mark while groups of one sport share an icon', () => {
  assert.equal(p.sportKind(event({ name: '运动会' }), [item('篮球'), item('足球')]), 'general');
  assert.equal(p.sportKind(event({ name: '篮球赛' }), [item('男子篮球'), item('女子篮球')]), 'basketball');
  assert.equal(p.sportKind(event({ name: '篮球赛' }), [item('网球单打')]), 'general');
  assert.equal(p.sportKind(event({ name: 'Table Tennis' }), []), 'table_tennis');
  assert.equal(p.sportKind(event({ name: 'Swimming 50m' }), []), 'swimming');
});

test('single day and ranges retain only the date information needed to distinguish them', () => {
  assert.equal(p.dateRange(dated('2026-10-10 09:00', '2026-10-10 18:00')), '10月10日');
  assert.equal(p.dateRange(dated('2026-10-10 09:00', '2026-10-20 18:00')), '10月10日—20日');
  assert.equal(p.dateRange(dated('2026-10-30 09:00', '2026-11-02 18:00')), '10月30日—11月2日');
  assert.equal(p.dateRange(dated('2026-10-10', '2026-10-10')), '10月10日');
});

test('cross-year ranges preserve both years, including matching month/day', () => {
  assert.equal(p.dateRange(dated('2026-12-30 09:00', '2027-01-02 18:00')), '2026年12月30日—2027年1月2日');
  assert.equal(p.dateRange(dated('2026-10-10 09:00', '2027-10-10 18:00')), '2026年10月10日—2027年10月10日');
});

test('missing, impossible and reversed dates never leak invalid numeric values', () => {
  assert.equal(p.dateRange(dated('', '')), '时间待定');
  assert.equal(p.dateRange(dated('garbage', '2026-02-30 18:00')), '时间待定');
  assert.equal(p.dateRange(dated('2026-10-10 09:00', '')), '10月10日起');
  assert.equal(p.dateRange(dated('', '2026-10-10 18:00')), '截至10月10日');
  assert.equal(p.dateRange(dated('2026-10-11 09:00', '2026-10-10 18:00')), '时间待定');
  assert.equal(p.dateRange(dated('2026-10-10 18:00', '2026-10-10 09:00')), '时间待定');
  assert.equal(p.dateRange(dated('2028-02-29 09:00', '2028-02-29 18:00')), '2月29日');
});

test('deadline is a date only while registration is open and respects every real status', () => {
  const source = event({ status: Event.STATUS_REGISTERING, startTime: '2026-10-10 09:00', registerDeadline: '2026-10-01 18:00' });
  assert.equal(p.deadlineLabel(source), '10月1日截止');
  assert.equal(p.deadlineLabel(event({ ...source, registerDeadline: '' })), '截止时间待定');
  assert.equal(p.deadlineLabel(event({ ...source, registerDeadline: '2026-02-30 18:00' })), '截止时间待定');
  assert.equal(p.deadlineLabel(event({ ...source, startTime: '2027-01-02 09:00', registerDeadline: '2026-12-30 18:00' })), '2026年12月30日截止');
  for (const [status, label] of [
    [Event.STATUS_NOT_STARTED, '报名未开始'], [Event.STATUS_CLOSED, '报名已截止'],
    [Event.STATUS_ONGOING, '比赛进行中'], [Event.STATUS_FINISHED, '赛事已结束'], ['unknown', '状态待确认']
  ]) assert.equal(p.deadlineLabel(event({ ...source, status })), label);
});

test('featured selection excludes unavailable statuses and may have no result', () => {
  assert.equal(p.selectFeatured([]), null);
  assert.equal(p.selectFeatured([
    event({ status: Event.STATUS_CLOSED }), event({ status: Event.STATUS_FINISHED }),
    event({ status: Event.STATUS_NOT_STARTED }), event({ status: 'unknown' })
  ]), null);
});

test('ongoing status takes priority, then non-demo, then earliest date and stable ID', () => {
  const registering = event({ id: 1, name: '正式比赛', status: Event.STATUS_REGISTERING, startTime: '2026-10-01 09:00' });
  const ongoingDemo = event({ id: 2, name: '[演示]比赛', status: Event.STATUS_ONGOING, startTime: '2026-10-02 09:00' });
  assert.equal(p.selectFeatured([registering, ongoingDemo]), ongoingDemo);
  const ongoing = event({ ...ongoingDemo, id: 3, name: '正式比赛', startTime: '2026-10-03 09:00' });
  assert.equal(p.selectFeatured([ongoingDemo, ongoing]), ongoing);
  const earlier = event({ ...ongoing, id: 4, startTime: '2026-10-02 09:00' });
  assert.equal(p.selectFeatured([ongoing, earlier]), earlier);
  const tied = event({ ...earlier, id: 5 });
  assert.equal(p.selectFeatured([tied, earlier]), earlier);
  const input = [tied, ongoing, earlier];
  p.selectFeatured(input);
  assert.deepEqual(input, [tied, ongoing, earlier], 'caller list order must not be mutated');
});

test('unknown start dates sort after valid starts and equal missing dates use stable ID', () => {
  const unknown = event({ id: 1, name: '比赛', status: Event.STATUS_REGISTERING, startTime: 'bad-date' });
  const valid = event({ ...unknown, id: 2, startTime: '2026-10-10 09:00' });
  assert.equal(p.selectFeatured([unknown, valid]), valid);
  assert.equal(p.selectFeatured([event({ ...unknown, id: 3 }), unknown]), unknown);
});

test('discovery orders mixed statuses, valid dates and stable IDs without mutating input', () => {
  const input = [
    event({ id: 9, status: Event.STATUS_REGISTERING, startTime: 'bad-date' }),
    event({ id: 1, status: Event.STATUS_FINISHED, startTime: '2026-01-01 09:00' }),
    event({ id: 8, status: Event.STATUS_NOT_STARTED, startTime: '2026-11-01 09:00' }),
    event({ id: 4, status: Event.STATUS_REGISTERING, startTime: '2026-10-02 09:00' }),
    event({ id: 3, status: Event.STATUS_CLOSED, startTime: '2026-01-01 09:00' }),
    event({ id: 7, status: Event.STATUS_ONGOING, startTime: '2026-10-20 09:00' }),
    event({ id: 6, status: Event.STATUS_REGISTERING, startTime: '2026-10-01 09:00' }),
    event({ id: 5, status: Event.STATUS_REGISTERING, startTime: '2026-10-01 09:00' }),
    event({ id: 2, status: 'unknown', startTime: '2026-01-01 09:00' }),
    event({ id: 10, status: Event.STATUS_REGISTERING, startTime: '' })
  ];
  const before = JSON.stringify(input);
  const ordered = p.orderForDiscovery(input);
  assert.deepEqual(Array.from(ordered, value => value.id), [7, 5, 6, 4, 9, 10, 8, 3, 1, 2]);
  assert.notEqual(ordered, input);
  assert.equal(JSON.stringify(input), before);
});
