#!/usr/bin/env bash
# Build libbox.aar for Android (all ABIs in CI, arm64 locally unless THUJIA_LIBBOX_PLATFORM is set).
set -euo pipefail
# shellcheck source=common.sh
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/common.sh"

need go
need java

: "${GOMOBILE_VERSION:?GOMOBILE_VERSION missing in versions.env}"
go install "github.com/sagernet/gomobile/cmd/gomobile@$GOMOBILE_VERSION"
go install "github.com/sagernet/gomobile/cmd/gobind@$GOMOBILE_VERSION"

# Idempotent: re-clones only when the tag or the patch set changed.
bash "$ROOT/scripts/ci/fetch-sing-box.sh"

if [[ -z "${ANDROID_HOME:-}${ANDROID_SDK_ROOT:-}" ]]; then
  echo "ANDROID_HOME or ANDROID_SDK_ROOT is required" >&2
  exit 1
fi
export ANDROID_HOME="${ANDROID_HOME:-$ANDROID_SDK_ROOT}"
export ANDROID_SDK_ROOT="${ANDROID_SDK_ROOT:-$ANDROID_HOME}"

: "${NDK_VERSION:?NDK_VERSION missing in versions.env}"
if [[ -z "${ANDROID_NDK_HOME:-}" ]]; then
  if [[ ! -d "$ANDROID_HOME/ndk/$NDK_VERSION" ]]; then
    echo "NDK $NDK_VERSION not installed under $ANDROID_HOME/ndk (sdkmanager \"ndk;$NDK_VERSION\")" >&2
    exit 1
  fi
  export ANDROID_NDK_HOME="$ANDROID_HOME/ndk/$NDK_VERSION"
fi
echo "NDK: $ANDROID_NDK_HOME"

OUT_DIR="$APP_DIR/android/app/libs"
mkdir -p "$OUT_DIR"

PLATFORM="${THUJIA_LIBBOX_PLATFORM:-android}"
echo "Building libbox.aar (platform=$PLATFORM)"
(
  cd "$ROOT/core/sing-box"
  go run ./cmd/internal/build_libbox -target android -platform "$PLATFORM"
)
cp -f "$ROOT/core/sing-box/libbox.aar" "$OUT_DIR/libbox.aar"
echo "OK  $OUT_DIR/libbox.aar"
