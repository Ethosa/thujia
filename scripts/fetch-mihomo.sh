#!/usr/bin/env bash
# Fetch pinned MetaCubeX/mihomo binaries (Android jniLibs + Linux + optional Windows).
#
#   bash scripts/fetch-mihomo.sh
#   MIHOMO_VERSION=vX.Y.Z bash scripts/fetch-mihomo.sh   (needs matching *_SHA256 too)
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
if [[ -f "$ROOT/.github/versions.env" ]]; then
  set -a
  # shellcheck disable=SC1091
  . <(sed 's/\r$//' "$ROOT/.github/versions.env")
  set +a
fi
VERSION="${MIHOMO_VERSION:?MIHOMO_VERSION missing in .github/versions.env}"
BASE="https://github.com/MetaCubeX/mihomo/releases/download/${VERSION}"
WIN_BIN="$ROOT/app/windows/bin"
LINUX_BIN="$ROOT/app/linux/bin"
JNI="$ROOT/app/android/app/src/main/jniLibs"

need() {
  command -v "$1" >/dev/null 2>&1 || {
    echo "Missing command: $1" >&2
    exit 1
  }
}

need curl
need gzip
need sha256sum

mkdir -p "$WIN_BIN" "$LINUX_BIN"

fetch_gz() {
  local url="$1" dest="$2" expected="$3"
  echo "GET $url"
  curl -fsSL -o "$dest.gz" "$url"
  local actual
  actual="$(sha256sum "$dest.gz" | awk '{print $1}')"
  if [[ -z "$expected" || "${actual,,}" != "${expected,,}" ]]; then
    rm -f "$dest.gz"
    echo "SHA-256 mismatch for $url (expected $expected, got $actual)" >&2
    exit 1
  fi
  gzip -dc "$dest.gz" >"$dest.tmp"
  rm -f "$dest.gz"
  chmod +x "$dest.tmp" || true
  mv -f "$dest.tmp" "$dest"
}

write_ver() {
  local next_to="$1"
  local dir stem
  dir="$(dirname "$next_to")"
  stem="$(basename "$next_to")"
  stem="${stem%.*}"
  printf '%s\n' "$VERSION" >"$dir/${stem}.version.txt"
}

# Android: official gz renamed to libmihomo.so
declare -A android_map=(
  [arm64-v8a]="mihomo-android-arm64-v8-${VERSION}.gz"
  [armeabi-v7a]="mihomo-android-armv7-${VERSION}.gz"
  [x86_64]="mihomo-android-amd64-${VERSION}.gz"
)
declare -A android_sha=(
  [arm64-v8a]="${MIHOMO_ANDROID_ARM64_SHA256:-}"
  [armeabi-v7a]="${MIHOMO_ANDROID_ARMV7_SHA256:-}"
  [x86_64]="${MIHOMO_ANDROID_AMD64_SHA256:-}"
)
for abi in "${!android_map[@]}"; do
  mkdir -p "$JNI/$abi"
  dest="$JNI/$abi/libmihomo.so"
  fetch_gz "$BASE/${android_map[$abi]}" "$dest" "${android_sha[$abi]}"
  write_ver "$dest"
  echo "OK  jniLibs/$abi/libmihomo.so"
done

fetch_gz "$BASE/mihomo-linux-amd64-compatible-${VERSION}.gz" "$LINUX_BIN/mihomo" \
  "${MIHOMO_LINUX_COMPAT_SHA256:-}"
write_ver "$LINUX_BIN/mihomo"
fetch_gz "$BASE/mihomo-linux-amd64-${VERSION}.gz" "$LINUX_BIN/mihomo-arch" \
  "${MIHOMO_LINUX_SHA256:-}"
write_ver "$LINUX_BIN/mihomo-arch"
echo "OK  app/linux/bin/mihomo (+ mihomo-arch)"

if command -v unzip >/dev/null 2>&1; then
  TMPDIR="${TMPDIR:-/tmp}"
  zip="${TMPDIR}/mihomo-windows-amd64-compatible.zip"
  echo "GET $BASE/mihomo-windows-amd64-compatible-${VERSION}.zip"
  if ! curl -fsSL -o "$zip" "$BASE/mihomo-windows-amd64-compatible-${VERSION}.zip"; then
    echo "Failed to download Windows mihomo ${VERSION}" >&2
    exit 1
  fi
  {
    actual="$(sha256sum "$zip" | awk '{print $1}')"
    if [[ -z "${MIHOMO_WINDOWS_SHA256:-}" ||
      "${actual,,}" != "${MIHOMO_WINDOWS_SHA256,,}" ]]; then
      echo "SHA-256 mismatch for Windows mihomo" >&2
      exit 1
    fi
    extract="${TMPDIR}/mihomo-win-extract"
    rm -rf "$extract"
    mkdir -p "$extract"
    unzip -qo "$zip" -d "$extract"
    exe="$(find "$extract" -name 'mihomo*.exe' | head -n1)"
    if [[ -z "$exe" ]]; then
      echo "mihomo.exe not found in Windows archive" >&2
      exit 1
    fi
    cp -f "$exe" "$WIN_BIN/mihomo.exe"
    write_ver "$WIN_BIN/mihomo.exe"
    rm -rf "$extract" "$zip"
    echo "OK  app/windows/bin/mihomo.exe"
  }
else
  echo "NOTE: unzip not installed — Windows mihomo.exe not refreshed"
fi

echo "Pinned $VERSION"
