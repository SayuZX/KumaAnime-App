'use strict';

const {createRequire} = require('node:module');
const {resolve} = require('node:path');
const {isDeepStrictEqual} = require('node:util');
const sdk = createRequire(resolve(__dirname, '../functions/package.json'));
const {allow, bool, canChat, exact, fail, FieldValue, https, identity, integer, map, only, pick, Timestamp,
  session, text, uidKey, valid} = require('./nova-access-common.cjs');
const {accessPolicy, mutualContacts} = require('../functions/lib/src/nchat/privacy.js');
const {createReport, sourceFor} = require('../functions/lib/src/nchat/reporting.js');
const {attachmentBlocked, standingBlocks} = require('../functions/lib/src/nchat/standing.js');
const {mayAccess, profileAccess} = require('./nchat-privacy.cjs');
const {editTrackedWish, trackedWishId, validateStatus} = require('./content_engine/tracking.cjs');
const {collectTrack, collectCinema, prepareReaction} = require('./progression-activity.cjs');
const {kinds, parseInput, safeUrl} = require('./content_engine/core/catalog.cjs');
const {decorationRequest, decorationPolicy} = require('../functions/lib/src/avatarDecorations/policy.js');

// Profile and private/public cosmetic choices share one Nova transaction. An
// expired grant must reject the rename, uploads' references and all other slots.
async function applySelections(ctx, selections) {
  valid(only(selections, ['avatar', 'effect', 'nameplate']) && Object.keys(selections).length);
  const {db, tx, uid} = ctx;
  const config = await ctx.data('app_config/avatar_decorations') ?? {};
  const policy = decorationPolicy(config, await ctx.profile(), await ctx.data(`entitlements/${uid}`),
    config.membershipSource === 'nova-api' ? await ctx.data(`billing_avatar_memberships/${uid}`) : undefined, Date.now());
  const choice = db.doc(`avatar_decoration_choices/${uid}`);
  const visible = db.doc(`avatar_decorations/${uid}`);
  const original = await ctx.data(choice.path);
  const publication = await ctx.data(visible.path);
  let saved = original;
  let current = publication;
  for (const [slot, id] of Object.entries(selections)) {
    const request = decorationRequest({slot, id});
    valid(request && request.id === id);
    const result = policy.project(saved, current, request, Timestamp.fromMillis);
    if (result.error === 'decoration_locked') fail('permission-denied', result.error);
    valid(!result.error);
    saved = result.choice ?? saved;
    current = result.visible ?? current;
  }
  if (saved !== original) tx.set(choice, saved);
  if (current !== publication) tx.set(visible, current);
}

const pageSize = 24;
const maxReplies = 300;
const reactionLimit = 1000;
const visibility = ['public', 'friends', 'private'];
const types = ['anime', 'movie', 'series', 'music', 'nova'];
const readers = new Set(['access', 'board', 'wishlist', 'comments', 'mutual']);
const itemKeys = ['type', 'ref', 'title', 'source', 'poster', 'url'];
const token = value => typeof value === 'string' && /^[a-zA-Z0-9]{20}$/.test(value);

function content(value) {
  valid(exact(value, itemKeys) && types.includes(value.type) && text(value.title, 512) && value.title.trim() &&
    text(value.source, 40) && text(value.ref, value.type === 'nova' ? 512 : 384) && value.ref && (!value.poster || https(value.poster, 2048)) &&
    typeof value.poster === 'string');
  if (value.type === 'nova') {
    valid(kinds.has(value.source) && value.url === '' && (!value.poster || safeUrl(value.poster)));
    parseInput({action: 'detail', id: value.ref});
  } else if (value.type === 'music') {
    if (value.source === 'youtube-playlist') {
      valid(/^[a-zA-Z0-9_-]{1,128}$/.test(value.ref) && value.url === `https://www.youtube.com/playlist?list=${value.ref}`);
    } else {
      valid(value.source === 'youtube' && /^[a-zA-Z0-9_-]{11}$/.test(value.ref) &&
        value.url === `https://www.youtube.com/watch?v=${value.ref}`);
    }
  } else {
    valid(value.url === '' && (value.type === 'anime' ? /^[1-9][0-9]{0,9}$/.test(value.ref) :
      /^[\w.:-]+$/.test(value.ref) && !value.ref.includes('..')));
  }
  return value;
}

function post(data) {
  const {body, media, shared, privacy, pinned} = data;
  valid(text(body, 3000) && (body.trim() || media || shared) && visibility.includes(privacy) && bool(pinned));
  if (media !== null) {
    valid(exact(media, ['kind', 'url']) && ['image', 'video'].includes(media.kind) && https(media.url, 2048));
    const host = new URL(media.url).hostname;
    valid(['ucarecdn.com', 'res.cloudinary.com', 'drive.google.com', 'drive.usercontent.google.com',
      'lh3.googleusercontent.com'].includes(host) || host.endsWith('.ucarecdn.com'));
  }
  return {body: body.trim(), media, shared: shared === null ? null : content(shared), privacy, pinned};
}

function wish(data) {
  const {shared, collection, privacy, progress, total, favorite} = data;
  valid(text(collection, 48) && visibility.includes(privacy) && bool(favorite) &&
    integer(total, 0, 100000) && integer(progress, 0, total || 100000));
  return {shared: content(shared), collection: collection.trim(), privacy, progress, total, favorite};
}

function cursor(data, order) {
  const after = data.after;
  if (after === undefined) return null;
  valid(Array.isArray(after) && after.length === order.length && token(after.at(-1)));
  for (const [i, field] of order.entries()) {
    if (field === '__name__') continue;
    valid(field === 'nameKey' ? text(after[i], 1024) : integer(after[i], 0, Number.MAX_SAFE_INTEGER));
  }
  return after;
}

async function page(ctx, query, order, direction = 'desc') {
  const after = cursor(ctx.input, order);
  for (const key of order) query = query.orderBy(key, direction);
  if (after) query = query.startAfter(...after);
  const {docs} = await ctx.tx.get(query.limit(pageSize + 1));
  const last = docs[pageSize - 1];
  const next = docs.length > pageSize ? order.map(key => key === '__name__' ? last.id : last.get(key)) : null;
  return {docs: docs.slice(0, pageSize), next};
}

async function mutual(ctx) {
  const {db, tx, uid, target, input} = ctx;
  allow(uid !== target && await ctx.can('friendsPrivacy'));
  let mine = db.collection(`users/${uid}/friends`).where('status', '==', 'accepted').orderBy('__name__');
  if (input.after !== undefined) {
    valid(uidKey(input.after));
    mine = mine.startAfter(input.after);
  }
  const {docs} = await tx.get(mine.select().limit(pageSize + 1));
  const page = docs.slice(0, pageSize).filter(doc => uidKey(doc.id));
  const shared = await mutualContacts(tx, db, target, uid, page);
  return {items: shared.map(doc => doc.id), next: docs.length > pageSize ? docs[pageSize - 1].id : null};
}

async function feed(ctx, wishes) {
  const {input, tx, uid, self, friends} = ctx;
  let query = wishes ? ctx.wishes : ctx.posts;
  if (!self) query = query.where('privacy', 'in', friends ? ['public', 'friends'] : ['public']);
  if (wishes) {
    valid(input.sort === undefined || ['recent', 'title', 'oldest', 'titleDesc'].includes(input.sort));
    valid(input.favorite === undefined || bool(input.favorite));
    if (input.type !== undefined) {
      valid(types.includes(input.type));
      query = query.where('type', '==', input.type);
    }
    if (input.kind !== undefined) {
      valid(input.type === undefined && (types.includes(input.kind) || kinds.has(input.kind) || input.kind === 'youtube-playlist'));
      if (input.kind === 'nova' || input.kind === 'music') query = query.where('type', '==', input.kind);
      else if (input.kind === 'youtube-playlist') query = query.where('type', '==', 'music').where('shared.source', '==', input.kind);
      else if (!types.includes(input.kind)) query = query.where('type', '==', 'nova').where('shared.source', '==', input.kind);
      else query = query.where('type', 'in', [input.kind, 'nova']);
    }
    if (input.favorite === true) query = query.where('favorite', '==', true);
    if (input.collection !== undefined) {
      valid(text(input.collection, 48));
      query = query.where('collection', '==', input.collection);
    }
  }
  const alphabetical = wishes && (input.sort === 'title' || input.sort === 'titleDesc');
  const ascending = wishes && (input.sort === 'title' || input.sort === 'oldest');
  const order = wishes ? [alphabetical ? 'nameKey' : 'updatedAt', '__name__'] : ['pinnedAt', 'createdAt', '__name__'];
  const {docs, next} = await page(ctx, query, order, ascending ? 'asc' : 'desc');
  const items = [];
  for (const doc of docs) {
    const data = doc.data();
    if (wishes) {
      if (data.type === 'nova' && input.kind && input.kind !== 'nova' && data.shared.source !== input.kind) continue;
      items.push({id: doc.id, ...pick(data, ['shared', 'collection', 'privacy', 'progress', 'total', 'favorite', 'version', 'watchStatus'])});
    } else {
      const viewer = await tx.get(doc.ref.collection('reactions').doc(uid));
      items.push({id: doc.id, ...pick(data, ['body', 'shared', 'media', 'privacy', 'pinned', 'pinnedAt',
        'createdAt', 'updatedAt', 'version', 'reactionCount', 'commentCount']), reacted: viewer.exists});
    }
  }
  return {items, next};
}

async function save(ctx, wishes) {
  allow(ctx.self);
  const {tx, input} = ctx;
  const data = wishes ? wish(input) : post(input);
  const collection = wishes ? ctx.wishes : ctx.posts;
  const editing = input.id !== undefined;
  valid(!editing || token(input.id) && integer(input.version, 1, Number.MAX_SAFE_INTEGER));
  const draft = wishes ? input.clientWishId : input.clientPostId;
  valid(draft === undefined || (!editing && token(draft)));
  const tracked = wishes && data.shared.type === 'nova';
  const id = editing ? input.id : tracked ? trackedWishId(data.shared.ref) : draft;
  const ref = id ? collection.doc(id) : collection.doc();
  const before = id ? (await tx.get(ref)).data() : null;
  if (wishes) {
    const status = input.watchStatus === undefined ? before?.watchStatus ?? '' : input.watchStatus;
    if (data.shared.type === 'music') valid(status === '');
    else validateStatus(tracked ? data.shared.source : data.shared.type, status);
    data.watchStatus = status;
  }
  // Tracked wishes have canonical IDs. Only a matching draft, not a second
  // attempt to add the same catalog item, can replay a lost acknowledgement.
  const retry = editing || (draft && (!tracked || before?.clientWishId === draft));
  if (retry && before && before.version === (editing ? input.version + 1 : 1) &&
      isDeepStrictEqual(pick(before, Object.keys(data)), data)) {
    return {id: ref.id, version: before.version};
  }
  if (editing && (!before || input.version !== before.version)) fail('aborted', 'item_changed');
  if (!editing && before) {
    if (wishes) fail('already-exists', 'item_exists');
    fail('aborted', 'item_changed');
  }
  const now = Date.now();
  const patch = {...data, updatedAt: now, version: (before?.version ?? 0) + 1};
  if (wishes) {
    const {type, source, ref: key, title} = data.shared;
    const duplicateKey = JSON.stringify([type, source, key]);
    if (editing && (tracked || before.type === 'nova')) {
      valid(tracked && before.type === 'nova' && before.duplicateKey === duplicateKey &&
        isDeepStrictEqual(before.shared, data.shared));
    }
    const duplicates = await tx.get(collection.where('duplicateKey', '==', duplicateKey).limit(1));
    if (duplicates.docs.some(item => item.id !== ref.id)) fail('already-exists', 'item_exists');
    if (type === 'music' && !editing) await collectTrack(ctx, data.shared, now);
    if (tracked && (!before || before.favorite !== data.favorite || before.watchStatus !== data.watchStatus)) {
      await editTrackedWish(ctx, before, data);
    }
    if (type !== 'music') await collectCinema(ctx, data.shared, data.collection, now);
    Object.assign(patch, {type, nameKey: title.toLowerCase(), duplicateKey});
    if (tracked && draft) patch.clientWishId = draft;
  } else {
    patch.pinnedAt = data.pinned ? before?.pinnedAt || now : 0;
    if (!editing) Object.assign(patch, {reactionCount: 0, commentCount: 0});
  }
  if (editing) tx.update(ref, patch);
  else tx.create(ref, {...patch, createdAt: now});
  return {id: ref.id, version: patch.version};
}

async function interact(ctx, wishes) {
  const {input, tx, uid, self, friends} = ctx;
  valid(token(input.id));
  const ref = (wishes ? ctx.wishes : ctx.posts).doc(input.id);
  const item = (await tx.get(ref)).data();
  allow(item && (self || item.privacy === 'public' || (item.privacy === 'friends' && friends)));
  const comments = ref.collection('comments');
  switch (input.action) {
    case 'deleteWish': case 'deletePost': {
      allow(self);
      if (item.version !== input.version) fail('aborted', 'item_changed');
      if (wishes && item.type === 'nova') await editTrackedWish(ctx, item, null);
      if (!wishes) {
        for (const children of [comments, ref.collection('reactions')]) {
          for (const child of (await tx.get(children.select())).docs) tx.delete(child.ref);
        }
      }
      tx.delete(ref);
      return {ok: true};
    }
    case 'reportPost': case 'reportComment': {
      const comment = input.action === 'reportComment';
      valid(text(input.reason, 500) && input.reason.trim());
      let target = ctx.target;
      let reported = item;
      if (comment) {
        valid(token(input.commentId));
        reported = (await tx.get(comments.doc(input.commentId))).data();
        const author = reported?.uid;
        allow(uidKey(author) && !(await ctx.data(`users/${uid}/blocks/${author}`)) &&
          !(await ctx.data(`users/${author}/blocks/${uid}`)));
        target = author;
      }
      allow(target !== uid && !item.deletedAt && !item.deleted && !reported.deletedAt && !reported.deleted &&
        (!item.uid || item.uid === ctx.target));
      ctx.charge('report', 8);
      const reports = ctx.db.collection('reports');
      const duplicate = await tx.get(reports.where('reporterId', '==', uid).where('postId', '==', input.id)
        .where('profileId', '==', ctx.target).where('commentId', '==', comment ? input.commentId : '').limit(1));
      if (!duplicate.docs.length) createReport(tx, ctx.db, uid, input.reason.trim(), {
        profileId: ctx.target, postId: input.id, commentId: comment ? input.commentId : '', target,
        source: sourceFor(comment ? 'profile_comment' : 'profile_post', reported, {postId: input.id}),
      });
      return {ok: true};
    }
    case 'react': {
      valid(bool(input.active));
      const reaction = ref.collection('reactions').doc(uid);
      const exists = (await tx.get(reaction)).exists;
      if (exists !== input.active) {
        if (exists) tx.delete(reaction);
        else {
          if (item.reactionCount >= reactionLimit) fail('resource-exhausted', 'reaction_limit');
          const now = Date.now();
          const award = await prepareReaction(tx, uid, ctx.target, ref.path, now, ctx.db);
          award();
          tx.create(reaction, {createdAt: now});
        }
        tx.update(ref, {reactionCount: item.reactionCount + (exists ? -1 : 1)});
      }
      return {ok: true};
    }
    case 'comments': {
      const {docs, next} = await page(ctx, comments, ['createdAt', '__name__'], 'asc');
      const items = [];
      for (const doc of docs) {
        const data = doc.data();
        if (data.uid !== uid && (await ctx.data(`users/${uid}/blocks/${data.uid}`) ||
          await ctx.data(`users/${data.uid}/blocks/${uid}`))) continue;
        items.push({id: doc.id, ...pick(data, ['uid', 'body', 'parent', 'createdAt'])});
      }
      return {items, next};
    }
    case 'comment': {
      valid(text(input.body, 1000) && input.body.trim());
      const parent = input.parent ?? '';
      const draft = input.clientCommentId;
      valid(draft === undefined || token(draft));
      const comment = draft ? comments.doc(draft) : comments.doc();
      if (draft) {
        const previous = (await tx.get(comment)).data();
        if (previous) {
          if (previous.uid !== uid || previous.parent !== parent || previous.body !== input.body.trim()) {
            fail('aborted', 'item_changed');
          }
          return {id: comment.id};
        }
      }
      if (item.commentCount >= maxReplies) fail('resource-exhausted', 'comment_limit');
      if (parent !== '') {
        valid(token(parent));
        const original = (await tx.get(comments.doc(parent))).data();
        allow(original && (original.uid === uid || (!(await ctx.data(`users/${original.uid}/blocks/${uid}`)) &&
          !(await ctx.data(`users/${uid}/blocks/${original.uid}`)))));
      }
      tx.create(comment, {uid, body: input.body.trim(), parent, createdAt: Date.now()});
      tx.update(ref, {commentCount: item.commentCount + 1});
      return {id: comment.id};
    }
    case 'deleteComment': {
      valid(token(input.commentId));
      const comment = comments.doc(input.commentId);
      const data = (await tx.get(comment)).data();
      allow(data && (self || data.uid === uid));
      tx.delete(comment);
      tx.update(ref, {commentCount: item.commentCount - 1});
      return {ok: true};
    }
    default: fail('invalid-argument', 'unknown_action');
  }
}

async function activity(ctx, profile) {
  const {input, tx, user} = ctx;
  allow(ctx.self);
  valid(['watching', 'reading', 'listening', 'world'].includes(input.kind) && text(input.title, 256));
  const liveActivity = map(profile.liveActivity) ? {...profile.liveActivity} : {};
  const title = input.title.trim();
  if (title) {
    allow(profile.shareActivity === true);
    await ctx.requireFeature('profile');
    liveActivity[input.kind] = {title, until: Date.now() + 100000};
  } else delete liveActivity[input.kind];
  ctx.charge('profileActivity', 60);
  await ctx.applyRates();
  tx.update(user, {liveActivity});
  return {};
}

async function runProfile(db, claims, input) {
  const uid = identity(claims);
  valid(map(input) && uidKey(input.uid) && text(input.action, 32));
  allow(input.owner === uid);
  const {uid: target, action} = input;
  const self = uid === target;
  return db.runTransaction(async tx => {
    const ctx = await session(db, tx, claims);
    allow(await ctx.chat());
    const user = db.doc(`users/${target}`);
    const profile = await ctx.data(user.path);
    allow(canChat(profile) && !profile.deletedAt);
    const can = key => self || mayAccess(tx, db, target, uid, key);
    const blocked = !self && (await ctx.data(`users/${uid}/blocks/${target}`) || await ctx.data(`users/${target}/blocks/${uid}`));
    if (action === 'access') {
      return profileAccess(await accessPolicy(tx, db, target, uid));
    }
    allow(!blocked);
    Object.assign(ctx, {input, target, self, can, user, posts: user.collection('profileBoard'), wishes: user.collection('profileWishlist')});
    if (action === 'mutual') return mutual(ctx);
    if (action === 'activity') return activity(ctx, profile);
    const wishes = ['wishlist', 'saveWish', 'deleteWish'].includes(action);
    allow(await can(wishes ? 'wishlistPrivacy' : 'boardPrivacy'));
    ctx.friends = !self && (await ctx.data(`users/${target}/friends/${uid}`))?.status === 'accepted';
    if (action === 'board' || action === 'wishlist') return feed(ctx, wishes);
    if (action === 'comments') return interact(ctx, false);
    if (action === 'savePost') {
      await ctx.requireFeature('board');
      const author = await ctx.profile();
      if (input.media || input.shared) {
        await ctx.requireFeature('media');
        if (input.media) allow(!attachmentBlocked(author, {kind: input.media.kind, mediaUrl: input.media.url}));
        if (input.shared?.poster) await ctx.requireFeature('images');
      } else if (standingBlocks(author, 'spaces')) {
        // Legacy at-risk accounts could not post text. A standalone chat timeout is not a Board restriction.
        await ctx.requireFeature('messages');
      }
    } else if (action === 'comment' || action === 'react') await ctx.requireFeature('messages');
    ctx.charge('socialProfile', 45);
    const result = action === 'saveWish' || action === 'savePost' ? await save(ctx, wishes) : await interact(ctx, wishes);
    await ctx.applyRates();
    if (action !== 'reportPost' && action !== 'reportComment') tx.update(user, {socialRevision: FieldValue.serverTimestamp()});
    return result;
  }, {readOnly: readers.has(action)});
}

const socialProfile = {
  isRead: action => readers.has(action),
  run: request => runProfile(sdk('./lib/src/core/firebase.js').db, request.auth.token, request.data),
};
module.exports = {socialProfile, runProfile, applySelections};
