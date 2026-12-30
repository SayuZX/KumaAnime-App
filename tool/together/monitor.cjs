'use strict';

const os = require('node:os');
const {readFileSync} = require('node:fs');
const {setTimeout: delay} = require('node:timers/promises');
const {command, limits, number, readEnv, requireThat, root} = require('./runtime.cjs');
const {janusRooms, mediaHealth, gatewayHealth} = require('./probes.cjs');
const MiB = 1048576;

function memory() {
  if (process.platform !== 'linux') return {availableMiB: os.freemem() / MiB, swapUsedPct: null};
  const info = Object.fromEntries([...readFileSync('/proc/meminfo', 'utf8').matchAll(/^(\w+):\s+(\d+)/gm)].map(m => [m[1], Number(m[2])]));
  return {availableMiB: info.MemAvailable / 1024,
    swapUsedPct: info.SwapTotal ? 100 * (info.SwapTotal - info.SwapFree) / info.SwapTotal : 0};
}

function counters(device) {
  if (process.platform === 'linux') {
    const stats = `/sys/class/net/${device}/statistics`;
    const value = key => Number(readFileSync(`${stats}/${key}`, 'utf8'));
    const fields = readFileSync('/proc/stat', 'utf8').split('\n', 1)[0].split(/\s+/).slice(1, 9).map(Number);
    return {total: fields.reduce((a, b) => a + b), idle: fields[3], rx: value('rx_bytes'), tx: value('tx_bytes'),
      drops: value('rx_dropped') + value('tx_dropped') + value('rx_errors') + value('tx_errors'), time: performance.now()};
  }
  requireThat(process.platform === 'darwin', 'Only Linux and macOS baselines are supported');
  const row = command('netstat', '-ibn').split('\n').map(l => l.trim().split(/\s+/)).find(f => f[0] === device && f[2]?.startsWith('<Link#'));
  requireThat(row, 'No link counters for interface');
  const cpus = os.cpus();
  return {total: cpus.reduce((n, cpu) => n + Object.values(cpu.times).reduce((a, b) => a + b), 0),
    idle: cpus.reduce((n, cpu) => n + cpu.times.idle, 0), rx: Number(row.at(-5)), tx: Number(row.at(-2)),
    drops: Number(row.at(-6)) + Number(row.at(-3)), time: performance.now()};
}

function interval(start, end) {
  const seconds = (end.time - start.time) / 1000;
  const total = end.total - start.total;
  requireThat(seconds > 0 && total > 0 && end.rx >= start.rx && end.tx >= start.tx && end.drops >= start.drops, 'Link or CPU counters reset');
  return {cpuPct: 100 * (1 - (end.idle - start.idle) / total), rxMbps: (end.rx - start.rx) * 8 / 1e6 / seconds,
    txMbps: (end.tx - start.tx) * 8 / 1e6 / seconds, drops: end.drops - start.drops};
}

function checkCapacity(report, expected) {
  const {samples, ceilings, budgetMbps} = report;
  requireThat(Number.isFinite(report.elapsedSeconds), 'Missing measured interval');
  requireThat(report.mode === 'trial' && Number.isFinite(budgetMbps) && budgetMbps > 0 &&
    Array.isArray(samples) && samples.length >= 60 && report.elapsedSeconds >= 60, 'Require a full 60s trial at intended load');
  for (const key of ['rooms', 'peers', 'quality']) requireThat(ceilings[key] === expected[key], 'Trial ceilings differ from deployment');
  for (const sample of samples) {
    requireThat(sample.otherRooms === 0 && sample.sizes.length === expected.rooms && sample.sizes.every(n => n === expected.peers),
      'Not every sample had the requested number of fully publishing Together rooms in isolation');
    requireThat(Number.isFinite(sample.swapUsedPct) && sample.cpuPct >= 0 && sample.cpuPct <= 75 && sample.availableMiB >= 256 && sample.swapUsedPct <= 50 &&
      sample.rxMbps > 0 && sample.txMbps > 0 && Math.max(sample.rxMbps, sample.txMbps) <= 0.7 * budgetMbps && sample.drops === 0,
    'Trial lacks resource headroom, real traffic, or loss-free NIC counters');
  }
}

async function monitor(argv) {
  const [mode, device, duration, budget, ...rest] = argv;
  requireThat(['baseline', 'trial', 'health'].includes(mode), 'Expected baseline DEVICE SECONDS | trial DEVICE SECONDS LINK_Mbps | health');
  const env = mode === 'baseline' ? null : readEnv();
  const binding = env && JSON.parse(readFileSync(`${root}/current/site.json`, 'utf8'));
  if (mode === 'health') {
    const [rooms] = await Promise.all([mediaHealth(env, binding), gatewayHealth()]);
    console.log(JSON.stringify({ok: true, activeRooms: rooms.sizes.length, activePublishers: rooms.sizes.reduce((n, size) => n + size, 0),
      otherRooms: rooms.otherRooms, inventory: rooms.inventory, ...memory()}));
    return;
  }
  requireThat(/^[a-zA-Z0-9_.-]{1,15}$/.test(device) && os.networkInterfaces()[device]?.some(n => !n.internal) &&
    !rest.length && (env ? binding.device === device && binding.mode === 'staging' : !budget), 'Use the external interface; trials require isolated staging');
  const seconds = number(duration, 1, 1800, 'seconds');
  const report = {mode, device, started: new Date().toISOString(), cpus: os.availableParallelism(), ramMiB: os.totalmem() / MiB, samples: []};
  if (env) {
    report.budgetMbps = number(budget, 1, 100000, 'measured symmetric link budget in Mbps');
    report.image = binding.image;
    report.ceilings = limits(env.NOVA_ROOM_MAX_PARTICIPANTS, env.NOVA_ROOM_MAX_CONCURRENT, env.NOVA_ROOM_MAX_QUALITY);
    await Promise.all([mediaHealth(env, binding), gatewayHealth(env)]);
  }
  let prev = counters(device);
  const start = prev.time;
  for (let i = 0; i < seconds; i++) {
    const [rooms] = await Promise.all([env ? janusRooms(env, binding) : null, delay(1000)]);
    const current = counters(device);
    report.samples.push({...interval(prev, current), ...memory(), ...rooms});
    prev = current;
  }
  report.elapsedSeconds = (prev.time - start) / 1000;
  for (const key of ['cpuPct', 'rxMbps', 'txMbps', 'availableMiB']) {
    const series = report.samples.map(sample => sample[key]).sort((a, b) => a - b);
    report[key] = {min: series[0], p95: series[Math.ceil(series.length * 0.95) - 1], max: series.at(-1)};
  }
  console.log(JSON.stringify(report));
  if (env) checkCapacity(report, report.ceilings);
}

if (require.main === module) monitor(process.argv.slice(2)).catch(error => {
  console.error('nova_together_monitor:', error.message);
  process.exitCode = 1;
});

module.exports = {memory, interval, checkCapacity};
