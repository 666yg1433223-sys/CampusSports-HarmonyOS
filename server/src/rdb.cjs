'use strict';
const { query, transaction } = require('./db.cjs');
function identifier(value) {
  if (typeof value !== 'string' || !/^[A-Za-z_][A-Za-z0-9_]*$/.test(value)) { throw new Error('Invalid database identifier'); }
  return '`' + value + '`';
}
class RdbPredicates {
  constructor(table) { this.table = table; this.conditions = []; this.args = []; this.orders = []; }
  equalTo(column, value) { this.conditions.push(`${identifier(column)} = ?`); this.args.push(value); return this; }
  orderByAsc(column) { this.orders.push(`${identifier(column)} ASC`); return this; }
  orderByDesc(column) { this.orders.push(`${identifier(column)} DESC`); return this; }
  where() { return this.conditions.length ? ' WHERE ' + this.conditions.join(' AND ') : ''; }
  order() { return this.orders.length ? ' ORDER BY ' + this.orders.join(', ') : ''; }
}
class ResultSet {
  constructor(rows) { this.rows = rows; this.index = -1; this.columnNames = Object.keys(rows[0] || {}); this.rowCount = rows.length; }
  goToFirstRow() { this.index = 0; return this.rows.length > 0; }
  goToNextRow() { this.index++; return this.index < this.rows.length; }
  getColumnIndex(name) { return this.columnNames.indexOf(name); }
  value(index) { if (index < 0 || !this.rows[this.index]) { throw new Error('Invalid result column or row'); } return this.rows[this.index][this.columnNames[index]]; }
  getLong(index) { return Number(this.value(index)); }
  getString(index) { const value = this.value(index); return value == null ? '' : String(value); }
  isColumnNull(index) { return this.value(index) == null; }
  close() { this.rows = []; }
}
class RdbStore {
  async insert(table, values) {
    const keys = Object.keys(values); const data = await query(`INSERT INTO ${identifier(table)} (${keys.map(identifier).join(',')}) VALUES (${keys.map(() => '?').join(',')})`, keys.map(key => values[key] ?? null));
    return Number(data.insertId);
  }
  async update(values, predicates) {
    const keys = Object.keys(values); const data = await query(`UPDATE ${identifier(predicates.table)} SET ${keys.map(key => identifier(key) + ' = ?').join(',')}${predicates.where()}`, [...keys.map(key => values[key] ?? null), ...predicates.args]);
    return data.affectedRows;
  }
  async delete(predicates) { return (await query(`DELETE FROM ${identifier(predicates.table)}${predicates.where()}`, predicates.args)).affectedRows; }
  async query(predicates, columns) { return new ResultSet(await query(`SELECT ${columns.map(identifier).join(',')} FROM ${identifier(predicates.table)}${predicates.where()}${predicates.order()}`, predicates.args)); }
  async querySql(sql, args = []) { return new ResultSet(await query(sql, args)); }
  async executeSql(sql, args = []) { await query(sql, args); }
}
const store = new RdbStore();
class DBHelper {
  static getInstance() { return DBHelper.instance || (DBHelper.instance = new DBHelper()); }
  async init() {}
  getStore() { return store; }
  async runInTransaction(operation) { return transaction(operation); }
}
module.exports = { relationalStore: { RdbPredicates }, RdbPredicates, ResultSet, RdbStore, DBHelper, identifier };
