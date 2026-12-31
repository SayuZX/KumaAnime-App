'use strict';

const {allow, exact, valid} = require('../nova-access-common.cjs');
const {validId} = require('../../functions/lib/src/nchat/policy.js');
const {details, digest, hex, same, isSender, notReady, gone, expired} = require('./access.cjs');

function eligible(store, item, uid) {
  return !!store.statement('SELECT 1 FROM recipients WHERE id=? AND uid=?').get(item.id, uid);
}

async function status({store, access}, actor, item) {
  const {uid, device} = actor;
  const sender = isSender(item, actor);
  const receiver = store.receiver(item.id, device);
  allow(sender || receiver?.uid === uid || (item.published && eligible(store, item, uid)));
  const message = await access.visible(item, uid, false, device);
  const available = item.state === 'published' && !!receiver?.box && item.stored > 0 &&
    !(item.viewOnce && message.viewedBy.includes(uid));
  const counts = sender ? store.counts(item.id) : {delivered: receiver?.acknowledged ?? 0, total: 1};
  return {state: item.state, messageId: item.published ? item.messageId : '', next: item.next, available, ...counts};
}

async function grant({store, access, blobs}, actor, item, viewOnce) {
  allow(!!item.viewOnce === (viewOnce === true));
  const row = store.receiver(item.id, actor.device);
  if (!row && item.published && eligible(store, item, actor.uid)) gone();
  allow(row?.uid === actor.uid);
  if (expired(item)) gone();
  if (item.state !== 'published' && item.state !== 'direct') notReady();
  const message = await access.visible(item, actor.uid, item.state === 'direct', actor.device, true);
  const info = {...details(item, message), ticket: blobs.ticket(item, actor), chunkSize: item.chunkSize};
  if (item.viewOnce) {
    if (!row.box || message.viewedBy.includes(actor.uid)) gone();
    // Several devices may stage ciphertext. Only the winning device gets a key.
    return info;
  }
  return {...info, box: row.box, senderKey: item.senderKey, digest: item.digest};
}

async function consumeOnce({store, access, db}, actor, item, data) {
  valid(exact(data, ['id','room','messageId','digest']));
  const row = store.receiver(item.id, actor.device);
  allow(item.viewOnce && row?.uid === actor.uid && actor.uid !== item.sender &&
    item.room === data.room && item.messageId === data.messageId);
  if (expired(item) || !row.box) gone();
  if (item.state !== 'published') notReady();
  if (!same(item.digest, data.digest)) notReady('media_integrity');
  // The message is the durable claim. If the process exits between commits,
  // all grants and old GET tickets still consult it, and the sweep drops boxes.
  await db.runTransaction(async tx => {
    const message = await access.check(tx, item, actor.uid, false, actor.device);
    if (message.viewedBy.includes(actor.uid) || Date.now() >= item.deadline) gone();
    tx.update(access.messageRef(item), {viewedBy: [...message.viewedBy, actor.uid]});
  });
  store.acknowledge(item, actor);
  return {box: row.box, senderKey: item.senderKey};
}

async function ack({access, store}, actor, item, receipt) {
  allow(!item.viewOnce);
  const row = store.receiver(item.id, actor.device);
  allow(row?.uid === actor.uid && hex(receipt) && same(row.receiptHash, digest(Buffer.from(receipt, 'hex'))));
  await access.visible(item, actor.uid, item.state === 'direct', actor.device);
  if (!row.acknowledged) {
    if (expired(item)) gone();
    if (item.state !== 'published' && item.state !== 'direct') notReady();
    store.acknowledge(item, actor);
  }
  return {state: store.transfer(item.id).state};
}

async function resend({store, access}, actor, item) {
  allow(!item.viewOnce && item.published && actor.uid !== item.sender && eligible(store, item, actor.uid));
  await access.visible(item, actor.uid);
  store.statement('INSERT OR IGNORE INTO requests(id,requester,at) VALUES(?,?,?)').run(item.id, actor.uid, Date.now());
  return {requested: true};
}

async function resendDone({store, access}, actor, item, requester) {
  allow(!item.viewOnce && item.published && actor.uid === item.sender && eligible(store, item, validId(requester)));
  await access.visible(item, actor.uid);
  store.statement('DELETE FROM requests WHERE id=? AND requester=?').run(item.id, requester);
  return {requested: false};
}

// Rotate a bounded window for each device. Hidden messages and disabled
// auto-download preferences cannot indefinitely mask subsequent deliveries.
function inbox({store, db, access}) {
  const cursors = new Map();
  const {statement} = store;
  return async actor => {
    const cursor = cursors.get(actor.device) ?? {items: 0, resends: 0};
    const deliveries = statement(`SELECT t.rowid AS cursor,t.* FROM recipients r JOIN transfers t ON t.id=r.id
      WHERE r.uid=? AND r.device=? AND r.revoked=0 AND r.acknowledged=0 AND t.viewOnce=0 AND t.state='published' AND t.deadline>? AND t.rowid>?
      ORDER BY t.rowid LIMIT 32`).all(actor.uid, actor.device, Date.now(), cursor.items);
    const offers = statement(`SELECT t.* FROM recipients r JOIN transfers t ON t.id=r.id
      WHERE r.uid=? AND r.device=? AND r.revoked=0 AND r.acknowledged=0 AND t.state='direct' AND t.deadline>?
      ORDER BY t.created DESC LIMIT 8`).all(actor.uid, actor.device, Date.now());
    const requests = statement(`SELECT t.*,r.requester,r.rowid AS cursor FROM requests r JOIN transfers t ON t.id=r.id
      WHERE t.sender=? AND r.rowid>? ORDER BY r.rowid LIMIT 32`).all(actor.uid, cursor.resends);
    const result = {items: [], offers: [], resends: []};
    await db.runTransaction(async tx => {
      for (const item of [...offers, ...deliveries, ...requests]) {
        try {
          const message = await access.check(tx, item, actor.uid, item.state === 'direct', actor.device, !item.requester);
          if (item.requester) {
            await access.check(tx, item, item.requester);
            result.resends.push({id: item.id, room: item.room, requester: item.requester});
          } else {
            const target = item.state === 'direct' ? result.offers : result.items;
            target.push(details(item, message));
          }
        } catch (error) {
          if (error.code !== 'permission-denied' && error.code !== 'failed-precondition') throw error;
        }
      }
    }, {readOnly: true});
    if (cursors.size >= 2048) cursors.delete(cursors.keys().next().value);
    cursors.set(actor.device, {items: deliveries.length === 32 ? deliveries.at(-1).cursor : 0,
      resends: requests.length === 32 ? requests.at(-1).cursor : 0});
    return result;
  };
}

module.exports = {inbox, status, grant, consumeOnce, ack, resend, resendDone};
