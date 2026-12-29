'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const {mkdtempSync, rmSync} = require('node:fs');
const {tmpdir} = require('node:os');
const {join, resolve} = require('node:path');
const {createRequire} = require('node:module');
const {fork} = require('node:child_process');
const {once} = require('node:events');
const {openStore} = require('./nova-store.cjs');
const functions = createRequire(resolve(__dirname, '../functions/package.json'));
const {Timestamp, FieldValue, FieldPath, GeoPoint, GrpcStatus} = functions('firebase-admin/firestore');

function fixture(t) {
  const dir = mkdtempSync(join(tmpdir(), 'nova-store-'));
  const file = join(dir, 'docs.sqlite');
  const stores = [];
  t.after(async () => {
    for (const db of stores) await db.terminate();
    rmSync(dir, {recursive: true, force: true});
  });
  function open() {
    const db = openStore(file);
    stores.push(db);
    return db;
  }
  return {file, db: open(), open};
}

// The second process starts a transaction while the parent holds the writer
// lock. A stale reader or lost update would leave the counter below two.
if (process.argv[2] === 'writer') {
  const db = openStore(process.argv[3]);
  const ref = db.doc('counters/test');
  process.send('ready');
  process.once('message', async () => {
    const writing = db.runTransaction(async tx => {
      const row = await tx.get(ref);
      tx.update(ref, {value: row.get('value') + 1});
      tx.set(db.doc('jobs/remote'), {source: ref});
    });
    setImmediate(() => process.send('contending'));
    await writing;
    await db.terminate();
    process.disconnect();
  });
} else {
  test('cross-process transactions serialize and publish committed paths; failures roll back', {timeout: 5000}, async t => {
    const {db, file} = fixture(t);
    const ref = db.doc('counters/test');
    await ref.set({value: 0});
    const child = fork(__filename, ['writer', file], {execArgv: []});
    t.after(() => { if (child.exitCode === null) child.kill(); });
    const exit = once(child, 'exit');
    assert.equal((await once(child, 'message'))[0], 'ready');
    const events = [];
    let resolve;
    const remote = new Promise((done, reject) => {
      resolve = done;
      const timer = setTimeout(() => reject(new Error('Missing cross-process notification')), 2500);
      t.after(() => clearTimeout(timer));
    });
    const unsubscribe = db.onChange(paths => {
      events.push(paths);
      if (paths.includes('jobs/remote')) resolve();
    });
    t.after(unsubscribe);
    await db.runTransaction(async tx => {
      const row = await tx.get(ref);
      const started = once(child, 'message');
      child.send('start');
      assert.equal((await started)[0], 'contending');
      tx.update(ref, {value: row.get('value') + 1});
    });
    assert.deepEqual(await exit, [0, null]);
    await remote;
    const version = (await ref.get()).updateTime;
    const batch = db.batch().update(ref, {value: 98}).create(ref, {value: 99});
    await assert.rejects(batch.commit(), {code: GrpcStatus.ALREADY_EXISTS});
    await assert.rejects(db.runTransaction(async tx => {
      tx.update(ref, {value: 100});
      throw new Error('abort');
    }), /abort/);
    const committed = await ref.get();
    assert.equal(committed.get('value'), 2);
    assert.ok(committed.updateTime.isEqual(version));
    assert.deepEqual(events, [[ref.path], [ref.path, 'jobs/remote']]);
  });

  test('read-only transactions retain one committed snapshot across another connection’s write', async t => {
    const {db, open} = fixture(t);
    const other = open();
    const ref = db.doc('users/reader');
    await ref.set({xp: 1});
    await db.runTransaction(async tx => {
      assert.equal((await tx.get(ref)).get('xp'), 1);
      await other.doc(ref.path).update({xp: 2});
      const users = await tx.get(db.collection('users').where('xp', '==', 1));
      assert.deepEqual(users.docs.map(row => row.id), ['reader']);
      assert.throws(() => tx.delete(ref), {code: GrpcStatus.FAILED_PRECONDITION});
    }, {readOnly: true});
    assert.equal((await ref.get()).get('xp'), 2);
  });
  test('lossless import/export survives reopen, reference rebinding, projections and subsequent updates', async t => {
    const {db, open} = fixture(t);
    const createTime = new Timestamp(-2, 765432101);
    const updateTime = new Timestamp(1546917345, 987654321);
    const path = 'users/one';
    const data = {username: 'MiXeD', count: 7n, integralDouble: 7, max: 9223372036854775807n,
      bytes: Buffer.from([0, 1, 254]), reference: db.doc('chats/example'), geo: new GeoPoint(1.25, -3),
      special: [null, NaN, -0, -Infinity, Infinity, createTime, {$time: [1n, 2n]}],
      fields: {['__proto__']: {own: 'yes'}, 'a.b': 4n}};
    db.importRows([{path, data, createTime, updateTime}]);
    assert.throws(() => db.importRows([{path, data: {username: 'wrong'}, createTime, updateTime}, {path: 'bad'}]));
    await db.terminate();
    const reopened = open();
    const [row] = [...reopened.exportRows()];
    assert.deepEqual(row, {path, data: {...data, reference: reopened.doc('chats/example')}, createTime, updateTime});
    const ref = reopened.doc(path);
    const snapshot = await ref.get();
    assert.ok(snapshot.get('reference').isEqual(reopened.doc('chats/example')));
    assert.equal(snapshot.get('fields.__proto__.own'), 'yes');
    assert.equal(snapshot.get(new FieldPath('fields', 'a.b')), 4);
    snapshot.get('bytes').fill(0);
    assert.deepEqual(snapshot.get('bytes'), data.bytes);
    const [partial, missing] = await reopened.getAll(ref, reopened.doc('users/missing'), {fieldMask: ['count', new FieldPath('fields', 'a.b')]});
    assert.deepEqual(partial.data(), {count: 7, fields: {'a.b': 4}});
    assert.equal(missing.exists, false);
    assert.equal(missing.data(), undefined);
    await reopened.runTransaction(async tx => {
      assert.deepEqual((await tx.usersByHandle('mixed')).map(doc => doc.id), ['one']);
      const [selected] = await tx.getAll(ref, {fieldMask: ['username']});
      assert.deepEqual(selected.data(), {username: 'MiXeD'});
      tx.update(ref, {username: 'Changed', count: FieldValue.increment(1)});
    });
    const [changed] = [...reopened.exportRows()];
    assert.equal(changed.data.count, 8n);
    assert.equal(changed.data.integralDouble, 7);
    assert.equal(changed.data.max, data.max);
    assert.ok(changed.createTime.isEqual(createTime));
    assert.deepEqual(await reopened.runTransaction(tx => tx.usersByHandle('mixed'), {readOnly: true}), []);
  });

  test('outbox source, sentinels and conditional leases use the same monotone commit version', async t => {
    const {db, open} = fixture(t);
    const other = open();
    const message = db.doc('chats/r/messages/m');
    const job = db.doc('nchat_outbox/job');
    const now = FieldValue.serverTimestamp();
    await db.runTransaction(async tx => {
      tx.create(message, {createdAt: now, poll: {voters: 1, active: true}, typing: {a: true},
        members: ['a', 'b'], options: [{b: 2, a: 1}]});
      tx.create(job, {source: message, dueAt: now, attempts: 0});
    });
    const snap = (await db.collection('nchat_outbox').orderBy('dueAt').limit(1).get()).docs[0];
    const source = await snap.get('source').get();
    assert.ok(snap.createTime.isEqual(source.createTime));
    assert.ok(snap.get('dueAt').isEqual(source.get('createdAt')));
    const version = {lastUpdateTime: snap.updateTime};
    const claim = await job.update({attempts: FieldValue.increment(1)}, version);
    await assert.rejects(other.doc(job.path).delete(version), {code: GrpcStatus.FAILED_PRECONDITION});
    await job.delete({lastUpdateTime: claim.writeTime});
    await assert.rejects(job.update({attempts: 2}, version), {code: GrpcStatus.NOT_FOUND});
    await message.set({poll: {voters: FieldValue.increment(2)}, typing: {},
      members: FieldValue.arrayRemove('b'), options: FieldValue.arrayUnion({a: 1, b: 2})}, {merge: true});
    await message.update({'poll.active': FieldValue.delete(), 'poll.closed': true, members: FieldValue.arrayUnion('a', 'b', 'c')});
    const updated = await message.get();
    assert.deepEqual(updated.get('poll'), {voters: 3, closed: true});
    assert.deepEqual(updated.get('typing'), {});
    assert.deepEqual(updated.get('members'), ['a', 'b', 'c']);
    assert.deepEqual(updated.get('options'), [{b: 2, a: 1}]);
    await message.update({poll: {voters: 0}});
    assert.deepEqual((await message.get()).get('poll'), {voters: 0});
    await message.delete();
    await message.create(source.data());
    assert.ok(!(await message.get()).createTime.isEqual(source.createTime));
  });

  test('ordered history seeks across ties, excludes missing fields, filters and limits before projecting', async t => {
    const {db} = fixture(t);
    const history = db.collection('chats/x/messages');
    const batch = db.batch();
    const time = new Timestamp(1000, 5000);
    for (const id of ['a', 'b', 'c', 'd']) batch.set(history.doc(id), {createdAt: time, type: id === 'b' ? 'file' : 'text'});
    batch.set(history.doc('z'), {createdAt: new Timestamp(1000, 4999)});
    batch.set(history.doc('other'), {type: 'file'});
    batch.set(history.doc('legacy'), {createdAt: 123});
    batch.set(history.doc('a').collection('votes').doc('a'), {createdAt: time});
    batch.set(db.doc('chats/x2/messages/u'), {createdAt: time});
    await batch.commit();
    const byTime = history.orderBy('createdAt', 'desc').orderBy(FieldPath.documentId(), 'desc');
    const first = await byTime.limit(2).get();
    assert.deepEqual(first.docs.map(d => d.id), ['d', 'c']);
    const second = await byTime.startAfter(first.docs.at(-1)).endAt(time, 'a').select('type').get();
    assert.deepEqual(second.docs.map(d => [d.id, d.data()]), [['b', {type: 'file'}], ['a', {type: 'text'}]]);
    const window = await byTime.where('createdAt', '>=', time).where('type', 'in', ['text', 'file'])
      .startAfter(time, 'b').limit(2).get();
    assert.deepEqual(window.docs.map(d => d.id), ['a']);
    const ids = await history.where('__name__', 'in', ['b', 'd', 'absent']).select().get();
    assert.deepEqual(ids.docs.map(d => [d.id, d.data()]), [['b', {}], ['d', {}]]);
    const earlier = await history.where('createdAt', '<', time).get();
    assert.deepEqual(earlier.docs.map(d => d.id), ['z']);
    const count = await db.runTransaction(tx => tx.get(byTime.where('type', '==', 'text').count()), {readOnly: true});
    assert.equal(count.data().count, 3);
    await db.recursiveDelete(db.doc('chats/x'));
    assert.equal((await history.get()).size, 0);
    assert.deepEqual([...db.exportRows()].map(r => r.path), ['chats/x2/messages/u']);
  });

  test('multivalue indexes, listener invalidations and scalar range indexes follow replacements', async t => {
    const {db} = fixture(t);
    const rooms = db.collection('nchat_directory');
    const listed = rooms.where('visibility', '==', 'public').where('interests', 'array-contains-any', ['chat', 'game']).orderBy('lastMessageAt', 'desc');
    const snapshots = [];
    let resolve;
    const empty = new Promise(r => { resolve = r; });
    const unsubscribe = listed.onSnapshot(s => {
      snapshots.push(s.docs.map(d => d.id));
      if (snapshots.length === 3) resolve();
    });
    t.after(unsubscribe);
    await rooms.doc('a').set({visibility: 'public', interests: ['chat', 'game'], lastMessageAt: 5});
    await rooms.doc('a').update({interests: FieldValue.arrayRemove('game', 'chat')});
    await empty;
    assert.deepEqual(snapshots, [[], ['a'], []]);
    const people = db.collection('users');
    const batch = db.batch();
    for (const [id, username] of [['a', 'amber'], ['b', 'alpha'], ['c', 'aqua'], ['d', 'beta']]) {
      batch.set(people.doc(id), {username, prefs: {letters: [username[0]]}});
    }
    await batch.commit();
    const prefix = people.orderBy('username').orderBy('__name__').startAt('a').endAt('a\uf8ff');
    assert.deepEqual((await prefix.get()).docs.map(d => d.id), ['b', 'a', 'c']);
    const nested = await people.where('prefs.letters', 'array-contains', 'b').get();
    assert.deepEqual(nested.docs.map(d => d.id), ['d']);
  });
}
