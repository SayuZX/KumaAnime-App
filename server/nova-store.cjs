'use strict';

const {DatabaseSync} = require('node:sqlite');
const {closeSync, openSync} = require('node:fs');
const {serialize, deserialize} = require('node:v8');
const {setTimeout: delay} = require('node:timers/promises');
const {DocumentReference, GrpcStatus, Timestamp, invalid, fieldPath, map, pack, unpack,
  writeData, needsBefore} = require('./nova-store-values.cjs');
const {Query, CollectionReference, DocumentSnapshot, indexFields, configureQueries, runQuery} = require('./nova-store-query.cjs');

const schema = `
  CREATE TABLE IF NOT EXISTS documents (
    parent TEXT NOT NULL, id TEXT NOT NULL,
    created INTEGER NOT NULL, created_ns INTEGER NOT NULL,
    updated INTEGER NOT NULL, updated_ns INTEGER NOT NULL,
    handle TEXT, body BLOB NOT NULL,
    PRIMARY KEY(parent,id)
  ) WITHOUT ROWID;
  CREATE INDEX IF NOT EXISTS users_handle ON documents(handle) WHERE handle IS NOT NULL;
  CREATE TABLE IF NOT EXISTS entries (
    parent TEXT NOT NULL, field TEXT NOT NULL, value BLOB NOT NULL, id TEXT NOT NULL,
    PRIMARY KEY(parent,field,value,id),
    FOREIGN KEY(parent,id) REFERENCES documents(parent,id) ON DELETE CASCADE
  ) WITHOUT ROWID;
  CREATE INDEX IF NOT EXISTS entries_document ON entries(parent,id,field);
  CREATE TABLE IF NOT EXISTS clock (
    singleton INTEGER PRIMARY KEY CHECK(singleton=1),
    seconds INTEGER NOT NULL, nanos INTEGER NOT NULL, revision INTEGER NOT NULL
  );
  INSERT OR IGNORE INTO clock VALUES(1,0,0,0);
  CREATE TABLE IF NOT EXISTS changes (revision INTEGER PRIMARY KEY, paths BLOB NOT NULL);
  PRAGMA user_version=1;`;
const metadata = 'created,created_ns,updated,updated_ns';
const documentKey = ' WHERE parent=? AND id=?';
const allPaths = ['*'];
const history = 1024;
const changeLimit = 256;
const busy = error => error.code === 'ERR_SQLITE_ERROR' && (error.errcode & 255) === 5;

function initialize(sql) {
  sql.exec('PRAGMA busy_timeout=5000; PRAGMA journal_mode=WAL; PRAGMA synchronous=FULL; PRAGMA foreign_keys=ON;');
  const {user_version: version} = sql.prepare('PRAGMA user_version').get();
  if (version === 0) sql.exec(`BEGIN IMMEDIATE; ${schema} COMMIT;`);
  else if (version !== 1) throw new Error('Unsupported Nova database version');
  sql.exec('PRAGMA busy_timeout=0;');
  configureQueries(sql);
  const cache = new Map();
  return text => {
    let statement = cache.get(text);
    if (!statement) {
      statement = sql.prepare(text);
      if (cache.size >= 256) cache.delete(cache.keys().next().value);
      cache.set(text, statement);
    }
    return statement;
  };
}

function fail(code, message) { throw Object.assign(new Error(message), {code}); }
function checkRef(db, ref) {
  if (!(ref instanceof DocumentReference) || ref.firestore !== db) invalid('Expected a local document reference');
}

function getAll(db, refs) {
  let mask;
  if (refs.length && !(refs.at(-1) instanceof DocumentReference)) {
    const {fieldMask} = refs.pop();
    if (!Array.isArray(fieldMask)) invalid('Invalid field mask');
    mask = fieldMask.map(fieldPath);
  }
  return refs.map(ref => db._read(ref, mask));
}

class Writes {
  constructor(db) {
    this.db = db;
    this.operations = [];
  }
  _append(op, ref, data, condition, merge) {
    if (!this.operations || this.readOnly) fail(GrpcStatus.FAILED_PRECONDITION, 'Not writable');
    checkRef(this.db, ref);
    this.operations.push({op, ref, data, condition, merge});
    return this;
  }
  create(ref, data) { return this._append('create', ref, data); }
  set(ref, data, options) { return this._append('set', ref, data, undefined, options?.merge === true); }
  update(ref, data, condition) { return this._append('update', ref, data, condition); }
  delete(ref, condition) { return this._append('delete', ref, undefined, condition); }
}

class Batch extends Writes {
  async commit() {
    const operations = this.operations;
    if (!operations) fail(GrpcStatus.FAILED_PRECONDITION, 'Batch already committed');
    this.operations = null;
    return this.db._schedule(() => this.db._transaction(false, () => this.db._apply(operations)));
  }
}

class Transaction extends Writes {
  constructor(db, readOnly) {
    super(db);
    this.readOnly = readOnly;
  }
  _check() {
    if (!this.operations) fail(GrpcStatus.FAILED_PRECONDITION, 'Transaction complete');
  }
  async get(ref) { this._check(); return this.db._read(ref); }
  async getAll(...refs) { this._check(); return getAll(this.db, refs); }
  async usersByHandle(handle) {
    this._check();
    const result = this.db._statement(`SELECT id,${metadata},body FROM documents
      WHERE handle=? AND parent='users' ORDER BY id LIMIT 2`).all(handle);
    return result.map(row => new DocumentSnapshot(this.db.doc(`users/${row.id}`), row));
  }
}

function checkCondition(op, row, condition) {
  if (op === 'create' && row) fail(GrpcStatus.ALREADY_EXISTS, 'Document already exists');
  if (op === 'update' && !row) fail(GrpcStatus.NOT_FOUND, 'Document not found');
  if (!condition) return;
  const {exists, lastUpdateTime: time} = condition;
  if ((exists !== undefined && exists !== !!row) || (time && (!row || time.seconds !== row.updated || time.nanoseconds !== row.updated_ns))) {
    fail(GrpcStatus.FAILED_PRECONDITION, 'Document precondition failed');
  }
}

function after(a, b) {
  return a.seconds > b.seconds || (a.seconds === b.seconds && a.nanoseconds > b.nanoseconds);
}

// A commit has one timestamp for all its documents, outbox references and
// transforms. Persist the clock to prevent lease/version reuse across writers
// and restarts, even when wall time stops or goes backwards.
function commitTime(statement) {
  const {seconds, nanos} = statement('SELECT seconds,nanos FROM clock').get();
  const now = Timestamp.now();
  if (now.seconds > seconds || (now.seconds === seconds && now.nanoseconds > nanos)) return now;
  const next = (Math.floor(nanos / 1000) + 1) * 1000;
  return next < 1e9 ? new Timestamp(seconds, next) : new Timestamp(seconds + 1, 0);
}

function persist(statement, ref, data, created, updated, before) {
  const {collectionPath, id} = ref;
  const handle = collectionPath === 'users' && typeof data.username === 'string' ? data.username.toLowerCase() : null;
  statement(`INSERT INTO documents(parent,id,created,created_ns,updated,updated_ns,handle,body)
    VALUES(?,?,?,?,?,?,?,?) ON CONFLICT(parent,id) DO UPDATE SET created=excluded.created,
    created_ns=excluded.created_ns,updated=excluded.updated,updated_ns=excluded.updated_ns,
    handle=excluded.handle,body=excluded.body`).run(collectionPath, id, created.seconds, created.nanoseconds,
    updated.seconds, updated.nanoseconds, handle, serialize(data));
  indexFields(statement, ref, data, before);
}

function changed(previous, next) {
  if (!previous) return true;
  if (next.docs) return next.size !== previous.size || next.docs.some((doc, i) => changed(previous.docs[i], doc));
  return previous.id !== next.id || previous.exists !== next.exists || (next.exists && !next.updateTime.isEqual(previous.updateTime));
}

class Store {
  constructor(sql) {
    this._sql = sql;
    this._statement = initialize(sql);
    this._queue = Promise.resolve();
    this._subscribers = new Set();
  }
  collection(path) { return new CollectionReference(this, path); }
  doc(path) { return new DocumentReference(this, path); }
  batch() { return new Batch(this); }
  _schedule(work) {
    if (this._closing) return Promise.reject(new Error('Nova store closed'));
    const result = this._queue.then(work);
    this._queue = result.then(() => {}, () => {});
    return result;
  }
  _read(ref, mask) {
    if (ref instanceof Query && ref.firestore === this) return runQuery(this._statement, ref);
    checkRef(this, ref);
    const row = this._statement(`SELECT ${metadata}${mask?.length === 0 ? '' : ',body'} FROM documents${documentKey}`)
      .get(ref.collectionPath, ref.id);
    return new DocumentSnapshot(ref, row, mask);
  }
  _get(ref) { return this._schedule(() => this._read(ref)); }
  getAll(...refs) { return this._schedule(() => this._transaction(true, () => getAll(this, refs))); }
  runTransaction(work, {readOnly = false} = {}) {
    return this._schedule(() => this._transaction(readOnly, async () => {
      const tx = new Transaction(this, readOnly);
      try {
        const result = await work(tx);
        if (tx.operations.length) this._apply(tx.operations);
        return result;
      } finally {
        tx.operations = null;
      }
    }));
  }
  async _transaction(readOnly, work) {
    const sql = this._sql;
    // A synchronous busy_timeout would block a sibling connection's awaited
    // callback on this event loop. Wait only for the lock, never rerun work.
    const deadline = performance.now() + 10000;
    for (let wait = 1; ; wait = Math.min(wait * 2, 32)) {
      try {
        sql.exec(readOnly ? 'BEGIN' : 'BEGIN IMMEDIATE');
        break;
      } catch (error) {
        if (!busy(error) || performance.now() >= deadline) throw error;
        await delay(wait);
      }
    }
    try {
      const result = await work();
      sql.exec('COMMIT');
      if (this._pending) this._notify(this._pending);
      return result;
    } finally {
      this._pending = null;
      if (sql.isTransaction) sql.exec('ROLLBACK');
    }
  }
  _apply(operations) {
    if (!operations.length) return [];
    const statement = this._statement;
    const writeTime = commitTime(statement);
    const paths = new Set();
    for (const {op, ref, data, condition, merge} of operations) {
      const {collectionPath, id} = ref;
      const readData = op === 'update' || (op === 'set' && (merge || needsBefore(data)));
      const row = statement(`SELECT ${metadata}${readData ? ',body' : ''} FROM documents${documentKey}`).get(collectionPath, id);
      checkCondition(op, row, condition);
      if (op === 'delete') {
        if (!row) continue;
        statement(`DELETE FROM documents${documentKey}`).run(collectionPath, id);
      } else {
        const before = row?.body && deserialize(row.body);
        if (row && !before) statement(`DELETE FROM entries${documentKey}`).run(collectionPath, id);
        const next = writeData(op, data, before, writeTime, merge);
        const created = row ? new Timestamp(row.created, row.created_ns) : writeTime;
        persist(statement, ref, next, created, writeTime, before);
      }
      paths.add(ref.path);
    }
    if (paths.size) this._record(writeTime, paths.size > changeLimit ? allPaths : [...paths]);
    return operations.map(() => ({writeTime}));
  }
  recursiveDelete(ref) {
    if (ref instanceof CollectionReference) {
      if (ref.firestore !== this) invalid('Expected a local collection reference');
    } else checkRef(this, ref);
    return this._schedule(() => this._transaction(false, () => {
      const {path} = ref;
      // '/' and '0' are consecutive bytes: this range contains only the
      // subtree, even for IDs containing SQL wildcard characters.
      const args = [`${path}/`, `${path}0`];
      let where = '(parent>=? AND parent<?)';
      if (ref instanceof DocumentReference) {
        where += ' OR (parent=? AND id=?)';
        args.push(ref.collectionPath, ref.id);
      } else {
        where += ' OR parent=?';
        args.push(path);
      }
      const rows = this._statement(`SELECT parent,id FROM documents WHERE ${where} LIMIT ?`).all(...args, changeLimit + 1);
      if (!rows.length) return;
      this._statement(`DELETE FROM documents WHERE ${where}`).run(...args);
      this._record(commitTime(this._statement), rows.length > changeLimit ? allPaths : rows.map(row => `${row.parent}/${row.id}`));
    }));
  }
  _record(time, paths) {
    const {revision} = this._statement('UPDATE clock SET seconds=?,nanos=?,revision=revision+1 RETURNING revision')
      .get(time.seconds, time.nanoseconds);
    this._statement('INSERT INTO changes(revision,paths) VALUES(?,?)').run(revision, serialize(paths));
    if (revision > history) this._statement('DELETE FROM changes WHERE revision=?').run(revision - history);
    this._pending = {revision, paths};
  }
  _notify(local) {
    if (!this._subscribers.size) return;
    let paths;
    if (local && local.revision === this._cursor + 1) {
      this._cursor = local.revision;
      paths = local.paths;
    } else {
      const changes = this._statement('SELECT revision,paths FROM changes WHERE revision>? ORDER BY revision').all(this._cursor);
      if (!changes.length) return;
      const affected = new Set();
      if (changes[0].revision !== this._cursor + 1) affected.add('*');
      for (const change of changes) {
        if (affected.has('*')) break;
        for (const path of deserialize(change.paths)) affected.add(path);
      }
      this._cursor = changes.at(-1).revision;
      paths = affected.has('*') ? allPaths : [...affected];
    }
    for (const fn of this._subscribers) queueMicrotask(() => {
      if (this._subscribers.has(fn)) fn(paths);
    });
  }
  onChange(callback) {
    if (!this._subscribers.size) {
      this._cursor = this._statement('SELECT revision FROM clock').get().revision;
      this._timer = setInterval(() => {
        if (!this._sql.isTransaction) this._notify();
      }, 150).unref();
    }
    this._subscribers.add(callback);
    return () => {
      this._subscribers.delete(callback);
      if (!this._subscribers.size) clearInterval(this._timer);
    };
  }
  _listen(target, next, error) {
    let stopped = false, previous;
    const read = () => this._get(target).then(snapshot => {
      if (stopped || !changed(previous, snapshot)) return;
      previous = snapshot;
      next(snapshot);
    }, reason => {
      if (stopped) return;
      stop();
      if (error) error(reason);
      else throw reason;
    });
    const unsubscribe = this.onChange(paths => {
      if (paths.some(path => path === '*' || (target instanceof Query ? path.slice(0, path.lastIndexOf('/')) === target.path : path === target.path))) read();
    });
    const stop = () => { stopped = true; unsubscribe(); };
    read();
    return stop;
  }
  *exportRows() {
    if (this._sql.isTransaction) throw new Error('Export requires an idle store');
    for (const row of this._statement(`SELECT parent,id,${metadata},body FROM documents ORDER BY parent,id`).iterate()) {
      yield {path: `${row.parent}/${row.id}`, data: unpack(this, deserialize(row.body), true),
        createTime: new Timestamp(row.created, row.created_ns), updateTime: new Timestamp(row.updated, row.updated_ns)};
    }
  }
  importRows(rows) {
    const sql = this._sql;
    sql.exec('BEGIN IMMEDIATE');
    try {
      let latest;
      for (const {path, data, createTime, updateTime} of rows) {
        const ref = this.doc(path);
        if (!map(data) || !(createTime instanceof Timestamp) || !(updateTime instanceof Timestamp)) invalid('Invalid import row');
        this._statement(`DELETE FROM entries${documentKey}`).run(ref.collectionPath, ref.id);
        persist(this._statement, ref, pack(data, true), createTime, updateTime);
        if (!latest || after(updateTime, latest)) latest = updateTime;
      }
      if (latest) {
        const now = commitTime(this._statement);
        this._record(after(latest, now) ? latest : now, allPaths);
      }
      sql.exec('COMMIT');
      if (this._pending) this._notify(this._pending);
    } finally {
      this._pending = null;
      if (sql.isTransaction) sql.exec('ROLLBACK');
    }
  }
  terminate() {
    return this._closing ??= this._queue.then(() => {
      clearInterval(this._timer);
      this._subscribers.clear();
      this._sql.close();
    });
  }
}

function openStore(path) {
  if (typeof path !== 'string' || !path) invalid('Nova database path required');
  if (path !== ':memory:') {
    // Never open and close another descriptor for an existing SQLite file:
    // POSIX close can release a sibling connection's process-wide locks.
    try { closeSync(openSync(path, 'wx', 0o600)); }
    catch (error) { if (error.code !== 'EEXIST') throw error; }
  }
  const sql = new DatabaseSync(path);
  try {
    return new Store(sql);
  } catch (error) {
    sql.close();
    throw error;
  }
}

module.exports = {openStore};
