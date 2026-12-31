'use strict';

const fs = require('node:fs');
const os = require('node:os');
const {spawnSync} = require('node:child_process');
const {join} = require('node:path');
const {setTimeout: delay} = require('node:timers/promises');
const {root, gatewayEnv, services, command, requireThat, network, limits, mediaConfigs,
  credentials, readEnv, containerUnit, healthUnits, firewall} = require('./runtime.cjs');
const {memory, checkCapacity} = require('./monitor.cjs');
const {gatewayHealth, mediaHealth} = require('./probes.cjs');
const system = '/etc/systemd/system';
const current = `${root}/current`;
const dropin = `${system}/nova-nchat.service.d/90-together.conf`;
const approval = '--approve-media-guard-and-restarts';
const units = services.map(name => name.includes('.') ? name : `${name}.service`);
const enabled = ['nova-janus.service', 'nova-turn.service', 'nova-together-check.timer'];
const links = new Map([[gatewayEnv, `${current}/gateway.env`], [dropin, `${current}/90-together.conf`]]);
for (const unit of units) links.set(`${system}/${unit}`, `${current}/${unit}`);
for (const unit of enabled) {
  const target = unit.endsWith('.timer') ? 'timers' : 'multi-user';
  links.set(`${system}/${target}.target.wants/${unit}`, `${system}/${unit}`);
}

function stat(path) {
  return fs.lstatSync(path, {throwIfNoEntry: false});
}

function requireTrusted(path) {
  const s = stat(path);
  requireThat(s && s.uid === 0 && !s.isSymbolicLink() && !(s.mode & 0o022), `Require trusted root-owned path: ${path}`);
}

function release(path) {
  requireThat(/^\/etc\/nova-together\/release-[A-Za-z0-9]{6}$/.test(path), 'Invalid deployment release');
  requireTrusted(path);
  return path;
}

function loaded(unit) {
  const result = spawnSync('systemctl', ['show', '--property=LoadState', '--value', unit], {encoding: 'utf8'});
  const state = result.stdout?.trim();
  requireThat(state && (result.status === 0 || (result.status === 4 && state === 'not-found')), `Unable to inspect ${unit}`);
  return state !== 'not-found';
}

function inspect() {
  if (stat(root)) requireTrusted(root);
  const active = stat(current) ? release(fs.readlinkSync(current)) : null;
  for (const [path, dest] of links) {
    const found = stat(path);
    requireThat(active ? found?.isSymbolicLink() && fs.readlinkSync(path) === dest : !found, `Unmanaged or missing path: ${path}`);
  }
  if (!active) {
    requireThat(!command('/usr/sbin/nft', 'list', 'tables').split('\n').includes('table inet nova_together'), 'Firewall guard table already in use');
    for (const unit of units) {
      requireThat(!loaded(unit), `Unexpected existing unit: ${unit}`);
    }
    const occupied = command('ss', '-H', '-lnut', '( sport = :8188 or sport = :3478 or ( sport >= :24000 and sport <= :31999 ) )');
    requireThat(!occupied, 'Media ports in use; reserve TCP 8188/3478, UDP 3478 and 24000-31999');
    const [start, end] = fs.readFileSync('/proc/sys/net/ipv4/ip_local_port_range', 'utf8').trim().split(/\s+/).map(Number);
    requireThat(start > 31999 || end < 24000, 'Media range overlaps ephemeral host ports');
    for (const id of ['55541', '55542']) {
      for (const db of ['passwd', 'group']) requireThat(spawnSync('getent', [db, id]).status === 2, `Reserve unused numeric ${db} ${id}`);
    }
    const users = command('ps', '-e', '-o', 'uid=').split(/\s+/);
    requireThat(!users.includes('55541') && !users.includes('55542'), 'Media UID already in use');
  }
  return active;
}

async function preflight(site) {
  const mem = memory();
  const disk = fs.statfsSync('/var/lib/containers');
  const cpus = os.availableParallelism();
  const freeMiB = disk.bavail * disk.bsize / 1048576;
  console.log(JSON.stringify({cpus, ...mem, freeMiB}));
  requireThat(cpus >= 2 && mem.availableMiB >= 512 && mem.swapUsedPct <= 50 && freeMiB >= 2048,
    'Insufficient safety margin: require 2 CPUs, 512 MiB available, <=50% swap used, 2 GiB free');
  requireThat(fs.existsSync('/sys/fs/cgroup/cgroup.controllers') && fs.existsSync('/sys/fs/cgroup/system.slice/memory.swap.current'), 'Require cgroup v2 with swap accounting');
  requireThat(command('ufw', 'status').startsWith('Status: active'), 'Review and enable UFW before deployment');
  requireThat(command('timedatectl', 'show', '--property=NTPSynchronized', '--value') === 'yes', 'Synchronize clock before issuing TURN credentials');
  const [, major, minor] = command('/usr/bin/podman', '--version').match(/version (\d+)\.(\d+)/) ?? [];
  requireThat(major > 3 || major === '3' && minor >= 4, 'Require rootful Podman >= 3.4');
  // nft 1.0.9 rejects the socket-backed stdin of a Node child process as a rules file.
  command('/usr/sbin/nft', '--check', firewall(site.local));
  if (site.image) {
    requireThat(/^[a-f0-9]{64}$/.test(site.image), 'Supply full local image ID without sha256:');
    const [image] = JSON.parse(command('/usr/bin/podman', 'image', 'inspect', site.image));
    requireThat(image.Id === site.image && image.Architecture === os.machine().replace('x86_64', 'amd64').replace('aarch64', 'arm64') &&
      image.Labels?.['app.nova.janus'] === '1.4.7' && image.Labels?.['app.nova.role'] === 'together', 'Wrong media image or architecture');
  }
  const pid = command('systemctl', 'show', 'nova-nchat', '--property=MainPID', '--value');
  const gatewayRoot = fs.readlinkSync(`/proc/${pid}/cwd`);
  requireThat(gatewayRoot === fs.realpathSync('/opt/nova-services/current') && fs.existsSync(`${gatewayRoot}/server/together-policy.cjs`),
    'Deploy the approved Together-aware gateway release first');
  const node = fs.readlinkSync(`/proc/${pid}/exe`);
  requireThat(/^\/opt\/node-v\d+\.\d+\.\d+-linux-(x64|arm64)\/bin\/node$/.test(node) && node === process.execPath,
    'Use the running gateway Node executable');
  await gatewayHealth();
  return inspect();
}

function stage(site, ceilings, active) {
  const env = active && readEnv();
  const files = {
    ...mediaConfigs(site, ceilings, credentials(env)), ...healthUnits(process.execPath),
    'site.json': JSON.stringify(site), 'media.nft': firewall(site.local),
    'nova-janus.service': containerUnit('janus', site.image), 'nova-turn.service': containerUnit('turn', site.image),
    '90-together.conf': `[Service]\nEnvironmentFile=${gatewayEnv}\n`,
  };
  for (const file of ['monitor.cjs', 'runtime.cjs', 'probes.cjs']) files[file] = fs.readFileSync(join(__dirname, file), 'utf8');
  if (active && Object.entries(files).every(([file, content]) => fs.readFileSync(join(active, file), 'utf8') === content)) return active;
  fs.mkdirSync(root, {mode: 0o700, recursive: true});
  const next = fs.mkdtempSync(`${root}/release-`);
  for (const [dir, gid] of [['janus', 55541], ['turn', 55542]]) {
    fs.mkdirSync(`${next}/${dir}`);
    fs.chownSync(`${next}/${dir}`, 0, gid);
    fs.chmodSync(`${next}/${dir}`, 0o750);
  }
  for (const [name, content] of Object.entries(files)) {
    const path = join(next, name);
    fs.writeFileSync(path, content, {flag: 'wx', mode: 0o600});
    if (name.includes('/')) {
      fs.chownSync(path, 0, name.startsWith('janus/') ? 55541 : 55542);
      fs.chmodSync(path, 0o440);
    }
  }
  return next;
}

async function ready(check) {
  for (let i = 0; ; i++) {
    try { return await check(); } catch (error) {
      if (i >= 8) throw error;
      await delay(1000);
    }
  }
}

function systemctl(...args) {
  command('systemctl', ...args);
}

async function activate(next, previous) {
  const site = JSON.parse(fs.readFileSync(`${next}/site.json`, 'utf8'));
  const env = readEnv(`${next}/gateway.env`);
  if (next !== previous) {
    if (previous) systemctl('stop', 'nova-together-check.timer', 'nova-together-check', 'nova-janus', 'nova-turn');
    fs.symlinkSync(next, `${root}/switch-${process.pid}`);
    fs.renameSync(`${root}/switch-${process.pid}`, current);
    if (!previous) for (const [path, dest] of links) fs.symlinkSync(dest, path);
    systemctl('daemon-reload');
    systemctl('restart', 'nova-media-guard');
    systemctl('start', 'nova-janus', 'nova-turn');
    await ready(() => mediaHealth(env, site));
    systemctl('restart', 'nova-nchat');
    await ready(() => gatewayHealth(env));
    systemctl('start', 'nova-together-check.timer');
  } else {
    await Promise.all([mediaHealth(env, site), gatewayHealth(env)]);
  }
  for (const service of enabled) systemctl('is-active', '--quiet', service);
}

async function remove() {
  // Only unlink our own links; do not touch gateway code, unrelated drop-ins or DB state.
  for (const unit of [...units].reverse()) {
    if (stat(`${system}/${unit}`) && loaded(unit)) systemctl('stop', unit);
  }
  for (const [path, dest] of links) if (stat(path)?.isSymbolicLink() && fs.readlinkSync(path) === dest) fs.unlinkSync(path);
  if (stat(current)) fs.unlinkSync(current);
  systemctl('daemon-reload');
  systemctl('restart', 'nova-nchat');
  await ready(() => gatewayHealth());
  if (command('/usr/sbin/nft', 'list', 'tables').split('\n').includes('table inet nova_together')) {
    command('/usr/sbin/nft', 'delete', 'table', 'inet', 'nova_together');
  }
}

async function main(argv) {
  const [mode, device, local, external, image, peers, rooms, quality, evidence] = argv;
  if (mode === 'guard' && argv.length === 4) {
    process.stdout.write(firewall(network(device, local, external).local));
    return;
  }
  requireThat(process.platform === 'linux' && process.getuid() === 0 && Number(process.versions.node.split('.')[0]) >= 22,
    'Requires Linux root and Node 22+');
  process.umask(0o077);
  process.env.PATH = '/usr/sbin:/usr/bin:/sbin:/bin';
  process.env.LC_ALL = 'C';
  if (mode === 'preflight' && [4, 5].includes(argv.length)) {
    await preflight({...network(device, local, external), image});
    console.log('Local checks passed; cloud NAT, firewall and capacity still require verification.');
    return;
  }
  requireThat(argv.at(-1) === approval && ['staging', 'production', 'rollback'].includes(mode), 'Expected staging, production, or rollback with explicit approval');
  if (mode === 'staging') requireThat(process.env.NOVA_ISOLATED_STAGING === '1', 'Staging enables unmeasured limits. Require NOVA_ISOLATED_STAGING=1 on a separate, access-restricted staging node');
  if (process.env.NOVA_TOGETHER_LOCKED !== '1') {
    const child = spawnSync('flock', ['-n', '/run/lock/nova-updates.lock', process.execPath, __filename, ...argv],
      {stdio: 'inherit', env: {...process.env, NOVA_TOGETHER_LOCKED: '1'}});
    requireThat(child.status === 0, 'Deployment failed or gateway release lock is held');
    return;
  }
  for (const path of [__dirname, __filename, ...['monitor.cjs', 'runtime.cjs', 'probes.cjs'].map(f => join(__dirname, f))]) requireTrusted(path);
  let previous, next;
  if (mode === 'rollback') {
    requireThat(argv.length === 3, 'rollback requires previous release path or off');
    previous = inspect();
    requireThat(previous, 'No managed media release');
    if (device === 'off') return remove();
    next = release(device);
  } else {
    requireThat(image && argv.length === (mode === 'staging' ? 9 : 10), 'Expected DEVICE LOCAL PUBLIC IMAGE_ID PEERS ROOMS QUALITY [TRIAL_JSON] approval');
    const site = {...network(device, local, external), image, mode};
    const ceilings = limits(peers, rooms, quality);
    previous = await preflight(site);
    if (previous) requireThat(JSON.parse(fs.readFileSync(`${previous}/site.json`, 'utf8')).mode === mode, 'Staging and production must use separate nodes');
    if (mode === 'production') {
      requireTrusted(evidence);
      const report = JSON.parse(fs.readFileSync(evidence, 'utf8'));
      const age = Date.now() - Date.parse(report.started);
      requireThat(age >= report.elapsedSeconds * 1000 && age < 7 * 86400000 && report.image === image && report.cpus <= os.availableParallelism() &&
        report.ramMiB <= os.totalmem() / 1048576, 'Need recent trial with same image and comparable or smaller hardware');
      checkCapacity(report, ceilings);
    }
    fs.mkdirSync(`${system}/nova-nchat.service.d`, {recursive: true, mode: 0o755});
    requireTrusted(`${system}/nova-nchat.service.d`);
    next = stage(site, ceilings, previous);
  }
  console.log(`Previous: ${previous ?? 'off'}; target: ${next}`);
  try {
    await activate(next, previous);
  } catch (error) {
    if (next !== previous) {
      console.error('Activation failed; restoring previous media configuration');
      if (previous) await activate(previous, next);
      else await remove();
    }
    throw error;
  }
  console.log('Local service checks passed. Verify external ICE, relay and playback before opening access.');
}

main(process.argv.slice(2)).catch(error => {
  console.error('nova_together_deploy:', error.message);
  process.exitCode = 1;
});
