const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const loadTypeScript = require('./load-typescript.cjs');

const ts = loadTypeScript();
const tests = fs.readdirSync(__dirname)
  .filter(name => name.endsWith('.test.cjs'))
  .sort()
  .map(name => path.join(__dirname, name));
console.log(`Running ${tests.length} test files with Node ${process.version}, TypeScript ${ts.version}`);
const env = { ...process.env };
if (process.argv[2]) {
  env.CAMPUS_TYPESCRIPT_PATH = path.resolve(process.argv[2]);
}
const result = spawnSync(process.execPath, ['--test', ...tests], { env, stdio: 'inherit' });
if (result.error) {
  throw result.error;
}
process.exitCode = result.status === null ? 1 : result.status;
