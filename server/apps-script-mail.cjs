'use strict';

const {createHmac, randomUUID} = require('node:crypto');
const {readFileSync} = require('node:fs');
const {join} = require('node:path');

function appsScriptSender({deployment, key}, mailbox, request = fetch) {
  if (typeof deployment !== 'string' || !/^AKfycb[A-Za-z0-9_-]{32,180}$/.test(deployment) ||
      typeof key !== 'string' || !/^[a-f0-9]{64}$/.test(key)) throw Error('invalid_apps_script_configuration');
  const endpoint = `https://script.google.com/macros/s/${deployment}/exec?nova_mail=v1`;

  async function submit(job, signal) {
    const payload = JSON.stringify({version: 1, time: Date.now(), ...job});
    const mac = createHmac('sha256', key).update(payload).digest('hex');
    const response = await request(endpoint, {method: 'POST', signal, redirect: 'manual',
      headers: {'Content-Type': 'application/json'}, body: JSON.stringify({payload, mac})});
    // ContentService redirects to a one-time response. Never replay the original POST or forward its body.
    await response.body?.cancel();
    if (![302, 303].includes(response.status)) throw Error('unexpected_response');
    const target = new URL(response.headers.get('location'));
    if (target.origin !== 'https://script.googleusercontent.com' || target.username || target.password ||
        target.pathname !== '/macros/echo') throw Error('invalid_redirect');
    const result = await request(target, {method: 'GET', signal, redirect: 'error'});
    if (!result.ok || !result.headers.get('content-type')?.toLowerCase().startsWith('application/json')) {
      await result.body?.cancel();
      throw Error('invalid_response');
    }
    const reply = await result.json();
    if (reply?.id !== job.id || !Number.isSafeInteger(reply.remaining) || reply.remaining < 0) throw Error('invalid_reply');
    return reply;
  }

  async function probe() {
    try {
      const reply = await submit({action: 'quota', id: randomUUID()}, AbortSignal.timeout(6500));
      return reply.status === 'quota' && reply.remaining > 0;
    } catch {
      return false;
    }
  }

  async function deliver(to, {subject, text, html}, id, signal) {
    if (!mailbox(to)) throw Error('delivery_unavailable');
    try {
      const reply = await submit({action: 'send', id, to, subject, text, html}, signal);
      if (reply.status === 'sent') return reply.remaining;
    } catch {
      // A provider error can contain a redirect token or the recipient. The send may have been accepted.
    }
    throw Error('delivery_unavailable');
  }
  return {probe, deliver};
}

function appsScriptConfig(dir, mailbox, mailer) {
  const {secret} = JSON.parse(readFileSync(join(dir, 'registration.json'), 'utf8'));
  if (typeof secret !== 'string' || Buffer.byteLength(secret) < 32) throw Error('invalid_secret');
  const config = JSON.parse(readFileSync(join(dir, 'apps-script-mail.json'), 'utf8'));
  const {probe, deliver} = appsScriptSender(config, mailbox);
  // An uncached quota check and the send share the app's 15-second registration window.
  return {secret, mailer: mailer(probe, deliver, {readyMs: 60_000, timeoutMs: 7000})};
}

module.exports = {appsScriptConfig, appsScriptSender};
