'use strict';

const {createRequire} = require('node:module');
const {resolve} = require('node:path');
const {createHash, randomUUID} = require('node:crypto');
const sdk = createRequire(resolve(__dirname, '../functions/package.json'));
const {db, auth} = sdk('./lib/src/core/firebase.js');
const {deliverPush, targetsFor} = sdk('./lib/src/notifications/messageNotifications.js');
const {notificationPolicy} = sdk('./lib/src/notifications/policy.js');
const {FieldValue, allow, valid, fail, text, uidKey, pick} = require('./nova-access-common.cjs');
const {removeDevice} = require('./nchat-notifications.cjs');
const {notifyAccount} = require('./registration-mail.cjs');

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

function sessionState(data) {
  return {through: 0, except: 0, alerts: true, revoked: [], retired: [], rows: [], activity: [], ...data};
}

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
  const [securityDoc, expiry] = await db.getAll(security(uid), db.doc(`nchat_standing_due/${uid}`));
  const state = securityDoc.data();
  assertAllowed(state, claims);
  if (claims.firebase.sign_in_provider === 'google.com') {
    const subjects = claims.firebase.identities?.['google.com'];
    if (!Array.isArray(subjects) || subjects.length !== 1 || typeof subjects[0] !== 'string' ||
        !state?.googleSubject || state.googleSubject !== digest(subjects[0])) {
      fail('unauthenticated', 'invalid_session');
    }
  }
  if (expiry.get('dueAt') <= Date.now()) await require('./nchat-standing.cjs').nchatStanding.refresh(uid);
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

function devicePolicy(state, devices) {
  const active = new Map();
  if (state?.deleted || state?.deleting) return active;
  const installations = new Map();
  for (const device of devices) {
    const key = device.get('installation');
    // Unbound clients predate the session registry. Modern clients must
    // finish linking their push ID before receiving any private data.
    if (!state && !key) active.set(device.id, false);
    if (key) installations.set(device.id, key);
  }
  for (const row of state?.rows ?? []) {
    if (!row.push || expired(row) || state.retired?.includes(row.key)) continue;
    const key = installations.get(row.push);
    if (key && key !== row.key) continue;
    active.set(row.push, row.hidden === true || active.get(row.push) === true);
  }
  return active;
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

function queueLogin(tx, ref, state, current) {
  if (!state.alerts || process.env.NOVA_NCHAT_OUTBOX !== '1') return;
  // Lease each recipient separately: retrying one token must not alert all
  // successful siblings again. Never put a token or installation proof here.
  for (const row of state.rows) {
    if (!row.push || row.push === current.push || (row.key && row.key === current.key)) continue;
    tx.create(db.collection('nchat_outbox').doc(), {
      source: ref, ownerUid: ref.id, login: current.handle, recipient: row.handle,
      attempts: 0, dueAt: FieldValue.serverTimestamp(),
    });
  }
}

async function dispatchLogin(ref, uid, login, recipient) {
  if (ref.path !== `nchat_security/${uid}` || recipient === login) return;
  const [security, account] = await db.getAll(ref, db.doc(`users/${uid}/nchatSettings/account`));
  const state = security.data();
  if (!state?.alerts || state.deleted || state.deleting) return;
  const active = state.rows.filter(row => !expired(row) && !state.retired?.includes(row.key));
  const sender = active.find(row => row.handle === login);
  const receiver = active.find(row => row.handle === recipient);
  if (!receiver?.push || (sender?.key && sender.key === receiver.key)) return;
  const targets = await targetsFor(uid, 'securityNotifications');
  const target = targets.find(item => item.refs.some(device => device.id === receiver.push));
  if (!target) return;
  // Two registrations may alias one FCM token during a token refresh.
  const matches = row => target.refs.some(device => device.id === row.push &&
    (!device.get('installation') || device.get('installation') === row.key));
  if ((sender && matches(sender)) || active.find(matches) !== receiver) return;
  // Security has a separate opt-in. Quiet hours silence the warning without
  // concealing a sign-in from an account that requested security alerts.
  const policy = notificationPolicy(account.get('values') ?? {}, {}, undefined, {}, Date.now());
  const {sound, vibration, vibrationPattern, notificationTone, badgeEnabled} = policy.settings;
  const audible = policy.allows('security', 'security');
  const result = await deliverPush([target], id => ({
    kind: 'security', recipientUid: uid, updateId: digest(`login:${uid}:${login}`),
    sound: audible ? sound : 'false', vibration: audible ? vibration : 'false',
    vibrationPattern, notificationTone, badgeEnabled,
    title: id ? 'Login baru di NChat' : 'New NChat sign-in',
    body: id ? 'Periksa perangkat terhubung jika ini bukan Anda.' : 'Review connected devices if this wasn’t you.',
  }));
  if (result.transient) throw new Error('security_alert_delivery_transient');
  if (result.failure) console.warn('security_alert_delivery_failed');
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
    tx.set(ref, {deleting: true});
  });
  await finishAccountDeletion(ref);
  return {deleted: true};
}

// Auth and SQLite cannot share a transaction. Keep the confirmed intent and
// session denial durable until every idempotent cleanup step has committed.
async function finishAccountDeletion(ref) {
  const uid = ref.id;
  disconnect(uid, () => true);
  try {
    await auth.deleteUser(uid);
  } catch (error) {
    if (error.code !== 'auth/user-not-found') throw error;
  }
  // Shared messages, billing ledgers and other users' records are retained.
  await db.recursiveDelete(db.doc(`users/${uid}`));
  await db.recursiveDelete(db.doc(`nova_progression/${uid}`));
  await db.runTransaction(async tx => {
    const handles = await tx.get(db.collection('usernames').where('uid', '==', uid));
    const tokens = await tx.get(db.collection('nchat_push_owners').where('uid', '==', uid));
    for (const collection of ['nchat_violations', 'nchat_suspensions']) {
      const history = await tx.get(db.collection(collection).where('uid', '==', uid).select());
      for (const doc of history.docs) tx.delete(doc.ref);
    }
    tx.delete(db.doc(`nchat_standing_due/${uid}`));
    for (const doc of handles.docs) tx.delete(doc.ref);
    for (const doc of tokens.docs) tx.delete(doc.ref);
    tx.delete(db.doc(`account_recovery/account_${uid}`));
    tx.set(ref, {deleted: true});
  });
}

async function recoverAccountDeletions() {
  const pending = await db.collection('nchat_security').where('deleting', '==', true).select().get();
  for (const doc of pending.docs) {
    try {
      await finishAccountDeletion(doc.ref);
    } catch (error) {
      // IAM failures affect the whole project. Keep the durable session denial and retry on the next start.
      if (error.code !== 'auth/insufficient-permission') throw error;
      console.error('nova_account_deletion_pending', error.code);
      break;
    }
  }
}

function requireVerified(current, now) {
  if (!(current?.verifiedUntil >= now)) fail('failed-precondition', 'reauth_required');
}

// Ordinary device-management proofs are not sufficient to add or remove credentials.
async function consumeReauthentication(token) {
  const ref = security(token.uid);
  await db.runTransaction(async tx => {
    const state = (await tx.get(ref)).data();
    const current = assertAllowed(state, token);
    const now = nowSeconds();
    if (!token.sessionKey || !(current?.credentialsUntil >= now) || token.auth_time < now - recentSeconds ||
        token.auth_time > now + 30) fail('failed-precondition', 'reauth_required');
    delete current.credentialsUntil;
    delete current.verifiedUntil;
    tx.update(ref, {rows: state.rows});
  });
}

async function revokeAccountSessions(uid, event, at = Date.now()) {
  const ref = security(uid);
  const through = Math.floor(at / 1000);
  await db.runTransaction(async tx => {
    const state = sessionState((await tx.get(ref)).data());
    if (state.deleted || state.deleting || state.revokedAt >= at) return;
    state.revokedAt = at;
    state.through = Math.max(state.through, through);
    state.except = 0;
    state.revoked = state.revoked.filter(time => time > state.through);
    const removed = state.rows.filter(row => row.time <= through || row.lastActive <= at);
    state.rows = state.rows.filter(row => row.time > through && row.lastActive > at);
    for (const row of removed) {
      if (!state.rows.some(other => other.key === row.key)) retire(state, row);
      if (row.push && !state.rows.some(other => other.push === row.push)) {
        await removeDevice(tx, db.doc(`users/${uid}/devices/${row.push}`));
      }
    }
    state.activity.unshift({event, device: 'Nova', at});
    state.activity.length = Math.min(historyLimit, state.activity.length);
    tx.set(ref, state);
  });
  disconnect(uid, other => other.auth_time <= through);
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
  let newDevice = false;
  const result = await db.runTransaction(async tx => {
    const state = sessionState((await tx.get(ref)).data());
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
        const device = await tx.get(db.doc(`users/${uid}/devices/${data.push}`));
        const installation = device.get('installation');
        allow(!installation || installation === token.sessionKey);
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
          delete legacy.credentialsAfter;
          delete legacy.credentialsUntil;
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
        newDevice = state.alerts && state.rows.length > 0 && !state.rows.some(row => row.key === current.key) &&
          !(state.notifiedAt > Date.now() - 60_000);
        if (newDevice) state.notifiedAt = Date.now();
        queueLogin(tx, ref, state, current);
        record(state, current, 'login');
        state.rows.push(current);
      } else {
        if (details.push && current.push && current.push !== details.push &&
            !state.rows.some(row => row !== current && row.push === current.push)) {
          await removeDevice(tx, db.doc(`users/${uid}/devices/${current.push}`));
        }
        Object.assign(current, details);
      }
    } else if (action === 'resume') {
      // Move only the session that requested this one-use proof. A new login
      // must not be able to take over another device's trusted designation.
      valid(typeof data.proof === 'string' && data.proof.length === 36);
      const proof = digest(data.proof);
      const old = state.rows.find(row => row.proof === proof && row.until >= now);
      allow(old && (!current || old === current) && (old.key ?? null) === (token.sessionKey ?? null));
      if (old.credentialsAfter !== undefined) {
        if (time <= old.credentialsAfter) fail('failed-precondition', 'reauth_required');
        old.credentialsUntil = now + recentSeconds;
        delete old.credentialsAfter;
      }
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
        delete current.credentialsAfter;
        delete current.credentialsUntil;
        if (data.credentials === true) {
          if (!token.sessionKey) fail('failed-precondition', 'reauth_required');
          current.credentialsAfter = Math.max(nowSeconds(), time);
        }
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
      if (row.push && !state.rows.some(other => other.push === row.push)) {
        await removeDevice(tx, db.doc(`users/${uid}/devices/${row.push}`));
      }
    }
    tx.set(ref, state);
    if (challenge) return {proof: challenge, ...(data.credentials === true && {
      retryAfterMs: Math.max(0, (current.credentialsAfter + 1) * 1000 - Date.now() + 50),
    })};
    return action === 'leave' ? {} : visible(state, current);
  });
  if (newDevice && token.email_verified === true && token.email) {
    void notifyAccount(token.email, 'newDevice', data.locale === 'id' ? 'id' : 'en');
  }
  if (action === 'others') disconnect(uid, other => other.auth_time !== time || other.sessionKey !== token.sessionKey);
  else if (removed.length) disconnect(uid, other => removed.some(row => sameSession(row, other)));
  return result;
}

module.exports = {nchatSecurity: {run}, bindSession, checkNChatSession, sessionView, sessionRevoked,
  devicePolicy, dispatchLogin, recoverAccountDeletions, consumeReauthentication, revokeAccountSessions, sessionState};
