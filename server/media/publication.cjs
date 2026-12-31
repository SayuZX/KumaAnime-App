'use strict';

const {send} = require('../../functions/lib/src/nchat/messages.js');
const {validId} = require('../../functions/lib/src/nchat/policy.js');
const {allow, valid, integer, map, exact, fail} = require('../nova-access-common.cjs');
const {digest, decode, hex, isSender, notReady, marker} = require('./access.cjs');
const {wireSize, validId: mediaId} = require('./blobs.cjs');
const {capacity} = require('./policy.cjs');
const {leftSince, revoked} = require('./revocation.cjs');
const {reshareAllowed} = require('../nova-access-reads.cjs');

const visual = type => ['image','video','gif'].includes(type);

function protectedMessage(message) {
  if (message?.viewOnce === true || message?.mediaForward !== undefined) return true;
  if (typeof message?.mediaUrl !== 'string') return false;
  const raw = message.mediaUrl.trim();
  return raw.startsWith('https://media.nchat.invalid/') ||
    (URL.canParse(raw) && new URL(raw).hostname.toLowerCase().replace(/\.$/, '') === 'media.nchat.invalid');
}

function metadata(data) {
  const mediaQuality = data.mediaQuality ?? 'original';
  const mime = data.mime ?? 'application/octet-stream';
  valid(['original','hd','standard'].includes(mediaQuality));
  valid(typeof mime === 'string' && mime.length <= 128 && /^[\w.+-]+\/[\w.+-]+$/.test(mime));
  return {mediaQuality, mime};
}

function prepare(config, actor, data) {
  const {id, room, clientMessageId, type, size, chunkSize, digest: checksum, devices, direct} = data;
  valid(mediaId(id) && validId(room) && validId(clientMessageId).length <= 128 &&
    ['image','video','audio','gif','sticker','file'].includes(type) && integer(size, 1, config.public.maxBytes) &&
    chunkSize === config.public.chunkSize && hex(checksum) && typeof direct === 'boolean' &&
    Array.isArray(devices) && devices.length <= 4096);
  valid(data.viewOnce === undefined || typeof data.viewOnce === 'boolean');
  if (data.viewOnce) valid(visual(type) && !direct);
  const hashes = new Set();
  for (const target of devices) {
    valid(exact(target, ['uid','device','box','receiptHash']) && validId(target.uid) && hex(target.device) &&
      decode(target.box, 224).length === 168 && hex(target.receiptHash) && !hashes.has(target.receiptHash));
    hashes.add(target.receiptHash);
  }
  const item = {id, room, clientMessageId, sender: actor.uid, origin: actor.device, senderKey: actor.publicKey,
    messageId: `client_${digest(`${actor.uid}\0${clientMessageId}`)}`, type, size, chunkSize, digest: checksum, ...metadata(data)};
  const targets = devices.map(row => [row.device, row.uid, row.receiptHash, row.box]).sort((a,b) => a[0].localeCompare(b[0]));
  // Preserve the fingerprint of ordinary plans queued before this migration.
  if (data.viewOnce) item.viewOnce = 1;
  item.fingerprint = digest(JSON.stringify([item, targets]));
  item.viewOnce ??= 0;
  return item;
}

async function begin(ctx, actor, data) {
  const {config, store, access, db, lifecycle} = ctx;
  const item = prepare(config, actor, data);
  return lifecycle.exclusive(item.id, async () => {
    const prior = store.find(item.id);
    if (!prior && !data.devices.length) notReady('recipients_changed');
    if (prior) {
      allow(isSender(prior, actor));
      if (prior.fingerprint !== item.fingerprint) fail('already-exists', 'media_conflict');
      await access.visible(prior, actor.uid);
      const {next, state, published, abandoned} = await lifecycle.reconcile(prior);
      if (state !== 'expired' || published || !abandoned) return {next, state, ...(item.viewOnce && {viewOnce: true})};
    }
    const disk = await capacity(store.blobs);
    const current = await db.runTransaction(async tx => {
      const snapshot = await access.snapshot(tx, actor, item.room, item);
      if (prior) {
        const rows = store.statement('SELECT uid,session,sessionKey FROM recipients WHERE id=?').all(item.id);
        for (const row of rows) {
          const security = (await tx.get(db.doc(`nchat_security/${row.uid}`))).data();
          allow(!revoked(security, row));
          if (snapshot.kind !== 'direct') allow(!await leftSince(db, tx, prior, row.uid));
        }
      }
      return snapshot;
    }, {readOnly: true});
    if (item.viewOnce) current.devices = current.devices.filter(target => target.uid !== actor.uid);
    access.match(data.devices, current);
    item.snapshot = current.snapshot;
    const peer = !prior && data.direct && item.size <= config.public.peerBytes && current.kind === 'direct' &&
      current.devices.length === 1 && current.devices[0].online && current.devices[0].uid !== actor.uid;
    item.created = Date.now();
    item.deadline = item.created + config.idle;
    item.state = peer ? 'direct' : 'uploading';
    item.reserved = peer ? 0 : wireSize(item);
    store.insert(item, data.devices, disk.freeBytes, !!prior);
    return {state: item.state, next: 0, ...(item.viewOnce && {viewOnce: true})};
  });
}

async function fallback({store, access, config}, actor, item) {
  allow(isSender(item, actor));
  if (item.state === 'direct') {
    await access.visible(item, actor.uid, true);
    const disk = await capacity(store.blobs);
    store.atomic(() => {
      const bytes = wireSize(item);
      store.reserve(actor.uid, bytes, disk.freeBytes);
      store.statement("UPDATE transfers SET state='uploading',reserved=?,deadline=? WHERE id=?")
        .run(bytes, Date.now() + config.idle, item.id);
      store.statement('DELETE FROM signals WHERE id=?').run(item.id);
    });
    return {state: 'uploading', next: 0};
  }
  return {state: item.state, next: item.next};
}

async function publish({store, lifecycle, access, db}, request) {
  const {auth: {uid, token}, rawRequest, data} = request;
  const {message} = data;
  valid(map(message) && typeof message.mediaUrl === 'string');
  const {mediaForward, ...payload} = message;
  if (mediaForward !== undefined) valid(map(mediaForward) && !message.viewOnce && visual(message.type));
  const id = message.mediaUrl.slice(marker('').length);
  valid(mediaId(id) && message.mediaUrl === marker(id) && data.forward === undefined &&
    ['', 'voice', 'video'].includes(message.subtype ?? ''));
  if (message.albumId !== undefined) valid(['image', 'video'].includes(message.type) && validId(message.albumId));
  const actor = await access.identify(token, rawRequest, 'publish', data);
  return lifecycle.withItem(id, async item => {
    allow(isSender(item, actor) && data.id === item.room && data.clientMessageId === item.clientMessageId &&
      message.type === item.type && message.fileSize === item.size);
    valid((message.viewOnce ?? false) === !!item.viewOnce);
    if (item.viewOnce) valid(message.albumId === undefined && !message.subtype && !message.text && !message.fileName &&
      !message.waveform && !message.forwardedFrom && !message.forwardedFromName && !message.forwardedMessageType);
    if (message.mediaQuality !== undefined) valid(message.mediaQuality === item.mediaQuality);
    if (message.mime !== undefined) valid(message.mime === item.mime);
    if (item.published) {
      await access.visible(item, uid);
      return {id: item.messageId};
    }
    if (item.state !== 'ready' || (!item.reserved && store.counts(id).delivered !== 1)) notReady();
    store.statement('UPDATE transfers SET publishing=1 WHERE id=?').run(id);
    const result = await db.runTransaction(async tx => {
      const ref = db.doc(`chats/${item.room}`);
      const room = (await tx.get(ref)).data();
      const existing = (await tx.get(access.messageRef(item))).data();
      if (existing && !access.isMessage(item, existing)) fail('already-exists', 'media_conflict');
      await access.check(tx, item, uid, true);
      // Use the same transactional send as nchatMessage. The attachment and
      // noForward must be visible in one commit, including to live readers.
      const sent = mediaForward === undefined ? await send(tx, uid, ref, room, data) :
        await send(tx, uid, ref, room, {...data, message: undefined, forward: mediaForward}, payload);
      allow(sent.id === item.messageId);
      if (!existing) tx.update(access.messageRef(item), {noForward: true, mime: item.mime, mediaQuality: item.mediaQuality,
        ...(item.viewOnce && {viewOnce: true, viewedBy: []}),
        ...(!item.viewOnce && visual(item.type) && reshareAllowed(room, item, uid) && {canReshare: true}),
        ...(mediaForward === undefined && message.albumId !== undefined && {albumId: message.albumId})});
      return sent;
    });
    store.publish(id);
    return result;
  });
}

module.exports = {protectedMessage, begin, fallback, publish};
