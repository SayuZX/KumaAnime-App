'use strict';

const {execFileSync} = require('node:child_process');
const {createHash, createPrivateKey, createPublicKey, sign} = require('node:crypto');
const {copyFile, lstat, mkdir, mkdtemp, readFile, readdir, rm, writeFile} = require('node:fs/promises');
const {tmpdir} = require('node:os');
const {join, resolve} = require('node:path');
const {parseArgs, isDeepStrictEqual} = require('node:util');
const {baseUrl, channels, check, moduleKey, publicKey, resources, suffixes, verifyManifest} = require('../../server/updates-manifest.cjs');
const {describeVersion, reserveVersion} = require('./version.cjs');
const {inspectApk} = require('./android.cjs');
const {fileHash} = require('./verify.cjs');
const {checkAdvance, current, parentDigest, promote} = require('./promote.cjs');

async function walk(dir, prefix = '') {
  check((await lstat(dir)).isDirectory(), 'Expected a resource directory');
  const paths = [];
  for (const entry of await readdir(dir, {withFileTypes: true})) {
    const path = prefix + entry.name;
    if (entry.isDirectory()) paths.push(...await walk(join(dir, entry.name), `${path}/`));
    else {
      check(entry.isFile(), 'Links and special files are not release resources');
      paths.push(path);
    }
  }
  return paths.sort();
}

async function packResources(directory, previous, release, object, floor) {
  const catalog = JSON.parse(await readFile(join(directory, 'catalog.json'), 'utf8'));
  check(Array.isArray(catalog) && catalog.length, 'Empty resource catalog');
  const pending = new Map();
  for (const item of catalog) {
    check(resources.has(item.id) && !pending.has(item.id) && Array.isArray(item.dependencies), 'Unknown or duplicate resource module');
    pending.set(item.id, item);
  }
  const built = new Map(), visiting = new Set();
  async function pack(id) {
    if (built.has(id)) return built.get(id);
    const item = pending.get(id);
    check(item && !visiting.has(id), 'Unknown or cyclic catalog dependency');
    visiting.add(id);
    const dependencies = {};
    for (const dep of item.dependencies) {
      const entry = pending.has(dep) ? await pack(dep) : previous.get(dep);
      check(resources.has(dep) && entry, 'Missing dependency');
      dependencies[dep] = entry.version;
    }
    const dir = join(directory, id);
    const files = [];
    for (const path of await walk(dir)) files.push(await object(join(dir, path), path));
    if (['avatar', 'effects', 'nameplates'].includes(id)) {
      const digest = createHash('sha256').update(JSON.stringify(files.map(({path, sha256}) => [path, sha256]))).digest('hex');
      check(process.env[`NOVA_${id.toUpperCase()}_PACK_APPROVED_SHA256`] === digest,
        `Missing redistribution approval for ${id} pack ${digest}; see NOTICE`);
    }
    const series = `${item.major}.${item.minor}`;
    const version = `${series}.${release.displayVersion.split('.').slice(-2).join('.')}`;
    const minAppVersion = item.minAppVersion ?? floor;
    check(minAppVersion, 'Resource releases require --min-app-version or per-module minAppVersion');
    const content = {id, files, required: item.required, dependencies, minAppVersion};
    if (item.maxAppVersion) content.maxAppVersion = item.maxAppVersion;
    const old = previous.get(id);
    const unchanged = old && old.version.startsWith(`${series}.`) && old.maxAppVersion === item.maxAppVersion &&
      Object.entries(content).every(([key, value]) => isDeepStrictEqual(value, old[key]));
    const entry = unchanged ? old : {...content, version, releaseDate: release.publishedAt,
      notes: [item.notes, release.notes].filter(Boolean).join('\n\n').slice(0, 16384)};
    built.set(id, entry);
    visiting.delete(id);
    return entry;
  }
  for (const item of catalog) await pack(item.id);
  return [...built.values()];
}

async function packApp(specs, release, object, floor) {
  check(Array.isArray(specs) && specs.length, 'Empty app release');
  const result = [];
  for (const spec of specs) {
    const {distribution, architecture = 'universal', mandatoryReason, critical, storeUrl, size} = spec;
    const {displayVersion: version, androidCode, iosBuild} = describeVersion(spec.version ?? release.displayVersion);
    const platform = ['apk', 'play'].includes(distribution) ? 'android' : 'ios';
    const minimumSupportedVersion = spec.minimumSupportedVersion ?? floor;
    check(minimumSupportedVersion && Object.hasOwn(suffixes, architecture), 'App releases require a valid support floor and architecture');
    const buildNumber = platform === 'android' ? String(androidCode + suffixes[architecture]) : iosBuild;
    const files = [];
    if (distribution === 'apk') {
      const file = resolve(spec.file);
      await inspectApk(file, architecture, version, buildNumber);
      files.push(await object(file, 'nova.apk'));
    } else check(!spec.file, 'Store releases cannot include downloadable code');
    result.push({id: 'core', version, platform, architecture, distribution, buildNumber, required: false,
      minimumSupportedVersion, minAppVersion: minimumSupportedVersion, storeUrl, size, critical, mandatoryReason,
      dependencies: {}, files, notes: spec.notes ?? release.notes, releaseDate: release.publishedAt});
  }
  return result;
}

function changelog(channel, scope) {
  const git = (...args) => execFileSync('git', args, {encoding: 'utf8'}).trim();
  const last = git('tag', '--merged', 'HEAD', '--sort=-version:refname', '--list', `nova-${scope}-${channel}-*`).split('\n')[0];
  const range = last ? `refs/tags/${last}..HEAD` : 'HEAD';
  return git('log', '--no-merges', '--max-count=80', '--format=- %s (%h)', range, '--',
    ...(scope === 'world' ? ['game_engine'] : ['.'])).slice(0, 14000);
}

async function stageRelease(options) {
  const {root, stage, channel, origin, key, resources: directory, app, release, signingKey, floor} = options;
  check(channels.has(channel) && (directory || app), 'Specify a channel and app or resource input');
  check(signingKey.asymmetricKeyType === 'ed25519' && createPublicKey(signingKey).equals(key), 'Signing key does not match the pinned Ed25519 key');
  const old = await current(join(root, channel), channel, key, origin);
  const previous = new Map((old?.payload.modules ?? []).map(entry => [moduleKey(entry), entry]));
  const modules = new Map(previous);
  const generation = Date.now();
  const metadata = {...release, publishedAt: new Date(generation).toISOString()};
  const dir = join(stage, channel);
  await mkdir(stage, {recursive: true});
  await mkdir(dir);
  await mkdir(join(dir, 'objects'));
  const host = channel === 'internal' || !options.cdn ? origin : baseUrl(options.cdn);
  const known = new Set([...previous.values()].flatMap(entry => entry.files.map(file => file.sha256)));
  async function object(filename, path) {
    const {sha256, size} = await fileHash(filename);
    if (!known.has(sha256)) {
      await copyFile(filename, join(dir, 'objects', sha256));
      known.add(sha256);
    }
    return {path, size, sha256, url: `${host}/updates/files/${channel}/${sha256}`};
  }
  const changes = [
    ...directory ? await packResources(directory, previous, metadata, object, floor) : [],
    ...app ? await packApp(app, metadata, object, floor) : [],
  ];
  check(new Set(changes.map(moduleKey)).size === changes.length, 'Duplicate release target');
  for (const entry of changes) modules.set(moduleKey(entry), entry);
  const payload = Buffer.from(JSON.stringify({schema: 1, channel, generation, previousGeneration: old?.payload.generation ?? 0,
    previousDigest: parentDigest(old), publishedAt: metadata.publishedAt, modules: [...modules.values()]}));
  const bytes = Buffer.from(JSON.stringify({payload: payload.toString('base64'), signature: sign(null, payload, signingKey).toString('base64')}));
  const verified = verifyManifest(bytes, channel, key, origin);
  checkAdvance(old, verified);
  const manifest = join(dir, 'manifest.json');
  await writeFile(manifest, bytes, {flag: 'wx'});
  return {channel, generation, manifest};
}

async function main() {
  const options = Object.fromEntries(['root', 'stage', 'channel', 'base-url', 'cdn', 'resources', 'min-app-version', 'app', 'apk-dir', 'notes']
    .map(name => [name, {type: 'string'}]));
  options['mandatory-reason'] = {type: 'string'};
  options.critical = {type: 'boolean'};
  const {values} = parseArgs({options});
  const {channel, root, resources: directory} = values;
  check(root && channels.has(channel), 'Pass --root and --channel');
  const key = publicKey(), origin = baseUrl(values['base-url']);
  const signingKey = createPrivateKey(await readFile(process.env.NOVA_UPDATE_SIGNING_KEY_FILE));
  const release = reserveVersion();
  release.notes = values.notes ? (await readFile(values.notes, 'utf8')).trim() : changelog(channel, directory ? 'world' : 'app');
  const app = values.app ? JSON.parse(await readFile(values.app, 'utf8')) : [];
  if (values['apk-dir']) {
    for (const architecture of Object.keys(suffixes)) {
      app.push({distribution: 'apk', architecture, mandatoryReason: values['mandatory-reason'], critical: values.critical,
        file: join(values['apk-dir'], `nova-${release.displayVersion}-${architecture}.apk`)});
    }
  }
  const stage = values.stage ?? await mkdtemp(join(tmpdir(), 'nova-release-'));
  try {
    const params = {root, stage, key, channel, origin};
    const prepared = await stageRelease({...params, signingKey, app: app.length ? app : null,
      release, resources: directory, cdn: values.cdn, floor: values['min-app-version']});
    console.log(JSON.stringify(values.stage ? prepared : await promote(params)));
  } finally {
    if (!values.stage) await rm(stage, {recursive: true, force: true});
  }
}

module.exports = {changelog, stageRelease};
if (require.main === module) main().catch(error => { console.error(error.message); process.exitCode = 1; });
