'use strict';
// Real HTTP smoke check; restores the existing follow state and revokes both test sessions.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const source = fs.readFileSync(path.resolve(__dirname, '../../entry/src/main/ets/service/DevQuickLoginService.ets'), 'utf8');
const password = source.match(/DEFAULT_PASSWORD: string = '([^']+)'/)[1];
const base = 'http://127.0.0.1:8787/api';
const tokens = [];
async function request(route, body, token) {
  const response = await fetch(base + route, { method: body === undefined ? 'GET' : 'POST',
    headers: { 'Content-Type': 'application/json', ...(token ? { Authorization: `Bearer ${token}` } : {}) },
    body: body === undefined ? undefined : JSON.stringify(body), signal: AbortSignal.timeout(15000) });
  const json = await response.json();
  if (!response.ok) throw new Error(`${response.status}: ${json.error}`);
  return json.data;
}
async function login(account) {
  const result = await request('/login', { account, password });
  assert.equal(result.user.password, '');
  tokens.push(result.token);
  return result.token;
}
const rpc = (token, service, method, args) => request('/rpc', { service, method, args }, token);
async function main() {
  let eventId, previous, student;
  try {
    student = await login('20230001');
    const observer = await login('admin');
    const events = await rpc(student, 'EventService', 'getEventList', []);
    assert.ok(events.length >= 32);
    eventId = events.find(event => event.name.includes('南宁高校三人篮球交流赛')).id;
    const items = await rpc(student, 'EventService', 'getItemsByEvent', [eventId]);
    const teams = await rpc(student, 'ScheduleService', 'getTeamsByEventItem', [items[0].id]);
    const schedules = await rpc(student, 'ScheduleService', 'getScheduleByEventItem', [items[0].id]);
    assert.ok(teams.length >= 2 && schedules.length > 0);
    for (const match of schedules) {
      if (match.teamAId !== null) assert.ok(teams.some(team => team.id === match.teamAId && team.name));
      await rpc(student, 'ResultService', 'getResultBySchedule', [match.id]);
    }
    await assert.rejects(rpc(student, 'RegistrationService', 'getRosterItems', [eventId, items[0].id, '']), /^Error: 403:/);
    previous = await rpc(student, 'FollowedEventService', 'isFollowing', [eventId]);
    const before = await rpc(observer, 'EventEngagementService', 'getStats', [eventId]);
    assert.ok(before.hasDemoBaseline);
    assert.equal((await rpc(student, 'FollowedEventService', 'setFollowing', [eventId, !previous])).success, true);
    const after = await rpc(observer, 'EventEngagementService', 'getStats', [eventId]);
    assert.equal(after.followerCount, before.followerCount + (previous ? -1 : 1));
    await rpc(student, 'FollowedEventService', 'setFollowing', [eventId, previous]);
    assert.equal((await rpc(observer, 'EventEngagementService', 'getStats', [eventId])).followerCount, before.followerCount);
    console.log(JSON.stringify({ events: events.length, publicSchedule: 'passed', adminRosterProtected: true,
      crossSessionFollowSync: 'passed', originalFollowRestored: true,
      views: before.viewCount, followers: before.followerCount }));
  } finally {
    if (student && eventId && typeof previous === 'boolean') {
      await rpc(student, 'FollowedEventService', 'setFollowing', [eventId, previous]).catch(() => {});
    }
    for (const token of tokens) await request('/logout', {}, token).catch(() => {});
  }
}
main().catch(error => { console.error(error.message); process.exitCode = 1; });
