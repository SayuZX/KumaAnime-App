'use strict';

const {createHash, timingSafeEqual} = require('node:crypto');
const {canChat, member, permits, roomKinds, validId} = require('../../functions/lib/src/nchat/policy.js');
const {checkPosting} = require('../../functions/lib/src/nchat/posting.js');
const {mayAccess} = require('../../functions/lib/src/nchat/privacy.js');
const {allow, valid, fail, pick} = require('../nova-access-common.cjs');
const {unavailable, reshareAllowed} = require('../nova-access-reads.cjs');
const {busy} = require('./policy.cjs');
const {leftSince, revoked} = require('./revocation.cjs');
const {attachmentBlocked, standingBlocks} = require('../../functions/lib/src/nchat/standing.js');

const digest = input => createHash('sha256').update(input).digest('hex');
const hex = value => typeof value === 'string' && /^[a-f0-9]{64}$/.test(value);
const same = (a, b) => hex(a) && hex(b) && timingSafeEqual(Buffer.from(a, 'hex'), Buffer.from(b, 'hex'));
const marker = id => `https://media.nchat.invalid/v1/${id}`;
const notReady = (reason = 'media_not_ready') => fail('failed-precondition', reason);
const gone = () => fail('not-found', 'media_expired');
const expired = item => ['expired','cancelled','delivered'].includes(item.state);
const isSender = (item, actor) => item.sender === actor.uid && item.origin === actor.device;

function decode(value, max) {
  valid(typeof value === 'string' && value.length > 0 && value.length <= max);
  const bytes = Buffer.from(value, 'base64');
  valid(value === bytes.toString('base64'));
  return bytes;
}

function details(item, message) {
  const info = pick(item, ['id','room','sender','messageId','clientMessageId','type','size','mediaQuality','mime','state']);
  info.fileSize = item.size;
  if (message) Object.assign(info, pick(message, ['fileName','width','height','duration','subtype','albumId','waveform',
    'noForward','canReshare','viewOnce']));
  return info;
}

function access(db, store) {
  const {statement} = store;
  const account = async (tx, uid) => (await tx.get(db.doc(`users/${validId(uid)}`))).data();
  const lookup = device => statement('SELECT * FROM devices WHERE device=?').get(device);
  const devices = uid => statement('SELECT device,uid,publicKey,session,sessionKey,seen FROM devices WHERE uid=?').all(uid);

  async function identify(token, req, action, data) {
    const {uid, auth_time: session} = token;
    allow(uid === req.get('X-Nova-Owner'));
    const profile = (await db.doc(`users/${validId(uid)}`).get()).data();
    if (!canChat(profile)) fail('permission-denied', 'member_required');
    if (['recipients', 'begin', 'publish', 'fallback', 'complete'].includes(action) || (action === 'binary' && req.method === 'PUT')) {
      allow(!standingBlocks(profile, 'media') && !standingBlocks(profile, 'messages'));
      if (action === 'begin' || action === 'recipients') allow(!attachmentBlocked(profile, data));
    }
    if (['backupHint','policy','monitor'].includes(action)) return {uid};
    const device = req.get('X-Nova-Device');
    const proof = req.get('X-Nova-Proof');
    allow(hex(device) && hex(proof));
    const hash = digest(Buffer.from(proof, 'hex'));
    const previous = lookup(device);
    if (action === 'register') {
      const raw = decode(data.publicKey, 44);
      valid(raw.length === 32 && raw.some(byte => byte !== 0) && device === digest(raw));
      if (previous) {
        allow(previous.uid === uid && previous.publicKey === data.publicKey && same(hash, previous.proof) && session >= previous.session);
      } else {
        const security = (await db.doc(`nchat_security/${uid}`).get()).data();
        if (devices(uid).filter(other => !revoked(security, other)).length >= 64) busy('media_device_limit');
      }
      const result = statement(`INSERT INTO devices(device,uid,publicKey,proof,session,sessionKey,seen) VALUES(?,?,?,?,?,?,?)
        ON CONFLICT(device) DO UPDATE SET seen=excluded.seen,session=excluded.session,sessionKey=excluded.sessionKey
        WHERE uid=excluded.uid AND proof=excluded.proof AND session<=excluded.session`)
        .run(device, uid, data.publicKey, hash, session, token.sessionKey ?? null, Date.now());
      allow(result.changes === 1);
      return {uid, device, session, publicKey: data.publicKey};
    }
    allow(previous?.uid === uid && previous.session === session &&
      previous.sessionKey === (token.sessionKey ?? null) && same(hash, previous.proof));
    if (action === 'pending' && previous.seen + 1000 < Date.now()) statement('UPDATE devices SET seen=? WHERE device=?').run(Date.now(), device);
    return {uid, device, session, publicKey: previous.publicKey};
  }

  async function roomAccess(tx, id, sender, uid, posting, item) {
    const doc = await tx.get(db.doc(`chats/${validId(id)}`));
    const room = doc.data();
    const kind = room?.kind ?? 'direct';
    allow(room && member(room, uid) && member(room, sender) && (kind === 'direct' || roomKinds.includes(kind)));
    if (kind === 'direct') {
      const peer = room.participants.find(who => who !== sender);
      allow(room.participants.length === 2 && peer && await mayAccess(tx, db, peer, sender, 'messagePrivacy'));
    }
    if (posting || !item?.published) {
      const profile = await account(tx, sender);
      allow(canChat(profile) && !standingBlocks(profile, 'media') && !standingBlocks(profile, 'messages') &&
        (kind === 'direct' || !standingBlocks(profile, 'community')) && (!item || !attachmentBlocked(profile, item)));
    }
    if (posting) {
      await checkPosting(tx, id, room, sender);
      if (kind === 'channel') allow(permits(room, sender, 'announce'));
    }
    return {room, time: doc.updateTime};
  }

  async function snapshot(tx, actor, roomId, item) {
    const {room, time} = await roomAccess(tx, roomId, actor.uid, actor.uid, true, item);
    const result = {devices: [], kind: room.kind ?? 'direct', missing: 0};
    if (item) result.snapshot = time.seconds * 1e6 + Math.floor(time.nanoseconds / 1000);
    const since = Date.now() - 30000;
    for (const uid of new Set(room.participants)) {
      const [profile, security] = await tx.getAll(db.doc(`users/${validId(uid)}`), db.doc(`nchat_security/${uid}`));
      const state = security.data();
      let found = false;
      if (canChat(profile.data())) {
        for (const row of devices(uid)) {
          if (revoked(state, row)) continue;
          found = true;
          if (row.device === actor.device) continue;
          if (result.devices.length >= 4096) busy('media_device_limit');
          // Online presence is only needed when a direct connection is possible.
          const online = result.kind === 'direct' && row.seen >= since &&
            !state?.rows?.some(session => session.time === row.session &&
              (!row.sessionKey || session.key === row.sessionKey) && session.hidden) &&
            await mayAccess(tx, db, uid, actor.uid, 'onlinePrivacy');
          result.devices.push({uid, device: row.device, publicKey: row.publicKey, online});
        }
      }
      if (!found) result.missing++;
    }
    return result;
  }

  function match(targets, current) {
    if (current.missing || current.devices.length !== targets.length) notReady('recipients_changed');
    const expected = new Map(current.devices.map(row => [row.device, row.uid]));
    for (const target of targets) {
      if (expected.get(target.device) !== target.uid || !expected.delete(target.device)) notReady('recipients_changed');
    }
  }

  function isMessage(item, row) {
    return row?.senderId === item.sender && row.clientMessageId === item.clientMessageId &&
      row.mediaUrl === marker(item.id) && row.fileSize === item.size && row.type === item.type && row.noForward === true &&
      (item.viewOnce ? row.viewOnce === true && Array.isArray(row.viewedBy) : !row.viewOnce);
  }
  const messageRef = item => db.doc(`chats/${item.room}/messages/${item.messageId}`);
  async function check(tx, item, uid, posting = false, device, includeRights = false) {
    const {room} = await roomAccess(tx, item.room, item.sender, uid, posting, item);
    const receiver = device && store.receiver(item.id, device);
    if (receiver) {
      const security = (await tx.get(db.doc(`nchat_security/${uid}`))).data();
      allow(receiver.uid === uid && !receiver.revoked && !revoked(security, receiver));
    }
    if ((room.kind ?? 'direct') !== 'direct' && uid !== item.sender) allow(!await leftSince(db, tx, item, uid));
    if (!item.published) return;
    const row = (await tx.get(messageRef(item))).data();
    allow(isMessage(item, row) && !unavailable(room, uid, row));
    if (includeRights && row.canReshare && (!reshareAllowed(room, row, uid) ||
      !await mayAccess(tx, db, item.sender, uid, 'forwardPrivacy'))) delete row.canReshare;
    return row;
  }
  function visible(item, uid, posting, device, includeRights) {
    return db.runTransaction(tx => check(tx, item, uid, posting, device, includeRights), {readOnly: true});
  }
  return {identify, snapshot, match, check, visible, isMessage, messageRef};
}

module.exports = {access, digest, hex, same, marker, notReady, gone, expired, isSender, decode, details};
