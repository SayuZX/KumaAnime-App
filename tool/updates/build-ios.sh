#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
case "${NOVA_DISTRIBUTION:-appstore}" in appstore|testflight) ;; *) exit 2;; esac
metadata=$(node tool/updates/version.cjs)
display=$(jq -er .displayVersion <<<"$metadata")
args=(--release --build-name="$(jq -er .semanticVersion <<<"$metadata")" --build-number="$(jq -er .iosBuild <<<"$metadata")"
  --dart-define="NOVA_DISPLAY_VERSION=$display" --dart-define="NOVA_RELEASE_CHANNEL=${NOVA_RELEASE_CHANNEL:-stable}"
  --dart-define="NOVA_DISTRIBUTION=${NOVA_DISTRIBUTION:-appstore}"
  --dart-define="NOVA_API_BASE_URL=${NOVA_API_BASE_URL:?}" --dart-define="NOVA_UPDATE_PUBLIC_KEY=${NOVA_UPDATE_PUBLIC_KEY:?}")
music=$(mktemp -d)
trap 'rm -rf "$music"' EXIT
node tool/updates/music.cjs prepare ios release "$music/mobile.json"
args+=(--dart-define-from-file="$music/mobile.json")
flutter pub get --enforce-lockfile
dart tool/obfuscate_assets.dart
flutter build ipa "${args[@]}" --export-options-plist="${NOVA_EXPORT_OPTIONS:?}"
app=$(find build/ios/archive -path '*/Products/Applications/*.app' -maxdepth 5 -type d -print -quit)
codesign --verify --deep --strict "${app:?}"
node tool/updates/music.cjs smoke ios release "$(plutil -extract CFBundleIdentifier raw "$app/Info.plist")"
[[ $(plutil -extract CFBundleVersion raw "$app/Info.plist") == "$(jq -er .iosBuild <<<"$metadata")" ]]
[[ $(plutil -extract CFBundleShortVersionString raw "$app/Info.plist") == "$(jq -er .semanticVersion <<<"$metadata")" ]]
shasum -a 256 build/ios/ipa/*.ipa > build/ios/ipa/SHA256SUMS
