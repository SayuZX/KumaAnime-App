'use strict';

const {test} = require('node:test');
const assert = require('node:assert/strict');
const {mkdtempSync, rmSync} = require('node:fs');
const {tmpdir} = require('node:os');
const {join} = require('node:path');
const {openStore} = require('./nova-store.cjs');
const {runProfile} = require('./social-profile.cjs');
const {readData, commitData} = require('./nova-access.cjs');

const claims = uid => ({uid, firebase: {sign_in_provider: 'password'}});
const denied = result => assert.rejects(result, {code: 'permission-denied'});
const invalid = result => assert.rejects(result, {code: 'invalid-argument'});
const shared = {type: 'anime', ref: '11', title: 'River', poster: '', source: 'anilist', url: ''};
const wish = {shared, privacy: 'private', collection: 'weekend', progress: 3, total: 5, favorite: true};
const post = {privacy: 'public', body: 'first', shared: null, media: null, pinned: false};

async function setup(t) {
  const dir = mkdtempSync(join(tmpdir(), 'nova-social-profile-'));
  const path = join(dir, 'store.sqlite');
  let db = openStore(path);
  const reopen = async () => {
    await db.terminate();
    db = openStore(path);
  };
  t.after(async () => {
    await db.terminate();
    rmSync(dir, {recursive: true, force: true});
  });
  const seed = (path, data) => db.doc(path).set(data);
  const command = (viewer, action, data = {}) => runProfile(db, claims(viewer), {owner: viewer, uid: 'a', action, ...data});
  const owner = (action, data) => command('a', action, data);
  const reader = (action, data) => command('b', action, data);
  for (const uid of ['a', 'b', 'c']) await seed(`users/${uid}`, {uid, role: 'member', anonymous: false});
  return {seed, get db() { return db; }, owner, reader, command, reopen};
}

test('owner edits reach another member, group cards and contacts, then privacy removes every alias', async t => {
  const {db, seed, owner, reader} = await setup(t);
  const save = data => commitData(db, claims('a'), {writes: [{op: 'update', path: 'users/a', data}]});
  const get = async (path, viewer = 'b') => (await readData(db, claims(viewer), {path})).docs[0].data;
  const group = async () => (await readData(db, claims('b'), {
    path: 'users', where: [['__name__', 'in', ['a', 'b']]],
  })).docs.find(row => row.path === 'users/a').data;
  await db.doc('users/a').update({avatar: 'old', photoURL: 'old', avatarUrl: 'old', nickname: 'Old',
    banner: 'old banner', aboutMe: 'old bio', frame: 'gold', nchatJoinedAt: 1691000000000,
    badges: ['EARLY_SUPPORTER'], subscriberRole: 'premium', subscriptionBadgeIds: ['PREMIUM'],
    subscriptionLifetime: true, level: 4, xp: 1600, episodesWatched: 5, orbs: 999});
  await seed('users/b/friends/a', {status: 'accepted', avatar: 'old', username: 'old', nickname: 'Old'});
  await seed('usernames/river', {uid: 'a', username: 'river'});
  await save({displayName: 'River Rose', username: 'river', avatarUrl: 'https://example.org/river.jpg',
    bannerUrl: 'https://example.org/spring.jpg', bio: 'Spring', pronouns: 'she/her', customStatus: 'Reading',
    avatarFrameId: 'gold', profileSelections: {avatar: 'cat'}, shareActivity: true});
  await owner('activity', {kind: 'reading', title: 'Riverside'});
  const view = await get('users/a');
  assert.deepEqual(await group(), view);
  assert.deepEqual(view.profileAccess, await reader('access'));
  assert.equal(view.displayName, 'River Rose');
  assert.equal(view.nickname, view.displayName);
  assert.equal(view.banner, view.bannerUrl);
  assert.equal(view.aboutMe, view.bio);
  assert.equal(view.username, 'river');
  assert.equal(view.photoURL, 'https://example.org/river.jpg');
  assert.equal(view.avatar, view.photoURL);
  assert.equal(view.avatarUrl, view.photoURL);
  assert.equal(view.customStatus, 'Reading');
  assert.equal(view.pronouns, 'she/her');
  assert.equal(view.nchatJoinedAt, 1691000000000);
  assert.equal(view.liveActivity.reading.title, 'Riverside');
  assert.equal(view.orbs, undefined);
  assert.equal(view.subscriptionActive, true);
  assert.equal((await get('avatar_decorations/a')).id, 'cat');
  const contact = await get('users/b/friends/a');
  assert.equal(contact.nickname, view.displayName);
  assert.equal(contact.username, view.username);
  assert.equal(contact.avatar, view.avatar);
  await commitData(db, claims('a'), {writes: [{op: 'set', path: 'users/a/nchatSettings/account', data: {
    version: 1, revision: 1, values: {avatarPrivacy: 'nobody', bannerPrivacy: 'nobody', bioPrivacy: 'nobody',
      activityPrivacy: 'nobody', achievementPrivacy: 'nobody', videoCallPrivacy: 'nobody', boardPrivacy: 'nobody'},
  }}]});
  const hidden = await group();
  assert.deepEqual(hidden.profileAccess, await reader('access'));
  assert.equal(hidden.profileAccess.boardPrivacy, false);
  assert.equal(hidden.profileAccess.videoCallPrivacy, false);
  for (const key of ['avatar', 'photoURL', 'avatarUrl', 'avatarFrameId', 'avatarDecorationId', 'frame', 'banner',
    'bannerUrl', 'aboutMe', 'bio', 'pronouns', 'customStatus', 'liveActivity', 'badges', 'level', 'xp', 'episodesWatched',
    'subscriptionActive', 'subscriberRole', 'subscriptionBadgeIds']) assert.equal(hidden[key], undefined, key);
  assert.notEqual((await get('avatar_decorations/a')).id, 'cat');
  assert.ok(!(await get('users/b/friends/a')).avatar);
  assert.equal((await get('users/a', 'a')).avatar, view.avatar);
  await save({avatar: '', bannerUrl: '', bio: ''});
  const cleared = await get('users/a', 'a');
  for (const key of ['avatar', 'avatarUrl', 'photoURL', 'banner', 'bannerUrl', 'aboutMe', 'bio']) assert.equal(cleared[key], '');
});

test('banner variations replace custom covers atomically, persist across restart and follow banner privacy', async t => {
  const store = await setup(t);
  const path = 'users/a';
  const custom = 'https://example.org/banner.webp';
  const avatar = 'https://example.org/avatar.webp';
  await store.db.doc(path).update({banner: custom, avatar, googlePhotoUrl: 'https://lh3.googleusercontent.com/a'});
  const read = async uid => (await readData(store.db, claims(uid), {path})).docs[0];
  const save = (data, uid = 'a', reads = []) => commitData(store.db, claims(uid), {
    reads, writes: [{op: 'update', path, data}],
  });
  const prior = await read('a');
  await denied(save({bannerSeed: 16}, 'b'));
  await denied(save({googlePhotoUrl: custom}));
  for (const seed of [-1, 2147483648, '1', 1.5, {}]) await invalid(save({bannerSeed: seed}));
  await invalid(save({bannerSeed: 2, bannerUrl: custom}));
  assert.equal((await read('b')).data.banner, custom);
  await save({bannerSeed: 87, bannerUrl: ''});
  await assert.rejects(save({bannerUrl: custom}, 'a', [{path, version: prior.version}]), {code: 'aborted'});
  await store.reopen();
  const peer = (await read('b')).data;
  assert.equal(peer.avatar, avatar);
  assert.equal(peer.googlePhotoUrl, undefined);
  assert.equal(peer.banner, '');
  assert.equal(peer.bannerUrl, '');
  assert.equal(peer.bannerSeed, 87);
  await save({bannerUrl: custom});
  assert.equal((await read('b')).data.bannerSeed, 0);
  await save({bannerSeed: 2147483647});
  assert.equal((await read('b')).data.banner, '');
  await commitData(store.db, claims('a'), {writes: [{op: 'set', path: `${path}/nchatSettings/account`, data: {
    version: 1, revision: 1, values: {bannerPrivacy: 'nobody'},
  }}]});
  assert.equal((await read('b')).data.bannerSeed, undefined);
  assert.equal((await read('a')).data.bannerSeed, 2147483647);
  await save({bannerSeed: 0, bannerUrl: ''});
  assert.equal((await read('a')).data.bannerSeed, 0);
});

test('private notes preserve hidden fields and reject concurrent device edits and other accounts', async t => {
  const {db} = await setup(t);
  const path = 'users/a/private/profile';
  const save = (uid, data, reads = []) => commitData(db, claims(uid), {reads, writes: [{op: 'set', path, data}]});
  const read = async uid => (await readData(db, claims(uid), {path})).docs[0];
  await save('a', {customStatus: 'hidden'});
  const {version} = await read('a');
  await save('a', {note: 'Thursday at noon'}, [{path, version}]);
  await assert.rejects(save('a', {note: 'Stale'}, [{path, version}]), {code: 'aborted'});
  await denied(save('b', {note: 'other device'}));
  await denied(read('b'));
  await invalid(save('a', {note: 'x'.repeat(301)}));
  assert.deepEqual((await read('a')).data, {customStatus: 'hidden', note: 'Thursday at noon'});
  assert.equal((await readData(db, claims('b'), {path: 'users/a'})).docs[0].data.note, undefined);
  await save('a', {note: ''});
  assert.equal((await read('a')).data.note, '');
});

test('hidden links, notes and theme survive restart without leaking private or stale drafts', async t => {
  const store = await setup(t);
  const account = 'users/a', path = `${account}/private/profile`;
  const read = async (uid, path) => (await readData(store.db, claims(uid), {path})).docs[0];
  const update = (data, uid = 'a') => commitData(store.db, claims(uid), {writes: [{op: 'update', path: account, data}]});
  const link = 'https://example.org/riverside';
  const effect = {color: 0xfff44336, effectType: 'gradient', font: 'serif'};
  await update({themeId: 4, usernameEffect: effect, socialLinks: [link], showSocialLinks: true});
  assert.deepEqual((await read('b', account)).data.socialLinks, [link]);
  await denied(update({themeId: 1}, 'b'));
  await denied(update({note: 'Private'}));
  await invalid(update({connections: [{type: 'forum', label: 'Riverside', url: link, verified: true}]}));
  const hide = {op: 'update', path: account, data: {showSocialLinks: false, socialLinks: []}};
  await commitData(store.db, claims('a'), {writes: [hide, {op: 'set', path, data: {socialLinks: [link]}}]});
  const draft = await read('a', path);
  assert.equal(draft.data.note, undefined);
  const edit = note => commitData(store.db, claims('a'), {reads: [{path, version: draft.version}],
    writes: [{op: 'set', path, data: {note}}]});
  const notes = ['Friday evening', 'Saturday morning'];
  const results = await Promise.allSettled(notes.map(edit));
  assert.deepEqual(results.filter(r => r.status === 'rejected').map(r => r.reason.code), ['aborted']);
  const note = notes[results.findIndex(r => r.status === 'fulfilled')];
  await store.reopen();
  const visible = (await read('b', account)).data;
  assert.equal(visible.themeId, 4);
  assert.deepEqual(visible.usernameEffect, effect);
  assert.equal(visible.note, undefined);
  assert.equal(visible.socialLinks, undefined);
  await denied(read('b', path));
  assert.deepEqual((await read('a', path)).data, {socialLinks: [link], note});
  await commitData(store.db, claims('a'), {writes: [
    {op: 'update', path: account, data: {showSocialLinks: true, socialLinks: [link]}},
    {op: 'set', path, data: {socialLinks: []}},
    {op: 'set', path: `${account}/nchatSettings/account`, data: {
      version: 1, revision: 1, values: {connectionsPrivacy: 'selected', selected: ['c']},
    }},
  ]});
  assert.equal((await read('b', account)).data.socialLinks, undefined);
  assert.deepEqual((await read('c', account)).data.socialLinks, [link]);
  assert.deepEqual((await read('a', path)).data, {socialLinks: [], note});
});

test('reading and watching activity expire independently and respect settings without exposing titles', async t => {
  t.mock.timers.enable({apis: ['Date'], now: Date.UTC(2026, 11, 30)});
  const {db, owner} = await setup(t);
  const view = async () => (await readData(db, claims('b'), {path: 'users/a'})).docs[0].data.liveActivity;
  const set = (revision, values) => commitData(db, claims('a'), {writes: [
    {op: 'set', path: 'users/a/nchatSettings/account', data: {version: 1, revision, values}},
  ]});
  await db.doc('users/a').update({shareActivity: true});
  await owner('activity', {kind: 'reading', title: 'Garden'});
  t.mock.timers.tick(20000);
  await owner('activity', {kind: 'watching', title: 'River'});
  assert.deepEqual(Object.keys(await view()).sort(), ['reading', 'watching']);
  await set(1, {watchingPrivacy: 'nobody'});
  assert.equal(await view(), undefined);
  await set(2, {watchingPrivacy: 'everyone', presence: 'offline'});
  assert.equal(await view(), undefined);
  await set(3, {presence: 'online'});
  t.mock.timers.tick(80000);
  assert.deepEqual(await view(), {watching: {title: 'River', until: Date.now() + 20000}});
  t.mock.timers.tick(20000);
  assert.equal(await view(), undefined);
});

test('Board and favorite movies survive closed SQLite connections, edits and removals', async t => {
  const {owner, reader, reopen} = await setup(t);
  const movie = {...wish, shared: {...shared, type: 'movie', source: 'tmdb', ref: '42'},
    clientWishId: 'w'.repeat(20), watchStatus: 'completed', progress: 1, total: 1, privacy: 'public'};
  const saved = await owner('saveWish', movie);
  const original = await owner('savePost', {...post, shared: movie.shared, pinned: true});
  const comment = {id: original.id, body: 'Watch together?', clientCommentId: 'c'.repeat(20)};
  const reply = await reader('comment', comment);
  await reopen();
  assert.deepEqual(await owner('saveWish', movie), saved);
  assert.deepEqual(await reader('comment', comment), reply);
  await assert.rejects(owner('comment', comment), {code: 'aborted'});
  const [first] = (await reader('board')).items;
  assert.equal(first.commentCount, 1);
  assert.equal(first.id, original.id);
  assert.equal(first.pinned, true);
  assert.deepEqual(first.shared, movie.shared);
  const [entry] = (await reader('wishlist', {kind: 'movie', favorite: true})).items;
  assert.equal(entry.id, saved.id);
  assert.equal(entry.watchStatus, 'completed');
  assert.equal(entry.clientWishId, undefined);
  const changes = {...entry, privacy: 'private', favorite: false};
  const updated = await owner('saveWish', changes);
  assert.deepEqual(await owner('saveWish', changes), updated);
  const edited = await owner('savePost', {...original, ...post, body: 'Second showing'});
  await reopen();
  assert.equal((await reader('board')).items[0].body, 'Second showing');
  assert.deepEqual((await reader('wishlist')).items, []);
  assert.deepEqual((await owner('wishlist', {favorite: true})).items, []);
  assert.equal((await owner('wishlist')).items[0].version, 2);
  await owner('deletePost', edited);
  await owner('deleteWish', updated);
  await reopen();
  assert.deepEqual((await owner('board')).items, []);
  assert.deepEqual((await owner('wishlist')).items, []);
});

test('reads require the actual member and never mutate versions or consume write limits', async t => {
  const {db, owner, reader, command} = await setup(t);
  await assert.rejects(runProfile(db, {}, {uid: 'a', owner: 'a', action: 'board'}), {code: 'unauthenticated'});
  await denied(command('b', 'board', {owner: 'a'}));
  await denied(command('b', 'wishlist', {owner: 'a', favorite: true}));
  const p = await owner('savePost', post);
  await owner('saveWish', {...wish, privacy: 'public'});
  const user = db.doc('users/a');
  const revision = (await user.get()).get('socialRevision');
  const before = (await db.doc('nchat_limits/a').get()).data();
  for (const call of [owner, reader]) {
    assert.equal((await call('board')).items[0].id, p.id);
    assert.deepEqual((await call('comments', {id: p.id})).items, []);
    assert.equal((await call('wishlist', {favorite: true})).items[0].shared.title, shared.title);
    assert.equal((await call('access')).wishlistPrivacy, true);
  }
  assert.deepEqual((await user.get()).get('socialRevision'), revision);
  assert.deepEqual((await db.doc('nchat_limits/a').get()).data(), before);
  assert.equal((await db.doc('nchat_limits/b').get()).exists, false);
  await user.update({standing: 'suspended'});
  await denied(owner('board'));
  await denied(reader('wishlist'));
});

test('lost post acknowledgements can be retried without duplicates or overwriting a newer edit', async t => {
  const {owner, reader, db} = await setup(t);
  const draft = {...post, clientPostId: 'a'.repeat(20), body: '  Across the river  '};
  const original = await owner('savePost', draft);
  assert.deepEqual(await owner('savePost', draft), original);
  await assert.rejects(owner('savePost', {...draft, privacy: 'private'}), {code: 'aborted'});
  await invalid(owner('savePost', {...draft, clientPostId: '../invalid'}));
  await denied(reader('savePost', draft));
  const edit = {...post, ...original, body: 'Beyond the river', pinned: true};
  const saved = await owner('savePost', edit);
  assert.deepEqual(await owner('savePost', edit), saved);
  assert.equal(saved.version, 2);
  await assert.rejects(owner('savePost', draft), {code: 'aborted'});
  const path = db.doc(`users/a/profileBoard/${original.id}`);
  await path.update({privateNote: 'owner data'});
  const rows = (await reader('board')).items;
  assert.equal(rows.length, 1);
  assert.equal(rows[0].body, edit.body);
  assert.equal(rows[0].privateNote, undefined);
  await owner('deletePost', saved);
  assert.deepEqual((await reader('board')).items, []);
});

test('wishlist sorting, favorites and status honor both profile and item visibility', async t => {
  const {owner, reader, seed} = await setup(t);
  for (const [ref, title, privacy, favorite] of [
    ['1', 'Orchard', 'friends', true], ['2', 'River', 'public', false],
    ['3', 'Alpine', 'public', true], ['4', 'Horizon', 'private', true],
  ]) {
    await owner('saveWish', {...wish, shared: {...shared, ref, title}, privacy, favorite, watchStatus: 'paused'});
  }
  await invalid(owner('wishlist', {sort: 'unexpected'}));
  await invalid(owner('wishlist', {favorite: 'false'}));
  await invalid(owner('saveWish', {...wish, watchStatus: 'reading'}));
  const titles = async query => (await reader('wishlist', query)).items.map(item => item.shared.title);
  assert.deepEqual(await titles({sort: 'titleDesc'}), ['River', 'Alpine']);
  assert.deepEqual(await titles({favorite: true}), ['Alpine']);
  await seed('users/a/friends/b', {status: 'accepted'});
  assert.deepEqual(await titles({sort: 'title', favorite: true}), ['Alpine', 'Orchard']);
  assert.equal((await reader('wishlist')).items[0].watchStatus, 'paused');
  await seed('users/a/nchatSettings/account', {values: {wishlistPrivacy: 'nobody'}});
  await denied(reader('wishlist', {favorite: true}));
  assert.equal((await owner('wishlist', {favorite: true})).items.length, 3);
  await seed('users/a/nchatSettings/account', {values: {wishlistPrivacy: 'everyone'}});
  await seed('users/a/blocks/b', {createdAt: 12});
  await denied(reader('wishlist', {sort: 'titleDesc'}));
});

test('a denied slot rolls back the profile and every cosmetic choice in the same commit', async t => {
  const {seed, db} = await setup(t);
  await seed('app_config/avatar_decorations', {items: {effect_test: {access: 'free'}, nameplate_test: {access: 'free'}}});
  const save = avatar => commitData(db, claims('a'), {writes: [{op: 'update', path: 'users/a', data: {
    displayName: 'Ari', profileSelections: {effect: 'effect_test', nameplate: 'nameplate_test', avatar},
  }}]});
  await denied(save('pearl'));
  assert.equal((await db.doc('users/a').get()).get('displayName'), undefined);
  assert.equal((await db.doc('avatar_decorations/a').get()).exists, false);
  assert.equal((await db.doc('avatar_decoration_choices/a').get()).exists, false);
  await save('cat');
  assert.equal((await db.doc('users/a').get()).get('displayName'), 'Ari');
  assert.equal((await db.doc('users/a').get()).get('profileSelections'), undefined);
  const row = (await db.doc('avatar_decorations/a').get()).data();
  assert.equal(row.id, 'cat');
  assert.equal(row.nameplateId, 'nameplate_test');
  assert.equal(row.effectId, 'effect_test');
});

test('manual links remain unverified, hidden links stay owner-only, and opting out retires old activity', async t => {
  const {owner, db} = await setup(t);
  const save = data => commitData(db, claims('a'), {writes: [{op: 'update', path: 'users/a', data}]});
  const view = async () => (await readData(db, claims('b'), {path: 'users/a'})).docs[0].data;
  const link = 'https://example.org/reader';
  for (const socialLinks of [[link, 'https://EXAMPLE.org/reader'], ['https://127.0.0.1/profile'], ['https://example.org:8443'], ['https://localhost']]) {
    await invalid(save({socialLinks}));
  }
  await save({socialLinks: [link], showSocialLinks: true, shareActivity: true});
  await owner('activity', {kind: 'listening', title: 'Radio'});
  const publicView = await view();
  assert.deepEqual(publicView.socialLinks, [link]);
  assert.equal(publicView.connections, undefined);
  assert.equal(publicView.liveActivity.listening.title, 'Radio');
  await save({showSocialLinks: false, socialLinks: [], shareActivity: false});
  assert.equal((await view()).socialLinks, undefined);
  await save({shareActivity: true});
  assert.equal((await view()).liveActivity, undefined);
});

test('removing a connection keeps unrelated legacy metadata and rejects a stale card atomically', async t => {
  const {db} = await setup(t);
  const old = {platform: 'forum', handle: 'reader', url: 'https://example.org/reader', verified: true};
  const retained = {...old, handle: 'second', internalNote: 'owner only'};
  const card = {type: 'forum', label: 'reader', url: old.url, verified: true};
  const save = data => commitData(db, claims('a'), {writes: [{op: 'update', path: 'users/a', data}]});
  await db.doc('users/a').update({connections: [old, retained]});
  await save({removeProfileConnections: [card]});
  assert.deepEqual((await db.doc('users/a').get()).get('connections'), [retained]);
  const visible = (await readData(db, claims('b'), {path: 'users/a'})).docs[0].data;
  assert.deepEqual(visible.connections, [{...old, handle: 'second'}]);
  await assert.rejects(save({removeProfileConnections: [card], bio: 'not saved'}), {code: 'aborted'});
  assert.equal((await db.doc('users/a').get()).get('bio'), undefined);
});

test('a private post can be shared and then withdrawn, and clearing one slot keeps the others', async t => {
  const {seed, db, owner, reader} = await setup(t);
  const entry = await owner('savePost', {...post, privacy: 'private'});
  assert.deepEqual((await reader('board')).items, []);
  const published = await owner('savePost', {...entry, ...post});
  assert.deepEqual((await reader('board')).items.map(item => item.id), [entry.id]);
  await owner('deletePost', published);
  assert.deepEqual((await reader('board')).items, []);
  await seed('app_config/avatar_decorations', {items: {effect_test: {access: 'free'}, nameplate_test: {access: 'free'}}});
  const choose = profileSelections => commitData(db, claims('a'), {writes: [{op: 'update', path: 'users/a', data: {profileSelections}}]});
  await choose({avatar: 'cat', effect: 'effect_test', nameplate: 'nameplate_test'});
  await choose({effect: 'none'});
  const visible = (await db.doc('avatar_decorations/a').get()).data();
  assert.equal(visible.id, 'cat');
  assert.equal(visible.nameplateId, 'nameplate_test');
  assert.equal(visible.effectId, undefined);
});

test('a stale cosmetic revision cannot overwrite another device or commit a partial rename', async t => {
  const {db} = await setup(t);
  const profile = 'users/a';
  const path = 'avatar_decorations/a';
  const save = (avatar, version) => commitData(db, claims('a'), {
    reads: [{path, version}],
    writes: [{op: 'update', path: profile, data: {displayName: avatar, profileSelections: {avatar}}}],
  });
  await save('cat', null);
  const reader = async () => (await readData(db, claims('a'), {path})).docs[0];
  const base = await reader();
  await save('prisma', base.version);
  await assert.rejects(save('headset', base.version), {code: 'aborted'});
  assert.equal((await reader()).data.id, 'prisma');
  assert.equal((await db.doc(profile).get()).get('displayName'), 'prisma');
});

test('per-item visibility intersects account permissions, exceptions and blocks', async t => {
  const {seed, reader, owner, db} = await setup(t);
  await owner('savePost', {...post, privacy: 'private'});
  const visible = await owner('savePost', {...post, privacy: 'friends', body: 'friends'});
  await owner('savePost', {...post, pinned: true});
  assert.deepEqual((await reader('board')).items.map(row => row.body), ['first']);
  await denied(reader('comment', {id: visible.id, body: 'not yet'}));
  await seed('users/a/friends/b', {status: 'accepted'});
  assert.deepEqual((await reader('board')).items.map(row => row.body), ['first', 'friends']);
  await seed('users/a/nchatSettings/account', {values: {boardPrivacy: 'nobody'}});
  await denied(reader('board'));
  await denied(reader('react', {id: visible.id, active: true}));
  await seed('users/a/nchatSettings/account', {values: {boardPrivacy: 'selected', selected: ['b']}});
  assert.equal((await reader('access')).boardPrivacy, true);
  await seed('users/b/blocks/a', {createdAt: 1});
  assert.equal((await reader('access')).boardPrivacy, false);
  await denied(reader('board'));
  await denied(readData(db, claims('b'), {path: `users/a/profileBoard/${visible.id}`}));
  assert.equal((await owner('board')).items.length, 3);
});

test('editing or unpinning does not reset reactions or expose a privatized post', async t => {
  const {owner, reader} = await setup(t);
  const entry = await owner('savePost', {...post, pinned: true});
  await reader('react', {id: entry.id, active: true});
  const updated = await owner('savePost', {...entry, ...post, privacy: 'private', body: 'edited'});
  assert.deepEqual((await reader('board')).items, []);
  await denied(reader('comments', {id: updated.id}));
  await assert.rejects(owner('savePost', {...entry, ...post}), {code: 'aborted'});
  const [saved] = (await owner('board')).items;
  assert.equal(saved.reactionCount, 1);
  assert.equal(saved.pinnedAt, 0);
  assert.equal(saved.body, 'edited');
});

test('reaction retries are idempotent, replies are scoped and post removal clears child data', async t => {
  const {owner, reader, command, db} = await setup(t);
  const first = await owner('savePost', post);
  const other = await owner('savePost', post);
  const {id} = first;
  await reader('react', {id, active: true});
  await reader('react', {id, active: true});
  const entry = (await reader('board')).items.find(row => row.id === id);
  assert.equal(entry.reactionCount, 1);
  assert.equal(entry.reacted, true);
  assert.equal((await owner('board')).items.find(row => row.id === id).reacted, false);
  const reply = await reader('comment', {id, body: 'thread'});
  await denied(owner('comment', {id: other.id, parent: reply.id, body: 'wrong post'}));
  await owner('comment', {id, parent: reply.id, body: 'answer'});
  await denied(command('c', 'deleteComment', {id, commentId: reply.id}));
  await denied(reader('deletePost', first));
  assert.ok((await reader('comments', {id})).items.some(row => row.parent === reply.id));
  await owner('deletePost', first);
  await denied(reader('comments', {id}));
  assert.equal((await db.doc(`users/a/profileBoard/${id}/comments/${reply.id}`).get()).exists, false);
  assert.equal((await db.doc(`users/a/profileBoard/${id}/reactions/b`).get()).exists, false);
});

test('moderation references the visible author once and never copies a private post body', async t => {
  const {owner, reader, db} = await setup(t);
  const entry = await owner('savePost', post);
  const comment = await reader('comment', {id: entry.id, body: 'response'});
  const report = {id: entry.id, reason: 'Spam', target: 'other'};
  await denied(owner('reportPost', report));
  await reader('reportPost', report);
  await reader('reportPost', report);
  await owner('reportComment', {...report, commentId: comment.id});
  const rows = (await db.collection('reports').get()).docs.map(d => d.data());
  assert.deepEqual(rows.map(r => r.target).sort(), ['a', 'b']);
  assert.ok(rows.every(r => !('body' in r) && r.profileId === 'a' && r.postId === entry.id));
  await owner('savePost', {...entry, ...post, privacy: 'private'});
  await denied(reader('reportPost', report));
});

test('wishlist enforces ownership, progress, versioning, duplicates and privacy changes', async t => {
  const {owner, reader} = await setup(t);
  await denied(reader('saveWish', wish));
  await invalid(owner('saveWish', {...wish, progress: 6}));
  await invalid(owner('saveWish', {...wish, shared: {...shared, type: 'music', url: 'http://example.test'}}));
  const first = await owner('saveWish', wish);
  await assert.rejects(owner('saveWish', wish), {code: 'already-exists'});
  assert.deepEqual((await reader('wishlist', {favorite: true})).items, []);
  const update = await owner('saveWish', {...first, ...wish, privacy: 'public', progress: 4});
  await assert.rejects(owner('saveWish', {...first, ...wish}), {code: 'aborted'});
  await assert.rejects(owner('deleteWish', first), {code: 'aborted'});
  const list = await reader('wishlist', {type: 'anime', collection: 'weekend', sort: 'title'});
  assert.equal(list.items[0].progress, 4);
  await owner('deleteWish', update);
  assert.deepEqual((await reader('wishlist')).items, []);
});

test('wishlist kind filters join both catalogs and Board only accepts canonical playlist references', async t => {
  const {owner, reader, seed} = await setup(t);
  const playlist = {...shared, type: 'music', ref: 'PL_fixture', source: 'youtube-playlist', url: 'https://www.youtube.com/playlist?list=PL_fixture'};
  await invalid(owner('savePost', {...post, shared: {...playlist, ref: 'different'}}));
  const track = {...playlist, source: 'youtube', ref: 'fixture_123', url: 'https://www.youtube.com/watch?v=fixture_123'};
  await invalid(owner('savePost', {...post, shared: {...track, ref: 'fixture_124'}}));
  await invalid(owner('savePost', {...post, shared: {...track, source: 'unknown'}}));
  await invalid(owner('savePost', {...post, shared: {...track, url: `${track.url}&list=unrelated`}}));
  await owner('savePost', {...post, shared: track});
  assert.deepEqual((await reader('board')).items[0].shared, track);
  await owner('savePost', {...post, shared: playlist});
  assert.deepEqual((await reader('board')).items[0].shared, playlist);
  await owner('saveWish', {...wish, shared: playlist, privacy: 'public'});
  await owner('saveWish', {...wish, privacy: 'public'});
  for (const source of ['manga', 'anime']) {
    await seed(`users/a/profileWishlist/${source.padEnd(20, '1')}`, {
      ...wish, shared: {...shared, source, type: 'nova'}, type: 'nova', privacy: 'public', updatedAt: 1,
    });
  }
  assert.equal((await reader('wishlist', {kind: 'anime'})).items.length, 2);
  assert.deepEqual((await reader('wishlist', {kind: 'manga'})).items.map(row => row.shared.source), ['manga']);
  assert.deepEqual((await reader('wishlist', {kind: 'youtube-playlist'})).items.map(row => row.shared), [playlist]);
});

test('cursor ties do not lose or repeat pinned items; malformed cursors are rejected', async t => {
  const {owner, reader} = await setup(t);
  const ids = new Set();
  for (let i = 0; i < 26; i++) ids.add((await owner('savePost', {...post, pinned: i % 2 === 0, body: String(i)})).id);
  const page = await reader('board');
  assert.ok(page.next);
  const tail = await reader('board', {after: page.next});
  assert.equal(tail.next, null);
  const rows = page.items.concat(tail.items);
  assert.ok(rows.slice(0, 13).every(row => row.pinned));
  assert.equal(rows.length, ids.size);
  assert.deepEqual(new Set(rows.map(row => row.id)), ids);
  await invalid(reader('board', {after: [0, 0, 'bad']}));
});

test('live activity requires explicit owner opt-in and cannot inject other profile fields', async t => {
  const {owner, reader, db} = await setup(t);
  const activity = {kind: 'watching', title: 'River'};
  await denied(owner('activity', activity));
  await db.doc('users/a').update({shareActivity: true});
  await denied(reader('activity', activity));
  await invalid(owner('activity', {...activity, kind: 'role'}));
  await owner('activity', activity);
  const data = (await db.doc('users/a').get()).data();
  assert.equal(data.liveActivity.watching.title, activity.title);
  assert.ok(data.liveActivity.watching.until > Date.now());
  await owner('activity', {...activity, title: ''});
  assert.deepEqual((await db.doc('users/a').get()).data().liveActivity, {});
});

test('mutual friends never return a one-sided contact or unprojected profile metadata', async t => {
  const {db, seed, reader} = await setup(t);
  for (const path of ['a/friends/c', 'b/friends/c', 'b/friends/d', 'c/friends/a']) {
    await seed(`users/${path}`, {status: 'accepted'});
  }
  await seed('users/a/nchatSettings/account', {values: {boardPrivacy: 'mutual'}});
  assert.deepEqual((await reader('mutual')).items, []);
  await denied(reader('board'));
  await seed('users/c/friends/b', {status: 'accepted'});
  assert.deepEqual((await reader('mutual')).items, ['c']);
  assert.deepEqual((await reader('board')).items, []);
  await seed('users/c/blocks/a', {});
  assert.deepEqual((await reader('mutual')).items, []);
  await denied(reader('board'));
  await db.doc('users/c/blocks/a').delete();
  await db.doc('users/c').delete();
  assert.deepEqual((await reader('mutual')).items, []);
  await denied(reader('board'));
  await seed('users/a/nchatSettings/account', {values: {friendsPrivacy: 'nobody'}});
  await denied(reader('mutual'));
});
