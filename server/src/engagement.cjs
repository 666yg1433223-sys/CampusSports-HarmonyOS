'use strict';
const { query } = require('./db.cjs');

function invalid(message) { throw Object.assign(new Error(message), { statusCode: 400 }); }
function id(value) {
  if (!Number.isSafeInteger(value) || value <= 0) invalid('赛事编号无效');
  return value;
}
function ids(values) {
  if (!Array.isArray(values) || values.length > 1000) invalid('赛事列表无效');
  return [...new Set(values.map(id))];
}
function model(row) {
  return Object.fromEntries(Object.entries(row).map(([key, value]) =>
    [key.replace(/_([a-z])/g, (_, ch) => ch.toUpperCase()), key === 'is_inter_school' ? !!value : value]));
}
function identity(row) { return JSON.stringify([String(row.id), row.name, row.host_school || '', String(row.created_by || 0)]); }
async function exists(eventId) {
  const rows = await query('SELECT * FROM `event` WHERE id=?', [id(eventId)]);
  if (!rows.length) invalid('赛事不存在或已删除');
  return rows[0];
}
async function stats(eventIds) {
  const requested = ids(eventIds);
  if (!requested.length) return [];
  const events = await query(`SELECT * FROM event WHERE id IN (${requested.map(() => '?').join(',')})`, requested);
  const baselines = await query(`SELECT * FROM event_demo_baseline WHERE event_id IN (${requested.map(() => '?').join(',')})`, requested);
  const views = await query(`SELECT v.event_id, SUM(v.view_count) AS total FROM event_view v JOIN user u ON u.id=v.user_id AND u.enabled=1 WHERE v.event_id IN (${requested.map(() => '?').join(',')}) GROUP BY v.event_id`, requested);
  const follows = await followerCounts(requested);
  return requested.flatMap(eventId => {
    const event = events.find(row => row.id === eventId);
    if (!event) return [];
    const baseline = baselines.find(row => row.event_id === eventId && row.identity === identity(event));
    return [{ eventId, viewCount: Number(views.find(row => row.event_id === eventId)?.total || 0) + Number(baseline?.view_count || 0),
      followerCount: Number(follows.find(row => row[0] === eventId)?.[1] || 0) + Number(baseline?.follower_count || 0),
      hasDemoBaseline: !!baseline }];
  });
}
async function followerCounts(eventIds) {
  const requested = ids(eventIds);
  if (!requested.length) return [];
  const rows = await query(`SELECT f.event_id,COUNT(*) AS total FROM follow_event f JOIN user u ON u.id=f.user_id AND u.enabled=1 WHERE f.event_id IN (${requested.map(() => '?').join(',')}) GROUP BY f.event_id`, requested);
  return requested.map(eventId => [eventId, Number(rows.find(row => row.event_id === eventId)?.total || 0)]);
}
const handlers = {
  'FollowedEventService.getFollowedEvents': async (_args, user) =>
    (await query('SELECT e.* FROM event e JOIN follow_event f ON f.event_id=e.id WHERE f.user_id=? ORDER BY f.created_at DESC,e.id DESC', [user.id])).map(model),
  'FollowedEventService.isFollowing': async ([eventId], user) =>
    (await query('SELECT event_id FROM follow_event WHERE event_id=? AND user_id=?', [id(eventId), user.id])).length > 0,
  'FollowedEventService.getFollowerCounts': async ([eventIds]) => followerCounts(eventIds),
  'FollowedEventService.setFollowing': async ([eventId, following], user) => {
    await exists(eventId);
    if (typeof following !== 'boolean') invalid('关注状态无效');
    if (following) {
      await query('INSERT IGNORE INTO follow_event (user_id,event_id,created_at) VALUES (?,?,?)', [user.id, eventId, Date.now()]);
    } else {
      await query('DELETE FROM follow_event WHERE user_id=? AND event_id=?', [user.id, eventId]);
    }
    return { success: true, message: following ? '已加入我关注的比赛' : '已取消关注' };
  },
  'EventEngagementService.getStats': async ([eventId]) =>
    (await stats([id(eventId)]))[0] || { eventId, viewCount: 0, followerCount: 0, hasDemoBaseline: false },
  'EventEngagementService.getStatsForEvents': async ([eventIds]) => stats(eventIds),
  'EventEngagementService.recordView': async ([eventId], user) => {
    await exists(eventId);
    const now = Date.now();
    await query(`INSERT INTO event_view (event_id,user_id,view_count,last_viewed_at) VALUES (?,?,1,?)
      ON DUPLICATE KEY UPDATE view_count=view_count+IF(last_viewed_at<=? AND last_viewed_at>?,0,1),
      last_viewed_at=IF(last_viewed_at<=? AND last_viewed_at>?,last_viewed_at,?)`,
      [eventId, user.id, now, now, now - 30000, now, now - 30000, now]);
    return (await stats([eventId]))[0];
  },
  'EventEngagementService.seedDemoStats': async ([operatorId], user) => {
    if (user.role !== 'admin' || operatorId !== user.id) {
      throw Object.assign(new Error('仅当前管理员可补充演示统计'), { statusCode: 403 });
    }
    const events = await query("SELECT * FROM event WHERE name LIKE '[演示]%' ORDER BY id");
    let created = 0;
    let skipped = 0;
    for (const event of events) {
      const key = identity(event);
      const old = await query('SELECT identity FROM event_demo_baseline WHERE event_id=?', [event.id]);
      if (old[0]?.identity === key) { skipped++; continue; }
      let hash = 2166136261;
      for (let i = 0; i < key.length; i++) hash = (hash * 31 + key.charCodeAt(i)) >>> 0;
      const boost = { ongoing: 1400, finished: 1000, closed: 700, registering: 400 }[event.status] || 0;
      const viewCount = 200 + hash % 5201 + boost + (event.is_inter_school ? 1400 : 0);
      const followerCount = Math.min(650, Math.floor(viewCount * .22), 10 + (hash >>> 8) % 350 + Math.floor(boost / 10) + (event.is_inter_school ? 120 : 0));
      await query(`INSERT INTO event_demo_baseline (event_id,identity,view_count,follower_count) VALUES (?,?,?,?)
        ON DUPLICATE KEY UPDATE identity=VALUES(identity),view_count=VALUES(view_count),follower_count=VALUES(follower_count)`, [event.id, key, viewCount, followerCount]);
      created++;
    }
    return { success: true, created, skipped, message: `已补充 ${created} 场，保留 ${skipped} 场已有演示统计；真实访问和关注继续独立计数。` };
  }
};
module.exports = { handlers };
