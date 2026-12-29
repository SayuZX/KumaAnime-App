'use strict';

const {createRequire} = require('node:module');
const {resolve} = require('node:path');
const {createHash, randomUUID} = require('node:crypto');
const sdk = createRequire(resolve(__dirname, '../functions/package.json'));
const {db, auth, messaging} = sdk('./lib/src/core/firebase.js');
const {allow, valid, fail, text, uidKey, pick} = require('./nova-access-common.cjs');

// Firebase auth_time survives token rotation but is only precise to a second.
// Keep the installation proof private, distinct from public handles and FCM IDs.
const security = uid => db.doc(`nchat_security/${uid}`);
const connections = new Map();
const sessionLimit = 64;
const historyLimit = 30;
const recentSeconds = 180;
const inactiveMs = 30 * 86400_000;
const digest = value => createHash('sha256').update(value).digest('hex');
const nowSeconds = () => Math.floor(Date.now() / 1000);
const publicFields = ['handle', 'model', 'name', 'platform', 'version', 'os', 'lastActive', 'trusted', 'signedIn'];

function bindSession(claims, header) {
  if (header !== undefined && !/^[\w-]{43}=$/.test(header)) fail('unauthenticated', 'invalid_session');
  Object.defineProperty(claims, 'sessionKey', {value: header ? digest(header) : null});
}

const sameSession = (row, token) => row.time === token.auth_time && (row.key ?? null) === (token.sessionKey ?? null);
const expired = row => Date.now() - row.lastActive >= inactiveMs;

function sessionRevoked(state, token, current = state?.rows?.find(row => sameSession(row, token))) {
  const time = token.auth_time;
  if (!Number.isSafeInteger(time) || time <= 0 || state?.deleted || state?.deleting) return true;
  if (token.sessionKey && state?.retired?.includes(token.sessionKey)) return true;
  // Once a device is revoked, a refreshed Firebase token with the same login
  // time cannot regain access by dropping or replacing its session header.
  // Another already-registered device in that second retains its own proof.
  if (current) return expired(current);
  return state?.rows?.some(row => row.time === time && expired(row)) ||
    (time <= state?.through && time !== state?.except) || state?.revoked?.includes(time) ||
    (!token.sessionKey && state?.rows?.some(row => row.time === time && row.key));
}

function assertAllowed(state, token) {
  const current = state?.rows?.find(row => sameSession(row, token)) ?? null;
  if (sessionRevoked(state, token, current)) fail('unauthenticated', 'session_revoked');
  return current;
}

async function checkNChatSession(claims, socket) {
  const {uid} = claims;
  if (claims.firebase.sign_in_provider === 'anonymous') return;
  assertAllowed((await security(uid).get()).data(), claims);
  if (!socket || socket.destroyed) return;
  let clients = connections.get(uid);
  if (!clients) connections.set(uid, clients = new Map());
  clients.set(socket, {auth_time: claims.auth_time, sessionKey: claims.sessionKey});
  socket.once('close', () => {
    clients.delete(socket);
    if (!clients.size) connections.delete(uid);
  });
}

function disconnect(uid, predicate) {
  for (const [socket, token] of connections.get(uid) ?? []) {
    if (predicate(token)) socket.destroy();
  }
}

async function hiddenDevices(uid) {
  const state = (await security(uid).get()).data();
  return new Set((state?.rows ?? []).filter(row => (row.hidden || expired(row)) && row.push).map(row => row.push));
}

function field(value, length) {
  valid(text(value, length) && value.trim() && !/[\r\n\t]/u.test(value));
  return value.trim();
}

function visible(state, current) {
  return {
    alerts: state.alerts,
    rows: state.rows.filter(row => !expired(row)).map(row => ({...pick(row, publicFields), current: row === current})),
    activity: state.activity,
  };
}

function sessionView(state, token) {
  const current = assertAllowed(state, token);
  allow(current);
  return visible(state, current);
}

function retire(state, row) {
  if (!row.key || state.retired.includes(row.key)) return;
  state.retired.push(row.key);
  if (state.retired.length > sessionLimit) state.retired.shift();
}

function drop(state, row, now, renewing = false) {
  if (!renewing) retire(state, row);
  state.rows.splice(state.rows.indexOf(row), 1);
  if (row.time === state.except) state.except = 0;
  if (row.time > state.through && !state.revoked.includes(row.time)) state.revoked.push(row.time);
  if (state.revoked.length > sessionLimit) {
    state.through = Math.max(state.through, Math.min(...state.revoked, now));
    state.revoked = state.revoked.filter(t => t > state.through);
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

async function deleteAccount(uid, token) {
  const ref = security(uid);
  await db.runTransaction(async tx => {
    requireVerified(assertAllowed((await tx.get(ref)).data(), token), nowSeconds());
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

function requireVerified(current, now) {
  if (!(current?.verifiedUntil >= now)) fail('failed-precondition', 'reauth_required');
}

async function run({auth: {uid, token}, data}) {
  const {action} = data;
  const time = token.auth_time;
  const now = nowSeconds();
  allow(uid === data.owner && token.firebase.sign_in_provider !== 'anonymous');
  const sensitive = !['register', 'begin', 'leave', 'resume'].includes(action);
  if ((sensitive || action === 'resume') &&
      (!Number.isSafeInteger(time) || time < now - recentSeconds || time > now + 30)) {
    fail('failed-precondition', 'reauth_required');
  }
  if (action === 'delete') {
    valid(data.confirm === true);
    return deleteAccount(uid, token);
  }
  if (action === 'export') {
    requireVerified(assertAllowed((await security(uid).get()).data(), token), now);
    return exportAccount(uid, token);
  }
  const ref = security(uid);
  const removed = [];
  const alert = new Set();
  const result = await db.runTransaction(async tx => {
    const state = {through: 0, except: 0, alerts: true, revoked: [], retired: [], rows: [], activity: [], ...(await tx.get(ref)).data()};
    let current = assertAllowed(state, token);
    let challenge;
    if (sensitive) requireVerified(current, now);
    for (const stale of state.rows.filter(expired)) {
      removed.push(stale);
      drop(state, stale, now);
      record(state, stale, 'expired');
    }
    if (action === 'leave' && !current) return {};
    if (action === 'register') {
      const details = {model: field(data.model, 90), platform: field(data.platform, 24),
        os: field(data.os, 120), version: field(data.version, 40), lastActive: Date.now(), hidden: data.hidden === true};
      if (data.push != null) {
        valid(uidKey(data.push));
        details.push = data.push;
      }
      if (!current && token.sessionKey) {
        // Migrate an existing timestamp-only row in place, retaining its name
        // and activity. Never transfer any outstanding verification grant.
        const legacy = state.rows.find(row => row.time === time && !row.key);
        if (legacy) {
          removed.push({...legacy});
          legacy.key = token.sessionKey;
          delete legacy.proof;
          delete legacy.until;
          delete legacy.verifiedUntil;
          current = legacy;
        }
      }
      if (!current) {
        if (state.rows.length >= sessionLimit) {
          const oldest = state.rows.reduce((a, b) => a.lastActive < b.lastActive ? a : b);
          removed.push(oldest);
          drop(state, oldest, now);
          record(state, oldest, 'revoke');
        }
        const name = data.deviceName == null ? '' : field(data.deviceName, 48);
        current = {handle: randomUUID(), time, key: token.sessionKey ?? null,
          signedIn: time * 1000, name, trusted: false, ...details};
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
      allow(old && (!current || old === current) && (old.key ?? null) === (token.sessionKey ?? null));
      delete old.proof;
      delete old.until;
      old.verifiedUntil = now + recentSeconds;
      if (old.time !== time) {
        removed.push(old);
        drop(state, old, now, true);
        current = {...old, time, lastActive: Date.now()};
        state.rows.push(current);
      }
    } else {
      if (!current) fail('failed-precondition', 'register_required');
      if (action === 'begin') {
        challenge = randomUUID();
        current.proof = digest(challenge);
        current.until = now + recentSeconds;
      } else if (action === 'others') {
        state.through = now;
        state.except = current.key ? 0 : time;
        state.revoked = state.revoked.filter(t => t > now);
        for (const row of state.rows) {
          if (row === current) continue;
          retire(state, row);
          removed.push(row);
        }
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
    if (challenge) return {proof: challenge};
    return action === 'leave' ? {} : visible(state, current);
  });
  if (action === 'others') disconnect(uid, other => other.auth_time !== time || other.sessionKey !== token.sessionKey);
  else if (removed.length) disconnect(uid, other => removed.some(row => sameSession(row, other)));
  if (alert.size) alertDevices(uid, [...alert]).catch(() => console.warn('security_alert_delivery_failed'));
  return result;
}

module.exports = {nchatSecurity: {run}, bindSession, checkNChatSession, sessionView, sessionRevoked, hiddenDevices};
