#!/usr/bin/env bash
# Build libbox.aar for Android (all ABIs in CI, arm64 locally unless THUJIA_LIBBOX_PLATFORM is set).
set -euo pipefail
# shellcheck source=common.sh
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/common.sh"

need go
need java

go install github.com/sagernet/gomobile/cmd/gomobile@v0.1.12
go install github.com/sagernet/gomobile/cmd/gobind@v0.1.12

if [[ ! -d "$ROOT/core/sing-box/cmd/internal/build_libbox" ]]; then
  bash "$ROOT/scripts/ci/fetch-sing-box.sh"
fi

if [[ -z "${ANDROID_HOME:-}${ANDROID_SDK_ROOT:-}" ]]; then
  echo "ANDROID_HOME or ANDROID_SDK_ROOT is required" >&2
  exit 1
fi
export ANDROID_HOME="${ANDROID_HOME:-$ANDROID_SDK_ROOT}"
export ANDROID_SDK_ROOT="${ANDROID_SDK_ROOT:-$ANDROID_HOME}"

if [[ -n "${ANDROID_NDK_HOME:-}" ]]; then
  :
elif [[ -n "${ANDROID_HOME:-}" && -d "$ANDROID_HOME/ndk/${NDK_VERSION:-}" ]]; then
  export ANDROID_NDK_HOME="$ANDROID_HOME/ndk/${NDK_VERSION}"
fi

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
