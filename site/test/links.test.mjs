import test from 'node:test';
import assert from 'node:assert/strict';
import {associations} from '../components/links.mjs';

test('an unconfigured build claims neither platform, even with only a bundle ID', () => {
  const files = associations({NOVA_IOS_BUNDLE_ID: 'com.example.other'});
  assert.deepEqual(files['assetlinks.json'], []);
  assert.deepEqual(files['apple-app-site-association'].applinks.details, []);
});

test('Android accepts both signing formats, preserving leading zeroes and byte order', () => {
  const bytes = Array.from({length: 32}, (_, index) => (index * 8).toString(16).padStart(2, '0'));
  for (const digest of [bytes.join(''), bytes.join(':').toUpperCase()]) {
    const files = associations({NOVA_ANDROID_CERT_SHA256: digest});
    assert.deepEqual(files['assetlinks.json'], [{
      relation: ['delegate_permission/common.handle_all_urls'],
      target: {namespace: 'android_app', package_name: 'app.kumaanime', sha256_cert_fingerprints: [bytes.join(':').toUpperCase()]},
    }]);
  }
});

test('Apple links match only the two exact account paths with either configured or default bundle', () => {
  for (const bundle of [undefined, 'xyz.example.nova-beta']) {
    const files = associations({NOVA_APPLE_TEAM_ID: 'ABCDE12345', NOVA_IOS_BUNDLE_ID: bundle});
    assert.deepEqual(files['apple-app-site-association'].applinks.details, [{
      appID: `ABCDE12345.${bundle || 'com.example.kumaanime'}`, paths: ['/verify-email', '/reset-password'],
    }]);
  }
});

test('misconfigured signing identities fail the build rather than publish ambiguous claims', () => {
  for (const digest of ['00:11', 'aa'.repeat(31) + ':ff', 'fg'.repeat(32), 'bb:'.repeat(32)]) {
    assert.throws(() => associations({NOVA_ANDROID_CERT_SHA256: digest}), /NOVA_ANDROID_CERT_SHA256/);
  }
  assert.throws(() => associations({NOVA_APPLE_TEAM_ID: '*'}), /NOVA_APPLE_TEAM_ID/);
  assert.throws(() => associations({NOVA_APPLE_TEAM_ID: 'ABCDE12345', NOVA_IOS_BUNDLE_ID: 'com.example.*'}), /NOVA_IOS_BUNDLE_ID/);
});
