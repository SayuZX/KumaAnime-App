'use strict';

const {execFileSync} = require('node:child_process');
const {createHash, createPrivateKey, createPublicKey, sign} = require('node:crypto');
const {constants, existsSync, readFileSync} = require('node:fs');
const {copyFile, lstat, mkdir, mkdtemp, readFile, readdir, rename, rm, writeFile} = require('node:fs/promises');
const {tmpdir} = require('node:os');
const {join} = require('node:path');
const {parseArgs, isDeepStrictEqual} = require('node:util');
const {baseUrl, channels, check, moduleKey, publicKey, resources, suffixes} = require('../../server/updates-manifest.cjs');
const {describeVersion, reserveVersion} = require('./version.cjs');
const {packApk} = require('../../tools/delta_update/release.cjs');
const {fileHash, files, readManifest} = require('./verify.cjs');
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

async function packApp(specs, release, object, previous, options) {
  check(Array.isArray(specs) && specs.length, 'Empty app release');
  const result = [];
  for (const spec of specs) {
    const {distribution, architecture = 'universal', mandatoryReason, critical, storeUrl, size} = spec;
    const {displayVersion: version, androidCode, iosBuild} = describeVersion(spec.version ?? release.displayVersion);
    const platform = ['apk', 'play'].includes(distribution) ? 'android' : 'ios';
    const minimumSupportedVersion = spec.minimumSupportedVersion ?? options.floor;
    check(minimumSupportedVersion && Object.hasOwn(suffixes, architecture), 'App releases require a valid support floor and architecture');
    const buildNumber = platform === 'android' ? String(androidCode + suffixes[architecture]) : iosBuild;
    const entry = {id: 'core', version, platform, architecture, distribution, buildNumber, required: false,
      minimumSupportedVersion, minAppVersion: minimumSupportedVersion, storeUrl, size, critical, mandatoryReason,
      dependencies: {}, files: [], notes: spec.notes ?? release.notes, releaseDate: release.publishedAt};
    if (distribution === 'apk') await packApk(spec, entry, previous.get(moduleKey(entry)), object, options);
    else check(!spec.file && spec.splits == null, 'Store releases cannot include downloadable code');
    result.push(entry);
  }
  return result;
}

function changelog(channel, scope, version = process.env.NOVA_DISPLAY_VERSION) {
  if (scope === 'app' && version && channels.has(channel)) {
    // Builds reserved on the same release day share notes across ABIs and retries.
    const day = describeVersion(version).displayVersion.slice(0, -3);
    const file = join(__dirname, '../../assets/release_notes', channel, `${day}.txt`);
    if (existsSync(file)) {
      const notes = readFileSync(file, 'utf8').trim();
      check(notes && notes.length <= 16384, 'App release notes must contain 1–16384 characters');
      return notes;
    }
  }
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
  if (app && metadata.notes == null) metadata.notes = changelog(channel, 'app', release.displayVersion);
  const dir = join(stage, channel);
  await mkdir(stage, {recursive: true});
  await mkdir(dir);
  await mkdir(join(dir, 'objects'));
  const host = channel === 'internal' || !options.cdn ? origin : baseUrl(options.cdn);
  const known = new Set(old ? Array.from(files(old.payload), file => file.sha256) : []);
  const staged = new Set();
  async function object(filename, path, identity) {
    const {sha256, size} = identity ?? await fileHash(filename);
    if (!staged.has(sha256) && (!known.has(sha256) || identity)) {
      const target = join(dir, 'objects', sha256);
      await copyFile(filename, target, constants.COPYFILE_EXCL);
      check((await fileHash(target, size)).sha256 === sha256, 'Staged object changed during publication');
      staged.add(sha256);
    }
    return {path, size, sha256, url: `${host}/updates/files/${channel}/${sha256}`};
  }
  const changes = [
    ...directory ? await packResources(directory, previous, metadata, object, floor) : [],
    ...app ? await packApp(app, metadata, object, previous, {...options, host}) : [],
  ];
  check(new Set(changes.map(moduleKey)).size === changes.length, 'Duplicate release target');
  for (const entry of changes) modules.set(moduleKey(entry), entry);
  const payload = Buffer.from(JSON.stringify({schema: 1, channel, generation, previousGeneration: old?.payload.generation ?? 0,
    previousDigest: parentDigest(old), publishedAt: metadata.publishedAt, modules: [...modules.values()]}));
  const bytes = Buffer.from(JSON.stringify({payload: payload.toString('base64'), signature: sign(null, payload, signingKey).toString('base64')}));
  const manifest = join(dir, 'manifest.json');
  const pending = join(dir, 'manifest.pending');
  await writeFile(pending, bytes, {flag: 'wx'});
  const verified = await readManifest(pending, channel, key, origin);
  checkAdvance(old, verified.payload);
  if (options.artifacts) {
    check(channel !== 'internal', 'Internal releases must not export public patches');
    for (const entry of verified.payload.modules) {
      if (!entry.delta || previous.get(moduleKey(entry))?.version === entry.version) continue;
      for (const patch of entry.delta.patches) {
        if (patch.targetVersion !== entry.version) continue;
        await copyFile(join(dir, 'objects', patch.sha256), join(options.artifacts, patch.path), constants.COPYFILE_EXCL);
      }
    }
    await copyFile(pending, join(options.artifacts, 'manifest.json'), constants.COPYFILE_EXCL);
  }
  await rename(pending, manifest);
  return {channel, generation, manifest};
}

async function main() {
  const options = Object.fromEntries(['root', 'stage', 'channel', 'base-url', 'cdn', 'resources', 'min-app-version', 'app', 'apk-dir', 'notes', 'artifacts']
    .map(name => [name, {type: 'string'}]));
  options['mandatory-reason'] = {type: 'string'};
  options.critical = {type: 'boolean'};
  const {values} = parseArgs({options});
  const {channel, root, resources: directory} = values;
  check(root && channels.has(channel), 'Pass --root and --channel');
  const updateBase = channel === 'internal' ? process.env.NOVA_API_BASE_URL : process.env.NOVA_UPDATE_BASE_URL;
  const key = publicKey(), origin = baseUrl(values['base-url'] ?? updateBase ?? process.env.NOVA_API_BASE_URL);
  const signingKey = createPrivateKey(await readFile(process.env.NOVA_UPDATE_SIGNING_KEY_FILE));
  const release = reserveVersion();
  if (values.notes) release.notes = (await readFile(values.notes, 'utf8')).trim();
  else if (directory) release.notes = changelog(channel, 'world');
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
      release, resources: directory, cdn: values.cdn, floor: values['min-app-version'], artifacts: values.artifacts});
    console.log(JSON.stringify(values.stage ? prepared : await promote(params)));
  } finally {
    if (!values.stage) await rm(stage, {recursive: true, force: true});
  }
}

module.exports = {changelog, stageRelease};
if (require.main === module) main().catch(error => { console.error(error.message); process.exitCode = 1; });
