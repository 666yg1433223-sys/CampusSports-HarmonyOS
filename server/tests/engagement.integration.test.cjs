const test = require('node:test');
const assert = require('node:assert/strict');
const db = require('../src/db.cjs');
const { handlers } = require('../src/engagement.cjs');

test('MySQL popularity keeps stable demo totals, idempotent follows and timed views', async () => {
  const rollback = new Error('rollback-test-fixtures');
  await assert.rejects(db.transaction(async () => {
    const users = await db.query("SELECT id,role FROM user WHERE role='student' AND enabled=1 ORDER BY id LIMIT 1");
    const admin = (await db.query("SELECT id,role FROM user WHERE role='admin' AND enabled=1 ORDER BY id LIMIT 1"))[0];
    assert.ok(users[0] && admin, 'import existing demo accounts first');
    const user = users[0];
    const event = await db.query("INSERT INTO event (name,status,created_by) VALUES ('[演示]后端统计测试','ongoing',?)", [admin.id]);
    const eventId = event.insertId;
    const call = (name, args, actor = user) => handlers[name](args, actor);
    await call('EventEngagementService.seedDemoStats', [admin.id], admin);
    const before = await call('EventEngagementService.getStats', [eventId]);
    assert.equal(before.hasDemoBaseline, true);
    await call('FollowedEventService.setFollowing', [eventId, true]);
    await call('FollowedEventService.setFollowing', [eventId, true]);
    const after = await call('EventEngagementService.getStats', [eventId]);
    assert.equal(after.followerCount, before.followerCount + 1);
    assert.equal(await call('FollowedEventService.isFollowing', [eventId]), true);
    assert.ok((await call('FollowedEventService.getFollowedEvents', [])).some(row => row.id === eventId));
    const first = await call('EventEngagementService.recordView', [eventId]);
    const duplicate = await call('EventEngagementService.recordView', [eventId]);
    assert.equal(first.viewCount, before.viewCount + 1);
    assert.equal(duplicate.viewCount, first.viewCount);
    await db.query('UPDATE event_view SET last_viewed_at=last_viewed_at-31000 WHERE event_id=? AND user_id=?', [eventId, user.id]);
    const later = await call('EventEngagementService.recordView', [eventId]);
    assert.equal(later.viewCount, first.viewCount + 1);
    await call('FollowedEventService.setFollowing', [eventId, false]);
    assert.equal((await call('EventEngagementService.getStats', [eventId])).followerCount, before.followerCount);
    await assert.rejects(call('EventEngagementService.seedDemoStats', [user.id]), /管理员/);
    await assert.rejects(call('FollowedEventService.setFollowing', [eventId, 'true']), /状态/);
    throw rollback;
  }), error => error === rollback);
});
test.after(() => db.closePool());
