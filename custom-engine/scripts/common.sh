#!/usr/bin/env bash
set -euo pipefail
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)
ENGINE=$(dirname "$HERE")
ROOT=$(dirname "$ENGINE")
source "$ENGINE/configs/revisions.env"
WORK=${KUMA_WORKSPACE:-$ROOT/.tmp}
[[ $WORK == /* && $WORK != *' '* ]] || { echo 'KUMA_WORKSPACE must be absolute without spaces' >&2; exit 2; }
SDK="$WORK/kuma-src/flutter"
SRC="$SDK/engine/src"
ORIGIN="$WORK/kuma-origin"
DEPOT="$WORK/kuma-tools/depot_tools"
export DEPOT_TOOLS_UPDATE=0 FLUTTER_SUPPRESS_ANALYTICS=true
export PATH="$DEPOT:$PATH"
unset FLUTTER_ENGINE FLUTTER_ROOT FLUTTER_PREBUILT_ENGINE_VERSION
JOBS=${KUMA_JOBS:-6}
MARKER="KumaEngine/${KUMA_SHA:0:9}/$FLUTTER_TAG"
fail() { echo "Kuma: $*" >&2; exit 2; }
[[ $JOBS =~ ^[1-9][0-9]*$ ]] || fail 'invalid KUMA_JOBS'
revision() {
  [[ -d "$1/.git" && $(git -C "$1" rev-parse HEAD) == "$2" ]] || fail "expected $2 in $1; use setup.sh in a new KUMA_WORKSPACE"
}
check_sdk() {
  revision "$SDK" "$FLUTTER_SHA"
  [[ $(<"$SDK/bin/internal/engine.version") == "$ENGINE_SHA" ]] || fail 'engine.version mismatch'
  [[ -x "$SDK/bin/cache/dart-sdk/bin/dart" && $(<"$SDK/bin/cache/dart-sdk/version") == "$DART_VERSION" ]] || fail 'bootstrap pinned Flutter with setup.sh --sources'
  [[ $(<"$SDK/bin/cache/engine.stamp") == "$ENGINE_SHA" ]] || fail 'Flutter cache mismatch'
  [[ $("$SDK/bin/internal/content_aware_hash.sh") == "$ENGINE_CONTENT" ]] || fail 'unexpected upstream engine content'
}
check_deps() {
  revision "$SRC/flutter/third_party/dart" "$DART_SHA"
  revision "$SRC/flutter/third_party/skia" "$SKIA_SHA"
  [[ -x "$SRC/flutter/third_party/gn/gn" && -x "$SDK/third_party/ninja/ninja" ]] || fail 'GN/Ninja missing; run sync_upstream.sh'
}
select_build() {
  MODE=${1:?expected debug, profile or release}
  PLATFORM=${2:?expected host, android-arm64, android-x64, android-arm, ios or ios-sim}
  FLAVOR=${KUMA_ASSETS:-apk}
  case $MODE in debug|profile|release) ;; *) fail "invalid mode $MODE";; esac
  HOST=host_$MODE
  case $(uname -s)/$(uname -m) in
    Darwin/arm64) HOST=${HOST}_arm64 ;;
    Darwin/x86_64|Linux/x86_64) ;;
    *) fail 'requires macOS Intel/arm64 or Linux x64' ;;
  esac
  if [[ $PLATFORM == android-* && ( $WORK == *x64* || $WORK == *arm64* ) ]]; then
    fail 'choose a KUMA_WORKSPACE without x64/arm64; Flutter infers Android ABI from the full output path'
  fi
  case $PLATFORM in
    host) TARGET=$HOST ;;
    android-arm64) TARGET=android_${MODE}_arm64; ABI=arm64-v8a ;;
    android-x64) TARGET=android_${MODE}_x64; ABI=x86_64 ;;
    android-arm) TARGET=android_$MODE; ABI=armeabi-v7a ;;
    ios) TARGET=ios_$MODE ;;
    ios-sim) [[ $MODE == debug ]] || fail 'iOS Simulator supports debug only'
      TARGET=ios_debug_sim; [[ $(uname -m) != arm64 ]] || TARGET=${TARGET}_arm64 ;;
    *) fail "unsupported platform $PLATFORM" ;;
  esac
  case $FLAVOR in
    apk) ;;
    packed) [[ $MODE == release && $PLATFORM == android-* ]] || fail 'packed requires Android release'
      TARGET=${TARGET}_packed
      export KUMA_PUBLIC_KEY=${KUMA_PUBLIC_KEY:-$ORIGIN/custom-engine/keys/payload-public.ed25519}
      export KUMA_SIGNER="$SRC/out/$HOST/asset_signer"
      [[ $KUMA_PUBLIC_KEY == /* && -f $KUMA_PUBLIC_KEY && $(wc -c < "$KUMA_PUBLIC_KEY") -eq 32 ]] || fail 'invalid KUMA_PUBLIC_KEY' ;;
    *) fail 'KUMA_ASSETS must be apk or packed' ;;
  esac
  OUT="$SRC/out/$TARGET"
}
