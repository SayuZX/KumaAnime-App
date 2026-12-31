'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const {createRequire} = require('node:module');
const {createServer} = require('node:http');
const {once} = require('node:events');
const {mkdtempSync, rmSync} = require('node:fs');
const {tmpdir} = require('node:os');
const {join, resolve} = require('node:path');
const {openStore} = require('./nova-store.cjs');
const {Timestamp} = require('./nova-access-common.cjs');
const {createCallRooms} = require('./call-rooms.cjs');
const sdk = createRequire(resolve(__dirname, '../functions/package.json'));
const WebSocket = sdk('faye-websocket');
const denied = promise => assert.rejects(promise, {code: 'permission-denied'});
const mask = {video: false, channel: false, title: 'Voice', startsAt: 0};
const audio = 'v=0\r\nm=audio 9 UDP/TLS/RTP/SAVPF 111\r\na=mid:audio0\r\n';
const device = 'n'.repeat(32);
const video = `${audio}m=video 9 UDP/TLS/RTP/SAVPF 96\r\na=mid:video0\r\n`;
const voice = {sdp: video, device, reduced: false};
const capacity = {NOVA_ROOM_MAX_PARTICIPANTS: '6', NOVA_ROOM_MAX_QUALITY: '2', NOVA_ROOM_MAX_CONCURRENT: '2'};
const pulse = {mic: true, camera: false, sharing: false};

async function fixture(t, env = {}, resolveMedia) {
  const dir = mkdtempSync(join(tmpdir(), 'nova-room-'));
  const db = openStore(join(dir, 'call.sqlite'));
  let time = Date.now();
  const reminders = [];
  const controller = createCallRooms({db, env: {...capacity, ...env}, resolveMedia, now: () => time,
    notify: async job => reminders.push(job.uid)});
  t.after(async () => {
    await db.terminate();
    rmSync(dir, {recursive: true, force: true});
  });
  for (const uid of ['alice', 'bob', 'kim', 'outsider']) {
    await db.doc(`users/${uid}`).set({role: 'member', nickname: uid});
    await db.doc(`entitlements/${uid}`).set({tierId: 'premium', activeUntil: time + 7 * 86400000});
  }
  const chat = db.doc('chats/team');
  await chat.set({kind: 'community', ownerId: 'alice', participants: ['alice', 'bob', 'kim'], moderators: ['kim']});
  const run = (uid, action, data = {}, provider = 'password') => controller.run({
    auth: {uid, token: {uid, firebase: {sign_in_provider: provider}}},
    data: {owner: uid, convId: 'team', action, ...data},
  });
  return {db, chat, run, controller, reminders, now: () => time, advance: ms => { time += ms; }};
}

test('billing periods, grace, scheduled renewal, cancellation and refund are enforced for every room operation', async t => {
  const {db, chat, run, now, advance} = await fixture(t);
  const grant = db.doc('entitlements/bob');
  const {id} = await run('alice', 'create', mask);
  await grant.delete();
  await db.doc('users/bob').update({subscriberRole: 'premium', subscriptionLifetime: true});
  for (const action of ['list', 'join', 'create', 'ice', 'resolve', 'premium']) {
    await assert.rejects(run('bob', action, {id, ...mask, ...voice, premium: true}), {message: 'premium_required'});
  }
  for (const tierId of ['supporter', 'early_access']) {
    await grant.set({tierId, entitlement: tierId, lifetime: true, featureIds: ['nova_together']});
    await denied(run('bob', 'list'));
  }
  await grant.set({tierId: 'premium', lifetime: true, sandbox: true});
  await denied(run('bob', 'list'));
  await grant.set({tierId: 'premium', activeUntil: Timestamp.fromMillis(now() + 1000), autoRenewEnabled: false,
    next: {tierId: 'prepaid', entitlement: 'premium', activeUntil: now() + 2000}});
  advance(1000);
  assert.equal((await run('bob', 'resolve', {id})).convId, 'team');
  advance(1000);
  await denied(run('bob', 'list'));
  await grant.update({status: 'grace', graceUntil: now() + 1000});
  assert.equal((await run('bob', 'premium')).active, true);
  advance(1000);
  await denied(run('bob', 'premium'));
  await grant.set({tierId: 'premium', lifetime: true, status: 'refunded'});
  await denied(run('bob', 'premium'));
  await chat.set({kind: 'direct', participants: ['alice', 'bob']});
  assert.equal((await run('bob', 'create', {...mask, video: true})).together, false);
});

test('private links require explicit invitation and a current clan membership, with server-capped ICE', async t => {
  const {run, db, now, chat} = await fixture(t, {NOVA_STUN_URLS: 'stun:rtc.example.test:3478',
    NOVA_TURN_URLS: 'turn:rtc.example.test:3478?transport=udp', NOVA_TURN_SECRET: 'z'.repeat(32)});
  await chat.update({kind: 'group', clanId: 'fox'});
  await db.doc('clans/fox').set({chatId: 'team', leaderUid: 'alice'});
  for (const uid of ['alice', 'bob', 'kim']) {
    await db.doc(`users/${uid}`).update({clanId: 'fox'});
    await db.doc(`clans/fox/members/${uid}`).set({uid, role: uid === 'alice' ? 'leader' : 'member'});
  }
  const watchSeed = {contentId: 'cinema:123', unitId: 'season1:3'};
  const spec = {...mask, channel: true, private: true, limit: 2, wallpaper: 'ocean', watchSeed};
  await denied(run('alice', 'create', {...spec, invitees: ['outsider']}));
  await assert.rejects(run('alice', 'create', {...spec, limit: 7}), {code: 'invalid-argument'});
  await assert.rejects(run('alice', 'create', {...spec, watchSeed: {...watchSeed, unitId: 'https://example.test'}}), {code: 'invalid-argument'});
  const {id} = await run('alice', 'create', spec);
  await denied(run('bob', 'resolve', {id}));
  assert.deepEqual((await run('bob', 'list')).rooms, []);
  await run('alice', 'invite', {id, invitees: ['bob']});
  await denied(run('bob', 'invite', {id, invitees: ['kim']}));
  await assert.rejects(run('alice', 'invite', {id, invitees: ['kim']}), {code: 'invalid-argument'});
  const [entry] = (await run('bob', 'list')).rooms;
  assert.equal(entry.invitees, undefined);
  assert.equal(entry.wallpaper, 'ocean');
  assert.equal(entry.expiresAt, null);
  assert.deepEqual(entry.watchSeed, watchSeed);
  const {servers} = await run('bob', 'ice', {id});
  assert.equal(servers[1].username, `${Math.floor(now() / 1000) + 3600}:bob`);
  assert.ok(servers[1].credential && !JSON.stringify(servers).includes('z'.repeat(32)));
  await db.doc('clans/fox/members/bob').delete();
  await denied(run('bob', 'ice', {id}));
});

test('missing capacity fails closed; server can restrict publishing invitations to moderators', async t => {
  const {run} = await fixture(t, {NOVA_ROOM_MAX_PARTICIPANTS: ''});
  await assert.rejects(run('alice', 'create', mask), {message: 'sfu_not_configured'});
  const guarded = await fixture(t, {NOVA_ROOM_CREATE: 'moderators'});
  await denied(guarded.run('bob', 'create', mask));
  assert.ok((await guarded.run('alice', 'create', mask)).id);
});

test('member links are never access grants, including after roster, ban and account changes', async t => {
  const {db, chat, run} = await fixture(t);
  const room = await run('alice', 'create', mask);
  await denied(run('bob', 'list', {}, 'anonymous'));
  await denied(run('bob', 'list', {owner: 'alice'}));
  await denied(run('outsider', 'resolve', {id: room.id}));
  await denied(run('bob', 'close', {id: room.id}));
  assert.deepEqual(await run('bob', 'resolve', {id: room.id}), {convId: 'team'});
  await db.doc('chats/team/bans/bob').set({at: 1});
  await denied(run('bob', 'resolve', {id: room.id}));
  await db.doc('chats/team/bans/bob').delete();
  await chat.update({participants: ['alice', 'kim']});
  await denied(run('bob', 'join', {id: room.id, ...voice}));
  await db.doc('users/kim').update({standing: 'suspended'});
  await denied(run('kim', 'close', {id: room.id}));
  await run('alice', 'close', {id: room.id});
  await assert.rejects(run('alice', 'resolve', {id: room.id}), {message: 'room_closed'});
});

test('channel management follows channels grant, mute, post policy and linked clan rank', async t => {
  const {run, chat, db} = await fixture(t);
  const channel = {...mask, channel: true};
  await denied(run('kim', 'create', channel));
  await chat.update({memberRoles: {bob: 'staff'}, customRoles: {staff: {permissions: ['channels']}}});
  const room = await run('bob', 'create', channel);
  assert.equal(room.expiresAt, null);
  await denied(run('kim', 'close', {id: room.id}));
  await chat.update({mutedMembers: ['bob']});
  await denied(run('bob', 'list'));
  await chat.update({mutedMembers: [], postingPolicy: 'admins'});
  await denied(run('kim', 'resolve', {id: room.id}));
  await chat.update({kind: 'group', clanId: 'fox'});
  await db.doc('users/bob').update({clanId: 'fox'});
  await db.doc('clans/fox').set({chatId: 'team', leaderUid: 'alice'});
  await denied(run('bob', 'list'));
  await db.doc('clans/fox/members/bob').set({uid: 'bob', role: 'member'});
  await denied(run('bob', 'create', channel));
  await db.doc('clans/fox/members/bob').update({role: 'officer'});
  await run('bob', 'create', channel);
  await db.doc('clans/fox').update({chatId: 'other'});
  await denied(run('bob', 'list'));
});

test('schedules respect server time, opt-out, membership at delivery and end of validity', async t => {
  const {controller, advance, now, run, reminders, chat} = await fixture(t);
  await assert.rejects(run('alice', 'create', {...mask, startsAt: now() - 1}), {message: 'room_past'});
  const {id} = await run('alice', 'create', {...mask, startsAt: now() + 60000});
  await run('kim', 'remind', {id, enable: true});
  await run('bob', 'remind', {id, enable: true});
  await run('alice', 'remind', {id, enable: false});
  await chat.update({participants: ['alice', 'kim']});
  await controller.maintain();
  assert.deepEqual(reminders, []);
  await assert.rejects(run('alice', 'join', {id, ...voice}), {message: 'room_early'});
  advance(60000);
  await controller.maintain();
  await controller.maintain();
  assert.deepEqual(reminders, ['kim']);
  await assert.rejects(run('alice', 'join', {id, ...voice}), {message: 'sfu_not_configured'});
  advance(86400000);
  await assert.rejects(run('alice', 'resolve', {id}), {message: 'room_closed'});
  await controller.maintain();
  assert.deepEqual((await run('alice', 'list')).rooms, []);
});

test('opt-in callback reminders are unique, scoped to the callee and re-check blocks and answer state', async t => {
  const {controller, advance, now, run, reminders, chat, db} = await fixture(t);
  await chat.set({kind: 'direct', participants: ['alice', 'bob']});
  async function invite(id) {
    const ref = db.doc(`calls/${id}`);
    await ref.set({callerId: 'alice', calleeId: 'bob', type: 'voice', status: 'ringing',
      chatId: 'team', createdAt: Timestamp.fromMillis(now())});
    await denied(run('alice', 'callback', {id}));
    await run('bob', 'callback', {id});
    await run('bob', 'callback', {id});
    return ref;
  }
  const dismissed = await invite('declined');
  await dismissed.update({status: 'declined'});
  const otherDevice = await invite('other');
  await otherDevice.update({status: 'ended', answeredAt: Timestamp.fromMillis(now())});
  advance(899999);
  await controller.maintain();
  assert.deepEqual(reminders, []);
  advance(1);
  await controller.maintain();
  await controller.maintain();
  assert.deepEqual(reminders, ['bob']);
  const blocked = await invite('blocked');
  await blocked.update({status: 'missed'});
  await db.doc('users/bob/blocks/alice').set({at: 1});
  advance(900000);
  await controller.maintain();
  assert.deepEqual(reminders, ['bob']);
});

test('direct links enforce per-mode recipient privacy and exclude ongoing calls on another device', async t => {
  const {db, chat, run, now, advance} = await fixture(t);
  await chat.set({kind: 'direct', participants: ['alice', 'bob']});
  await db.doc('users/bob/nchatSettings/account').set({values: {videoCallPrivacy: 'nobody'}});
  await denied(run('alice', 'create', {...mask, video: true}));
  const {id} = await run('alice', 'create', mask);
  await db.doc('calls/direct').set({callerId: 'kim', calleeId: 'alice', participants: ['kim', 'alice'],
    status: 'ongoing', answeredAt: Timestamp.fromMillis(now() - 120000), calleeSeen: Timestamp.fromMillis(now())});
  await assert.rejects(run('alice', 'join', {id, ...voice, sdp: audio}), {message: 'room_busy'});
  advance(75001);
  await assert.rejects(run('alice', 'join', {id, ...voice, sdp: audio}), {message: 'sfu_not_configured'});
  await db.doc('users/bob/blocks/alice').set({at: 1});
  await denied(run('alice', 'resolve', {id}));
});

// Local protocol fixture exercises the real WebSocket, ack/event correlation,
// server-selected handles, the SQLite transaction and the client-facing payload.
async function janus(t) {
  const server = createServer();
  const traces = [];
  const sockets = new Set();
  let next = 1;
  server.on('upgrade', (request, socket, head) => {
    const ws = new WebSocket(request, socket, head, ['janus-protocol']);
    sockets.add(socket);
    ws.on('message', event => {
      const command = JSON.parse(event.data);
      traces.push(command);
      const {janus, transaction, body, handle_id: sender} = command;
      const send = values => ws.send(JSON.stringify({janus: 'success', transaction, sender, ...values}));
      if (janus !== 'message') return send({data: {id: next++}});
      const plugin = (data, jsep) => send({janus: 'event', plugindata: {data}, jsep});
      send({janus: 'ack'});
      switch (body.request) {
        case 'joinandconfigure':
          plugin({videoroom: 'joined', private_id: next++}, {type: 'answer', sdp: audio});
          ws.send(JSON.stringify({janus: 'webrtcup', sender}));
          return;
        case 'join': case 'subscribe':
          return plugin({streams: body.streams.map(({feed}, i) => ({type: 'audio', mid: `${i}`, feed_id: feed}))},
            {type: 'offer', sdp: audio});
        default: return plugin({videoroom: 'success'});
      }
    });
  });
  server.listen(0, '127.0.0.1');
  await once(server, 'listening');
  t.after(() => {
    for (const socket of sockets) socket.destroy();
    server.close();
  });
  return {traces, env: {NOVA_JANUS_URL: `ws://127.0.0.1:${server.address().port}`, NOVA_JANUS_SECRET: 'test-secret'}};
}

test('three accounts: video and sharing from voice, bitrate ceiling, kick expiry, host transfer, migration and billing revocation', async t => {
  const {env, traces} = await janus(t);
  const {db, run, advance, chat, controller} = await fixture(t, {...env, NOVA_ROOM_MAX_CONCURRENT: '1'});
  await chat.update({moderators: []});
  const {id} = await run('alice', 'create', {...mask, limit: 3});
  const alice = await run('alice', 'join', {id, ...voice});
  const bob = await run('bob', 'join', {id, ...voice});
  const command = (uid, peer, command, target) => run(uid, 'control', {id, ticket: peer.ticket, command, feed: target.feed, enable: true});
  const sync = async (uid, peer, extra = {}) => {
    const state = await run(uid, 'sync', {id, ticket: peer.ticket, ...pulse, ...extra});
    if (state.ticket) peer.ticket = state.ticket;
    if (state.offer) await run(uid, 'listen', {id, ticket: peer.ticket, revision: state.revision, sdp: audio});
    return state;
  };
  const other = await run('kim', 'create', mask);
  await assert.rejects(run('kim', 'join', {id: other.id, ...voice}), {message: 'room_limit'});
  const kim = await run('kim', 'join', {id, ...voice});
  await sync('alice', alice, {camera: true});
  await sync('bob', bob, {sharing: true, quality: 4, paused: true, deafened: true});
  const state = await sync('kim', kim);
  assert.equal(state.participants.find(p => p.uid === 'alice').camera, true);
  const sharing = state.participants.find(p => p.uid === 'bob');
  assert.ok(sharing.sharing && sharing.paused && !sharing.mic);
  assert.equal(sharing.quality, 2);
  assert.ok(traces.some(message => message.body?.request === 'configure' && message.body.bitrate === 2200000));
  await denied(command('bob', bob, 'kick', kim));
  await command('alice', alice, 'transfer', bob);
  assert.equal((await sync('alice', alice)).role, 'coHost');
  assert.equal((await sync('bob', bob)).role, 'host');
  await command('bob', bob, 'kick', kim);
  await denied(run('kim', 'join', {id, ...voice}));
  await run('bob', 'leave', {id, ticket: bob.ticket});
  assert.equal((await sync('alice', alice)).role, 'host');
  const original = alice.ticket;
  for (let i = 0; i < 10; i++) { advance(30000); await sync('alice', alice); }
  assert.notEqual(alice.ticket, original);
  advance(16000);
  await assert.rejects(run('alice', 'sync', {id, ticket: original, ...pulse}), {message: 'room_session_lost'});
  await run('kim', 'join', {id, ...voice});
  await db.doc('entitlements/alice').delete();
  await denied(sync('alice', alice));
  assert.equal(controller.busy('alice'), false);
  await denied(run('kim', 'close', {id}));
  await db.doc('entitlements/alice').set({tierId: 'premium', lifetime: true});
  await run('alice', 'close', {id});
});

test('Watch Together follows the authenticated SFU session, not a link, across host transfer and reconnect', async t => {
  const {env} = await janus(t);
  const {run, db, advance} = await fixture(t, env, async ({unitId}) => ({id: unitId, provider: 'cinema',
    sources: [{provider: 'cinema', license: 'local test licence', url: 'https://media.example.test/signed.mp4', format: 'mp4'}]}));
  const {id} = await run('alice', 'create', {...mask, limit: 2});
  const alice = await run('alice', 'join', {id, ...voice});
  const bob = await run('bob', 'join', {id, ...voice});
  await assert.rejects(run('kim', 'join', {id, ...voice}), {message: 'room_full'});
  const watch = (uid, peer, operation) => run(uid, 'together', {id, ticket: peer.ticket, operation});
  const select = {command: 'select', contentId: 'cinema:film', unitId: 'main', revision: 0};
  await denied(watch('bob', bob, select));
  const selected = await watch('alice', alice, select);
  assert.ok(!JSON.stringify(selected).includes('https://'));
  await watch('bob', bob, {command: 'ready', revision: selected.revision, enable: true});
  const playing = await watch('alice', alice, {command: 'play', revision: selected.revision, position: 2000, countdown: 0});
  advance(3500);
  await run('alice', 'leave', {id, ticket: alice.ticket});
  const after = await run('bob', 'sync', {id, ticket: bob.ticket, ...pulse});
  assert.equal(after.role, 'host');
  assert.equal(after.togetherState.position, 5500);
  const resumed = await run('bob', 'join', {id, ...voice});
  await assert.rejects(watch('bob', bob, {command: 'history'}), {message: 'room_session_lost'});
  const paused = await watch('bob', resumed, {command: 'pause', revision: playing.revision, position: 5500});
  assert.equal(paused.playing, false);
  assert.equal(paused.current.unitId, 'main');
  await run('alice', 'close', {id});
  assert.equal((await db.doc(`nchat_together/${id}`).get()).exists, false);
});

test('a restriction applied during a live room revokes only the selected session capability', async t => {
  const {env} = await janus(t);
  const {run, db, controller} = await fixture(t, env);
  const {id} = await run('alice', 'create', mask);
  const {ticket} = await run('bob', 'join', {id, ...voice});
  const sync = () => run('bob', 'sync', {id, ticket, ...pulse});
  const watch = () => run('bob', 'together', {id, ticket, operation: {command: 'history'}});
  const restrict = feature => db.doc('users/bob').update({standing: 'very_limited', standingRestrictions: [feature]});
  await restrict('calls');
  assert.deepEqual((await watch()).history, []);
  await restrict('together');
  await denied(watch());
  const state = await sync();
  assert.equal(state.active, true);
  assert.equal(state.togetherState, null);
  await restrict('rooms');
  await denied(sync());
  assert.equal(controller.busy('bob'), false);
  await run('alice', 'close', {id});
});

test('three publishers: mic policy, live roles, hand, reaction expiry, spotlight and stale control', async t => {
  const {traces, env} = await janus(t);
  const {run, chat, advance, controller} = await fixture(t, env);
  await chat.update({moderators: []});
  const {id} = await run('alice', 'create', mask);
  const sessions = new Map();
  async function join(uid) {
    const peer = await run(uid, 'join', {id, ...voice});
    sessions.set(uid, peer);
    return peer;
  }
  async function sync(uid) {
    const {ticket} = sessions.get(uid);
    const state = await run(uid, 'sync', {id, ticket, ...pulse});
    if (state.offer) await run(uid, 'listen', {id, ticket, revision: state.revision, sdp: audio});
    return state;
  }
  const command = (uid, name, args = {}) => run(uid, 'control', {id, ticket: sessions.get(uid).ticket, command: name, ...args});
  const alice = await join('alice');
  const bob = await join('bob');
  assert.equal((await sync('alice')).role, 'host');
  await sync('bob');
  await denied(command('bob', 'stage', {enable: true}));
  await command('alice', 'stage', {enable: true});
  assert.equal((await sync('bob')).restricted, true);
  const kim = await join('kim');
  assert.equal(kim.restricted, true);
  await sync('kim');
  await command('kim', 'hand', {enable: true});
  await command('kim', 'reaction', {reaction: 'love'});
  await assert.rejects(command('kim', 'reaction', {reaction: 'like'}), {code: 'resource-exhausted'});
  const state = await sync('alice');
  const speaker = state.participants.find(item => item.uid === 'kim');
  assert.equal(speaker.hand, true);
  assert.equal(speaker.mic, false);
  assert.equal(speaker.reaction, 'love');
  await command('alice', 'coHost', {feed: bob.feed, enable: true});
  assert.equal((await sync('bob')).role, 'coHost');
  await denied(command('bob', 'coHost', {feed: kim.feed, enable: true}));
  await denied(command('bob', 'mute', {feed: alice.feed, enable: true}));
  await command('bob', 'mute', {feed: kim.feed, enable: false});
  await command('bob', 'spotlight', {feed: kim.feed, enable: true});
  advance(4600);
  const allowed = await sync('kim');
  assert.equal(allowed.restricted, false);
  assert.equal(allowed.hand, false);
  assert.equal(allowed.reaction, null);
  assert.equal(allowed.spotlight, kim.feed);
  assert.deepEqual(traces.filter(cmd => cmd.body?.request === 'moderate' && cmd.body.id === kim.feed)
    .map(({body}) => [body.mid, body.mute]), [['audio0', true], ['audio0', false]]);
  await run('kim', 'leave', {id, ticket: kim.ticket});
  assert.equal((await sync('alice')).spotlight, null);
  await assert.rejects(command('kim', 'hand', {enable: false}), {message: 'room_session_lost'});
  await command('alice', 'coHost', {feed: bob.feed, enable: false});
  await denied(command('bob', 'spotlight', {feed: alice.feed, enable: true}));
  await run('alice', 'close', {id});
  assert.equal(controller.busy('bob'), false);
});

test('two authenticated publishers, one multistream subscriber, stale leave and remote teardown', async t => {
  const {traces, env} = await janus(t);
  const {db, run, controller} = await fixture(t, env);
  const {id} = await run('alice', 'create', mask);
  await assert.rejects(run('alice', 'join', {id, ...voice, sdp: `${video}m=video 9 UDP/TLS/RTP/SAVPF 96\r\n`}),
    {code: 'invalid-argument'});
  const first = await run('alice', 'join', {id, ...voice});
  assert.ok(controller.busy('alice'));
  await assert.rejects(run('alice', 'join', {id, ...voice, device: 's'.repeat(32)}), {message: 'room_busy'});
  await run('alice', 'sync', {id, ticket: first.ticket, ...pulse});
  await db.doc('users/alice/blocks/kim').set({at: 1});
  await denied(run('kim', 'join', {id, ...voice}));
  assert.equal(controller.busy('kim'), false);
  const second = await run('bob', 'join', {id, ...voice});
  const subscription = await run('bob', 'sync', {id, ticket: second.ticket, ...pulse});
  // Receiving a publisher on another client is proof of its media connection,
  // even if the publisher never sent a second sync before leaving.
  assert.equal((await db.collection('users/alice/roomCalls').get()).docs[0].get('status'), 'ongoing');
  assert.deepEqual(subscription.participants.map(item => item.uid), ['alice']);
  assert.equal(subscription.offer, audio);
  assert.deepEqual(subscription.audioBindings, {'0': first.feed});
  await run('bob', 'listen', {id, ticket: second.ticket, revision: subscription.revision, sdp: audio});
  await assert.rejects(run('bob', 'leave', {id, ticket: first.ticket}), {message: 'room_session_lost'});
  assert.ok(controller.busy('bob'));
  const joinRequest = traces.find(cmd => cmd.body?.ptype === 'subscriber');
  assert.deepEqual(joinRequest.body.streams, [{feed: first.feed}]);
  assert.ok(joinRequest.body.private_id);
  assert.ok(traces.every(cmd => cmd.apisecret === env.NOVA_JANUS_SECRET));
  for (const sensitive of [env.NOVA_JANUS_SECRET, joinRequest.body.pin, first.ticket]) {
    assert.ok(!JSON.stringify(subscription).includes(sensitive));
  }
  await run('alice', 'leave', {id, ticket: first.ticket});
  assert.equal((await run('bob', 'sync', {id, ticket: second.ticket, ...pulse})).clear, true);
  const resumed = await run('bob', 'join', {id, ...voice});
  await assert.rejects(run('bob', 'leave', {id, ticket: second.ticket}), {message: 'room_session_lost'});
  await run('bob', 'sync', {id, ticket: resumed.ticket, ...pulse});
  await run('alice', 'close', {id});
  assert.ok(!controller.busy('bob'));
  assert.ok(traces.some(cmd => cmd.body?.request === 'destroy'));
  for (const uid of ['alice', 'bob']) {
    const rows = (await db.collection(`users/${uid}/roomCalls`).get()).docs;
    assert.equal(rows.length, 1);
    const [history] = rows;
    assert.equal(history.get('status'), 'ended');
    assert.equal(history.get('roomId'), id);
    assert.ok(history.get('endedAt') instanceof Timestamp);
  }
});
