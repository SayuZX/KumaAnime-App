'use strict';

const {createHash} = require('node:crypto');
const {OAuth2Client} = require('google-auth-library');
const {exact, valid, fail, text, https, uidKey, FieldValue} = require('./nova-access-common.cjs');
const {authPost, assertRegistrationProven, normalize} = require('./registration.cjs');
const {notifyAccount} = require('./registration-mail.cjs');
const {registrationPrivacyDefaults} = require('./nchat-settings.cjs');
const {sessionState, consumeReauthentication, revokeAccountSessions} = require('./nchat-security.cjs');

const providerId = 'google.com';
const provider = user => user.providerData.find(entry => entry.providerId === providerId);
const hasPassword = user => user.providerData.some(entry => entry.providerId === 'password');
const hash = value => createHash('sha256').update(value).digest('hex');
const mismatch = () => fail('failed-precondition', 'google_mismatch');
const unavailable = () => fail('unavailable', 'identity_unavailable');
const invalid = () => fail('unauthenticated', 'invalid_google_token');

// Never use tokeninfo or decode an unverified JWT. The verifier caches Google's rotating certificates.
function googleVerifier(audience = process.env.NOVA_GOOGLE_CLIENT_ID) {
  const client = new OAuth2Client();
  return async idToken => {
    if (!audience || !/^\d+-[\w-]+\.apps\.googleusercontent\.com$/.test(audience)) {
      fail('unavailable', 'google_unavailable');
    }
    if (typeof idToken !== 'string' || idToken.length > 7500 || !/^[\w-]+\.[\w-]+\.[\w-]+$/.test(idToken)) invalid();
    const ticket = await client.verifyIdToken({idToken, audience}).catch(error => {
      // SDK errors can include the complete token. Never propagate them to the gateway logger.
      if (error.code || error.response) unavailable();
      invalid();
    });
    const payload = ticket.getPayload();
    const now = Math.floor(Date.now() / 1000);
    if (!payload || typeof payload.sub !== 'string' || !/^[\w.-]{1,255}$/.test(payload.sub) ||
        !['https://accounts.google.com', 'accounts.google.com'].includes(payload.iss) || payload.aud !== audience ||
        !Number.isSafeInteger(payload.exp) || payload.exp <= now || !Number.isSafeInteger(payload.iat) || payload.iat > now + 60) invalid();
    const email = normalize(payload.email);
    const authoritative = payload.email_verified === true && (email.endsWith('@gmail.com') ||
      (typeof payload.hd === 'string' && payload.hd.trim().length > 0));
    const name = text(payload.name, 256) && !payload.name.includes('@')
      ? Array.from(payload.name.replace(/\s+/gu, ' ').trim()).slice(0, 24).join('') : '';
    const photo = https(payload.picture, 2048) && /^lh\d+\.googleusercontent\.com$/i.test(new URL(payload.picture).hostname)
      ? payload.picture : '';
    return {sub: payload.sub, email, authoritative, name, photo};
  };
}

async function lookup(request) {
  try { return await request; } catch (error) {
    if (error.code === 'auth/user-not-found') return null;
    unavailable();
  }
}

function mountGoogle(api, options) {
  const {auth, db} = options;
  const verify = googleVerifier();
  const security = uid => db.doc(`nchat_security/${uid}`);
  const bySubject = sub => lookup(auth.getUserByProviderUid(providerId, sub));
  const byEmail = email => lookup(auth.getUserByEmail(email));
  const byUid = uid => lookup(auth.getUser(uid));
  const requests = new Set();

  async function mutate(uid, subject, operation) {
    // The gateway is single-writer per process; Firebase additionally enforces unique email and provider UID.
    if (requests.has(uid) || requests.has(subject)) fail('aborted', 'account_changed');
    requests.add(uid);
    requests.add(subject);
    try { return await operation(); } finally {
      requests.delete(uid);
      requests.delete(subject);
    }
  }

  async function attach(uid, google, registering) {
    const {sub, email, name, photo} = google;
    const subject = hash(sub);
    const ref = security(uid);
    await db.runTransaction(async tx => {
      const state = sessionState((await tx.get(ref)).data());
      if (state.deleted || state.deleting || state.googleSubject) mismatch();
      const profile = (await tx.get(db.doc(`users/${uid}`))).data();
      if (registering ? profile?.anonymous === false : profile?.anonymous !== false) mismatch();
      if (registering && !google.authoritative) await assertRegistrationProven({db, tx, uid, claims: {email}});
      // A crash after Firebase accepts the link must be recoverable, but a Firebase auto-merge is not a Nova grant.
      tx.set(ref, {...state, pendingGoogle: subject});
    });
    const linked = await auth.updateUser(uid, {
      providerToLink: {providerId, uid: sub, email, ...(name && {displayName: name})},
      ...(registering && {email, emailVerified: true, ...(name && {displayName: name}), ...(photo && {photoURL: photo})}),
    }).catch(error => {
      if (['auth/email-already-exists', 'auth/uid-already-exists', 'auth/credential-already-in-use',
        'auth/federated-user-id-already-linked'].includes(error.code)) mismatch();
      unavailable();
    });
    if (provider(linked)?.uid !== sub || linked.disabled) mismatch();
    return linked;
  }

  async function synchronize(user, google, locale) {
    const {uid} = user;
    if (!uidKey(uid) || user.disabled || provider(user)?.uid !== google.sub) mismatch();
    const ref = security(uid);
    const profile = db.doc(`users/${uid}`);
    const settings = db.doc(`users/${uid}/nchatSettings/account`);
    const subject = hash(google.sub);
    const result = await db.runTransaction(async tx => {
      const [session, document] = await tx.getAll(ref, profile);
      const state = sessionState(session.data());
      const previous = document.data();
      const connected = state.googleSubject === subject;
      if (state.deleting || state.deleted || (!connected && state.pendingGoogle !== subject &&
          !(previous?.provider === providerId && !state.googleSubject && !state.googleDisconnected))) mismatch();
      const fresh = !previous || previous.anonymous === true;
      if (fresh) {
        if (!user.emailVerified || user.email?.toLowerCase() !== google.email || hasPassword(user)) mismatch();
        const time = FieldValue.serverTimestamp();
        const reservations = await tx.get(db.collection('usernames').where('uid', '==', uid));
        const privacy = await tx.get(settings);
        for (const row of reservations.docs) tx.delete(row.ref);
        if (!privacy.exists) tx.create(settings, {version: 1, revision: 1, values: registrationPrivacyDefaults});
        const avatar = previous?.photoURL || previous?.avatarUrl || previous?.avatar || google.photo;
        tx.set(profile, {uid, anonymous: false, provider: providerId, role: 'member', edition: 'Member',
          email: user.email, username: '', nickname: google.name, displayName: google.name,
          avatar, photoURL: avatar, avatarUrl: avatar, status: 'Unverified',
          ...(google.photo && {googlePhotoUrl: google.photo}),
          badge: '', badges: ['MEMBER'], permissions: [], createdAt: previous?.createdAt ?? time, updatedAt: time,
          lastActive: time, nchatSetup: 'profile', nchatPrefs: {showOnline: false, showLastSeen: false, sendReadReceipts: false},
          ...(previous?.nchatSetupName && {nchatSetupName: FieldValue.delete()}),
          ...(previous?.nchatSetupHandle && {nchatSetupHandle: FieldValue.delete()})}, {merge: true});
      }
      // Keep the verified picture as an owner-only choice, never as a login-time override.
      if (!fresh && google.photo && google.photo !== previous.googlePhotoUrl) {
        tx.update(profile, {googlePhotoUrl: google.photo});
      }
      if (!connected) {
        state.googleSubject = subject;
        delete state.googleDisconnected;
        delete state.pendingGoogle;
        state.activity.unshift({event: 'google_connected', device: 'Nova', at: Date.now()});
        state.activity.length = Math.min(30, state.activity.length);
        tx.set(ref, state);
      }
      return {fresh, connected, needsProfile: fresh || !previous.username};
    });
    if (!result.connected && user.emailVerified && user.email) {
      void notifyAccount(user.email, result.fresh ? 'welcome' : 'googleConnected', locale);
    }
    return {status: 'ready', uid, needsProfile: result.needsProfile};
  }

  authPost(api, '/v2/auth/google', options, async (claims, body) => {
    valid(exact(body, ['idToken', 'locale']) && ['en', 'id'].includes(body.locale));
    if (claims.firebase.sign_in_provider !== 'anonymous') mismatch();
    const google = await verify(body.idToken);
    return mutate(claims.uid, hash(google.sub), async () => {
      const existing = await bySubject(google.sub);
      if (existing) return synchronize(existing, google, body.locale);
      if (!google.authoritative) {
        try {
          await db.runTransaction(tx => assertRegistrationProven({db, tx, uid: claims.uid, claims: {email: google.email}}));
        } catch (error) {
          if (error.message === 'verification_required') return {status: 'verify', email: google.email};
          throw error;
        }
      }
      if (await byEmail(google.email)) return {status: 'link', email: google.email};
      const guest = await byUid(claims.uid);
      if (!guest || guest.disabled || guest.email || guest.phoneNumber || guest.providerData.length) mismatch();
      const user = await attach(guest.uid, google, true);
      return synchronize(user, google, body.locale);
    });
  });

  async function passwordOwner(claims) {
    if (claims.firebase.sign_in_provider !== 'password' || !claims.sessionKey) fail('failed-precondition', 'reauth_required');
    const user = await byUid(claims.uid);
    if (!user || user.disabled || !hasPassword(user) || !user.emailVerified || !claims.email_verified ||
        !user.email || user.email.toLowerCase() !== claims.email?.toLowerCase()) mismatch();
    return user;
  }

  authPost(api, '/v2/auth/google/link', options, async (claims, body) => {
    valid(exact(body, ['idToken', 'locale']) && ['en', 'id'].includes(body.locale));
    const google = await verify(body.idToken);
    return mutate(claims.uid, hash(google.sub), async () => {
      const owner = await passwordOwner(claims);
      if (google.email !== owner.email.toLowerCase() || provider(owner) || await bySubject(google.sub)) mismatch();
      await consumeReauthentication(claims);
      const linked = await attach(owner.uid, google, false);
      await synchronize(linked, google, body.locale);
      return {linked: true};
    });
  });

  authPost(api, '/v2/auth/google/unlink', options, async (claims, body) => {
    valid(exact(body, ['locale']) && ['en', 'id'].includes(body.locale));
    const user = await passwordOwner(claims);
    const sub = provider(user)?.uid;
    if (!sub) mismatch();
    return mutate(user.uid, hash(sub), async () => {
      await consumeReauthentication(claims);
      const unlinked = await auth.updateUser(user.uid, {providersToUnlink: [providerId]}).catch(unavailable);
      if (!hasPassword(unlinked) || provider(unlinked)) mismatch();
      await db.runTransaction(async tx => {
        const ref = security(user.uid);
        const state = (await tx.get(ref)).data();
        if (!state || state.deleted || state.deleting) mismatch();
        const profile = db.doc(`users/${user.uid}`);
        const previous = await tx.get(profile);
        tx.update(ref, {googleSubject: FieldValue.delete(), pendingGoogle: FieldValue.delete(), googleDisconnected: true});
        tx.update(profile, {googlePhotoUrl: FieldValue.delete(),
          ...(previous.get('provider') === providerId && {provider: 'password'})});
      });
      await Promise.all([auth.revokeRefreshTokens(user.uid), revokeAccountSessions(user.uid, 'google_disconnected')]);
      void notifyAccount(user.email, 'googleDisconnected', body.locale);
      return {unlinked: true};
    });
  });
}

module.exports = {googleVerifier, mountGoogle};
