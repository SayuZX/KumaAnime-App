'use strict';

const {execFileSync} = require('node:child_process');
const {createHash} = require('node:crypto');
const {fileHash} = require('./verify.cjs');
const {check, digest} = require('../../server/updates-manifest.cjs');

async function inspectApk(file, architecture, displayVersion, buildNumber) {
  const pin = process.env.NOVA_ANDROID_CERT_SHA256?.toLowerCase().replaceAll(':', '');
  check(pin && digest.test(pin), 'Set NOVA_ANDROID_CERT_SHA256 to the existing official signing certificate digest');
  const certs = execFileSync('apksigner', ['verify', '--print-certs', file], {encoding: 'utf8'});
  const signer = [...certs.matchAll(/^Signer #\d+ certificate SHA-256 digest: ([a-f0-9]{64})$/gmi)];
  check(signer.length === 1 && signer[0][1].toLowerCase() === pin && !/CN=Android Debug/i.test(certs), 'Unexpected APK signing certificate');
  const metadata = execFileSync('aapt', ['dump', 'badging', file], {encoding: 'utf8', maxBuffer: 4 * 1024 * 1024});
  const pkg = /^package: name='([^']+)' versionCode='(\d+)' versionName='([^']+)'/m.exec(metadata);
  check(pkg && pkg[1] === 'app.kumaanime' && pkg[2] === buildNumber && pkg[3] === displayVersion &&
    !/^application-debuggable/m.test(metadata), 'Unexpected Nova package identity, build number or version');
  const abis = /^native-code: (.+)$/m.exec(metadata)?.[1].match(/[\w-]+/g) ?? [];
  const expected = architecture === 'universal' ? ['arm64-v8a', 'armeabi-v7a', 'x86_64'] : [architecture];
  check(abis.length === expected.length && expected.every(abi => abis.includes(abi)), 'Incorrect APK architecture');
  const paths = execFileSync('unzip', ['-Z1', file], {encoding: 'utf8', maxBuffer: 8 * 1024 * 1024});
  check(!/\.apk$/im.test(paths), 'Embedded Android packages are not distributable; see NOTICE');
  check(!/\/assets\/(profile_effects|nameplates)\//i.test(paths), 'Protected profile assets cannot be bundled; see NOTICE');
  const catalog = 'assets/flutter_assets/assets/decorations/manifest.json';
  if (paths.includes(catalog)) {
    const data = execFileSync('unzip', ['-p', file, catalog]);
    check(process.env.NOVA_AVATAR_APPROVED_SHA256 === createHash('sha256').update(data).digest('hex'),
      'Missing redistribution approval for bundled avatars; see NOTICE');
  }
  if (paths.includes('/libpayload.so')) {
    check(process.env.NOVA_PACKED_APK_APPROVED_SHA256 === (await fileHash(file)).sha256,
      'Opaque packed APK requires explicit redistribution approval by checksum; see NOTICE');
  }
}

module.exports = {inspectApk};
