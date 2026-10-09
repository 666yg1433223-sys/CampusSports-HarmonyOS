'use strict';
process.env.TZ = 'Asia/Shanghai';
const http = require('node:http');
const crypto = require('node:crypto');
const { query, transaction, context, closePool } = require('./db.cjs');
const { ensureSchema } = require('./schema.cjs');
const { load, hashPassword } = require('./loader.cjs');
const { dispatchRpc, sanitize, ApiError, policies, parameters } = require('./rpc.cjs');
function tokenHash(token) { return crypto.createHash('sha256').update(token).digest('hex'); }
function bearer(request) {
  const match = /^Bearer ([a-f0-9]{64})$/.exec(request.headers.authorization || '');
  if (!match) { throw new ApiError('请先登录', 401); } return match[1];
}
async function readBody(request) {
  let size = 0; const chunks = [];
  for await (const chunk of request) { size += chunk.length; if (size > 512 * 1024) { throw new ApiError('请求内容过大', 413); } chunks.push(chunk); }
  try { const text = Buffer.concat(chunks).toString('utf8'); return text === '' ? {} : JSON.parse(text); } catch { throw new ApiError('请求内容不是有效 JSON'); }
}
async function currentUser(token) {
  const rows = await query('SELECT user_id FROM api_session WHERE token_hash = ? AND expires_at > ?', [tokenHash(token), Date.now()]);
  if (!rows.length) { throw new ApiError('登录已过期，请重新登录', 401); }
  const UserDao = load('data/UserDao').UserDao; const user = await new UserDao().findById(Number(rows[0].user_id));
  if (!user || !user.enabled) { throw new ApiError('账号已失效或被停用', 401); }
  context.getStore().user = user;
  return user;
}
const failures = new Map();
async function login(body) {
  if (!body || typeof body.account !== 'string' || typeof body.password !== 'string' || body.account.length > 191 || body.password.length > 1024) { throw new ApiError('请输入有效账号和密码'); }
  const account = body.account.trim();
  const attempt = failures.get(account);
  if (attempt && attempt.count >= 10 && attempt.until > Date.now()) { throw new ApiError('尝试次数过多，请稍后重试', 429); }
  const UserDao = load('data/UserDao').UserDao; const user = await new UserDao().findByAccount(account);
  const expected = user?.password || '0'.repeat(64); const actual = hashPassword(body.password);
  if (expected.length !== 64 || !crypto.timingSafeEqual(Buffer.from(expected), Buffer.from(actual)) || !user?.enabled) {
    if (failures.size > 1000) { failures.clear(); }
    failures.set(account, { count: attempt && attempt.until > Date.now() ? attempt.count + 1 : 1, until: Date.now() + 60000 });
    throw new ApiError('账号或密码错误，或账号已停用', 401);
  }
  failures.delete(account);
  const token = crypto.randomBytes(32).toString('hex');
  await query('DELETE FROM api_session WHERE expires_at <= ?', [Date.now()]);
  await query('INSERT INTO api_session (token_hash,user_id,expires_at) VALUES (?,?,?)', [tokenHash(token), user.id, Date.now() + 7 * 86400000]);
  return { token, user };
}
function send(response, status, value) {
  response.writeHead(status, { 'Content-Type': 'application/json; charset=utf-8', 'Cache-Control': 'no-store', 'X-Content-Type-Options': 'nosniff' });
  response.end(JSON.stringify(value));
}
function createServer() {
  return http.createServer(async (request, response) => {
    try {
      // A local emulator tunnel needs no browser cross-origin access.
      if (request.headers.origin) { throw new ApiError('不接受浏览器跨域请求', 403); }
      const route = `${request.method} ${request.url}`;
      if (route === 'GET /api/health') { await query('SELECT 1'); send(response, 200, { data: { status: 'ok', database: 'mysql' } }); return; }
      const known = ['POST /api/login', 'GET /api/me', 'POST /api/logout', 'POST /api/rpc'];
      if (!known.includes(route)) { throw new ApiError('接口不存在', 404); }
      const body = request.method === 'POST' ? await readBody(request) : null;
      const data = await transaction(async () => {
        if (route === 'POST /api/login') { return login(body); }
        const token = bearer(request); const user = await currentUser(token);
        if (route === 'GET /api/me') { return user; }
        if (route === 'POST /api/logout') { await query('DELETE FROM api_session WHERE token_hash = ?', [tokenHash(token)]); return true; }
        return dispatchRpc(body, user);
      });
      send(response, 200, { data: sanitize(data) });
    } catch (error) {
      const status = error instanceof ApiError ? error.status : error.statusCode === 400 ? 400 : 500;
      // Never log SQL arguments, passwords, tokens, or participant records.
      if (status === 500) { console.error('Request failed:', error.code || error.name || 'Error'); }
      send(response, status, { error: status !== 500 ? error.message : '操作失败，请检查数据后重试' });
    }
  });
}
async function start() {
  await ensureSchema();
  for (const policy of policies.values()) { parameters(policy); if (!['FollowedEventService', 'EventEngagementService'].includes(policy.service)) { load('service/' + policy.service); } }
  const server = createServer();
  await new Promise((resolve, reject) => { server.once('error', reject); server.listen(Number(process.env.CAMPUS_API_PORT || 8787), '127.0.0.1', resolve); });
  console.log('CampusSports API listening on 127.0.0.1:' + server.address().port);
  for (const signal of ['SIGINT', 'SIGTERM']) { process.on(signal, () => server.close(() => closePool().finally(() => process.exit()))); }
  return server;
}
if (require.main === module) { start().catch(error => { console.error('Server startup failed:', error.code || error.message); process.exitCode = 1; closePool(); }); }
module.exports = { createServer, start, login, currentUser, tokenHash };
