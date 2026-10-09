const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const assert = require('node:assert/strict');
const test = require('node:test');
const ts = require('./load-typescript.cjs')();
const source = fs.readFileSync(path.resolve(__dirname,
  '../entry/src/main/ets/common/utils/MatchPresentation.ets'), 'utf8');
const moduleUnderTest = { exports: {} };
const compiled = ts.transpileModule(source, {
  compilerOptions: { target: ts.ScriptTarget.ES2020, module: ts.ModuleKind.CommonJS }
}).outputText;
vm.runInNewContext('(function(module,exports){' + compiled + '\n})')(
  moduleUnderTest, moduleUnderTest.exports);
const { MatchPresentation: p } = moduleUnderTest.exports;

test('shortens only the exact generated sides, with the school shown separately', () => {
  for (const school of ['南宁学院', '示范理工学院（演示）']) {
    const prefix = school.replace('（演示）', '');
    assert.equal(p.teamName(prefix + '蓝队（演示）', school, true), '蓝队');
    assert.equal(p.teamName(prefix + '橙队（演示）', school, true), '橙队');
    assert.equal(p.teamName(prefix + '篮球蓝队（演示）', school, true), prefix + '篮球蓝队（演示）');
  }
});

test('formal names and other schools are preserved verbatim', () => {
  const name = '南宁学院蓝队（演示）';
  assert.equal(p.teamName(name, '南宁学院', false), name);
  assert.equal(p.teamName(name, '示范理工学院', true), name);
  assert.equal(p.teamName(name, '', true), name);
});

test('requires the exact persisted fixture marker including host and line boundary', () => {
  const fixture = {
    hostSchool: '南宁学院', name: '[演示]篮球校园友谊赛',
    description: '[多校演示-v1:南宁学院:ongoing]\n本地多校状态演示'
  };
  assert.equal(p.isMultiSchoolDemo(fixture), true);
  assert.equal(p.isMultiSchoolDemo({ ...fixture, description: '[多校演示-v1:南宁学院:finished]\n演示' }), true);
  assert.equal(p.isMultiSchoolDemo({ ...fixture, hostSchool: '另一学校' }), false);
  assert.equal(p.isMultiSchoolDemo({ ...fixture, name: '正式校赛' }), false);
  assert.equal(p.isMultiSchoolDemo({ ...fixture, description: '[多校演示-v1:南宁学院:ongoing]说明' }), false);
  assert.equal(p.isMultiSchoolDemo({ ...fixture, description: '[列表演示·basketball]\n旧演示' }), false);
});
