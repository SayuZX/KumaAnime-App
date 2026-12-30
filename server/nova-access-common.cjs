'use strict';

const {createRequire} = require('node:module');
const {resolve} = require('node:path');
const sdk = createRequire(resolve(__dirname, '../functions/package.json'));
const {FieldValue, Timestamp} = sdk('firebase-admin/firestore');
const {standingBlocks} = sdk('./lib/src/nchat/standing.js');

function fail(code, reason) {
  throw Object.assign(new Error(reason), {code});
}
function allow(value) {
  if (!value) fail('permission-denied', 'not_allowed');
}
function valid(value) {
  if (!value) fail('invalid-argument', 'invalid_data');
}

const map = value => value !== null && typeof value === 'object' && Object.getPrototypeOf(value) === Object.prototype;
const list = (value, max) => Array.isArray(value) && value.length <= max;
const integer = (value, min, max) => Number.isSafeInteger(value) && value >= min && value <= max;
const text = (value, max) => typeof value === 'string' && value.length <= 2 * max && value.isWellFormed() &&
  (value.length <= max || Array.from(value).length <= max) && !/[\x00-\x08\x0b\x0c\x0e-\x1f\u202a-\u202e]/u.test(value);
const member = (array, value) => Array.isArray(array) && array.includes(value);
const bool = value => typeof value === 'boolean';
const empty = value => list(value, 0);
const safeKey = key => key !== 'constructor' && key !== 'prototype' && key !== '__proto__';
const segment = value => typeof value === 'string' && value.length > 0 && value.length <= 512 && value.isWellFormed() && safeKey(value) &&
  value !== '.' && value !== '..' && !/[\\/\x00-\x1f\x7f]/u.test(value) && !/^__.*__$/.test(value);
const uidKey = value => segment(value) && /^[A-Za-z0-9_-]{1,128}$/.test(value);
const only = (data, keys) => map(data) && Object.keys(data).every(key => safeKey(key) && keys.includes(key));
const exact = (data, keys) => only(data, keys) && Object.keys(data).length === keys.length;
function pick(data, fields) {
  const result = {};
  for (const key of fields) if (Object.hasOwn(data, key)) result[key] = data[key];
  return result;
}

function parts(path, document = false) {
  valid(typeof path === 'string' && path.length <= 2048);
  const keys = path.split('/');
  valid(keys.length <= 8 && (!document || keys.length % 2 === 0) && keys.every(segment));
  return keys;
}

function timestamp(value) {
  valid(exact(value, ['$time']) && list(value.$time, 2));
  const [seconds, nanos] = value.$time;
  valid(integer(seconds, -62135596800, 253402300799) && integer(nanos, 0, 999999999));
  return new Timestamp(seconds, nanos);
}
const transform = (value, op) => exact(value, ['$op']) && value.$op === op;
function serverTime(value, acceptClientClock = false) {
  valid(transform(value, 'now') || (acceptClientClock && timestamp(value)));
  return FieldValue.serverTimestamp();
}

function https(value, max) {
  if (!text(value, max) || !/^https:\/\/[^/\s?#@\\]+(?:[/?#][^\s\\]*)?$/.test(value) || !URL.canParse(value)) return false;
  const url = new URL(value);
  return url.protocol === 'https:' && !url.username && !url.password;
}

const chatRoles = new Set(['member', 'beta tester', 'beta_tester', 'betatester', 'contributor', 'moderator',
  'administrator', 'admin', 'developer', 'owner', 'founder']);
function canChat(profile) {
  return profile?.anonymous !== true && profile?.provider !== 'anonymous' && !standingBlocks(profile, 'nchat') &&
    chatRoles.has(roleOf(profile));
}
const roleOf = profile => typeof profile?.role === 'string' ? profile.role.trim().toLowerCase() : '';
function identity(claims) {
  if (!uidKey(claims?.uid) || typeof claims.firebase?.sign_in_provider !== 'string' || !claims.firebase.sign_in_provider) {
    fail('unauthenticated', 'sign_in_required');
  }
  return claims.uid;
}

async function session(db, tx, claims) {
  const uid = claims.uid;
  const provider = claims.firebase.sign_in_provider;
  const registered = provider !== 'anonymous';
  const cache = new Map();
  function get(path) {
    if (!cache.has(path)) cache.set(path, tx.get(db.doc(path)));
    return cache.get(path);
  }
  const decoded = new Map();
  async function data(path) {
    if (!decoded.has(path)) decoded.set(path, (await get(path)).data());
    return decoded.get(path);
  }
  const profile = () => data(`users/${uid}`);
  // Anonymous ID tokens issued before linkWithCredential can outlive the guest.
  if (!registered && (await profile())?.anonymous === false) fail('unauthenticated', 'session_changed');
  const chat = async () => registered && canChat(await profile());
  const staff = async () => registered && ['founder', 'moderator'].includes(roleOf(await profile()));
  const requireFeature = async feature => allow(!standingBlocks(await profile(), feature));
  const rates = new Map();
  function charge(bucket, max, period = 60000) {
    const count = (rates.get(bucket)?.count ?? 0) + 1;
    rates.set(bucket, {max, period, count});
  }
  async function applyRates() {
    const ref = db.doc(`nchat_limits/${uid}`);
    const current = await get(ref.path);
    const patch = {};
    const now = Date.now();
    for (const [bucket, {max, period, count}] of rates) {
      const times = (current.get(bucket) ?? []).filter(t => t > now - period);
      if (times.length + count > max) fail('resource-exhausted', 'too_many_requests');
      for (let i = 0; i < count; i++) times.push(now);
      patch[bucket] = times;
    }
    tx.set(ref, patch, {merge: true});
  }
  return {db, tx, uid, claims, provider, registered, profile, chat, staff, get, data, charge, applyRates, requireFeature};
}

module.exports = {FieldValue, Timestamp, fail, allow, valid, map, list, integer, text, member, bool, empty,
  safeKey, segment, uidKey, only, exact, pick, parts, timestamp, transform, serverTime, https, canChat, roleOf, identity, session};
