#!/usr/bin/env bash
# Build Thujia iOS IPA and macOS .app (Packet Tunnel extensions).
#
#   bash scripts/build-apple.sh
#   bash scripts/build-apple.sh ios
#   bash scripts/build-apple.sh macos
#
# Libbox.xcframework is rebuilt whenever the pinned sing-box tag or the
# Thujia patch set changes (stamp next to the framework).
# Without Apple signing secrets: unsigned .app / Payload zip.
set -euo pipefail
# shellcheck source=ci/common.sh
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/ci/common.sh"

need flutter
need go

TARGET="${1:-all}"
version="$(app_version_name)"
version_code="$(app_version_code)"
OUT="$ROOT/dist/$version"
mkdir -p "$OUT"

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "Apple builds must run on macOS" >&2
  exit 1
fi

bash "$ROOT/scripts/ci/fetch-sing-box.sh"
py_bin="python3"
command -v python3 >/dev/null || py_bin="python"
"$py_bin" "$ROOT/scripts/ci/inject-apple-network-extensions.py"

XCFW="$ROOT/app/apple/Libbox.xcframework"
XCFW_STAMP="$ROOT/app/apple/Libbox.xcframework.stamp"
want_stamp="$(cat "$ROOT/core/sing-box/.git/.thujia-patches")"
if [[ ! -d "$XCFW" || "$(cat "$XCFW_STAMP" 2>/dev/null || true)" != "$want_stamp" ]]; then
  echo "Building Libbox.xcframework (ios,iossimulator,macos)..."
  : "${GOMOBILE_VERSION:?GOMOBILE_VERSION missing in versions.env}"
  go install "github.com/sagernet/gomobile/cmd/gomobile@$GOMOBILE_VERSION"
  go install "github.com/sagernet/gomobile/cmd/gobind@$GOMOBILE_VERSION"
  (
    cd "$ROOT/core/sing-box"
    rm -rf Libbox.xcframework
    go run ./cmd/internal/build_libbox -target apple -platform "ios,iossimulator,macos"
  )
  if [[ ! -d "$ROOT/core/sing-box/Libbox.xcframework" ]]; then
    echo "build_libbox did not produce Libbox.xcframework" >&2
    exit 1
  fi
  mkdir -p "$ROOT/app/apple"
  rm -rf "$XCFW"
  mv "$ROOT/core/sing-box/Libbox.xcframework" "$XCFW"
  printf '%s' "$want_stamp" >"$XCFW_STAMP"
fi

split_debug="$ROOT/build/apple-debug-info"
mkdir -p "$split_debug"
DART_DEFS=(
  --tree-shake-icons
  --obfuscate
  --split-debug-info="$split_debug"
  --dart-define="THUJIA_VERSION=$version"
  --dart-define="THUJIA_VERSION_CODE=$version_code"
)

build_ios() {
  echo "flutter build ios --release ($version+$version_code)"
  (
    cd "$APP_DIR"
    if [[ -n "${APPLE_CERTIFICATE_P12_BASE64:-}" ]]; then
      flutter build ipa --release "${DART_DEFS[@]}"
      ipa="$(find build/ios/ipa -name '*.ipa' | head -n1)"
      if [[ -n "$ipa" ]]; then
        cp -f "$ipa" "$OUT/thujia-$version-ios.ipa"
        echo "OK  $OUT/thujia-$version-ios.ipa"
        return
      fi
    fi
    flutter build ios --release --no-codesign "${DART_DEFS[@]}"
    app="$APP_DIR/build/ios/iphoneos/Runner.app"
    if [[ ! -d "$app" ]]; then
      echo "Runner.app missing at $app" >&2
      exit 1
    fi
    payload="$OUT/Payload"
    rm -rf "$payload" "$OUT/thujia-$version-ios-unsigned.ipa"
    mkdir -p "$payload"
    cp -a "$app" "$payload/Thujia.app"
    (
      cd "$OUT"
      zip -qr "thujia-$version-ios-unsigned.ipa" Payload
    )
    rm -rf "$payload"
    echo "OK  $OUT/thujia-$version-ios-unsigned.ipa (unsigned)"
  )
}

build_macos() {
  echo "flutter build macos --release ($version+$version_code)"
  (
    cd "$APP_DIR"
    flutter build macos --release "${DART_DEFS[@]}"
  )
  app="$(find "$APP_DIR/build/macos" -name 'Thujia.app' -o -name 'vpn_mastery.app' | head -n1)"
  if [[ -z "$app" || ! -d "$app" ]]; then
    echo "macOS .app missing under build/macos" >&2
    exit 1
  fi
  zip_out="$OUT/thujia-$version-macos.zip"
  rm -f "$zip_out"
  (
    cd "$(dirname "$app")"
    zip -qr "$zip_out" "$(basename "$app")"
  )
  echo "OK  $zip_out"
}

case "$TARGET" in
  all)
    build_ios
    build_macos
    ;;
  ios) build_ios ;;
  macos) build_macos ;;
  *)
    echo "Usage: $0 [all|ios|macos]" >&2
    exit 1
    ;;
esac
