'use strict';
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const crypto = require('node:crypto');
const ts = require('typescript');
const { context } = require('./db.cjs');
const rdb = require('./rdb.cjs');
const root = path.resolve(__dirname, '../../entry/src/main/ets');
const cache = new Map();
const noop = () => {};
const platformNoops = new Proxy({}, { get: () => noop });
const AuthService = {
  ensureReady: async () => {},
  getCurrentUser: async () => context.getStore()?.user || null,
  isAdmin: user => user?.role === 'admin', isTeacher: user => user?.role === 'teacher',
  canViewAdminPages: user => ['admin', 'teacher'].includes(user?.role),
  canEditScores: user => ['admin', 'teacher'].includes(user?.role)
};
function hashPassword(password) { return crypto.createHash('sha256').update('CampusSports@2026' + password).digest('hex'); }
function load(relative) {
  let filename = path.resolve(root, relative); if (!path.extname(filename)) { filename += '.ets'; }
  if (!filename.startsWith(root + path.sep) || !filename.endsWith('.ets')) { throw new Error('Module outside business source'); }
  const name = path.basename(filename, '.ets');
  const stubs = {
    DBHelper: { DBHelper: rdb.DBHelper }, AuthService: { AuthService },
    PasswordUtil: { PasswordUtil: { hashPassword: async password => hashPassword(password) } },
    Logger: { Logger: platformNoops }, SeedData: { SeedData: { ensureSeedData: async () => {} } },
    RemoteGateway: { RemoteGateway: { initialize: async () => {}, isEnabled: () => false } },
    NotificationService: { NotificationService: platformNoops }, WidgetService: { WidgetService: platformNoops },
    LiveViewService: { LiveViewService: platformNoops }
  };
  if (Object.hasOwn(stubs, name)) { return stubs[name]; }
  if (cache.has(filename)) { return cache.get(filename).exports; }
  const source = fs.readFileSync(filename, 'utf8');
  const output = ts.transpileModule(source, { fileName: filename.replace(/\.ets$/, '.ts'), compilerOptions: { target: ts.ScriptTarget.ES2022, module: ts.ModuleKind.CommonJS, useDefineForClassFields: false }, reportDiagnostics: true });
  if (output.diagnostics?.some(item => item.category === ts.DiagnosticCategory.Error)) { throw new Error('Business source transpilation failed: ' + name); }
  const module = { exports: {} }; cache.set(filename, module);
  const localRequire = specifier => {
    if (specifier === '@kit.ArkData') { return { relationalStore: rdb.relationalStore }; }
    if (specifier.startsWith('@kit.')) { throw new Error('Unsupported native dependency: ' + specifier); }
    if (!specifier.startsWith('.')) { throw new Error('Unsupported business dependency'); }
    return load(path.relative(root, path.resolve(path.dirname(filename), specifier)));
  };
  try { new vm.Script(`(function(require,module,exports){${output.outputText}\n})`, { filename }).runInThisContext()(localRequire, module, module.exports); }
  catch (error) { cache.delete(filename); throw error; }
  return module.exports;
}
module.exports = { load, hashPassword, AuthService };
