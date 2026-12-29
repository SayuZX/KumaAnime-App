'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const {existsSync, mkdtempSync, readFileSync, rmSync, statSync} = require('node:fs');
const {tmpdir} = require('node:os');
const {join} = require('node:path');
const {migrate} = require('./nova-migrate.cjs');
const {openStore} = require('./nova-store.cjs');

const project = 'demo-nova';
const root = `projects/${project}/databases/(default)/documents`;
const original = '2026-01-02T03:04:05.654321Z';
const updated = '2026-01-03T03:04:05.123456Z';
function document(path, fields, updateTime = original) {
  return {name: `${root}/${path}`, fields, createTime: original, updateTime};
}

function fixture(docs, time = original) {
  const collections = [...new Set(docs.map(d => d.name.slice(root.length + 1).split('/')[0]))].filter(id => id !== 'chats');
  return async (method, request) => {
    const {readTime, structuredQuery: q} = request;
    if (!readTime) {
      assert.equal(method, 'runQuery');
      assert.equal(q.limit, 1);
      return [{readTime: time}];
    }
    assert.equal(readTime, time);
    if (method === 'listCollectionIds') {
      return request.pageToken ? {collectionIds: collections} :
        {collectionIds: ['payment_transactions', 'payment_tokens', 'redemptions'], nextPageToken: 'next'};
    }
    if (method === 'batchGet') {
      return docs.filter(d => request.documents.includes(d.name)).reverse().map(found => ({found, readTime}));
    }
    assert.equal(method, 'runQuery');
    assert.deepEqual(q.from, [{allDescendants: true}]);
    const [lo, hi] = q.where.compositeFilter.filters.map(f => f.fieldFilter.value.referenceValue);
    const prefix = lo.slice(0, lo.lastIndexOf('/'));
    assert.equal(hi, `${prefix}\0/__id-9223372036854775808__`);
    const matches = docs.filter(d => d.name.startsWith(`${prefix}/`));
    const start = q.startAt ? matches.findIndex(d => d.name === q.startAt.values[0].referenceValue) + 1 : 0;
    if (q.startAt) assert.ok(start && q.startAt.before === false);
    const page = matches.slice(start, start + q.limit).map(d => ({readTime,
      document: q.select ? {name: d.name, createTime: d.createTime, updateTime: d.updateTime} : d}));
    return page.length ? page : [{readTime}];
  };
}

function paths(t) {
  const dir = mkdtempSync(join(tmpdir(), 'nova-migrate-'));
  t.after(() => rmSync(dir, {recursive: true, force: true}));
  return {seed: join(dir, 'seed.sqlite'), final: join(dir, 'final.sqlite')};
}

test('pinned import preserves sparse descendants, typed fields and metadata; verification detects type drift', async t => {
  const {seed} = paths(t);
  const sparse = 'chats/absent/messages/gone/reactions/x';
  const fields = {
    exact: {integerValue: '9223372036854775807'}, integral: {doubleValue: 7}, zero: {doubleValue: -0},
    counter: {integerValue: '7'}, stamp: {timestampValue: '1969-12-31T23:59:59.000001Z'},
    ['__proto__']: {stringValue: 'own'}, binary: {bytesValue: 'AP8='},
    nested: {arrayValue: {values: [{nullValue: null}, {doubleValue: 'NaN'}, {doubleValue: '-Infinity'},
      {mapValue: {}}, {referenceValue: `${root}/users/1`}, {geoPointValue: {longitude: 80}}]}},
  };
  const docs = [document(sparse, fields), ...Array.from({length: 256}, (_, i) => document(`users/${i}`, {}))];
  const options = {project, db: seed};
  const report = await migrate({...options, mode: 'import'}, fixture(docs));
  assert.deepEqual(report.counts, {chats: 1, users: 256});
  assert.equal(statSync(seed).mode & 0o777, 0o600);
  const copied = readFileSync(seed);
  const verify = {...options, mode: 'verify-source', readTime: report.readTime};
  const check = await migrate(verify, fixture(docs));
  assert.equal(check.sha256, report.sha256);
  const changed = document(sparse, {...fields, integral: {integerValue: '7'}});
  await assert.rejects(migrate(verify, fixture([changed, ...docs.slice(1)])), /changed_store_document/);
  await assert.rejects(migrate({...options, mode: 'import'}, fixture(docs)), /output_exists/);
  assert.deepEqual(readFileSync(seed), copied);
  const db = openStore(seed);
  try {
    const row = [...db.exportRows()].find(r => r.path === sparse);
    assert.equal(row.createTime.nanoseconds, 654321000);
    assert.equal(row.updateTime.nanoseconds, 654321000);
    const value = row.data;
    assert.equal(value.exact, 9223372036854775807n);
    assert.equal(value.integral, 7);
    assert.equal(value.counter, 7n);
    assert.equal(value.zero, -0);
    assert.equal(value.stamp.seconds, -1);
    assert.equal(value.stamp.nanoseconds, 1000);
    assert.equal(value.__proto__, 'own');
    assert.deepEqual(value.binary, Buffer.from([0, 255]));
    assert.deepEqual(value.nested.slice(0, 4), [null, NaN, -Infinity, {}]);
    assert.equal(value.nested[4].path, 'users/1');
    assert.equal(value.nested[5].latitude, 0);
    assert.equal(value.nested[5].longitude, 80);
  } finally { await db.terminate(); }
});

test('delta reuses only authenticated unchanged versions, removes deletions and keeps orphan children', async t => {
  const {seed, final} = paths(t);
  const child = document('chats/gone/messages/x', {value: {stringValue: 'kept'}});
  const before = [document('chats/gone', {}), child, document('users/edit', {}), document('reports/delete', {})];
  const after = [child, document('users/edit', {changed: {booleanValue: true}}, updated),
    document('users/new', {}, updated), document('nchat_limits/orphan/board/a', {}, updated)];
  const report = await migrate({project, db: seed, mode: 'import'}, fixture(before));
  const prior = readFileSync(seed);
  const options = {project, db: final, mode: 'delta', base: seed, baseSha256: report.sha256};
  await assert.rejects(migrate({...options, baseSha256: '0'.repeat(64)}, fixture(after, updated)), /wrong_base/);
  assert.equal(existsSync(final), false);
  const result = await migrate(options, fixture(after, updated));
  assert.equal(result.reused, 1);
  assert.equal(result.deleted, 2);
  assert.equal(result.fetched, 3);
  assert.deepEqual(readFileSync(seed), prior);
  const verified = await migrate({project, db: final, mode: 'verify-source'}, fixture(after, updated));
  assert.equal(verified.sha256, result.sha256);
  assert.deepEqual(verified.counts, {chats: 1, users: 2, nchat_limits: 1});
});

test('unknown roots, foreign references and inconsistent read times never publish a partial database', async t => {
  const {seed} = paths(t);
  const options = {mode: 'import', db: seed, project};
  await assert.rejects(migrate(options, fixture([document('unclassified/doc', {})])), /unclassified_collection_sha256/);
  await assert.rejects(migrate(options, fixture([document('users/x/payment_transactions/y', {})])), /excluded_subcollection/);
  const unexpected = {mapValue: {fields: {private_key: {stringValue: 'not-a-key'}}}};
  await assert.rejects(migrate(options, fixture([document('app_config/x', {unexpected})])), /credential_field/);
  const ref = {referenceValue: 'projects/other/databases/(default)/documents/users/1'};
  await assert.rejects(migrate(options, fixture([document('users/x', {ref})])), /foreign_document_reference/);
  const source = fixture([document('users/x', {})]);
  await assert.rejects(migrate(options, async (method, request) => {
    const result = await source(method, request);
    if (request.readTime && method === 'runQuery') result[0].readTime = updated;
    return result;
  }), /inconsistent_query/);
  assert.equal(existsSync(seed), false);
});
