'use strict';

const {createRequire} = require('node:module');
const {resolve} = require('node:path');
const {createHash, randomUUID} = require('node:crypto');
const sdk = createRequire(resolve(__dirname, '../functions/package.json'));
const {db, auth, messaging} = sdk('./lib/src/core/firebase.js');
const {allow, valid, fail, text, uidKey, pick} = require('./nova-access-common.cjs');

// Firebase does not issue a per-device revocation handle. A verified auth_time
// survives token refresh. Sign-ins in the same second form one revocation group.
const security = uid => db.doc(`nchat_security/${uid}`);
const connections = new Map();
const sessionLimit = 64;
const historyLimit = 30;
const recentSeconds = 180;
const digest = value => createHash('sha256').update(value).digest('hex');
const nowSeconds = () => Math.floor(Date.now() / 1000);
const publicFields = ['handle', 'model', 'name', 'platform', 'version', 'os', 'lastActive', 'trusted', 'signedIn'];

function assertAllowed(state, time) {
  if (!Number.isSafeInteger(time) || time <= 0 || state?.deleted || state?.deleting ||
      (time <= state?.through && time !== state?.except) || state?.revoked?.includes(time)) {
    fail('unauthenticated', 'session_revoked');
  }
}

async function checkNChatSession(claims, socket) {
  const {uid, auth_time: time} = claims;
  if (claims.firebase.sign_in_provider === 'anonymous') return;
  const state = (await security(uid).get()).data();
  assertAllowed(state, time);
  if (!socket || socket.destroyed) return;
  let clients = connections.get(uid);
  if (!clients) connections.set(uid, clients = new Map());
  clients.set(socket, time);
  socket.once('close', () => {
    clients.delete(socket);
    if (!clients.size) connections.delete(uid);
  });
}

function disconnect(uid, predicate) {
  for (const [socket, time] of connections.get(uid) ?? []) {
    if (predicate(time)) socket.destroy();
  }
}

async function hiddenDevices(uid) {
  const state = (await security(uid).get()).data();
  return new Set((state?.rows ?? []).filter(row => row.hidden && row.push).map(row => row.push));
}

function field(value, length) {
  valid(text(value, length) && value.trim() && !/[\r\n\t]/u.test(value));
  return value.trim();
}

function visible(state, time) {
  return {
    alerts: state.alerts,
    rows: state.rows.map(row => ({...pick(row, publicFields), current: row.time === time})),
    activity: state.activity,
  };
}

function drop(state, row, now) {
  state.rows.splice(state.rows.indexOf(row), 1);
  if (row.time === state.except) state.except = 0;
  if (row.time > state.through) state.revoked.push(row.time);
  // Compact only a revoked prefix. Never discard a revocation on rotation.
  if (state.revoked.length > sessionLimit) {
    const floor = Math.min(...state.rows.map(item => item.time), now) - 1;
    if (floor > state.through) {
      state.through = floor;
      state.revoked = state.revoked.filter(t => t > floor);
    }
  }
}

function record(state, row, event) {
  state.activity.unshift({event, device: row.name || row.model, at: Date.now()});
  state.activity.length = Math.min(historyLimit, state.activity.length);
}

async function alertDevices(uid, ids) {
  if (!ids.length) return;
  const targets = await db.getAll(...ids.map(id => db.doc(`users/${uid}/devices/${id}`)));
  const messages = [];
  for (const target of targets) {
    const device = target.data();
    if (!device?.notificationsAllowed || !device.fcmToken) continue;
    const notification = device.locale?.startsWith('id')
      ? {title: 'Login baru di NChat', body: 'Periksa perangkat terhubung jika ini bukan Anda.'}
      : {title: 'New NChat sign-in', body: 'Review connected devices if this wasn’t you.'};
    messages.push({token: device.fcmToken, notification,
      data: {kind: 'security', recipientUid: uid, ...notification}});
  }
  if (messages.length) await messaging.sendEach(messages);
}

async function exportAccount(uid, token) {
  const [profile, settings, state] = await db.getAll(db.doc(`users/${uid}`),
    db.doc(`users/${uid}/nchatSettings/account`), security(uid));
  return {exportedAt: new Date().toISOString(), uid, email: token.email ?? null,
    profile: pick(profile.data() ?? {}, ['nickname', 'username', 'displayName', 'aboutMe', 'bio', 'pronouns',
      'country', 'countryCode', 'customStatus', 'nchatPrefs', 'avatar', 'banner', 'themeId', 'nameplateId']),
    preferences: settings.data()?.values ?? {}, activity: state.data()?.activity ?? []};
}

async function deleteAccount(uid, time) {
  const ref = security(uid);
  await db.runTransaction(async tx => {
    assertAllowed((await tx.get(ref)).data(), time);
    tx.set(ref, {deleting: true}, {merge: true});
  });
  disconnect(uid, () => true);
  try {
    await auth.deleteUser(uid);
  } catch (error) {
    if (error.code !== 'auth/user-not-found') {
      await ref.set({deleting: false}, {merge: true});
      throw error;
    }
  }
  // Billing ledgers, shared messages, and other people's records are not part
  // of the private account subtree. The tombstone blocks cached bearer tokens.
  await db.runTransaction(async tx => {
    const handles = await tx.get(db.collection('usernames').where('uid', '==', uid));
    for (const doc of handles.docs) tx.delete(doc.ref);
    tx.set(ref, {deleted: true});
  });
  await db.recursiveDelete(db.doc(`users/${uid}`));
  return {deleted: true};
}

async function run({auth: {uid, token}, data}) {
  const {action} = data;
  const time = token.auth_time;
  const now = nowSeconds();
  allow(uid === data.owner && token.firebase.sign_in_provider !== 'anonymous');
  if (!['register', 'begin', 'leave'].includes(action)) {
    if (!Number.isSafeInteger(time) || time < now - recentSeconds || time > now + 30) {
      fail('failed-precondition', 'reauth_required');
    }
    if (action !== 'resume') {
      const state = (await security(uid).get()).data();
      assertAllowed(state, time);
      if (!state?.rows.some(row => row.time === time && row.verifiedUntil >= now)) {
        fail('failed-precondition', 'reauth_required');
      }
    }
  }
  if (action === 'delete') {
    valid(data.confirm === true);
    return deleteAccount(uid, time);
  }
  if (action === 'export') return exportAccount(uid, token);
  const ref = security(uid);
  const removed = [];
  const alert = new Set();
  const result = await db.runTransaction(async tx => {
    const state = {through: 0, except: 0, alerts: true, revoked: [], rows: [], activity: [], ...(await tx.get(ref)).data()};
    assertAllowed(state, time);
    let current = state.rows.find(row => row.time === time);
    if (action === 'leave' && !current) return {};
    if (action === 'register') {
      const details = {model: field(data.model, 90), platform: field(data.platform, 24),
        os: field(data.os, 120), version: field(data.version, 40), lastActive: Date.now(), hidden: data.hidden === true};
      if (data.push != null) {
        valid(uidKey(data.push));
        details.push = data.push;
      }
      if (!current) {
        if (state.rows.length >= sessionLimit) {
          const oldest = state.rows.reduce((a, b) => a.lastActive < b.lastActive ? a : b);
          removed.push(oldest);
          drop(state, oldest, now);
          record(state, oldest, 'revoke');
        }
        current = {handle: randomUUID(), time, signedIn: time * 1000, name: '', trusted: false, ...details};
        if (state.alerts) {
          for (const row of state.rows) if (row.push && row.push !== details.push) alert.add(row.push);
        }
        record(state, current, 'login');
        state.rows.push(current);
      } else Object.assign(current, details);
    } else if (action === 'resume') {
      // Move only the session that requested this one-use proof. A new login
      // must not be able to take over another device's trusted designation.
      valid(typeof data.proof === 'string' && data.proof.length === 36);
      const proof = digest(data.proof);
      const old = state.rows.find(row => row.proof === proof && row.until >= now);
      allow(old && (!current || old === current));
      delete old.proof;
      delete old.until;
      old.verifiedUntil = now + recentSeconds;
      if (old.time !== time) {
        removed.push(old);
        drop(state, old, now);
        state.rows.push({...old, time, lastActive: Date.now()});
      }
    } else {
      if (!current) fail('failed-precondition', 'register_required');
      if (action === 'begin') {
        const proof = randomUUID();
        current.proof = digest(proof);
        current.until = now + recentSeconds;
        tx.set(ref, state);
        return {proof};
      }
      if (action === 'others') {
        state.through = now;
        state.except = time;
        state.revoked = state.revoked.filter(t => t > now);
        removed.push(...state.rows.filter(row => row !== current));
        state.rows = [current];
        record(state, current, 'others');
      } else if (action === 'alerts') {
        valid(typeof data.enabled === 'boolean');
        state.alerts = data.enabled;
      } else {
        const target = action === 'leave' ? current : state.rows.find(row => row.handle === data.handle);
        if (!target) fail('not-found', 'device_missing');
        if (action === 'trust') {
          valid(typeof data.trusted === 'boolean');
          target.trusted = data.trusted;
          record(state, target, data.trusted ? 'trust' : 'untrust');
        } else if (action === 'rename') {
          target.name = field(data.name, 48);
        } else if (action === 'leave' || action === 'revoke') {
          allow(action === 'leave' || current !== target);
          removed.push(target);
          drop(state, target, now);
          record(state, target, action);
        } else valid(false);
      }
    }
    for (const row of removed) {
      if (row.push && !state.rows.some(other => other.push === row.push)) tx.delete(db.doc(`users/${uid}/devices/${row.push}`));
    }
    tx.set(ref, state);
    return action === 'leave' ? {} : visible(state, time);
  });
  if (action === 'others') disconnect(uid, t => t !== time);
  else if (removed.length) disconnect(uid, t => removed.some(row => row.time === t));
  if (alert.size) alertDevices(uid, [...alert]).catch(() => console.warn('security_alert_delivery_failed'));
  return result;
}

module.exports = {nchatSecurity: {run}, checkNChatSession, hiddenDevices};
