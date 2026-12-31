'use strict';

const {createRequire} = require('node:module');
const {resolve} = require('node:path');
const {createServer} = require('node:http');
const sdk = createRequire(resolve(__dirname, '../functions/package.json'));
const express = sdk('express');
const {HttpsError} = sdk('firebase-functions/v2/https');
const {auth, db} = sdk('./lib/src/core/firebase.js');
const {requireSignedIn} = sdk('./lib/src/core/guards.js');
const {nchatSpace} = sdk('./lib/src/nchat/callables.js');
const {nchatMessage} = sdk('./lib/src/nchat/messages.js');
const {nchatBoard} = sdk('./lib/src/nchat/board.js');
const {nchatGuild} = sdk('./lib/src/nchat/guild.js');
const {worldSync, worldPresence} = sdk('./lib/src/world/callables.js');
const {friendshipChange, friendshipDiscover} = sdk('./lib/src/friends/callables.js');
const {contentRequestChange} = sdk('./lib/src/requests/callables.js');
const {contentRequestComment} = sdk('./lib/src/requests/comments.js');
const {verifiedGetStatus, verifiedClaim, verifiedBotSeed, verifiedBotCommand, questGetState, questClaim} = sdk('./lib/src/quests/callables.js');
const {orbsUnlockCosmetic} = sdk('./lib/src/orbs/callables.js');
const {avatarDecorationAccess, avatarDecorationApply} = sdk('./lib/src/avatarDecorations/callables.js');
const {nchatClan} = require('./clan-api.cjs');
const {novaLeaderboard} = require('./leaderboard.cjs');
const {novaProgression, settleMilestones} = require('./progression.cjs');
const {socialProfile} = require('./social-profile.cjs');
const {nchatCallRoom} = require('./call-rooms.cjs');
const nchatLocation = require('./nchat-location.cjs').createLocations(db);
const {nchatSearch} = require('./nchat-search.cjs');
const {nchatStanding} = require('./nchat-standing.cjs');
const {standingBlocks} = sdk('./lib/src/nchat/standing.js');
const {nchatSecurity, bindSession, checkNChatSession, recoverAccountDeletions} = require('./nchat-security.cjs');
const {readData, commitData, lookupEmail} = require('./nova-access.cjs');
const {mountLive} = require('./nova-live.cjs');
const {mountMedia} = require('./media/index.cjs');
const {mountUpdates} = require('./updates.cjs');
const {mountIntegrations} = require('./nova-integrations.cjs');
const {mountStickerAssets} = require('./sticker-assets.cjs');
const {mountRegistration} = require('./registration.cjs');
const {mountRecovery} = require('./recovery.cjs');
const {mountGoogle} = require('./google-auth.cjs');
const novaContent = require('./content_engine/index.cjs').contentService(db);

const routes = {nchatSpace, nchatMessage, nchatLocation, nchatBoard, nchatGuild, nchatClan, worldSync, worldPresence,
  novaLeaderboard, novaProgression, socialProfile, nchatCallRoom, nchatSearch, nchatSecurity, novaContent,
  nchatStanding,
  friendshipChange, friendshipDiscover, contentRequestChange, contentRequestComment, verifiedGetStatus,
  verifiedClaim, verifiedBotSeed, verifiedBotCommand, questGetState, questClaim, orbsUnlockCosmetic,
  avatarDecorationAccess, avatarDecorationApply};
const status = new Map(Object.entries({
  'invalid-argument': 400, unauthenticated: 401, 'permission-denied': 403, 'not-found': 404,
  'already-exists': 409, aborted: 409, 'failed-precondition': 412, 'resource-exhausted': 429,
  'deadline-exceeded': 504, unavailable: 503, 'out-of-range': 400,
}));
const quotas = {watch: 400, connect: 30, lookup: 15, command: 360, write: 600, read: 1200, catalog: 120,
  registration: 20, registrationIp: 120, media: 600, mediaBody: 2400, mediaBegin: 30, mediaDiscovery: 60};

function failure(err) {
  if (err.type === 'entity.too.large') return {status: 413, error: {code: 'resource-exhausted', message: 'payload_too_large'}};
  if (err.status >= 400 && err.status < 500) return {status: 400, error: {code: 'invalid-argument', message: 'invalid_request'}};
  if (status.has(err.code)) {
    const error = {code: err.code, message: /^[a-z][a-z0-9_]{0,79}$/.test(err.message) ? err.message : 'request_rejected'};
    if (err instanceof HttpsError && err.details) error.details = err.details;
    return {status: status.get(err.code), error};
  }
  console.error('nova_request_failed', err.code ?? err.name, err.stack?.split('\n').find(line => /^\s+at /.test(line))?.trim());
  return {status: 500, error: {code: 'internal', message: 'backend_unavailable'}};
}

function gateway({mode}) {
  if (!['staged', 'active'].includes(mode) || typeof db.onChange !== 'function') throw new Error('invalid_nchat_config');
  const api = express();
  api.disable('x-powered-by');
  api.disable('etag');
  api.enable('case sensitive routing');
  api.enable('strict routing');
  const buckets = new Map();
  const sessions = new Map();
  const gc = setInterval(() => {
    const now = Date.now();
    for (const [key, bucket] of buckets) if (now >= bucket.until) buckets.delete(key);
    for (const [key, entry] of sessions) if (now >= entry.until) sessions.delete(key);
  }, 60_000).unref();
  function allow(uid, kind) {
    const now = Date.now();
    const key = `${kind}:${uid}`;
    let bucket = buckets.get(key);
    if (!bucket || now >= bucket.until) {
      bucket = {count: 0, until: now + 60_000};
      buckets.set(key, bucket);
    }
    return ++bucket.count <= quotas[kind];
  }
  async function verifyToken(req) {
    const header = req.headers.authorization;
    if (!header || header.length > 8200 || !header.startsWith('Bearer ')) throw new HttpsError('unauthenticated', 'sign_in_required');
    const token = header.slice(7);
    const claims = await auth.verifyIdToken(token).catch(() => { throw new HttpsError('unauthenticated', 'invalid_session'); });
    if (!claims.uid || claims.uid.includes('/') || !claims.firebase?.sign_in_provider) throw new HttpsError('unauthenticated', 'invalid_session');
    // Verify every signature, but share a bounded revocation check across
    // simultaneous reads from the same authenticated session.
    const now = Date.now();
    const cached = sessions.get(claims.uid);
    if (!cached || cached.until <= now || cached.authTime !== claims.auth_time) {
      const check = auth.verifyIdToken(token, true).then(() => true, err => {
        sessions.delete(claims.uid);
        if (['auth/id-token-revoked', 'auth/user-disabled', 'auth/user-not-found', 'auth/id-token-expired'].includes(err.code)) {
          throw new HttpsError('unauthenticated', 'invalid_session');
        }
        console.error('nova_account_check_failed', err.code ?? err.name);
        throw new HttpsError('unavailable', 'identity_unavailable');
      });
      sessions.set(claims.uid, {authTime: claims.auth_time, until: now + 60_000, check});
      await check;
    } else await cached.check;
    return claims;
  }
  async function authenticate(req) {
    const claims = await verifyToken(req);
    bindSession(claims, req.headers['x-nova-session']);
    await checkNChatSession(claims, req.headers.upgrade?.toLowerCase() === 'websocket' ? req.socket : null);
    return claims;
  }
  api.use((req, res, next) => {
    res.set('Cache-Control', 'no-store, private');
    res.set('X-Content-Type-Options', 'nosniff');
    next();
  });
  api.get('/health', (req, res) => res.json({ok: true, service: 'nova-nchat', mode, database: 'sqlite', protocol: 2}));
  // Billing forwards the Firebase credential, not an NChat installation proof.
  // Never accept a subject or an authorization decision from the request body.
  if (mode === 'active') api.post('/internal/watch', async (req, res) => {
    if (req.socket.remoteAddress !== '127.0.0.1' || Object.keys(req.headers).some(key =>
      key.startsWith('x-forwarded-') || key === 'forwarded' || key === 'x-real-ip')) {
      throw new HttpsError('permission-denied', 'not_allowed');
    }
    if (req.headers['transfer-encoding'] || Number(req.headers['content-length'] ?? 0) !== 0 || req.originalUrl !== '/internal/watch') {
      throw new HttpsError('invalid-argument', 'invalid_request');
    }
    const {uid, firebase} = await verifyToken(req);
    if (!await nchatStanding.canWatch(uid, firebase.sign_in_provider === 'anonymous')) {
      throw new HttpsError('permission-denied', 'standing_restricted');
    }
    res.json({uid, allowed: true});
  });
  if (mode === 'active') mountUpdates(api, authenticate);
  if (mode === 'active') mountStickerAssets(api);
  if (mode === 'active') mountIntegrations(api, {express, authenticate, allow, db});
  const identity = {express, authenticate, allow, db, auth};
  const stopRegistration = mode === 'active' ? mountRegistration(api, identity) : null;
  const stopRecovery = mode === 'active' ? mountRecovery(api, identity) : null;
  if (mode === 'active') mountGoogle(api, identity);
  const media = mountMedia({api, express, db, mode, authenticate, requireSignedIn, allow});
  const parse = express.json({limit: '128kb', inflate: false});
  const large = express.json({limit: '640kb', inflate: false});
  api.post('/v2/catalog', express.json({limit:'8kb',inflate:false}), async (req,res)=>{
    if(mode!=='active')throw new HttpsError('unavailable','rollout_pending');
    const source=req.socket.remoteAddress;
    const forwarded=req.headers['x-forwarded-for'];
    const caller=(source==='127.0.0.1'||source==='::1')&&forwarded?forwarded.split(',').at(-1).trim():source;
    if(!allow(caller,'catalog'))throw new HttpsError('resource-exhausted','too_many_requests');
    const controller=new AbortController();
    res.once('close',()=>{if(!res.writableEnded)controller.abort();});
    const result=await novaContent.read(req.body,controller.signal);
    if(!res.destroyed)res.json({result});
  });
  api.post('/v2/:name', (req, res, next) => {
    const name = req.params.name;
    if (name !== 'data' && !Object.hasOwn(routes, name)) return next('route');
    return (name === 'worldSync' || name === 'data' ? large : parse)(req, res, next);
  }, async (req, res) => {
    const data = req.body;
    if (!data || typeof data !== 'object' || Array.isArray(data)) throw new HttpsError('invalid-argument', 'invalid_request');
    const token = await authenticate(req);
    const {uid} = token;
    if (mode !== 'active') throw new HttpsError('unavailable', 'rollout_pending');
    const name = req.params.name;
    const kind = name === 'data'
      ? Object.hasOwn(data, 'writes') ? 'write' : Object.hasOwn(data, 'handle') ? 'lookup' : 'read'
      : name === 'socialProfile' && socialProfile.isRead(data.action) ? 'read' : 'command';
    if (!allow(uid, kind)) throw new HttpsError('resource-exhausted', 'too_many_requests');
    let result;
    // Read quota is independent of dispatch. A profile read is still a member
    // callable and must never be routed to the generic document endpoint.
    if (name !== 'data') {
      const request = {auth: {uid, token}, data, rawRequest: req};
      requireSignedIn(request);
      if (data.owner !== uid) throw new HttpsError('permission-denied', 'account_changed');
      if (name === 'verifiedBotSeed' || name === 'verifiedBotCommand' || name === 'friendshipDiscover') {
        const profile = (await db.doc(`users/${uid}`).get()).data();
        if (standingBlocks(profile, name === 'friendshipDiscover' ? 'nchat' : 'messages')) {
          throw new HttpsError('permission-denied', 'not_allowed');
        }
      }
      result = name === 'nchatMessage' && data.action === 'send' && media.protectedMessage(data.message)
        ? await media.publish(request) : await routes[name].run(request);
      if (name === 'orbsUnlockCosmetic') await sdk('./lib/src/avatarDecorations/callables.js').project(uid);
      if (name === 'nchatMessage' && data.action === 'send') console.info('nova_message_accepted');
    } else if (kind === 'write') result = await commitData(db, token, data);
    else if (kind === 'lookup') result = await lookupEmail(db, token, data.handle);
    else result = await readData(db, token, data);
    res.json({result});
  });
  api.use((req, res) => res.status(404).json({error: {code: 'not-found', message: 'unknown_endpoint'}}));
  api.use((err, req, res, next) => {
    if (res.headersSent) return next(err);
    const out = failure(err);
    res.status(out.status).json({error: out.error});
  });
  const server = createServer({requestTimeout: 30000, headersTimeout: 10000}, api);
  const stopLive = mountLive(server, db, authenticate, failure, allow, mode);
  server.once('close', () => { clearInterval(gc); stopRegistration?.(); stopRecovery?.(); stopLive(); media.close(); });
  return {server, stopLive};
}

async function main() {
  const env = process.env;
  if (!env.GCLOUD_PROJECT || !env.GOOGLE_APPLICATION_CREDENTIALS || !env.NOVA_DATABASE || env.FIRESTORE_EMULATOR_HOST ||
      env.FIREBASE_AUTH_EMULATOR_HOST || env.FIREBASE_DEBUG_MODE || env.FUNCTIONS_EMULATOR) throw new Error('invalid_production_environment');
  const mode = env.NOVA_ROLLOUT;
  const {server, stopLive} = gateway({mode});
  if (!(await db.doc('nchat_checkpoints/watch_rewards').get()).exists) throw new Error('missing_database_checkpoint');
  const stops = [stopLive];
  if (mode === 'active') {
    if (env.NOVA_NCHAT_OUTBOX !== '1' || !env.NOVA_REWARD_PROJECTION) throw new Error('missing_workers');
    await recoverAccountDeletions();
    stops.push(sdk('./lib/src/nchat/outbox.js').startOutbox());
    stops.push(sdk('./lib/src/quests/missions.js').startQuestWorker(settleMilestones));
    stops.push(nchatCallRoom.start(novaContent));
    stops.push(nchatLocation.maintain());
    stops.push(nchatStanding.start());
    stops.push(novaContent.start());
    stops.push(require('./direct-call-expiry.cjs').startCallExpiry(db));
    stops.push(require('./watch-rewards.cjs').startWatchRewards(env.NOVA_REWARD_PROJECTION));
    stops.push(await require('./nova-membership.cjs').startMembership(env.NOVA_REWARD_PROJECTION));
  }
  server.listen(3087, '127.0.0.1', () => console.log('Nova NChat HTTP ready:', mode));
  const close = () => {
    for (const stop of stops) stop();
    server.close(async () => { await db.terminate(); process.exit(0); });
  };
  process.once('SIGINT', close);
  process.once('SIGTERM', close);
}

if (require.main === module) main().catch(error => {
  console.error('nova_nchat_start_failed', error.code ?? error.message);
  process.exit(1);
});
module.exports = {gateway};
