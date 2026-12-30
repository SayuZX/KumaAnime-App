'use strict';

const {createHash} = require('node:crypto');
const {parseArgs} = require('node:util');
const {db, auth} = require('../functions/lib/src/core/firebase.js');
const {writeAudit} = require('../functions/lib/src/core/audit.js');
const {allow, valid, uidKey, canChat, FieldValue, text, map} = require('./nova-access-common.cjs');
const {badgeCatalog} = require('./badge-catalog.cjs');
const {notify} = require('./progression-activity.cjs');

// Operator process only. This function is deliberately not a callable or a route.
async function resolveMember(tx, handle, expected) {
  valid(typeof handle === 'string' && /^[a-z0-9_]{3,32}$/.test(handle) && uidKey(expected));
  const [claim, profiles] = await Promise.all([tx.get(db.doc(`usernames/${handle}`)), tx.usersByHandle(handle)]);
  const profile = profiles[0];
  allow(profiles.length === 1 && profile.id === expected && claim.get('uid') === expected);
  const user = profile.data();
  allow((user.uid == null || user.uid === expected) && user.username?.toLowerCase() === handle &&
    !user.deletedAt && canChat(user) && user.anonymous === false);
  return expected;
}

async function grantCollection({handle, uid, operator, reason, apply = false}, identity = auth) {
  valid(text(operator, 80) && operator.trim() && text(reason, 300) && reason.trim());
  await db.runTransaction(tx => resolveMember(tx, handle, uid), {readOnly: true});
  const user = await identity.getUser(uid);
  allow(user.uid === uid && !user.disabled && user.providerData.length > 0);
  const ids = badgeCatalog(Date.now()).badges.map(badge => badge.id).sort();
  valid(ids.length === 76 && new Set(ids).size === 76);
  const collection = createHash('sha256').update(ids.join('\n')).digest('hex');
  return db.runTransaction(async tx => {
    await resolveMember(tx, handle, uid);
    const ref = db.doc(`nova_badge_grants/${uid}`);
    const receipt = ref.collection('receipts').doc(collection);
    const [snapshot, previous] = await tx.getAll(ref, receipt);
    const grants = snapshot.get('badges') ?? {};
    valid(map(grants));
    const missing = ids.filter(id => !Number.isSafeInteger(grants[id]) || grants[id] < 1);
    const result = {uid, handle, collection, total: ids.length, owned: ids.length - missing.length, added: 0};
    if (!apply || previous.exists) {
      if (previous.exists) allow(previous.get('uid') === uid && missing.length === 0);
      return result;
    }
    const at = Date.now();
    for (const id of missing) grants[id] = at;
    tx.set(ref, {uid, badges: grants}, {merge:true});
    tx.create(receipt, {uid, handle, operator, reason, ids, at});
    writeAudit(tx, {category:'entitlement', action:'nova_badge_collection_grant', actorType:'admin',
      actorUid:null, subjectUid:uid, refPath:receipt.path, reasons:[reason], metadata:{operator, handle, collection, ids}});
    notify(tx, db, uid);
    return {...result, owned:ids.length, added:missing.length};
  }, {readOnly: !apply});
}

async function configureBadges(config, operator, reason, apply = false) {
  valid(map(config) && text(operator, 80) && operator.trim() && text(reason, 300) && reason.trim());
  const next = badgeCatalog(Date.now(), config, {strict:true});
  for (const key of ['events', 'missions', 'extras']) {
    if (config[key] !== undefined) valid(Array.isArray(config[key]) && next[key].length === config[key].length);
  }
  const ref = db.doc('app_config/nova_badges');
  const result = {badges: next.badges.length, events: next.events.length, missions: next.missions.length};
  if (!apply) return result;
  return db.runTransaction(async tx => {
    const prior = await tx.get(ref);
    const revision = (prior.get('revision') ?? 0) + 1;
    tx.set(ref, {...config, revision});
    for (const kind of ['user', 'clan', 'community']) {
      tx.set(db.doc(`nchat_meta/rank_${kind}`), {updatedAt:FieldValue.serverTimestamp()});
    }
    writeAudit(tx, {category:'entitlement', action:'nova_badge_configuration', actorType:'admin', actorUid:null,
      subjectUid:null, refPath:ref.path, reasons:[reason], metadata:{operator, revision, ...result}});
    return {...result, revision};
  });
}

if (require.main === module) {
  const {values} = parseArgs({options:{handle:{type:'string'}, uid:{type:'string'}, operator:{type:'string'},
    reason:{type:'string'}, config:{type:'string'}, apply:{type:'boolean'}}});
  if (!process.env.NOVA_DATABASE || (values.config && (values.handle || values.uid))) throw Error('Invalid operation');
  const task = values.config ? configureBadges(JSON.parse(require('node:fs').readFileSync(values.config,'utf8')),
    values.operator, values.reason, values.apply) : grantCollection(values);
  task.then(value => console.log(JSON.stringify(value))).catch(error => {
    console.error('Badge operation rejected:', error.code ?? error.name);
    process.exitCode = 1;
  }).finally(() => db.terminate());
}
module.exports = {grantCollection, configureBadges};
