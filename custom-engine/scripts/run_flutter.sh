#!/usr/bin/env bash
source "$(dirname "$0")/common.sh"
usage='run_flutter.sh standard|debug|profile|release android-arm64|android-x64|android-arm|ios|ios-sim run|build apk|build ios [options]'
[[ $# -ge 3 ]] || fail "$usage"
choice=$1; platform=$2; shift 2
unset KUMA_PACKED_ABI KUMA_ENGINE_OUT KUMA_SIGNER KUMA_ORIGIN KUMA_TARGET_ABI
[[ $platform != host ]] || fail "$usage"
if [[ $choice == standard ]]; then
  [[ ${KUMA_ASSETS:-apk} == apk ]] || fail 'standard engine cannot load packed assets'
  select_build debug "$platform"
else
  select_build "$choice" "$platform"
fi
export KUMA_ASSETS=$FLAVOR
check_sdk
command=$1; shift
args=("$command")
case $command in
  run) ;;
  build)
    case $PLATFORM/${1:-} in
      android-*/apk) args+=(apk --target-platform="$PLATFORM") ;;
      ios/ios) args+=(ios) ;;
      ios-sim/ios) args+=(ios --simulator) ;;
      *) fail "$usage" ;;
    esac
    shift ;;
  *) fail "$usage" ;;
esac
for option in "$@"; do
  case $option in
    --local-engine*|--local-web-sdk*|--target-platform*|--simulator|--split-per-abi|--flavor*) fail "conflicting flag: $option" ;;
    --release|--profile|--debug) [[ $choice == standard ]] || fail 'mode is selected by the wrapper' ;;
  esac
done
cd "$ROOT"
if [[ $PLATFORM == android-* ]]; then
  export KUMA_TARGET_ABI="$ABI"
elif [[ $command == build ]]; then
  metadata=$(node -e "const v = require('./tool/updates/version.cjs').reserveVersion(); console.log(v.displayVersion, v.semanticVersion, v.iosBuild)")
  read -r display semantic build <<< "$metadata"
  args+=(--build-name="$semantic" --build-number="$build" --dart-define="NOVA_DISPLAY_VERSION=$display")
  if [[ -n ${NOVA_RELEASE_CHANNEL:-} ]]; then args+=(--dart-define="NOVA_RELEASE_CHANNEL=$NOVA_RELEASE_CHANNEL"); fi
  if [[ -n ${NOVA_DISTRIBUTION:-} ]]; then args+=(--dart-define="NOVA_DISTRIBUTION=$NOVA_DISTRIBUTION"); fi
fi
if [[ $choice == standard ]]; then
  exec "$SDK/bin/flutter" "${args[@]}" "$@"
fi
stamp=$("$HERE/apply_patches.sh" --check)
python3 "$HERE/artifacts.py" check "$SRC/out/$HOST" host "$MODE" "$stamp" "$MARKER"
python3 "$HERE/artifacts.py" check "$OUT" "$PLATFORM" "$MODE" "$stamp" "$MARKER"
if [[ $FLAVOR == packed ]]; then
  [[ $command == build && ${KUMA_PRIVATE_KEY:-} == /* && -f $KUMA_PRIVATE_KEY ]] || fail 'packed requires build apk and external KUMA_PRIVATE_KEY'
  export KUMA_PACKED_ABI=$ABI KUMA_ORIGIN=$ORIGIN KUMA_ENGINE_OUT=$OUT
  args+=(--dart-define=KUMA_PACKED_ASSETS=true)
fi
"$SDK/bin/flutter" --local-engine-src-path="$SRC" --local-engine="$TARGET" --local-engine-host="$HOST" "${args[@]}" "--$MODE" "$@"
if [[ $command == build && $PLATFORM == android-* ]]; then
  python3 "$HERE/artifacts.py" apk "$OUT" "$PLATFORM" "$MODE" "$stamp" "$MARKER" "$ROOT/build/app/outputs/flutter-apk/app-$MODE.apk"
fi
