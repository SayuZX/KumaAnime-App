'use strict';

const {execFileSync} = require('node:child_process');
const {constants} = require('node:fs');
const {copyFile, lstat, mkdir, mkdtemp, readdir, readFile, rm} = require('node:fs/promises');
const {tmpdir} = require('node:os');
const {join} = require('node:path');
const {check, digest} = require('../../server/updates-manifest.cjs');
const {fileHash} = require('./verify.cjs');

// Partial source checkouts may use an approved private baseline. Never replace a checkout file,
// add workflow code, restore signing credentials, or follow links in either tree.
async function overlay(source, target) {
  for (const entry of await readdir(source, {withFileTypes: true})) {
    check(!/^(\.git|\.github|\.env.*|key\.properties|local\.properties|.*\.(pem|jks|keystore|p12))$/i.test(entry.name), 'Unexpected baseline file');
    const from = join(source, entry.name), to = join(target, entry.name);
    // The private baseline may predate the move to the official iframe.
    if (/^Music(?:PlaybackService|Normalizer|Crossfade)\.kt$|^YouTubeMediaControls\.kt$|^android_music_audio\.dart$/.test(entry.name)) continue;
    if (entry.isDirectory()) {
      await mkdir(to, {recursive: true});
      check((await lstat(to)).isDirectory(), 'Unsafe baseline destination');
      await overlay(from, to);
    } else {
      check(entry.isFile(), 'Baseline links not allowed');
      try {
        await copyFile(from, to, constants.COPYFILE_EXCL);
      } catch (error) {
        if (error.code !== 'EEXIST') throw error;
      }
    }
  }
}

async function main() {
  const {NOVA_BASELINE_URL: url, NOVA_BASELINE_SHA256: sha} = process.env;
  if (url || sha) {
    check(url && new URL(url).protocol === 'https:' && digest.test(sha), 'A protected HTTPS baseline requires a SHA-256 pin');
    const temp = await mkdtemp(join(tmpdir(), 'nova-input-'));
    try {
      const archive = join(temp, 'baseline.tar.gz');
      const source = join(temp, 'src');
      await mkdir(source);
      execFileSync('curl', ['--fail', '--silent', '--proto', '=https', '--max-time', '300', '-o', archive, url], {stdio: 'ignore'});
      check((await fileHash(archive)).sha256 === sha, 'Untrusted project baseline');
      execFileSync('tar', ['-xzf', archive, '-C', source]);
      await overlay(source, '.');
    } finally {
      await rm(temp, {recursive: true, force: true});
    }
  }
  if (process.argv[2] === 'app') {
    const pubspec = await readFile('pubspec.yaml', 'utf8');
    if (/^\s*-\s*assets\/decorations\//m.test(pubspec)) {
      const catalog = await fileHash('assets/decorations/manifest.json');
      check(catalog.sha256 === process.env.NOVA_AVATAR_APPROVED_SHA256, 'Unapproved bundled avatar catalog; see NOTICE');
    }
    check(!/^\s*-\s*assets\/(profile_effects|nameplates)\//m.test(pubspec), 'Do not package protected profile effects and nameplates; see NOTICE');
    check((await lstat('betterplayer/pubspec.yaml')).isFile(), 'The approved Nova Better Player fork is required');
    const progress = 'functions/src/quests/progress.ts';
    if (sha && !(await readFile(progress, 'utf8')).includes('export function recordMilestones(')) {
      execFileSync('git', ['apply', '--unidiff-zero', 'tool/updates/registration-progress.patch'], {stdio:'inherit'});
    }
    // Only private baseline files need this migration; the checkout owns NChat policy.
    if (sha && !(await readFile('functions/src/core/audit.ts', 'utf8')).includes('"standing"')) {
      execFileSync('git', ['apply', '--unidiff-zero', 'tool/updates/standing-moderation.patch'], {stdio:'inherit'});
    }
    const player = 'betterplayer/android/src/main/kotlin/com/jhomlala/better_player/BetterPlayer.kt';
    if (!(await readFile(player, 'utf8')).includes('abstract class PlayerAudioPipeline(')) {
      execFileSync('git', ['apply', '--unidiff-zero', '--directory=betterplayer', 'native/spatial/betterplayer.patch'], {stdio:'inherit'});
    }
  }
}

main().catch(error => { console.error(error.code ?? error.message); process.exitCode = 1; });
