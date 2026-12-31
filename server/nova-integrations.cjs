'use strict';
const {validPack, validStickerId, validPackName} = require('./sticker-pack.cjs');
const {stickerVideo} = require('./sticker-alpha.cjs');
const {standingBlocks} = require('../functions/lib/src/nchat/standing.js');

const {randomBytes} = require('node:crypto');
const {readFileSync} = require('node:fs');
const {join} = require('node:path');

const actions = new Set(['event.config', 'referral.state', 'referral.getCode', 'referral.claim',
  'redemption.request', 'redemption.cancel', 'admin.isAdmin', 'admin.referrals', 'admin.redemptions',
  'admin.reviewReferral', 'admin.reviewRedemption', 'admin.revealPayout']);
const maxFile = 1024 * 1024;
const reply = (res, code, reason) => res.status(code).json({ok: false, code: reason, reason, description: reason});

function credentials() {
  const dir = process.env.CREDENTIALS_DIRECTORY;
  if (!dir || process.env.NOVA_INTEGRATIONS !== '1') return null;
  const data = JSON.parse(readFileSync(join(dir, 'integrations.json'), 'utf8'));
  if (!/^https:\/\/script\.google\.com\/macros\/s\/[A-Za-z0-9_-]+\/exec$/.test(data.DRIVE_UPLOAD_URL) ||
      !data.DRIVE_UPLOAD_TOKEN || !/^\d+:[A-Za-z0-9_-]+$/.test(data.TELEGRAM_BOT_TOKEN)) {
    throw Error('Invalid Nova integration configuration');
  }
  return data;
}

function mountIntegrations(api, {express, authenticate, allow, db, config = credentials(), request = fetch}) {
  if (!config) return;
  const {DRIVE_UPLOAD_URL: endpoint, DRIVE_UPLOAD_TOKEN: secret, TELEGRAM_BOT_TOKEN: bot} = config;
  const links = new Map();
  const resolving = new Map();
  function resolveFile(id) {
    const pending = resolving.get(id);
    if (pending) return pending;
    const work = telegram('getFile', new URLSearchParams({file_id: id}))
      .finally(() => resolving.delete(id));
    resolving.set(id, work);
    return work;
  }
  const json = express.json({limit: '64kb', inflate: false});
  const base = '/v2/stickers';
  const telegram = async (method, body) => {
    const response = await request(`https://api.telegram.org/bot${bot}/${method}`, {
      method: 'POST', body, redirect: 'error', signal: AbortSignal.timeout(40000),
    });
    return response.json();
  };
  async function identity(req, res, feature) {
    const user = await authenticate(req);
    if (!user?.uid || user.firebase?.sign_in_provider === 'anonymous') {
      reply(res, 401, 'unauthenticated');
      return null;
    }
    if (!allow(user.uid, 'command')) {
      reply(res, 429, 'resource-exhausted');
      return null;
    }
    if (feature && standingBlocks((await db.doc(`users/${user.uid}`).get()).data(), feature)) {
      reply(res, 403, 'permission-denied');
      return null;
    }
    return user;
  }
  const safe = fn => async (req, res) => {
    try {
      await fn(req, res);
    } catch (error) {
      if (res.destroyed) return;
      if (res.headersSent) return res.destroy();
      if (error.code === 'unauthenticated') return reply(res, 401, 'unauthenticated');
      if (error.code === 'permission-denied') return reply(res, 403, 'permission-denied');
      // Provider exceptions can contain a request URL with a bot credential.
      reply(res, 502, 'unavailable');
    }
  };
  api.post('/v2/legacy', json, safe(async (req, res) => {
    const {action, data} = req.body ?? {};
    if (!actions.has(action) || !data || typeof data !== 'object' || Array.isArray(data)) return reply(res, 400, 'invalid-argument');
    const payload = {action, data, token: secret};
    if (action !== 'event.config') {
      if (!await identity(req, res)) return;
      payload.idToken = req.headers.authorization.slice(7);
    }
    const signal = AbortSignal.timeout(40000);
    let response = await request(endpoint, {method: 'POST', redirect: 'manual', signal,
      headers: {'content-type': 'application/json'}, body: JSON.stringify(payload)});
    if (response.status === 302 || response.status === 303) {
      const url = new URL(response.headers.get('location'));
      if (url.origin !== 'https://script.googleusercontent.com' || url.username || url.password) return reply(res, 502, 'unavailable');
      response = await request(url, {redirect: 'error', signal});
    }
    if (!response.ok) return reply(res, 502, 'unavailable');
    const result = await response.json();
    const serialized = JSON.stringify(result);
    if (serialized.includes(secret) || serialized.includes(bot) || (payload.idToken && serialized.includes(payload.idToken))) return reply(res, 502, 'unavailable');
    res.json(result);
  }));

  api.post(`${base}/set`, json, safe(async (req, res) => {
    if (!await identity(req, res, 'nchat')) return;
    const name = req.body?.name;
    if (!validPackName(name)) return reply(res, 400, 'invalid-argument');
    const data = await telegram('getStickerSet', new URLSearchParams({name}));
    if (data.ok !== true) return reply(res, 404, 'sticker_set_not_found');
    const pack = data.result;
    if (!validPackName(pack?.name) || pack.name.toLowerCase() !== name.toLowerCase() ||
        !Array.isArray(pack.stickers) || pack.stickers.length > 256) return reply(res, 502, 'invalid_pack');
    const result = {name: pack.name, title: pack.title, stickers: pack.stickers.map(s => ({
      file_id: s?.file_id, file_unique_id: s?.file_unique_id, emoji: s?.emoji ?? '',
      is_animated: s?.is_animated ?? false, is_video: s?.is_video ?? false,
      thumbnail_file_id: s?.thumbnail?.file_id ?? s?.thumb?.file_id ?? '',
      ...(Number.isInteger(s?.width) && Number.isInteger(s?.height) ? {width:s.width, height:s.height} : {}),
    }))};
    if (!validPack(result)) return reply(res, 502, 'invalid_pack');
    res.json({ok: true, result});
  }));
  api.post(`${base}/link`, json, safe(async (req, res) => {
    if (!await identity(req, res, 'nchat')) return;
    const id = req.body?.file_id;
    if (!validStickerId(id)) return reply(res, 400, 'invalid-argument');
    const data = await resolveFile(id);
    const file = data.result?.file_path;
    const match = typeof file === 'string' && /^(?:stickers|thumbnails)\/[\w-]+\.(webp|webm|tgs|jpe?g|png)$/i.exec(file);
    if (!data.ok || !match || data.result.file_size > maxFile) return reply(res, 404, 'not-found');
    const ext = match[1].toLowerCase().replace('jpeg','jpg');
    const key = `${randomBytes(24).toString('base64url')}.${ext}`;
    if (links.size >= 4096) links.delete(links.keys().next().value);
    links.set(key, {file, expires: Date.now() + 50 * 60000,
      alphaWebp: ext === 'webm' && req.body.alphaWebp === true});
    res.json({ok: true, path: `stickers/file/${key}`});
  }));
  api.get(`${base}/file/:key`, safe(async (req, res) => {
    const entry = links.get(req.params.key);
    if (!entry || Date.now() > entry.expires) return res.status(404).end();
    const headers = {};
    if (!entry.alphaWebp && req.headers.range && /^bytes=\d+-\d*$/.test(req.headers.range)) headers.Range = req.headers.range;
    const response = await request(`https://api.telegram.org/file/bot${bot}/${entry.file}`, {
      headers, redirect: 'error', signal: AbortSignal.timeout(20000),
    });
    const length = response.headers.has('content-length') && !response.headers.has('content-encoding')
      ? Number(response.headers.get('content-length')) : null;
    if (![200,206].includes(response.status) || !response.body ||
        (length !== null && (!Number.isSafeInteger(length) || length <= 0 || length > maxFile)) ||
        (response.status === 206 && (!headers.Range || !response.headers.has('content-range')))) {
      await response.body?.cancel();
      if ([401,403,404,410].includes(response.status)) {
        links.delete(req.params.key);
        return res.status(410).end();
      }
      return res.status(502).end();
    }
    // A chunked or transparently decoded response has no reliable byte count.
    // Enforce the cap on received bytes before exposing a partial file to disk.
    const chunks = [];
    let received = 0;
    for await (const chunk of response.body) {
      received += chunk.length;
      if (received > (length ?? maxFile) || res.destroyed) return res.status(502).end();
      chunks.push(chunk);
    }
    if (!received || (length !== null && received !== length)) return res.status(502).end();
    const input = chunks.length === 1 ? Buffer.from(chunks[0].buffer, chunks[0].byteOffset, received)
      : Buffer.concat(chunks, received);
    if (entry.alphaWebp) {
      const result = await stickerVideo(input);
      if (!result) return res.status(503).set('Retry-After','1').end();
      return res.type(result === input ? 'video/webm' : 'image/webp').send(result);
    }
    if (response.status === 206) res.set('Content-Range', response.headers.get('content-range'));
    return res.status(response.status).type(entry.file.split('.').pop()).send(input);
  }));

  const member = async (req, res, next) => {
    try { if (await identity(req, res, 'stickers')) next(); } catch (error) { next(error); }
  };
  const upload = express.raw({type: 'multipart/form-data', limit: maxFile + 16384, inflate: false});
  for (const [action, method] of [['create','createNewStickerSet'], ['add','addStickerToSet']]) {
    api.post(`${base}/${action}`, member, upload, safe(async (req, res) => {
      if (!Buffer.isBuffer(req.body)) return reply(res, 400, 'invalid-argument');
      const multipart = await new Response(req.body, {headers: {'Content-Type': req.headers['content-type']}}).formData();
      const user = multipart.get('user_id'), name = multipart.get('name');
      const field = action === 'create' ? 'stickers' : 'sticker';
      const raw = JSON.parse(multipart.get(field));
      const sticker = field === 'stickers' ? raw?.[0] : raw;
      const attachment = /^attach:\/\/(sticker\d{1,3})$/.exec(sticker?.sticker ?? '');
      const file = attachment && multipart.get(attachment[1]);
      if (!/^\d{1,16}$/.test(user ?? '') || !/^[a-zA-Z0-9_]{1,64}$/.test(name ?? '') || !(file instanceof File) ||
          !file.size || file.size > maxFile || !['static','animated','video'].includes(sticker.format) ||
          !Array.isArray(sticker.emoji_list) || sticker.emoji_list.length !== 1 || typeof sticker.emoji_list[0] !== 'string') {
        return reply(res, 400, 'invalid-argument');
      }
      const form = new FormData();
      form.set('name', name); form.set('user_id', user);
      const clean = {sticker: sticker.sticker, emoji_list: sticker.emoji_list, format: sticker.format,
        keywords: Array.isArray(sticker.keywords) ? sticker.keywords.slice(0,20) : undefined};
      form.set(field, JSON.stringify(action === 'create' ? [clean] : clean));
      if (action === 'create') form.set('title', String(multipart.get('title') ?? name).slice(0,64));
      form.set(attachment[1], file);
      const result = await telegram(method, form);
      if (!result.ok) return reply(res, 400, /already occupied/i.test(result.description) ? 'name is already occupied' : 'sticker_rejected');
      res.json({ok:true, result:true});
    }));
  }
}
module.exports = {mountIntegrations};
