'use strict';
// Local operator-only migration. Never expose this operation over HTTP.
const fs = require('node:fs');
const path = require('node:path');
const crypto = require('node:crypto');
const db = require('../src/db.cjs');
const tables = ['user','event','event_item','team','team_member','registration','venue',
  'event_time_slot','schedule','match_result','event_announcement','operation_log',
  'follow_event','event_view','event_demo_baseline'];

async function main() {
  const file = process.argv[2] || path.resolve(__dirname, '../.local/import/device-data.json');
  const raw = fs.readFileSync(file, 'utf8').replace(/^\uFEFF/, '');
  const payload = JSON.parse(raw);
  const fingerprint = crypto.createHash('sha256').update(raw).digest('hex');
  if (payload.version !== 1 || !payload.tables) throw new Error('Unsupported import data');
  await db.query('CREATE TABLE IF NOT EXISTS local_import (fingerprint VARCHAR(64) PRIMARY KEY, imported_at BIGINT NOT NULL)');
  await db.transaction(async () => {
    if ((await db.query('SELECT fingerprint FROM local_import WHERE fingerprint=?', [fingerprint])).length) {
      console.log('This backup was already imported. Existing server data preserved.');
      return;
    }
    for (const table of tables) {
      if (Number((await db.query(`SELECT COUNT(*) AS n FROM \`${table}\``))[0].n) !== 0) {
        throw new Error(`Refusing to overwrite nonempty table ${table}.`);
      }
    }
    const counts = {};
    for (const table of tables) {
      const allowed = new Set((await db.query(`SHOW COLUMNS FROM \`${table}\``)).map(row => row.Field));
      const rows = payload.tables[table];
      if (!Array.isArray(rows)) throw new Error(`Missing ${table}`);
      for (const row of rows) {
        const columns = Object.keys(row);
        if (!columns.length || columns.some(key => !allowed.has(key))) throw new Error(`Unsupported columns for ${table}`);
        await db.query(`INSERT INTO \`${table}\` (${columns.map(key => `\`${key}\``).join(',')}) VALUES (${columns.map(() => '?').join(',')})`, columns.map(key => row[key]));
      }
      counts[table] = rows.length;
    }
    await db.query('INSERT INTO local_import (fingerprint,imported_at) VALUES (?,?)', [fingerprint, Date.now()]);
    console.log(JSON.stringify({ imported: counts }));
  });
}
main().catch(error => { console.error(error.message); process.exitCode = 1; }).finally(() => db.closePool());
