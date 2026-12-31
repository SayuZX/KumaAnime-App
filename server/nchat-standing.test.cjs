'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const {mkdtempSync, rmSync} = require('node:fs');
const {join} = require('node:path');
const {tmpdir} = require('node:os');
const root = mkdtempSync(join(tmpdir(), 'nova-standing-'));
process.env.NOVA_DATABASE = join(root, 'gateway.sqlite');
process.env.NODE_ENV = 'test';
process.env.GCLOUD_PROJECT = 'demo-nova-nchat';
process.env.FIRESTORE_EMULATOR_HOST = '127.0.0.1:1';
process.env.NOVA_NCHAT_OUTBOX = '1';
const {db} = require('../functions/lib/src/core/firebase.js');
const {nchatMessage} = require('../functions/lib/src/nchat/messages.js');
const {nchatSpace} = require('../functions/lib/src/nchat/callables.js');
const {nchatBoard} = require('../functions/lib/src/nchat/board.js');
const {nchatClan} = require('./clan-api.cjs');
const {createStanding} = require('./nchat-standing.cjs');
const {checkNChatSession} = require('./nchat-security.cjs');
const {createCallRooms} = require('./call-rooms.cjs');
const {createLocations} = require('./nchat-location.cjs');
const {readData, commitData} = require('./nova-access.cjs');
const {registry} = require('./media/registry.cjs');
const {access} = require('./media/access.cjs');
const {contentService} = require('./content_engine/index.cjs');
const {openStore} = require('./nova-store.cjs');
const {search} = require('./nchat-search.cjs');

const token = (uid, sessionKey = 'phone') => ({uid, sessionKey, auth_time: 123456, firebase: {sign_in_provider: 'password'}});
const request = (uid, action, data = {}, claims = token(uid)) => ({auth: {uid, token: claims}, data: {owner: uid, action, ...data}});
const denied = promise => assert.rejects(promise, {code: 'permission-denied'});
const invalid = promise => assert.rejects(promise, {code: 'invalid-argument'});
const conflict = promise => assert.rejects(promise, {code: 'already-exists'});
const profile = uid => db.doc(`users/${uid}`);
const read = (uid, path) => readData(db, token(uid), {path});
const write = (uid, path, data, op = 'update') => commitData(db, token(uid), {writes: [{path, op, data}]});
const inbox = uid => profile(uid).collection('notifications');
const audits = async uid => (await db.collection('audit_logs').where('subjectUid', '==', uid).orderBy('at').get()).docs.map(doc => doc.data());
const anchor = 1800000000000;
let sequence = 0;
const nonce = () => (++sequence).toString(16).padStart(32, '0');

async function fixture(uid, extra = {}, start = anchor) {
  let clock = start;
  const service = createStanding(() => clock);
  await profile(uid).create({uid, role: 'member', anonymous: false, ...extra});
  const run = (actor, action, fields) => service.run(request(actor, action, fields));
  const issue = (level, durationMinutes = 5, requestId = nonce()) => run('admin', 'issue', {
    targetUid: uid, requestId, durationMinutes, level, reason: 'Private moderation record',
  });
  const get = () => run(uid, 'get');
  const advance = millis => { clock += millis; };
  return {run, issue, get, service, advance};
}

test.before(async () => {
  await profile('admin').create({role: 'administrator'});
  await profile('reviewer').create({role: 'administrator'});
  await profile('delegated').create({role: 'member', permissions: ['developer']});
  await profile('mod').create({role: 'moderator'});
  await profile('peer').create({role: 'member'});
  await profile('blockedStaff').create({role: 'founder', standing: 'suspended'});
});
test.after(async () => { await db.terminate(); rmSync(root, {recursive: true, force: true}); });

test('only current admins may choose an arbitrary penalty; no anonymous, forged owner, invalid data or public/history access', async () => {
  const uid = 'private';
  const {issue, run, get, service} = await fixture(uid);
  assert.deepEqual(await get(), {standing: 'all_good', restricted: [], serverTimeMs: anchor, violations: []});
  const fields = {targetUid: uid, level: 'limited', durationMinutes: 1, reason: 'reason', requestId: nonce()};
  await denied(run('mod', 'issue', fields));
  assert.deepEqual(await run('mod', 'inspect', {targetUid: uid}), await get());
  for (const user of ['peer', 'blockedStaff']) {
    await denied(run(user, 'issue', fields));
    await denied(run(user, 'inspect', {targetUid: uid}));
    await denied(run(user, 'queue'));
  }
  await denied(run(uid, 'get', {owner: 'peer'}));
  await denied(service.run(request(uid, 'get', {}, token('peer'))));
  await denied(service.run(request('admin', 'issue', fields, {...token('admin'), firebase: {sign_in_provider: 'anonymous'}})));
  await denied(run('admin', 'issue', {...fields, targetUid: 'admin'}));
  await invalid(run(uid, 'get', {targetUid: 'peer'}));
  for (const bad of [{targetUid: '../peer'}, {reason: '  '}, {durationMinutes: 1.2}, {requestId: 'BAD'}, {level: 'all_good'},
    {durationMinutes: 0}, {durationMinutes: -1}, {durationMinutes: 5256001}, {expiresAt: anchor}, {reason: 'a'.repeat(1001)}]) {
    await invalid(run('admin', 'issue', {...fields, ...bad}));
  }
  await assert.rejects(run('admin', 'inspect', {targetUid: 'unknown'}), {code: 'not-found', message: 'user_missing'});
  assert.deepEqual(await audits(uid), []);
  const {id} = await issue('limited');
  for (const path of ['audit_logs', 'nchat_standing_due/private', 'nchat_violations', `nchat_violations/${id}`]) {
    await denied(read(uid, path));
    await denied(read('admin', path));
    await denied(write(uid, path.includes('/') ? path : `${path}/forged`, {status: 'revoked'}));
  }
  for (const field of ['standing', 'standingRevision', 'standingUntilMs']) await denied(write(uid, `users/${uid}`, {[field]: 0}));
  const peerView = (await read('peer', `users/${uid}`)).docs[0].data;
  for (const field of ['standing', 'standingRevision', 'standingUntilMs']) assert.equal(field in peerView, false);
  await denied(read('peer', inbox(uid).path));
  await denied(run('peer', 'appeal', {id, text: 'not mine'}));
  await denied(run('peer', 'revoke', {id, reason: 'not staff'}));
  await denied(run('peer', 'review', {id, decision: 'approved', reason: 'not staff'}));
  const inspect = () => run('delegated', 'inspect', {targetUid: uid});
  assert.deepEqual(await inspect(), await get());
  await profile('delegated').update({permissions: []});
  await denied(inspect());
  await profile('delegated').update({permissions: ['developer']});
});

test('overlapping sanctions retain the highest active level, restore on read and worker, and audit each transition once', async () => {
  const uid = 'overlap';
  const {issue, get, service, advance, run} = await fixture(uid);
  const key = nonce();
  const [one, replay] = await Promise.all([issue('limited', 6, key), issue('limited', 6, key)]);
  assert.deepEqual(replay, one);
  await conflict(issue('at_risk', 6, key));
  await conflict(run('admin', 'issue', {targetUid: 'peer', requestId: key, level: 'limited', durationMinutes: 6, reason: 'Private moderation record'}));
  await issue('at_risk', 2);
  await issue('very_limited', 4);
  const first = await get();
  assert.equal(first.standing, 'at_risk');
  assert.deepEqual(first.restricted, ['watch', 'media', 'calls', 'spaces', 'messages']);
  assert.equal(first.violations.length, 3);
  const row = await profile(uid).get();
  assert.equal(row.get('standingRevision'), 3);
  assert.equal(row.get('standingUntilMs'), anchor + 360000);
  const sibling = openStore(process.env.NOVA_DATABASE);
  try {
    advance(120000);
    const next = await get();
    assert.equal(next.standing, 'very_limited');
    const ended = next.violations.find(v => v.level === 'at_risk');
    assert.equal(ended.status, 'expired');
    assert.equal(ended.endedAt, anchor + 120000);
    assert.equal((await sibling.doc(`users/${uid}`).get()).get('standing'), 'very_limited');
    advance(120000);
    await Promise.all([service.expire(), service.expire()]);
    assert.equal((await sibling.doc(`users/${uid}`).get()).get('standing'), 'limited');
    advance(120000);
    await service.expire();
    assert.equal((await sibling.doc(`users/${uid}`).get()).get('standing'), 'all_good');
    assert.equal((await sibling.doc(`nchat_standing_due/${uid}`).get()).exists, false);
    assert.equal((await sibling.collection('nchat_violations').where('uid', '==', uid).get()).size, 3);
  } finally { await sibling.terminate(); }
  assert.deepEqual(await issue('limited', 6, key), one);
  assert.equal((await get()).standing, 'all_good');
  assert.equal((await inbox(uid).get()).size, 6);
  const events = await audits(uid);
  assert.deepEqual(events.map(e => [e.action, e.actorUid, e.toStatus]), [
    ['issue', 'admin', 'limited'], ['issue', 'admin', 'at_risk'], ['issue', 'admin', 'at_risk'],
    ['expire', null, 'very_limited'], ['expire', null, 'limited'], ['expire', null, 'all_good'],
  ]);
});

test('suspended accounts can appeal, read private updates and recover; retries and competing decisions do not duplicate activity', async () => {
  const uid = 'appeal';
  const {issue, get, advance, service, run} = await fixture(uid);
  const {id} = await issue('suspended', 0);
  assert.equal((await profile(uid).get()).get('standingUntilMs'), null);
  advance(200 * 86400000);
  await service.expire();
  const state = await get();
  assert.equal(state.standing, 'suspended');
  assert.deepEqual(state.restricted, ['watch', 'media', 'calls', 'spaces', 'messages', 'nchat']);
  const notices = (await read(uid, inbox(uid).path)).docs;
  assert.deepEqual(notices.map(n => n.data.payload), [{status: 'suspended', caseId: id, violationId: id,
    operation: 'issue', reason: 'Private moderation record', durationMinutes: '0'}]);
  assert.equal(notices[0].data.kind, 'standing');
  assert.doesNotMatch(JSON.stringify(notices), /actorUid|admin/);
  await write(uid, notices[0].path, {read: true});
  const appeal = text => run(uid, 'appeal', {id, text});
  await invalid(appeal(' '));
  await Promise.all([appeal('Please reconsider'), appeal('Please reconsider')]);
  await conflict(appeal('Different appeal'));
  assert.equal((await run('admin', 'queue')).violations.some(v => v.id === id), false);
  await denied(run('admin', 'review', {id, decision: 'approved', reason: 'My case'}));
  const pending = (await run('reviewer', 'queue')).violations.find(v => v.id === id);
  assert.deepEqual(pending.appeal, {status: 'pending', submittedAt: anchor + 200 * 86400000,
    text: 'Please reconsider', reviewedAt: null, reason: null});
  const review = decision => run('reviewer', 'review', {id, decision, reason: 'Reviewed'});
  await invalid(review('other'));
  const results = await Promise.allSettled([review('approved'), review('rejected')]);
  assert.deepEqual(results.map(r => r.status), ['fulfilled', 'rejected']);
  await review('approved');
  await appeal('Please reconsider');
  const restored = await get();
  assert.equal(restored.standing, 'all_good');
  assert.equal(restored.violations[0].status, 'revoked');
  assert.equal(restored.violations[0].appeal.reason, 'Reviewed');
  assert.doesNotMatch(JSON.stringify(restored), /reviewedBy|admin/);
  assert.equal((await run('admin', 'queue')).violations.some(v => v.id === id), false);
  assert.equal((await profile(uid).get()).get('standingRevision'), 3);
  assert.equal((await inbox(uid).get()).size, 2);
  assert.deepEqual((await audits(uid)).map(e => [e.action, e.actorUid]), [['issue', 'admin'], ['appeal', uid], ['review', 'reviewer']]);
});

test('rejection preserves the restriction, manual revocation closes pending reviews, and stale appeals never reinstate an expired restriction', async () => {
  const uid = 'review';
  const {issue, get, advance, run} = await fixture(uid);
  const appeal = id => run(uid, 'appeal', {id, text: 'Review this'});
  const review = id => run('reviewer', 'review', {id, reason: 'Confirmed', decision: 'rejected'});
  const revoke = id => run('reviewer', 'revoke', {id, reason: 'Record corrected'});
  const first = await issue('at_risk');
  await appeal(first.id);
  await review(first.id);
  assert.equal((await get()).standing, 'at_risk');
  await revoke(first.id);
  await revoke(first.id);
  assert.equal((await get()).violations[0].appeal.status, 'rejected');
  const second = await issue('limited');
  await appeal(second.id);
  await revoke(second.id);
  await assert.rejects(review(second.id), {code: 'failed-precondition'});
  assert.equal((await get()).violations.find(v => v.id === second.id).appeal.status, 'approved');
  const third = await issue('very_limited');
  const fourth = await issue('suspended', 5);
  await appeal(third.id);
  advance(300000);
  const queued = (await run('reviewer', 'queue')).violations.find(v => v.id === third.id);
  assert.equal(queued.status, 'expired');
  await review(third.id);
  await assert.rejects(appeal(fourth.id), {code: 'failed-precondition'});
  assert.equal((await get()).standing, 'all_good');
  assert.equal((await audits(uid)).filter(e => e.action === 'revoke').length, 2);
});

test('legacy restrictions remain appealable without fabricated incident details; invalid schema cannot return All Good', async () => {
  const {issue, get, advance, run} = await fixture('legacy', {standing: 'veryLimited'});
  await issue('suspended', 1);
  advance(60000);
  const state = await get();
  assert.equal(state.standing, 'very_limited');
  const original = state.violations.find(v => v.legacy);
  assert.equal(original.createdAt, null);
  assert.equal(original.reason, '');
  assert.equal(original.expiresAt, null);
  await run('legacy', 'appeal', {id: original.id, text: 'Please check'});
  await run('admin', 'revoke', {id: original.id, reason: 'Restored'});
  assert.equal((await get()).standing, 'all_good');
  assert.equal((await audits('legacy')).filter(e => e.action === 'legacy').length, 1);
  const active = await fixture('active', {standing: 'active'});
  assert.equal((await active.get()).standing, 'all_good');
  const malformed = await fixture('malformed', {standing: 'unknown'});
  await assert.rejects(malformed.get(), {message: 'unknown_standing'});
});

test('gateway refreshes due sanctions before authorization without waiting for a polling sweep', async () => {
  const uid = 'overdue';
  const {issue} = await fixture(uid, {}, Date.now() - 120000);
  await issue('suspended', 1);
  await checkNChatSession(token(uid));
  assert.equal((await profile(uid).get()).get('standing'), 'all_good');
  assert.deepEqual((await audits(uid)).map(e => e.action), ['issue', 'expire']);
});

test('standing follows the account across sessions and protects media, alternate messages, spaces, direct signaling and active calls', async t => {
  const uid = 'policy';
  const {issue, get, run} = await fixture(uid);
  const direct = 'peer_policy';
  const room = db.doc(`chats/${direct}`);
  await room.create({kind: 'direct', participants: ['peer', uid]});
  await db.doc('chats/team').create({kind: 'community', visibility: 'public', ownerId: uid, participants: [uid, 'peer'], privateToken: 'hidden'});
  await db.doc('chats/joinable').create({kind: 'group', visibility: 'public', ownerId: 'peer', participants: ['peer']});
  const calls = createCallRooms({db, env: {}});
  const content = contentService(db);
  const media = registry({root: join(root, 'media')});
  t.after(() => media.close());
  const mediaAccess = access(db, media);
  const send = (key, message, device = 'phone') => nchatMessage.run(request(uid, 'send', {id: direct, clientMessageId: key, message}, token(uid, device)));
  const photo = {type: 'image', mediaUrl: 'https://example.org/photo.jpg'};
  const words = {type: 'text', text: 'A text message'};
  const sent = await send('before', photo);
  const dial = (from, to, id) => write(from, `calls/${id}`, {callerId: from, calleeId: to, participants: [from, to], chatId: direct,
    type: 'voice', status: 'ringing', offer: {type: 'offer', sdp: 'v=0'}, createdAt: {$op: 'now'}}, 'set');
  await issue('limited');
  assert.deepEqual((await get()).restricted, ['watch', 'media']);
  const text = await send('text', words);
  await denied(send('other', photo, 'tablet'));
  await denied(send('hidden', {...words, mediaUrl: photo.mediaUrl}));
  await denied(nchatMessage.run(request(uid, 'send', {id: direct, clientMessageId: 'forward',
    forward: {conversationId: direct, messageId: sent.id}})));
  await denied(db.runTransaction(tx => mediaAccess.snapshot(tx, {uid}, direct), {readOnly: true}));
  await denied(db.runTransaction(tx => mediaAccess.check(tx, {room: direct, sender: uid}, 'peer', true), {readOnly: true}));
  await denied(createLocations(db).run(request(uid, 'start', {id: 'x'.repeat(20), room: direct,
    minutes: 1, recipients: ['peer'], point: {lat: 1, lng: 1, accuracy: 4}})));
  await denied(content.run(request(uid, 'partyCreate', {roomId: direct, contentId: 'anime:1', unitId: 'ep1'})));
  await dial('peer', uid, 'active');
  await write('peer', 'calls/active/callerCandidates/ice', {candidate: 'ice', sdpMid: null, sdpMLineIndex: 0}, 'set');
  await issue('very_limited');
  assert.equal((await db.doc('calls/active').get()).get('status'), 'cancelled');
  assert.equal((await db.doc('calls/active').get()).get('offer'), undefined);
  assert.equal((await db.doc('calls/active/callerCandidates/ice').get()).exists, false);
  await denied(dial(uid, 'peer', 'out'));
  await denied(dial('peer', uid, 'in'));
  await denied(read(uid, 'calls/active'));
  await denied(read(uid, 'calls/active/callerCandidates'));
  await denied(calls.run(request(uid, 'list', {convId: 'team'})));
  await denied(nchatSpace.run(request(uid, 'join', {id: 'joinable'})));
  await denied(nchatBoard.run(request(uid, 'publish', {id: 'team', kind: 'post', body: 'No'})));
  await denied(nchatClan.run(request(uid, 'clan.join', {clanId: 'other'})));
  assert.equal((await read(uid, 'chats/team')).docs[0].data.privateToken, undefined);
  await denied(read(uid, 'chats/team/access/link'));
  await send('still-text', {type: 'text', text: 'Text is allowed'});
  await issue('at_risk');
  await denied(send('blocked', words));
  await denied(nchatMessage.run(request(uid, 'edit', {id: direct, msgId: text.id, text: 'not allowed'})));
  await denied(nchatMessage.run(request(uid, 'reaction', {id: direct, msgId: text.id, emoji: 'reaction'})));
  assert.equal((await read(uid, `${room.path}/messages/${text.id}`)).docs[0].data.text, words.text);
  const suspension = await issue('suspended', 0);
  await denied(read(uid, room.path));
  await denied(read(uid, 'nchat_channels/official'));
  await denied(read(uid, `${room.path}/messages`));
  await denied(search(db, token(uid), {owner: uid, action: 'messages', rooms: [direct], kind: 'messages'}));
  assert.equal((await read(uid, `users/${uid}`)).docs[0].data.standing, 'suspended');
  await run('admin', 'revoke', {...suspension, reason: 'Shorter restriction remains'});
  assert.equal((await get()).standing, 'at_risk');
  assert.equal((await profile(uid).get()).get('standingUntilMs'), anchor + 300000);
});
