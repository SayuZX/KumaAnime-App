'use strict';

const {createHash} = require('node:crypto');
const {allow, valid} = require('./nova-access-common.cjs');

// The destination token belongs to one account at a time, even if the previous
// logout was offline. Neither tokens nor a lookup by token are public data.
const ownerRef = (db, token) => db.doc(`nchat_push_owners/${createHash('sha256').update(token).digest('hex')}`);

async function releaseToken(tx, device, token) {
  if (!token) return;
  const ref = ownerRef(device.firestore, token);
  const owner = await tx.get(ref);
  if (owner.get('path') === device.path) tx.delete(ref);
}

async function removeDevice(tx, ref, version) {
  const device = await tx.get(ref);
  if (!device.exists || (version && !device.updateTime.isEqual(version))) return;
  await releaseToken(tx, ref, device.get('fcmToken'));
  tx.delete(ref);
}

async function registerDevice(ctx, write) {
  const {db, tx, claims, writes} = ctx;
  const device = db.doc(write.path);
  const previous = write.before;
  const token = write.data?.fcmToken;
  if (previous?.installation && previous.installation !== claims.sessionKey) {
    // A new sign-in on the same Android installation can prove possession
    // of the existing token; another session cannot disable or replace it.
    allow(token && token === previous.fcmToken);
  }
  if (!ctx.pushTokens) {
    ctx.pushTokens = new Set();
    for (const other of writes.values()) {
      if (other.keys[2] !== 'devices' || !other.data?.fcmToken) continue;
      valid(!ctx.pushTokens.has(other.data.fcmToken));
      ctx.pushTokens.add(other.data.fcmToken);
    }
  }
  if (previous?.fcmToken && !ctx.pushTokens.has(previous.fcmToken)) {
    await releaseToken(tx, device, previous.fcmToken);
  }
  if (!token) return;
  const ref = ownerRef(db, token);
  const oldPath = (await tx.get(ref)).get('path');
  if (oldPath && oldPath !== device.path) {
    const other = db.doc(oldPath);
    if ((await tx.get(other)).get('fcmToken') === token && !writes.has(oldPath)) tx.delete(other);
  }
  tx.set(ref, {uid: ctx.uid, path: device.path});
  write.data.installation = claims.sessionKey ?? null;
}

module.exports = {removeDevice, registerDevice, ownerRef};
