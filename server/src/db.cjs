'use strict';
const fs = require('node:fs');
const path = require('node:path');
const { AsyncLocalStorage } = require('node:async_hooks');
const mysql = require('mysql2/promise');
const context = new AsyncLocalStorage();
let pool;
function readConfig() {
  const file = process.env.CAMPUS_MYSQL_CREDENTIALS || path.resolve(__dirname, '../.local/mysql-credentials.json');
  const saved = JSON.parse(fs.readFileSync(file, 'utf8').replace(/^\uFEFF/, ''));
  const config = saved.mysql || saved;
  return { host: config.host || '127.0.0.1', port: Number(config.port || 3307),
    user: config.user || config.username || 'campus_app', password: config.password,
    database: config.database || 'campus_sports', charset: 'utf8mb4',
    connectionLimit: 6, decimalNumbers: true, dateStrings: true, multipleStatements: false };
}
function getPool() { return pool || (pool = mysql.createPool(readConfig())); }
async function query(sql, args = []) {
  const connection = context.getStore()?.connection || getPool();
  const [result] = await connection.query(sql, args);
  return result;
}
async function transaction(operation, user = null) {
  if (context.getStore()?.connection) { return operation(); }
  const connection = await getPool().getConnection();
  try {
    // A single database lock serializes check-then-write business operations across
    // processes. This local server prioritizes correctness over throughput.
    const [locks] = await connection.query("SELECT GET_LOCK('campus_sports_business', 15) AS acquired");
    if (Number(locks[0].acquired) !== 1) { throw new Error('服务繁忙，请稍后重试'); }
    await connection.beginTransaction();
    const result = await context.run({ connection, user }, operation);
    await connection.commit();
    return result;
  } catch (error) { await connection.rollback(); throw error; }
  finally {
    try { await connection.query("SELECT RELEASE_LOCK('campus_sports_business')"); }
    finally { connection.release(); }
  }
}
async function closePool() { if (pool) { await pool.end(); pool = null; } }
module.exports = { context, query, transaction, getPool, closePool, readConfig };
