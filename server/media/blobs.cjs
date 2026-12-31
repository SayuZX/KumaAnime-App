'use strict';

const {createHash, createHmac, randomBytes} = require('node:crypto');
const {constants} = require('node:fs');
const {open, unlink, opendir} = require('node:fs/promises');
const {join} = require('node:path');
const {pipeline} = require('node:stream/promises');
const {allow, fail, valid} = require('../nova-access-common.cjs');
const {capacity, busy} = require('./policy.cjs');
const {digest, hex, same, gone, notReady, isSender} = require('./access.cjs');

const {O_CREAT, O_NOFOLLOW, O_RDWR, O_RDONLY} = constants;
const chunks = item => Math.ceil(item.size / item.chunkSize);
const wireSize = item => item.size + 40 * chunks(item);
const offset = (item, index) => index * (item.chunkSize + 40);
const length = (item, index) => Math.min(item.chunkSize, item.size - index * item.chunkSize) + 40;
const validId = id => typeof id === 'string' && /^[0-9a-f]{32}$/.test(id);

function blobs({config, store, access, limits, lifecycle}) {
  const {statement} = store;
  const key = randomBytes(32);
  const path = id => join(store.blobs, id);
  const signature = (id, actor, until) => createHmac('sha256', key)
    .update(`${id}:${actor.device}:${actor.session}:${until}`).digest('hex');
  function ticket(item, actor) {
    if (item.state !== 'published') return '';
    const until = Math.min(item.deadline, Date.now() + config.ticket);
    return `${until}.${signature(item.id, actor, until)}`;
  }
  function verify(value, actor, id) {
    const parts = /^(\d{13})\.([a-f0-9]{64})$/.exec(value);
    if (!parts || Number(parts[1]) <= Date.now() || !same(parts[2], signature(id, actor, parts[1]))) {
      fail('permission-denied', 'media_ticket_expired');
    }
  }
  async function remove(id) {
    try { await unlink(path(id)); }
    catch (error) { if (error.code !== 'ENOENT') throw error; }
  }
  async function orphanSweep() {
    for await (const file of await opendir(store.blobs)) {
      if (!validId(file.name) || !file.isFile() || store.find(file.name)) continue;
      await lifecycle.exclusive(file.name, () => store.find(file.name) ? undefined : remove(file.name));
    }
  }
  async function discard(item) {
    if (!item.reserved) return;
    await remove(item.id);
    store.atomic(() => {
      statement('DELETE FROM chunks WHERE id=?').run(item.id);
      statement('UPDATE transfers SET reserved=0, stored=0 WHERE id=?').run(item.id);
    });
  }
  async function write(item, index, body, hash) {
    if (index < item.next) {
      if (statement('SELECT hash FROM chunks WHERE id=? AND idx=?').get(item.id, index)?.hash !== hash) {
        fail('already-exists', 'media_chunk_conflict');
      }
      return {next: item.next};
    }
    if (index !== item.next) notReady('media_chunk_order');
    const {freeBytes} = await capacity(store.blobs);
    if (freeBytes < config.reserve + body.length) busy('media_disk_pressure');
    const file = await open(path(item.id), O_RDWR | O_NOFOLLOW | (index ? 0 : O_CREAT), 0o600);
    try {
      const {size} = await file.stat();
      if (size < item.stored) notReady('media_integrity');
      // A power loss may leave the last write on disk without its SQLite commit.
      if (size > item.stored) await file.truncate(item.stored);
      let written = 0;
      while (written < body.length) {
        const {bytesWritten} = await file.write(body, written, body.length - written, item.stored + written);
        if (!bytesWritten) fail('unavailable', 'media_io');
        written += bytesWritten;
      }
      await file.sync();
    } finally { await file.close(); }
    if (!index) {
      const directory = await open(store.blobs, O_RDONLY);
      try { await directory.sync(); } finally { await directory.close(); }
    }
    store.atomic(() => {
      statement('INSERT INTO chunks(id,idx,hash) VALUES(?,?,?)').run(item.id, index, hash);
      statement('UPDATE transfers SET next=next+1,stored=stored+?,deadline=? WHERE id=?')
        .run(body.length, Date.now() + config.idle, item.id);
    });
    limits.counters.uploadedBytes += body.length;
    return {next: index + 1};
  }
  async function put(item, actor, index, req, parse) {
    allow(isSender(item, actor));
    if (item.state !== 'uploading' && !(index < item.next && item.reserved)) notReady();
    const hash = req.get('X-Nova-Digest');
    valid(hex(hash) && req.is('application/octet-stream') && (!req.get('content-length') || Number(req.get('content-length')) === length(item, index)));
    const release = limits.acquire(actor.uid, length(item, index));
    try {
      await access.visible(item, actor.uid, true);
      await parse();
      valid(Buffer.isBuffer(req.body) && req.body.length === length(item, index) && digest(req.body) === hash);
      return await write(item, index, req.body, hash);
    } finally { release(); }
  }
  async function complete(item, actor) {
    allow(isSender(item, actor));
    if (['ready','published','delivered'].includes(item.state)) return {state: item.state};
    if (item.state !== 'uploading' || item.next !== chunks(item) || item.stored !== wireSize(item)) notReady();
    const release = limits.acquire(actor.uid, 0);
    try {
      await access.visible(item, actor.uid, true);
      let verified = false;
      const file = await open(path(item.id), O_RDONLY | O_NOFOLLOW);
      try {
        if ((await file.stat()).size === item.stored) {
          const hash = createHash('sha256');
          await pipeline(file.createReadStream({highWaterMark: 131072, autoClose: false, end: item.stored - 1}), hash);
          verified = hash.digest('hex') === item.digest;
        }
      } finally { await file.close(); }
      if (!verified) {
        store.atomic(() => {
          statement('DELETE FROM chunks WHERE id=?').run(item.id);
          statement('UPDATE transfers SET next=0,stored=0 WHERE id=?').run(item.id);
        });
        await remove(item.id);
        notReady('media_integrity');
      }
      statement("UPDATE transfers SET state='ready',deadline=? WHERE id=?").run(Date.now() + config.public.ttlSeconds * 1000, item.id);
      return {state: 'ready'};
    } finally { release(); }
  }
  async function get(item, actor, index, req, res) {
    allow(store.receiver(item.id, actor.device)?.uid === actor.uid);
    if (item.state !== 'published') gone();
    verify(req.get('X-Nova-Ticket'), actor, item.id);
    const size = length(item, index);
    const release = limits.acquire(actor.uid, size);
    try {
      const message = await access.visible(item, actor.uid, false, actor.device);
      if (item.viewOnce && message.viewedBy.includes(actor.uid)) gone();
      const expected = statement('SELECT hash FROM chunks WHERE id=? AND idx=?').get(item.id, index)?.hash;
      const file = await open(path(item.id), O_RDONLY | O_NOFOLLOW);
      const data = Buffer.allocUnsafe(size);
      try {
        let read = 0;
        while (read < size) {
          const {bytesRead} = await file.read(data, read, size - read, offset(item, index) + read);
          if (!bytesRead) notReady('media_integrity');
          read += bytesRead;
        }
      } finally { await file.close(); }
      if (digest(data) !== expected) notReady('media_integrity');
      if (res.destroyed) return;
      res.type('application/octet-stream').set('X-Nova-Digest', expected).set('Content-Length', String(size));
      await new Promise(resolve => {
        res.once('finish', resolve);
        res.once('close', resolve);
        res.end(data);
      });
      limits.counters.downloadedBytes += size;
    } finally { release(); }
  }
  return {put, complete, get, discard, orphanSweep, ticket};
}

module.exports = {blobs, chunks, wireSize, validId};
