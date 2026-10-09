'use strict';
const fs = require('node:fs');
const path = require('node:path');
const { query, closePool } = require('./db.cjs');
function schemaStatements() {
  const source = fs.readFileSync(path.resolve(__dirname, '../../entry/src/main/ets/data/DBHelper.ets'), 'utf8');
  const block = source.match(/const CREATE_TABLE_SQLS[^=]*=\s*\[([\s\S]*?)\n\];/)[1];
  const result = [...block.matchAll(/`([\s\S]*?)`/g)].map(match => {
    return match[1].replace(/INTEGER PRIMARY KEY AUTOINCREMENT/g, 'BIGINT PRIMARY KEY AUTO_INCREMENT')
      .replace(/\bINTEGER\b/g, 'BIGINT').replace(/account TEXT/g, 'account VARCHAR(191)')
      .replace(/\bTEXT NOT NULL DEFAULT ('[^']*')/g, 'TEXT NOT NULL DEFAULT ($1)')
      + ' ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_bin';
  });
  result.push(`CREATE TABLE IF NOT EXISTS api_session (token_hash CHAR(64) PRIMARY KEY, user_id BIGINT NOT NULL, expires_at BIGINT NOT NULL, INDEX(user_id)) ENGINE=InnoDB`);
  result.push(`CREATE TABLE IF NOT EXISTS follow_event (user_id BIGINT NOT NULL, event_id BIGINT NOT NULL, created_at BIGINT NOT NULL DEFAULT 0, PRIMARY KEY(user_id,event_id)) ENGINE=InnoDB`);
  result.push(`CREATE TABLE IF NOT EXISTS event_view (event_id BIGINT NOT NULL, user_id BIGINT NOT NULL, view_count BIGINT NOT NULL DEFAULT 1, last_viewed_at BIGINT NOT NULL DEFAULT 0, PRIMARY KEY(event_id,user_id)) ENGINE=InnoDB`);
  result.push(`CREATE TABLE IF NOT EXISTS event_demo_baseline (event_id BIGINT PRIMARY KEY, identity VARCHAR(1024) NOT NULL DEFAULT '', view_count BIGINT NOT NULL DEFAULT 0, follower_count BIGINT NOT NULL DEFAULT 0) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4`);
  return result;
}
async function ensureSchema() { for (const sql of schemaStatements()) { await query(sql); } }
if (require.main === module) { ensureSchema().then(() => console.log('Schema ready')).catch(error => { console.error(error.code || error.message); process.exitCode = 1; }).finally(closePool); }
module.exports = { schemaStatements, ensureSchema };
