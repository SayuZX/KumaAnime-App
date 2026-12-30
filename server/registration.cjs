'use strict';

const {createHmac, randomInt, randomUUID, timingSafeEqual} = require('node:crypto');
const {isIP} = require('node:net');
const {exact, identity, fail, valid} = require('./nova-access-common.cjs');

const minute = 60_000;
const lifetime = 5 * minute;
const proofLifetime = 15 * minute;
const maxAttempts = 5;
const collection = 'registration_challenges';
const emailPattern = /^[a-z0-9.!#$%&'*+/=?^_`{|}~-]{1,64}@[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?(?:\.[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?)+$/i;

function normalize(value) {
  const email = typeof value === 'string' ? value.trim().toLowerCase() : '';
  if (email.length > 254 || !emailPattern.test(email) || email.startsWith('.') || email.includes('..') || email.includes('.@')) {
    fail('invalid-argument', 'invalid_email');
  }
  return email;
}

function mailTransport(apiKey, from) {
  if (!apiKey || !from || !emailPattern.test(from)) return null;
  return async (email, code, locale, id) => {
    const indonesian = locale === 'id';
    const text = indonesian
      ? `Kode verifikasi Nova Anda: ${code}\n\nKode berlaku 5 menit. Jangan bagikan kepada siapa pun. Jika Anda tidak meminta kode ini, abaikan email ini.`
      : `Your Nova verification code: ${code}\n\nThe code expires in 5 minutes. Never share it with anyone. If you didn’t request it, ignore this email.`;
    const response = await fetch('https://api.resend.com/emails', {
      method: 'POST', redirect: 'error', signal: AbortSignal.timeout(8000),
      headers: {Authorization: `Bearer ${apiKey}`, 'Content-Type': 'application/json', 'Idempotency-Key': id},
      body: JSON.stringify({from: `Nova <${from}>`, to: [email], subject: indonesian ? 'Kode verifikasi Nova' : 'Nova verification code', text}),
    });
    await response.body?.cancel();
    if (!response.ok) fail('unavailable', 'delivery_unavailable');
  };
}

const sign = (secret, ...parts) => createHmac('sha256', secret).update(JSON.stringify(parts)).digest('hex');

async function assertRegistrationProven({db, tx, uid, claims}) {
  const email = normalize(claims.email);
  if (claims.email_verified === true) return;
  const secret = process.env.NOVA_REGISTRATION_SECRET;
  if (!secret || Buffer.byteLength(secret) < 32) fail('failed-precondition', 'verification_required');
  const ref = db.collection(collection).doc(`proof_${sign(secret, 'account', uid)}`);
  const proof = (await tx.get(ref)).data();
  if (proof?.state !== 'verified' || proof.mailbox !== sign(secret, 'mailbox', email) || proof.expiresAt <= Date.now()) {
    fail('failed-precondition', 'verification_required');
  }
}

function createRegistration({db, auth, now = Date.now, secret = process.env.NOVA_REGISTRATION_SECRET,
  deliver = mailTransport(process.env.NOVA_REGISTRATION_MAIL_KEY, process.env.NOVA_REGISTRATION_FROM)}) {
  const rows = db.collection(collection);
  const digest = (...parts) => sign(secret, ...parts);
  const deny = retryAfter => { throw Object.assign(new Error('too_many_requests'), {code: 'resource-exhausted', retryAfter}); };

  async function send(uid, email, address, locale, ref, mailbox) {
    if (!deliver) fail('unavailable', 'delivery_unavailable');
    const code = String(randomInt(1_000_000)).padStart(6, '0');
    const id = randomUUID();
    const scopes = [[digest('user', uid), 8], [mailbox, 5], [digest('network', address), 30]];
    await db.runTransaction(async tx => {
      const time = now();
      const windows = await tx.getAll(...scopes.map(([key]) => rows.doc(`limit_${key}`)));
      const updates = windows.map((snapshot, index) => {
        const recent = (snapshot.get('times') ?? []).filter(t => t > time - 60 * minute);
        if (recent.length >= scopes[index][1]) deny(Math.ceil((recent[0] + 60 * minute - time) / 1000));
        if (index !== 2 && recent.at(-1) > time - minute) deny(Math.ceil((recent.at(-1) + minute - time) / 1000));
        return {times: [...recent, time], expiresAt: time + 60 * minute};
      });
      windows.forEach((snapshot, i) => tx.set(snapshot.ref, updates[i]));
      tx.set(ref, {id, mailbox, hash: digest(uid, mailbox, id, code), attempts: 0, expiresAt: time + lifetime});
    });
    try {
      await deliver(email, code, locale, id);
    } catch {
      await db.runTransaction(async tx => {
        if ((await tx.get(ref)).get('id') === id) tx.delete(ref);
      });
      fail('unavailable', 'delivery_unavailable');
    }
    return {retryAfter: minute / 1000};
  }

  async function verify(uid, email, code, ref, mailbox) {
    if (typeof code !== 'string' || !/^\d{6}$/.test(code)) fail('invalid-argument', 'invalid_code');
    const result = await db.runTransaction(async tx => {
      const row = (await tx.get(ref)).data();
      if (!row?.hash || row.mailbox !== mailbox || row.expiresAt <= now()) return 'expired';
      if (!timingSafeEqual(Buffer.from(row.hash, 'hex'), Buffer.from(digest(uid, mailbox, row.id, code), 'hex'))) {
        if (row.attempts + 1 >= maxAttempts) {
          tx.delete(ref);
          return 'expired';
        }
        tx.update(ref, {attempts: row.attempts + 1});
        return 'invalid_code';
      }
      // Consume the code before any remote read. Only this short-lived transition may survive linking the same UID.
      tx.set(ref, {id: row.id, mailbox, state: 'checking', expiresAt: now() + proofLifetime});
      return row.id;
    });
    if (result === 'expired' || result === 'invalid_code') fail('invalid-argument', result);
    let existing;
    try {
      existing = await auth.getUserByEmail(email);
    } catch (error) {
      if (error.code !== 'auth/user-not-found') fail('unavailable', 'identity_unavailable');
    }
    const conflict = existing && existing.uid !== uid;
    await db.runTransaction(async tx => {
      const row = (await tx.get(ref)).data();
      if (row?.id !== result || row.expiresAt <= now()) fail('failed-precondition', 'expired');
      if (conflict) tx.delete(ref);
      else tx.update(ref, {state: 'verified'});
    });
    if (conflict) fail('already-exists', 'email_already_in_use');
    return {verified: true};
  }

  async function confirm(uid, email, ref, mailbox) {
    const user = await auth.getUser(uid);
    if (user.disabled || user.email?.toLowerCase() !== email) fail('unauthenticated', 'account_changed');
    if (user.emailVerified) return {confirmed: true};
    const id = await db.runTransaction(async tx => {
      const row = (await tx.get(ref)).data();
      if (row?.state !== 'verified' || row.mailbox !== mailbox || row.expiresAt <= now()) {
        fail('failed-precondition', 'verification_required');
      }
      tx.update(ref, {state: 'confirming'});
      return row.id;
    });
    let saved = false;
    try {
      // Include the proven address in the same mutation: a concurrent account edit cannot verify a different email.
      await auth.updateUser(uid, {email, emailVerified: true});
      saved = true;
    } catch {
      fail('unavailable', 'identity_unavailable');
    } finally {
      await db.runTransaction(async tx => {
        if ((await tx.get(ref)).get('id') !== id) return;
        if (saved) tx.delete(ref);
        else tx.update(ref, {state: 'verified'});
      });
    }
    return {confirmed: true};
  }

  async function run(claims, input, address) {
    const uid = identity(claims);
    const action = input?.action;
    valid(['send', 'verify', 'proven', 'confirm'].includes(action) &&
      exact(input, ['owner', 'email', 'action', ...(action === 'verify' ? ['code'] : action === 'send' ? ['locale'] : [])]));
    if (input.owner !== uid) fail('unauthenticated', 'account_changed');
    const email = normalize(input.email);
    const guest = claims.firebase.sign_in_provider === 'anonymous';
    if ((!guest && claims.email?.toLowerCase() !== email) || (guest && action === 'confirm')) {
      fail('unauthenticated', 'account_changed');
    }
    if (!secret || Buffer.byteLength(secret) < 32) fail('unavailable', 'registration_unavailable');
    const ref = rows.doc(`proof_${digest('account', uid)}`);
    const mailbox = digest('mailbox', email);
    switch (action) {
      case 'send':
        valid(['en', 'id'].includes(input.locale));
        return send(uid, email, address, input.locale, ref, mailbox);
      case 'verify': return verify(uid, email, input.code, ref, mailbox);
      case 'confirm': return confirm(uid, email, ref, mailbox);
      case 'proven': {
        const row = (await ref.get()).data();
        return {verified: row?.state === 'verified' && row.mailbox === mailbox && row.expiresAt > now()};
      }
    }
  }

  async function sweep() {
    return db.runTransaction(async tx => {
      const expired = await tx.get(rows.where('expiresAt', '<=', now()).limit(200));
      for (const doc of expired.docs) tx.delete(doc.ref);
      return expired.size;
    });
  }
  return {run, sweep, ready: Boolean(deliver && secret && Buffer.byteLength(secret) >= 32)};
}

function mountRegistration(api, {express, authenticate, allow, ...options}) {
  const service = createRegistration(options);
  api.get('/v2/registration', (_req, res) => {
    res.status(service.ready ? 200 : 503).json({ready: service.ready, protocol: 1});
  });
  api.post('/v2/registration', express.json({limit: '2kb', inflate: false}), async (req, res) => {
    const source = req.socket.remoteAddress;
    const forwarded = req.headers['x-forwarded-for'];
    const last = typeof forwarded === 'string' ? forwarded.split(',').at(-1).trim() : '';
    const ip = (source === '127.0.0.1' || source === '::1') && isIP(last) ? last : source;
    if (!allow(ip, 'registrationIp')) fail('resource-exhausted', 'too_many_requests');
    const claims = await authenticate(req);
    if (!allow(claims.uid, 'registration')) fail('resource-exhausted', 'too_many_requests');
    try {
      res.json({result: await service.run(claims, req.body, ip)});
    } catch (error) {
      if (error.code !== 'resource-exhausted' || !error.retryAfter) throw error;
      res.set('Retry-After', String(error.retryAfter));
      res.status(429).json({error: {code: error.code, message: 'too_many_requests', details: {retryAfter: error.retryAfter}}});
    }
  });
  const timer = setInterval(() => service.sweep().catch(() => console.error('registration_cleanup_failed')), 5 * minute).unref();
  return () => clearInterval(timer);
}

module.exports = {createRegistration, mountRegistration, assertRegistrationProven};
