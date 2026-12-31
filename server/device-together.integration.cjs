'use strict';

// Two disposable Android emulator profiles, Firebase Auth emulator, real Janus
// and coturn. No checkout, provider credentials, or production account access.
const assert = require('node:assert/strict');
const {randomUUID, createHash} = require('node:crypto');
const {execFile} = require('node:child_process');
const {promisify} = require('node:util');
const {once} = require('node:events');
const {createServer} = require('node:net');
const {mkdtempSync, mkdirSync, rmSync, writeFileSync, createReadStream} = require('node:fs');
const {tmpdir} = require('node:os');
const {join, resolve} = require('node:path');
const {createInterface} = require('node:readline');
const {setTimeout: delay} = require('node:timers/promises');
const {createBillingStore} = require('../tools/nova-billing-server/store.mjs');
const {createNovaServer} = require('../tools/nova-billing-server/server.mjs');
const run = promisify(execFile);
const host = '127.0.0.1';
const serials = process.argv.slice(2).filter(s => !s.startsWith('--'));
assert.equal(process.env.GCLOUD_PROJECT, 'demo-nova-nchat');
assert.equal(process.env.FIREBASE_AUTH_EMULATOR_HOST, `${host}:39199`);
assert.match(process.env.NOVA_JANUS_URL ?? '', /^ws:\/\/127\.0\.0\.1:\d+\/?$/);
assert.ok(process.env.NOVA_JANUS_SECRET && process.env.NOVA_TURN_SECRET);
assert.ok(!process.env.NOVA_DATABASE && !process.env.GOOGLE_APPLICATION_CREDENTIALS);
assert.ok(serials.length === 2 && new Set(serials).size === 2 && serials.every(s => /^emulator-\d+$/.test(s)));
const pkg = 'app.kumaanime.togetherqa';
const output = resolve(__dirname, '../build/together-qa');
const apk = join(output, 'app/outputs/flutter-apk/app-debug.apk');
const dir = mkdtempSync(join(tmpdir(), 'nova-together-'));
process.env.NOVA_DATABASE = join(dir, 'chat.sqlite');
process.env.NOVA_MEDIA_DIR = join(dir, 'media');
process.env.NOVA_NCHAT_OUTBOX = '0';
const {gateway} = require('./nchat.cjs');
const {nchatCallRoom} = require('./call-rooms.cjs');
const {db, auth} = require('../functions/lib/src/core/firebase.js');
const {server, stopLive} = gateway({mode: 'active'});
const store = createBillingStore({dbPath: join(dir, 'billing.sqlite'), catalogPath: join(dir, 'tiers.json')});
const members = [];
let billing, stopRooms;
const listen = async service => {
  service.listen(0, host);
  await once(service, 'listening');
  return service.address().port;
};
const timeout = ms => AbortSignal.timeout(ms);

async function setup(serial, name) {
  const adb = async (...args) => (await run('adb', ['-s', serial, ...args], {
    timeout: args[0] === 'install' || args[1] === 'sha256sum' ? 240000 : 60000,
  })).stdout.trim();
  assert.equal(await adb('shell', 'getprop', 'ro.boot.qemu'), '1');
  const user = await adb('shell', 'am', 'get-current-user');
  assert.match(user, /^[1-9]\d*$/);
  assert.ok((await adb('shell', 'pm', 'list', 'users')).includes(`UserInfo{${user}:nova-together-qa:`));
  const installed = (await adb('shell', 'pm', 'list', 'packages', '--user', user, pkg)).includes(`package:${pkg}`);
  assert.equal(installed, process.argv.includes('--installed'), 'Install fresh, or pass --installed for an identical isolated QA binary');
  if (installed) {
    const path = (await adb('shell', 'pm', 'path', '--user', user, pkg)).replace(/^package:/, '');
    assert.match(path, /^\/data\/app\/[\w/.+=~-]+\/base\.apk$/);
    const hash = createHash('sha256');
    for await (const chunk of createReadStream(apk)) hash.update(chunk);
    assert.equal((await adb('shell', 'sha256sum', path)).split(' ')[0], hash.digest('hex'));
    await adb('shell', 'am', 'force-stop', '--user', user, pkg);
  }
  const password = randomUUID();
  const email = `${randomUUID()}@example.test`;
  const {uid} = await auth.createUser({email, password, emailVerified: true});
  const bridge = createServer();
  const account = {uid, bridge, serial, adb, user, ports: []};
  members.push(account);
  await db.doc(`users/${uid}`).create({uid, role: 'member', nickname: name, displayName: name,
    anonymous: false, chatPolicyVersion: 2});
  await db.doc(`entitlements/${uid}`).create({tierId: 'premium', activeUntil: Date.now() + 3600000});
  if (!installed) {
    assert.match(await adb('install', '-R', '-t', '-g', '--user', user, apk), /Success/);
    account.installed = true;
  }
  const port = await listen(bridge);
  for (const [source, target] of [[38763, port], [38766, server.address().port], [38767, billing.address().port], [39199, 39199]]) {
    await adb('reverse', '--no-rebind', `tcp:${source}`, `tcp:${target}`);
    account.ports.push(source);
  }
  const launch = () => adb('shell', 'am', 'start', '--user', user, '-n', `${pkg}/app.kumaanime.MainActivity`);
  console.log(name, 'launching isolated app');
  const [[socket], launched] = await Promise.all([once(bridge, 'connection', {signal: timeout(180000)}), launch()]);
  assert.ok(!launched.includes('Error:'), 'Cannot start QA activity');
  console.log(name, 'connected to QA bridge');
  account.socket = socket;
  socket.on('error', () => socket.destroy());
  const lines = createInterface({input: socket})[Symbol.asyncIterator]();
  const act = async (action, fields = {}) => {
    const timer = setTimeout(() => socket.destroy(), 120000);
    try {
      socket.write(`${JSON.stringify({action, ...fields})}\n`);
      const line = await lines.next();
      assert.ok(!line.done, `${name}: disconnected during ${action}`);
      const result = JSON.parse(line.value);
      assert.ok(!result.failed, `${name}: ${action} ${result.failed} ${result.at}`);
      console.log(name, action, result.id ? 'created' : result);
      return result;
    } finally { clearTimeout(timer); }
  };
  const frame = async label => {
    const image = await run('adb', ['-s', serial, 'exec-out', 'screencap', '-p'], {encoding: 'buffer', maxBuffer: 8192000});
    mkdirSync(join(output, 'frames'), {recursive: true});
    writeFileSync(join(output, 'frames', `${label}.png`), image.stdout);
  };
  assert.equal((await act('login', {uid, email, password})).premium, true);
  return {uid, act, adb, launch, frame};
}

// UI automation is opt-in and restricted to this disposable Android 37 AVD.
// Exercise the actual chooser; no permission/AppOps changes or saved tokens.
async function consent(adb) {
  assert.equal(await adb('shell', 'getprop', 'ro.boot.qemu.avd_name'), 'TogetherQA1');
  assert.equal(await adb('shell', 'getprop', 'ro.build.version.sdk'), '37');
  const tap = async (label, first = false) => {
    await delay(first ? 1800 : 650);
    const xml = await adb('exec-out', 'uiautomator', 'dump', '/dev/tty');
    const node = xml.match(new RegExp(`<node [^>]*text="${label}"[^>]*>`))?.[0];
    assert.ok(node && /package="com.android.systemui"/.test(node), `Missing system option ${label}`);
    if (first) assert.ok(xml.includes('Nova Together QA'), 'Unexpected projection owner');
    const [, left, top, right, bottom] = node.match(/bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"/).map(Number);
    await adb('shell', 'input', 'tap', String((left + right) >> 1), String((top + bottom) >> 1));
  };
  await tap('Share one app', true);
  await tap('Share entire screen');
  await tap('Share screen');
}

async function exercise() {
  const {stdout} = await run('aapt', ['dump', 'badging', apk], {maxBuffer: 8000000});
  assert.equal(/^package: name='([^']+)'/m.exec(stdout)?.[1], pkg);
  assert.match(stdout, /^application-debuggable/m);
  const port = await listen(server);
  stopRooms = nchatCallRoom.start();
  billing = createNovaServer({store, watchAuthority: `http://${host}:${port}/internal/watch`,
    verifyIdToken: async header => ({uid: (await auth.verifyIdToken(header.slice(7))).uid, anonymous: false})});
  await listen(billing);
  const a = await setup(serials[0], 'Rina');
  const b = await setup(serials[1], 'Hana');
  const participants = [a.uid, b.uid];
  const channels = process.argv.includes('--clan') ? [true] : process.argv.includes('--group') ? [false] : [false, true];
  for (const channel of channels) {
    const group = randomUUID();
    if (channel) {
      const clanId = randomUUID();
      await db.doc(`clans/${clanId}`).create({leaderUid: a.uid, chatId: group});
      for (const uid of participants) {
        await db.doc(`users/${uid}`).update({clanId});
        await db.doc(`clans/${clanId}/members/${uid}`).create({uid, role: uid === a.uid ? 'leader' : 'member'});
      }
      await db.doc(`chats/${group}`).create({kind: 'group', clanId, participants, ownerId: a.uid});
    } else {
      await db.doc(`chats/${group}`).create({kind: 'group', participants, ownerId: a.uid});
    }
    const {id} = await a.act('create', {group, video: !channel, channel, peer: b.uid});
    for (const peer of [a,b]) assert.equal((await peer.act('join', {group, id})).ready, true);
    const peers = await Promise.all([a,b].map(peer => peer.act('remote', {video: !channel})));
    assert.deepEqual(peers.map(peer => peer.host), [true, false]);
    if (!channel) {
      assert.ok(peers.every(peer => peer.width > 0 && peer.height > 0));
      await a.frame('video');
    }
    assert.equal((await a.act('talk')).mic, true);
    if (channel) {
      await a.frame('voice');
      assert.equal((await a.act('camera')).camera, true);
      assert.ok((await b.act('remote', {video: true})).width > 0);
      if (process.argv.includes('--capture')) {
        console.log('Requesting Android system picker on the first emulator');
        const [result] = await Promise.all([a.act('project', {audio: true}),
          process.argv.includes('--qa-consent') ? consent(a.adb) : null]);
        assert.equal(result.sharing, true);
        const presentation = await b.act('remote', {share: true});
        assert.equal(presentation.sharing, true);
        await b.frame('sharing');
        assert.equal((await a.act('pauseShare')).paused, true);
        assert.equal((await a.act('pauseShare')).paused, false);
        assert.equal((await a.act('project')).sharing, false);
      }
      if (process.argv.includes('--watch')) {
        const items = [
          {contentId: 'commonsfilm:145780368', unitId: 'film'},
          {contentId: 'commonsanime:38914840', unitId: 'film'},
          {contentId: 'commonsdrama:68630790', unitId: '6'},
        ];
        for (const movie of items) {
          console.log('catalog playback', movie.contentId);
          await a.act('watch', movie);
          if (movie === items[0]) await b.act('watch', movie);
          await a.act('play');
          const times = await Promise.all([a,b].map(peer => peer.act('progress')));
          assert.ok(times.every(row => row.viewers === 2 && row.ms > 0));
          await a.frame(movie.contentId.split(':')[0]);
        }
      }
    }
    await a.adb('shell', 'input', 'keyevent', 'KEYCODE_HOME');
    await delay(3800);
    assert.equal((await b.act('remote')).ready, true);
    assert.match(await a.adb('shell', 'dumpsys', 'activity', 'services', pkg), /isForeground=true/);
    await a.launch();
    await a.act('transfer');
    await b.act('host');
    assert.equal((await b.act('leave')).ended, true);
    await a.act('host');
    assert.equal((await a.act('leave')).ended, true);
    console.log(channel ? 'clan channel passed' : 'group video passed');
  }
}

exercise().catch(error => { console.error(error); process.exitCode = 1; }).finally(async () => {
  for (const peer of members) {
    peer.socket?.destroy();
    peer.bridge.close();
    for (const port of peer.ports) await peer.adb('reverse', '--remove', `tcp:${port}`);
    if (peer.installed) await peer.adb('uninstall', '--user', peer.user, pkg);
    else await peer.adb('shell', 'am', 'force-stop', '--user', peer.user, pkg);
    await auth.deleteUser(peer.uid);
  }
  stopRooms?.();
  stopLive();
  server.close();
  billing?.close();
  store.close();
  await db.terminate();
  rmSync(dir, {recursive: true, force: true});
});
