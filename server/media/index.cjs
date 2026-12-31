'use strict';

const {requireAdmin} = require('../../functions/lib/src/core/guards.js');
const {valid, allow, fail, map, exact, integer} = require('../nova-access-common.cjs');
const {configuration, capacity, admission, busy} = require('./policy.cjs');
const {registry} = require('./registry.cjs');
const {access, isSender, notReady, expired, gone} = require('./access.cjs');
const {lifecycle} = require('./lifecycle.cjs');
const {revocation} = require('./revocation.cjs');
const {blobs, chunks, validId} = require('./blobs.cjs');
const {protectedMessage, begin, publish, fallback} = require('./publication.cjs');
const {inbox, status, grant, consumeOnce, ack, resend, resendDone} = require('./delivery.cjs');
const {signaling} = require('./signals.cjs');

function service(db) {
  const config = configuration(process.env);
  const store = registry(config);
  const ctx = {db, config, store, limits: admission(config), access: access(db, store)};
  ctx.lifecycle = lifecycle(ctx);
  ctx.revocation = revocation(ctx);
  ctx.blobs = blobs(ctx);
  ctx.pending = inbox(ctx);
  ctx.lifecycle.start();
  return ctx;
}

function backupHint({store}, uid, data) {
  if (Object.hasOwn(data, 'available')) {
    valid(exact(data, ['available']) && typeof data.available === 'boolean');
    if (data.available) store.statement('INSERT OR IGNORE INTO backup_hints(uid) VALUES(?)').run(uid);
    else store.statement('DELETE FROM backup_hints WHERE uid=?').run(uid);
  } else valid(exact(data, []));
  return {available: !!store.statement('SELECT 1 FROM backup_hints WHERE uid=?').get(uid)};
}

async function command(ctx, actor, action, data, auth) {
  const {config, db, store, access, lifecycle, limits, blobs} = ctx;
  switch (action) {
    case 'register': return {device: actor.device};
    case 'backupHint': return backupHint(ctx, actor.uid, data);
    case 'policy': return config.public;
    case 'monitor': {
      await requireAdmin({auth});
      const disk = await capacity(store.blobs);
      return {...disk, ...store.metrics(), ...limits.metrics(), ...lifecycle.metrics(),
        quotaBytes: config.quota, reserveBytes: config.reserve, bandwidth: config.bandwidth,
        maxParallel: config.public.maxParallel, diskPressure: disk.freeBytes <= config.reserve};
    }
    case 'pending': return ctx.pending(actor);
    case 'recipients': return db.runTransaction(tx => access.snapshot(tx, actor, data.room), {readOnly: true});
    case 'begin': return begin(ctx, actor, data);
  }
  valid(validId(data.id));
  return lifecycle.withItem(data.id, async item => {
    switch (action) {
      case 'status': return status(ctx, actor, item);
      case 'fallback': return fallback(ctx, actor, item);
      case 'complete': return blobs.complete(item, actor);
      case 'cancel': {
        allow(isSender(item, actor));
        if (item.published) notReady('media_published');
        if (!expired(item) || item.abandoned) store.atomic(() => store.finish(item.id, 'cancelled'));
        return {state: store.transfer(item.id).state};
      }
      case 'grant': return grant(ctx, actor, item, data.viewOnce);
      case 'consume': return consumeOnce(ctx, actor, item, data);
      case 'ack': return ack(ctx, actor, item, data.receipt);
      case 'resend': return resend(ctx, actor, item);
      case 'resendDone': return resendDone(ctx, actor, item, data.requester);
      case 'signal': case 'signals': return signaling(ctx, actor, item, action, data);
      default: fail('not-found', 'unknown_endpoint');
    }
  });
}

function mountMedia({api, express, db, mode, authenticate, requireSignedIn, allow: consume}) {
  const ctx = mode === 'active' && process.env.NOVA_MEDIA_DIR ? service(db) : null;
  const small = express.json({limit: '64kb', inflate: false});
  const large = express.json({limit: '4mb', inflate: false});
  const chunk = express.raw({limit: (ctx?.config.public.chunkSize ?? 0) + 40, inflate: false});
  let parsing = 0;
  function ready() {
    if (!ctx) fail('unavailable', mode === 'active' ? 'media_disabled' : 'rollout_pending');
  }
  async function authorize(req, kind) {
    const token = await authenticate(req);
    const auth = {uid: token.uid, token};
    requireSignedIn({auth});
    ready();
    allow(req.get('X-Nova-Owner') === auth.uid);
    if (!consume(auth.uid, kind)) busy('too_many_requests');
    return auth;
  }
  async function parse(parser, req, res) {
    await new Promise((resolve, reject) => parser(req, res, error => error ? reject(error) : resolve()));
  }
  api.post('/v2/media/:action', async (req, res) => {
    const {action} = req.params;
    const auth = await authorize(req, action === 'begin' ? 'mediaBegin' : action === 'recipients' ? 'mediaDiscovery' : 'media');
    if (action === 'begin') {
      if (parsing >= ctx.config.public.maxParallel) busy('media_busy');
      parsing++;
    }
    try {
      await parse(action === 'begin' ? large : small, req, res);
      valid(map(req.body));
      const actor = await ctx.access.identify(auth.token, req, action, req.body);
      const result = await command(ctx, actor, action, req.body, auth);
      res.json({result});
    } finally {
      if (action === 'begin') parsing--;
    }
  });
  async function binary(req, res) {
    valid(req.method === 'GET' || req.method === 'PUT');
    const auth = await authorize(req, 'mediaBody');
    const actor = await ctx.access.identify(auth.token, req, 'binary');
    const {id, index} = req.params;
    valid(validId(id) && /^(0|[1-9]\d{0,8})$/.test(index));
    try {
      await ctx.lifecycle.withItem(id, async item => {
        valid(integer(Number(index), 0, chunks(item) - 1));
        if (req.method === 'GET') return ctx.blobs.get(item, actor, Number(index), req, res);
        const result = await ctx.blobs.put(item, actor, Number(index), req, () => parse(chunk, req, res));
        res.json({result});
      });
    } catch (error) {
      if (error.code === 'ENOENT') gone();
      if (error.code === 'ENOSPC' || error.code === 'EDQUOT') busy('media_disk_pressure');
      throw error;
    }
  }
  api.get('/v2/media/:id/:index', binary);
  api.put('/v2/media/:id/:index', binary);
  return {protectedMessage, publish(request) { ready(); return publish(ctx, request); }, close() { ctx?.lifecycle.close(); }};
}

module.exports = {mountMedia};
