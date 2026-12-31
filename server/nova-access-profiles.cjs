'use strict';

const {FieldValue, Timestamp, fail, allow, valid, list, map, text, integer, member, empty, bool, only, exact, pick, https,
  serverTime, uidKey, roleOf, canChat, segment} = require('./nova-access-common.cjs');

const {registerDevice} = require('./nchat-notifications.cjs');
const {validPack} = require('./sticker-pack.cjs');

const publicFields = [
  'uid', 'username', 'nickname', 'displayName', 'anonymous', 'role', 'roles', 'edition', 'verified', 'badge', 'badges',
  'avatar', 'avatarUrl', 'photoURL', 'avatarFrameId', 'avatarDecorationId', 'banner', 'bannerUrl', 'bannerSeed', 'bio', 'aboutMe',
  'country', 'countryCode', 'pronouns', 'themeId', 'serverTag', 'legacyUsername', 'nameplate', 'nameplateId',
  'nameplateValidUntil', 'usernameEffectId', 'fontStyle', 'displayNameStyle', 'accentColor', 'effect', 'frame',
  'clanId', 'clanTag', 'clanRole', 'level', 'xp', 'createdAt', 'episodesWatched', 'mutualServers',
  'nchatJoinedAt', 'joinedAt', 'showStatus', 'showSocialLinks', 'socialRevision',
];
const effectFields = ['seconds', 'intensity', 'parallax', 'reducedMotion', 'keepFrame'];
const styleFields = ['color', 'effectType', 'font'];
const connectionFields = ['type', 'label', 'url', 'verified'];
const publicConnectionFields = [...connectionFields, 'platform', 'handle'];
const preferences = ['presence', 'showLastSeen', 'sendReadReceipts', 'showOnline', 'messagePreview'];

function hasSubscription(data) {
  return data?.subscriptionLifetime === true ||
    (data?.subscriptionActiveUntil instanceof Timestamp && data.subscriptionActiveUntil.toMillis() > Date.now());
}

function publicProfile(data, permits) {
  const result = pick(data, publicFields);
  if (permits('achievementPrivacy') && hasSubscription(data)) {
    Object.assign(result, pick(data, ['subscriberRole', 'subscriptionBadgeIds']), {subscriptionActive: true});
  }
  if (map(data.profileEffect)) result.profileEffect = pick(data.profileEffect, effectFields);
  if (map(data.usernameEffect)) result.usernameEffect = pick(data.usernameEffect, styleFields);
  if (typeof data.status === 'string' && /^(?:un)?verified$/i.test(data.status)) result.status = data.status;
  if (data.showStatus !== false && typeof data.customStatus === 'string') result.customStatus = data.customStatus;
  if (data.showSocialLinks !== false) {
    if (Array.isArray(data.socialLinks)) result.socialLinks = data.socialLinks.filter(link => https(link, 256)).slice(0, 3);
    if (Array.isArray(data.connections)) result.connections = data.connections.filter(map).map(c => pick(c, publicConnectionFields));
  }
  const prefs = data.nchatPrefs;
  if (prefs?.presence !== 'offline') {
    const online = prefs?.showOnline !== false;
    const seen = prefs?.showLastSeen ?? online;
    if (seen && permits('lastSeenPrivacy') && data.lastSeen instanceof Timestamp) result.lastSeen = data.lastSeen;
    if (online && permits('onlinePrivacy')) {
      const expires = data.lastSeen instanceof Timestamp ? data.lastSeen.toMillis() + 100000 : 0;
      result.online = data.online === true && expires > Date.now();
      if (prefs?.presence) result.nchatPrefs = {presence: prefs.presence};
      // A precise deadline also discloses the last heartbeat. Publish only a
      // short coarse lease when online is shared but last seen is hidden.
      if (result.online && !result.lastSeen) result.onlineUntil = Timestamp.fromMillis(Math.ceil(expires / 30000) * 30000);
    }
  }
  return result;
}

// Match the normalized registration and impersonation rules used by UsernamePolicy.
const roots = ('kumanime kumaanime kuma nchat official officialnchat officialkumanime admin administrator moderator mod staff ' +
  'support helpdesk team system root owner founder developer dev verified security billing payment noreply nobody null undefined me you everyone here bot').split(' ');
const prefixes = 'kumanime kumaanime nchat official admin moderator support staff'.split(' ');
const blocked = ('anjing bangsat bajingan kontol memek ngentot pepek jancok jancuk asu babi tolol goblok pantek pukimak ' +
  'fuck shit bitch cunt dick pussy nigger nigga faggot rape nazi hitler pedo pedophile porn sex xxx whore slut retard').split(' ');
const substitutions = {0: 'o', 1: 'i', 3: 'e', 4: 'a', 5: 's', 6: 'g', 7: 't', 8: 'b', 9: 'g'};
function newHandle(value) {
  if (typeof value !== 'string' || !/^[a-z0-9._]{3,20}$/.test(value)) return false;
  const flat = value.replace(/[013-9]/g, key => substitutions[key]).replace(/[^a-z]/g, '');
  return !roots.some(root => root === flat || (root.length >= 5 && flat.includes(root) && flat.length <= root.length + 4)) &&
    !prefixes.some(prefix => flat.startsWith(prefix) && flat.length <= prefix.length + 6) && !blocked.some(word => flat.includes(word));
}
const handleOf = profile => typeof profile?.username === 'string' ? profile.username.toLowerCase() : '';

async function reserve(ctx, write) {
  const {uid, tx} = ctx;
  const {op, before, data, keys: [, handle]} = write;
  const current = handleOf(await ctx.profile());
  const profile = ctx.writes.get(`users/${uid}`);
  const next = profile?.data?.username ?? current;
  if (op === 'delete') {
    allow(before?.uid === uid && next !== handle);
    return;
  }
  allow(op === 'set' && !before && newHandle(handle) && exact(data, ['uid', 'username', 'createdAt']) &&
    data.uid === uid && data.username === handle);
  await ctx.requireFeature('profile');
  ctx.charge('usernameClaims', 5, 3600000);
  if ((await tx.usersByHandle(handle)).some(d => d.id !== uid)) fail('already-exists', 'username_taken');
  // Registration reserves a name before linking Firebase credentials. Restrict each
  // user to one inactive reservation, plus their live (possibly legacy) handle.
  if (next !== handle) {
    const mine = await tx.get(ctx.db.collection('usernames').where('uid', '==', uid).limit(2));
    allow(!ctx.pendingHandle && mine.docs.every(doc => doc.id === current || ctx.writes.get(doc.ref.path)?.op === 'delete'));
    ctx.pendingHandle = handle;
  }
  data.createdAt = serverTime(data.createdAt);
}

async function loginEmail(ctx, value) {
  valid(text(value, 128));
  const handle = value.trim().toLowerCase().replace(/[\s\u200b-\u200f\u2060\ufeff\u00ad\u180e]/gu, '');
  valid(segment(handle) && /^[a-z0-9._-]{1,64}$/.test(handle));
  ctx.charge('usernameLogin', 5);
  ctx.charge('usernameLoginHourly', 20, 3600000);
  let profile;
  if (ctx.provider !== 'anonymous') {
    profile = await ctx.profile();
    allow(ctx.registered && handleOf(profile) === handle);
  } else {
    const claim = await ctx.data(`usernames/${handle}`);
    if (uidKey(claim?.uid)) {
      const indexed = await ctx.data(`users/${claim.uid}`);
      if (handleOf(indexed) === handle) profile = indexed;
    }
    if (!profile) {
      const matches = await ctx.tx.usersByHandle(handle);
      if (matches.length === 1) profile = matches[0].data();
    }
  }
  await ctx.applyRates();
  const email = profile?.email;
  return {email: profile?.anonymous !== true && typeof email === 'string' && email.trim() ? email.trim() : null};
}

function links(value) {
  if (!list(value, 3)) return false;
  const seen = new Set();
  for (const link of value) {
    if (!https(link, 256) || link.length > 256 || /[\x7f\u2066-\u2069]/u.test(link) ||
        !/^https:\/\/(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]{2,63}(?:[/?#]|$)/i.test(link)) return false;
    const normalized = new URL(link).href;
    if (seen.has(normalized)) return false;
    seen.add(normalized);
  }
  return true;
}
const pic = value => text(value, 2048);
const legacyFields = {
  avatar: pic, avatarUrl: pic, photoURL: pic, bannerUrl: pic, bio: v => text(v, 500), countryCode: v => text(v, 8),
  displayName: v => text(v, 24), nickname: v => text(v, 24), pronouns: v => text(v, 20), themeId: Number.isSafeInteger,
};
const editable = {
  ...legacyFields, socialLinks: links, customStatus: v => text(v, 120), showStatus: bool, showSocialLinks: bool,
  online: bool, legacyUsername: bool, shareActivity: bool,
  bannerSeed: v => integer(v, 0, 0x7fffffff),
  profileEffect: v => exact(v, effectFields) && integer(v.seconds, 1, 6) && Number.isFinite(v.intensity) &&
    v.intensity >= 0 && v.intensity <= 1 && bool(v.parallax) && bool(v.reducedMotion) && bool(v.keepFrame),
  usernameEffect: v => exact(v, styleFields) && (v.color === null || integer(v.color, 0, 0xffffffff)) && text(v.effectType, 64) && text(v.font, 64),
  nchatPrefs: v => only(v, preferences) && Object.entries(v).every(([key, value]) => key === 'presence' ?
    ['online', 'away', 'busy', 'offline'].includes(value) : bool(value)),
  connections: (v, old) => list(v, 20) && v.every(c => exact(c, connectionFields) && text(c.type, 48) && text(c.label, 128) &&
    (c.url === '' || https(c.url, 2048)) && (c.verified === false || (c.verified === true && Array.isArray(old?.connections) &&
      old.connections.some(previous => previous?.verified === true && c.type === (previous.type ?? previous.platform) &&
        c.label === (previous.label ?? previous.handle) && c.url === (previous.url ?? ''))))),
  chatPolicyVersion: v => v === 2,
  avatarDecorationId: (v, old) => !old?.avatarDecorationId && ['', 'none'].includes(v),
  avatarFrameId: (v, old) => ['', 'default', 'gold'].includes(v) || v === old?.avatarFrameId ||
    (['neon', 'sakura', 'ember'].includes(v) && member(old?.ownedCosmetics, v)),
  serverTag: (v, old) => ['', 'ruby', 'otaku'].includes(v) || v === old?.serverTag ||
    (['sensei', 'legend'].includes(v) && member(old?.ownedCosmetics, v)),
  usernameEffectId: (v, old) => ['', 'none'].includes(v) || v === old?.usernameEffectId,
};
const guestFields = ['uid', 'anonymous', 'role', 'edition', 'badge', 'badges', 'permissions', 'email', 'status', 'createdAt'];
const upgradeFields = ['anonymous', 'role', 'edition', 'badges', 'email', 'provider'];
const dateFields = ['updatedAt', 'lastActive', 'lastSeen', 'chatPolicyAcceptedAt', 'usernameChangedAt'];
const profileFields = [...Object.keys(editable), 'username', ...dateFields, 'nchatSetup', 'nchatSetupHandle', 'nchatSetupName'];
const profileEdits = new Set([...Object.keys(editable).filter(key => !['online', 'shareActivity', 'nchatPrefs', 'chatPolicyVersion'].includes(key)),
  'username', 'removeProfileConnections', 'profileSelections']);
const setupStages = ['linking', 'profile', 'privacy', 'restore', 'permissions', 'welcome', 'complete'];

// These fields are private to the account owner. A pre-link reservation must
// survive a process exit between Firebase link and the Nova member transaction.
async function setupTransition(ctx, before, data) {
  if (data.chatPolicyVersion === 2) allow(ctx.registered && canChat(before));
  if (Object.hasOwn(data, 'nchatSetupName')) {
    allow(data.nchatSetup === 'linking' && text(data.nchatSetupName, 24) && data.nchatSetupName.trim());
  }
  if (!Object.hasOwn(data, 'nchatSetup')) {
    allow(!Object.hasOwn(data, 'nchatSetupHandle'));
    // An older client accepting the policy after rollout isn't a legacy member.
    if (data.chatPolicyVersion === 2 && before?.chatPolicyVersion !== 2 && !before?.nchatSetup) {
      data.nchatSetup = 'profile';
    }
    return;
  }
  const next = data.nchatSetup;
  const current = before?.nchatSetup;
  allow(before && setupStages.includes(next));
  if (next === 'linking') {
    allow(!ctx.registered && before.anonymous === true && (!current || current === next) &&
      newHandle(data.nchatSetupHandle));
    return;
  }
  allow(ctx.registered && before.anonymous === false && !Object.hasOwn(data, 'nchatSetupHandle'));
  if (current === 'linking') {
    allow(ctx.claims.email_verified === true && before.email && ctx.claims.email === before.email);
    data.nchatSetupHandle = FieldValue.delete();
    if (before.nchatSetupName) data.nchatSetupName = FieldValue.delete();
  }
  allow(current ? next === current || setupStages[setupStages.indexOf(current) + 1] === next : next === 'profile');
  if (next !== 'profile') allow(canChat(before) && before.chatPolicyVersion === 2 && handleOf(before));
  if (next === 'restore') await require('./nchat-settings.cjs').assertSetupPrivacy(ctx);
}
const photos = ['photoURL', 'avatarUrl', 'avatar'];
const rankedFields = [...photos, 'displayName', 'nickname', 'username', 'avatarFrameId', 'countryCode'];

// Old clients write just one alias, while schema backfills may add empty
// aliases. Only an explicit edit of an existing value is a request to clear it.
function syncAliases(data, before, keys) {
  const changed = keys.find(key => Object.hasOwn(data, key) && data[key] !== before?.[key] &&
    (data[key] || before?.[key]));
  if (changed) for (const key of keys) data[key] = data[changed];
}

async function profileWrite(ctx, write) {
  const {uid} = ctx;
  const {data, before, op, merge, keys} = write;
  allow(keys[1] === uid && op !== 'delete');
  const creating = !before;
  const upgrading = before && data.anonymous === false;
  if (creating) {
    allow(op === 'set' && data.uid === uid && data.anonymous === true && data.role === 'guest' && data.edition === 'Guest' &&
      data.status === 'Unverified' && data.email === '' && data.username === '' && data.badge === '' &&
      empty(data.badges) && empty(data.permissions));
    data.createdAt = serverTime(data.createdAt);
    const legacy = await ctx.data(`social_users/${uid}`);
    if (legacy) {
      for (const [key, check] of Object.entries(legacyFields)) if (check(legacy[key])) data[key] = legacy[key];
    }
  } else {
    allow(op === 'update' || merge);
    if (Object.keys(data).some(key => profileEdits.has(key))) await ctx.requireFeature('profile');
    if (upgrading) {
      allow(ctx.registered && before.anonymous !== false && ['', 'guest', 'member'].includes(roleOf(before)) &&
        ['', 'Guest', 'Member'].includes(before.edition ?? '') && (before.status ?? 'Unverified') === 'Unverified' &&
        before.verified !== true && empty(before.permissions ?? []) && empty(before.badges ?? []) &&
        data.role === 'member' && data.edition === 'Member' && list(data.badges, 1) && data.badges[0] === 'MEMBER' &&
        typeof ctx.claims.email === 'string' && data.email === ctx.claims.email && data.provider === ctx.provider);
      if (before.nchatSetup === 'linking') {
        allow(before.nchatSetupHandle === data.username);
        await require('./registration.cjs').assertRegistrationProven(ctx);
      }
      await require('./nchat-settings.cjs').initializePrivacy(ctx, data, before);
    }
  }
  let retainedConnections;
  if (Object.hasOwn(data, 'removeProfileConnections')) {
    allow(!creating && !upgrading && ctx.registered && !Object.hasOwn(data, 'connections'));
    const removals = data.removeProfileConnections;
    valid(list(removals, 20) && removals.length && removals.every(row => exact(row, connectionFields) &&
      text(row.type, 48) && text(row.label, 128) && text(row.url, 2048) && bool(row.verified)));
    retainedConnections = [...(before.connections ?? [])];
    for (const row of removals) {
      const index = retainedConnections.findIndex(old => map(old) && (old.type ?? old.platform ?? '') === row.type &&
        (old.label ?? old.handle ?? '') === row.label && (old.url ?? '') === row.url && (old.verified === true) === row.verified);
      if (index === -1) fail('aborted', 'connection_changed');
      retainedConnections.splice(index, 1);
    }
    delete data.removeProfileConnections;
  }
  if (Object.hasOwn(data, 'activateChat')) {
    allow(ctx.registered && canChat(before) && before.anonymous === false && before.chatPolicyVersion === 2 &&
      handleOf(before) && ['profile', 'complete'].includes(before.nchatSetup) && ctx.writes.size === 1 &&
      exact(data, ['activateChat', 'nchatSetup']) && data.activateChat === true && data.nchatSetup === 'complete');
    await require('./nchat-settings.cjs').ensureActivationPrivacy(ctx, before);
    delete data.activateChat;
    data.updatedAt = FieldValue.serverTimestamp();
    return;
  }
  if (Object.hasOwn(data, 'profileSelections')) {
    allow(!creating && !upgrading && ctx.registered);
    await require('./social-profile.cjs').applySelections(ctx, data.profileSelections);
    delete data.profileSelections;
  }
  allow(only(data, creating ? [...guestFields, ...profileFields] : upgrading ? [...upgradeFields, ...profileFields] : profileFields));
  for (const [key, value] of Object.entries(data)) {
    if (Object.hasOwn(editable, key)) valid(editable[key](value, before));
    if (dateFields.includes(key)) data[key] = serverTime(value);
  }
  valid(('chatPolicyVersion' in data) === ('chatPolicyAcceptedAt' in data));
  await setupTransition(ctx, before, data);
  if (retainedConnections) data.connections = retainedConnections;
  if (data.shareActivity === false && before?.liveActivity) data.liveActivity = {};
  syncAliases(data, before, photos);
  syncAliases(data, before, ['displayName', 'nickname']);
  if (Object.hasOwn(data, 'bannerSeed') && data.bannerSeed !== 0) {
    valid(!data.bannerUrl);
    data.bannerUrl = '';
  } else if (Object.hasOwn(data, 'bannerUrl') && before?.bannerSeed) {
    data.bannerSeed = 0;
  }
  for (const [field, legacy] of [['bannerUrl', 'banner'], ['bio', 'aboutMe'], ['countryCode', 'country'], ['avatarFrameId', 'frame']]) {
    if (Object.hasOwn(data, field) && Object.hasOwn(before ?? {}, legacy)) data[legacy] = data[field];
  }
  const after = {...before, ...data};
  valid((after.showStatus !== false || !after.customStatus) && (after.showSocialLinks !== false || empty(after.socialLinks ?? [])));
  const previous = handleOf(before);
  const next = data.username;
  if (next !== undefined && next !== (before?.username ?? '')) {
    allow(ctx.registered && newHandle(next));
    const path = `usernames/${next}`;
    const pending = ctx.writes.get(path);
    const owner = pending ? pending.data?.uid : (await ctx.data(path))?.uid;
    allow(owner === uid);
    if (previous && previous !== next) {
      if (!upgrading && newHandle(previous) && segment(previous)) {
        const oldIndex = `usernames/${previous}`;
        if ((await ctx.data(oldIndex))?.uid === uid) allow(ctx.writes.get(oldIndex)?.op === 'delete');
      }
      const changed = before.usernameChangedAt;
      allow(data.usernameChangedAt && (changed == null || (typeof changed.toMillis === 'function' &&
        Date.now() > changed.toMillis() + 14 * 86400000)));
    }
  } else allow(!data.usernameChangedAt);
  if (before?.anonymous === false && rankedFields.some(key => Object.hasOwn(data, key) && data[key] !== before[key])) {
    ctx.tx.set(ctx.db.doc('nchat_meta/rank_user'), {updatedAt: FieldValue.serverTimestamp()});
  }
  if (Object.keys(data).some(k => k !== 'online' && k !== 'lastSeen' && k !== 'lastActive')) {
    data.updatedAt = FieldValue.serverTimestamp();
  }
}

async function writeStickerPack(ctx, {op, data, keys, before, merge}) {
  allow(ctx.registered && op !== 'update' && !merge);
  if (op === 'delete') return;
  await ctx.requireFeature('stickers');
  valid(exact(data, ['name', 'title', 'stickers', 'source', 'updatedAt']) &&
    data.source === 'telegram' && data.name === keys[3] && validPack(data));
  data.updatedAt = serverTime(data.updatedAt);
  ctx.charge('stickerUploads', 40);
  if (before || ctx.checkedStickerQuota) return;
  ctx.checkedStickerQuota = true;
  if (hasSubscription(await ctx.profile())) return;

  // Count net new packs once, including deletions in this transaction.
  const path = `users/${ctx.uid}/stickerPacks`;
  let delta = 0;
  for (const write of ctx.writes.values()) {
    if (!write.path.startsWith(`${path}/`)) continue;
    delta += Number(write.op !== 'delete') - Number(!!write.before);
  }
  if (delta <= 0) return;
  const existing = await ctx.tx.get(ctx.db.collection(path).select().limit(3));
  if (existing.docs.length + delta > 3) fail('failed-precondition', 'sticker_pack_limit');
}

async function userChild(ctx, write) {
  const {keys: [, owner, collection, id], op, before, data} = write;
  allow(owner === ctx.uid);
  switch (collection) {
    case 'private':
      allow(id === 'profile' && op !== 'delete' && only(data, ['socialLinks', 'customStatus', 'note']));
      if ('customStatus' in data || 'socialLinks' in data) await ctx.requireFeature('profile');
      valid((!('socialLinks' in data) || links(data.socialLinks)) && (!('customStatus' in data) || text(data.customStatus, 120)) &&
        (!('note' in data) || text(data.note, 300)));
      if (op === 'set') write.merge = true;
      break;
    case 'mutedChats':
      allow(op === 'delete' || (op === 'set' && exact(data, ['muted']) && data.muted === true));
      break;
    case 'notifications':
    case 'request_updates':
      allow(op === 'update' && before && exact(data, ['read']) && data.read === true);
      break;
    case 'devices':
      allow(uidKey(id) && op !== 'update');
      if (op === 'delete') return registerDevice(ctx, write);
      valid(exact(data, ['fcmToken', 'platform', 'locale', 'notificationsAllowed', 'updatedAt']) && text(data.fcmToken, 4096) &&
        data.fcmToken.length > 0 && !/\s/.test(data.fcmToken) && text(data.platform, 32) && text(data.locale, 64) && bool(data.notificationsAllowed));
      data.updatedAt = serverTime(data.updatedAt, true);
      ctx.charge('deviceRegistrations', 30);
      if (ctx.registered) ctx.notifications.push(write.path);
      return registerDevice(ctx, write);
    case 'stickerPacks':
      return writeStickerPack(ctx, write);
    default: allow(false);
  }
}

module.exports = {publicProfile, reserve, loginEmail, profileWrite, userChild};
