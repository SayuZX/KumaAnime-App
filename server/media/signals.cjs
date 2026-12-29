'use strict';

const {allow, valid, integer, text, exact, map} = require('../nova-access-common.cjs');
const {notReady, isSender} = require('./access.cjs');
const {busy} = require('./policy.cjs');

function validate(signal, sender) {
  valid(map(signal));
  switch (signal.type) {
    case 'offer': case 'answer':
      allow(sender === (signal.type === 'offer'));
      valid(exact(signal, ['type','sdp']) && text(signal.sdp, 32768) && signal.sdp.trim());
      break;
    case 'ice':
      valid(exact(signal, ['type','candidate','sdpMid','sdpMLineIndex']) && text(signal.candidate, 4096) &&
        signal.candidate.trim() && text(signal.sdpMid, 128) && integer(signal.sdpMLineIndex, 0, 65535));
      break;
    case 'decline': valid(exact(signal, ['type'])); break;
    default: valid(false);
  }
}

async function signaling({store, access}, actor, item, action, data) {
  const sender = isSender(item, actor);
  allow(sender || store.receiver(item.id, actor.device)?.uid === actor.uid);
  if (item.state !== 'direct') notReady('media_signaling_closed');
  await access.visible(item, actor.uid, true, actor.device);
  const {statement} = store;
  if (action === 'signals') {
    valid(integer(data.after, 0, Number.MAX_SAFE_INTEGER));
    const rows = statement(`SELECT seq,payload FROM signals WHERE id=? AND device<>? AND seq>? ORDER BY seq LIMIT 32`)
      .all(item.id, actor.device, data.after);
    return {items: rows.map(row => ({seq: row.seq, signal: JSON.parse(row.payload)}))};
  }
  validate(data.signal, sender);
  const payload = JSON.stringify(data.signal);
  const prior = statement('SELECT seq FROM signals WHERE id=? AND device=? AND payload=?').get(item.id, actor.device, payload);
  if (prior) return {seq: prior.seq};
  const {n, bytes} = statement('SELECT count(*) n,coalesce(sum(length(payload)),0) bytes FROM signals WHERE id=?').get(item.id);
  if (n >= 160 || bytes + Buffer.byteLength(payload) > 256 * 1024) busy('media_signal_limit');
  const row = statement('INSERT INTO signals(id,device,payload,at) VALUES(?,?,?,?)').run(item.id, actor.device, payload, Date.now());
  store.touch(item.id);
  return {seq: row.lastInsertRowid};
}

module.exports = {signaling};
