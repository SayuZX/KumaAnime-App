#!/usr/bin/env bash
set -euo pipefail
version=v5.1.3
case "$(uname -sm)" in
  'Linux x86_64') platform=linux64; digest=628963bf2ee9108a97260fa5eef44acd9ec94369b76090a957c9182b3abbb558 ;;
  'Darwin x86_64'|'Darwin arm64') platform=macos; digest=9e9d7318db1ea5607dbdde41e6614cfe5b73c589034b38ee91a79f4ca80a940c ;;
  *) echo 'Use a macOS or Linux x86_64 release runner.' >&2; exit 1 ;;
esac
bin=${1:?Pass the release tools directory}
cpp=$(cd "$(dirname "$0")/../../android/app/src/main/cpp" && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
curl --proto '=https' --proto-redir '=https' --fail --silent --show-error --location --max-time 90 \
  "https://github.com/sisong/HDiffPatch/releases/download/$version/hdiffpatch_${version}_bin_$platform.zip" -o "$work/tools.zip"
printf '%s  %s\n' "$digest" "$work/tools.zip" | shasum -a 256 -c -
unzip -q "$work/tools.zip" "$platform/hdiffz" "$platform/hpatchz" -d "$work"
"${CC:-cc}" -O2 -DNDEBUG -D_IS_USED_MULTITHREAD=0 -D_FILE_OFFSET_BITS=64 \
  "$cpp/nova_patch.c" "$cpp/hdiff/patch.c" -o "$work/nova-apply"
mkdir -p "$bin"
install -m 755 "$work/$platform/hdiffz" "$work/$platform/hpatchz" "$work/nova-apply" "$bin/"
