'use strict';

const {test, after} = require('node:test');
const assert = require('node:assert/strict');
const {randomUUID} = require('node:crypto');
const {createRequire} = require('node:module');
const {resolve} = require('node:path');

const local = /^127\.0\.0\.1:\d+$/;
if (process.env.GCLOUD_PROJECT !== 'demo-nova-nchat' || !local.test(process.env.FIRESTORE_EMULATOR_HOST) ||
    !local.test(process.env.FIREBASE_AUTH_EMULATOR_HOST)) {
  test.skip('Clan API requires local demo-nova-nchat Auth and Firestore emulators');
  return;
}

const functions = createRequire(resolve(__dirname, '../functions/package.json'));
const {auth, db} = functions('./lib/src/core/firebase.js');
const {worldIdentity} = functions('./lib/src/world/worldLogic.js');
const {orbsUnlockCosmetic} = functions('./lib/src/orbs/callables.js');
const {clanBridge, ClanConflict} = require('./clans.cjs');
const {nchatClan} = require('./clan-api.cjs');
const config = db.doc('app_config/clans');
const active = db.doc('world_seasons/active');
const owls = {name: 'Night Owls', tag: 'OWL', privacy: 'public', autoAccept: true};
const sunrise = {name: 'Sunrise Bay', tag: 'BAY'};
const get = async path => (await db.doc(path).get()).data();
const fails = (call, code, message) => assert.rejects(call, {code, message});
const denied = (call, reason) => fails(call, 'permission-denied', reason);
const blocked = (call, reason) => fails(call, 'failed-precondition', reason);
const invalid = (call, reason) => fails(call, 'invalid-argument', reason);
const create = (actor, fields) => actor.call('create', {...owls, ...fields});
const cleared = {clanId: '', clanTag: '', clanRole: ''};

after(() => db.terminate());

async function restoreAfter(t, ref) {
  const before = await ref.get();
  t.after(() => before.exists ? ref.set(before.data()) : ref.delete());
}

async function configure(t, data = {}) {
  await restoreAfter(t, config);
  await config.set(data);
}

function cleanupClan(t, clanId, chatId) {
  t.after(async () => {
    const groups = await Promise.all(['clan_names', 'clan_tags', 'clan_invites'].map(key =>
      db.collection(key).where('clanId', '==', clanId).select().get()));
    await Promise.all([db.recursiveDelete(db.doc(`clans/${clanId}`)), db.recursiveDelete(db.doc(`chats/${chatId}`)),
      ...groups.flatMap(group => group.docs.map(doc => doc.ref.delete()))]);
  });
}

async function account(t, fields = {}, balance = 400) {
  const credentials = fields.anonymous ? {} : {email: `${randomUUID()}@example.test`, password: randomUUID()};
  const response = await fetch(`http://${process.env.FIREBASE_AUTH_EMULATOR_HOST}/identitytoolkit.googleapis.com/v1/accounts:signUp?key=demo`, {
    method: 'POST', headers: {'Content-Type': 'application/json'}, body: JSON.stringify({...credentials, returnSecureToken: true}),
  });
  assert.equal(response.status, 200);
  const {idToken} = await response.json();
  const token = await auth.verifyIdToken(idToken);
  const {uid} = token;
  const user = db.doc(`users/${uid}`), wallet = db.doc(`orb_wallets/${uid}`);
  t.after(() => Promise.all([user.delete(), auth.deleteUser(uid), db.recursiveDelete(wallet),
    db.doc(`clan_cooldowns/${uid}`).delete(), db.doc(`nchat_limits/${uid}`).delete()]));
  await user.create({uid, role: 'member', orbs: 9000, ...fields});
  if (balance !== null) await wallet.create({uid, balance, locked: 17, lifetimeEarned: 500, lifetimeRedeemed: 83});
  const request = data => ({auth: {uid, token, rawToken: idToken}, data: {owner: uid, ...data}});
  return {uid, user, wallet, wid: worldIdentity(uid).id, expires: token.exp, request,
    async call(action, fields = {}) {
      const result = await nchatClan.run(request({action: `clan.${action}`, ...fields}));
      if (action === 'create') cleanupClan(t, result.clanId, result.chatId);
      return result;
    }};
}

async function mirror(actor) {
  const {clanId, clanTag, clanRole} = (await actor.user.get()).data();
  return {clanId, clanTag, clanRole};
}

test('identity, account switch, chat eligibility, action and rate checks apply before mutation', async t => {
  const [leader, guest, anonymous, suspended] = await Promise.all([
    account(t), account(t, {role: 'guest'}), account(t, {anonymous: true}), account(t, {standing: 'suspended'}),
  ]);
  await fails(nchatClan.run({data: {action: 'clan.create', owner: leader.uid, ...owls}}), 'unauthenticated', 'sign_in_required');
  await denied(create(leader, {owner: guest.uid}), 'account_changed');
  for (const actor of [guest, anonymous, suspended]) await denied(create(actor), 'login_required');
  await fails(leader.call('nuke'), 'not-found', 'unknown_action');
  await invalid(leader.call('join', {clanId: 'other/doc'}), 'clan_id_required');
  await db.doc(`nchat_limits/${leader.uid}`).set({clan: Array(39).fill(Date.now())});
  await invalid(create(leader, {name: 'Official Fans'}), 'name_reserved');
  await fails(create(leader), 'resource-exhausted', 'busy_try_again');
  assert.equal((await leader.wallet.get()).get('balance'), 400);
  assert.equal((await leader.user.get()).get('clanId'), undefined);
});

test('competing registrations debit the spendable wallet once and reserve exactly the winning identity', async t => {
  await configure(t);
  const [leader, rival, poor, legacy] = await Promise.all([account(t), account(t), account(t, {}, 10), account(t, {}, null)]);
  for (const actor of [poor, legacy]) await blocked(create(actor), 'insufficient_orbs');
  for (const [fields, reason] of [[{name: 'N.'}, 'name_invalid'], [{name: 'K0nt0l Army'}, 'name_inappropriate'],
    [{tag: 'mod'}, 'tag_reserved'], [{tag: 'x'}, 'tag_invalid'], [{description: 'bitch'}, 'description_inappropriate'],
    [{motto: 'x'.repeat(101)}, 'motto_too_long'], [{emblem: 'skull'}, 'bad_emblem'], [{iconUrl: 'http://example.org'}, 'url_invalid']]) {
    await invalid(create(rival, fields), reason);
  }
  const attempts = await Promise.allSettled([create(leader), create(leader, sunrise)]);
  assert.equal(attempts.filter(a => a.status === 'fulfilled').length, 1);
  assert.equal(attempts.find(a => a.status === 'rejected').reason.message, 'already_in_clan');
  const {clanId, chatId, cost} = attempts.find(a => a.status === 'fulfilled').value;
  const clan = await get(`clans/${clanId}`), chat = await get(`chats/${chatId}`);
  assert.equal(cost, 250);
  assert.equal(clan.leaderUid, leader.uid);
  assert.equal(clan.chatId, chatId);
  assert.equal(clan.memberCount, 1);
  assert.equal((await get(`clans/${clanId}/members/${leader.uid}`)).role, 'leader');
  assert.deepEqual(await mirror(leader), {clanId, clanTag: clan.tag, clanRole: 'leader'});
  assert.equal((await leader.user.get()).get('orbs'), 9000);
  assert.equal(chat.clanId, clanId);
  assert.equal(chat.ownerId, leader.uid);
  assert.deepEqual(chat.participants, [leader.uid]);
  assert.deepEqual(chat.roleNames, {[leader.uid]: 'Leader'});
  const wallet = (await leader.wallet.get()).data();
  assert.equal(wallet.balance, 150);
  assert.equal(wallet.locked, 17);
  assert.equal(wallet.lifetimeEarned, 500);
  assert.equal(wallet.lifetimeRedeemed, 83);
  const ledger = (await leader.wallet.collection('ledger').get()).docs;
  assert.deepEqual(ledger.map(row => row.id), [`clan_${clanId}`]);
  const {createdAt, ...entry} = ledger[0].data();
  assert.ok(createdAt.toMillis() > 0);
  assert.deepEqual(entry, {actorUid: leader.uid, kind: 'clan_registration', amount: -250, balanceAfter: 150,
    lockedDelta: 0, lockedAfter: 17, refId: clanId, eventId: null, refType: 'clan', note: ''});
  assert.equal((await get(`clan_names/${clan.nameKey}`)).clanId, clanId);
  assert.equal((await get(`clan_tags/${clan.tagKey}`)).clanId, clanId);
  const other = clan.tag === owls.tag ? sunrise : owls;
  await fails(create(rival, {...other, name: clan.name.toUpperCase().replace(' ', '.')}), 'already-exists', 'name_taken');
  await fails(create(rival, {...other, tag: clan.tag.toLowerCase()}), 'already-exists', 'tag_taken');
  await config.update({createCost: 40});
  assert.equal((await create(rival, other)).cost, 40);
  assert.equal((await rival.wallet.get()).get('balance'), 360);
});

test('registration and an unrelated cosmetic purchase cannot spend the same Orbs', async t => {
  await configure(t);
  const actor = await account(t, {}, 250);
  t.after(async () => {
    const audits = await db.collection('audit_logs').where('actorUid', '==', actor.uid).get();
    await Promise.all(audits.docs.map(doc => doc.ref.delete()));
  });
  const pending = await Promise.allSettled([create(actor), orbsUnlockCosmetic.run(actor.request({id: 'sakura'}))]);
  assert.equal(pending.filter(item => item.status === 'fulfilled').length, 1);
  assert.equal(pending.find(item => item.status === 'rejected').reason.message, 'insufficient_orbs');
  const profile = (await actor.user.get()).data();
  const bought = pending[1].status === 'fulfilled';
  const expected = bought ? 'cosmetic_sakura' : `clan_${pending[0].value.clanId}`;
  assert.equal((await actor.wallet.get()).get('balance'), 0);
  assert.deepEqual((await actor.wallet.collection('ledger').get()).docs.map(row => row.id), [expected]);
  assert.equal(Boolean(profile.ownedCosmetics?.includes('sakura')), bought);
  assert.equal(Boolean(profile.clanId), !bought);
  assert.equal((await get('clan_names/nightowls'))?.clanId, profile.clanId);
  assert.equal((await get('clan_tags/owl'))?.clanId, profile.clanId);
});

test('parallel claims for the same name charge only one founder; rename keeps the tag and releases the old key', async t => {
  await configure(t);
  const founders = await Promise.all([account(t), account(t)]);
  const claims = await Promise.allSettled([create(founders[0]), create(founders[1], {name: 'Night.Owls', tag: 'BAY'})]);
  const won = claims.findIndex(claim => claim.status === 'fulfilled');
  assert.equal(claims.filter(claim => claim.status === 'fulfilled').length, 1);
  assert.equal(claims[1 - won].reason.message, 'name_taken');
  const {clanId, chatId} = claims[won].value;
  const leader = founders[won], rival = founders[1 - won];
  const freeTag = won ? 'OWL' : 'BAY';
  assert.equal((await rival.wallet.get()).get('balance'), 400);
  assert.equal((await rival.wallet.collection('ledger').get()).empty, true);
  assert.equal(await get(`clan_tags/${freeTag.toLowerCase()}`), undefined);
  assert.equal((await get('clan_names/nightowls')).clanId, clanId);
  const invite = await leader.call('createInvite', {clanId});
  await leader.call('update', {clanId, name: 'Day Owls', tag: freeTag});
  assert.equal((await get(`clan_invites/${invite.token}`)).clanName, 'Day Owls');
  assert.equal((await get(`chats/${chatId}`)).name, 'Day Owls');
  assert.equal((await get(`clans/${clanId}`)).tag, won ? 'BAY' : 'OWL');
  const other = await create(rival, {tag: freeTag});
  await fails(leader.call('update', {clanId, name: 'Night Owls'}), 'already-exists', 'name_taken');
  assert.equal((await get('clan_names/nightowls')).clanId, other.clanId);
  assert.equal((await get('clan_names/dayowls')).clanId, clanId);
});

test('approval is officer-only, bounded, idempotent and rechecks eligibility and cross-clan membership', async t => {
  await configure(t, {maxPendingRequests: 1});
  const [leader, officer, applicant, moved] = await Promise.all([account(t), account(t), account(t), account(t)]);
  const {clanId, chatId} = await create(leader, {autoAccept: false});
  const request = `clans/${clanId}/requests/${applicant.uid}`;
  const approve = (actor, who, accept = true) => actor.call('respondRequest', {clanId, uid: who.uid, accept});
  await leader.call('addMember', {clanId, uid: officer.uid});
  assert.deepEqual(await applicant.call('join', {clanId}), {status: 'requested', clanId});
  const first = await get(request);
  assert.equal((await applicant.call('join', {clanId})).status, 'requested');
  assert.deepEqual(await get(request), first);
  await blocked(moved.call('join', {clanId}), 'request_limit');
  await denied(approve(officer, applicant), 'not_officer');
  assert.deepEqual(await applicant.call('cancelRequest', {clanId}), {status: 'cancelled', clanId});
  await fails(approve(leader, applicant), 'not-found', 'request_not_found');
  await leader.call('setRole', {clanId, uid: officer.uid, role: 'officer'});
  await applicant.call('join', {clanId});
  assert.deepEqual(await approve(officer, applicant, false), {status: 'rejected', uid: applicant.uid});
  assert.equal(await get(request), undefined);
  await moved.call('join', {clanId});
  const other = await create(moved, sunrise);
  await blocked(approve(officer, moved), 'target_in_clan');
  assert.equal(await get(`clans/${clanId}/requests/${moved.uid}`), undefined);
  assert.equal((await mirror(moved)).clanId, other.clanId);
  await applicant.call('join', {clanId});
  await applicant.user.update({standing: 'suspended'});
  await blocked(approve(officer, applicant), 'target_not_signed_in');
  assert.deepEqual((await get(`chats/${chatId}`)).participants, [leader.uid, officer.uid]);
  await applicant.user.update({standing: 'active'});
  assert.deepEqual(await approve(officer, applicant), {status: 'joined', uid: applicant.uid});
  assert.equal(await get(request), undefined);
  assert.deepEqual(await mirror(applicant), {clanId, clanTag: 'OWL', clanRole: 'member'});
  assert.deepEqual((await get(`chats/${chatId}`)).participants, [leader.uid, officer.uid, applicant.uid]);
  await blocked(applicant.call('join', {clanId: other.clanId}), 'already_in_clan');
});

test('links expire, revoke and respect kick bans; private transitions purge access and allow direct recruitment', async t => {
  await configure(t, {inviteTtlHours: 2, kickCooldownHours: 24});
  const [leader, recruit, waiting, guest] = await Promise.all([account(t), account(t), account(t), account(t, {role: 'guest'})]);
  const {clanId, chatId} = await create(leader, {autoAccept: false});
  const invite = () => leader.call('createInvite', {clanId});
  const redeem = token => recruit.call('joinWithInvite', {token});
  await waiting.call('join', {clanId});
  const link = await invite();
  assert.match(link.token, /^[a-z0-9]{12}$/);
  assert.equal(link.link, `kumaanime://clan?invite=${link.token}`);
  const inviteRef = db.doc(`clan_invites/${link.token}`);
  const record = (await inviteRef.get()).data();
  assert.equal(link.expiresAt, record.expiresAt.toDate().toISOString());
  assert.equal(record.createdBy, leader.uid);
  await leader.call('update', {clanId, privacy: 'invite', autoAccept: true});
  assert.equal(await get(`clans/${clanId}/requests/${waiting.uid}`), undefined);
  await blocked(recruit.call('join', {clanId}), 'invite_required');
  await invalid(redeem('a/b'), 'invite_invalid');
  const expired = await invite();
  await db.doc(`clan_invites/${expired.token}`).update({expiresAt: new Date(0)});
  await blocked(redeem(expired.token), 'invite_expired');
  assert.deepEqual(await redeem(link.token.toUpperCase()), {status: 'joined', clanId});
  assert.equal((await inviteRef.get()).get('uses'), 1);
  await denied(recruit.call('createInvite', {clanId}), 'not_officer');
  await db.doc(`chats/${chatId}`).update({typing: {[recruit.uid]: true}, lastRead: {[recruit.uid]: new Date()},
    memberRoles: {[recruit.uid]: 'custom'}, moderators: [recruit.uid], mutedMembers: [recruit.uid]});
  await leader.call('kick', {clanId, uid: recruit.uid});
  const room = await get(`chats/${chatId}`);
  assert.deepEqual(room.participants, [leader.uid]);
  assert.deepEqual(room.moderators, []);
  assert.deepEqual(room.mutedMembers, []);
  for (const key of ['typing', 'lastRead', 'memberRoles', 'unread']) assert.equal(room[key][recruit.uid], undefined);
  assert.deepEqual(await mirror(recruit), cleared);
  await blocked(redeem(link.token), 'kick_cooldown');
  await blocked(leader.call('addMember', {clanId, uid: recruit.uid}), 'kick_cooldown');
  assert.equal((await inviteRef.get()).get('uses'), 1);
  assert.deepEqual(await leader.call('revokeInvites', {clanId}), {revoked: 2});
  await fails(redeem(link.token), 'not-found', 'invite_invalid');
  const last = await invite();
  await leader.call('update', {clanId, privacy: 'closed', autoAccept: true});
  assert.equal(await get(`clan_invites/${last.token}`), undefined);
  assert.equal((await get(`clans/${clanId}`)).autoAccept, false);
  await denied(waiting.call('join', {clanId}), 'clan_closed');
  await blocked(invite(), 'clan_closed');
  await blocked(leader.call('addMember', {clanId, uid: guest.uid}), 'target_not_signed_in');
  await db.doc(`clans/${clanId}/bans/${recruit.uid}`).update({until: new Date(0)});
  assert.deepEqual(await leader.call('addMember', {clanId, uid: recruit.uid}), {status: 'joined', uid: recruit.uid});
  assert.equal((await get(`chats/${chatId}`)).unread[recruit.uid], 0);
});

test('simultaneous joins cannot overfill a clan, and new XP opens the next place', async t => {
  await configure(t, {baseCapacity: 2, capacityPerLevel: 1, levelXpUnit: 100, createCost: 0});
  const [leader, left, right] = await Promise.all([account(t, {}, null), account(t), account(t)]);
  const {clanId, chatId, cost} = await create(leader);
  assert.equal(cost, 0);
  assert.equal((await leader.wallet.get()).exists, false);
  const candidates = [left, right];
  const joins = await Promise.allSettled(candidates.map(actor => actor.call('join', {clanId})));
  const failed = joins.findIndex(j => j.status === 'rejected');
  assert.equal(joins.filter(j => j.status === 'fulfilled').length, 1);
  assert.equal(joins[failed].reason.message, 'clan_full');
  assert.equal((await mirror(candidates[failed])).clanId, undefined);
  assert.deepEqual((await get(`chats/${chatId}`)).participants, [leader.uid, candidates[1 - failed].uid]);
  await db.doc(`clans/${clanId}`).update({totalXp: 100});
  assert.deepEqual(await candidates[failed].call('join', {clanId}), {status: 'joined', clanId});
  assert.equal((await get(`clans/${clanId}`)).memberCount, 3);
  assert.equal((await get(`chats/${chatId}`)).subscriberCount, 3);
});

test('deputies manage lower ranks only; role activity, succession and explicit transfer move chat authority', async t => {
  await configure(t);
  const [leader, vice, peer, officer] = await Promise.all([account(t), account(t), account(t), account(t)]);
  const {clanId, chatId} = await create(leader);
  const set = (actor, other, role) => actor.call('setRole', {clanId, uid: other.uid, role});
  const kick = (actor, other) => actor.call('kick', {clanId, uid: other.uid});
  for (const actor of [vice, peer, officer]) await actor.call('join', {clanId});
  await invalid(set(leader, vice, 'leader'), 'bad_role');
  await invalid(kick(leader, leader), 'self_action');
  await denied(set(officer, vice, 'officer'), 'not_leader');
  await denied(set(officer, officer, 'officer'), 'not_leader');
  await set(leader, vice, 'viceLeader');
  await set(leader, peer, 'viceLeader');
  await denied(set(vice, peer, 'member'), 'not_leader');
  await denied(set(vice, officer, 'viceLeader'), 'not_leader');
  await denied(kick(vice, peer), 'cannot_kick_role');
  await denied(vice.call('transfer', {clanId, uid: officer.uid}), 'not_leader');
  await denied(vice.call('update', {clanId, motto: 'new'}), 'not_leader');
  await denied(vice.call('disband', {clanId}), 'not_leader');
  await set(leader, peer, 'officer');
  await set(vice, peer, 'member');
  assert.equal((await get(`chats/${chatId}`)).roleNames[peer.uid], undefined);
  await set(vice, officer, 'officer');
  await denied(kick(officer, vice), 'cannot_kick_role');
  assert.deepEqual(await set(vice, officer, 'officer'), {uid: officer.uid, role: 'officer', changed: false});
  const events = await db.collection(`chats/${chatId}/activity`).get();
  assert.equal(events.docs.filter(row => row.get('actor') === vice.uid && row.get('action') === 'clan.role' &&
    row.get('target') === officer.uid && row.get('detail') === 'officer').length, 1);
  await db.doc(`clans/${clanId}/members/${officer.uid}`).update({xp: 999});
  await fails(leader.call('leave', {clanId: 'previous'}), 'aborted', 'conflict_retry');
  assert.deepEqual(await leader.call('leave', {clanId}), {status: 'left', clanId, newLeader: vice.uid});
  assert.deepEqual(await mirror(leader), cleared);
  let room = await get(`chats/${chatId}`);
  assert.equal(room.ownerId, vice.uid);
  assert.deepEqual(room.admins, [officer.uid]);
  assert.equal(room.roleNames[leader.uid], undefined);
  assert.equal((await mirror(vice)).clanRole, 'leader');
  await db.doc(`clans/${clanId}/members/${peer.uid}`).update({worldRole: 'Recruit'});
  assert.deepEqual(await vice.call('transfer', {clanId, uid: peer.uid}), {leaderUid: peer.uid});
  assert.equal((await get(`clans/${clanId}/members/${peer.uid}`)).worldRole, '');
  assert.equal((await mirror(vice)).clanRole, 'officer');
  assert.equal((await mirror(peer)).clanRole, 'leader');
  room = await get(`chats/${chatId}`);
  assert.equal(room.ownerId, peer.uid);
  assert.deepEqual(new Set(room.admins), new Set([officer.uid, vice.uid]));
  assert.equal(room.roleNames[vice.uid], 'Officer');
  assert.equal(room.roleNames[peer.uid], 'Leader');
  assert.equal((await peer.call('leave', {clanId})).newLeader, officer.uid);
  await vice.call('leave', {clanId});
  await blocked(vice.call('leave', {clanId}), 'not_in_clan');
  assert.deepEqual((await get(`chats/${chatId}`)).participants, [officer.uid]);
  await db.doc(`chats/${chatId}`).update({participants: [officer.uid, vice.uid], admins: [vice.uid], subscriberCount: 2});
  await vice.user.update({clanId, clanRole: 'officer', clanTag: 'OWL'});
  await denied(vice.call('createInvite', {clanId}), 'not_officer');
  await vice.call('leave', {clanId});
  assert.deepEqual(await mirror(vice), cleared);
  assert.deepEqual((await get(`chats/${chatId}`)).participants, [officer.uid]);
  assert.deepEqual((await get(`chats/${chatId}`)).admins, []);
});

test('confirmed and moderated disband release reservations, clear only current mirrors and enforce leader cooldown', async t => {
  await configure(t, {disbandCooldownHours: 72});
  const [leader, member, rival, mod] = await Promise.all([account(t), account(t), account(t), account(t, {permissions: ['moderator']})]);
  const {clanId, chatId} = await create(leader, {autoAccept: false});
  await leader.call('addMember', {clanId, uid: member.uid});
  await rival.call('join', {clanId});
  const link = await leader.call('createInvite', {clanId});
  await denied(rival.call('disband', {clanId}), 'not_leader');
  await blocked(leader.call('leave', {clanId}), 'leader_must_confirm_disband');
  assert.deepEqual(await leader.call('leave', {clanId, confirmDisband: true}), {status: 'disbanded', clanId});
  for (const path of [`clans/${clanId}`, `chats/${chatId}`, `clans/${clanId}/members/${member.uid}`,
    `clans/${clanId}/requests/${rival.uid}`, `clan_invites/${link.token}`, 'clan_names/nightowls', 'clan_tags/owl']) {
    assert.equal(await get(path), undefined, path);
  }
  assert.deepEqual(await mirror(member), cleared);
  await blocked(create(leader, sunrise), 'create_cooldown');
  await db.doc(`clan_cooldowns/${leader.uid}`).update({createUnlockAt: new Date(0)});
  await leader.wallet.update({balance: 300});
  const other = await create(leader, sunrise);
  const next = await create(rival);
  await db.doc(`clans/${next.clanId}/members/${leader.uid}`).set({role: 'member', uid: leader.uid});
  await assert.rejects(mod.call('disband', {clanId: next.clanId}), {code: 'invalid-argument'});
  assert.deepEqual(await mod.call('disband', {clanId: next.clanId, reason: 'Repeated spam'}),
    {status: 'disbanded', clanId: next.clanId, moderated: true});
  assert.equal((await get(`clan_cooldowns/${rival.uid}`)).reason, 'moderated');
  assert.equal((await mirror(leader)).clanId, other.clanId);
  await member.user.update({clanId: next.clanId, clanTag: 'OWL', clanRole: 'member'});
  assert.equal((await member.call('leave', {clanId: next.clanId})).status, 'left');
  assert.deepEqual(await mirror(member), cleared);
});

test('legacy NChat and the World bridge share one roster, role stamp, XP, hall, and active season identity', async t => {
  await configure(t);
  await restoreAfter(t, active);
  const [leader, player, recruit] = await Promise.all([account(t), account(t), account(t)]);
  const instance = db.collection('nova_instances').doc();
  t.after(() => db.recursiveDelete(instance));
  const bridge = clanBridge(instance);
  const clan = db.collection('clans').doc(), chat = db.collection('chats').doc();
  const clanId = clan.id;
  cleanupClan(t, clanId, chat.id);
  const history = db.doc(`world_seasons/previous/clans/${clanId}`);
  t.after(() => history.delete());
  const seed = db.batch();
  seed.create(history, {name: 'Night Owls', score: 99});
  seed.create(clan, {...owls, leaderUid: leader.uid, totalXp: 905, reputation: 150, chatId: chat.id,
    seasonId: 'previous', seasonXp: 99});
  seed.create(chat, {kind: 'group', clanId, participants: [leader.uid, player.uid], ownerId: leader.uid,
    name: owls.name, pinnedMessageIds: ['old'], unread: {[player.uid]: 7}});
  for (const actor of [leader, player]) {
    const role = actor === leader ? 'leader' : 'member';
    seed.update(actor.user, {clanId, clanTag: 'OWL', clanRole: role});
    seed.create(clan.collection('members').doc(actor.uid), {role, xp: 5});
  }
  await seed.commit();
  const actors = [leader, player, recruit];
  await Promise.all(actors.map(actor => bridge.login(actor.uid, actor.expires)));
  const sync = () => bridge.sync(actors.map(actor => actor.wid), []);
  const original = (await sync()).groups[clanId];
  const attach = {id: clanId, attach: true, stamp: original.stamp, revision: original.revision, actors: [leader.wid],
    actions: [{op: 'clan.role', actor: leader.wid, target: player.wid, role: 'Architect'}], xp: {[player.wid]: 10},
    achievements: [], state: {treasury: 80}};
  await db.runTransaction(tx => bridge.project(tx, [attach], 1));
  const linked = (await sync()).groups[clanId];
  const board = db.doc(`world_seasons/${linked.seasonId}/clans/${clanId}`);
  t.after(() => board.delete());
  assert.equal(linked.members[player.wid], 'Architect');
  assert.equal(linked.xp[player.wid], 15);
  await blocked(player.call('join', {clanId}), 'already_in_clan');
  await recruit.call('join', {clanId});
  await leader.call('setRole', {clanId, uid: player.uid, role: 'viceLeader'});
  await assert.rejects(db.runTransaction(tx => bridge.project(tx, [{...attach, stamp: linked.stamp, revision: linked.revision}], 2)), ClanConflict);
  const member = await get(`clans/${clanId}/members/${player.uid}`);
  assert.equal(member.worldRole, '');
  assert.equal(member.supplies, 10);
  assert.equal(member.xp, 15);
  assert.deepEqual(await mirror(player), {clanId, clanTag: 'OWL', clanRole: 'viceLeader'});
  const updated = await sync();
  assert.equal(updated.groups[clanId].members[player.wid], 'Vice Leader');
  assert.equal(updated.groups[clanId].members[recruit.wid], 'Member');
  assert.equal(updated.groups[clanId].repair, false);
  assert.equal(updated.profiles[recruit.wid].id, clanId);
  const logo = 'https://example.org/icon.jpg', banner = 'https://example.org/banner.jpg';
  const edit = data => leader.call('update', {clanId, ...data});
  await invalid(edit({privacy: 'private'}), 'bad_privacy');
  assert.deepEqual(await edit({totalXp: 1, tag: 'ALT'}), {clanId, changed: false});
  await edit({name: 'Dawn Owls', description: 'Early birds', bannerUrl: banner, iconUrl: logo, motto: '  Fly\n  together  ',
    emblem: 'moon', seasonXp: 0, totalXp: 0, leaderUid: recruit.uid});
  const clanData = (await clan.get()).data(), room = (await chat.get()).data();
  assert.equal(clanData.motto, 'Fly together');
  assert.equal(clanData.emblem, 'moon');
  assert.equal(clanData.leaderUid, leader.uid);
  assert.equal(clanData.totalXp, 915);
  assert.equal(clanData.seasonXp, 10);
  assert.equal(room.name, 'Dawn Owls');
  assert.equal(room.banner, banner);
  assert.equal(room.avatar, logo);
  assert.equal(room.description, 'Early birds');
  assert.equal(room.unread[player.uid], 7);
  assert.deepEqual(room.pinnedMessageIds, ['old']);
  assert.equal((await get('clan_names/dawnowls')).clanId, clanId);
  assert.equal((await get(`clans/${clanId}/world/state`)).treasury, 80);
  assert.equal((await get(`clans/${clanId}/guild/hall`)).materials, 5);
  assert.deepEqual((await board.get()).data(), {name: 'Dawn Owls', tag: 'OWL', score: 10});
  await leader.call('disband', {clanId});
  assert.equal((await board.get()).exists, false);
  assert.equal(await get(`clans/${clanId}/world/state`), undefined);
  assert.equal(await get(`clans/${clanId}/guild/hall`), undefined);
  assert.deepEqual((await history.get()).data(), {name: 'Night Owls', score: 99});
  assert.equal((await sync()).profiles[player.wid].id, '');
});
