#!/usr/bin/env bash
# Build the GPL command-line sidecars as Android PIE executables. Android
# packages native executables from jniLibs when they use a lib*.so name.
set -euo pipefail
# shellcheck source=common.sh
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/common.sh"

need go
bash "$ROOT/scripts/ci/fetch-openflux.sh"

# Go's android/arm and android/amd64 PIE links need external linking -> cgo +
# NDK clang. arm64 links without cgo, so it stays a small pure-Go binary.
android_cgo() {
  case "$1" in
    arm|amd64) echo 1 ;;
    *) echo 0 ;;
  esac
}

android_cc() {
  local triple=""
  case "$1" in
    arm) triple="armv7a-linux-androideabi26" ;;
    amd64) triple="x86_64-linux-android26" ;;
    *) echo ""; return 0 ;;
  esac
  local ndk="${ANDROID_NDK_HOME:-${ANDROID_NDK_ROOT:-}}"
  if [[ -z "$ndk" ]]; then
    echo "ERROR: ANDROID_NDK_HOME required for $1 cgo linking" >&2
    return 1
  fi
  local host_tag="linux-x86_64"
  [[ "$(uname -s)" == "Darwin" ]] && host_tag="darwin-x86_64"
  local cc="$ndk/toolchains/llvm/prebuilt/$host_tag/bin/$triple-clang"
  if [[ ! -x "$cc" ]]; then
    echo "ERROR: missing NDK clang: $cc" >&2
    return 1
  fi
  echo "$cc"
}

abis=(arm64-v8a armeabi-v7a x86_64)
for abi in "${abis[@]}"; do
  case "$abi" in
    arm64-v8a) goarch=arm64 ;;
    armeabi-v7a) goarch=arm ;;
    x86_64) goarch=amd64 ;;
  esac

  out="$APP_DIR/android/app/src/main/jniLibs/$abi"
  mkdir -p "$out"

  echo "Building qWDTT $QWDTT_VERSION for $abi"
  (
    cd "$ROOT/third_party/qwdtt/go_client"
    cgo="$(android_cgo "$goarch")"
    cc="$(android_cc "$goarch")"
    CGO_ENABLED="$cgo" CC="$cc" GOOS=android GOARCH="$goarch" \
      go build -trimpath -buildmode=pie -ldflags="-s -w -checklinkname=0" \
      -o "$out/libqwdtt.so" .
  )

  echo "Building OpenFlux $OPENFLUX_SHA for $abi"
  (
    cd "$ROOT/tmp_olcbox/openflux"
    cp "$ROOT/third_party/openflux/dns_android.go" ./dns_android.go
    # -checklinkname=0: Go 1.26 dropped net.zoneCache; anet v0.0.5 still
    # references it. The cache update is a no-op; the binary still links.
    cgo="$(android_cgo "$goarch")"
    cc="$(android_cc "$goarch")"
    CGO_ENABLED="$cgo" CC="$cc" GOOS=android GOARCH="$goarch" \
      go build -trimpath -buildmode=pie -ldflags="-s -w -checklinkname=0" \
      -o "$out/libopenflux.so" .
  )

  echo "Building CSQTT $CSQTT_VERSION for $abi"
  (
    cd "$ROOT/third_party/csqtt/rust-client"
    if ! command -v cargo >/dev/null 2>&1; then
      echo "ERROR: cargo missing — required to build libcsqtt.so for $abi" >&2
      exit 1
    fi
    if ! command -v cargo-ndk >/dev/null 2>&1 && ! cargo ndk -V >/dev/null 2>&1; then
      cargo install cargo-ndk --locked
    fi
    cargo ndk -t "$abi" -P 26 build --release
    rust_triple=""
    case "$abi" in
      arm64-v8a) rust_triple=aarch64-linux-android ;;
      armeabi-v7a) rust_triple=armv7-linux-androideabi ;;
      x86_64) rust_triple=x86_64-linux-android ;;
    esac
    src="target/${rust_triple}/release/csqtt"
    [[ -f "$src" ]] || src="target/${rust_triple}/release/client"
    if [[ ! -f "$src" ]]; then
      echo "ERROR: libcsqtt.so source binary missing for $abi" >&2
      exit 1
    fi
    cp -f "$src" "$out/libcsqtt.so"
  ) || exit 1

  printf '%s\n' "$QWDTT_VERSION" >"$out/libqwdtt.version.txt"
  printf '%s\n' "$CSQTT_VERSION" >"$out/libcsqtt.version.txt"
  printf '%s\n' "$OPENFLUX_SHA" >"$out/libopenflux.version.txt"
done
