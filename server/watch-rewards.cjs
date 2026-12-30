'use strict';

const {createRequire} = require('node:module');
const {resolve} = require('node:path');
const {DatabaseSync} = require('node:sqlite');
const functions = createRequire(resolve(__dirname, '../functions/package.json'));
const {FieldValue, Timestamp} = functions('firebase-admin/firestore');
const {Collections, db} = functions('./lib/src/core/firebase.js');
const {writeAudit} = functions('./lib/src/core/audit.js');
const {asMillis, asNonNegInt, asString} = functions('./lib/src/core/values.js');
const {calculateLevel} = functions('./lib/src/watch/watchLogic.js');
const {readWallet, applyLedger} = functions('./lib/src/orbs/ledger.js');
const {contribute, guildFor} = functions('./lib/src/nchat/guild.js');
const {validId} = functions('./lib/src/nchat/policy.js');
const {recordProgress} = functions('./lib/src/quests/progress.js');
const {prepareWatchActivity} = functions('./lib/src/quests/badgeActivity.js');
const {activityXp} = functions('./lib/src/quests/xp.js');

const checkpoint = db.doc('nchat_checkpoints/watch_rewards');
const users = db.collection(Collections.users);
const rewards = db.collection('watch_rewards');
const batchSize = 20;
const watchXp = 5;
const orbsAwarded = 5;

// The exporter can atomically replace the file. Never pin an old inode or hold a
// billing read transaction while committing a reward. The last processed row is
// an anchor: a truncated or renumbered projection must not advance the cursor.
function readPage(path, cursor) {
  const source = new DatabaseSync(path, {readOnly: true});
  try {
    const fields = new Set(source.prepare("SELECT name FROM pragma_table_info('watch_rewards')").all().map(row => row.name));
    const select = `SELECT rowid AS rowid, doc_id AS id, uid, created_at AS createdAt${fields.has('kind') ? ', kind' : ''}
      ${fields.has('catalog_hash') ? ', catalog_hash AS catalogId, episode_index AS episodeIndex' : ''} FROM watch_rewards`;
    if (!cursor) return source.prepare(`${select} ORDER BY rowid DESC LIMIT 1`).all();
    const anchored = cursor.rowid > 0;
    const rows = source.prepare(`${select} WHERE rowid >= ? ORDER BY rowid LIMIT ?`)
      .all(anchored ? cursor.rowid : 1, anchored ? batchSize + 1 : batchSize);
    if (anchored) {
      const previous = rows.shift();
      if (previous?.rowid !== cursor.rowid || previous.id !== cursor.id) throw Error('watch_projection_changed');
    }
    return rows;
  } finally {
    source.close();
  }
}

async function project(tx, {rowid, id, uid, createdAt, kind, catalogId, episodeIndex}) {
  if (!/^[0-9a-f]{64}$/.test(id) || !Number.isSafeInteger(createdAt) || createdAt > Date.now()) {
    throw Error('invalid_watch_projection');
  }
  const profile = users.doc(validId(uid));
  const reward = rewards.doc(id);
  const entryId = `watch_${id}`;
  const [[user, receipt], wallet] = await Promise.all([
    tx.getAll(profile, reward, {fieldMask: ['uid', 'anonymous', 'provider', 'clanId', 'xp', 'xpAwarded', 'orbsAwarded']}),
    readWallet(tx, uid, [entryId]),
  ]);
  const seen = wallet.entriesSeen.has(entryId);
  const paidXp = receipt.get('xpAwarded');
  if (seen && wallet.exists && receipt.get('uid') === uid && Number.isSafeInteger(paidXp) && paidXp >= 0 &&
      receipt.get('orbsAwarded') === orbsAwarded) return;

  const audit = {category: 'entitlement', actorType: 'system', actorUid: null, subjectUid: uid, refPath: reward.path};
  // Never infer a partial payment or recreate an account from a delayed event.
  // Preserve both sides for reconciliation without blocking unrelated accounts.
  if (seen || receipt.exists || !user.exists || (user.get('uid') && user.get('uid') !== uid) ||
      user.get('anonymous') === true || user.get('provider') === 'anonymous') {
    writeAudit(tx, {...audit, action: 'watch_reward_conflict', metadata: {rowid, createdAt},
      reasons: [seen || receipt.exists ? 'inconsistent_reward' : 'unverified_profile']});
    return;
  }

  const settledAt = Date.now();
  const watchKind = kind === 'anime' || kind === 'movie' ? kind : null;
  const activity = await prepareWatchActivity(tx, uid, createdAt, watchKind ?? undefined, catalogId, episodeIndex);
  // A legacy projection has no kind column. Current projections must supply
  // paced evidence or a verified catalog series, even when XP is exhausted.
  const eligible = kind === undefined || !!activity;
  const xpAwarded = eligible ? await activityXp(tx, db, uid, watchXp, settledAt) : 0;
  const guild = xpAwarded ? await guildFor(tx, uid, asString(user.get('clanId'))) : null;
  const xp = asNonNegInt(user.get('xp')) + xpAwarded;
  activity?.();
  if (eligible) recordProgress(tx, uid, 'watch', settledAt, {xp: xpAwarded});
  tx.create(reward, {id, uid, xpAwarded, orbsAwarded, source: 'nova_billing', watchKind,
    completedAt: Timestamp.fromMillis(createdAt), awardedAt: FieldValue.serverTimestamp()});
  applyLedger(tx, wallet, {uid, entryId, kind: 'watch_reward', amount: orbsAwarded, lockedDelta: 0,
    eventId: null, refType: 'watch_reward', refId: id, actorUid: uid});
  if (eligible) tx.update(profile, {xp, level: calculateLevel(xp), episodesWatched: FieldValue.increment(1),
    updatedAt: FieldValue.serverTimestamp()});

  const joined = asMillis(guild?.member.joinedAt);
  if (guild && joined > 0 && joined <= createdAt) {
    // Membership is checked at completion. Settle against the current mission
    // window so delayed delivery can never roll the active day or season back.
    contribute(tx, guild, xpAwarded, settledAt);
  }
  writeAudit(tx, {...audit, action: 'watch_xp_rewarded', metadata: {rowid, xp: xpAwarded, orbs: orbsAwarded}});
}

async function syncWatchRewards(path, state = {}) {
  if (!state.cursor) {
    state.cursor = await db.runTransaction(async tx => {
      const snapshot = await tx.get(checkpoint);
      if (snapshot.exists) return snapshot.data();
      const [last] = readPage(path);
      const rowid = last?.rowid ?? 0;
      const cursor = {rowid, id: last?.id ?? '', baseline: rowid, activatedAtMs: Date.now()};
      tx.create(checkpoint, cursor);
      return cursor;
    });
  }
  const rows = readPage(path, state.cursor);
  let consumed = 0;
  for (const row of rows) {
    if (state.stopped) break;
    const next = await db.runTransaction(async tx => {
      const saved = await tx.get(checkpoint);
      const activated = saved.get('activatedAtMs');
      if (!Number.isSafeInteger(activated) || activated <= 0) throw Error('invalid_watch_checkpoint');
      if (saved.get('rowid') !== state.cursor.rowid || saved.get('id') !== state.cursor.id) return null;
      // A refresh of a lagging initial snapshot can still contain older rows.
      if (row.createdAt >= activated) await project(tx, row);
      const cursor = {rowid: row.rowid, id: row.id};
      tx.update(checkpoint, cursor);
      return cursor;
    });
    state.cursor = next;
    if (!next) break; // Another worker advanced the stream. Reload from Firestore.
    consumed++;
  }
  return consumed;
}

function startWatchRewards(path) {
  const state = {};
  let timer;
  async function poll() {
    let delay = 5000;
    try {
      if (await syncWatchRewards(path, state) === batchSize) delay = 0;
    } catch (error) {
      console.error('Nova watch rewards:', error.code ?? error.message);
      delay = 60000;
    }
    if (!state.stopped) timer = setTimeout(poll, delay).unref();
  }
  void poll();
  return () => {
    state.stopped = true;
    clearTimeout(timer);
  };
}

module.exports = {startWatchRewards, syncWatchRewards};
