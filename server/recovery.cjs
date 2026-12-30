'use strict';

const {randomBytes, randomUUID} = require('node:crypto');
const {exact, fail, identity, uidKey, valid} = require('./nova-access-common.cjs');
const {authPost, createRegistration, normalize, charge, sign, tokenValid} = require('./registration.cjs');
const {deliveryBucket, notifyAccount, registrationConfig} = require('./registration-mail.cjs');
const {resetMinutes, transactionalEmail} = require('./transactional-email.cjs');

const minute = 60_000;
const lifetime = resetMinutes * minute;
const hasProvider = (user, id) => user.providerData.some(provider => provider.providerId === id);
const expired = () => fail('invalid-argument', 'expired');
const unavailable = () => fail('unavailable', 'identity_unavailable');

function validatePassword(value) {
  // Match the app's PasswordPolicy. Do not trim, normalize, persist or log the password.
  if (typeof value !== 'string' || value.length < 8 || value.length > 4096 || !value.isWellFormed()) {
    fail('invalid-argument', 'weak_password');
  }
}

function mountRecovery(api, options) {
  const {db, auth} = options;
  const {consumeReauthentication, revokeAccountSessions} = require('./nchat-security.cjs');
  const registration = createRegistration(options);
  const {secret, mailer} = registrationConfig();
  const rows = db.collection('account_recovery');
  const digest = (...parts) => sign(secret, 'recovery', ...parts);
  const account = uid => rows.doc(`account_${uid}`);
  const publicEndpoint = {public: true};

  // tokensValidAfterTime rotates on Firebase credential changes and refresh-token revocation.
  // Include the provider identities, original creation time and address, not just a reusable UID.
  function credential(user) {
    const providers = user.providerData.map(provider => [provider.providerId, provider.uid]).sort();
    return digest('credential', user.uid, user.email?.toLowerCase(), user.emailVerified, user.metadata.creationTime,
      user.tokensValidAfterTime, providers);
  }

  async function attempt(kind, ip) {
    if (!secret || Buffer.byteLength(secret) < 32) expired();
    await db.runTransaction(tx => charge(tx, rows, [[digest(kind, ip), 120]], Date.now()));
  }

  authPost(api, '/v2/auth/email/verify', options, async (_, body, ip) => {
    valid(exact(body, ['token']));
    await attempt('verify', ip);
    return registration.verifyLink(body.token);
  }, publicEndpoint);

  async function deliverRecovery(email, locale, requestedAt) {
    let user;
    try {
      user = await auth.getUserByEmail(email);
    } catch (error) {
      if (error.code === 'auth/user-not-found') return;
      throw error;
    }
    if (user.disabled || !uidKey(user.uid) || user.email?.toLowerCase() !== email) return;
    if (!hasProvider(user, 'password')) {
      if (hasProvider(user, 'google.com')) await mailer.sendMessage(email, transactionalEmail('googleRecovery', locale));
      return;
    }
    const token = randomBytes(32).toString('base64url');
    const ref = account(user.uid);
    const privateTokenHash = digest('reset', token);
    const stored = await db.runTransaction(async tx => {
      const previous = (await tx.get(ref)).data();
      // A slow directory lookup cannot resurrect a token after a password change or a newer request.
      if (previous?.busy || previous?.updatedAt >= requestedAt || Date.now() >= requestedAt + lifetime) return false;
      tx.set(ref, {uid: user.uid, privateTokenHash, credential: credential(user), locale,
        updatedAt: requestedAt, expiresAt: requestedAt + lifetime});
      return true;
    });
    if (!stored) return;
    try {
      await mailer.sendMessage(email, transactionalEmail('reset', locale, token));
    } catch (error) {
      await db.runTransaction(async tx => {
        if ((await tx.get(ref)).get('privateTokenHash') === privateTokenHash) tx.delete(ref);
      });
      throw error;
    }
  }

  authPost(api, '/v2/auth/password/forgot', options, async (_, body, ip) => {
    valid(exact(body, ['email', 'locale']) && ['en', 'id'].includes(body.locale));
    const email = normalize(body.email);
    if (!await registration.isReady(email)) fail('unavailable', 'delivery_unavailable');
    const requestedAt = Date.now();
    await db.runTransaction(tx => charge(tx, rows, [[digest('email', deliveryBucket(email)), 5, minute],
      [digest('network', ip), 30], [digest('sender'), 300]], requestedAt));
    // Neither Firebase lookup time, SMTP latency nor an individual recipient rejection can disclose an account.
    void deliverRecovery(email, body.locale, requestedAt).catch(() => console.error('nova_recovery_delivery_failed'));
    return {sent: true, retryAfter: 60};
  }, publicEndpoint);

  async function release(ref, busy) {
    await db.runTransaction(async tx => {
      if ((await tx.get(ref)).get('busy') !== busy) return;
      const updatedAt = Date.now();
      tx.set(ref, {updatedAt, expiresAt: updatedAt + lifetime});
    });
  }

  async function updatePassword(uid, password, {proof, claims}) {
    const ref = account(uid);
    const busy = randomUUID();
    const event = proof ? 'password_reset' : 'password_change';
    const user = await auth.getUser(uid).catch(error => {
      if (error.code === 'auth/user-not-found' && proof) expired();
      unavailable();
    });
    if (proof) {
      if (user.disabled || !user.email || !hasProvider(user, 'password') || credential(user) !== proof.credential) expired();
    } else {
      const provider = claims.firebase.sign_in_provider;
      const adding = !hasProvider(user, 'password');
      const linked = user.providerData.find(entry => entry.providerId === provider);
      if (user.disabled || !user.email || user.email.toLowerCase() !== claims.email?.toLowerCase() ||
          !['password', 'google.com'].includes(provider) || !linked ||
          (provider === 'google.com' && !claims.firebase.identities?.['google.com']?.includes(linked.uid)) ||
          (adding && (!user.emailVerified || !claims.email_verified || provider !== 'google.com'))) {
        fail('failed-precondition', 'account_changed');
      }
      await consumeReauthentication(claims);
    }
    // Consume the exact token and serialize both mutation paths before calling Firebase. Never hold a SQLite write lock over I/O.
    const at = await db.runTransaction(async tx => {
      const current = (await tx.get(ref)).data();
      const time = Date.now();
      if (proof && (current?.privateTokenHash !== proof.privateTokenHash || current.expiresAt <= time)) expired();
      if (current?.busy) fail('aborted', 'account_changed');
      // Keep only the revocation intent across a crash between Firebase and SQLite. Never persist or replay the password.
      tx.set(ref, {busy, uid, event, at: time, dueAt: time + 2 * minute});
      return time;
    });
    try {
      // Firebase Admin applies the project's trusted password hashing and password policy.
      await auth.updateUser(uid, {password});
    } catch (error) {
      if (['auth/invalid-password', 'auth/password-does-not-meet-requirements'].includes(error.code)) {
        await release(ref, busy);
        fail('invalid-argument', 'weak_password');
      }
      // An interrupted remote write can have succeeded. Fail closed and let cleanup retire pre-change sessions.
      unavailable();
    }
    const [remote, local] = await Promise.allSettled([auth.revokeRefreshTokens(uid), revokeAccountSessions(uid, event, at)]);
    if (local.status === 'fulfilled') await release(ref, busy);
    await notifyAccount(user.email, 'passwordChanged', proof?.locale);
    if (remote.status === 'rejected' || local.status === 'rejected') {
      console.error('nova_password_revocation_failed');
      unavailable();
    }
    return {updated: true, uid};
  }

  authPost(api, '/v2/auth/password/reset', options, async (_, body, ip) => {
    valid(exact(body, ['token', 'password']));
    await attempt('reset', ip);
    if (!tokenValid(body.token)) expired();
    validatePassword(body.password);
    const matches = await rows.where('privateTokenHash', '==', digest('reset', body.token)).limit(1).get();
    const proof = matches.docs[0]?.data();
    if (!proof || proof.expiresAt <= Date.now()) expired();
    return updatePassword(proof.uid, body.password, {proof});
  }, publicEndpoint);

  authPost(api, '/v2/auth/password/change', options, async (claims, body) => {
    const uid = identity(claims);
    valid(exact(body, ['password']));
    if (!claims.sessionKey || claims.firebase.sign_in_provider === 'anonymous') fail('failed-precondition', 'reauth_required');
    validatePassword(body.password);
    await db.runTransaction(tx => charge(tx, rows, [[`change_${uid}`, 12]], Date.now()));
    return updatePassword(uid, body.password, {claims});
  });

  async function sweep() {
    await db.runTransaction(async tx => {
      const stale = await tx.get(rows.where('expiresAt', '<=', Date.now()).limit(200));
      for (const doc of stale.docs) tx.delete(doc.ref);
    });
    const pending = await rows.where('dueAt', '<=', Date.now()).limit(20).get();
    for (const doc of pending.docs) {
      const {busy, uid, event, at} = doc.data();
      // Firebase already invalidates refresh tokens on a password update. Repeating that call here would kill newer logins.
      await revokeAccountSessions(uid, event, at);
      await release(doc.ref, busy);
    }
  }
  const cleanup = () => sweep().catch(() => console.error('nova_recovery_cleanup_failed'));
  void cleanup();
  const timer = setInterval(cleanup, minute).unref();
  return () => clearInterval(timer);
}

module.exports = {mountRecovery};
