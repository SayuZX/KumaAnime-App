#!/usr/bin/env node
'use strict';

const {createHash} = require('node:crypto');
const fs = require('node:fs');
const {createRequire} = require('node:module');
const {dirname, isAbsolute, join, resolve} = require('node:path');
const {DatabaseSync} = require('node:sqlite');
const {parseArgs} = require('node:util');
const functions = createRequire(resolve(__dirname, '../functions/package.json'));
const {applicationDefault} = functions('firebase-admin/app');
const {GeoPoint, Timestamp} = functions('firebase-admin/firestore');
const {openStore} = require('./nova-store.cjs');

const usage = `Use the service's existing Application Default Credentials, not a key argument.
  node server/nova-migrate.cjs import --project ID --db /private/seed.sqlite
  node server/nova-migrate.cjs verify-source --project ID --db /private/seed.sqlite [--read-time RFC3339]
  node server/nova-migrate.cjs delta --project ID --base /private/seed.sqlite --base-sha256 SHA256 --db /private/final.sqlite
Use a private (0700) directory. Only closed, offline files are accepted. Outputs must not exist.
Use the successful import's sha256 as --base-sha256. Freeze all source writers before delta.
Without --read-time verification checks a new snapshot; specify the report's readTime to replay it.`;

const included = new Set([
  'users', 'usernames', 'profiles', 'social_users', 'friend_request_limits', 'device_registry',
  'anime', 'anime_social', 'ratings', 'calls', 'chats', 'messages', 'notifications', 'notification_dispatches',
  'nchat_channels', 'nchat_checkpoints', 'nchat_directory', 'nchat_folder_invites', 'nchat_limits', 'nchat_meta',
  'nchat_migrations', 'nchat_outbox', 'nchat_quests', 'nchat_senders', 'nchat_slugs',
  'clans', 'clan_names', 'clan_tags', 'clan_cooldowns', 'clan_invites', 'guild',
  'nova_instances', 'world_limits', 'world_presence', 'world_saves', 'world_seasons',
  'anime_requests', 'content_requests', 'requests', 'request_limits', 'request_migrations',
  'request_records', 'request_titles', 'reports', 'roles', 'stickerCatalog', 'sticker_packs', 'effects', 'logs',
  'app_config', 'config', 'content_access', 'entitlements', 'avatar_decorations', 'avatar_decoration_choices',
  'avatar_favorites', 'billing_avatar_memberships', 'audit_logs', 'orb_wallets', 'quest_states', 'verified_claims',
  'referral_codes', 'referral_profiles', 'referrals', 'watch_rewards',
]);
const excluded = new Set([
  'billing_accounts', 'billing_limits', 'payment_claims', 'payment_transactions', 'payment_tokens',
  'play_rtdn_events', 'monetization', 'redemptions', 'watch_daily_usage', 'watch_sessions', 'app_attest',
  'credentials', 'secrets', 'service_accounts',
]);
const credentialField = /^(?:private[_-]?key|password(?:[_-]?(?:hash|salt))?|refresh[_-]?token|access[_-]?token|client[_-]?secret|service[_-]?account[_-]?key)$/i;

class MigrationError extends Error {}
function check(ok, code = 'invalid_source_response') {
  if (!ok) throw new MigrationError(code);
}

function timestamp(text) {
  const parts = /^(\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d)(?:\.(\d{1,9}))?Z$/.exec(text);
  check(parts, 'invalid_timestamp');
  return new Timestamp(Date.parse(`${parts[1]}Z`) / 1000, Number((parts[2] ?? '').padEnd(9, '0')));
}

function relative(root, name) {
  check(typeof name === 'string' && name.startsWith(`${root}/`), 'foreign_document_reference');
  return name.slice(root.length + 1);
}

function codec(db, root) {
  const Reference = db.doc('users/_').constructor;
  function decodeMap(fields = {}) {
    const map = {};
    for (const k of Object.keys(fields)) {
      check(!credentialField.test(k), 'unexpected_credential_field');
      Object.defineProperty(map, k, {value: decode(fields[k]), enumerable: true, writable: true, configurable: true});
    }
    return map;
  }
  function decode(value) {
    const keys = Object.keys(value);
    check(keys.length === 1, 'ambiguous_value');
    const v = value[keys[0]];
    switch (keys[0]) {
      case 'nullValue': check(v === null); return null;
      case 'booleanValue': check(typeof v === 'boolean'); return v;
      case 'stringValue': check(typeof v === 'string'); return v;
      case 'integerValue': check(typeof v === 'string' && /^-?\d+$/.test(v)); return BigInt(v);
      case 'doubleValue':
        check(typeof v === 'number' || ['NaN', 'Infinity', '-Infinity'].includes(v));
        return Number(v);
      case 'bytesValue': return Buffer.from(v, 'base64');
      case 'timestampValue': return timestamp(v);
      case 'referenceValue': return db.doc(relative(root, v));
      case 'geoPointValue': return new GeoPoint(v.latitude ?? 0, v.longitude ?? 0);
      case 'arrayValue': return (v.values ?? []).map(decode);
      case 'mapValue': return decodeMap(v.fields);
      default: throw new MigrationError('unsupported_firestore_value');
    }
  }
  // Explicit tags avoid collisions between maps, arrays, SDK objects and numeric types.
  function canonical(v) {
    if (v === null || typeof v === 'string' || typeof v === 'boolean') return v;
    if (typeof v === 'number') return ['double', Object.is(v, -0) ? '-0' : String(v)];
    if (typeof v === 'bigint') return ['integer', String(v)];
    if (v instanceof Timestamp) return ['time', v.seconds, v.nanoseconds];
    if (v instanceof GeoPoint) return ['geo', canonical(v.latitude), canonical(v.longitude)];
    if (v instanceof Reference) return ['ref', v.path];
    if (Buffer.isBuffer(v)) return ['bytes', v.toString('base64')];
    if (Array.isArray(v)) return ['array', v.map(canonical)];
    check(Object.getPrototypeOf(v) === Object.prototype || Object.getPrototypeOf(v) === null, 'unsupported_store_value');
    return ['map', Object.keys(v).sort().map(k => [k, canonical(v[k])])];
  }
  function hash({path, createTime, updateTime, data}) {
    const text = JSON.stringify([path, canonical(createTime), canonical(updateTime), canonical(data)]);
    return createHash('sha256').update(text).digest();
  }
  return {hash, decodeMap};
}

function client(root) {
  const adc = applicationDefault();
  return async (method, body) => {
    const {access_token} = await adc.getAccessToken();
    const headers = {'content-type': 'application/json', authorization: `Bearer ${access_token}`};
    if (process.env.GOOGLE_CLOUD_QUOTA_PROJECT) headers['x-goog-user-project'] = process.env.GOOGLE_CLOUD_QUOTA_PROJECT;
    const response = await fetch(`https://firestore.googleapis.com/v1/${root}:${method}`, {
      method: 'POST', redirect: 'error', signal: AbortSignal.timeout(60000), headers, body: JSON.stringify(body),
    });
    check(response.ok, `firestore_${method}_http_${response.status}`);
    return response.json();
  };
}

const nameField = {fieldPath: '__name__'};
async function snapshotTime(post) {
  const result = await post('runQuery', {structuredQuery: {
    from: [{collectionId: 'users'}], select: {fields: [nameField]}, limit: 1,
  }});
  check(Array.isArray(result) && result.length && result.every(item => !item.error));
  return result.at(-1).readTime;
}

async function inventory(post, readTime) {
  const roots = new Set(), tokens = new Set();
  let pageToken;
  do {
    const page = await post('listCollectionIds', {readTime, pageToken, pageSize: 100});
    check(!page.error && Array.isArray(page.collectionIds ?? []));
    for (const id of page.collectionIds ?? []) {
      check(!roots.has(id));
      roots.add(id);
    }
    pageToken = page.nextPageToken;
    check(!tokens.has(pageToken), 'repeated_inventory_page');
    tokens.add(pageToken);
  } while (pageToken);
  // Newly observed roots require an explicit decision, never a broad wildcard.
  const unknown = [...roots].filter(id => !included.has(id) && !excluded.has(id));
  if (unknown.length) {
    const ids = unknown.map(id => createHash('sha256').update(id).digest('hex'));
    throw new MigrationError(`unclassified_collection_sha256:${ids.join(',')}`);
  }
  return roots;
}

// Same kindless __name__ range as Firestore's recursive traversal. It covers all
// depths, including descendants whose parent document has never existed.
function descendants(root, collection, after) {
  const bound = (id, op) => ({fieldFilter: {field: nameField, op,
    value: {referenceValue: `${root}/${id}/__id-9223372036854775808__`}}});
  return {
    from: [{allDescendants: true}],
    where: {compositeFilter: {op: 'AND', filters: [
      bound(collection, 'GREATER_THAN_OR_EQUAL'), bound(`${collection}\0`, 'LESS_THAN'),
    ]}},
    orderBy: [{field: nameField, direction: 'ASCENDING'}],
    startAt: after ? {values: [{referenceValue: after}], before: false} : undefined,
    select: {fields: [nameField]},
    limit: 256,
  };
}

async function* pages(post, root, collection, readTime) {
  let after;
  for (;;) {
    const structuredQuery = descendants(root, collection, after);
    const result = await post('runQuery', {readTime, structuredQuery});
    check(Array.isArray(result) && result.length > 0);
    const docs = [];
    for (const item of result) {
      check(!item.error && !item.skippedResults && item.readTime === readTime, 'inconsistent_query');
      if (!item.document) continue;
      const {name} = item.document;
      check(name.startsWith(`${root}/${collection}/`) && name !== after, 'invalid_cursor');
      after = name;
      docs.push(item.document);
    }
    check(docs.length <= structuredQuery.limit);
    if (docs.length) yield docs;
    if (docs.length < structuredQuery.limit) break;
  }
}

async function fetchChanges(post, readTime, changed, consume) {
  for (let i = 0; i < changed.length; i += 24) {
    const pending = new Set(changed.slice(i, i + 24));
    const result = await post('batchGet', {readTime, documents: [...pending]});
    check(Array.isArray(result));
    const docs = [];
    for (const item of result) {
      check(!item.error && item.readTime === readTime && item.found && pending.delete(item.found.name), 'inconsistent_batch');
      docs.push(item.found);
    }
    check(!pending.size, 'incomplete_batch');
    consume(docs);
  }
}

function version(created, updated) {
  return `${created.seconds}:${created.nanoseconds}:${updated.seconds}:${updated.nanoseconds}`;
}

// A disk-backed manifest keeps heap use bounded even for long chat histories.
function manifest(index, root) {
  index.exec(`CREATE TABLE docs(path TEXT PRIMARY KEY, prior BLOB, version TEXT, source BLOB, actual BLOB) WITHOUT ROWID`);
  const seed = index.prepare('INSERT INTO docs(path, prior, version) VALUES (?, ?, ?)');
  const unchanged = index.prepare('UPDATE docs SET source=prior WHERE path=? AND version=? AND source IS NULL');
  const record = index.prepare(`INSERT INTO docs(path, source) VALUES (?, ?)
    ON CONFLICT(path) DO UPDATE SET source=excluded.source WHERE docs.source IS NULL`);
  const verify = index.prepare('UPDATE docs SET actual=? WHERE path=? AND source=? AND actual IS NULL');
  const stale = index.prepare('SELECT path FROM docs WHERE path > ? AND source IS NULL ORDER BY path LIMIT 100');
  const digest = column => {
    const hash = createHash('sha256').update(`nova-snapshot-v1:${root}\n`);
    for (const row of index.prepare(`SELECT ${column} AS h FROM docs ORDER BY path`).iterate()) {
      check(row.h?.length === 32, 'incomplete_manifest');
      hash.update(row.h);
    }
    return hash.digest('hex');
  };
  return {
    seed(db, expected) {
      const {hash} = codec(db, root);
      for (const row of db.exportRows()) seed.run(row.path, hash(row), version(row.createTime, row.updateTime));
      check(digest('prior') === expected, 'wrong_base_sha256');
    },
    reuse(doc) {
      if (!doc.createTime || !doc.updateTime) return false;
      const key = version(timestamp(doc.createTime), timestamp(doc.updateTime));
      return unchanged.run(relative(root, doc.name), key).changes === 1;
    },
    record(row, hash) {
      check(record.run(row.path, hash).changes === 1, 'duplicate_source_path');
    },
    async removeStale(db) {
      let deleted = 0, after = '';
      const forget = index.prepare('DELETE FROM docs WHERE path=?');
      for (;;) {
        const rows = stale.all(after);
        if (!rows.length) return deleted;
        const batch = db.batch();
        for (const {path} of rows) {
          batch.delete(db.doc(path));
          forget.run(path);
        }
        await batch.commit();
        after = rows.at(-1).path;
        deleted += rows.length;
      }
    },
    verify(db) {
      const {hash} = codec(db, root);
      const counts = {};
      let documents = 0;
      for (const row of db.exportRows()) {
        const value = hash(row);
        check(verify.run(value, row.path, value).changes === 1, 'unexpected_or_changed_store_document');
        const id = row.path.slice(0, row.path.indexOf('/'));
        counts[id] = (counts[id] ?? 0) + 1;
        documents++;
      }
      const sha256 = digest('source');
      check(documents > 0 && digest('actual') === sha256, 'store_digest_mismatch');
      return {sha256, documents, counts};
    },
  };
}

function offline(file) {
  for (const suffix of ['-wal', '-shm', '-journal']) {
    check(!fs.lstatSync(file + suffix, {throwIfNoEntry: false}), 'sqlite_sidecar_present');
  }
}

function newDestination(file) {
  check(!fs.lstatSync(file, {throwIfNoEntry: false}), 'output_exists');
  offline(file);
}

function copyOffline(source, dest) {
  const before = fs.lstatSync(source);
  check(before.isFile() && before.size > 0, 'invalid_offline_file');
  offline(source);
  fs.copyFileSync(source, dest, fs.constants.COPYFILE_EXCL | fs.constants.COPYFILE_FICLONE);
  fs.chmodSync(dest, 0o600);
  offline(source);
  const after = fs.lstatSync(source);
  check(before.ino === after.ino && before.ctimeMs === after.ctimeMs, 'offline_file_changed');
}

async function migrate({mode, project, db: file, base, baseSha256, readTime}, request) {
  const verifyOnly = mode === 'verify-source';
  const delta = mode === 'delta';
  const root = `projects/${project}/databases/(default)/documents`;
  const post = request ?? client(root);
  const dir = dirname(file);
  check((fs.statSync(dir).mode & 0o077) === 0, 'private_directory_required');
  if (!verifyOnly) newDestination(file);
  const temp = fs.mkdtempSync(join(dir, '.nova-import-'));
  const stage = join(temp, 'snapshot.sqlite');
  let store, index;
  try {
    if (verifyOnly || delta) copyOffline(verifyOnly ? file : base, stage);
    store = openStore(stage);
    index = new DatabaseSync(join(temp, 'manifest.sqlite'));
    index.exec('BEGIN');
    const rows = manifest(index, root);
    if (delta) rows.seed(store, baseSha256);
    const {hash, decodeMap} = codec(store, root);
    readTime ??= await snapshotTime(post);
    timestamp(readTime);
    const collections = await inventory(post, readTime);
    let fetched = 0, reused = 0;
    function consume(docs) {
      const batch = docs.map(doc => {
        const row = {path: relative(root, doc.name), createTime: timestamp(doc.createTime),
          updateTime: timestamp(doc.updateTime), data: decodeMap(doc.fields)};
        rows.record(row, hash(row));
        return row;
      });
      if (!verifyOnly) store.importRows(batch);
      fetched += batch.length;
    }
    // Probe even unlisted allowed roots so sparse-only trees don't depend on
    // inventory semantics. Full reads are bounded separately from the key scan.
    for (const collection of included) {
      let count = 0;
      for await (const page of pages(post, root, collection, readTime)) {
        count += page.length;
        const changed = [];
        for (const doc of page) {
          const parts = relative(root, doc.name).split('/');
          check(parts.length % 2 === 0 && parts.every(Boolean), 'invalid_document_path');
          for (let i = 2; i < parts.length; i += 2) {
            check(!excluded.has(parts[i]), 'unexpected_excluded_subcollection');
          }
          if (delta && rows.reuse(doc)) reused++;
          else changed.push(doc.name);
        }
        await fetchChanges(post, readTime, changed, consume);
      }
      check(count > 0 || !collections.has(collection), 'empty_listed_collection');
    }
    const deleted = delta ? await rows.removeStale(store) : 0;
    await store.terminate();
    store = openStore(stage);
    const result = rows.verify(store);
    check(result.documents === fetched + reused, 'count_mismatch');
    await store.terminate();
    store = null;
    offline(stage);
    if (!verifyOnly) {
      fs.chmodSync(stage, 0o600);
      const fd = fs.openSync(stage, 'r');
      try { fs.fsyncSync(fd); } finally { fs.closeSync(fd); }
      newDestination(file);
      // link(2) publishes the verified file atomically, but never replaces an existing file.
      fs.linkSync(stage, file);
    }
    return {ok: true, mode, readTime, ...result, fetched, reused, deleted};
  } finally {
    try {
      await store?.terminate();
      index?.close();
    } finally {
      fs.rmSync(temp, {recursive: true, force: true});
    }
  }
}

function options(args) {
  const {values, positionals} = parseArgs({args, allowPositionals: true, options: {
    project: {type: 'string'}, db: {type: 'string'}, base: {type: 'string'},
    'base-sha256': {type: 'string'}, 'read-time': {type: 'string'},
  }});
  const {project, db, base, 'base-sha256': baseSha256, 'read-time': readTime} = values;
  const [mode] = positionals;
  check(positionals.length === 1 && ['import', 'delta', 'verify-source'].includes(mode) &&
    /^[a-z][a-z0-9-]{4,28}[a-z0-9]$/.test(project ?? '') && isAbsolute(db ?? '') &&
    (mode === 'delta' ? isAbsolute(base ?? '') && /^[a-f0-9]{64}$/.test(baseSha256 ?? '') : !base && !baseSha256) &&
    (mode === 'verify-source' || !readTime), 'invalid_arguments');
  check(!process.env.FIRESTORE_EMULATOR_HOST && [process.env.GCLOUD_PROJECT, process.env.GOOGLE_CLOUD_PROJECT]
    .every(id => !id || id === project), 'source_project_mismatch');
  check(mode === 'verify-source' || resolve(db) !== resolve(process.env.NOVA_DATABASE || '/var/lib/nova-store/nova.sqlite'), 'live_destination');
  return {mode, project, db, base, baseSha256, readTime};
}

if (require.main === module) {
  process.umask(0o077);
  if (process.argv.length === 3 && process.argv[2] === '--help') console.log(usage);
  else Promise.resolve().then(() => migrate(options(process.argv.slice(2)))).then(result => {
    console.log(JSON.stringify(result));
  }).catch(error => {
    // SDK, network and SQLite errors can contain raw document paths or credentials.
    const reason = error instanceof MigrationError ? error.message : 'migration_failed';
    console.error(JSON.stringify({ok: false, reason}));
    process.exitCode = 1;
  });
}

module.exports = {migrate};
