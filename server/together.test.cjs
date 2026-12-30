'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const {mkdtempSync, rmSync} = require('node:fs');
const {tmpdir} = require('node:os');
const {join} = require('node:path');
const directory = mkdtempSync(join(tmpdir(), 'nova-together-'));
process.env.NOVA_DATABASE = join(directory, 'watch.sqlite');
const {db} = require('../functions/lib/src/core/firebase.js');
const {ContentEngine} = require('./content_engine/core/engine.cjs');
const {moderate, observe, verifyRequests} = require('./content_engine/admin.cjs');
const {rulePath} = require('./content_engine/request-matches.cjs');
const {allow} = require('./nova-access-common.cjs');
const {readData, commitData} = require('./nova-access.cjs');
const {novaProgression} = require('./progression.cjs');
const {createTogether} = require('./together.cjs');

const start = Date.UTC(2026, 11, 10, 10);
const grant = {tierId: 'premium', lifetime: true, sandbox: false};
const denied = {code: 'permission-denied'};
const premium = {...denied, message: 'premium_required'};
const invalid = {code: 'invalid-argument'};
const stale = {code: 'aborted', message: 'together_stale'};
const episode = unitId => ({contentId: 'series:cinema', unitId: String(unitId)});
let serial = 0;

test.after(async () => {
  await db.terminate();
  rmSync(directory, {recursive: true, force: true});
});

async function fixture(t) {
  t.mock.timers.enable({apis: ['Date'], now: start});
  const id = `room${++serial}`;
  const hub = {id, people: new Map()};
  const room = {rootId: `chat${serial}`, expiresAt: start + 86_400_000};
  const chat = db.doc(`chats/${room.rootId}`);
  const members = ['host', 'guest', 'copilot'].map(role => `${id}_${role}`);
  await chat.set({kind: 'group', participants: members});
  await db.doc(`nchat_call_rooms/${id}`).set(room);
  for (const uid of members) {
    await db.doc(`users/${uid}`).set({uid, username: uid, role: 'member', xp: 0, anonymous: false});
    await db.doc(`entitlements/${uid}`).set(grant);
  }
  const alerts = [], calls = [];
  const provider = {
    id: 'series', name: 'Series', kinds: ['series'], site: 'https://example.org/', hosts: ['example.org'],
    license: 'CC0', search: async () => ({items: [], more: false}),
    detail: async ({id}) => ({id: `series:${id}`, title: 'Dawn', kind: 'series'}),
    async resolve({unitId, id}) {
      calls.push({unitId, id});
      if (provider.gate) await provider.gate();
      const source = {url: 'https://example.org/movie?access=private', format: 'webm', license: 'CC0'};
      return {id: unitId, durationSeconds: 1200, sources: [source], ...provider.overrides};
    },
  };
  const engine = new ContentEngine({db, providers: [provider], moderate, observe, verifyRequests});
  const service = createTogether({db,
    async authorize(ctx, id) {
      const room = await ctx.data(`nchat_call_rooms/${id}`);
      allow(room && room.expiresAt > Date.now());
      const chat = await ctx.data(`chats/${room.rootId}`);
      allow(chat.participants.includes(ctx.uid));
      return {room, chat};
    },
    role: (peer, {chat}) => chat.demoted === peer.uid ? 'member' : peer.role,
    async resolve({contentId, unitId}) {
      const response = await engine.public({action: 'resolve', id: contentId, unitId});
      return response.result;
    },
    async notify(peer, current) { alerts.push({uid: peer.uid, current}); },
  });
  await service.restore(hub);
  function attach(uid, role, target = hub) {
    const peer = {uid, hub: target, room, role, claims: {uid, firebase: {sign_in_provider: 'password'}},
      up: true, authorized: true, expires: start + 86_400_000};
    target.people.set(uid, peer);
    return peer;
  }
  const [host, guest, co] = members.map((uid, i) => attach(uid, ['host', 'member', 'coHost'][i]));
  const run = (peer, command, fields = {}) => service.command(peer, {command, ...fields});
  const change = (peer, command, fields = {}) => run(peer, command, {revision: service.state(peer).revision, ...fields});
  const ready = peer => change(peer, 'ready', {enable: true});
  const select = () => change(host, 'select', episode(1));
  const play = (countdown = 0) => change(host, 'play', {position: 0, countdown});
  const tick = ms => t.mock.timers.tick(ms);
  return {service, host, guest, co, hub, room, chat, calls, alerts, provider, attach, run, change, ready, select, play, tick,
    record: db.doc(`nchat_together/${id}`)};
}

test('server-time countdown, seek, pause and speed agree for late peers and reject stale controls', async t => {
  const {service, host, guest, co, change, select, play, tick, alerts} = await fixture(t);
  assert.deepEqual(service.state(guest), {serverTime: start, revision: 0, current: null, position: 0, playing: false,
    startsAt: 0, speed: 1, ready: [], buffering: [], queue: []});
  const selected = await select();
  assert.deepEqual(alerts, [{uid: host.uid, current: selected.current}]);
  assert.equal(selected.revision, 1);
  const launch = await play(5);
  assert.equal(launch.startsAt, start + 5000);
  assert.equal(launch.playing, true);
  tick(3000);
  assert.equal(service.state(guest).position, 0);
  const seek = await change(co, 'seek', {position: 9000});
  assert.equal(seek.startsAt, launch.startsAt);
  tick(3000);
  const faster = await change(host, 'speed', {speed: 1.5});
  assert.equal(faster.position, 10000);
  assert.equal(faster.startsAt, 0);
  tick(2011);
  assert.equal(service.state(guest).position, 13016);
  await assert.rejects(change(co, 'pause', {position: 7, revision: seek.revision}), stale);
  const paused = await change(co, 'pause', {position: 13010});
  tick(50000);
  assert.deepEqual(service.state(guest), {...paused, serverTime: start + 58011});
  assert.equal((await change(host, 'seek', {position: 93000})).position, 93000);
  const ended = await change(co, 'end');
  assert.equal(ended.current, null);
  assert.equal(ended.speed, 1);
  assert.equal(ended.playing, false);
  await assert.rejects(play(), {code: 'failed-precondition'});
});

test('collaborative voting is per account, stable on ties and revalidated on advance', async t => {
  const {service, host, guest, co, run, change, select, ready, calls, alerts, provider, tick} = await fixture(t);
  const first = await select();
  await ready(guest);
  const one = await run(guest, 'enqueue', episode(2));
  assert.equal(one.queue[0].voted, true);
  assert.equal(one.queue[0].votes, 1);
  assert.equal(service.state(host).queue[0].voted, false);
  const next = await run(co, 'enqueue', episode(3));
  const {key} = next.queue[1];
  assert.deepEqual(Object.keys(next.queue[1]).sort(), ['contentId', 'key', 'unitId', 'voted', 'votes']);
  assert.equal((await run(guest, 'vote', {key})).queue[0].key, key);
  assert.equal((await run(guest, 'vote', {key})).queue[1].key, key);
  await run(host, 'vote', {key});
  await assert.rejects(run(guest, 'enqueue', episode(3)), {code: 'already-exists'});
  await assert.rejects(run(guest, 'remove', {key}), denied);
  await assert.rejects(change(guest, 'advance'), denied);
  assert.equal(calls.length, 4);
  provider.overrides = {sources: []};
  await assert.rejects(change(host, 'advance'), denied);
  assert.equal(service.state(host).revision, first.revision);
  provider.overrides = {};
  tick(7500);
  const advanced = await change(co, 'advance');
  assert.equal(advanced.current.key, key);
  assert.equal(advanced.position, 0);
  assert.deepEqual(advanced.ready, []);
  assert.equal(alerts.length, 2);
  assert.deepEqual((await run(guest, 'history')).history, [{...episode(3), at: start + 7500}, {...episode(1), at: start}]);
  const removed = await run(host, 'remove', {key: one.queue[0].key});
  assert.deepEqual(removed.queue, []);
  await assert.rejects(run(host, 'vote', {key}), {code: 'not-found'});
});

test('presence is opt-in, scoped to a live connection and never advances the shared revision', async t => {
  const {service, guest, host, hub, ready, select, play, attach, change, tick, provider} = await fixture(t);
  await select();
  await assert.rejects(change(guest, 'buffer', {enable: true}), denied);
  await ready(host);
  const launch = await play();
  await assert.rejects(change(guest, 'ready', {enable: true, revision: 1}), stale);
  await ready(guest);
  const buffering = await change(guest, 'buffer', {enable: true});
  assert.equal(buffering.revision, launch.revision);
  assert.deepEqual(buffering.ready, [host.uid, guest.uid]);
  assert.deepEqual(service.state(host).buffering, [guest.uid]);
  tick(2000);
  assert.equal(service.state(host).position, 2000);
  await change(guest, 'ready', {enable: false});
  assert.deepEqual(service.state(host).buffering, []);
  provider.overrides = {expiresAt: Date.now() + 500};
  await ready(guest);
  tick(500);
  assert.deepEqual(service.state(host).ready, [host.uid]);
  service.leave(host);
  hub.people.delete(host.uid);
  guest.role = 'host';
  const migrated = await change(guest, 'seek', {position: 28000});
  const replacement = attach(host.uid, 'member');
  assert.deepEqual(service.state(replacement), migrated);
  await assert.rejects(change(host, 'end'), denied);
  await assert.rejects(change(replacement, 'end'), denied);
});

test('recovery preserves queue, clock and room-only history without sharing URLs or restoring presence', async t => {
  const {service, host, guest, hub, record, attach, ready, select, play, run, tick} = await fixture(t);
  await select();
  await ready(host);
  await run(guest, 'enqueue', episode(2));
  await play(3);
  tick(27000);
  const restarted = {id: hub.id, people: new Map()};
  await service.restore(restarted);
  const reconnect = attach(guest.uid, 'host', restarted);
  const live = service.state(reconnect);
  assert.deepEqual(live.ready, []);
  assert.equal(live.position, 24000);
  assert.equal(live.queue[0].voted, true);
  const saved = (await record.get()).data();
  assert.doesNotMatch(JSON.stringify([saved, live]), /https?:|access=private|license|example\.org/);
  const claims = guest.claims;
  await assert.rejects(readData(db, claims, {path: record.path}), denied);
  await assert.rejects(commitData(db, claims, {writes: [{op: 'set', path: record.path, data: {playing: false}}]}), denied);
  const unrelated = {id: `${hub.id}_other`, people: new Map()};
  await service.restore(unrelated);
  assert.equal(service.state(attach(guest.uid, 'member', unrelated)).current, null);
  const history = await run(reconnect, 'history');
  assert.deepEqual(history.history, [{...episode(1), at: start}]);
  tick(86_400_000);
  await service.maintain();
  assert.equal((await record.get()).exists, false);
  assert.equal(service.state(reconnect).current, null);
});

test('Premium, standing, personal-chat restrictions and live membership precede provider access', async t => {
  const {host, guest, room, chat, calls, select, run, change} = await fixture(t);
  const entitlement = db.doc(`entitlements/${host.uid}`);
  for (const override of [{sandbox: true}, {revokedAt: start}, {status: 'refunded'}, {lifetime: false, activeUntil: start}]) {
    await entitlement.set({...grant, ...override});
    await assert.rejects(select(), premium);
  }
  await entitlement.set(grant);
  await db.doc(`users/${host.uid}`).update({standing: 'limited'});
  await assert.rejects(select(), denied);
  await db.doc(`users/${host.uid}`).update({standing: 'all_good'});
  await chat.update({kind: 'direct'});
  await assert.rejects(select(), denied);
  await chat.update({kind: 'group', participants: [guest.uid]});
  await assert.rejects(select(), denied);
  await chat.update({participants: [host.uid, guest.uid]});
  await assert.rejects(change(guest, 'select', episode(1)), denied);
  host.up = false;
  await assert.rejects(select(), denied);
  host.up = true;
  host.expires = start;
  await assert.rejects(select(), denied);
  host.expires = room.expiresAt;
  assert.deepEqual(calls, []);
  await select();
  await db.doc(`entitlements/${guest.uid}`).delete();
  await assert.rejects(run(guest, 'history'), premium);
  await assert.rejects(change(guest, 'ready', {enable: true}), premium);
  await assert.rejects(run(guest, 'enqueue', episode(2)), premium);
  assert.equal(calls.length, 1);
});

test('a delayed provider cannot pin SQLite or publish after replacement, expiry or revocation', {timeout: 2500}, async t => {
  const {service, select, host, guest, provider, alerts, record, tick, attach, chat} = await fixture(t);
  const entitlement = db.doc(`entitlements/${host.uid}`);
  const delayed = async work => {
    const started = Promise.withResolvers(), release = Promise.withResolvers();
    provider.gate = () => {
      started.resolve();
      return release.promise;
    };
    try {
      const pending = select();
      await started.promise;
      await work();
      release.resolve();
      await assert.rejects(pending, denied);
    } finally {
      release.resolve();
      delete provider.gate;
    }
  };
  await delayed(() => chat.update({demoted: host.uid}));
  await chat.update({demoted: ''});
  await delayed(() => entitlement.delete());
  await entitlement.set(grant);
  await delayed(async () => { host.expires = Date.now() + 1; tick(1); });
  host.expires = start + 60000;
  await delayed(async () => attach(host.uid, 'host'));
  assert.equal((await record.get()).exists, false);
  assert.deepEqual(alerts, []);
  assert.equal(service.state(guest).revision, 0);
});

test('delayed readiness tolerates concurrent voting but not episode switches or withdrawn rights', async t => {
  const {service, select, host, guest, provider, ready, run, change} = await fixture(t);
  await select();
  const {queue: [candidate]} = await run(host, 'enqueue', episode(2));
  async function race(work) {
    const started = Promise.withResolvers(), release = Promise.withResolvers();
    provider.gate = () => {
      started.resolve();
      return release.promise;
    };
    const pending = ready(guest);
    await started.promise;
    delete provider.gate;
    try { await work(); } finally { release.resolve(); }
    return pending;
  }
  const joined = await race(() => run(host, 'vote', {key: candidate.key}));
  assert.deepEqual(joined.ready, [guest.uid]);
  await assert.rejects(race(() => change(host, 'advance')), stale);
  assert.deepEqual(service.state(host).ready, []);
  const rule = db.doc(rulePath('series:cinema'));
  try {
    await assert.rejects(race(() => rule.set({contentId: 'series:cinema', status: 'active', hidden: true})),
      {code: 'not-found'});
  } finally { await rule.delete(); }
  assert.deepEqual(service.state(host).ready, []);
});

test('the resolver enforces playable normalized units and moderated titles on each readiness check', async t => {
  const {service, host, guest, ready, provider, select, alerts} = await fixture(t);
  for (const patch of [{playable: false}, {drm: true}, {release: start + 1}, {expiresAt: start},
    {sources: [{url: 'https://wrong.example/video', format: 'webm', license: 'CC0'}]},
    {sources: [{url: 'https://example.org/video', format: 'webm', license: ''}]}]) {
    provider.overrides = patch;
    await assert.rejects(select(), denied);
  }
  assert.deepEqual(alerts, []);
  provider.overrides = {};
  await select();
  const rule = db.doc(rulePath('series:cinema'));
  await rule.set({contentId: 'series:cinema', status: 'active', hidden: true});
  try {
    await assert.rejects(ready(guest), {code: 'not-found'});
    assert.deepEqual(service.state(host).ready, []);
  } finally { await rule.delete(); }
});

test('strict wire shapes reject injected identities, URLs, quota claims and invalid timestamps', async t => {
  const {service, host, guest, run, select, calls} = await fixture(t);
  for (const fields of [{contentId: 'https://example.org/code', unitId: 'film'},
    {...episode(1), unitId: 'https://example.org/file'}, {...episode(1), url: 'https://example.org/file'},
    {...episode(1), role: 'host'}, {...episode(1), uid: guest.uid}, {...episode(1), unitId: 'file%3Asecret'}]) {
    await assert.rejects(run(host, 'select', {revision: 0, ...fields}), invalid);
  }
  assert.deepEqual(calls, []);
  await select();
  for (const operation of [null, {}, {command: '__proto__'}, {command: 'ready', enable: true},
    {command: 'ready', revision: 1, enable: true, xp: 10}, {command: 'buffer', revision: 1, enable: 1},
    {command: 'play', revision: 1, position: 0, countdown: 11}, {command: 'play', revision: 1, position: 0},
    {command: 'seek', revision: 1, position: -1}, {command: 'pause', revision: 1, position: 1.5},
    {command: 'seek', revision: 1, position: Number.MAX_SAFE_INTEGER}, {command: 'speed', revision: 1, speed: 2.1},
    {command: 'speed', revision: 1, speed: NaN}]) {
    await assert.rejects(service.command(host, operation), invalid);
  }
  assert.equal(service.state(host).revision, 1);
});

test('failed resolves count against account limits across reconnects without blocking other members', async t => {
  const {service, provider, host, guest, select, attach, calls, tick} = await fixture(t);
  provider.overrides = {playable: false};
  for (let i = 0; i < 8; i++) await assert.rejects(select(), denied);
  const replacement = attach(host.uid, 'host');
  const operation = {command: 'select', ...episode(1), revision: 0};
  await assert.rejects(service.command(replacement, operation), {code: 'resource-exhausted'});
  assert.equal(calls.length, 8);
  provider.overrides = {};
  await service.command(guest, {command: 'enqueue', ...episode(2)});
  tick(60000);
  assert.equal((await service.command(replacement, operation)).revision, 1);
});

test('participation requires two live, ready accounts on advancing media, not a seek or reconnect gap', async t => {
  const {service, host, guest, ready, select, play, tick, change} = await fixture(t);
  const totals = db.doc(`nova_rank/user/total/${host.uid}`);
  const pulse = async () => { await service.pulse(host); await service.pulse(guest); };
  const seconds = async n => {
    for (let i = 0; i < n; i += 5) { tick(5000); await pulse(); }
  };
  await select();
  await ready(host);
  await play(10);
  await pulse();
  await seconds(30);
  await ready(guest);
  await pulse();
  await seconds(10);
  await change(guest, 'buffer', {enable: true});
  await seconds(30);
  await change(guest, 'buffer', {enable: false});
  await seconds(10);
  tick(30000);
  await pulse();
  await change(host, 'seek', {position: 1100000});
  await seconds(10);
  await change(host, 'pause', {position: 1100000});
  await seconds(30);
  assert.equal((await totals.get()).exists, false);
  await play(10);
  await pulse();
  await seconds(30);
  const earned = (await totals.get()).get('togetherMillis');
  assert.equal(earned, 15000);
  await db.doc(`entitlements/${guest.uid}`).delete();
  await seconds(30);
  assert.equal((await totals.get()).get('togetherMillis'), earned);
  await db.doc(`entitlements/${guest.uid}`).set(grant);
  await change(host, 'seek', {position: 1200000});
  await seconds(30);
  assert.equal((await totals.get()).get('togetherMillis'), earned);
});

test('shared attendance unlocks real progression and the weekly quest once without fabricating episode awards', async t => {
  const {service, host, guest, co, ready, select, play, tick} = await fixture(t);
  const request = (action, extra = {}) => novaProgression.run({auth: {uid: host.uid, token: host.claims},
    data: {owner: host.uid, action, ...extra}});
  await select();
  await ready(host);
  await ready(guest);
  await play();
  const pulse = () => Promise.all([service.pulse(host), service.pulse(guest), service.pulse(co)]);
  await pulse();
  for (let i = 0; i < 121; i++) { tick(5000); await pulse(); }
  const get = async uid => (await db.doc(`nova_rank/user/total/${uid}`).get()).data();
  const totals = await get(host.uid);
  assert.equal(totals.togetherMillis, 600000);
  assert.equal((await get(guest.uid)).togetherMillis, 600000);
  assert.equal(await get(co.uid), undefined);
  assert.equal(totals.watch, undefined);
  assert.equal(totals.earned, undefined);
  assert.equal((await db.doc(`users/${host.uid}`).get()).get('xp'), 0);
  assert.ok((await db.doc(`quest_states/${host.uid}`).get()).get('progressionAt'));
  const state = await request('state');
  const achievement = state.achievements.find(row => row.id === 'together');
  assert.equal(achievement.completed, true);
  assert.equal(achievement.claimable, true);
  const mission = (await request('badges')).missions.find(row => row.id === 'together');
  assert.equal(mission.eligible, true);
  await Promise.all([1, 2].map(() => request('claim', {key: achievement.key})));
  await Promise.all([1, 2].map(() => request('claimBadgeEvent', {key: mission.key})));
  assert.equal((await request('state')).xp, state.xp + achievement.reward.xp + mission.xp);
  assert.equal((await get(host.uid)).rewardXp, achievement.reward.xp + mission.xp);
  assert.equal((await get(guest.uid)).earned, undefined);
  await assert.rejects(commitData(db, guest.claims, {writes: [{op: 'set', path: `nova_rank/user/total/${guest.uid}`,
    data: {togetherMillis: 86400000}}]}), denied);
});
