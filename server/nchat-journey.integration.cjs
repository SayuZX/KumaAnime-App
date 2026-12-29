'use strict';

// Local Auth emulator, real SQLite store, gateway, sockets and device IME.
const assert = require('node:assert/strict');
const {randomUUID} = require('node:crypto');
const {execFile, execFileSync} = require('node:child_process');
const {promisify} = require('node:util');
const {mkdtempSync, mkdirSync, writeFileSync, rmSync} = require('node:fs');
const {createServer} = require('node:net');
const {tmpdir} = require('node:os');
const {join, resolve} = require('node:path');
const {createInterface} = require('node:readline');
const [serial, phase] = process.argv.slice(2);
assert.match(serial, /^emulator-\d+$/);
assert.match(phase, /^(before|after)$/);
assert.equal(process.env.GCLOUD_PROJECT, 'demo-nova-nchat');
assert.equal(process.env.FIREBASE_AUTH_EMULATOR_HOST, '127.0.0.1:9099');
const dir = mkdtempSync(join(tmpdir(), 'nova-journey-'));
const evidence = resolve(__dirname, '../output/nova-review', `paired-${phase}`);
mkdirSync(evidence, {recursive: true});
process.env.NOVA_DATABASE = join(dir, 'journey.sqlite');
const {gateway} = require('./nchat.cjs');
const {db, auth} = require('../functions/lib/src/core/firebase.js');
const {Timestamp} = require('./nova-access-common.cjs');
const {server, stopLive} = gateway({mode: 'active'});
const options = {timeout: 15000, maxBuffer: 8 * 1024 * 1024, encoding: 'buffer'};
const device = ['-s', serial];
const shell = (...args) => execFileSync('adb', [...device, 'shell', ...args], options).toString().trim();
const user = shell('am', 'get-current-user');
assert.match(user, /^[1-9]\d+$/);
assert.ok(shell('pm', 'list', 'users').includes(`UserInfo{${user}:nova-local-qa:`));
// ADB diagnostics must not block the gateway's delivery and typing sockets.
const run = promisify(execFile);
const adb = async (...args) => (await run('adb', [...device, ...args], options)).stdout;
const loopback = '127.0.0.1';
const host = 'http://127.0.0.1:9099/identitytoolkit.googleapis.com/v1';
const accounts = new Set();
async function seed(uid) {
  assert.match(uid, /^[A-Za-z0-9_-]{1,128}$/);
  const account = await auth.getUser(uid);
  assert.match(account.email, /^nova-journey-[0-9]+@example\.test$/);
  accounts.add(uid);
  const signup = await fetch(`${host}/accounts:signUp?key=demo`, {
    method: 'POST', headers: {'Content-Type': 'application/json'},
    body: JSON.stringify({email: `${randomUUID()}@example.test`, password: randomUUID(), returnSecureToken: true}),
  });
  assert.equal(signup.status, 200);
  const {localId: peer, idToken} = await signup.json();
  accounts.add(peer);
  for (const [who, name] of [[uid, 'Alya'], [peer, 'Nara Prameswari']]) {
    await db.doc(`users/${who}`).set({uid: who, nickname: name, displayName: name, username: name.split(' ')[0].toLowerCase(),
      role: 'member', anonymous: false, chatPolicyVersion: 2, createdAt: Timestamp.fromMillis(Date.UTC(2026, 8, 8)),
      ...(who === uid ? {xp: 157, level: 1, orbs: 98534, bio: 'Weekend watch parties and late-night playlists.',
        avatarDecorationId: 'wraith', customStatus: 'Looking for a new series', verified: true,
        badges: ['EARLY_SUPPORTER', 'BETA_TESTER', 'TRANSLATOR'], serverTag: 'otaku'} : {})});
  }
  const id = [uid, peer].sort().join('_');
  const ref = db.doc(`chats/${id}`);
  const start = Date.now() - 60 * 60 * 1000;
  const at = i => Timestamp.fromMillis(start + i * 60000);
  const history = ['Sudah sampai rumah?', 'Baru sampai. Kamu?', 'Aku juga. Mau lanjut nonton?', 'Aku baru selesai episode enam.', 'Besok ada episode baru.', 'Kita mulai jam delapan?'];
  const other = ['Klub Sinema Nusantara', 'Diskusi komik & ilustrasi', 'Kelas animasi', 'Tim penerjemah', 'Studio suara', 'Pembaca buku', 'Klub akhir pekan'];
  for (const [i, name] of other.entries()) {
    await db.doc(`chats/group-${uid}-${i}`).set({participants: [uid, peer], kind: 'group', name,
      ownerId: peer, admins: [peer], visibility: 'invite', subscriberCount: 2,
      lastMessage: ['Jadwal tayang minggu ini', 'Bab baru sudah terbit', 'Tautan kelas besok', 'Terima kasih!', 'Sampai besok', 'Bagaimana bab terakhir?', 'Sabtu pagi'][i],
      lastMessageAt: at(i === 0 ? 12 : 5 - i), lastMessageType: 'text', lastSenderId: uid, unread: {[uid]: 0}});
  }
  await ref.set({kind: 'direct', participants: [uid, peer], lastMessage: history.at(-1), lastMessageAt: at(10),
    lastMessageId: 'm5', lastSenderId: peer, lastMessageType: 'text', unread: {[uid]: 2, [peer]: 0}});
  for (const [i, text] of history.entries()) {
    await ref.collection('messages').doc(`m${i}`).set({type: 'text', senderId: [1, 3].includes(i) ? uid : peer, text, createdAt: at(i + 5)});
  }
  async function peerCall(route, data) {
    const response = await fetch(`http://${loopback}:38766/v2/${route}`, {
      method: 'POST', headers: {'Content-Type': 'application/json', Authorization: `Bearer ${idToken}`},
      body: JSON.stringify(route === 'data' ? data : {owner: peer, ...data}),
    });
    const body = await response.json();
    if (response.status !== 200) console.error('Journey failed', route, response.status, body.error?.code);
    assert.equal(response.status, 200);
    return body.result;
  }
  return async action => {
    if (action === 'catalog') {
      // Use a different group from the empty-media and revocation journey.
      const room = `group-${uid}-1`;
      await db.doc(`chats/${room}`).update({clanId: 'club', description: 'Movie nights and recommendations.'});
      for (const [i, type] of ['image', 'image', 'video'].entries()) {
        await db.doc(`chats/${room}/messages/media${i}`).set({type, senderId: peer, createdAt: at(i),
          mediaUrl: `https://media.invalid/title-${i}.${type === 'image' ? 'jpg' : 'mp4'}`});
      }
      const {feedKeys} = require('../functions/lib/src/requests/policy.js');
      for (const [i, [category, type, title, status]] of [
        ['anime', 'tv', 'The Paper Sky', 'pending'], ['series', 'series', 'Midnight Station', 'underReview'],
        ['music', 'music', 'Night Ride', 'processing'], ['film', 'movie', 'Southbound', 'completed'],
        ['manga', 'manga', 'The Last Letter', 'rejected'],
      ].entries()) {
        await db.doc(`content_requests/request${i}`).set({title, category, type, status, year: 2025,
          requesterId: peer, requesterName: 'Nara', createdAt: at(5-i), updatedAt: at(6-i), votes: 24-i,
          commentCount: i, priority: 'normal', progress: i === 2 ? 40 : 0, feedKeys: feedKeys(category, status, peer)});
      }
    } else if (action === 'verify') {
      const view = await peerCall('data', {path: `chats/${id}/messages`, order: [['createdAt', 'desc']], limit: 30});
      const replies = view.docs.filter(row => row.data.senderId === uid && row.data.text === 'Setuju, sampai nanti.');
      assert.equal(replies.length, 1);
      assert.equal(replies[0].data.replyToId, 'm5');
      const room = (await ref.get()).data();
      assert.equal(room.unread[uid], 0);
      assert.equal(room.unread[peer], 1);
      assert.equal(room.lastMessage, replies[0].data.text);
      console.log('Peer verified: reply target, single copy, preview, unread 0/1');
    } else if (action === 'concurrent') {
      for (const [i, text] of ['Aku siapkan camilan.', 'Sampai nanti!'].entries()) {
        await peerCall('nchatMessage', {action: 'send', id, clientMessageId: `peer-${i}`, message: {type: 'text', text}});
      }
    } else if (action === 'block' || action === 'unblock') {
      await peerCall('friendshipChange', {action, peer: uid});
    } else if (action === 'kick') {
      await peerCall('nchatSpace', {action: 'kick', id: `group-${uid}-0`, target: uid});
    } else if (action === 'rename') {
      await db.doc(`users/${peer}`).update({displayName: 'Nara Putri', nickname: 'Nara Putri', updatedAt: Timestamp.now()});
    } else if (action === 'delete') {
      await peerCall('nchatMessage', {action: 'delete', id, ids: ['m5']});
    } else {
      assert.fail('Unknown journey action');
    }
  };
}

const bridge = createServer(async socket => {
  let peer;
  try {
    for await (const line of createInterface({input: socket})) {
      const request = JSON.parse(line);
      assert.equal((await adb('shell', 'am', 'get-current-user')).toString().trim(), user);
      if (request.uid) peer = await seed(request.uid);
      else if (request.shot) {
        assert.match(request.shot, /^[a-z0-9-]+$/);
        const sample = ['inbox', 'keyboard', 'returned'].includes(request.shot);
        const [png, memory] = await Promise.all([
          adb('exec-out', 'screencap', '-p'),
          sample ? adb('shell', 'ps', '-A', '-o', 'USER,PID,RSS,NAME') : null,
        ]);
        assert.equal(png.subarray(1, 4).toString(), 'PNG');
        writeFileSync(join(evidence, `${request.shot}.png`), png);
        if (memory) {
          const process = memory.toString().split('\n').map(line => line.trim().split(/\s+/))
            .find(([owner, , , name]) => owner.startsWith(`u${user}_`) && name === 'app.kumaanime');
          assert.ok(process && Number(process[2]) > 0, 'Missing resident size for the QA process');
          writeFileSync(join(evidence, `memory-${request.shot}.log`), `TOTAL RSS: ${process[2]} KiB\n`);
        }
      } else if (request.input) {
        assert.ok(['Setuju, sampai nanti.', 'Draf lokal', 'Mika', 'Sinema'].includes(request.input));
        await adb('shell', 'input', 'text', request.input.replaceAll(' ', '%s'));
      } else if (request.action === 'back') await adb('shell', 'input', 'keyevent', 'KEYCODE_BACK');
      else await peer(request.action);
      socket.write('ok\n');
    }
  } catch (error) {
    console.error('Journey failed', error.name, error.code, error.stack?.split('\n').find(line => line.includes('integration.cjs')));
    socket.end('failed\n');
  }
});
async function close() {
  stopLive();
  server.close();
  bridge.close();
  for (const uid of accounts) await auth.deleteUser(uid).catch(error => console.error(error.code));
  await db.terminate();
  rmSync(dir, {recursive: true, force: true});
}
process.once('SIGTERM', close);
process.once('SIGINT', close);
server.listen(38766, loopback, () => bridge.listen(38767, loopback, () => console.log('Local journey ready')));
