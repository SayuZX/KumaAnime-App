#!/usr/bin/env bash
source "$(dirname "$0")/../custom-engine/scripts/common.sh"
cd "$ROOT"
export KUMA_ASSETS=packed
: "${KUMA_PRIVATE_KEY:?Set KUMA_PRIVATE_KEY to the external FEAP signing key}"
[[ -f android/key.properties ]] || fail 'Android release signing is not configured'
if [[ -n ${KUMA_BENCH_VERSION:-} ]]; then
  identifier="bench.$KUMA_BENCH_VERSION"
else
  NOVA_DISPLAY_VERSION=$(node -p "require('./tool/updates/version.cjs').reserveVersion().displayVersion")
  export NOVA_DISPLAY_VERSION
  identifier=$NOVA_DISPLAY_VERSION
fi
mkdir -p build/nova-packed
output=$(mktemp -d "$ROOT/build/nova-packed/$identifier.XXXXXXXX")
options=(--obfuscate --tree-shake-icons)
if [[ -f .env.json ]]; then options+=(--dart-define-from-file=.env.json); fi
for platform in android-arm64 android-arm; do
  select_build release "$platform"
  symbols="$output/symbols/$ABI"
  mkdir -p "$symbols"
  "$HERE/run_flutter.sh" release "$platform" build apk "${options[@]}" \
    --split-debug-info="$symbols" \
    --extra-gen-snapshot-options="--save-obfuscation-map=$symbols/dart-map.json" "$@"
  [[ -s "$symbols/app.$platform.symbols" && -s "$symbols/dart-map.json" ]] || fail "Missing Dart symbols for $ABI"
  cp build/app/outputs/mapping/release/mapping.txt "$symbols/r8-mapping.txt"
  cp build/app/outputs/flutter-apk/app-release.apk "$output/nova-$ABI-release.apk"
done
(cd "$output" && shasum -a 256 ./*.apk > SHA256SUMS)
echo "Verified APKs and private symbols: $output"
