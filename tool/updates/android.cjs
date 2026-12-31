'use strict';

const {execFileSync} = require('node:child_process');
const {createHash} = require('node:crypto');
const {mkdtempSync, rmSync, writeFileSync} = require('node:fs');
const {tmpdir} = require('node:os');
const {join} = require('node:path');
const {lstat} = require('node:fs/promises');
const {fileHash} = require('./verify.cjs');
const {check, digest, suffixes} = require('../../server/updates-manifest.cjs');

const applicationId = 'app.kumaanime';
const {PATH, JAVA_HOME, HOME, TMPDIR} = process.env;
const env = {PATH, JAVA_HOME, HOME, TMPDIR, LC_ALL: 'C'};
const text = {encoding: 'utf8', maxBuffer: 8 * 1024 * 1024, env};

function checkStartupLibrary(file, abi) {
  const temp = mkdtempSync(join(tmpdir(), 'nova-abi-'));
  try {
    const binary = join(temp, 'libkuma_security.so');
    writeFileSync(binary, execFileSync('unzip', ['-p', file, `lib/${abi}/libkuma_security.so`], {env}));
    const symbols = execFileSync(process.env.NOVA_READELF || 'readelf', ['--dyn-syms', '--wide', binary], text);
    const exported = new Set([...symbols.matchAll(/\bFUNC\s+GLOBAL\s+DEFAULT\s+\d+\s+(kuma_\w+)/g)].map(m => m[1]));
    for (const name of ['integrity_ok', 'self_checksum', 'copyright_hash', 'copyright', 'session_token', 'validate_token', 'anti_debug']) {
      check(exported.has(`kuma_${name}`), `Incomplete startup library (${abi}): missing kuma_${name}`);
    }
  } finally {
    rmSync(temp, {recursive: true, force: true});
  }
}

async function checkRedistribution(file, paths) {
  check(!/\.apk$/im.test(paths), 'Embedded Android packages are not distributable; see NOTICE');
  check(!/\/assets\/(profile_effects|nameplates)\//i.test(paths), 'Protected profile assets cannot be bundled; see NOTICE');
  const catalog = 'assets/flutter_assets/assets/decorations/manifest.json';
  if (paths.includes(catalog)) {
    const data = execFileSync('unzip', ['-p', file, catalog], {env});
    check(process.env.NOVA_AVATAR_APPROVED_SHA256 === createHash('sha256').update(data).digest('hex'),
      'Missing redistribution approval for bundled avatars; see NOTICE');
  }
  if (paths.includes('/libpayload.so')) {
    check(process.env.NOVA_PACKED_APK_APPROVED_SHA256 === (await fileHash(file)).sha256,
      'Opaque packed APK requires explicit redistribution approval by checksum; see NOTICE');
  }
}

function splitRequirements(xml) {
  const value = key => new RegExp(`A: (?:android:)?${key}(?:\\([^)]*\\))?="([^"]*)"`).exec(xml)?.[1];
  const dependencies = new Set();
  const config = value('configForSplit');
  if (config) dependencies.add(config);
  for (const tag of xml.matchAll(/E: uses-split\b[^\n]*\n((?:\s*A: [^\n]*\n?)+)/g)) {
    const dependency = /A: android:name(?:\([^)]*\))?="([^"]+)"/.exec(tag[1]);
    check(dependency, 'Missing uses-split name');
    dependencies.add(dependency[1]);
  }
  const list = key => value(key)?.split(',').map(s => s.trim()).filter(Boolean) ?? [];
  return {dependencies, provides: list('splitTypes'), requires: list('requiredSplitTypes'),
    needsSplits: /A: android:isSplitRequired(?:\([^)]*\))?=\(type 0x12\)0x(?:ffffffff|1)\b/i.test(xml)};
}

function checkSplitRequirements(requirements) {
  const provided = new Set([...requirements.values()].flatMap(item => item.provides));
  const visiting = new Set(), complete = new Set();
  function visit(name) {
    if (complete.has(name)) return;
    const item = requirements.get(name);
    check(item && !visiting.has(name), 'Missing or cyclic Android split dependency');
    check((!item.needsSplits || requirements.size > 1) && item.requires.every(type => provided.has(type)), 'Missing required Android splits');
    visiting.add(name);
    for (const dependency of item.dependencies) visit(dependency);
    visiting.delete(name);
    complete.add(name);
  }
  for (const name of requirements.keys()) visit(name);
}

async function inspectSet(parts, expected = {}, redistribute = false) {
  const signerSha256 = process.env.NOVA_ANDROID_CERT_SHA256?.toLowerCase().replaceAll(':', '');
  check(signerSha256 && digest.test(signerSha256), 'Set NOVA_ANDROID_CERT_SHA256 to the existing official signing certificate digest');
  check(parts[0]?.name === 'base', 'Release set must start with base.apk');
  const abis = new Set(), decoders = new Set(), requirements = new Map();
  let installer = false, minSdkVersion;
  let version = expected.version, versionCode = expected.versionCode;
  for (const {name, file} of parts) {
    check(!requirements.has(name) && (await lstat(file)).isFile(), 'Expected a unique regular APK');
    const certs = execFileSync('apksigner', ['verify', '--print-certs', file], text);
    const signer = [...certs.matchAll(/^Signer #\d+ certificate SHA-256 digest: ([a-f0-9]{64})$/gmi)];
    check(signer.length === 1 && signer[0][1].toLowerCase() === signerSha256 && !/CN=Android Debug/i.test(certs), 'Unexpected APK signing certificate');
    const metadata = execFileSync('aapt', ['dump', 'badging', file], text);
    const pkg = /^package: name='([^']+)' versionCode='(\d+)' versionName='([^']*)'/m.exec(metadata);
    const xml = execFileSync('aapt', ['dump', 'xmltree', file, 'AndroidManifest.xml'], text);
    const split = /A: split="([^"]+)"/.exec(xml)?.[1];
    check(pkg && pkg[1] === applicationId && !/^application-debuggable/m.test(metadata) &&
      (name === 'base' ? !split : split === name) && !/A: android:versionCodeMajor\b[^\n]*0x[1-9a-f][\da-f]*$/im.test(xml),
    'Unexpected Nova package or split identity');
    version ??= pkg[3];
    versionCode ??= Number(pkg[2]);
    check(version && (pkg[3] === version || (name !== 'base' && !pkg[3])) && versionCode > 0 &&
      versionCode <= 2100000000 && pkg[2] === String(versionCode), 'Unexpected Nova build number or version');
    for (const abi of /^native-code: (.+)$/m.exec(metadata)?.[1].match(/[\w-]+/g) ?? []) abis.add(abi);
    requirements.set(name, splitRequirements(xml));
    const paths = execFileSync('unzip', ['-Z1', file], text);
    for (const match of paths.matchAll(/^lib\/([^/]+)\/libnova_patch\.so$/gm)) decoders.add(match[1]);
    if (name === 'base') {
      minSdkVersion = Number(/^sdkVersion:'(\d+)'/m.exec(metadata)?.[1]);
      check(Number.isSafeInteger(minSdkVersion) && minSdkVersion > 0, 'Missing minimum Android SDK');
      const independent = /^uses-permission: name='android\.permission\.REQUEST_INSTALL_PACKAGES'/m.test(metadata);
      if (redistribute) check(independent, 'Expected the independent Nova distribution, not a Play build');
      installer = independent && [...xml.matchAll(/E: receiver\b[^\n]*\n((?:\s*A: [^\n]*\n?)+)/g)].some(([, attrs]) =>
        /A: android:name(?:\([^)]*\))?="(?:app\.kumaanime)?\.NovaInstallReceiver"/.test(attrs) &&
        /A: android:exported(?:\([^)]*\))?=\(type 0x12\)0x0\b/.test(attrs));
    }
    if (redistribute) {
      await checkRedistribution(file, paths);
      for (const abi of abis) {
        if (paths.includes(`lib/${abi}/libapp.so`)) checkStartupLibrary(file, abi);
      }
    }
  }
  checkSplitRequirements(requirements);
  const architecture = abis.size === 1 ? abis.values().next().value : 'universal';
  const wanted = architecture === 'universal' ? Object.keys(suffixes).filter(abi => abi !== 'universal') : [architecture];
  check(Object.hasOwn(suffixes, architecture) && abis.size === wanted.length && wanted.every(abi => abis.has(abi)) &&
    (expected.architecture == null || expected.architecture === architecture), 'Incorrect APK architecture');
  const updaterVersion = installer && wanted.every(abi => decoders.has(abi)) ? 1 : 0;
  if (redistribute) check(updaterVersion, 'APK missing its private install receiver or native patch decoder for a supported ABI');
  return {applicationId, signerSha256, architecture, version, versionCode, updaterVersion, minSdkVersion};
}

module.exports = {inspectSet};
