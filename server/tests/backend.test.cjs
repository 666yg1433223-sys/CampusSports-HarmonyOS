'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const { policies, parameters, dispatchRpc, sanitize, prepareArgs } = require('../src/rpc.cjs');
const { load, hashPassword } = require('../src/loader.cjs');
const { context, query, transaction, closePool } = require('../src/db.cjs');
const { createServer, login, currentUser, tokenHash } = require('../src/server.cjs');
const student = { id: 101, role: 'student', enabled: true };
test.after(closePool);
test('every public RPC resolves to an explicit source signature and server-loadable service', () => {
  for (const policy of policies.values()) {
    assert.ok(Array.isArray(parameters(policy)));
    if (!['FollowedEventService', 'EventEngagementService'].includes(policy.service)) {
      assert.equal(typeof load('service/' + policy.service)[policy.service][policy.method], 'function');
    }
  }
});
test('roles and current-user identity are enforced before database access', async () => {
  await assert.rejects(dispatchRpc({ service: 'UserService', method: 'findAllUsers', args: [] }, student), error => error.status === 403);
  await assert.rejects(dispatchRpc({ service: 'UserDao', method: 'findAll', args: [] }, student), error => error.status === 404);
  await assert.rejects(dispatchRpc({ service: 'RegistrationService', method: 'getMyRegistrations', args: [102] }, student), error => error.status === 403);
  await assert.rejects(dispatchRpc({ service: 'RegistrationService', method: 'createTeam', args: [1, 102, 'Impersonated team'] }, student), error => error.status === 403);
  await assert.rejects(dispatchRpc({ service: 'EventEngagementService', method: 'seedDemoStats', args: [102] }, { id: 101, role: 'admin', enabled: true }), error => error.status === 403);
  await assert.rejects(dispatchRpc({ service: 'UserService', method: 'ensureDevAccountExists', args: [] }, { id: 101, role: 'admin', enabled: true }), error => error.status === 404);
  await assert.rejects(dispatchRpc({ service: 'ResultService', method: 'recordMatchResult', args: [1, 2, 3] }, student), error => error.status === 403);
  await assert.rejects(dispatchRpc({ service: 'EventService', method: 'getEventDetail', args: ['1 OR 1=1'] }, student), error => error.status === 400);
  await assert.rejects(dispatchRpc({ service: 'EventService', method: 'getEventDetail', args: JSON.parse('[{"__proto__":{}}]') }, student), error => error.status === 400);
});
test('response sanitation strips password hashes recursively and serializes Maps', () => {
  assert.deepEqual(sanitize({ nested: [{ password: 'sensitive', id: 1 }], counts: new Map([[1, 2]]) }), { nested: [{ password: '', id: 1 }], counts: [[1, 2]] });
});
test('HTTP rejects unauthenticated RPC and browser origins without leaking internals', async () => {
  const server = createServer(); await new Promise(resolve => server.listen(0, '127.0.0.1', resolve));
  const base = 'http://127.0.0.1:' + server.address().port;
  try {
    const response = await fetch(base + '/api/rpc', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ service: 'EventService', method: 'getEventList', args: [] }) });
    assert.equal(response.status, 401); assert.deepEqual(Object.keys(await response.json()), ['error']);
    const origin = await fetch(base + '/api/health', { headers: { Origin: 'https://example.invalid' } });
    assert.equal(origin.status, 403);
  } finally { await new Promise(resolve => server.close(resolve)); }
});
test('MySQL business chain, authentication, session revocation and rollback', async () => {
  const marker = '__server_test_' + Date.now(); const rollback = new Error('intentional fixture rollback');
  let fixtureAccount;
  await assert.rejects(transaction(async () => {
    const User = load('model/User').User; const UserDao = load('data/UserDao').UserDao;
    async function makeUser(role, suffix) {
      const user = new User(); user.account = marker + suffix; user.name = 'Server test'; user.role = role;
      user.password = hashPassword('fixture-password'); user.school = 'Test school'; user.id = await new UserDao().insertUser(user); return user;
    }
    const admin = await makeUser('admin', '_admin'); fixtureAccount = admin.account;
    const first = await makeUser('student', '_first'); const second = await makeUser('student', '_second');
    const teacher = await makeUser('teacher', '_teacher');
    async function rpc(user, service, method, args) { context.getStore().user = user; return dispatchRpc({ service, method, args }, user); }
    const authenticated = await login({ account: first.account, password: 'fixture-password' });
    assert.equal((await currentUser(authenticated.token)).id, first.id);
    const stored = await query('SELECT token_hash FROM api_session WHERE user_id=?', [first.id]);
    assert.equal(stored[0].token_hash, tokenHash(authenticated.token)); assert.notEqual(stored[0].token_hash, authenticated.token);
    const eventId = await rpc(admin, 'EventService', 'createEventWithItems', [{ name: marker, status: 'registering', registerDeadline: '2099-01-01 00:00', startTime: '2099-02-01 09:00', endTime: '2099-02-01 12:00', createdBy: first.id }, [{ name: 'Fixture duel', type: 'team', maxParticipants: 8, teamSizeLimit: 1 }]]);
    assert.equal((await rpc(first, 'EventService', 'getEventDetail', [eventId])).createdBy, admin.id);
    const items = await rpc(first, 'EventService', 'getItemsByEvent', [eventId]); const itemId = items[0].id;
    const registrations = [];
    for (const user of [first, second]) {
      const registration = await rpc(user, 'RegistrationService', 'createTeam', [itemId, user.id, 'Team ' + user.id]);
      assert.equal(registration.success, true, registration.message); registrations.push(registration.registration);
    }
    const duplicate = await rpc(first, 'RegistrationService', 'createTeam', [itemId, first.id, 'Duplicate']);
    assert.equal(duplicate.success, false);
    for (const registration of registrations) { assert.equal(await rpc(admin, 'RegistrationService', 'auditRegistration', [registration.id, true]), true); }
    const venueResult = await rpc(admin, 'VenueService', 'saveVenue', [{ name: marker, location: 'Test' }]); assert.equal(venueResult.success, true);
    const venues = await rpc(admin, 'VenueService', 'getVenues', []); const venue = venues.find(item => item.name === marker);
    await rpc(admin, 'EventService', 'updateEventStatus', [eventId, 'closed']);
    const generated = await rpc(admin, 'ScheduleService', 'generateAndSaveScheduleByEventItem', [eventId, itemId, registrations.map(item => String(item.teamId)), [{ id: String(venue.id), name: venue.name }], [{ venueId: String(venue.id), date: '2099-02-01', startTime: '09:00', endTime: '10:00' }]]);
    assert.equal(generated.success, true, generated.message);
    const matches = await rpc(first, 'ScheduleService', 'getScheduleByEvent', [eventId]); assert.equal(matches.length, 1);
    const recorded = await rpc(teacher, 'ResultService', 'recordMatchResult', [matches[0].id, 2, 1]); assert.equal(recorded.success, true, recorded.message);
    const ranking = await rpc(first, 'ResultService', 'getEventItemRanking', [eventId, itemId]); assert.ok(ranking);
    assert.equal((await rpc(admin, 'AnnouncementService', 'createAnnouncement', [eventId, 'Test notice', 'Test content'])).success, true);
    assert.equal((await rpc(first, 'AnnouncementService', 'getAnnouncementsByEvent', [eventId])).length, 1);
    assert.ok(await rpc(admin, 'StatsService', 'getEventDetailStat', [eventId]));
    const changed = await rpc(first, 'UserService', 'changePassword', ['fixture-password', 'replacement-password']); assert.equal(changed.success, true);
    await assert.rejects(currentUser(authenticated.token), error => error.status === 401);
    const secondLogin = await login({ account: first.account, password: 'replacement-password' }); assert.equal(secondLogin.user.id, first.id);
    assert.equal((await rpc(admin, 'UserService', 'setUserEnabled', [first.id, false])).success, true);
    await assert.rejects(currentUser(secondLogin.token), error => error.status === 401);
    await assert.rejects(login({ account: first.account, password: 'replacement-password' }), error => error.status === 401);
    throw rollback;
  }), error => error === rollback);
  assert.equal((await query('SELECT id FROM user WHERE account=?', [fixtureAccount])).length, 0);
  assert.equal((await query('SELECT id FROM event WHERE name=?', [marker])).length, 0);
});
