'use strict';

const {randomBytes} = require('node:crypto');
const {isIPv4} = require('node:net');
const {networkInterfaces} = require('node:os');
const {readFileSync} = require('node:fs');
const {execFileSync} = require('node:child_process');

const gatewayEnv = '/etc/nova-nchat/together';
const root = '/etc/nova-together';
const janusUrl = 'ws://127.0.0.1:8188';
const services = ['nova-media-guard', 'nova-janus', 'nova-turn', 'nova-together-check', 'nova-together-check.timer'];
const secretNames = ['NOVA_JANUS_SECRET', 'NOVA_JANUS_ADMIN_KEY', 'NOVA_TURN_SECRET'];

function requireThat(condition, message) {
  if (!condition) throw new Error(message);
}

function number(value, min, max, name) {
  requireThat(/^\d+$/.test(value) && value >= min && value <= max, `Expected ${name}: ${min}..${max}`);
  return Number(value);
}

function network(device, local, external) {
  requireThat(/^[a-zA-Z0-9_.-]{1,15}$/.test(device) && isIPv4(local) && isIPv4(external), 'Expected interface, bound IPv4, static public IPv4');
  requireThat(!/^(127\.|169\.254\.|0\.)/.test(local), 'Expected a non-loopback, non-link-local media address');
  const [a, b, c] = external.split('.').map(Number);
  requireThat(a > 0 && a < 224 && ![10, 127].includes(a) && !(a === 100 && b >= 64 && b <= 127) &&
    !(a === 169 && b === 254) && !(a === 172 && b >= 16 && b <= 31) &&
    !(a === 192 && (b === 168 || b === 0 && [0, 2].includes(c))) &&
    !(a === 198 && ([18, 19].includes(b) || b === 51 && c === 100)) &&
    !(a === 203 && b === 0 && c === 113), 'Expected routable public IPv4');
  requireThat(networkInterfaces()[device]?.some(n => n.address === local && !n.internal), 'Local IPv4 not bound to interface');
  return {device, local, external};
}

function limits(peerCount, roomCount, maxQuality) {
  const peers = number(peerCount, 2, 12, 'participants');
  const rooms = number(roomCount, 1, 256, 'rooms');
  const quality = number(maxQuality, 0, 4, 'quality');
  const allocations = peers * rooms * 4 + 16;
  requireThat(allocations <= 4000, 'Insufficient TURN relay ports for reconnect headroom');
  return {peers, rooms, quality, allocations};
}

function credentials(previous) {
  const secrets = {};
  for (const name of secretNames) {
    secrets[name] = previous ? previous[name] : randomBytes(32).toString('hex');
    requireThat(/^[a-f0-9]{64}$/.test(secrets[name]), 'Invalid existing media credentials; recover a known good release');
  }
  requireThat(new Set(Object.values(secrets)).size === secretNames.length, 'Media credentials must be independent');
  return secrets;
}

function readEnv(path = gatewayEnv) {
  const fields = Object.fromEntries(readFileSync(path, 'utf8').trim().split('\n').map(line => {
    const i = line.indexOf('=');
    return [line.slice(0, i), line.slice(i + 1)];
  }));
  credentials(fields);
  requireThat(fields.NOVA_JANUS_URL === janusUrl, 'Only the local SFU may be monitored');
  return fields;
}

function mediaConfigs({local, external}, {peers, rooms, quality, allocations}, secrets) {
  const nat = local !== external;
  return {
    'gateway.env': Object.entries({
      NOVA_JANUS_URL: janusUrl, ...secrets,
      NOVA_TURN_URLS: `turn:${external}:3478?transport=udp,turn:${external}:3478?transport=tcp`,
      NOVA_STUN_URLS: `stun:${external}:3478`,
      NOVA_ROOM_MAX_PARTICIPANTS: peers, NOVA_ROOM_MAX_CONCURRENT: rooms, NOVA_ROOM_MAX_QUALITY: quality,
    }).map(([key, value]) => `${key}=${value}\n`).join(''),
    'janus/janus.jcfg': `general: {
  interface = "${local}"
  api_secret = "${secrets.NOVA_JANUS_SECRET}"
  restrict_info_api = true
  debug_level = 3
  debug_colors = false
  session_timeout = 60
  event_loops = 2
}
media: {
  ipv6 = false
  rtp_port_range = "24000-27999"
}
nat: {
  ice_enforce_list = "${local}"
  full_trickle = false
  ice_lite = false
  ice_tcp = false
  ignore_mdns = true
${nat ? `  nat_1_1_mapping = "${external}"\n  keep_private_host = true\n` : ''}}
`,
    'janus/janus.plugin.videoroom.jcfg': `general: {
  admin_key = "${secrets.NOVA_JANUS_ADMIN_KEY}"
  lock_rtp_forward = true
}
`,
    'janus/janus.transport.websockets.jcfg': `general: {
  ws = true
  ws_port = 8188
  ws_ip = "127.0.0.1"
  ws_acl = "127.0.0.1"
  wss = false
  json = "compact"
}
admin: {
  admin_ws = false
  admin_wss = false
}
`,
    'turn/turnserver.conf': `listening-ip=${local}
relay-ip=${local}
${nat ? `external-ip=${external}/${local}\n` : ''}listening-port=3478
min-port=28000
max-port=31999
realm=nova-together
fingerprint
use-auth-secret
static-auth-secret=${secrets.NOVA_TURN_SECRET}
user-quota=8
total-quota=${allocations}
relay-threads=1
no-tcp-relay
no-tls
no-dtls
no-cli
no-multicast-peers
no-software-attribute
denied-peer-ip=0.0.0.0-255.255.255.255
allowed-peer-ip=${local}
userdb=/tmp/turndb
pidfile=/tmp/turn.pid
log-file=stdout
`,
  };
}

function containerUnit(name, image) {
  const janus = name === 'janus';
  const uid = janus ? 55541 : 55542;
  const memory = janus ? '192m' : '96m';
  const command = janus ? '/opt/janus/bin/janus -F /config -C /config/janus.jcfg' : '/usr/bin/turnserver -c /config/turnserver.conf';
  return `[Unit]
Description=Nova Together ${name}
After=network-online.target nova-media-guard.service
Requires=nova-media-guard.service
Wants=network-online.target
StartLimitIntervalSec=300
StartLimitBurst=5

[Service]
RuntimeDirectory=nova-${name}
ExecStartPre=/usr/sbin/nft list table inet nova_together
ExecStart=/usr/bin/podman run --rm --pull=never --network=host --read-only --cap-drop=all \\
  --security-opt=no-new-privileges --user=${uid}:${uid} --pids-limit=128 --memory=${memory} --memory-swap=${janus ? '208m' : '112m'} \\
  --ulimit=nofile=8192:8192 --ulimit=core=0:0 --log-driver=journald --cidfile=%t/nova-${name}/id \\
  -v ${root}/current/${name}:/config:ro ${image} ${command}
ExecStop=-/usr/bin/podman stop --ignore --time 10 --cidfile=%t/nova-${name}/id
ExecStopPost=-/usr/bin/podman rm --force --ignore --cidfile=%t/nova-${name}/id
ExecStopPost=-/usr/bin/rm -f %t/nova-${name}/id
KillMode=mixed
TimeoutStopSec=30
Restart=always
RestartSec=5
LimitCORE=0

[Install]
WantedBy=multi-user.target
`;
}

function healthUnits(node) {
  return {
    'nova-media-guard.service': `[Unit]
Description=Restrict Nova SFU and TURN destinations
After=ufw.service nftables.service
Before=nova-janus.service nova-turn.service

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/usr/sbin/nft -f ${root}/current/media.nft
`,
    'nova-together-check.service': `[Unit]
Description=Check Nova Together SFU and relay
After=nova-janus.service nova-turn.service nova-nchat.service

[Service]
Type=oneshot
ExecStart=${node} ${root}/current/monitor.cjs health
TimeoutStartSec=30
NoNewPrivileges=yes
ProtectSystem=strict
ProtectHome=yes
PrivateTmp=yes
PrivateDevices=yes
CapabilityBoundingSet=CAP_NET_ADMIN
RestrictAddressFamilies=AF_INET AF_INET6 AF_UNIX AF_NETLINK
LimitCORE=0
`,
    'nova-together-check.timer': `[Unit]
Description=Check Nova Together every two minutes

[Timer]
OnBootSec=90s
OnUnitActiveSec=120s
AccuracySec=10s

[Install]
WantedBy=timers.target
`,
  };
}

function firewall(local) {
  return `add table inet nova_together
delete table inet nova_together
table inet nova_together {
  chain ingress {
    type filter hook input priority -10; policy accept;
    iifname != "lo" tcp dport 8188 drop
    iifname != "lo" udp dport 28000-31999 drop
  }
  chain egress {
    type filter hook output priority -10; policy accept;
    meta skuid 55542 udp sport 28000-31999 ip daddr ${local} udp dport 24000-27999 accept
    meta skuid 55542 udp sport 28000-31999 drop
    meta skuid 55541 ip daddr ${local} udp dport 28000-31999 accept
    meta skuid 55541 udp dport 0-1023 drop
    meta skuid 55541 meta l4proto udp meta nfproto ipv6 drop
    meta skuid 55541 meta l4proto udp ip daddr ${local} drop
    meta skuid 55541 meta l4proto udp ip daddr { 0.0.0.0/8, 10.0.0.0/8, 100.64.0.0/10, 127.0.0.0/8, 169.254.0.0/16, 172.16.0.0/12, 192.168.0.0/16, 224.0.0.0/3 } drop
  }
}
`;
}

function command(program, ...args) {
  return execFileSync(program, args, {encoding: 'utf8', stdio: ['ignore', 'pipe', 'inherit'], timeout: 90000}).trim();
}

module.exports = {gatewayEnv, root, janusUrl, services, requireThat, number, network, limits, credentials, readEnv,
  mediaConfigs, containerUnit, healthUnits, firewall, command};
