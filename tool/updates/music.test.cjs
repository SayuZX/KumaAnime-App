'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const {mkdtempSync, rmSync, writeFileSync} = require('node:fs');
const {tmpdir} = require('node:os');
const {join} = require('node:path');
const {Readable} = require('node:stream');
const {musicEnvironment, resolveMusic, probe, containsCredential} = require('./music.cjs');
const {registrationHealth} = require('./registration-health.cjs');

const key = c => 'AIza' + c.repeat(35);
function fixture(t) {
  const directory = mkdtempSync(join(tmpdir(), 'nova-music-'));
  t.after(() => rmSync(directory, {recursive: true, force: true}));
  const file = (name, value) => writeFileSync(join(directory, name), JSON.stringify(value));
  const resolve = (mode = 'release', env = {}, platform = 'android') => resolveMusic(platform, mode, {directory, env});
  return {resolve, file};
}

test('stable update retains the configured Android key when production settings contain unrelated fields', t => {
  const {file, resolve} = fixture(t);
  file('.env.json', {YOUTUBE_API_KEY: key('a'), privateServerToken: 'never-export-this'});
  file('.env.production.json', {feature: true});
  assert.deepEqual(resolve(), {NOVA_MUSIC_ENV: 'production', YOUTUBE_API_KEY: key('a')});
  assert.deepEqual(resolve('debug'), {NOVA_MUSIC_ENV: 'development', YOUTUBE_API_KEY: key('a')});
  assert.throws(() => resolve('release', {}, 'ios'), /YOUTUBE_IOS_API_KEY_PRODUCTION/);
  assert.throws(() => resolve('release', {}, 'windows'), /YOUTUBE_WINDOWS_API_KEY_PRODUCTION/);
});

test('specific clients win; missing and malformed release keys fail without leaking credentials', t => {
  const {file, resolve} = fixture(t);
  assert.throws(() => resolve(), /YOUTUBE_ANDROID_API_KEY_PRODUCTION/);
  assert.deepEqual(resolve('debug'), {NOVA_MUSIC_ENV: 'development'});
  file('.env.json', {YOUTUBE_API_KEY: key('a')});
  file('.env.staging.json', {YOUTUBE_ANDROID_API_KEY: key('s')});
  file('.env.production.json', {YOUTUBE_API_KEY: key('p')});
  assert.equal(resolve('release', {NOVA_RELEASE_CHANNEL: 'beta'}).YOUTUBE_API_KEY, key('s'));
  assert.equal(resolve().YOUTUBE_API_KEY, key('p'));
  assert.equal(resolve('release', {YOUTUBE_ANDROID_API_KEY_PRODUCTION: key('q')}).YOUTUBE_API_KEY, key('q'));
  assert.throws(() => resolve('release', {YOUTUBE_API_KEY: 'broken-secret'}), error => !error.message.includes('broken-secret'));
  assert.equal(musicEnvironment('profile'), 'development');
  assert.equal(musicEnvironment('release', 'nightly'), 'staging');
  assert.throws(() => musicEnvironment('release', 'dev'));
});

test('a rebuilt artifact must contain the selected key in its Flutter payload', async () => {
  const bytes = Buffer.from(`header${key('t')}end`);
  assert.equal(await containsCredential(Readable.from([bytes.subarray(0, 23), bytes.subarray(23)]), key('t')), true);
  assert.equal(await containsCredential(Readable.from([bytes]), key('x')), false);
});

test('identity comes from the signed artifact, access restrictions never cause a second request', async () => {
  let attempted = 0;
  await assert.rejects(probe(key('x'), {packageName: 'app.kumaanime', certificate: 'ab:'.repeat(19) + 'ab'}, async (url, options) => {
    attempted++;
    assert.equal(url.origin, 'https://youtube.googleapis.com');
    assert.equal(url.searchParams.has('key'), false);
    assert.equal(url.searchParams.get('regionCode'), 'ID');
    assert.equal(url.searchParams.get('videoCategoryId'), '10');
    assert.equal(options.headers['X-Android-Cert'], 'AB'.repeat(20));
    assert.equal(options.headers['X-Android-Package'], 'app.kumaanime');
    assert.equal(options.redirect, 'error');
    return Response.json({error: {details: [{reason: 'API_KEY_ANDROID_APP_BLOCKED'}]}}, {status: 403});
  }), /API_KEY_ANDROID_APP_BLOCKED/);
  assert.equal(attempted, 1);
});

test('release requires the verification protocol, not just an HTTP 200 from the old gateway', async () => {
  const rejected = [{}, {ready: false, protocol: 1}, {ready: true, protocol: 2}];
  for (const data of rejected) await assert.rejects(registrationHealth('https://nova.test/api', async () => Response.json(data)));
  await registrationHealth('https://nova.test/api/', async url => {
    assert.equal(url.pathname, '/api/nchat/v2/registration');
    return Response.json({ready: true, protocol: 1});
  });
});
