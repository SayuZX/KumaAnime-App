'use strict';

const {randomBytes} = require('node:crypto');
const {deserialize} = require('node:v8');
const {ARRAY, TIME, REF, GEO, DocumentReference, Timestamp, invalid, validatePath, fieldPath, fieldAt,
  project, pack, unpack, map} = require('./nova-store-values.cjs');

// Index queried fields, not message text, media, saves or per-user nested maps.
// Changing these lists requires reindexing existing rows in the same migration.
const scalarIndexes = new Set([
  'createdAt', 'updatedAt', 'dueAt', 'expiresAt', 'lastMessageAt', 'lastBoardAt', 'since', 'at',
  'channelId', 'feedAt', 'pinnedAt', 'announcedAt', 'endsAt', 'pulse', 'score', 'xp', 'totalXp',
  'type', 'status', 'read', 'callerId', 'calleeId', 'kind', 'visibility', 'privacy', 'clanId',
  'username', 'displayName', 'nickname', 'episodesWatched', 'name', 'nameKey', 'publicSlug',
  'privateTokenHash', 'privateToken', 'token', 'uid', 'rootId', 'duplicateKey', 'priorityScore',
  'trendingScore', 'votes', 'reporterId', 'subjectUid', 'actorUid', 'action', 'refreshAt', 'avatarDecorationId',
]);
const arrayIndexes = new Set(['participants', 'interests', 'feedKeys', 'searchKeys', 'decorations']);
const name = '__name__';
const inequalities = new Set(['!=', '<', '<=', '>', '>=']);
const operators = new Set([...inequalities, '==', 'array-contains', 'array-contains-any', 'in']);

// SQLite compares BLOBs lexicographically. Prefix by value type and encode
// signed numbers in sortable IEEE order. The residual distinguishes adjacent
// int64s rounded onto the same double, keeping integer 1 and double 1 equal.
function numberKey(value) {
  if (Number.isNaN(value)) return Buffer.from([2]);
  const result = Buffer.allocUnsafe(11);
  const numeric = Number(value) || 0;
  result[0] = 3;
  result.writeDoubleBE(numeric, 1);
  if (numeric < 0) for (let i = 1; i <= 8; i++) result[i] ^= 255;
  else result[1] ^= 128;
  const residual = typeof value === 'bigint' && !Number.isSafeInteger(numeric) ? Number(value - BigInt(numeric)) : 0;
  result.writeUInt16BE(1024 + residual, 9);
  return result;
}

// Terminate each component, escaping only leaf bytes. Re-escaping an entire
// nested subtree once per level would grow exponentially with map depth.
function compositeKey(value) {
  const parts = [];
  function append(item) {
    if (Array.isArray(item) && item[0] === ARRAY) {
      parts.push('09');
      for (const child of item[1]) append(child);
    } else if (map(item)) {
      parts.push('0a');
      const keys = Object.keys(item).sort((a, b) => Buffer.compare(Buffer.from(a), Buffer.from(b)));
      for (const key of keys) {
        append(key);
        append(item[key]);
      }
    } else parts.push(sortKey(item).toString('hex'));
    parts.push('\0');
  }
  append(value);
  parts[0] = Array.isArray(value) ? '\x09' : '\x0a';
  return Buffer.from(parts.join(''));
}
function sortKey(value) {
  if (value === undefined) return null;
  if (value === null) return Buffer.from([0]);
  if (typeof value === 'boolean') return Buffer.from([1, Number(value)]);
  if (typeof value === 'number' || typeof value === 'bigint') return numberKey(value);
  if (typeof value === 'string') return Buffer.from('\x05' + value);
  if (Buffer.isBuffer(value)) return Buffer.concat([Buffer.from([6]), value]);
  if (Array.isArray(value)) {
    switch (value[0]) {
      case TIME: {
        const key = Buffer.allocUnsafe(11);
        key[0] = 4;
        key.writeUIntBE(value[1] + 62135596800, 1, 6);
        key.writeUInt32BE(value[2], 7);
        return key;
      }
      case REF: return Buffer.from('\x07' + value[1].split('/').join('\0'));
      case GEO: return Buffer.concat([Buffer.from([8]), numberKey(value[1]), numberKey(value[2])]);
    }
  }
  return compositeKey(value);
}

function configureQueries(sql) {
  // Rare ad hoc and nested predicates still run in SQLite before LIMIT;
  // the indexed hot paths below never deserialize skipped documents.
  sql.function('nova_key', {deterministic: true}, (blob, path) => sortKey(fieldAt(deserialize(blob), JSON.parse(path))));
  sql.function('nova_contains', {deterministic: true}, (blob, path, key) => {
    const array = fieldAt(deserialize(blob), JSON.parse(path));
    return Number(Array.isArray(array) && array[0] === ARRAY && array[1].some(v => sortKey(v).equals(key)));
  });
}

function indexFields(statements, ref, data, before) {
  const {collectionPath, id} = ref;
  const insert = statements('INSERT INTO entries(parent,field,value,id) VALUES(?,?,?,?) ON CONFLICT DO NOTHING');
  const remove = field => statements('DELETE FROM entries WHERE parent=? AND id=? AND field=?').run(collectionPath, id, field);
  if (before) {
    for (const key of Object.keys(before)) {
      if (before[key] !== data[key] && (scalarIndexes.has(key) || arrayIndexes.has(key))) remove(key);
    }
  }
  for (const key of Object.keys(data)) {
    const value = data[key];
    if (before && before[key] === value) continue;
    if (scalarIndexes.has(key)) insert.run(collectionPath, key, sortKey(value), id);
    if (arrayIndexes.has(key) && Array.isArray(value) && value[0] === ARRAY) {
      for (const item of value[1]) insert.run(collectionPath, key, sortKey(item), id);
    }
  }
}

class DocumentSnapshot {
  constructor(ref, row, mask) {
    this.ref = ref;
    this.id = ref.id;
    this.exists = !!row;
    if (row) {
      this.createTime = new Timestamp(row.created, row.created_ns);
      this.updateTime = new Timestamp(row.updated, row.updated_ns);
      this._data = row.body ? project(deserialize(row.body), mask) : {};
    }
  }
  data() { return unpack(this.ref.firestore, this._data); }
  get(path) { return unpack(this.ref.firestore, fieldAt(this._data, fieldPath(path))); }
}

function canonical(field) {
  const parts = fieldPath(field);
  return parts.length === 1 ? parts[0] : parts;
}

function autoId() {
  const alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789';
  let id = '';
  while (id.length < 20) {
    for (const b of randomBytes(24)) {
      if (b < 248) id += alphabet[b % 62];
      if (id.length === 20) break;
    }
  }
  return id;
}

class Query {
  constructor(db, path, options = {}) {
    this.firestore = db;
    this.path = path;
    this.options = options;
  }
  _with(values) { return new Query(this.firestore, this.path, {...this.options, ...values}); }
  where(field, op, value) {
    if (!operators.has(op)) invalid('Invalid query operator');
    if ((op === 'in' || op === 'array-contains-any') && (!Array.isArray(value) || !value.length)) invalid('Empty query list');
    return this._with({filters: [...this.options.filters ?? [], [canonical(field), op, value]]});
  }
  orderBy(field, direction = 'asc') {
    if (direction !== 'asc' && direction !== 'desc') invalid('Invalid query order');
    return this._with({order: [...this.options.order ?? [], [canonical(field), direction]]});
  }
  startAt(...values) { return this._with({start: {values, inclusive: true}}); }
  startAfter(...values) { return this._with({start: {values, inclusive: false}}); }
  endAt(...values) { return this._with({end: {values, inclusive: true}}); }
  endBefore(...values) { return this._with({end: {values, inclusive: false}}); }
  limit(limit) {
    if (!Number.isSafeInteger(limit) || limit < 0) invalid('Invalid limit');
    return this._with({limit});
  }
  limitToLast(limit) { return this.limit(limit)._with({reverse: true}); }
  select(...fields) { return this._with({mask: fields.map(fieldPath)}); }
  count() { return this._with({count: true}); }
  get() { return this.firestore._get(this); }
  onSnapshot(next, error) { return this.firestore._listen(this, next, error); }
}

class CollectionReference extends Query {
  constructor(db, path) {
    super(db, validatePath(path, true));
    this.id = path.slice(path.lastIndexOf('/') + 1);
  }
  get parent() { return this.path === this.id ? null : this.firestore.doc(this.path.slice(0, this.path.lastIndexOf('/'))); }
  doc(id = autoId()) { return this.firestore.doc(`${this.path}/${validatePath(id, true)}`); }
  async add(data) {
    const ref = this.doc();
    await ref.create(data);
    return ref;
  }
}

function cursorPredicate(order, values, start, inclusive, bind) {
  if (values.length === 1 && values[0] instanceof DocumentSnapshot) {
    const snap = values[0];
    values = order.map(([field]) => field === name ? snap.id : fieldAt(snap._data, Array.isArray(field) ? field : [field]));
  } else {
    values = values.map((value, i) => order[i]?.[0] === name ? value : pack(value));
  }
  if (!values.length || values.length > order.length || values.includes(undefined)) invalid('Invalid query cursor');
  const keys = values.map((value, i) => bind(order[i][0], value));
  const terms = order.slice(0, keys.length);
  const sign = direction => (direction === 'asc') === start ? '>' : '<';
  const equals = inclusive ? '=' : '';
  // A row-value comparison lets SQLite seek straight to the next history
  // page, even if many messages share the same commit timestamp.
  if (terms.every(([, direction]) => direction === terms[0][1])) {
    return `(${terms.map(t => t[2]).join(',')}) ${sign(terms[0][1])}${equals} (${keys.join(',')})`;
  }
  const alternatives = terms.map(([, direction, column], i) => {
    const prefix = terms.slice(0, i).map((t, j) => `${t[2]}=${keys[j]}`);
    prefix.push(`${column} ${sign(direction)}${i === keys.length - 1 ? equals : ''} ${keys[i]}`);
    return `(${prefix.join(' AND ')})`;
  });
  return `(${alternatives.join(' OR ')})`;
}

function runQuery(statements, query) {
  const {filters = [], order = [], start, end, limit, mask, count, reverse} = query.options;
  const args = {};
  let n = 0;
  function bind(value) {
    const key = `p${++n}`;
    args[key] = value;
    return `:${key}`;
  }
  const queryKey = (field, value) => {
    if (field !== name) return sortKey(value);
    const id = value instanceof DocumentReference ? value.id : value;
    if (typeof id !== 'string' || id.includes('/') || !id) invalid('Invalid document ID');
    return id;
  };
  const cursorKey = (field, value) => bind(queryKey(field, value));
  const parent = bind(query.path);
  const sort = [...order];
  if (!sort.length) {
    const range = filters.find(([, op]) => inequalities.has(op));
    if (range) sort.push([range[0], 'asc']);
  }
  if (!sort.some(([field]) => field === name)) sort.push([name, sort.at(-1)?.[1] ?? 'asc']);

  const predicates = [];
  const indexes = new Map();
  const joins = [];
  let primary = 'd';
  const dataPath = field => bind(JSON.stringify(Array.isArray(field) ? field : [field]));
  function column(field, array = false) {
    if (field === name) return `${primary}.id`;
    if (!(array ? arrayIndexes : scalarIndexes).has(field)) return `nova_key(d.body,${dataPath(field)})`;
    if (!array && indexes.has(field)) return indexes.get(field);
    const alias = `e${joins.length}`;
    joins.push(`entries ${alias}`);
    if (joins.length === 1) primary = alias;
    else predicates.push(`${alias}.id=${primary}.id`);
    predicates.push(`${alias}.parent=${parent}`, `${alias}.field=${bind(field)}`);
    if (!array) indexes.set(field, `${alias}.value`);
    return `${alias}.value`;
  }

  // Drive ordered reads from the first order index. For equality-only reads
  // (e.g. the inbox), start with the matching IDs rather than scanning chats.
  for (const [field] of sort) if (scalarIndexes.has(field)) column(field);
  for (const [field, op, value] of filters) {
    const array = op === 'array-contains' || op === 'array-contains-any';
    const many = op === 'in' || op === 'array-contains-any';
    const values = many ? value : [value];
    let type;
    const keys = values.map(v => {
      const valueKey = queryKey(field, field === name ? v : pack(v));
      type = valueKey[0];
      return bind(valueKey);
    });
    if (array && !arrayIndexes.has(field)) {
      const path = dataPath(field);
      predicates.push(`(${keys.map(k => `nova_contains(d.body,${path},${k})`).join(' OR ')})`);
      continue;
    }
    if (array && many) {
      const filter = `parent=${parent} AND field=${bind(field)} AND value IN (${keys.join(',')})`;
      if (primary === 'd') predicates.push(`d.id IN (SELECT id FROM entries WHERE ${filter})`);
      else predicates.push(`EXISTS (SELECT 1 FROM entries WHERE ${filter} AND id=${primary}.id)`);
      continue;
    }
    const expr = column(field, array);
    // Ordering spans all types, but a range predicate must match the operand
    // type. NaN and ordinary numbers share one range (prefixes 2 and 3).
    if (field !== name && inequalities.has(op) && op !== '!=') {
      if (op[0] === '<') predicates.push(`${expr} >= ${bind(Buffer.from([type === 3 ? 2 : type]))}`);
      else predicates.push(`${expr} < ${bind(Buffer.from([type === 2 ? 4 : type + 1]))}`);
    }
    if (many) predicates.push(`${expr} IN (${keys.join(',')})`);
    else predicates.push(`${expr} ${inequalities.has(op) ? op : '='} ${keys[0]}`);
  }
  const terms = sort.map(([field, direction]) => [field, direction, column(field)]);
  for (const [, , expr] of terms) if (expr.startsWith('nova_key(')) predicates.push(`${expr} IS NOT NULL`);
  if (start) predicates.push(cursorPredicate(terms, start.values, true, start.inclusive, cursorKey));
  if (end) predicates.push(cursorPredicate(terms, end.values, false, end.inclusive, cursorKey));
  if (joins.length) predicates.push(`d.id=${primary}.id`);
  predicates.push(`d.parent=${parent}`);
  joins.push('documents d');
  const selection = count ? `${primary}.id` : `d.id,d.created,d.created_ns,d.updated,d.updated_ns${mask?.length === 0 ? '' : ',d.body'}`;
  let sql = `SELECT ${selection} FROM ${joins.join(' CROSS JOIN ')} WHERE ${predicates.join(' AND ')}`;
  if (!count) sql += ' ORDER BY ' + terms.map(([, dir, expr]) => `${expr} ${(dir === 'desc') !== !!reverse ? 'DESC' : 'ASC'}`).join(',');
  if (limit !== undefined) sql += ` LIMIT ${bind(limit)}`;
  if (count) {
    const result = statements(`SELECT count(*) AS count FROM (${sql})`).get(args);
    return {data: () => ({count: result.count})};
  }
  const docs = [];
  for (const row of statements(sql).iterate(args)) {
    docs.push(new DocumentSnapshot(query.firestore.doc(`${query.path}/${row.id}`), row, mask));
  }
  if (reverse) docs.reverse();
  return {docs, size: docs.length, empty: !docs.length, forEach: fn => docs.forEach(fn)};
}

module.exports = {Query, CollectionReference, DocumentSnapshot, indexFields, configureQueries, runQuery};
