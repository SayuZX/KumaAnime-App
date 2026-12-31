'use strict';

// Called by device-media.integration.cjs <sender> <receiver> <fixtures> --playback.
// Both AVDs use mediaqa.init.gradle. The MOV fixture is HEVC/AAC; the MP4 is
// H.264/AAC with at least 14 seconds and four encrypted chunks.
const assert = require('node:assert/strict');
const {createHash} = require('node:crypto');
const {readFileSync, writeFileSync} = require('node:fs');
const {join} = require('node:path');
const {execFileSync} = require('node:child_process');

async function exercisePlayback({first, second, a, b, attach, transfer, requests, until, adb, evidence, db, source}) {
  let sender = await attach(first, a);
  let receiver = await attach(second, b);
  const send = async (room, name, options = {}) => {
    const type = name.endsWith('jpg') ? 'image' : 'video';
    return {...await sender.call('send', {room, name, type, ...options}), room, name, type};
  };
  async function publish(item) {
    const state = await until('publish', () => sender.call('state', item), status => {
      assert.ok(!status.failure || status.phase === 'queued', `${item.room}/${item.name}: ${status.failure}`);
      return status.message && !status.pending;
    });
    const record = transfer(item.id);
    assert.equal(record.published, 1);
    assert.equal(record.messageId, state.message);
    const message = await db.doc(`chats/${item.room}/messages/${state.message}`).get();
    assert.equal(message.get('mediaUrl'), `https://media.nchat.invalid/v1/${item.id}`);
    assert.equal(message.get('fileSize'), state.bytes);
    if (state.quality === 'original') assert.equal(state.checksum,
      createHash('sha256').update(readFileSync(join(source, item.name))).digest('hex'));
    return {...item, ...state};
  }
  async function play(peer, item, label, step = 'watch', options = {}) {
    const result = await peer.call('playback', {...item, step, ...options, peer: peer === sender ? b.uid : a.uid});
    if (step === 'bubble') {
      assert.equal(result.ready, true);
      writeFileSync(join(evidence, `${label}.png`), await adb(peer.serial, 'exec-out', 'screencap', '-p'));
      return;
    }
    if (item.type === 'image') {
      assert.ok(result.photo);
      console.log(label, 'decoded photo');
      return;
    }
    assert.equal(result.released, true);
    assert.ok(result.offline);
    const frame = Buffer.from(result.frame, 'base64');
    const path = join(evidence, `${label}.jpg`);
    writeFileSync(path, frame);
    const pixels = execFileSync('ffmpeg', ['-loglevel', 'error', '-i', path, '-vf', 'scale=32:32', '-f', 'rawvideo', '-pix_fmt', 'rgb24', '-']);
    assert.ok(Math.max(...pixels) - Math.min(...pixels) > 60, 'black/empty decoded test pattern');
    console.log(label, result.resolution, `${result.durationMs}ms`, `first=${result.firstMs}ms`, `audio=${result.audio}`, 'decoder and lease released');
    return result;
  }
  await receiver.call('auto', {enabled: false});
  await receiver.close();
  await sender.call('network', {stopAt: 3});
  const interrupted = await send('direct', 'trip.mp4');
  await until('interrupted PUT', () => sender.call('state', interrupted), r => r.offline && r.pending && r.phase === 'queued');
  assert.equal(transfer(interrupted.id).next, 3);
  await sender.close();
  sender = await attach(first, a, true);
  const original = await publish(interrupted);
  const photo = await publish(await send('group', 'photo.jpg', {hd: true}));
  const hevc = await publish(await send('clan', 'wide.mov'));
  const trimmed = await publish(await send('group', 'wide.mov', {trim: true}));
  assert.equal(trimmed.quality, 'standard');
  assert.ok(transfer(original.id).stored > original.bytes);
  await sender.call('network', {offline: true});
  const playing = await play(sender, original, 'sender', 'exercise');
  assert.ok(playing.audio && playing.durationMs >= 14000);
  await play(sender, original, 'sender-bubble', 'bubble');
  await sender.close();
  sender = await attach(first, a, true);
  await sender.call('network', {offline: true});
  const resumed = await play(sender, original, 'after-restart');
  assert.ok(resumed.firstMs > 4000, 'bookmark was lost across process death');
  await sender.close();
  receiver = await attach(second, b, true);
  await receiver.call('network', {stopDownload: 3});
  assert.ok((await receiver.call('receive', original)).failed);
  assert.equal(transfer(original.id).state, 'published');
  assert.equal((await receiver.call('state', original)).message, null);
  await receiver.call('network', {offline: false});
  for (const item of [original, hevc, trimmed, photo]) {
    if (item === photo) await receiver.call('network', {stopAck: true});
    const file = await receiver.call('receive', item);
    assert.equal(file.bytes, item.bytes);
    assert.equal((await receiver.call('state', item)).checksum, item.checksum);
    if (item === photo) {
      assert.equal(transfer(item.id).state, 'published');
      await receiver.call('network', {offline: false});
      await receiver.call('reconcile');
    }
    await until('delivery cleanup', async () => transfer(item.id), record => record.state === 'delivered' && record.stored === 0);
  }
  const chunks = method => requests.filter(row => row.id === original.id && row.method === method).map(row => row.index);
  const sent = chunks('PUT');
  assert.ok(sent.length > 3);
  assert.deepEqual(sent, Array.from({length: sent.length}, (_, i) => i));
  assert.deepEqual(chunks('GET'), sent);
  console.log('resumed PUT/GET at chunk 3, verified', sent.length, 'chunks; recovered missing ACK');
  await receiver.call('network', {offline: true});
  await play(receiver, photo, 'offline-photo');
  await play(receiver, original, 'receiver', 'exercise');
  assert.ok((await play(receiver, hevc, 'clan-hevc')).audio);
  const edited = await play(receiver, trimmed, 'group-trimmed');
  assert.ok(!edited.audio && Math.abs(edited.durationMs - 3000) <= 500);
  await play(receiver, original, 'legacy-cache', 'watch', {legacy: true});
  const cache = await receiver.call('offline-open', original);
  assert.ok(cache.identical && cache.preview);
  await play(receiver, original, 'after-cache-clear');
  await receiver.close();
}
module.exports = {exercisePlayback};
