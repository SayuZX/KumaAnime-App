#!/usr/bin/env bash
set -euo pipefail
umask 077
case "$NOVA_RELEASE_CHANNEL" in stable|nightly|beta|internal) ;; *) exit 1;; esac
case "$1" in app|world) ;; *) exit 1;; esac
if [[ $NOVA_RELEASE_CHANNEL == internal ]]; then : "${NOVA_INTERNAL_TOKEN:?Provide a fresh authorized Firebase ID token}"; fi
[[ $NOVA_SSH_TARGET =~ ^[a-z_][a-z0-9_-]*@[a-zA-Z0-9.-]+$ ]]
[[ $GITHUB_RUN_ID =~ ^[0-9]+$ && $GITHUB_RUN_ATTEMPT =~ ^[0-9]+$ ]]
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
internal_token=${NOVA_INTERNAL_TOKEN:-}
unset NOVA_INTERNAL_TOKEN
printf '%s\n' "${NOVA_SSH_PRIVATE_KEY:?}" > "$work/ssh-key"
printf '%s\n' "${NOVA_SSH_KNOWN_HOSTS:?}" > "$work/known_hosts"
printf '%s\n' "${NOVA_UPDATE_SIGNING_KEY:?}" > "$work/signing.pem"
unset NOVA_SSH_PRIVATE_KEY NOVA_SSH_KNOWN_HOSTS NOVA_UPDATE_SIGNING_KEY
ssh_opts=(-o BatchMode=yes -o IdentitiesOnly=yes -o StrictHostKeyChecking=yes -o "UserKnownHostsFile=$work/known_hosts" -i "$work/ssh-key")
channel=$NOVA_RELEASE_CHANNEL
stage="incoming/$GITHUB_RUN_ID-$GITHUB_RUN_ATTEMPT"
root=/var/lib/nova/updates
mkdir -p "$work/current/$channel"
ssh "${ssh_opts[@]}" "$NOVA_SSH_TARGET" "set -eu; umask 077; cd $root; mkdir -p incoming; mkdir $stage; if test -f $channel/manifest.json; then cat $channel/manifest.json; fi" > "$work/current/$channel/manifest.json"
if [[ ! -s $work/current/$channel/manifest.json ]]; then rm "$work/current/$channel/manifest.json"; fi
origin=${NOVA_API_BASE_URL:?}
source_args=(--resources build/nova-resources)
if [[ $1 == app ]]; then
  source_args=(--apk-dir release)
  if [[ $channel != internal ]]; then
    origin=${NOVA_UPDATE_BASE_URL:?}
    source_args+=(--artifacts release)
  fi
  if [[ -n ${NOVA_MANDATORY_REASON:-} ]]; then source_args+=(--mandatory-reason "$NOVA_MANDATORY_REASON"); fi
  if [[ ${NOVA_CRITICAL_UPDATE:-} == true ]]; then source_args+=(--critical); fi
fi
if [[ -n ${NOVA_UPDATE_CDN:-} ]]; then source_args+=(--cdn "$NOVA_UPDATE_CDN"); fi
args=(--base-url "$origin" --channel "$channel")
NOVA_INTERNAL_TOKEN="$internal_token" NOVA_UPDATE_SIGNING_KEY_FILE="$work/signing.pem" node tool/updates/publish.cjs \
  --root "$work/current" --stage "$work/delta" --min-app-version "${NOVA_MIN_APP_VERSION:?}" \
  --notes build/release-notes.txt "${args[@]}" "${source_args[@]}"
rm "$work/signing.pem"
scp -q -r "${ssh_opts[@]}" "$work/delta/$channel" "$NOVA_SSH_TARGET:$root/$stage/"
ssh "${ssh_opts[@]}" "$NOVA_SSH_TARGET" "set -eu; umask 022; set -a; . /etc/nova/updates.env; set +a; cd $root; \"\${NOVA_NODE:-node}\" /opt/nova-services/current/tool/updates/promote.cjs --stage $root/$stage --channel $channel; rm -r $stage"
NOVA_INTERNAL_TOKEN="$internal_token" node tool/updates/verify.cjs --root "$work/delta" "${args[@]}" --online
