'use strict';

// USB test of the actual repository, standing transactions, profile invalidations and enforcement.
// Local sessions are provisioned in a fresh Nova database; Firebase and production are never contacted.
const assert = require('node:assert/strict');
const {execFile} = require('node:child_process');
const {once} = require('node:events');
const {mkdtempSync, mkdirSync, readFileSync, rmSync, writeFileSync} = require('node:fs');
const {createServer} = require('node:net');
const {tmpdir} = require('node:os');
const {join, resolve} = require('node:path');
const {createInterface} = require('node:readline');
const {promisify} = require('node:util');
const run = promisify(execFile);
const pkg = 'app.kumaanime.moderationqa';
const dir = mkdtempSync(join(tmpdir(), 'nova-moderation-'));
const apk = resolve(__dirname, '../build/moderation-qa/app/outputs/flutter-apk/app-debug.apk');
const frames = resolve(__dirname, '../build/moderation-qa/frames');
const bridge = createServer();
const port = 'tcp:38841';
process.env.NODE_ENV = 'test';
process.env.NOVA_DATABASE = join(dir, 'moderation.sqlite');
process.env.GCLOUD_PROJECT = 'demo-nova-nchat';
process.env.NOVA_NCHAT_OUTBOX = '0';
const {db} = require('../functions/lib/src/core/firebase.js');
const {nchatMessage} = require('../functions/lib/src/nchat/messages.js');
const {nchatStanding} = require('./nchat-standing.cjs');
const {readData} = require('./nova-access.cjs');
const {checkNChatSession} = require('./nchat-security.cjs');
const {Timestamp} = require('./nova-access-common.cjs');
const sessions = new Map(['moderator', 'member', 'reviewer'].map(uid => [uid, {
  uid, token: {uid, auth_time: Math.floor(Date.now() / 1000), sessionKey: 'pixel-qa', firebase: {sign_in_provider: 'password'}},
}]));
const eventOrder = ['denied', 'center', 'confirmation', 'dossier', 'enforced', 'notice', 'appeal', 'restored', 'done'];
let installed = false, reversed = false, socket, violation, unsubscribe, issued = 0, actorDenied = false;
const adb = async (...args) => (await run('adb', ['-d', ...args], {timeout: args[0] === 'install' ? 180000 : 40000})).stdout.trim();
async function call(uid, data) {
  const auth = sessions.get(uid);
  assert.ok(auth && auth.uid === data.owner);
  await checkNChatSession(auth.token);
  return nchatStanding.run({auth, data});
}
const get = () => call('member', {owner: 'member', action: 'get'});
const sendImage = () => nchatMessage.run({auth: sessions.get('member'), data: {owner: 'member', action: 'send',
  id: 'member_moderator', clientMessageId: 'send_image', message: {type: 'image', mediaUrl: 'https://example.org/photo.jpg'}}});

async function step(frame) {
  const {stage, pixels} = frame;
  assert.equal(stage, eventOrder.shift());
  if (pixels) {
    const file = Buffer.from(pixels, 'base64');
    assert.equal(file.toString('ascii', 1, 4), 'PNG');
    writeFileSync(join(frames, `${stage}.png`), file);
  }
  console.log(`Pixel: ${stage}`);
  switch (stage) {
    case 'denied': assert.equal(actorDenied, true); break;
    case 'confirmation': assert.equal((await get()).standing, 'all_good'); break;
    case 'enforced': {
      assert.equal(issued, 1);
      const state = await get();
      assert.equal(state.standing, 'limited');
      assert.deepEqual(state.restricted, ['images']);
      violation = state.violations[0].id;
      await assert.rejects(sendImage(), {code: 'permission-denied'});
      const inbox = await readData(db, sessions.get('member').token, {path: 'users/member/notifications'});
      const notice = inbox.docs[0].data;
      assert.equal(notice.kind, 'standing');
      assert.equal(notice.payload.violationId, violation);
      assert.equal(notice.payload.reason, 'Spam berulang');
      assert.equal(notice.payload.durationMinutes, '5');
      return {payload: notice.payload, time: notice.createdAt.$time[0] * 1000};
    }
    case 'appeal': {
      const appeal = (await get()).violations[0].appeal;
      assert.equal(appeal.status, 'pending');
      assert.equal(appeal.text, 'Mohon periksa lagi');
      const review = owner => call(owner, {owner, action: 'review', id: violation, reason: 'Bukti tidak cukup', decision: 'approved'});
      await assert.rejects(review('moderator'), {code: 'permission-denied'});
      await review('reviewer');
      break;
    }
    case 'done': {
      assert.equal((await get()).standing, 'all_good');
      assert.ok((await sendImage()).id);
      const {rows} = await call('reviewer', {owner: 'reviewer', action: 'work', queue: 'history', targetUid: 'member'});
      assert.deepEqual(rows.map(row => row.operation).sort(), ['appeal', 'review', 'violation']);
      assert.ok(rows.every(row => row.id === violation));
      break;
    }
  }
  return {};
}

async function exercise() {
  assert.match(readFileSync('/tmp/nova-pixel-qa.lock/owner', 'utf8'), /^nova-moderation\b/);
  const {stdout} = await run('aapt', ['dump', 'badging', apk], {maxBuffer: 8 * 1024 * 1024});
  assert.equal(/^package: name='([^']+)'/m.exec(stdout)?.[1], pkg);
  assert.match(stdout, /^application-debuggable/m);
  const model = await adb('shell', 'getprop', 'ro.product.model');
  assert.match(model, /^Pixel /);
  assert.equal(await adb('shell', 'am', 'get-current-user'), '0');
  assert.equal(await adb('shell', 'pm', 'list', 'packages', '--user', '0', pkg), '', 'Do not replace an existing QA install');
  console.log(model);
  mkdirSync(frames, {recursive: true});
  for (const uid of sessions.keys()) {
    await db.doc(`users/${uid}`).create({uid, role: uid === 'member' ? 'member' : 'moderator', anonymous: false,
      username: uid === 'member' ? 'selene' : uid, displayName: uid === 'member' ? 'Selene Moon' : uid, createdAt: Timestamp.now()});
  }
  await db.doc('chats/member_moderator').create({kind: 'direct', participants: ['member', 'moderator']});
  assert.match(await adb('install', '-R', '-t', '--user', '0', apk), /Success/);
  installed = true;
  bridge.listen(0, '127.0.0.1');
  await once(bridge, 'listening');
  await adb('reverse', '--no-rebind', port, `tcp:${bridge.address().port}`);
  reversed = true;
  const [[client], result] = await Promise.all([once(bridge, 'connection', {signal: AbortSignal.timeout(45000)}),
    adb('shell', 'am', 'start', '-W', '--user', '0', '-n', `${pkg}/app.kumaanime.MainActivity`)]);
  assert.match(result, /Status: ok/);
  socket = client;
  bridge.close();
  socket.setTimeout(30000, () => socket.destroy());
  unsubscribe = db.onChange(paths => {
    for (const path of paths) {
      if (path === 'users/member' || path === 'nchat_meta/moderation') {
        socket.write(JSON.stringify({changed: path === 'users/member' ? 'member' : 'moderator'}) + '\n');
      }
    }
  });
  for await (const line of createInterface({input: client})) {
    const frame = JSON.parse(line);
    if (frame.failure) throw new Error(`${frame.failure}\n${frame.at.join('\n')}`);
    const response = {id: frame.id};
    if (frame.stage) response.result = await step(frame);
    else {
      assert.ok(['moderator', 'member'].includes(frame.session));
      try {
        response.result = await call(frame.session, frame.data);
        if (frame.data.action === 'moderate') issued++;
      } catch (error) {
        if (frame.session !== 'member' || frame.data.action !== 'dashboard' || error.code !== 'permission-denied') throw error;
        actorDenied = true;
        response.error = error.code;
      }
    }
    socket.write(JSON.stringify(response) + '\n');
    if (frame.stage === 'done') break;
  }
  assert.deepEqual(eventOrder, []);
}

async function cleanup() {
  unsubscribe?.();
  socket?.destroy();
  if (bridge.listening) bridge.close();
  await db.terminate();
  rmSync(dir, {recursive: true, force: true});
  try {
    if (reversed) await adb('reverse', '--remove', port);
  } finally {
    if (installed) {
      assert.match(await adb('uninstall', '--user', '0', pkg), /Success/);
      console.log('Temporary QA package removed');
    }
  }
}
exercise().finally(cleanup).catch(error => { console.error(error); process.exitCode = 1; });
