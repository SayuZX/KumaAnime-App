'use strict';

// Only the colocated Godot process speaks this protocol. No credentials reach the game pack.
const { createServer } = require('node:http');
const { createRequire } = require('node:module');
const { randomBytes, timingSafeEqual } = require('node:crypto');
const { resolve } = require('node:path');
const { spawn } = require('node:child_process');
const { clanBridge, ClanConflict } = require('./clans.cjs');
const { dedicatedMedia } = require('./badge-media.cjs');
const functions = createRequire(resolve(__dirname, '../functions/package.json'));
const { auth, db } = functions('./lib/src/core/firebase.js');
const { worldIdentity, calendarAt, seasonDays } = functions('./lib/src/world/worldLogic.js');
const { currentMembership, membershipRef } = functions('./lib/src/payments/membership.js');
const shardSize = 768 * 1024;
const maxBytes = 8 * 1024 * 1024;
const maxProjection = 2 * 1024 * 1024;
const days = seasonDays(process.env.NOVA_SEASON_DAYS);

function store(instance) {
  if (!/^[a-z0-9_-]{1,48}$/.test(instance)) throw new Error('Invalid NOVA_INSTANCE');
  const root = db.collection('nova_instances').doc(instance);
  const shards = root.collection('snapshots');
  const bridge = clanBridge(root);
  return {
    bridge,
    read: () => db.runTransaction(async (tx) => {
      const meta = (await tx.get(root)).data();
      if (!meta) return { revision: 0, bytes: Buffer.alloc(0) };
      const docs = await tx.getAll(...Array.from({length: meta.count}, (_, i) => shards.doc(String(i))));
      if (docs.some(doc => doc.get('revision') !== meta.revision)) throw new Error('Incomplete snapshot');
      const bytes = Buffer.concat(docs.map(doc => doc.get('bytes')));
      if (bytes.length !== meta.size) throw new Error('Truncated snapshot');
      return { revision: meta.revision, bytes };
    }),
    write: (expected, bytes, changes) => db.runTransaction(async (tx) => {
      const meta = (await tx.get(root)).data() ?? {revision: 0, count: 0};
      if (meta.revision !== expected) return null;
      const revision = expected + 1;
      const clans = Array.isArray(changes) ? changes : changes.clans;
      const settleMedia = changes.badges ? await dedicatedMedia(tx, root, changes.badges) : null;
      const groups = await bridge.project(tx, clans, revision);
      settleMedia?.();
      const count = Math.ceil(bytes.length / shardSize);
      for (let i = 0; i < count; i++) {
        tx.set(shards.doc(String(i)), {revision, bytes: bytes.subarray(i * shardSize, (i + 1) * shardSize)});
      }
      for (let i = count; i < meta.count; i++) tx.delete(shards.doc(String(i)));
      tx.set(root, {revision, count, size: bytes.length, savedAt: Date.now()});
      return {revision, groups};
    }),
  };
}

async function account(token, bridge) {
  const claims = await auth.verifyIdToken(token, true);
  if (!claims.uid || claims.firebase.sign_in_provider === 'anonymous') return null;
  const now = Date.now();
  const [doc] = await Promise.all([membershipRef(claims.uid).get(), bridge.login(claims.uid, claims.exp)]);
  const membership = doc.data();
  const identity = worldIdentity(claims.uid);
  return {uid: identity.id, name: identity.name, expires: claims.exp,
    calendar: calendarAt(now, days, !!currentMembership(membership, now))};
}

function api(secret, instance) {
  const saves = store(instance);
  return createServer(async (req, res) => {
    const done = (code, data = '') => { res.writeHead(code); res.end(data); };
    const authHeader = Buffer.from(req.headers.authorization ?? '');
    if (authHeader.length !== secret.length || !timingSafeEqual(authHeader, secret)) return done(403);
    try {
      if (req.method === 'GET' && req.url === '/state') {
        const { revision, bytes } = await saves.read();
        res.setHeader('X-Revision', String(revision));
        return done(200, bytes);
      }
      if (req.method !== 'POST' || !['/state', '/login', '/clans', '/clan-message'].includes(req.url)) return done(404);
      const limit = req.url === '/state' ? maxBytes + maxProjection : req.url === '/clans' ? 131072 : 16384;
      const size = Number(req.headers['content-length']);
      if (!Number.isSafeInteger(size) || size < 1 || size > limit) return done(413);
      const blocks = [];
      for await (const part of req) blocks.push(part);
      const body = Buffer.concat(blocks);
      if (body.length !== size) return done(400);
      if (process.env.NOVA_ROLLOUT === 'staged') return done(503);
      if (req.url === '/login') {
        const user = await account(body.toString(), saves.bridge);
        return user ? done(200, JSON.stringify(user)) : done(403);
      }
      if (req.url === '/clans') {
        const {ids, invited} = JSON.parse(body);
        if (!Array.isArray(ids) || !ids.length || ids.length > 64) return done(400);
        return done(200, JSON.stringify(await saves.bridge.sync(ids, invited)));
      }
      if (req.url === '/clan-message') {
        return done(200, JSON.stringify(await saves.bridge.message(JSON.parse(body))));
      }
      const expected = Number(req.headers['if-match']);
      if (!Number.isSafeInteger(expected) || expected < 0) return done(400);
      const length = Number(req.headers['x-clan-bytes'] ?? 0);
      if (!Number.isSafeInteger(length) || length < 0 || length > maxProjection || length >= size || size - length > maxBytes) return done(413);
      const changes = length ? JSON.parse(body.subarray(0, length)) : [];
      const result = await saves.write(expected, body.subarray(length), changes);
      if (!result) return done(409);
      return done(200, length ? JSON.stringify(result) : String(result.revision));
    } catch (error) {
      if (String(error.code).startsWith('auth/')) return done(401);
      if (error instanceof ClanConflict) return done(422, error.message);
      if (req.url === '/clan-message' && error.code === 'resource-exhausted') return done(422, 'Tunggu sebentar sebelum mengirim pesan lagi.');
      if (req.url === '/clan-message' && ['permission-denied', 'failed-precondition', 'invalid-argument'].includes(error.code)) return done(422, 'Pesan tidak diizinkan di clan ini.');
      console.error('Nova persistence failure:', error.code ?? error.name);
      return done(503);
    }
  });
}

if (require.main === module) {
  if (!process.env.GCLOUD_PROJECT || !process.env.GODOT_BIN) throw new Error('Set GCLOUD_PROJECT and GODOT_BIN');
  if (process.env.NODE_ENV === 'production' && (!['active', 'staged'].includes(process.env.NOVA_ROLLOUT) ||
      !process.env.NOVA_DATABASE || !process.env.GOOGLE_APPLICATION_CREDENTIALS ||
      process.env.FIRESTORE_EMULATOR_HOST || process.env.FIREBASE_AUTH_EMULATOR_HOST)) {
    throw new Error('invalid_world_configuration');
  }
  const secret = randomBytes(32).toString('hex');
  const app = api(Buffer.from(secret), process.env.NOVA_INSTANCE || 'aurelia');
  app.listen(0, '127.0.0.1', () => {
    const pack = process.env.NOVA_PACK;
    // Stock Godot export templates discover <executable>.pck and reject path overrides.
    const entry = !pack ? ['--path', resolve(__dirname, '../nova_world')] :
      resolve(pack) === resolve(process.env.GODOT_BIN) + '.pck' ? [] : ['--main-pack', resolve(pack)];
    const game = spawn(process.env.GODOT_BIN, ['--headless', ...entry, '--', '--dedicated'], {
      stdio: 'inherit', env: {
        HOME: process.env.HOME, LANG: process.env.LANG, PATH: process.env.PATH,
        NOVA_INSTANCE: process.env.NOVA_INSTANCE, NOVA_PORT: process.env.NOVA_PORT,
        NOVA_CLAN_RULES: process.env.NOVA_CLAN_RULES, NOVA_AUTHORITY: secret,
        NOVA_STORAGE: `http://127.0.0.1:${app.address().port}`,
      },
    });
    let stopping = false;
    const stop = () => { stopping = true; game.kill('SIGTERM'); };
    process.once('SIGTERM', stop);
    process.once('SIGINT', stop);
    game.once('exit', async (code, signal) => {
      await new Promise(resolve => app.close(resolve));
      await db.terminate();
      process.exitCode = stopping && signal === 'SIGTERM' ? 0 : code ?? 1;
    });
  });
}
module.exports = {api};
