'use strict';

const {createRequire} = require('node:module');
const {resolve} = require('node:path');
const {isDeepStrictEqual} = require('node:util');
const functions = createRequire(resolve(__dirname, '../functions/package.json'));
const {FieldPath, FieldValue, GeoPoint, GrpcStatus, Timestamp} = functions('firebase-admin/firestore');

function invalid(message) {
  throw Object.assign(new Error(message), {code: GrpcStatus.INVALID_ARGUMENT});
}

function validatePath(path, collection) {
  if (typeof path !== 'string' || path.includes('\0') || !path.isWellFormed()) invalid('Invalid document path');
  const parts = path.split('/');
  if ((parts.length % 2 === 1) !== collection || parts.some(part => !part || part === '.' || part === '..')) {
    invalid('Invalid document path');
  }
  return path;
}

class DocumentReference {
  constructor(db, path) {
    this.firestore = db;
    this.path = validatePath(path, false);
    const slash = path.lastIndexOf('/');
    this.collectionPath = path.slice(0, slash);
    this.id = path.slice(slash + 1);
  }
  get parent() { return this.firestore.collection(this.collectionPath); }
  collection(name) { return this.firestore.collection(`${this.path}/${validatePath(name, true)}`); }
  isEqual(other) { return other instanceof DocumentReference && this.firestore === other.firestore && this.path === other.path; }
  get() { return this.firestore._get(this); }
  onSnapshot(next, error) { return this.firestore._listen(this, next, error); }
  async create(data) { return (await this.firestore.batch().create(this, data).commit())[0]; }
  async set(data, options) { return (await this.firestore.batch().set(this, data, options).commit())[0]; }
  async update(data, condition) { return (await this.firestore.batch().update(this, data, condition).commit())[0]; }
  async delete(condition) { return (await this.firestore.batch().delete(this, condition).commit())[0]; }
}

function fieldPath(field) {
  if (field instanceof FieldPath) return field.segments;
  if (typeof field !== 'string' || !field || field.startsWith('.') || field.endsWith('.') || field.includes('..')) invalid('Invalid field path');
  return field.split('.');
}

function map(value) {
  if (!value || typeof value !== 'object') return false;
  const proto = Object.getPrototypeOf(value);
  return proto === Object.prototype || proto === null;
}

function fieldAt(data, path) {
  for (const part of path) {
    if (!map(data) || !Object.hasOwn(data, part)) return undefined;
    data = data[part];
  }
  return data;
}

// Field names are user data. In particular, assigning __proto__ on {} must
// define an own property, never invoke the legacy Object.prototype setter.
function put(object, key, value) {
  if (key === '__proto__') Object.defineProperty(object, key, {value, enumerable: true, writable: true, configurable: true});
  else object[key] = value;
}

function putAt(object, path, value) {
  for (let i = 0; i < path.length - 1; i++) {
    const key = path[i];
    const child = Object.hasOwn(object, key) && map(object[key]) ? object[key] : undefined;
    if (!child && value === undefined) return;
    // Only the changed branch is detached from the previous document.
    const next = {...child};
    put(object, key, next);
    object = next;
  }
  if (value === undefined) delete object[path.at(-1)];
  else put(object, path.at(-1), value);
}

function project(data, fields) {
  if (!fields) return data;
  const result = {};
  for (const path of fields) {
    const value = fieldAt(data, path);
    if (value !== undefined) putAt(result, path, value);
  }
  return result;
}

// On disk: v8's backwards-compatible binary format. Maps retain their actual
// keys. Every array is tagged, so a user array or map cannot impersonate a
// timestamp or reference. Int64 is bigint, double is number, bytes stay binary.
const ARRAY = 0, TIME = 1, REF = 2, GEO = 3;
const minInt = -(1n << 63n), maxInt = (1n << 63n) - 1n;
const timeValue = time => [TIME, time.seconds, time.nanoseconds];
const integer = value => Number.isSafeInteger(value) && !Object.is(value, -0);

function unpack(db, value, exact = false) {
  if (Array.isArray(value)) {
    switch (value[0]) {
      case ARRAY: return value[1].map(item => unpack(db, item, exact));
      case TIME: return new Timestamp(value[1], value[2]);
      case REF: return db.doc(value[1]);
      case GEO: return new GeoPoint(value[1], value[2]);
      default: throw new Error('Unknown Nova value type');
    }
  }
  if (map(value)) {
    const result = {};
    for (const key of Object.keys(value)) put(result, key, unpack(db, value[key], exact));
    return result;
  }
  if (typeof value === 'bigint' && !exact) return Number(value);
  // v8.deserialize may return a view into the snapshot's own backing bytes.
  if (Buffer.isBuffer(value) && !exact) return Buffer.from(value);
  return value;
}

function transform(value, before, now) {
  switch (value.methodName) {
    case 'FieldValue.serverTimestamp': return timeValue(now);
    case 'FieldValue.increment': {
      const delta = pack(value.operand);
      if (typeof before !== 'number' && typeof before !== 'bigint') return delta;
      if (typeof before !== 'bigint' || typeof delta !== 'bigint') return Number(before) + Number(delta);
      const next = before + delta;
      return next < minInt ? minInt : next > maxInt ? maxInt : next;
    }
    case 'FieldValue.arrayUnion':
    case 'FieldValue.arrayRemove': {
      const current = Array.isArray(before) && before[0] === ARRAY ? before[1] : [];
      const elements = value.elements.map(item => pack(item));
      if (value.methodName === 'FieldValue.arrayRemove') {
        return [ARRAY, current.filter(item => !elements.some(element => equal(element, item)))];
      }
      const result = current.slice();
      for (const item of elements) if (!result.some(element => equal(element, item))) result.push(item);
      return [ARRAY, result];
    }
    default: invalid('Unsupported field transform');
  }
}

function pack(value, exact = false, before, now, merge = false) {
  if (value === null || typeof value === 'string' || typeof value === 'boolean') return value;
  if (typeof value === 'number') return !exact && integer(value) ? BigInt(value) : value;
  if (typeof value === 'bigint' && value >= minInt && value <= maxInt) return value;
  if (value instanceof Timestamp) return timeValue(value);
  if (value instanceof Date) return timeValue(Timestamp.fromDate(value));
  if (value instanceof GeoPoint) return [GEO, value.latitude, value.longitude];
  if (value instanceof DocumentReference) return [REF, value.path];
  if (value instanceof Uint8Array) return Buffer.isBuffer(value) ? value : Buffer.from(value.buffer, value.byteOffset, value.byteLength);
  if (Array.isArray(value)) return [ARRAY, value.map(item => pack(item, exact))];
  if (value instanceof FieldValue && now) {
    if (merge && value.methodName === 'FieldValue.delete') return undefined;
    return transform(value, before, now);
  }
  if (!map(value)) invalid('Unsupported document value');
  const keys = Object.keys(value);
  const result = merge && map(before) && keys.length ? {...before} : {};
  for (const key of keys) {
    const previous = map(before) && Object.hasOwn(before, key) ? before[key] : undefined;
    const item = pack(value[key], exact, previous, now, merge);
    if (item === undefined) delete result[key];
    else put(result, key, item);
  }
  return result;
}

// Replacing a binary world shard does not need to read its previous bytes.
// Only transforms relative to existing fields need a full preimage on set.
function needsBefore(value) {
  if (value instanceof FieldValue) return value.methodName !== 'FieldValue.serverTimestamp';
  if (!map(value)) return false;
  for (const key of Object.keys(value)) if (needsBefore(value[key])) return true;
  return false;
}
function writeData(op, data, before, now, merge) {
  if (!map(data)) invalid('Expected document data');
  if (op !== 'update') {
    if (merge && before && !Object.keys(data).length) return before;
    return pack(data, false, before, now, merge);
  }
  const result = {...before};
  for (const field of Object.keys(data)) {
    const path = fieldPath(field);
    const value = data[field];
    const remove = value instanceof FieldValue && value.methodName === 'FieldValue.delete';
    putAt(result, path, remove ? undefined : pack(value, false, fieldAt(before, path), now));
  }
  return result;
}

function equal(a, b) {
  if (a === b) return true;
  if (typeof a === 'bigint' && typeof b === 'number') return Number.isInteger(b) && BigInt(b) === a;
  if (typeof a === 'number' && typeof b === 'bigint') return Number.isInteger(a) && BigInt(a) === b;
  if (isDeepStrictEqual(a, b)) return true;
  if (Array.isArray(a) && Array.isArray(b) && a[0] === ARRAY && b[0] === ARRAY) {
    return a[1].length === b[1].length && a[1].every((item, index) => equal(item, b[1][index]));
  }
  return map(a) && map(b) && Object.keys(a).length === Object.keys(b).length &&
    Object.keys(a).every(key => Object.hasOwn(b, key) && equal(a[key], b[key]));
}

module.exports = {ARRAY, TIME, REF, GEO, DocumentReference, GrpcStatus, Timestamp, invalid, validatePath,
  fieldPath, fieldAt, project, pack, unpack, writeData, needsBefore, map};
