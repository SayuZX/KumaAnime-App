'use strict';

const {Timestamp, canChat} = require('../nova-access-common.cjs');
const {unavailable} = require('../nova-access-reads.cjs');
const {mayAccess} = require('../../functions/lib/src/nchat/privacy.js');

const removals = ['leave', 'kick', 'ban', 'clan.leave', 'clan.kick'];
const {sessionRevoked} = require('../nchat-security.cjs');
const revoked = (state, row) => sessionRevoked(state, {auth_time: row.session, sessionKey: row.sessionKey});

// Both NChat Space and clan mutations append an activity in the roster
// transaction. A rejoin (even between two polls or during restart) cannot
// revive an old download ticket. The cutoff uses the store's commit clock.
async function leftSince(db, tx, item, uid) {
  const since = new Timestamp(Math.floor(item.snapshot / 1e6), item.snapshot % 1e6 * 1000);
  const left = db.collection(`chats/${item.room}/activity`).where('createdAt', '>', since)
    .where('action', 'in', removals).where('target', '==', uid).select().limit(1);
  return !(await tx.get(left)).empty;
}

function revocation(ctx) {
  const {db, store, access} = ctx;
  const {statement} = store;
  let cursor = 0;
  const changed = new Set();
  const unlisten = db.onChange(paths => {
    for (const path of paths) {
      const room = /^chats\/([^/]+)(?:\/(?:activity|messages)\/[^/]+)?$/.exec(path)?.[1];
      if (room && changed.size < 1024) changed.add(room);
    }
  });
  async function review(tx, item, targets) {
    const room = (await tx.get(db.doc(`chats/${item.room}`))).data();
    if (!room || room.deletedAt || !room.participants?.includes(item.sender)) return targets;
    const message = (await tx.get(access.messageRef(item))).data();
    if (!access.isMessage(item, message)) return targets;
    const direct = (room.kind ?? 'direct') === 'direct';
    if (direct) {
      const peer = room.participants.find(uid => uid !== item.sender);
      if (!peer || room.participants.length !== 2 || !await mayAccess(tx, db, peer, item.sender, 'messagePrivacy')) return targets;
    }
    const denied = [];
    const consumed = item.viewOnce ? new Set(message.viewedBy) : null;
    const members = new Map();
    for (const target of targets) {
      const {uid} = target;
      if (consumed?.has(uid)) {
        denied.push({...target, consumed: true});
        continue;
      }
      if (!members.has(uid)) {
        let state = null;
        if (room.participants.includes(uid) && !unavailable(room, uid, message) &&
            (direct || !await leftSince(db, tx, item, uid))) {
          const [profile, security] = await tx.getAll(db.doc(`users/${uid}`), db.doc(`nchat_security/${uid}`));
          if (canChat(profile.data())) state = security.data() ?? {};
        }
        members.set(uid, state);
      }
      const state = members.get(uid);
      if (!state || revoked(state, target)) denied.push(target);
    }
    return denied;
  }
  async function prune(item) {
    const targets = statement('SELECT uid,device,session,sessionKey FROM recipients WHERE id=? AND revoked=0 AND acknowledged=0').all(item.id);
    const denied = await db.runTransaction(tx => review(tx, item, targets), {readOnly: true});
    if (!denied.length) return;
    store.atomic(() => {
      const invalidate = statement('UPDATE recipients SET revoked=1,box=NULL WHERE id=? AND device=?');
      for (const target of denied) {
        if (target.consumed) {
          statement('UPDATE recipients SET acknowledged=1,box=NULL WHERE id=? AND device=?').run(item.id, target.device);
        } else invalidate.run(item.id, target.device);
      }
      const {total, delivered} = store.counts(item.id);
      if (total === delivered) store.finish(item.id, total ? 'delivered' : 'expired');
    });
  }
  async function sweep(stopping) {
    const rows = statement(`SELECT rowid cursor,id FROM transfers WHERE rowid>? AND state='published' ORDER BY rowid LIMIT 16`).all(cursor);
    cursor = rows.length === 16 ? rows.at(-1).cursor : 0;
    const pending = new Set(rows.map(row => row.id));
    for (const room of changed) {
      changed.delete(room);
      const recent = statement("SELECT id FROM transfers WHERE room=? AND state='published' LIMIT 16").all(room);
      for (const row of recent) pending.add(row.id);
      if (pending.size >= 48) break;
    }
    for (const id of pending) {
      if (stopping()) return;
      await ctx.lifecycle.exclusive(id, async () => {
        const item = store.transfer(id);
        if (item.state !== 'published') return;
        await prune(item);
        await ctx.lifecycle.reconcile(store.transfer(id));
      });
    }
  }
  return {sweep, unlisten};
}

module.exports = {revocation, revoked, leftSince};
