'use strict';
const fs = require('node:fs');
const path = require('node:path');
const ts = require('typescript');
const { load } = require('./loader.cjs');
const { query } = require('./db.cjs');
const policies = new Map();
function allow(service, methods, roles = ['student', 'teacher', 'admin']) {
  for (const method of methods.split(' ')) { policies.set(`${service}.${method}`, { service, method, roles }); }
}
allow('EventService', 'getEventList getEventDetail getOngoingEvents getItemsByEvent getVenues');
allow('EventService', 'createEvent createEventWithItems updateEvent saveEventItems updateEventStatus deleteEvent', ['admin']);
allow('RegistrationService', 'registerIndividual createTeam joinTeam', ['student']);
allow('RegistrationService', 'getMyRegistrations getMyRegistrationItems getMyScheduledMatches getTeamsForItem getItemRegisterState');
allow('RegistrationService', 'getEventsForAdmin getRegistrationsByEvent getRosterItems getAuditRestrictionMessage', ['teacher', 'admin']);
allow('RegistrationService', 'auditRegistration batchAuditRegistrations', ['admin']);
allow('ScheduleService', 'getScheduleByEvent getScheduleByEventItem getScheduleById getTeamsByEventItem');
allow('ScheduleService', 'updateScheduleTeams updateScheduleStatus generateAndSaveSchedule generateAndSaveScheduleByEventItem deleteSchedulesByEvent deleteSchedulesByEventItem', ['admin']);
allow('ResultService', 'getResultBySchedule getMatchResultsByEvent getMatchResultsByEventItem getEventRanking getEventItemRanking getFinishedEventRankings getFinishedEventItemRankings hasRecordedDownstreamResults hasRecordedDownstreamResultsByEventItem');
allow('ResultService', 'recordMatchResult updateMatchResult', ['teacher', 'admin']);
allow('ResultService', 'deleteResultsByEvent deleteResultsByEventItem', ['admin']);
allow('VenueService', 'getVenues getEventTimeSlots');
allow('VenueService', 'saveVenue deleteVenue saveEventTimeSlot deleteEventTimeSlot deleteEventTimeSlotsByEvent', ['admin']);
allow('AnnouncementService', 'getAnnouncementsByEvent');
allow('AnnouncementService', 'createAnnouncement updateAnnouncement deleteAnnouncement setAnnouncementTop', ['admin']);
allow('UserService', 'getCurrentProfile updateCurrentProfile changePassword');
allow('UserService', 'createUser batchCreateUsers findAllUsers setUserEnabled', ['admin']);
allow('StatsService', 'getEventOptions getEventStatusOverview getEventDetailStat getItemDistribution getClassDistribution', ['teacher', 'admin']);
allow('OperationLogService', 'getLogs', ['admin']);
allow('SoloDuelRegistrationService', 'register', ['student']);
allow('FollowedEventService', 'getFollowedEvents isFollowing getFollowerCounts setFollowing');
allow('EventEngagementService', 'getStats getStatsForEvents recordView');
allow('EventEngagementService', 'seedDemoStats', ['admin']);
class ApiError extends Error { constructor(message, status = 400) { super(message); this.status = status; } }
const identityParams = new Map([
  ['RegistrationService.registerIndividual', 1], ['RegistrationService.createTeam', 1],
  ['RegistrationService.joinTeam', 1], ['RegistrationService.getMyRegistrations', 0],
  ['RegistrationService.getMyRegistrationItems', 0], ['RegistrationService.getMyScheduledMatches', 0],
  ['RegistrationService.getTeamsForItem', 1], ['RegistrationService.getItemRegisterState', 1],
  ['SoloDuelRegistrationService.register', 1], ['EventEngagementService.seedDemoStats', 0]
]);
const sourceRoot = path.resolve(__dirname, '../../entry/src/main/ets');
const signatures = new Map();
function parameters(policy) {
  const key = `${policy.service}.${policy.method}`;
  if (!signatures.has(key)) {
    const filename = path.join(sourceRoot, 'service', policy.service + '.ets');
    const source = ts.createSourceFile(filename, fs.readFileSync(filename, 'utf8'), ts.ScriptTarget.Latest, true, ts.ScriptKind.TS);
    const cls = source.statements.find(node => ts.isClassDeclaration(node) && node.name.text === policy.service);
    const method = cls.members.find(node => ts.isMethodDeclaration(node) && node.name.getText(source) === policy.method);
    if (!method || method.parameters[0]?.name.getText(source) !== 'context') { throw new Error('RPC source contract missing: ' + key); }
    signatures.set(key, method.parameters.slice(1));
  }
  return signatures.get(key);
}
function validateJson(value, depth = 0) {
  if (depth > 12) { throw new ApiError('参数嵌套过深'); }
  if (value === null || typeof value === 'boolean') { return; }
  if (typeof value === 'number') { if (!Number.isFinite(value) || Math.abs(value) > Number.MAX_SAFE_INTEGER) { throw new ApiError('数字参数无效'); } return; }
  if (typeof value === 'string') { if (value.length > 100000) { throw new ApiError('文本过长'); } return; }
  if (Array.isArray(value)) { if (value.length > 2000) { throw new ApiError('批次过大'); } value.forEach(item => validateJson(item, depth + 1)); return; }
  if (typeof value !== 'object') { throw new ApiError('参数格式错误'); }
  for (const [key, item] of Object.entries(value)) {
    if (['__proto__', 'constructor', 'prototype'].includes(key)) { throw new ApiError('参数字段无效'); }
    validateJson(item, depth + 1);
  }
}
function validateType(value, node) {
  if (!node) { return true; }
  if (node.kind === ts.SyntaxKind.NumberKeyword) { return typeof value === 'number' && Number.isFinite(value); }
  if (node.kind === ts.SyntaxKind.StringKeyword) { return typeof value === 'string'; }
  if (node.kind === ts.SyntaxKind.BooleanKeyword) { return typeof value === 'boolean'; }
  if (ts.isLiteralTypeNode(node) && node.literal.kind === ts.SyntaxKind.NullKeyword) { return value === null; }
  if (ts.isUnionTypeNode(node)) { return node.types.some(type => validateType(value, type)); }
  if (ts.isArrayTypeNode(node)) { return Array.isArray(value) && value.every(item => validateType(item, node.elementType)); }
  if (ts.isTypeReferenceNode(node) && node.typeName.getText() === 'Array') { return Array.isArray(value) && value.every(item => validateType(item, node.typeArguments[0])); }
  return value !== null && typeof value === 'object' && !Array.isArray(value);
}
function prepareArgs(policy, args, user) {
  const key = `${policy.service}.${policy.method}`;
  const params = parameters(policy);
  const required = params.filter(param => !param.initializer && !param.questionToken).length;
  if (args.length < required || args.length > params.length) { throw new ApiError('参数数量错误'); }
  args.forEach((value, index) => { if (!validateType(value, params[index].type)) { throw new ApiError('参数类型错误'); } });
  if (identityParams.has(key) && args[identityParams.get(key)] !== user.id) { throw new ApiError('只能操作当前登录账号的数据', 403); }
  // Hydrate only declared model properties so defaults survive transport without
  // letting arbitrary client properties alter server objects.
  const models = new Set(['Event', 'EventItem', 'Venue', 'EventTimeSlot', 'EventAnnouncement']);
  function hydrate(value, node) {
    if (ts.isTypeReferenceNode(node) && node.typeName.getText() === 'Array') { return value.map(item => hydrate(item, node.typeArguments[0])); }
    if (ts.isArrayTypeNode(node)) { return value.map(item => hydrate(item, node.elementType)); }
    const name = ts.isTypeReferenceNode(node) ? node.typeName.getText() : '';
    if (!models.has(name)) { return value; }
    const Model = load('model/' + name)[name]; const instance = new Model();
    for (const property of Object.keys(instance)) {
      if (!Object.hasOwn(value, property)) { continue; }
      if (instance[property] !== null && typeof value[property] !== typeof instance[property]) { throw new ApiError('实体字段类型错误'); }
      instance[property] = value[property];
    }
    return instance;
  }
  return args.map((value, index) => hydrate(value, params[index].type));
}
async function dispatchRpc(body, user) {
  if (!user?.enabled) { throw new ApiError('请先登录', 401); }
  if (!body || typeof body.service !== 'string' || typeof body.method !== 'string' || !Array.isArray(body.args)) { throw new ApiError('请求格式错误'); }
  const key = `${body.service}.${body.method}`; const policy = policies.get(key);
  if (!policy) { throw new ApiError('接口不存在', 404); }
  if (!policy.roles.includes(user.role)) { throw new ApiError('当前账号没有此操作权限', 403); }
  validateJson(body.args);
  const args = prepareArgs(policy, body.args, user);
  if (policy.service === 'EventService' && ['createEvent', 'createEventWithItems'].includes(policy.method)) { args[0].createdBy = user.id; }
  if (key === 'EventService.updateEvent') {
    const existing = await query('SELECT created_by FROM event WHERE id = ?', [args[0].id]);
    if (!existing.length) { throw new ApiError('赛事不存在', 404); }
    args[0].createdBy = Number(existing[0].created_by);
  }
  if (['FollowedEventService', 'EventEngagementService'].includes(policy.service)) {
    const handler = require('./engagement.cjs').handlers[key];
    if (!handler) { throw new ApiError('接口尚未就绪', 503); }
    return handler(args, user);
  }
  const Service = load('service/' + policy.service)[policy.service];
  const result = await Service[policy.method]({}, ...args);
  if (key === 'EventService.deleteEvent' && result === true) {
    for (const table of ['follow_event', 'event_view', 'event_demo_baseline']) { await query(`DELETE FROM ${table} WHERE event_id = ?`, [args[0]]); }
  }
  if (key === 'UserService.changePassword' && result?.success) { await query('DELETE FROM api_session WHERE user_id = ?', [user.id]); }
  if (key === 'UserService.setUserEnabled' && args[1] === false && result?.success) { await query('DELETE FROM api_session WHERE user_id = ?', [args[0]]); }
  return result;
}
function sanitize(value) {
  if (value instanceof Map) { return [...value.entries()].map(sanitize); }
  if (Array.isArray(value)) { return value.map(sanitize); }
  if (value && typeof value === 'object') { return Object.fromEntries(Object.entries(value).map(([key, item]) => [key, /password|token_hash/i.test(key) ? '' : sanitize(item)])); }
  return value === undefined ? null : value;
}
module.exports = { policies, parameters, prepareArgs, dispatchRpc, sanitize, ApiError };
