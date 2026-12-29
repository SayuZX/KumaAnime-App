import assert from 'node:assert/strict';
import {generateKeyPairSync, sign} from 'node:crypto';
import {mkdtemp, readFile, rm} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import test from 'node:test';
import {syncReleases} from '../releases/sync.mjs';

const origin = 'https://ai.axiomcreative.xyz/nova-api';
const repo = 'https://github.com/SayuZX/KumaAnime-App/releases';
const version = '5.0.261229.02';
const floor = '5.0.261229.01';
const releaseDate = '2026-12-29T16:00:00Z';
const generation = Date.parse('2026-12-30T00:00:00Z');

function apk(architecture = 'universal', hash = 'a', host = origin) {
  const sha256 = hash.repeat(64);
  return {id: 'core', distribution: 'apk', platform: 'android', architecture, buildNumber: '1200',
    minimumSupportedVersion: floor, version, minAppVersion: floor, releaseDate, notes: 'Nova changes',
    required: false, dependencies: {}, files: [{path: 'nova.apk', sha256, size: 12345, url: `${host}/updates/files/stable/${sha256}`}]};
}

function github(tag, body = '') {
  return {tag_name: tag, html_url: `${repo}/tag/${tag}`, draft: false, prerelease: false,
    published_at: '2026-07-20T11:44:27Z', body, assets: []};
}

function range(bytes, size) {
  return new Response(Buffer.from(bytes), {status: 206, headers: {'content-range': `bytes 0-3/${size}`}});
}

async function fixture(t) {
  const dir = await mkdtemp(join(tmpdir(), 'nova-site-release-'));
  t.after(() => rm(dir, {recursive: true, force: true}));
  const file = join(dir, 'releases.json');
  const {privateKey, publicKey: key} = generateKeyPairSync('ed25519');
  const requests = [];
  async function publish(modules, {epoch = generation, releases = [], signer = privateKey, artifact} = {}) {
    const payload = Buffer.from(JSON.stringify({schema: 1, channel: 'stable', generation: epoch,
      publishedAt: new Date(epoch).toISOString(), modules}));
    const signature = sign(null, payload, signer).toString('base64');
    async function request(url) {
      requests.push(url);
      if (url === `${origin}/updates/manifest?channel=stable`) return Response.json({signature, payload: payload.toString('base64')});
      if (url.startsWith('https://api.github.com/repos/SayuZX/KumaAnime-App/releases?')) return Response.json(releases);
      if (artifact) return artifact(url);
      return range([0x50, 0x4b, 3, 4], 12345);
    }
    return syncReleases(file, {request, key});
  }
  return {publish, requests, saved: async () => JSON.parse(await readFile(file, 'utf8'))};
}

test('World-only publication does not promote resource packs, beta tags or legacy installers as Nova', async t => {
  const {publish, requests} = await fixture(t);
  const world = {id: 'world.maps', version, releaseDate, notes: 'New maps', required: true, minAppVersion: floor,
    dependencies: {}, files: [{...apk().files[0], path: 'terrain.bin'}]};
  const feed = await publish([world], {releases: [github('4.12'), github('4.11-stable-windows'),
    github('4.10.0-beta1'), {...github(`v${version}`), prerelease: true}]});
  assert.equal(feed.latest, null);
  assert.deepEqual(feed.history.map(row => [row.version, row.legacy]), [['4.12', true], ['4.11-stable-windows', true]]);
  assert.equal(requests.some(url => url.includes('/updates/files/')), false);
});

test('only live, matching stable APKs are published, even when the universal file is unavailable', async t => {
  const {publish, requests} = await fixture(t);
  const valid = {...apk('arm64-v8a', 'b'), buildNumber: '1202'};
  const stale = {...apk('armeabi-v7a', 'c'), version: floor};
  const untrusted = apk('x86_64', 'd', 'https://unrelated.example');
  const feed = await publish([stale, apk(), valid, untrusted], {
    artifact: url => url === valid.files[0].url ? range([0x50, 0x4b, 3, 4], 12345) : new Response('<html>missing</html>'),
  });
  assert.equal(feed.latest.releaseDate, releaseDate);
  assert.equal(feed.latest.notes, 'Nova changes');
  assert.deepEqual(feed.latest.apks.map(file => [file.architecture, file.buildNumber]), [['arm64-v8a', '1202']]);
  assert.equal(requests.includes(stale.files[0].url), false);
  assert.equal(requests.includes(untrusted.files[0].url), false);
});

test('a forged or rolled-back manifest cannot replace a published feed; signed notes survive the next release', async t => {
  const {publish, saved} = await fixture(t);
  const old = await publish([{...apk(), version: floor, notes: 'Earlier signed changes'}]);
  const signer = generateKeyPairSync('ed25519').privateKey;
  await assert.rejects(publish([apk()], {signer, epoch: generation + 1}), /signature/);
  await assert.rejects(publish([apk()], {epoch: generation - 1}), /Stale/);
  assert.deepEqual(await saved(), old);
  const next = await publish([apk()], {epoch: generation + 1, releases: [github(`v${floor}`, 'Mirror notes')]});
  assert.deepEqual(next.history, [{version: floor, releaseDate, notes: 'Earlier signed changes', legacy: false, url: `${repo}/tag/v${floor}`}]);
  assert.equal(next.latest.version, version);
});

test('Windows requires the exact public tag and installer, and never follows untrusted redirects', async t => {
  const {publish, requests} = await fixture(t);
  const name = `Nova-${version}-Installer.exe`;
  const url = `${repo}/download/v${version}/${name}`;
  const asset = {name, state: 'uploaded', size: 1024, browser_download_url: url};
  const current = {...github(`v${version}`), assets: [asset]};
  const wrong = {...github(`v${floor}`), assets: [asset]};
  const rejected = await publish([apk()], {releases: [wrong]});
  assert.equal(rejected.latest.windows, null);
  assert.equal(requests.includes(url), false);
  const target = 'https://other.example/not-an-installer';
  const redirected = await publish([apk()], {releases: [current], artifact: () => Response.redirect(target)});
  assert.equal(redirected.latest.windows, null);
  assert.equal(requests.includes(target), false);
  const result = await publish([apk()], {releases: [current], artifact: link => {
    if (link === url) return Response.redirect('https://release-assets.githubusercontent.com/files/installer');
    if (link.startsWith(origin)) return range([0x50, 0x4b, 3, 4], 54321);
    return range('MZab', 1024);
  }});
  assert.deepEqual(result.latest.windows, {url, size: 1024});
  assert.deepEqual(result.latest.apks, []);
});

test('only an available official Apple listing is shown and it cannot become an Android link', async t => {
  const {publish} = await fixture(t);
  const apple = {...apk(), platform: 'ios', distribution: 'appstore', files: [], buildNumber: '2612.29.2',
    storeUrl: 'https://apps.apple.com/app/id123456789'};
  const gone = await publish([apple], {artifact: () => new Response(null, {status: 404})});
  assert.equal(gone.latest.ios, null);
  const listing = await publish([apple], {artifact: () => new Response('Listing', {headers: {'content-type': 'text/html'}})});
  assert.equal(listing.latest.ios.url, apple.storeUrl);
  assert.deepEqual(listing.latest.apks, []);
});
