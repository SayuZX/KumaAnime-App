#!/usr/bin/env bash
# Stage only the identity overlay for the pre-auth gateway. Never patch a running service.
# Inputs: a copy of the live release, a new output directory, and compiled Functions in this checkout.
set -euo pipefail
umask 022
base=$(cd "${1:?path to baseline release}" && pwd -P)
out=${2:?new output directory}
root=$(cd "$(dirname "$0")/../.." && pwd -P)
node - "$base" <<'NODE'
const {createHash} = require('node:crypto');
const {readFileSync} = require('node:fs');
const {join} = require('node:path');
const expected = {
  'nchat.cjs': 'b0b901f6105828e56e71151f70895591053b228181c5a33bd2a1251f50bd4a80',
  'nchat.nginx': 'e42590b6ea50a596d2fb4188abbcb0c2d40c82e63ef22a3a9b90f88f78d7603c',
  'registration-mail.cjs': '8f62bc9e10101f5614690365b7c82185b4dff355ced814479621bd850e71fae2',
};
for (const [file, digest] of Object.entries(expected)) {
  const source = readFileSync(join(process.argv[2], 'server', file));
  if (createHash('sha256').update(source).digest('hex') !== digest) {
    throw new Error(`Unexpected baseline ${file}; review the release before staging`);
  }
}
NODE
stage=$(mktemp -d "${out}.stage.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT
mkdir -p "$stage/server/media" "$stage/assets/seasonal"
cp "$root/assets/seasonal/calendar.json" "$stage/assets/seasonal/"
cp "$base/server/nchat.cjs" "$stage/server/"
# This entrypoint retains the existing media forwarding guard and workers. The
# checkout also contains schedulers that the production gateway has not enabled.
patch -s -p1 -F 0 -d "$stage" < "$root/tool/updates/auth-gateway.patch"
node --check "$stage/server/nchat.cjs"
cp "$root/server/"{package.json,package-lock.json,nchat.nginx} "$stage/server/"
cp "$root/server/sticker-assets.cjs" "$stage/server/"
cp "$root/server/"{badge-activity,badge-catalog,badge-media,badge-rank,badge-service,seasonal}.cjs "$stage/server/"
cp "$root/server/"{google-auth,recovery,registration,registration-email,transactional-email}.cjs "$root/server/"*-mail.cjs "$stage/server/"
cp "$root/server/"{nchat-security,nchat-notifications,nchat-settings,nchat-privacy,nova-access,nova-access-profiles,nova-access-reads,nova-access-chat,nova-live,social-profile,sticker-pack,call-rooms}.cjs "$stage/server/"
cp "$root/server/"{nova-access-common,nchat-location,progression,progression-activity,progression-catalog,progression-rewards,progression-state,leaderboard,watch-rewards,reward-projection,updates,updates-manifest}.cjs "$stage/server/"
cp "$root/server/"{nchat-standing,direct-call-expiry,nova-membership,clan-api,clans,nova-integrations}.cjs "$stage/server/"
cp "$root/server/"{nchat-moderation,nchat-moderation-policy,nchat-moderation-queues,moderated-content}.cjs "$stage/server/"
cp "$root/server/"{together,together-access,together-policy}.cjs "$stage/server/"
cp "$root/server/media/"{access,registry,revocation,publication}.cjs "$stage/server/media/"
for dir in content_engine content_engine/{core,providers,providers/cinema,providers/comics,schedulers}; do
  mkdir -p "$stage/server/$dir"
  for file in "$root/server/$dir/"*.cjs; do
    [[ $file == *.test.cjs ]] || cp "$file" "$stage/server/$dir/"
  done
done
for module in nchat/{privacy,outbox,notifications,greetings,messages,standing,policy,board,callables,guild,reporting,moderation} \
  notifications/{center,policy,messageNotifications,contentRelease,push,standing} requests/{notifications,access,comments} \
  friends/callables avatarDecorations/callables quests/{dispatch,missions,progress,badgeActivity,xp} world/{badgeProgress,worldLogic} watch/callables; do
  dest="functions/lib/src/$module.js"
  mkdir -p "$stage/${dest%/*}"
  cp "$root/$dest" "$stage/$dest"
done
node - "$root" "$stage" <<'NODE'
const {copyFileSync, mkdirSync} = require('node:fs');
const {join} = require('node:path');
const [root, stage] = process.argv.slice(2);
const {registeredStickers} = require(join(stage, 'functions/lib/src/nchat/greetings.js'));
for (const {packId, version, fileName} of registeredStickers) {
  const directory = join('assets/stickers', packId, `v${version}`);
  mkdirSync(join(stage, directory), {recursive: true});
  for (const ext of ['webp', 'png']) {
    const file = join(directory, `${fileName}.${ext}`);
    copyFileSync(join(root, file), join(stage, file));
  }
}
NODE
mkdir "$out"
mv "$stage/server" "$stage/functions" "$stage/assets" "$out/"
