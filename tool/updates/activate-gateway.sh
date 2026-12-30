#!/usr/bin/env bash
# Run as root on the Nova host with a reviewed, root-owned staging directory.
# The existing NChat binary, identity, database and media storage stay in place.
set -euo pipefail
umask 022
[[ $EUID == 0 ]]
: "${NOVA_BASE_RELEASE:?Pin the active release before staging}"
: "${NOVA_GATEWAY_SHA256:?Pin the current gateway}"
: "${NOVA_INGRESS_SHA256:?Pin the current nginx include}"
base=/opt/nova-services
release=$(readlink -f "$base/current")
[[ $release == "$NOVA_BASE_RELEASE" && $release == "$base/releases/"* ]]
source_dir=$(cd "$(dirname "$0")/../.." && pwd)
exec 9>/run/lock/nova-updates.lock
flock -n 9
verify_source() {
  [[ $(readlink -f "$base/current") == "$release" ]]
  printf '%s  %s\n' "$NOVA_GATEWAY_SHA256" "$release/server/nchat.cjs" "$NOVA_INGRESS_SHA256" "$release/server/nchat.nginx" | sha256sum --check -
}
verify_source
source /etc/nova/updates.env
export NOVA_API_BASE_URL NOVA_UPDATE_PUBLIC_KEY
node=$(dirname "$(readlink -f "/proc/$(systemctl show nova-nchat --property MainPID --value)/exe")")/node
[[ $node == /opt/node-v*/bin/node ]]
next=$(mktemp -d "$base/releases/updates-XXXXXXXX")
chmod 755 "$next"
rsync -a --exclude='.media-android.cjs' --exclude='.media-check.cjs' --exclude='.settings-check.cjs' --exclude='.activate.sh' --exclude='.media-release.sha256' "$release/" "$next/"
install -d -m 755 "$next/tool/updates"
install -m 644 "$source_dir"/server/updates{,-manifest}.cjs "$next/server/"
install -m 644 "$source_dir"/tool/updates/{verify,promote}.cjs "$next/tool/updates/"
cd "$next"
"$node" - "$source_dir" <<'NODE'
const fs = require('node:fs');
const assert = require('node:assert/strict');
const input = process.argv[2];
const path = 'server/nchat.cjs';
let src = fs.readFileSync(path,'utf8');
const load = "const {mountUpdates} = require('./updates.cjs');";
const mount = "  if (mode === 'active') mountUpdates(api, authenticate);";
if (src.includes('mountUpdates')) {
  assert.equal(src.split('mountUpdates').length, 3);
  assert(src.includes(load) && src.includes(mount), 'Unexpected updates integration');
} else {
  const anchor = "const {mountLive} = require('./nova-live.cjs');";
  const health = /^  api\.get\('\/health',.*$/gm;
  assert.equal(src.split(anchor).length, 2);
  assert.equal(src.match(health)?.length, 1);
  src = src.replace(anchor, `${anchor}\n${load}`).replace(health, `$&\n${mount}`);
  fs.writeFileSync(path, src);
}
const conf = 'server/nchat.nginx';
const current = fs.readFileSync(conf,'utf8');
const block = fs.readFileSync(input+'/'+conf, 'utf8').match(/location \^~ \/nova-api\/updates\/ \{[^]*?location \^~ \/nova-api\/nchat\/v2\/updates\/ \{ return 404; \}/);
assert(block);
if (current.includes('/nova-api/updates/') || current.includes('/nova-api/nchat/v2/updates/')) {
  assert(current.includes(block[0]), 'Unexpected updates ingress; review before activation');
} else {
  fs.writeFileSync(conf, block[0]+'\n\n'+current);
}
NODE
for file in server/{nchat,updates,updates-manifest}.cjs tool/updates/{verify,promote}.cjs; do "$node" --check "$file"; done
runuser -u nova-nchat -- env NOVA_UPDATE_PUBLIC_KEY="$NOVA_UPDATE_PUBLIC_KEY" "$node" tool/updates/verify.cjs --root /var/lib/nova/updates --channel stable --base-url "$NOVA_API_BASE_URL"
verify_source
nginx -t
curl -fsS http://127.0.0.1:3087/health | grep -q '"ok":true'
dropin=/etc/systemd/system/nova-nchat.service.d/updates.conf
config='[Service]
EnvironmentFile=/etc/nova/updates.env
ReadOnlyPaths=/var/lib/nova/updates'
[[ ! -L $dropin ]]
create_dropin=false
if [[ -e $dropin ]]; then
  [[ -f $dropin && $(<"$dropin") == "$config" ]]
else
  install -d -m 755 "$(dirname "$dropin")"
  create_dropin=true
fi
swap() {
  local link="$base/.nova-update-$$"
  ln -s "$1" "$link"
  mv -Tf "$link" "$base/current"
}
recover() {
  trap - ERR INT TERM
  if [[ $(readlink -f "$base/current") == "$next" ]]; then
    swap "$release"
    if $create_dropin; then rm -f "$dropin"; fi
    systemctl daemon-reload
    systemctl restart nova-nchat
    nginx -t && systemctl reload nginx
  fi
  exit 1
}
trap recover ERR INT TERM
swap "$next"
if $create_dropin; then printf '%s\n' "$config" > "$dropin"; fi
nginx -t
systemctl daemon-reload
systemctl restart nova-nchat
curl --retry 8 --retry-all-errors --retry-delay 1 --max-time 5 -fsS http://127.0.0.1:3087/health | grep -q '"ok":true'
curl -fsS 'http://127.0.0.1:3087/v2/updates/manifest?channel=stable' | cmp - /var/lib/nova/updates/stable/manifest.json
for view in check latest patches changelog; do
  curl -fsS --max-time 8 "http://127.0.0.1:3087/v2/updates/$view?channel=stable" >/dev/null
done
systemctl reload nginx
curl --retry 4 --retry-all-errors --retry-delay 1 --max-time 8 -fsS "$NOVA_API_BASE_URL/updates/manifest?channel=stable" | cmp - /var/lib/nova/updates/stable/manifest.json
curl -fsS "$NOVA_API_BASE_URL/nchat/health" | grep -q '"ok":true'
trap - ERR INT TERM
printf 'Activated %s; previous %s\n' "$next" "$release"
