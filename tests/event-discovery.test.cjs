// Exercise actual discovery and registration code; only database/platform boundaries are replaced.
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const test = require('node:test');
const assert = require('node:assert/strict');
const ts = require('./load-typescript.cjs')();
const root = path.resolve(__dirname, '../entry/src/main/ets');
function loader(overrides = {}) {
  const cache = new Map();
  function load(relative) {
    const name = path.basename(relative).replace(/\.ets$/, '');
    if (overrides[name]) return overrides[name];
    if (name === 'RemoteGateway') return { RemoteGateway: { initialize: async () => {}, isEnabled: () => false } };
    if (name.endsWith('Dao')) return { [name]: class { constructor() { throw new Error('Unexpected DAO ' + name); } } };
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
  return load;
}
const load = loader();
const { Event } = load('model/Event');
const { User } = load('model/User');
const { EventItem } = load('model/EventItem');
const { EventDiscovery: discovery, EventDiscoveryEntry: Entry } = load('common/utils/EventDiscovery');
const { RegistrationEligibility: eligibility } = load('common/utils/RegistrationEligibility');
const event = values => Object.assign(new Event(), values);
const student = values => Object.assign(new User(), { id: 7, school: '甲大学', college: '计算机学院', className: '软件一班' }, values);
const item = values => Object.assign(new EventItem(), values);
const query = values => ({ school: '甲大学', channel: 'campus', sport: '', status: '', text: '', ...values });
const entry = (values, names = []) => new Entry(event({ hostSchool: '甲大学', ...values }), names.map(name => item({ name })));
const ids = rows => Array.from(rows, row => row.event.id);

test('school, channel, sport, status and search combine without leaking other schools', () => {
  const rows = [
    entry({ id: 1, name: '校园篮球赛', status: 'registering' }, ['男子篮球']),
    entry({ id: 2, name: '校园篮球赛', hostSchool: '乙大学', status: 'registering' }, ['男子篮球']),
    entry({ id: 3, name: '校园篮球赛', status: 'closed' }, ['男子篮球']),
    entry({ id: 4, name: '校园篮球赛', status: 'registering', isInterSchool: true }, ['男子篮球']),
    entry({ id: 5, name: '校园羽毛球赛', status: 'registering' }, ['羽毛球单打'])
  ];
  assert.deepEqual(ids(discovery.filter(rows, query({ sport: 'basketball', status: 'registering', text: '男子' }))), [1]);
  assert.deepEqual(ids(discovery.filter(rows, query({ school: '乙大学' }))), [2]);
  assert.deepEqual(ids(discovery.filter(rows, query({ channel: 'inter' }))), [4]);
  assert.deepEqual(ids(discovery.filter(rows, query({ sport: 'swimming' }))), []);
  assert.equal(rows[1].event.hostSchool, '乙大学');
});

test('search accepts trimmed multiple terms and actual item names, without changing names or IDs', () => {
  const source = entry({ id: 9, name: '[演示]校园挑战赛' }, ['Freestyle 50m']);
  assert.deepEqual(ids(discovery.filter([source], query({ text: '  freestyle  50M ' }))), [9]);
  assert.deepEqual(ids(discovery.filter([source], query({ text: 'freestyle 100m' }))), []);
  assert.equal(source.event.name, '[演示]校园挑战赛');
  assert.deepEqual(ids(discovery.filter([source], query({ text: '  ' }))), [9]);
});

test('school eligibility uses each event host, including schools other than the old fixed default', () => {
  const source = event({ hostSchool: '甲大学', scope: 'school' });
  assert.equal(eligibility.scopeMessage(source, student()), '');
  assert.match(eligibility.scopeMessage(source, student({ school: '乙大学' })), /甲大学/);
  assert.equal(eligibility.scopeMessage(event({ ...source, hostSchool: '乙大学' }), student({ school: '乙大学' })), '');
});

test('identically named colleges and classes in another school do not grant eligibility', () => {
  for (const [scope, scopeValue] of [['college', '计算机学院，体育学院'], ['class', '软件一班, 软件二班']]) {
    const source = event({ hostSchool: '甲大学', scope, scopeValue });
    assert.equal(eligibility.scopeMessage(source, student()), '');
    assert.match(eligibility.scopeMessage(source, student({ school: '乙大学' })), /所属学校/);
    assert.notEqual(eligibility.scopeMessage(source, student({ college: '外语学院', className: '英语一班' })), '');
  }
});

test('missing or invalid restricted affiliation fails closed; open scope remains open', () => {
  for (const scope of ['school', 'college', 'class', 'invalid']) {
    assert.notEqual(eligibility.scopeMessage(event({ scope }), student()), '');
  }
  assert.notEqual(eligibility.scopeMessage(event({ scope: 'college', hostSchool: '甲大学' }), student()), '');
  assert.equal(eligibility.scopeMessage(event({ scope: 'all', hostSchool: '乙大学', isInterSchool: true }), student()), '');
});

function serviceHarness() {
  const h = { event: event({ id: 3, hostSchool: '乙大学', scope: 'school', status: 'registering' }),
    user: student(), item: item({ id: 5, eventId: 3, type: 'individual', maxParticipants: 32, teamSizeLimit: 3 }), writes: 0 };
  const write = async () => { h.writes++; return 1; };
  const db = { init: async () => {}, runInTransaction: async run => { h.writes++; await run(); } };
  const local = loader({
    DBHelper: { DBHelper: { getInstance: () => db } },
    Logger: { Logger: { info() {}, warn() {}, error() {} } },
    AuthService: { AuthService: {} }, OperationLogService: { OperationLogService: {} },
    EventDao: { EventDao: class { async findById() { return h.event; } } },
    UserDao: { UserDao: class { async findById() { return h.user; } } },
    EventItemDao: { EventItemDao: class { async findById() { return h.item; } } },
    RegistrationDao: { RegistrationDao: class {
      async findByEventItemAndUser() { return null; }
      async countEffectiveByEventItem() { return 0; }
      insertRegistration = write; updateRegistration = write;
    } },
    TeamDao: { TeamDao: class {
      async countEffectiveByEventItemId() { return 0; }
      async findById() { return { id: 8, eventItemId: 5, captainId: 9 }; }
      insertTeam = write;
    } },
    TeamMemberDao: { TeamMemberDao: class {
      async existsByTeamAndUser() { return false; }
      async countEffectiveByTeamId() { return 1; }
      insertTeamMember = write;
    } }
  });
  h.service = local('service/RegistrationService').RegistrationService;
  return h;
}

test('individual, create-team and join-team entry points reject cross-school students before writing', async () => {
  const h = serviceHarness();
  let result = await h.service.registerIndividual({}, 5, 7);
  assert.equal(result.success, false);
  assert.match(result.message, /乙大学/);
  h.item.type = EventItem.TYPE_TEAM;
  result = await h.service.createTeam({}, 5, 7, '校园队');
  assert.equal(result.success, false);
  assert.match(result.message, /乙大学/);
  result = await h.service.joinTeam({}, 8, 7);
  assert.equal(result.success, false);
  assert.match(result.message, /乙大学/);
  assert.equal(h.writes, 0);
  assert.equal(h.user.school, '甲大学');
});
