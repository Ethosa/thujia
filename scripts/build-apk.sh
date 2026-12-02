#!/usr/bin/env bash
# Build Thujia APKs. thujiaAbis MUST be written to android/gradle.properties —
# Gradle daemons ignore ORG_GRADLE_PROJECT_thujiaAbis.
#
#   bash scripts/build-apk.sh              # arm64
#   bash scripts/build-apk.sh arm
#   bash scripts/build-apk.sh universal
#   bash scripts/build-apk.sh splits       # arm64 + arm (no universal)
#   bash scripts/build-apk.sh all          # arm64 + arm + universal (no x64-only)
#
# Output: dist/<version>/thujia-<version>-<abi>.apk
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_DIR="$ROOT/app"
PROPS="$APP_DIR/android/gradle.properties"
PUBSPEC="$APP_DIR/pubspec.yaml"
APK_SRC="$APP_DIR/build/app/outputs/flutter-apk/app-release.apk"
TARGET="${1:-arm64}"

need() {
  command -v "$1" >/dev/null 2>&1 || {
    echo "Missing command: $1" >&2
    exit 1
  }
}

need flutter
need sed

version_name="$(sed -n 's/^version:[[:space:]]*\([0-9][^+[:space:]]*\).*/\1/p' "$PUBSPEC" | head -n1)"
version_code="$(sed -n 's/^version:.*+\([0-9][0-9]*\).*/\1/p' "$PUBSPEC" | head -n1)"
version_code="${version_code:-0}"
if [[ -z "$version_name" ]]; then
  echo "No version: in $PUBSPEC" >&2
  exit 1
fi

abis_for() {
  case "$1" in
    arm64) echo "arm64-v8a" ;;
    arm) echo "armeabi-v7a" ;;
    x64) echo "x86_64" ;;
    universal) echo "armeabi-v7a,arm64-v8a,x86_64" ;;
    *) echo "unknown target: $1" >&2; return 1 ;;
  esac
}

platforms_for() {
  case "$1" in
    arm64) echo "android-arm64" ;;
    arm) echo "android-arm" ;;
    x64) echo "android-x64" ;;
    universal) echo "android-arm,android-arm64,android-x64" ;;
  esac
}

label_for() {
  case "$1" in
    arm64) echo "arm64-v8a" ;;
    arm) echo "armeabi-v7a" ;;
    x64) echo "x86_64" ;;
    universal) echo "universal" ;;
  esac
}

set_thujia_abis() {
  local abis="$1"
  if ! grep -q '^thujiaAbis=' "$PROPS"; then
    echo "thujiaAbis= missing in $PROPS" >&2
    exit 1
  fi
  sed -i.bak -e "s/^thujiaAbis=.*/thujiaAbis=${abis}/" "$PROPS"
  rm -f "$PROPS.bak"
}

stop_gradle_daemon() {
  if [[ -x "$APP_DIR/android/gradlew" ]]; then
    (cd "$APP_DIR/android" && ./gradlew --stop) >/dev/null 2>&1 || true
  fi
}

build_one() {
  local name="$1"
  local abis platforms label
  abis="$(abis_for "$name")"
  platforms="$(platforms_for "$name")"
  label="$(label_for "$name")"
  echo ""
  echo "=== $name  abis=$abis  platform=$platforms ==="
  set_thujia_abis "$abis"
  stop_gradle_daemon
  local split_debug="$ROOT/build/android-debug-info"
  mkdir -p "$split_debug"
  (
    cd "$APP_DIR"
    flutter build apk --release --target-platform "$platforms" \
      --tree-shake-icons \
      --obfuscate \
      --split-debug-info="$split_debug" \
      --dart-define="THUJIA_VERSION=$version_name" \
      --dart-define="THUJIA_VERSION_CODE=$version_code"
  )
  if [[ ! -f "$APK_SRC" ]]; then
    echo "APK missing: $APK_SRC" >&2
    exit 1
  fi
  local out_dir="$ROOT/dist/$version_name"
  mkdir -p "$out_dir"
  local dest="$out_dir/thujia-$version_name-$label.apk"
  cp -f "$APK_SRC" "$dest"
  echo "OK  $dest"
}

ORIGINAL="$(sed -n 's/^thujiaAbis=//p' "$PROPS" | head -n1)"
cleanup() {
  set_thujia_abis "$ORIGINAL"
  echo ""
  echo "restored thujiaAbis=$ORIGINAL"
}
trap cleanup EXIT

case "$TARGET" in
  all)
    for n in arm64 arm universal; do
      build_one "$n"
    done
    ;;
  splits)
    for n in arm64 arm; do
      build_one "$n"
    done
    ;;
  arm64|arm|x64|universal)
    build_one "$TARGET"
    ;;
  *)
    echo "Usage: $0 [arm64|arm|x64|universal|splits|all]" >&2
    exit 1
    ;;
esac
