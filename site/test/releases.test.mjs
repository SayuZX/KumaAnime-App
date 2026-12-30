import assert from 'node:assert/strict';
import {generateKeyPairSync} from 'node:crypto';
import {readFile, writeFile} from 'node:fs/promises';
import {join} from 'node:path';
import test from 'node:test';
import {verifiedMirror, verifyDownload} from '../releases/sync.mjs';
import {apk, fixture, floor, generation, releaseDate, version} from './signed-release.mjs';
import {legacyOrigin as origin, updateOrigin} from '../public/assets/update-files.js';

const repo = 'https://github.com/SayuZX/KumaAnime-App/releases';

function github(tag, body = '') {
  return {tag_name: tag, html_url: `${repo}/tag/${tag}`, draft: false, prerelease: false,
    published_at: '2026-07-20T11:44:27Z', body, assets: []};
}

function range(bytes, size) {
  return new Response(Buffer.from(bytes), {status: 206, headers: {'content-range': `bytes 0-3/${size}`}});
}

test('legacy stable manifests still work when the site proxy is not yet deployed', async t => {
  const {publish, requests} = await fixture(t);
  const feed = await publish([apk()], {legacy: true});
  assert.deepEqual(requests.slice(0, 2), [updateOrigin, origin].map(host => `${host}/updates/manifest?channel=stable`));
  assert.equal(feed.latest.apks[0].url, apk().files[0].url);
  assert.equal(feed.world, null);
});

test('signed history and direct patch are probed, hashed, then only re-probed for immutable digests', async t => {
  const {android, publish, requests, saved} = await fixture(t);
  const core = android();
  const edge = core.delta.patches[0];
  const feed = await publish([core]);
  const [previous] = feed.latest.apks[0].previous;
  assert.equal(previous.version, floor);
  assert.equal(previous.url, core.delta.releases[0].parts[0].url);
  assert.equal(previous.patch.url, edge.url);
  assert.equal(previous.patch.targetSha256, core.files[0].sha256);
  assert.equal(previous.patch.size, edge.size);
  assert.equal(requests.filter(url => url === edge.url).length, 2);
  await publish([core]);
  assert.equal(requests.filter(url => url === edge.url).length, 3);
  const prior = await saved();
  edge.signature = Buffer.alloc(64).toString('base64');
  await assert.rejects(publish([core], {epoch: generation + 1}), /signature/i);
  assert.deepEqual(await saved(), prior);
});

test('corruption after the range probe cannot publish a patch, and leaves both APK choices available', async t => {
  const {android, publish, files} = await fixture(t);
  const core = android();
  const edge = core.delta.patches[0];
  files.get(edge.url)[edge.size - 1] ^= 1;
  const feed = await publish([core]);
  assert.equal(feed.latest.apks[0].url, core.files[0].url);
  assert.equal(feed.latest.apks[0].previous[0].url, core.delta.releases[0].parts[0].url);
  assert.equal(feed.latest.apks[0].previous[0].patch, undefined);
});

test('a legacy source without a signed updater capability gets a full installer only', async t => {
  const {android, publish, requests} = await fixture(t);
  const core = android({updaterVersion: 0});
  for (const missing of [false, true]) {
    if (missing) delete core.delta.releases[0].updaterVersion;
    const feed = await publish([core], {epoch: generation + Number(missing)});
    assert.equal(feed.latest.apks[0].previous[0].patch, undefined);
    assert.equal(feed.latest.apks[0].sha256, core.files[0].sha256);
    assert.equal(requests.includes(core.delta.patches[0].url), false);
  }
});

test('a cached patch is dropped when its range response no longer matches the signed source size', async t => {
  const {android, publish, files} = await fixture(t);
  const core = android();
  const prior = await publish([core]);
  const edge = core.delta.patches[0];
  assert.equal(prior.latest.apks[0].previous[0].patch.sha256, edge.sha256);
  files.get(edge.url)[14] ^= 1;
  const feed = await publish([core]);
  assert.equal(feed.latest.apks[0].previous[0].patch, undefined);
  assert.equal(feed.latest.apks[0].sha256, core.files[0].sha256);
});

test('the public worker rejects incomplete signed split sets before posting links', async t => {
  const {android, publish} = await fixture(t);
  const core = android({split: true});
  core.delta.patches.pop();
  await assert.rejects(publish([core]), /incomplete/i);
});

test('future updater requirements fall back to the full APK without fetching the patch', async t => {
  const {android, publish, requests} = await fixture(t);
  const core = android();
  const [edge] = core.delta.patches;
  edge.minUpdaterVersion = 2;
  const feed = await publish([core]);
  assert.equal(feed.latest.apks[0].previous[0].patch, undefined);
  assert.equal(requests.includes(edge.url), false);
});

test('the full installer is written intact and a wrong digest cannot be promoted', async t => {
  const {android, files, dir} = await fixture(t);
  const [full] = android().files;
  const bytes = files.get(full.url);
  const request = async () => new Response(bytes, {headers: {'content-length': bytes.length}});
  const path = join(dir, 'nova.apk');
  await verifyDownload(request, full, path);
  assert.deepEqual(await readFile(path), bytes);
  assert.equal(await verifiedMirror(path, full), true);
  bytes[bytes.length - 1] ^= 1;
  await assert.rejects(verifyDownload(request, full, path + '.candidate'), /signed manifest/);
  assert.notDeepEqual(await readFile(path), bytes);
  await writeFile(path, bytes);
  assert.equal(await verifiedMirror(path, full), false);
});

function withIntermediateRelease(core) {
  core.version = '5.0.261229.03';
  core.buildNumber = '1210';
  core.files = apk('universal', 'c').files;
  core.delta.releases.push({version: core.version, versionCode: +core.buildNumber, parts: [{...core.files[0], name: 'base'}]});
  core.notes = 'Current release changes';
  return core;
}

test('intermediate targets supply historical notes without offering or fetching indirect patches', async t => {
  const {android, publish, requests} = await fixture(t);
  const core = withIntermediateRelease(android());
  const intermediate = core.delta.patches[0];
  const feed = await publish([core]);
  assert.deepEqual(feed.latest.apks[0].previous.map(entry => [entry.version, Boolean(entry.patch)]), [[version, false], [floor, false]]);
  assert.equal(requests.includes(intermediate.url), false);
  assert.deepEqual(feed.history, [{version, releaseDate, notes: intermediate.notes, legacy: false}]);
});

test('historical APK notes are not inferred from empty metadata or substituted for existing publisher notes', async t => {
  const {android, publish} = await fixture(t);
  const core = withIntermediateRelease(android());
  const edge = core.delta.patches[0];
  edge.notes = '   ';
  assert.deepEqual((await publish([core])).history, []);
  edge.notes = 'Notes from the patch';
  const mirror = github(`v${version}`, 'Existing release notes');
  const feed = await publish([core], {epoch: generation + 1, releases: [mirror]});
  assert.deepEqual(feed.history, [{version, releaseDate: mirror.published_at, notes: mirror.body, legacy: false, url: mirror.html_url}]);
});

test('a complete split update is never offered as individual APK or patch downloads', async t => {
  const {android, publish, requests} = await fixture(t);
  const core = android({split: true});
  const feed = await publish([core]);
  assert.deepEqual(feed.latest.apks[0].previous, []);
  assert.deepEqual(requests.filter(url => url.includes('/updates/files/')), [core.files[0].url]);
});

test('World-only publication does not promote resource packs, beta tags or legacy installers as Nova', async t => {
  const {publish, requests} = await fixture(t);
  const world = {id: 'world.maps', version, releaseDate, notes: 'New maps', required: true, minAppVersion: floor,
    dependencies: {}, files: [{...apk().files[0], path: 'terrain.bin'}]};
  const feed = await publish([world], {releases: [github('4.12'), github('4.11-stable-windows'),
    github('4.10.0-beta1'), {...github(`v${version}`), prerelease: true}]});
  assert.equal(feed.latest, null);
  assert.equal(feed.world, null);
  assert.deepEqual(feed.history.map(row => [row.version, row.legacy]), [['4.12', true], ['4.11-stable-windows', true]]);
  assert.equal(requests.some(url => url.includes('/updates/files/')), false);
});

test('World counts each required object once, with only additional HD bytes and no separate file links', async t => {
  const {publish, requests, saved} = await fixture(t);
  const packVersion = '1.0.261229.01';
  function file(hash, size) {
    return {...apk('universal', hash).files[0], path: `${hash}.bin`, size};
  }
  function pack(id, required, files, dependencies = {}) {
    return {id, version: packVersion, releaseDate, notes: 'World changes', required, minAppVersion: floor, files, dependencies};
  }
  const world = pack('world', true, [file('b', 10)], {'world.maps': packVersion});
  const maps = pack('world.maps', false, [file('b', 10), file('c', 20)], {content: packVersion});
  const shared = pack('content', false, [file('d', 30)]);
  const audio = {...pack('world.audio', true, [file('e', 40)], {content: packVersion}), minAppVersion: version};
  const extra = pack('world.regions', false, [file('1', 50)]);
  const hd = {...pack('world.hd', false, [file('c', 20), file('f', 60)], {'world.maps': packVersion}),
    minAppVersion: '5.0.261229.03'};
  const resources = [hd, audio, extra, world, maps, shared];
  const feed = await publish(resources);
  assert.equal(feed.latest, null);
  assert.deepEqual(feed.world, {version: packVersion, releaseDate, size: 100, hdSize: 60, minAppVersion: version});
  assert.deepEqual((await saved()).world, feed.world);
  assert.equal(requests.some(url => url.includes('/updates/files/')), false);
  const app = await publish([apk(), ...resources], {epoch: generation + 1});
  world.version = '1.0.261230.02';
  world.releaseDate = '2026-12-30T00:00:00Z';
  const next = await publish([apk(), world, maps, shared], {epoch: generation + 2});
  assert.deepEqual(next.latest, app.latest);
  assert.deepEqual(next.history, []);
  assert.deepEqual(next.world, {version: world.version, releaseDate: world.releaseDate, size: 60, hdSize: 0, minAppVersion: floor});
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
  await assert.rejects(publish([apk()], {epoch: generation}), /conflicting/);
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

test('the minimum Android requirement follows each signed APK, not the Nova version floor', async t => {
  const {publish} = await fixture(t);
  const phone = {...apk('arm64-v8a','b'), minSdkVersion: 31};
  const feed = await publish([apk(), phone]);
  assert.deepEqual(feed.latest.apks.map(file => file.androidVersion), ['7.0','12']);
  await assert.rejects(publish([{...phone, minSdkVersion: '31'}]), /minimum Android SDK/);
});

test('Play is offered only for a verified live store listing, never as an APK', async t => {
  const {publish} = await fixture(t);
  const storeUrl = 'https://play.google.com/store/apps/details?id=app.kumaanime';
  const play = {...apk(), distribution: 'play', files: [], storeUrl};
  const gone = await publish([play], {artifact: () => new Response(null, {status: 404})});
  assert.equal(gone.latest.play, null);
  const live = await publish([play], {artifact: () => new Response('Listing', {headers: {'content-type': 'text/html'}})});
  assert.deepEqual(live.latest.play, {url: storeUrl, version});
  assert.deepEqual(live.latest.apks, []);
  await assert.rejects(publish([{...play, storeUrl: storeUrl + '.other'}]), /store URL/i);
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
