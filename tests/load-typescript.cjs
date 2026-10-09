const path = require('node:path');

// Explicit paths take precedence; otherwise reuse the server's locked dependency.
module.exports = function loadTypeScript(explicitPath = process.argv[2] || process.env.CAMPUS_TYPESCRIPT_PATH) {
  if (explicitPath) {
    return require(path.resolve(explicitPath));
  }

  const nodeDirectory = path.dirname(process.execPath);
  const candidates = [
    path.resolve(__dirname, '../server/node_modules/typescript'),
    'typescript',
    path.resolve(nodeDirectory, '../hvigor/hvigor/node_modules/typescript'),
    path.resolve(nodeDirectory, '../../hvigor/hvigor/node_modules/typescript'),
    '/Applications/DevEco-Studio.app/Contents/tools/hvigor/hvigor/node_modules/typescript'
  ];
  for (const candidate of candidates) {
    let resolved;
    try {
      resolved = require.resolve(candidate);
    } catch (error) {
      if (error.code !== 'MODULE_NOT_FOUND') {
        throw error;
      }
      continue;
    }
    return require(resolved);
  }
  throw new Error('TypeScript not found. Run npm ci --prefix server, or set CAMPUS_TYPESCRIPT_PATH to typescript.js. See tests/README.md.');
};
