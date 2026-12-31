#!/usr/bin/env bash
# Print only Gradle properties on stdout. Private signing material is not needed here.
source "$(dirname "$0")/common.sh"
export KUMA_ASSETS=packed
select_build release "${1:?Android platform required}"
stamp=$("$HERE/apply_patches.sh" --check)
python3 "$HERE/artifacts.py" check "$SRC/out/$HOST" host release "$stamp" "$MARKER"
python3 "$HERE/artifacts.py" check "$OUT" "$PLATFORM" release "$stamp" "$MARKER"

# Flutter normally creates this Maven layout only when --local-engine is passed.
repo="$OUT/nova-maven"
version="1.0.0-$FLUTTER_SHA"
for artifact in flutter_embedding_release "${ABI//-/_}_release"; do
  dir="$repo/io/flutter/$artifact"
  mkdir -p "$dir/$version"
  for ext in pom jar; do
    ln -sfn "$OUT/$artifact.$ext" "$dir/$version/$artifact-$version.$ext"
  done
  ln -sfn "$OUT/$artifact.maven-metadata.xml" "$dir/maven-metadata.xml"
done
printf '%s\n' "flutter.sdk=$SDK" "local-engine-repo=$repo" 'local-engine-build-mode=release' \
  "local-engine-out=$OUT" "local-engine-host-out=$SRC/out/$HOST" "target-platform=$PLATFORM" \
  "KUMA_PACKED_ABI=$ABI" "KUMA_ORIGIN=$ORIGIN" "KUMA_ENGINE_OUT=$OUT" \
  "KUMA_SIGNER=$KUMA_SIGNER" "KUMA_PUBLIC_KEY=$KUMA_PUBLIC_KEY"
