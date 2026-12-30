'use strict';

const {createCipheriv, createDecipheriv, createHmac, randomBytes, randomInt, randomUUID, timingSafeEqual} = require('node:crypto');
const {isIP} = require('node:net');
const {exact, identity, fail, valid} = require('./nova-access-common.cjs');
const {mailbox: validMailbox, deliveryBucket, registrationConfig, notifyAccount} = require('./registration-mail.cjs');
const {validityMinutes} = require('./registration-email.cjs');

const minute = 60_000;
const lifetime = validityMinutes * minute;
const proofLifetime = 15 * minute;
const maxAttempts = 5;
const collection = 'registration_challenges';

function normalize(value) {
  const email = typeof value === 'string' ? value.trim().toLowerCase() : '';
  if (!validMailbox(email)) fail('invalid-argument', 'invalid_email');
  return email;
}

const sign = (secret, ...parts) => createHmac('sha256', secret).update(JSON.stringify(parts)).digest('hex');
const tokenValid = token => typeof token === 'string' && /^[A-Za-z0-9_-]{43}$/.test(token);

// Only the link holder can recover the address needed for a fresh Firebase conflict check.
// The database holds neither a readable address nor a reusable verification token.
function sealChallenge(key, id, uid, email) {
  const iv = randomBytes(12);
  const cipher = createCipheriv('aes-256-gcm', key, iv);
  cipher.setAAD(Buffer.from(id));
  const data = Buffer.concat([cipher.update(JSON.stringify([uid, email])), cipher.final()]);
  return Buffer.concat([iv, cipher.getAuthTag(), data]).toString('base64url');
}

function unsealChallenge(token, row) {
  const data = Buffer.from(row.sealed, 'base64url');
  const decipher = createDecipheriv('aes-256-gcm', Buffer.from(token, 'base64url'), data.subarray(0, 12));
  decipher.setAAD(Buffer.from(row.id));
  decipher.setAuthTag(data.subarray(12, 28));
  return JSON.parse(Buffer.concat([decipher.update(data.subarray(28)), decipher.final()]).toString());
}

function deny(retryAfter = 60) {
  throw Object.assign(new Error('too_many_requests'), {code: 'resource-exhausted', retryAfter});
}

async function charge(tx, rows, scopes, time) {
  const windows = await tx.getAll(...scopes.map(([key]) => rows.doc(`limit_${key}`)));
  const updates = windows.map((snapshot, index) => {
    const [, maximum, cooldown = 0] = scopes[index];
    const recent = (snapshot.get('times') ?? []).filter(t => t > time - 60 * minute);
    if (recent.length >= maximum) deny(Math.ceil((recent[0] + 60 * minute - time) / 1000));
    if (cooldown && recent.at(-1) > time - cooldown) deny(Math.ceil((recent.at(-1) + cooldown - time) / 1000));
    return {times: [...recent, time], expiresAt: time + 60 * minute};
  });
  windows.forEach((snapshot, i) => tx.set(snapshot.ref, updates[i]));
}

async function assertRegistrationProven({db, tx, uid, claims}) {
  const email = normalize(claims.email);
  if (claims.email_verified === true) return;
  const {secret} = registrationConfig();
  if (!secret || Buffer.byteLength(secret) < 32) fail('failed-precondition', 'verification_required');
  const ref = db.collection(collection).doc(`proof_${sign(secret, 'account', uid)}`);
  const proof = (await tx.get(ref)).data();
  if (proof?.state !== 'verified' || proof.mailbox !== sign(secret, 'mailbox', email) || proof.expiresAt <= Date.now()) {
    fail('failed-precondition', 'verification_required');
  }
}

function createRegistration({db, auth, now = Date.now, config = registrationConfig(), secret = config.secret,
  deliver = config.mailer?.send}) {
  const rows = db.collection(collection);
  const digest = (...parts) => sign(secret, ...parts);
  const owner = uid => rows.doc(`proof_${digest('account', uid)}`);
  const draft = uid => rows.doc(`draft_${digest('account', uid)}`);
  const active = (row, mailbox, session) => row?.mailbox === mailbox && row.session === session && row.expiresAt > now();

  async function resume(uid, email, ref, mailbox, session) {
    const [document, challenge] = await db.runTransaction(tx => tx.getAll(draft(uid), ref), {readOnly: true});
    const pending = document.data();
    if (!active(pending, mailbox, session)) return {state: 'missing'};
    const row = challenge.data();
    if (!active(row, mailbox, session)) return {state: 'expired'};
    if (row.state === 'checking') {
      await checkOwner({id: row.id, ref, uid, email, mailbox}, false);
      return resume(uid, email, ref, mailbox, session);
    }
    if (row.state === 'verified') return {state: 'verified', envelope: pending.envelope};
    return {state: 'awaiting', retryAfter: Math.max(0, Math.ceil((row.sentAt + minute - now()) / 1000))};
  }

  async function send(uid, email, address, locale, ref, mailbox, session, envelope) {
    if (!await isReady(email)) fail('unavailable', 'delivery_unavailable');
    const code = String(randomInt(1_000_000)).padStart(6, '0');
    const id = randomUUID();
    const key = randomBytes(32);
    const token = key.toString('base64url');
    const sealed = sealChallenge(key, id, uid, email);
    const bucket = deliveryBucket(email);
    const recipient = bucket === email ? mailbox : digest('mailbox', bucket);
    const scopes = [[digest('user', uid), 8, minute], [recipient, 5, minute], [digest('network', address), 30], [digest('sender'), 300]];
    const existing = await db.runTransaction(async tx => {
      const time = now();
      if (session) {
        const [previous, proof] = await tx.getAll(draft(uid), ref);
        const pending = previous.data();
        const row = proof.data();
        if (active(pending, mailbox, session)) {
          if (active(row, mailbox, session) && (row.state || envelope || row.sentAt + minute > time)) {
            return {retryAfter: Math.max(1, Math.ceil((row.sentAt + minute - time) / 1000))};
          }
        } else if (!envelope) fail('failed-precondition', 'registration_expired');
      }
      await charge(tx, rows, scopes, time);
      if (envelope) tx.set(draft(uid), {mailbox, session, envelope, expiresAt: time + 60 * minute});
      tx.set(ref, {id, mailbox, locale, sealed, privateTokenHash: digest('verify', token),
        ...(session && {session, sentAt: time}), hash: digest(uid, mailbox, id, code), attempts: 0, expiresAt: time + lifetime});
      return null;
    });
    if (existing) return existing;
    try {
      await deliver(email, code, locale, id, token);
    } catch {
      await db.runTransaction(async tx => {
        if ((await tx.get(ref)).get('id') === id) tx.delete(ref);
      });
      fail('unavailable', 'delivery_unavailable');
    }
    return {retryAfter: minute / 1000};
  }

  function consume(tx, ref, row, uid, email) {
    const {id, mailbox, locale = 'en'} = row;
    // Both the OTP and the link disappear before the remote identity check.
    tx.set(ref, {id, mailbox, locale, state: 'checking', ...(row.session && {session: row.session, sentAt: row.sentAt}),
      expiresAt: now() + proofLifetime});
    return {id, ref, uid, email, mailbox};
  }

  async function verifyLink(token) {
    if (!tokenValid(token) || !secret || Buffer.byteLength(secret) < 32) fail('invalid-argument', 'expired');
    const proof = await db.runTransaction(async tx => {
      const matches = await tx.get(rows.where('privateTokenHash', '==', digest('verify', token)).limit(1));
      const doc = matches.docs[0];
      const row = doc?.data();
      if (!row?.hash || row.expiresAt <= now()) fail('invalid-argument', 'expired');
      const [uid, email] = unsealChallenge(token, row);
      if (doc.id !== owner(uid).id || row.mailbox !== digest('mailbox', email)) fail('invalid-argument', 'expired');
      return consume(tx, doc.ref, row, uid, email);
    });
    return checkOwner(proof, true);
  }

  async function verify(uid, email, code, ref, mailbox, session) {
    if (typeof code !== 'string' || !/^\d{6}$/.test(code)) fail('invalid-argument', 'invalid_code');
    const result = await db.runTransaction(async tx => {
      const row = (await tx.get(ref)).data();
      if (!row?.hash || row.mailbox !== mailbox || row.session !== session || row.expiresAt <= now()) return 'expired';
      if (!timingSafeEqual(Buffer.from(row.hash, 'hex'), Buffer.from(digest(uid, mailbox, row.id, code), 'hex'))) {
        if (row.attempts + 1 >= maxAttempts) {
          tx.delete(ref);
          return 'expired';
        }
        tx.update(ref, {attempts: row.attempts + 1});
        return 'invalid_code';
      }
      return consume(tx, ref, row, uid, email);
    });
    if (result === 'expired' || result === 'invalid_code') fail('invalid-argument', result);
    return checkOwner(result, false);
  }

  async function checkOwner({id, ref, uid, email, mailbox}, link) {
    let existing;
    try {
      existing = await auth.getUserByEmail(email);
    } catch (error) {
      if (error.code !== 'auth/user-not-found') fail('unavailable', 'identity_unavailable');
    }
    const conflict = existing && existing.uid !== uid;
    // A link carries no session. Also check that its originating Firebase user still exists and owns the same identity.
    const user = link && !existing ? await auth.getUser(uid).catch(error => {
      if (error.code === 'auth/user-not-found') return null;
      fail('unavailable', 'identity_unavailable');
    }) : existing;
    const changed = link && (!user || user.disabled || (user.email && user.email.toLowerCase() !== email));
    await db.runTransaction(async tx => {
      const row = (await tx.get(ref)).data();
      if (row?.id !== id || row.expiresAt <= now()) fail('failed-precondition', 'expired');
      if (row.state === 'verified' && !conflict && !changed) return;
      if (row.state !== 'checking') fail('failed-precondition', 'expired');
      if (conflict || changed) {
        tx.delete(ref);
        if (row.session) tx.delete(draft(uid));
      } else tx.update(ref, {state: 'verified'});
    });
    if (conflict) fail('already-exists', 'email_already_in_use');
    if (changed) fail('invalid-argument', 'expired');
    if (link && user.email) await confirm(uid, email, ref, mailbox);
    return {verified: true};
  }

  async function confirm(uid, email, ref, mailbox) {
    const user = await auth.getUser(uid);
    if (user.disabled || user.email?.toLowerCase() !== email) fail('unauthenticated', 'account_changed');
    const proof = await db.runTransaction(async tx => {
      const row = (await tx.get(ref)).data();
      if (user.emailVerified) {
        if (row?.mailbox === mailbox && ['verified', 'confirming'].includes(row.state)) tx.delete(ref);
        tx.delete(draft(uid));
        return null;
      }
      if (row?.state !== 'verified' || row.mailbox !== mailbox || row.expiresAt <= now()) {
        fail('failed-precondition', 'verification_required');
      }
      tx.update(ref, {state: 'confirming'});
      return row;
    });
    if (!proof) return {confirmed: true};
    let saved = false;
    try {
      // Include the proven address in the same mutation: a concurrent account edit cannot verify a different email.
      await auth.updateUser(uid, {email, emailVerified: true});
      saved = true;
    } catch {
      fail('unavailable', 'identity_unavailable');
    } finally {
      await db.runTransaction(async tx => {
        if ((await tx.get(ref)).get('id') !== proof.id) return;
        if (saved) {
          tx.delete(ref);
          tx.delete(draft(uid));
        } else tx.update(ref, {state: 'verified'});
      });
    }
    if (config.mailer && user.providerData?.some(provider => provider.providerId === 'password')) {
      await notifyAccount(email, 'welcome', proof.locale);
    }
    return {confirmed: true};
  }

  async function run(claims, input, address) {
    const uid = identity(claims);
    const action = input?.action;
    const session = input?.session;
    const scoped = ['begin', 'resume', 'resend'].includes(action) || (action === 'verify' && session !== undefined);
    valid(['send', 'verify', 'proven', 'confirm', 'begin', 'resume', 'resend'].includes(action) &&
      exact(input, ['owner', 'email', 'action', ...(scoped ? ['session'] : []), ...(action === 'begin' ? ['envelope'] : []),
        ...(action === 'verify' ? ['code'] : ['begin', 'resend', 'send'].includes(action) ? ['locale'] : [])]));
    if (scoped) valid(tokenValid(session) && claims.firebase.sign_in_provider === 'anonymous');
    if (action === 'begin') valid(typeof input.envelope === 'string' && /^[\w-]{64,4096}={0,2}$/.test(input.envelope));
    if (input.owner !== uid) fail('unauthenticated', 'account_changed');
    const email = normalize(input.email);
    const guest = claims.firebase.sign_in_provider === 'anonymous';
    if ((!guest && claims.email?.toLowerCase() !== email) || (guest && action === 'confirm')) {
      fail('unauthenticated', 'account_changed');
    }
    if (!secret || Buffer.byteLength(secret) < 32) fail('unavailable', 'registration_unavailable');
    const ref = owner(uid);
    const mailbox = digest('mailbox', email);
    switch (action) {
      case 'resume': return resume(uid, email, ref, mailbox, session);
      case 'begin': case 'resend': case 'send':
        valid(['en', 'id'].includes(input.locale));
        return send(uid, email, address, input.locale, ref, mailbox, session, input.envelope);
      case 'verify': return verify(uid, email, input.code, ref, mailbox, session);
      case 'confirm': return confirm(uid, email, ref, mailbox);
      case 'proven': {
        const row = (await ref.get()).data();
        if (row?.state === 'verified' && row.mailbox === mailbox && row.expiresAt > now()) return {verified: true};
        if (guest) return {verified: false};
        const user = await auth.getUser(uid);
        return {verified: !user.disabled && user.emailVerified && user.email?.toLowerCase() === email};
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
  const ready = Boolean(deliver && secret && Buffer.byteLength(secret) >= 32);
  // A verified test inbox is not evidence that arbitrary users can register.
  const isReady = async email => ready && (!config.accepts || config.accepts(email)) &&
    (config.mailer?.verify ? await config.mailer.verify() : true);
  return {run, verifyLink, sweep, ready, isReady};
}

function authPost(api, path, {express, authenticate, allow}, run, {public: open = false} = {}) {
  api.post(path, express.json({limit: '8kb', inflate: false}), async (req, res) => {
    const source = req.socket.remoteAddress;
    const forwarded = req.headers['x-forwarded-for'];
    const last = typeof forwarded === 'string' ? forwarded.split(',').at(-1).trim() : '';
    const ip = (source === '127.0.0.1' || source === '::1') && isIP(last) ? last : source;
    try {
      if (!allow(ip, 'registrationIp')) deny();
      const claims = open ? null : await authenticate(req);
      if (claims && !allow(claims.uid, 'registration')) deny();
      res.json({result: await run(claims, req.body, ip)});
    } catch (error) {
      if (error.code !== 'resource-exhausted' || !error.retryAfter) throw error;
      res.set('Retry-After', String(error.retryAfter));
      res.status(429).json({error: {code: error.code, message: 'too_many_requests', details: {retryAfter: error.retryAfter}}});
    }
  });
}

function mountRegistration(api, options) {
  const service = createRegistration(options);
  api.get('/v2/registration', async (_req, res) => {
    const ready = await service.isReady();
    res.status(ready ? 200 : 503).json({ready, protocol: 1});
  });
  authPost(api, '/v2/registration', options, service.run);
  const timer = setInterval(() => service.sweep().catch(() => console.error('registration_cleanup_failed')), 5 * minute).unref();
  return () => clearInterval(timer);
}

module.exports = {createRegistration, mountRegistration, assertRegistrationProven, authPost, normalize, charge, sign, tokenValid};
