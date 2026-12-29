'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const {once} = require('node:events');
const {createServer} = require('node:net');
const {randomUUID} = require('node:crypto');
const {spawn} = require('node:child_process');
const {resolve} = require('node:path');
const {createRequire} = require('node:module');
const functions = createRequire(resolve(__dirname, '../functions/package.json'));
const {db, auth} = functions('./lib/src/core/firebase.js');
const {worldIdentity} = functions('./lib/src/world/worldLogic.js');
const {send} = functions('./lib/src/nchat/messages.js');

function localOnly() {
  assert.match(process.env.GCLOUD_PROJECT ?? '', /^demo-nova-/);
  for (const key of ['FIRESTORE_EMULATOR_HOST', 'FIREBASE_AUTH_EMULATOR_HOST']) {
    assert.match(process.env[key] ?? '', /^127\.0\.0\.1:\d+$/);
  }
}

async function account(t) {
  const base = 'http://' + process.env.FIREBASE_AUTH_EMULATOR_HOST;
  const response = await fetch(base + '/identitytoolkit.googleapis.com/v1/accounts:signUp?key=demo', {
    method: 'POST', headers: {'Content-Type': 'application/json'},
    body: JSON.stringify({email: `${randomUUID()}@example.test`, password: randomUUID(), returnSecureToken: true}),
  });
  assert.equal(response.status, 200);
  const {localId: uid, idToken: token} = await response.json();
  const user = db.doc(`users/${uid}`);
  await user.set({uid, role: 'member', displayName: 'Pengelana', orbs: 25});
  t.after(async () => {
    await Promise.all([user.delete(), db.doc(`nchat_senders/${uid}`).delete(), auth.deleteUser(uid)]);
  });
  return {uid, user, token, wid: worldIdentity(uid).id};
}

async function start(t, instance) {
  const listener = createServer().listen(0, '127.0.0.1');
  await once(listener, 'listening');
  const port = listener.address().port;
  listener.close();
  const proc = spawn(process.execPath, [resolve(__dirname, 'firebase.cjs')], {
    env: {...process.env, NOVA_INSTANCE: instance, NOVA_PORT: String(port),
      NOVA_CLAN_RULES: JSON.stringify({minLevel: 1, fee: 25, founders: 3})},
    stdio: ['ignore', 'pipe', 'pipe'],
  });
  let log = '';
  const closed = once(proc, 'exit');
  const stop = async () => {
    if (proc.exitCode == null && !proc.signalCode) proc.kill('SIGTERM');
    const [code] = await closed;
    assert.doesNotMatch(log, /SCRIPT ERROR|Parse Error|ERROR:|Unhandled rejection|Nova persistence failure/);
    assert.equal(code, 0, 'clean shutdown after draining World saves');
  };
  t.after(stop);
  await new Promise((ok, fail) => {
    const timer = setTimeout(() => fail(Error('Server startup timeout: ' + log)), 18000);
    const line = chunk => {
      log += chunk;
      if (log.includes('NOVA_READY')) { clearTimeout(timer); ok(); }
    };
    proc.stdout.on('data', line);
    proc.stderr.on('data', line);
    proc.on('exit', () => { clearTimeout(timer); fail(Error(log)); });
  });
  return {port, stop};
}

async function connect(t, server, account) {
  const socket = new WebSocket(`ws://127.0.0.1:${server.port}/`);
  const events = [];
  let seq = 0, notify;
  socket.onmessage = event => {
    const packet = JSON.parse(event.data);
    if (packet.type !== 'frame' || notify?.frames) events.push(packet);
    notify?.();
  };
  t.after(() => socket.close());
  function until(predicate, frames = false) {
    return new Promise((resolve, reject) => {
      const timer = setTimeout(() => reject(Error('Packet timeout: ' + events.map(e => e.type + ':' + (e.message ?? '')).join(','))), 14000);
      notify = () => {
        const i = events.findIndex(predicate);
        if (i < 0) return;
        clearTimeout(timer);
        notify = undefined;
        resolve(events.splice(i, 1)[0]);
      };
      notify.frames = frames;
      notify();
    });
  }
  await once(socket, 'open');
  const login = () => socket.send(JSON.stringify({type: 'login', version: 2, token: account.token}));
  login();
  const welcome = await until(m => m.type === 'welcome');
  assert.equal(welcome.uid, account.wid);
  const state = await until(m => m.type === 'state');
  const issue = (op, args) => socket.send(JSON.stringify({op, args, seq: ++seq}));
  return {state, socket, until, async action(op, args = {}, denied = false) {
    issue(op, args);
    const reply = await until(m => m.seq === seq);
    assert.equal(reply.type, denied ? 'error' : 'saved', op + ': ' + reply.message);
    return reply;
  }, async reception() {
    // Travel using only server frames and the normal bounded movement protocol.
    let at = state.player;
    for (let step = 0; step < 160; step++) {
      const dx = -6.5 - at.x, dz = -25 - at.z;
      const distance = Math.hypot(dx, dz);
      if (distance < 1.5) break;
      const stride = Math.min(0.49, distance);
      issue('pose', {x: at.x + stride * dx / distance, z: at.z + stride * dz / distance, y: 3.6, facing: 0});
      at = (await until(m => m.type === 'frame', true)).me;
    }
    await this.action('guild.open');
    await this.action('guild.register');
  }};
}

function cleanup(t, instance, clan, chat) {
  t.after(async () => {
    const data = (await clan.get()).data();
    const refs = [clan, db.doc(`nova_instances/${instance}`)];
    if (data?.nameKey) refs.push(db.doc(`clan_names/${data.nameKey}`));
    if (data?.tagKey) refs.push(db.doc(`clan_tags/${data.tagKey}`));
    if (data?.seasonId) refs.push(db.doc(`world_seasons/${data.seasonId}/clans/${clan.id}`));
    if (chat || data?.chatId) refs.push(chat ?? db.doc(`chats/${data.chatId}`));
    await Promise.all(refs.map(ref => db.recursiveDelete(ref)));
  });
}

const get = async ref => (await ref.get()).data();

test('real Guild signatures, rejected reservation, multiuser construction, role changes, NChat and restart', {timeout: 75000}, async t => {
  localOnly();
  const instance = randomUUID();
  const clan = db.doc(`clans/nova-${instance}-c1`);
  cleanup(t, instance, clan);
  const accounts = await Promise.all([account(t), account(t), account(t)]);
  const [leader, builder, officer] = accounts;
  const server = await start(t, instance);
  const clients = await Promise.all(accounts.map(user => connect(t, server, user)));
  const [a, b, c] = clients;
  await Promise.all(clients.map(client => client.reception()));
  const name = 'Luma ' + instance.slice(0, 7), tag = 'Q' + instance.slice(0, 4).toUpperCase();
  const charter = {name, tag, emblem: 'moon', motto: 'Satu tujuan', description: 'Pengelana hutan', biome: 'forest'};
  await a.action('guild.charter', {...charter, tag: 'bad tag'}, true);
  await a.action('guild.charter', charter);
  const id = (await a.until(m => m.type === 'state' && m.player.charter)).player.charter.id;
  assert.equal(id, clan.id);
  for (const player of [builder, officer]) await a.action('guild.invite', {id, uid: player.wid});
  await b.action('guild.sign', {uid: leader.wid, id, accept: true});
  await a.action('guild.found', {id, founders: accounts.map(row => row.wid)}, true);
  await c.action('guild.sign', {uid: leader.wid, id, accept: true});
  const tagRef = db.doc(`clan_tags/${tag.toLowerCase()}`);
  await tagRef.create({clanId: 'reserved'});
  try {
    await a.action('guild.found', {id}, true);
    assert.equal((await clan.get()).exists, false);
    assert.equal((await get(leader.user)).clanId, undefined);
  } finally {
    await tagRef.delete();
  }
  await a.action('guild.found', {id, xp: 99999, reputation: 99});
  const result = await a.until(m => m.type === 'state' && m.player.clan === id);
  assert.equal(result.player.items.gold, 50);
  assert.equal(result.view.clans[id].tag, tag);
  assert.equal(JSON.stringify(result).includes(leader.uid), false);
  const created = await get(clan);
  assert.equal(created.totalXp, 0);
  assert.equal(created.leaderUid, leader.uid);
  assert.equal(created.memberCount, 3);
  assert.equal((await get(leader.user)).orbs, 25);
  assert.equal((await get(builder.user)).clanTag, tag);
  const chat = db.doc(`chats/${created.chatId}`);
  const state = clan.collection('world').doc('state');
  const member = clan.collection('members').doc(builder.uid);
  const board = db.doc(`world_seasons/${created.seasonId}/clans/${id}`);
  assert.deepEqual(new Set((await get(chat)).participants), new Set(accounts.map(u => u.uid)));
  await b.action('clan.donate', {count: 15, xp: 1000});
  assert.equal((await get(state)).treasury, 15);
  await b.action('clan.withdraw', {count: 1}, true);
  await a.action('clan.role', {uid: officer.wid, role: 'Vice Leader'});
  assert.equal((await get(officer.user)).clanRole, 'viceLeader');
  assert.deepEqual((await get(chat)).admins, [officer.uid]);
  await c.action('clan.role', {uid: builder.wid, role: 'Architect'});
  assert.equal((await get(member)).role, 'member');
  assert.equal((await get(member)).worldRole, 'Architect');
  await b.action('realm.travel', {id: created.worldId});
  await b.action('clan.claim', {id: 'build', count: 4, reward: 5000}, true);
  await db.runTransaction(async tx => {
    const room = await tx.get(chat);
    await send(tx, builder.uid, chat, room.data(), {clientMessageId: randomUUID(), message: {type: 'text', text: 'Dari NChat'}});
  });
  await b.action('build.place', {kind: 'farmPlot', x: 0, z: 17, xp: 9000});
  assert.equal((await get(member)).xp, 11);
  assert.equal((await get(member)).supplies, 11);
  const hall = clan.collection('guild').doc('hall');
  const mission = await get(hall);
  assert.equal(mission.dailyWins, 1);
  assert.equal(mission.materials, 5);
  assert.equal((await get(clan)).reputation, 5);
  assert.equal((await get(clan)).totalXp, 11);
  assert.equal((await get(board)).score, 11);
  assert.equal((await get(state)).progress.build, 1);
  assert.equal((await get(state)).buildings, 2);
  assert.ok((await get(clan)).achievements.includes('first_build'));
  await c.action('social.chat', {channel: 'clan', text: 'Dari dunia'});
  assert.equal((await get(chat)).lastSenderId, officer.uid);
  const incoming = await b.until(m => (m.player?.messages ?? m.messages)?.some(row => row.text === 'Dari dunia'));
  assert.ok((incoming.player?.messages ?? incoming.messages).some(row => row.text === 'Dari NChat'));
  assert.equal(JSON.stringify(incoming).includes(officer.uid), false);
  await a.action('clan.transfer', {uid: officer.wid});
  assert.equal((await get(chat)).ownerId, officer.uid);
  assert.equal((await get(leader.user)).clanRole, 'viceLeader');
  assert.equal((await get(clan)).leaderUid, officer.uid);
  for (const client of clients) client.socket.close();
  await server.stop();
  const again = await start(t, instance);
  const rejoined = await connect(t, again, builder);
  assert.equal(rejoined.state.world.buildings.b1.kind, 'farmPlot');
  assert.equal(rejoined.state.view.clans[id].members[builder.wid], 'Architect');
  assert.equal(rejoined.state.view.clans[id].totalXp, 12);
  assert.equal((await get(clan)).seasonXp, 12);
  assert.equal((await get(hall)).dailyWins, 1);
  assert.equal((await get(hall)).materials, 5);
  const newLeader = await connect(t, again, officer);
  await newLeader.action('clan.kick', {uid: builder.wid});
  assert.equal((await get(builder.user)).clanId, '');
  assert.equal((await member.get()).exists, false);
  assert.ok(!(await get(chat)).participants.includes(builder.uid));
  const removed = await rejoined.until(m => m.type === 'state' && m.player.clan === '');
  assert.equal(removed.player.world, 'public');
  await rejoined.action('realm.travel', {id: created.worldId}, true);
  await again.stop();
});

test('a legacy NChat guild keeps its identifiers, concurrent contributions and external role revocation', {timeout: 45000}, async t => {
  localOnly();
  const instance = randomUUID();
  const [owner, user] = await Promise.all([account(t), account(t)]);
  const clan = db.collection('clans').doc(), chat = db.collection('chats').doc();
  cleanup(t, instance, clan, chat);
  const membership = clan.collection('members').doc(user.uid);
  const at = new Date();
  const batch = db.batch();
  batch.create(clan, {id: clan.id, name: 'Pesisir', tag: 'PSR', leaderUid: owner.uid, totalXp: 905, memberCount: 2,
    reputation: 300, privacy: 'public', chatId: chat.id, seasonId: 'obsolete', seasonXp: 600, bannerUrl: 'https://example.test/clan.jpg'});
  batch.create(chat, {kind: 'group', name: 'Pesisir', participants: [owner.uid, user.uid], admins: [user.uid],
    clanId: clan.id, visibility: 'private', ownerId: owner.uid, pinnedMessageIds: ['existing']});
  for (const row of [owner, user]) {
    const role = row === owner ? 'leader' : 'officer';
    batch.create(clan.collection('members').doc(row.uid), {uid: row.uid, role, xp: 72, joinedAt: at});
    batch.update(row.user, {clanId: clan.id, clanTag: 'PSR', clanRole: role});
  }
  await batch.commit();
  const host = await start(t, instance);
  const online = await connect(t, host, user);
  assert.equal(online.state.view.clans[clan.id].level, 3);
  assert.equal(online.state.view.clans[clan.id].clanLevel, 1);
  const world = online.state.view.clans[clan.id].world;
  await online.action('realm.travel', {id: world});
  assert.equal((await get(clan)).chatId, chat.id);
  assert.equal((await get(clan)).seasonXp, 0);
  assert.equal((await get(clan)).bannerUrl, 'https://example.test/clan.jpg');
  assert.deepEqual((await get(chat)).pinnedMessageIds, ['existing']);
  await online.action('build.place', {kind: 'farmPlot', x: 0, z: 17});
  assert.equal((await get(clan)).totalXp, 915);
  assert.equal((await get(membership)).xp, 82);
  const mission = await get(clan.collection('guild').doc('hall'));
  assert.equal(mission.daily, 10);
  assert.equal(mission.weekly, 10);
  assert.equal((await get(clan)).reputation, 305);
  const revoke = db.batch();
  revoke.delete(membership);
  revoke.update(user.user, {clanId: '', clanRole: '', clanTag: ''});
  revoke.update(clan, {memberCount: 1});
  revoke.update(chat, {admins: [], participants: [owner.uid]});
  await revoke.commit();
  await online.action('clan.donate', {count: 50}, true);
  assert.equal((await get(clan.collection('world').doc('state'))).treasury, 0);
  assert.equal((await membership.get()).exists, false);
  const revoked = await online.until(m => m.type === 'state' && m.player.clan === '');
  assert.equal(revoked.player.items.gold, 75);
  assert.equal(revoked.player.world, 'public');
  await online.action('realm.travel', {id: world}, true);
  await host.stop();
});
