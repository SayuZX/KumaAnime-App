'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const {mkdtempSync, rmSync} = require('node:fs');
const {tmpdir} = require('node:os');
const {join} = require('node:path');
const {randomUUID} = require('node:crypto');
const {createServer} = require('node:http');
const {once} = require('node:events');
const {Client} = require('node:module').createRequire(require.resolve('../functions/package.json'))('faye-websocket');
const dir = mkdtempSync(join(tmpdir(), 'nova-cases-'));
process.env.NODE_ENV = 'test';
process.env.NOVA_DATABASE = join(dir, 'chat.sqlite');
process.env.GCLOUD_PROJECT = 'demo-nova-nchat';
process.env.NOVA_NCHAT_OUTBOX = '1';
const {db} = require('../functions/lib/src/core/firebase.js');
const {nchatSpace} = require('../functions/lib/src/nchat/callables.js');
const {nchatMessage} = require('../functions/lib/src/nchat/messages.js');
const {nchatBoard} = require('../functions/lib/src/nchat/board.js');
const {nchatClan} = require('./clan-api.cjs');
const {Timestamp} = require('./nova-access-common.cjs');
const {readData, commitData} = require('./nova-access.cjs');
const {mountLive} = require('./nova-live.cjs');
const {createStanding} = require('./nchat-standing.cjs');
const user = uid => db.doc(`users/${uid}`);
const claims = uid => ({uid, auth_time: 1200000000, exp: Math.floor(Date.now() / 1000) + 600, firebase: {sign_in_provider: 'password'}});
const request = (uid, action, fields) => ({auth: {uid, token: claims(uid)}, data: {owner: uid, action, ...fields}});
const denied = work => assert.rejects(work, {code: 'permission-denied'});
const invalid = work => assert.rejects(work, {code: 'invalid-argument'});
const rid = () => randomUUID().replaceAll('-', '');
const standard = {reason: 'Repeated spam', category: 'spam', severity: 'low', durationMinutes: 5, features: ['images']};
const common = {role: 'member', anonymous: false};
const notices = async uid => (await user(uid).collection('notifications').get()).docs.map(doc => doc.get('payload'));

async function fixture(targetUid, fields = {}) {
  let now = Date.now();
  const service = createStanding(() => now);
  await user(targetUid).create({...common, username: targetUid, uid: targetUid, ...fields});
  const run = (actor, action, data = {}) => service.run(request(actor, action, data));
  const act = (operation, data, actor = 'mod') => run(actor, 'moderate', {targetUid, operation, requestId: rid(), reason: 'Repeated spam', ...data});
  const list = async (queue, actor = 'mod', page) => (await run(actor, 'work', {queue, targetUid, ...page})).rows;
  return {service, run, act, list, get: () => run(targetUid, 'get'), dossier: () => run('mod', 'dossier', {targetUid}),
    advance: ms => { now += ms; }};
}

test.before(async () => {
  for (const [uid, fields] of Object.entries({mod: {role: 'moderator'}, second: {permissions: ['Moderator']},
    admin: {role: 'administrator'}, chief: {permissions: ['owner']}, member: {badges: ['moderator'], badge: 'ADMIN'},
    reporter: {}, third: {role: 'moderator'}})) await user(uid).create({uid, ...common, ...fields});
});
test.after(async () => { await db.terminate(); rmSync(dir, {recursive: true, force: true}); });

test('privileges are server-owned; cosmetic badges, self-action, overreach, private records and invalid masks fail', async () => {
  const {run, act, dossier} = await fixture('private', {displayName: 'Nova Reader', email: 'hidden@example.test'});
  for (const [action, data] of [['dashboard'], ['users', {query: 'private'}], ['dossier', {targetUid: 'private'}],
    ['work', {queue: 'pending'}], ['posts', {targetUid: 'private'}]]) await denied(run('member', action, data));
  for (const field of ['role', 'permissions', 'standingRestrictions', 'standingRevision']) {
    await denied(commitData(db, claims('member'), {writes: [{op: 'update', path: 'users/member', data: {[field]: ['moderator']}}]}));
  }
  await denied(act('warning', {}, 'member'));
  await denied(act('warning', {owner: 'mod'}, 'member'));
  await denied(run('mod', 'inspect', {targetUid: 'mod'}));
  for (const targetUid of ['mod', 'admin', 'chief', 'second']) {
    await denied(act('warning', {targetUid}));
    await denied(act('resetName', {targetUid}));
    await denied(act('requestSuspension', {targetUid}));
  }
  for (const patch of [{reason: '\u200b '}, {level: 'suspended'}, {operation: 'ban'}, {durationMinutes: 0},
    {durationMinutes: 10081}, {durationMinutes: 10}, {category: 'bad'}, {severity: 'critical'}, {role: 'owner'},
    {features: ['nchat']}, {features: ['friends', 'friends']}, {source: {text: 'forged'}}, {evidence: 'x'.repeat(1001)}]) {
    await invalid(act('violation', {...standard, ...patch}));
  }
  await invalid(act('restriction', {features: [], durationMinutes: 5}));
  await invalid(act('warning', {requestId: '../id'}));
  for (const path of ['nchat_meta/moderation', 'nchat_suspensions', 'nchat_moderation_requests', 'reports', 'audit_logs']) {
    await denied(readData(db, claims('member'), {path}));
  }
  const {user: profile} = await dossier();
  assert.equal(profile.canAct, true);
  assert.equal(profile.email, undefined);
  for (const query of ['private', '@private', 'Nova Rea']) {
    assert.deepEqual((await run('second', 'users', {query})).rows, [profile]);
  }
  assert.equal((await run('mod', 'dossier', {targetUid: 'chief'})).user.canAct, false);
  assert.deepEqual(await notices('private'), []);
});

test('six duration boundaries use server milliseconds; overlapping feature unions preserve independent expiry', async () => {
  const {act, list, advance, get, run, service} = await fixture('bounds');
  const before = (await run('mod', 'dashboard')).counts;
  const lengths = [5, 60, 360, 1440, 4320, 10080];
  const masks = ['images', 'images', 'profile', 'community', 'messages', 'stickers'];
  for (const [index, durationMinutes] of lengths.entries()) {
    await act('restriction', {durationMinutes, features: [masks[index]]});
  }
  assert.equal((await run('mod', 'dashboard')).counts.restrictions, before.restrictions + 6);
  assert.equal((await list('restrictions')).length, 6);
  let at = 0;
  for (const [index, end] of lengths.entries()) {
    advance((end - at) * 60000 - 1);
    assert.deepEqual(new Set((await get()).restricted), new Set(masks.slice(index)));
    advance(1);
    assert.equal((await run('mod', 'dashboard')).counts.restrictions, before.restrictions + 5 - index);
    await service.expire();
    const snapshot = await get();
    assert.deepEqual(new Set(snapshot.restricted), new Set(masks.slice(index + 1)));
    assert.equal(snapshot.standing, end < 10080 ? 'very_limited' : 'all_good');
    assert.equal(snapshot.violations.filter(row => row.status === 'expired').length, index + 1);
    at = end;
  }
  assert.equal((await notices('bounds')).length, 12);
});

test('idempotent warnings and moderator notes are audited; no staff-only information in owner or reporter projections', async () => {
  const {act, get, list, dossier, run} = await fixture('notes');
  const requestId = rid();
  const warning = () => act('warning', {requestId, evidence: 'staff-only proof'});
  const [one, replay] = await Promise.all([warning(), warning()]);
  assert.deepEqual(one, replay);
  await assert.rejects(act('warning', {requestId, reason: 'changed'}), {code: 'already-exists'});
  const note = await act('note', {reason: 'staff-only comment'});
  const state = await get();
  assert.equal(state.standing, 'limited');
  assert.deepEqual(state.restricted, []);
  assert.equal((await list('restrictions')).length, 0);
  const inbox = await notices('notes');
  assert.equal(inbox.length, 2);
  assert.doesNotMatch(JSON.stringify([inbox, state]), /actorUid|staff-only|source|evidence/);
  assert.deepEqual(inbox.find(row => row.caseId === one.id), {operation: 'warning', caseId: one.id, violationId: one.id,
    reason: standard.reason, durationMinutes: '1440', status: 'limited'});
  assert.equal((await dossier()).violations[0].evidence, 'staff-only proof');
  assert.deepEqual((await list('notes')).map(row => [row.id, row.reason]), [[note.id, 'staff-only comment']]);
  await denied(run('second', 'revoke', {id: one.id, reason: 'not assigned'}));
  await run('mod', 'revoke', {id: one.id, reason: 'Duplicate warning'});
  assert.equal((await get()).standing, 'all_good');
  const history = await list('history');
  assert.deepEqual(history.map(row => row.operation).sort(), ['note', 'revoke', 'warning']);
  assert.equal(new Set(history.map(row => row.eventId)).size, 3);
  assert.ok(history.every(row => row.id && row.reason && row.actorUid === 'mod'));
});

test('private report → exclusive claim → violation → independent appeal; only the reported excerpt is retained', async () => {
  const uid = 'reported';
  const {act, run, list, get, dossier} = await fixture(uid);
  const room = db.doc('chats/reported_reporter');
  await room.create({kind: 'direct', participants: [uid, 'reporter']});
  const msg = room.collection('messages').doc('flagged');
  await msg.create({senderId: uid, type: 'text', text: 'flagged excerpt', replyText: 'other private text', createdAt: Timestamp.now()});
  await room.collection('messages').doc('next').create({senderId: uid, text: 'other private text'});
  await nchatSpace.run(request('reporter', 'report', {id: room.id, msgId: msg.id, reason: 'Unwanted spam'}));
  await msg.update({text: 'edited after report'});
  await denied(readData(db, claims('mod'), {path: msg.path}));
  await denied(act('violation', {...standard, roomId: room.id, messageId: msg.id}));
  const [row] = await list('pending');
  assert.equal(row.source.text, 'flagged excerpt');
  assert.doesNotMatch(JSON.stringify(row), /other private text|edited after report|reporterId/);
  const decision = (actor, decision) => run(actor, 'decide', {id: row.id, decision, reason: 'Checking original'});
  await denied(act('violation', {...standard, reportId: row.id}));
  const outcomes = await Promise.allSettled([decision('mod', 'claim'), decision('second', 'claim')]);
  assert.equal(outcomes.filter(value => value.status === 'fulfilled').length, 1);
  const [assigned] = await list('under_review');
  const actor = assigned.assignedTo;
  const reviewer = actor === 'mod' ? 'second' : 'mod';
  assert.equal((await list('mine', actor))[0].canDecide, true);
  assert.equal((await list('mine', reviewer)).length, 0);
  await denied(decision(reviewer, 'dismiss'));
  await denied(act('violation', {...standard, reportId: row.id, targetUid: 'member'}, actor));
  const {id} = await act('violation', {...standard, severity: 'high', reportId: row.id}, actor);
  assert.equal((await list('resolved'))[0].id, row.id);
  assert.equal((await dossier()).violations[0].source.text, 'flagged excerpt');
  assert.equal((await get()).standing, 'at_risk');
  await run(uid, 'appeal', {id, text: 'Please review'});
  assert.equal((await list('appeals', actor))[0].canReview, false);
  await denied(run(actor, 'revoke', {id, reason: 'Own appeal'}));
  const approve = who => run(who, 'review', {id, decision: 'approved', reason: 'Wrong context'});
  await denied(approve(actor));
  await approve(reviewer);
  const result = await get();
  assert.deepEqual(result.restricted, []);
  assert.equal(result.violations[0].appeal.status, 'approved');
  assert.doesNotMatch(JSON.stringify([result, await notices(uid), await notices('reporter')]), /flagged excerpt|Checking original|actorUid|reviewedBy/);
});

test('message actions retain server evidence, escalate to administrators, paginate tied timestamps and prevent staff role bypasses', async () => {
  const targetUid = 'roomMember';
  const {act, run, list, dossier} = await fixture(targetUid);
  const roomId = 'publicRoom', messageId = 'example';
  const room = db.doc(`chats/${roomId}`);
  await room.create({kind: 'group', participants: ['mod', 'admin', targetUid], ownerId: 'mod', visibility: 'private'});
  const at = Timestamp.now();
  const post = room.collection('messages').doc(messageId);
  await post.create({senderId: targetUid, text: 'Original', type: 'text', createdAt: at});
  const target = {messageId, roomId};
  await act('violation', {...standard, ...target, severity: 'medium'});
  await post.update({text: 'Edited'});
  const result = await dossier();
  assert.equal(result.standing, 'very_limited');
  assert.equal(result.violations[0].source.text, 'Original');
  const {id} = await act('escalateReport', target);
  assert.equal((await list('escalated'))[0].source.text, 'Edited');
  const decide = (uid, decision) => run(uid, 'decide', {id, reason: 'Investigation', decision});
  await denied(decide('second', 'claim'));
  await decide('admin', 'claim');
  await decide('admin', 'dismiss');
  assert.equal((await list('dismissed'))[0].id, id);
  const created = await act('createCase', target);
  await run('second', 'decide', {...created, decision: 'claim', reason: 'Opened'});
  await run('second', 'decide', {...created, decision: 'escalate', reason: 'Serious'});
  assert.equal((await list('escalated', 'admin'))[0].canClaim, true);
  const writes = db.batch();
  for (let i = 0; i < 27; i++) writes.create(db.collection('reports').doc(),
    {status: 'pending', type: 'member', target: targetUid, reporterId: 'reporter', reason: 'Spam', createdAt: at});
  await writes.commit();
  const first = await run('mod', 'work', {queue: 'pending', targetUid});
  const next = await list('pending', 'mod', {cursor: first.next});
  assert.equal(new Set([...first.rows, ...next].map(item => item.id)).size, 27);
  const remove = reason => nchatMessage.run(request('mod', 'delete', {id: roomId, ids: [messageId], reason}));
  await invalid(remove(''));
  await denied(nchatSpace.run(request('mod', 'kick', {id: roomId, target: 'admin', reason: 'Out of scope'})));
  await room.collection('board').doc('post').create({uid: 'admin', kind: 'post', body: 'admin', createdAt: at});
  await denied(nchatBoard.run(request('mod', 'remove', {id: roomId, postId: 'post', reason: 'Out of scope'})));
  await post.update({senderId: 'admin'});
  await denied(remove('Out of scope'));
  await post.update({senderId: targetUid});
  await remove('Spam');
  assert.equal((await post.get()).exists, false);
  assert.equal((await list('history')).some(row => row.operation === 'deleteEveryone' && row.reason === 'Spam'), true);
});

test('only independent administrators approve suspensions; permanent bans survive time and remain appealable', async () => {
  const {act, run, get, advance, list} = await fixture('suspended');
  const request = await act('requestSuspension', {evidence: 'Spam ring'});
  const resolve = (actor, decision, fields = request) => run(actor, 'suspension', {...fields, reason: 'Confirmed', decision});
  assert.equal((await list('suspensions', 'admin'))[0].id, request.id);
  assert.equal((await get()).standing, 'all_good');
  await denied(resolve('mod', 'ban'));
  await denied(resolve('second', 'ban'));
  await resolve('admin', 'suspend');
  await resolve('admin', 'suspend');
  const timed = await get();
  assert.equal(timed.standing, 'suspended');
  assert.equal(timed.violations[0].expiresAt - timed.violations[0].createdAt, 604800000);
  advance(604800000);
  assert.equal((await get()).standing, 'all_good');
  await resolve('admin', 'reject', await act('requestSuspension'));
  const again = await act('requestSuspension');
  await resolve('admin', 'ban', again);
  await assert.rejects(resolve('admin', 'reject', again), {code: 'failed-precondition'});
  advance(8640000000);
  assert.equal((await get()).standing, 'suspended');
  await run('suspended', 'appeal', {...again, text: 'This is a mistake'});
  for (const actor of ['mod', 'admin', 'second']) await denied(run(actor, 'review', {...again, decision: 'approved', reason: 'Not allowed'}));
  await run('chief', 'review', {...again, decision: 'approved', reason: 'Reconsidered'});
  assert.equal((await get()).standing, 'all_good');
});

test('legacy reports, old admin issuers and global moderation in clan actions stay subject to policy', async () => {
  const {run, list} = await fixture('imported');
  const legacy = {type: 'member', target: 'imported', reporterId: 'reporter', reason: 'Legacy', createdAt: Timestamp.now()};
  await db.doc('reports/legacy').create(legacy);
  await db.doc('reports/nonchat').create({...legacy, type: 'anime_metadata_correction'});
  await db.doc('nchat_checkpoints/moderation_v1').delete();
  const id = 'a'.repeat(64);
  await db.doc(`nchat_violations/${id}`).create({id, uid: 'imported', level: 'limited', status: 'active', reason: 'Old sanction',
    createdAt: Date.now(), expiresAt: Date.now() + 300000, endedAt: null, appeal: null});
  await db.collection('audit_logs').doc().create({category: 'standing', subjectUid: 'imported', action: 'issue', actorUid: 'admin',
    refPath: `nchat_violations/${id}`, at: Timestamp.now()});
  assert.deepEqual((await list('pending')).map(row => row.id), ['legacy']);
  assert.equal((await list('restrictions'))[0].actorUid, 'admin');
  await assert.rejects(run('mod', 'decide', {id: 'nonchat', decision: 'claim', reason: 'Wrong type'}), {code: 'not-found'});
  await run('imported', 'appeal', {id, text: 'Please review'});
  await denied(run('admin', 'review', {id, decision: 'approved', reason: 'Own appeal'}));
  const clanId = 'modclan';
  const clan = db.doc(`clans/${clanId}`);
  await clan.create({name: 'Nova', tag: 'NVA', leaderUid: 'chief', chatId: 'modroom', memberCount: 1});
  const close = reason => nchatClan.run(request('mod', 'clan.disband', {clanId, reason}));
  await denied(close('Protected'));
  await clan.update({leaderUid: 'imported'});
  await invalid(close(''));
  await close('Disruptive clan');
  assert.equal((await clan.get()).exists, false);
  assert.ok((await list('history')).some(row => row.operation === 'clan.disband' && row.reason === 'Disruptive clan'));
});

test('real WebSocket updates only expose revision to staff and standing to the owner; demotion immediately closes the grant', async t => {
  const {act} = await fixture('live');
  const http = createServer();
  const release = mountLive(http, db, async req => claims(req.headers.authorization),
    error => ({error: {code: error.code}}), () => true, 'active');
  t.after(() => { release(); http.close(); });
  http.listen(0, '127.0.0.1');
  await once(http, 'listening');
  const open = async (uid, path) => {
    const ws = new Client(`ws://127.0.0.1:${http.address().port}/v2/live`, null, {headers: {Authorization: uid}});
    const frame = () => once(ws, 'message', {signal: AbortSignal.timeout(2000)}).then(([event]) => JSON.parse(event.data));
    await once(ws, 'open');
    const first = frame();
    ws.send(JSON.stringify({id: 1, watch: {path}}));
    return {first: await first, frame};
  };
  const staff = await open('third', 'nchat_meta/moderation');
  const member = await open('live', 'users/live');
  assert.deepEqual(Object.keys(staff.first.result.docs[0].data), ['revision']);
  assert.equal(member.first.result.docs[0].data.standing, undefined);
  const changes = Promise.all([staff.frame(), member.frame()]);
  await act('timeout', {durationMinutes: 5});
  const [revision, profile] = await changes;
  assert.ok(revision.result.docs[0].data.revision > staff.first.result.docs[0].data.revision);
  assert.equal(profile.result.docs[0].data.standing, 'very_limited');
  assert.deepEqual(profile.result.docs[0].data.standingRestrictions, ['messages', 'calls', 'rooms', 'together']);
  const lost = staff.frame();
  await user('third').update({role: 'member'});
  assert.equal((await lost).error.code, 'permission-denied');
});
