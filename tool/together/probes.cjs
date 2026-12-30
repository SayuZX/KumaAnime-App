'use strict';

const {randomUUID, randomBytes} = require('node:crypto');
const {createSocket} = require('node:dgram');
const {once} = require('node:events');
const {requireThat, command, janusUrl} = require('./runtime.cjs');

async function janusRooms(env, binding) {
  const ws = new WebSocket(janusUrl, 'janus-protocol');
  let session;
  const request = (janus, fields = {}) => new Promise((resolve, reject) => {
    const transaction = randomUUID();
    const fail = () => {
      clearTimeout(timer);
      reject(new Error(`Janus ${janus} failed`));
    };
    const timer = setTimeout(fail, 3000);
    ws.onerror = ws.onclose = fail;
    ws.onmessage = ({data}) => {
      let message;
      try { message = JSON.parse(data); } catch { return fail(); }
      if (message.transaction !== transaction || message.janus === 'ack') return;
      clearTimeout(timer);
      if (message.janus === 'error') fail();
      else resolve(message);
    };
    ws.send(JSON.stringify({janus, transaction, session_id: session, apisecret: env.NOVA_JANUS_SECRET, ...fields}));
  });
  try {
    await once(ws, 'open', {signal: AbortSignal.timeout(3000)});
    const info = await request('info');
    requireThat(info.api_secret && info.version_string === '1.4.7' && info['local-ip'] === binding.local &&
      (binding.local === binding.external || info['public-ip'] === binding.external) &&
      Object.keys(info.plugins).join() === 'janus.plugin.videoroom' &&
      Object.keys(info.transports).join() === 'janus.transport.websockets', 'Unexpected Janus configuration');
    session = (await request('create')).data.id;
    const handle = (await request('attach', {plugin: 'janus.plugin.videoroom'})).data.id;
    async function query(body) {
      const response = await request('message', {handle_id: handle, body});
      return response.plugindata.data;
    }
    const {list} = await query({request: 'list', admin_key: env.NOVA_JANUS_ADMIN_KEY});
    requireThat(Array.isArray(list), 'Private VideoRoom inventory unavailable');
    const sizes = [];
    let otherRooms = 0;
    for (const room of list) {
      if (room.num_participants === 0) continue;
      if (room.description !== 'Nova Together') { otherRooms++; continue; }
      requireThat(room.is_private && room.pin_required && room.require_pvtid, 'Unprotected Together room');
      const result = await query({request: 'listparticipants', room: room.room});
      if (result.error_code === 426) continue; // Room closed between the two reads.
      requireThat(Array.isArray(result.participants), 'Cannot measure publishing sessions');
      const publishers = result.participants.filter(p => p.publisher).length;
      if (publishers) sizes.push(publishers);
    }
    await request('destroy');
    return {sizes: sizes.sort((a, b) => a - b), otherRooms, inventory: list.length};
  } finally {
    ws.close();
  }
}

// RFC 8489 Binding and RFC 8656 Allocate challenge. Never supply credentials or create a relay allocation.
async function checkTurn(local) {
  const udp = createSocket('udp4');
  try {
    udp.connect(3478, local);
    await once(udp, 'connect', {signal: AbortSignal.timeout(2000)});
    for (const [type, expected] of [[1, 0x101], [3, 0x113]]) {
      const transaction = randomBytes(12);
      const packet = Buffer.concat([Buffer.from([0, type, 0, type === 3 ? 8 : 0, 0x21, 0x12, 0xa4, 0x42]),
        transaction, type === 3 ? Buffer.from([0, 25, 0, 4, 17, 0, 0, 0]) : Buffer.alloc(0)]);
      const response = once(udp, 'message', {signal: AbortSignal.timeout(2000)});
      udp.send(packet);
      const [reply] = await response;
      requireThat(reply.readUInt16BE() === expected && reply.subarray(8, 20).equals(transaction), 'Unexpected STUN/TURN reply');
      if (type === 3) {
        let unauthorized = false;
        for (let i = 20; i + 8 <= reply.length; i += 4 + ((reply.readUInt16BE(i + 2) + 3) & ~3)) {
          if (reply.readUInt16BE(i) === 9) unauthorized = reply[i + 6] === 4 && reply[i + 7] === 1;
        }
        requireThat(unauthorized, 'TURN not issuing 401 challenge');
      }
    }
  } finally {
    udp.close();
  }
}

async function mediaHealth(env, binding) {
  const sockets = new Set(command('ss', '-H', '-lnt', '( sport = :8188 or sport = :3478 )').split('\n').map(l => l.trim().split(/\s+/)[3]));
  const udp = command('ss', '-H', '-lnu', 'sport = :3478').split('\n').map(l => l.trim().split(/\s+/)[3]);
  requireThat(udp.every(address => address === `${binding.local}:3478`), 'Unsafe or missing TURN UDP listener');
  requireThat(sockets.size === 2 && sockets.has('127.0.0.1:8188') && sockets.has(`${binding.local}:3478`), 'Unsafe or missing listener');
  command('/usr/sbin/nft', 'list', 'table', 'inet', 'nova_together');
  const [rooms] = await Promise.all([janusRooms(env, binding), checkTurn(binding.local)]);
  return rooms;
}

async function gatewayHealth(env) {
  const reply = await fetch('http://127.0.0.1:3087/health', {signal: AbortSignal.timeout(3000), redirect: 'error'});
  const health = await reply.json();
  requireThat(reply.ok && health.ok === true && health.service === 'nova-nchat', 'NChat unavailable');
  if (env) {
    const pid = command('systemctl', 'show', 'nova-nchat', '--property=MainPID', '--value');
    const values = new Set(require('node:fs').readFileSync(`/proc/${pid}/environ`, 'utf8').split('\0'));
    requireThat(Object.entries(env).every(([key, value]) => values.has(`${key}=${value}`)), 'Gateway did not load the media environment');
  }
}

module.exports = {janusRooms, mediaHealth, gatewayHealth};
