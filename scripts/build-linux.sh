#!/usr/bin/env bash
# Build Thujia for Linux (amd64): Flutter GTK bundle + .deb + Arch .pkg.tar.zst
# + AppImage.
#
# Must run on Linux (or WSL) with Flutter, Go, dpkg-deb.
# AppImage needs mksquashfs (squashfs-tools). Arch package needs zstd.
#
#   bash scripts/build-linux.sh
#   powershell -File scripts/build-linux.ps1
#
# Output:
#   dist/<version>/thujia-<version>-linux-amd64/
#   dist/<version>/thujia-<version>-linux-amd64.deb
#   dist/<version>/thujia-<version>-linux-amd64.pkg.tar.zst
#   dist/<version>/thujia-<version>-linux-amd64.AppImage

set -euo pipefail

if [[ "$(uname -s)" != "Linux" ]]; then
  echo "This script must run on Linux or WSL. From Windows: scripts/build-linux.ps1" >&2
  exit 1
fi

# WSL appends the Windows PATH; dart.exe / flutter.bat / cargo.exe must not win.
# Pinned Go lives in ~/sdk/go (see scripts/linux/ensure-toolchain.sh); rustup in ~/.cargo.
# GitHub Actions exports FLUTTER_ROOT/GOROOT instead; keep those toolchains in
# front of the WSL defaults or `flutter`/`go` disappear in CI.
export PATH="${FLUTTER_ROOT:+$FLUTTER_ROOT/bin:}${GOROOT:+$GOROOT/bin:}${HOME}/flutter/bin:${HOME}/.cargo/bin:${HOME}/sdk/go/bin:/usr/local/go/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"
export PUB_CACHE="${PUB_CACHE:-${HOME}/.pub-cache}"
export GOTOOLCHAIN="${GOTOOLCHAIN:-local}"

if [[ -n "${THUJIA_ROOT:-}" ]]; then
  ROOT="$(cd "$THUJIA_ROOT" && pwd)"
else
  ROOT="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")/.." && pwd)"
fi
APP_DIR="$ROOT/app"
BIN_DIR="$APP_DIR/linux/bin"
PUBSPEC="$APP_DIR/pubspec.yaml"
SINGBOX_SRC="$ROOT/core/sing-box"
TAGS_FILE="$SINGBOX_SRC/release/DEFAULT_BUILD_TAGS_WINDOWS"
LDFLAGS_FILE="$SINGBOX_SRC/release/LDFLAGS"
set -a
# Windows checkouts may leave CRLF; bash dies on `$'\r'` when sourcing.
# shellcheck disable=SC1091
. <(sed 's/\r$//' "$ROOT/.github/versions.env")
set +a
XRAY_VER="$XRAY_VERSION"
MIHOMO_VER="$MIHOMO_VERSION"
TMPDIR="${TMPDIR:-/tmp}"

need() {
  command -v "$1" >/dev/null 2>&1 || {
    echo "Missing command: $1" >&2
    exit 1
  }
}

# Text files from a Windows checkout may have CRLF. dpkg postinst and
# pacman .INSTALL are sourced by a Unix shell and die on `\r`
# (`syntax error near unexpected token $'\r'`).
install_lf() {
  local mode="$1" src="$2" dest="$3"
  mkdir -p "$(dirname "$dest")"
  sed 's/\r$//' "$src" >"$dest"
  chmod "$mode" "$dest"
}

need flutter
need go
need dpkg-deb
need tar
need curl
need unzip
need sha256sum
need python3

verify_sha256() {
  local file="$1" expected="$2"
  local actual
  actual="$(sha256sum "$file" | awk '{print $1}')"
  if [[ -z "$expected" || "${actual,,}" != "${expected,,}" ]]; then
    echo "SHA-256 mismatch for $file (expected $expected, got $actual)" >&2
    exit 1
  fi
}

mkdir -p "$BIN_DIR"

version="$(sed -n 's/^version:[[:space:]]*\([0-9][^+[:space:]]*\).*/\1/p' "$PUBSPEC" | head -n1)"
version_code="$(sed -n 's/^version:.*+\([0-9][0-9]*\).*/\1/p' "$PUBSPEC" | head -n1)"
version_code="${version_code:-0}"
if [[ -z "$version" ]]; then
  echo "No version: in $PUBSPEC" >&2
  exit 1
fi

echo "Thujia $version+$version_code (linux-amd64)"

# --- sing-box ---
singbox="$BIN_DIR/sing-box"
tags="$(tr -d '\r' < "$TAGS_FILE" | tr -d '\n')"
# Pinned tag, not `git describe`: the patched tree is always "dirty".
sb_ver="${SINGBOX_VERSION#v}"
# Clone/patch sing-box at the pinned tag (no-op when already current).
bash "$ROOT/scripts/ci/fetch-sing-box.sh"
sb_stamp="$(cat "$SINGBOX_SRC/.git/.thujia-patches" 2>/dev/null || true)
$tags"
ldflags_shared=""
if [[ -f "$LDFLAGS_FILE" ]]; then
  ldflags_shared="$(tr -d '\r' < "$LDFLAGS_FILE" | tr -d '\n')"
fi
if [[ -x "$singbox" ]] &&
  [[ "$(cat "$BIN_DIR/sing-box.build-stamp.txt" 2>/dev/null || true)" != "$sb_stamp" ]]; then
  rm -f "$singbox" "$BIN_DIR/sing-box.version.txt"
fi
if [[ ! -x "$singbox" ]]; then
  echo "Building sing-box with tags: $tags"
  (
    cd "$SINGBOX_SRC"
    export CGO_ENABLED=0 GOOS=linux GOARCH=amd64
    go build -trimpath -o "$singbox" -tags "$tags" \
      -ldflags="-s -w -buildid= -X github.com/sagernet/sing-box/constant.Version=$sb_ver $ldflags_shared" \
      ./cmd/sing-box
  )
  printf '%s' "$sb_stamp" >"$BIN_DIR/sing-box.build-stamp.txt"
fi
chmod +x "$singbox" || true

# Naive outbound (with_purego): sing-box dlopens libcronet.so next to itself.
cronet_ver="$(tr -d '\r\n' <"$SINGBOX_SRC/.github/CRONET_GO_VERSION")"
cronet="$BIN_DIR/libcronet.so"
if [[ ! -f "$cronet" ]] ||
  [[ "$(cat "$BIN_DIR/libcronet.version.txt" 2>/dev/null || true)" != "$cronet_ver" ]]; then
  echo "Downloading libcronet.so ($cronet_ver) for Naive outbound..."
  # Commit-addressed URL: content is fixed by the pinned cronet-go commit.
  curl -fsSL -o "$cronet.tmp" \
    "https://raw.githubusercontent.com/SagerNet/cronet-go/${cronet_ver}/lib/linux_amd64/libcronet.so"
  if [[ "$(head -c 4 "$cronet.tmp" | od -An -tx1 | tr -d ' \n')" != "7f454c46" ]]; then
    rm -f "$cronet.tmp"
    echo "libcronet.so download is not an ELF file (LFS pointer?)" >&2
    exit 1
  fi
  mv -f "$cronet.tmp" "$cronet"
  printf '%s\n' "$cronet_ver" >"$BIN_DIR/libcronet.version.txt"
fi
"$singbox" version -n >"$BIN_DIR/sing-box.version.txt" 2>/dev/null || \
  echo "$sb_ver" >"$BIN_DIR/sing-box.version.txt"

# --- xray ---
xray="$BIN_DIR/xray"
if [[ -x "$xray" ]] &&
  ! grep -qF "$XRAY_VER" "$BIN_DIR/xray.version.txt" 2>/dev/null; then
  rm -f "$xray" "$BIN_DIR/xray.version.txt"
fi
if [[ ! -x "$xray" ]]; then
  echo "Downloading xray $XRAY_VER..."
  zip="$TMPDIR/xray-linux-64.zip"
  curl -fsSL -o "$zip" \
    "https://github.com/XTLS/Xray-core/releases/download/${XRAY_VER}/Xray-linux-64.zip"
  verify_sha256 "$zip" "$XRAY_LINUX_SHA256"
  extract="$TMPDIR/xray-linux-extract"
  rm -rf "$extract"
  mkdir -p "$extract"
  unzip -qo "$zip" -d "$extract"
  found="$(find "$extract" -name xray -type f | head -n1)"
  [[ -n "$found" ]] || { echo "xray binary missing from zip" >&2; exit 1; }
  cp "$found" "$xray"
  chmod +x "$xray"
fi
"$xray" version 2>/dev/null | head -n1 >"$BIN_DIR/xray.version.txt" || echo "$XRAY_VER" >"$BIN_DIR/xray.version.txt"

# --- mihomo (ubuntu-like compatible binary) ---
mihomo="$BIN_DIR/mihomo"
if [[ -x "$mihomo" ]] &&
  ! grep -qF "$MIHOMO_VER" "$BIN_DIR/mihomo.version.txt" 2>/dev/null; then
  rm -f "$mihomo" "$BIN_DIR/mihomo.version.txt"
fi
if [[ ! -x "$mihomo" ]]; then
  echo "Downloading mihomo $MIHOMO_VER (linux-amd64-compatible)..."
  gz="$TMPDIR/mihomo-linux-amd64-compatible.gz"
  curl -fsSL -o "$gz" \
    "https://github.com/MetaCubeX/mihomo/releases/download/${MIHOMO_VER}/mihomo-linux-amd64-compatible-${MIHOMO_VER}.gz"
  verify_sha256 "$gz" "$MIHOMO_LINUX_COMPAT_SHA256"
  gzip -dc "$gz" >"$mihomo"
  chmod +x "$mihomo"
  echo "$MIHOMO_VER" >"$BIN_DIR/mihomo.version.txt"
fi
chmod +x "$mihomo" || true

mihomo_arch="$BIN_DIR/mihomo-arch"
if [[ -x "$mihomo_arch" ]] &&
  ! grep -qF "$MIHOMO_VER" "$BIN_DIR/mihomo-arch.version.txt" 2>/dev/null; then
  rm -f "$mihomo_arch" "$BIN_DIR/mihomo-arch.version.txt"
fi
if [[ ! -x "$mihomo_arch" ]]; then
  echo "Downloading mihomo $MIHOMO_VER (linux-amd64 / Arch)..."
  gz="$TMPDIR/mihomo-linux-amd64.gz"
  curl -fsSL -o "$gz" \
    "https://github.com/MetaCubeX/mihomo/releases/download/${MIHOMO_VER}/mihomo-linux-amd64-${MIHOMO_VER}.gz"
  verify_sha256 "$gz" "$MIHOMO_LINUX_SHA256"
  gzip -dc "$gz" >"$mihomo_arch"
  chmod +x "$mihomo_arch"
  echo "$MIHOMO_VER" >"$BIN_DIR/mihomo-arch.version.txt"
fi

# --- TrustTunnel ---
trusttunnel="$BIN_DIR/trusttunnel"
if [[ -x "$trusttunnel" ]] &&
  ! grep -qF "$TRUSTTUNNEL_VERSION" "$BIN_DIR/trusttunnel.version.txt" 2>/dev/null; then
  rm -f "$trusttunnel" "$BIN_DIR/trusttunnel.version.txt"
fi
if [[ ! -x "$trusttunnel" ]]; then
  echo "Downloading TrustTunnel $TRUSTTUNNEL_VERSION..."
  tgz="$TMPDIR/trusttunnel-linux-x86_64.tar.gz"
  curl -fsSL -o "$tgz" \
    "https://github.com/TrustTunnel/TrustTunnelClient/releases/download/${TRUSTTUNNEL_VERSION}/trusttunnel_client-${TRUSTTUNNEL_VERSION}-linux-x86_64.tar.gz"
  verify_sha256 "$tgz" "$TRUSTTUNNEL_LINUX_SHA256"
  extract="$TMPDIR/trusttunnel-linux-extract"
  rm -rf "$extract"
  mkdir -p "$extract"
  tar -xzf "$tgz" -C "$extract"
  found="$(find "$extract" -name trusttunnel_client -type f | head -n1)"
  [[ -n "$found" ]] || { echo "trusttunnel_client missing from archive" >&2; exit 1; }
  cp "$found" "$trusttunnel"
  chmod +x "$trusttunnel"
  printf '%s\n' "$TRUSTTUNNEL_VERSION" >"$BIN_DIR/trusttunnel.version.txt"
fi

build_go_sidecar() {
  local name="$1"
  local src="$2"
  local pkg="$3"
  local expected="$4"
  local dest="$BIN_DIR/$name"
  if [[ -x "$dest" ]]; then
    if grep -qF "$expected" "$BIN_DIR/$name.version.txt" 2>/dev/null; then
      return 0
    fi
    rm -f "$dest" "$BIN_DIR/$name.version.txt"
  fi
  if [[ ! -d "$src" ]]; then
    echo "ERROR: $name source missing ($src)" >&2
    exit 1
  fi
  echo "Building $name..."
  (
    cd "$src"
    export CGO_ENABLED=0 GOOS=linux GOARCH=amd64
    go build -trimpath -ldflags='-s -w -checklinkname=0' -o "$dest" "$pkg"
  ) || {
    echo "ERROR: $name build failed (go=$(command -v go) $(go version 2>/dev/null || true))" >&2
    exit 1
  }
  if [[ -x "$dest" ]]; then
    chmod +x "$dest"
    echo "$expected" >"$BIN_DIR/$name.version.txt"
  else
    echo "ERROR: $name binary missing after build" >&2
    exit 1
  fi
}

bash "$ROOT/scripts/ci/fetch-openflux.sh"
bash "$ROOT/scripts/ci/fetch-olcrtc.sh"
python3 "$ROOT/scripts/gen-core-versions.py" --check
build_go_sidecar olcrtc "$ROOT/tmp_olcbox/olcrtc" ./cmd/olcrtc "$OLCRTC_SHA"
build_go_sidecar openflux "$ROOT/tmp_olcbox/openflux" . "$OPENFLUX_SHA"
build_go_sidecar mieru "$ROOT/third_party/mieru" ./cmd/mieru "$MIERU_VERSION"
build_go_sidecar qwdtt "$ROOT/third_party/qwdtt/go_client" . "$QWDTT_VERSION"

build_csqtt() {
  local dest="$BIN_DIR/csqtt"
  local src="$ROOT/third_party/csqtt/rust-client"
  local expected="${CSQTT_VERSION:-}"
  if [[ -x "$dest" && -n "$expected" && -f "$BIN_DIR/csqtt.version.txt" ]]; then
    if [[ "$(tr -d '\r\n' <"$BIN_DIR/csqtt.version.txt")" == "$expected" ]]; then
      return
    fi
  fi
  if [[ ! -f "$src/Cargo.toml" ]]; then
    echo "ERROR: CSQTT rust-client missing — cannot ship without csqtt" >&2
    exit 1
  fi
  export PATH="${HOME}/.cargo/bin:$PATH"
  if ! command -v cargo >/dev/null 2>&1; then
    echo "ERROR: cargo missing — run scripts/linux/ensure-toolchain.sh (rustup). Required for csqtt" >&2
    exit 1
  fi
  local pinned_rust="${CSQTT_RUST:-}"
  if [[ -n "$pinned_rust" ]] && command -v rustup >/dev/null 2>&1; then
    local active
    active="$(rustup show active-toolchain 2>/dev/null || true)"
    if [[ "$active" != *"$pinned_rust"* ]]; then
      echo "Ensuring rustc $pinned_rust for CSQTT..."
      rustup toolchain install "$pinned_rust"
    fi
  fi
  echo "Building csqtt ($expected)..."
  # Cursor/CI may set CARGO_TARGET_DIR to a sandbox cache; force local output.
  local prev_target_dir="${CARGO_TARGET_DIR-}"
  export CARGO_TARGET_DIR="$src/target"
  (
    cd "$src"
    if [[ -n "$pinned_rust" ]] && command -v rustup >/dev/null 2>&1; then
      rustup run "$pinned_rust" cargo build --release
    else
      cargo build --release
    fi
  ) || { echo "ERROR: csqtt build failed" >&2; exit 1; }
  if [[ -n "${prev_target_dir}" ]]; then
    export CARGO_TARGET_DIR="$prev_target_dir"
  else
    unset CARGO_TARGET_DIR
  fi
  local built="$src/target/release/csqtt"
  [[ -x "$built" ]] || built="$src/target/release/client"
  if [[ ! -x "$built" ]]; then
    echo "ERROR: csqtt binary not found after cargo build" >&2
    exit 1
  fi
  cp -f "$built" "$dest"
  chmod +x "$dest"
  echo "$expected" >"$BIN_DIR/csqtt.version.txt"
}

build_csqtt

# --- Flutter ---
echo "flutter build linux --release ($version+$version_code)"
split_debug="$ROOT/build/linux-debug-info"
mkdir -p "$split_debug"
(
  cd "$APP_DIR"
  flutter build linux --release \
    --tree-shake-icons \
    --obfuscate \
    --split-debug-info="$split_debug" \
    --dart-define="THUJIA_VERSION=$version" \
    --dart-define="THUJIA_VERSION_CODE=$version_code"
)

bundle="$APP_DIR/build/linux/x64/release/bundle"
if [[ ! -x "$bundle/thujia" ]]; then
  echo "thujia missing in $bundle" >&2
  exit 1
fi

cp -f "$singbox" "$bundle/sing-box"
cp -f "$xray" "$bundle/xray"
cp -f "$mihomo" "$bundle/mihomo"
cp -f "$cronet" "$bundle/libcronet.so"
chmod +x "$bundle/sing-box" "$bundle/xray" "$bundle/mihomo"
geo_src="$APP_DIR/assets/geodata"
geo_dest="$bundle/geodata"
if [[ ! -f "$geo_src/geoip.dat" || ! -f "$geo_src/geosite.dat" ]]; then
  echo "Desktop Xray geodata missing; downloading verified manifest..."
  python3 "$ROOT/scripts/fetch-russia-geodata.py"
fi
mkdir -p "$geo_dest"
geo_copied=0
for name in geoip.dat geosite.dat geoip-ru.srs geosite-ru-available-only-inside.srs; do
  if [[ -f "$geo_src/$name" ]]; then
    cp -f "$geo_src/$name" "$geo_dest/"
    geo_copied=$((geo_copied + 1))
  fi
done
[[ "$geo_copied" -eq 4 ]] || { echo "Incomplete desktop geodata: $geo_copied/4" >&2; exit 1; }
echo "Copied $geo_copied geodata file(s) next to thujia"
for side in trusttunnel olcrtc mieru qwdtt csqtt openflux; do
  if [[ -x "$BIN_DIR/$side" ]]; then
    cp -f "$BIN_DIR/$side" "$bundle/$side"
    chmod +x "$bundle/$side"
  fi
done
for v in sing-box.version.txt xray.version.txt mihomo.version.txt trusttunnel.version.txt olcrtc.version.txt mieru.version.txt qwdtt.version.txt csqtt.version.txt openflux.version.txt; do
  [[ -f "$BIN_DIR/$v" ]] && cp -f "$BIN_DIR/$v" "$bundle/"
done

out_dir="$ROOT/dist/$version/thujia-$version-linux-amd64"
rm -rf "$out_dir"
mkdir -p "$out_dir"
cp -a "$bundle/." "$out_dir/"
echo "OK  $out_dir"

# --- .deb (Ubuntu/Debian) ---
deb_root="$TMPDIR/thujia-deb-$$"
rm -rf "$deb_root"
mkdir -p "$deb_root/DEBIAN" \
  "$deb_root/usr/lib/thujia" \
  "$deb_root/usr/bin" \
  "$deb_root/usr/share/applications" \
  "$deb_root/usr/share/icons/hicolor/256x256/apps"
cp -a "$bundle/." "$deb_root/usr/lib/thujia/"
install_lf 0755 "$ROOT/scripts/linux/thujia-wrapper.sh" "$deb_root/usr/bin/thujia"
install_lf 0644 "$ROOT/scripts/linux/thujia.desktop" \
  "$deb_root/usr/share/applications/thujia.desktop"
install -m 0644 "$APP_DIR/assets/icon/thujia.png" \
  "$deb_root/usr/share/icons/hicolor/256x256/apps/thujia.png"
install_lf 0755 "$ROOT/scripts/linux/postinst" "$deb_root/DEBIAN/postinst"
install_lf 0755 "$ROOT/scripts/linux/prerm" "$deb_root/DEBIAN/prerm"
size_kb="$(du -sk "$deb_root/usr" | awk '{print $1}')"
cat >"$deb_root/DEBIAN/control" <<EOF
Package: thujia
Version: $version-$version_code
Section: net
Priority: optional
Architecture: amd64
Maintainer: Ethosa and horanchikk
Installed-Size: $size_kb
Depends: libgtk-3-0, libblkid1, liblzma5, libstdc++6, libglu1-mesa, libsecret-1-0
Description: Personal multi-protocol VPN client
 Import your own subscription. No accounts or first-party servers.
 Tunneled via bundled sing-box, Xray, and mihomo.
EOF
deb_out="$ROOT/dist/$version/thujia-$version-linux-amd64.deb"
rm -f "$deb_out"
dpkg-deb --root-owner-group --build "$deb_root" "$deb_out"
rm -rf "$deb_root"
echo "OK  $deb_out"

# --- Arch pkg.tar.zst (pacman layout; no makepkg required) ---
pkg_out="$ROOT/dist/$version/thujia-$version-linux-amd64.pkg.tar.zst"
if command -v zstd >/dev/null 2>&1 || tar --help 2>&1 | grep -q zstd; then
  pkg_root="$TMPDIR/thujia-pkg-$$"
  rm -rf "$pkg_root"
  mkdir -p "$pkg_root/usr/lib/thujia" \
    "$pkg_root/usr/bin" \
    "$pkg_root/usr/share/applications" \
    "$pkg_root/usr/share/icons/hicolor/256x256/apps"
  cp -a "$bundle/." "$pkg_root/usr/lib/thujia/"
  install_lf 0755 "$ROOT/scripts/linux/thujia-wrapper.sh" "$pkg_root/usr/bin/thujia"
  install_lf 0644 "$ROOT/scripts/linux/thujia.desktop" \
    "$pkg_root/usr/share/applications/thujia.desktop"
  install -m 0644 "$APP_DIR/assets/icon/thujia.png" \
    "$pkg_root/usr/share/icons/hicolor/256x256/apps/thujia.png"
  install_lf 0644 "$ROOT/scripts/linux/thujia.install" "$pkg_root/.INSTALL"
  install_lf 0755 "$ROOT/scripts/linux/prerm" "$pkg_root/usr/lib/thujia/prerm"
  if grep -q $'\r' "$pkg_root/.INSTALL"; then
    echo "CRLF left in $pkg_root/.INSTALL" >&2
    exit 1
  fi
  if [[ -x "$BIN_DIR/mihomo-arch" ]]; then
    cp -f "$BIN_DIR/mihomo-arch" "$pkg_root/usr/lib/thujia/mihomo"
    chmod +x "$pkg_root/usr/lib/thujia/mihomo"
  fi
  size="$(du -sb "$pkg_root/usr" | awk '{print $1}')"
  builddate="$(date +%s)"
  cat >"$pkg_root/.PKGINFO" <<EOF
pkgname = thujia
pkgbase = thujia
pkgver = $version-$version_code
pkgdesc = Personal multi-protocol VPN client
url = 
builddate = $builddate
packager = Thujia
size = $size
arch = x86_64
license = custom
depend = gtk3
depend = libglvnd
depend = libsecret
EOF
  rm -f "$pkg_out"
  (
    cd "$pkg_root"
    if tar --help 2>&1 | grep -q -- '--zstd'; then
      tar --zstd -cf "$pkg_out" .PKGINFO .INSTALL usr
    else
      tar -cf - .PKGINFO .INSTALL usr | zstd -T0 -o "$pkg_out"
    fi
  )
  rm -rf "$pkg_root"
  echo "OK  $pkg_out"
else
  echo "NOTE: skip Arch package (need zstd or tar --zstd)."
fi

# --- AppImage (type-2 runtime + squashfs; no FUSE needed to *build*) ---
appimage_out="$ROOT/dist/$version/thujia-$version-linux-amd64.AppImage"
if command -v mksquashfs >/dev/null 2>&1; then
  echo "Building AppImage..."
  appdir="$TMPDIR/thujia-appdir-$$"
  rm -rf "$appdir"
  mkdir -p "$appdir/usr/lib/thujia" \
    "$appdir/usr/bin" \
    "$appdir/usr/share/applications" \
    "$appdir/usr/share/icons/hicolor/256x256/apps"
  cp -a "$bundle/." "$appdir/usr/lib/thujia/"
  install_lf 0755 "$ROOT/scripts/linux/AppRun" "$appdir/AppRun"
  cat >"$appdir/usr/bin/thujia" <<'EOF'
#!/bin/sh
exec "$(dirname "$(readlink -f "$0")")/../lib/thujia/thujia" "$@"
EOF
  chmod 0755 "$appdir/usr/bin/thujia"
  install_lf 0644 "$ROOT/scripts/linux/thujia.desktop" "$appdir/thujia.desktop"
  install_lf 0644 "$ROOT/scripts/linux/thujia.desktop" \
    "$appdir/usr/share/applications/thujia.desktop"
  install -m 0644 "$APP_DIR/assets/icon/thujia.png" "$appdir/thujia.png"
  install -m 0644 "$APP_DIR/assets/icon/thujia.png" \
    "$appdir/usr/share/icons/hicolor/256x256/apps/thujia.png"
  cp -f "$appdir/thujia.png" "$appdir/.DirIcon"

  cache="${XDG_CACHE_HOME:-$HOME/.cache}/thujia-build"
  mkdir -p "$cache"
  runtime="$cache/runtime-x86_64-${APPIMAGE_RUNTIME_VERSION}"
  runtime_url="https://github.com/AppImage/type2-runtime/releases/download/${APPIMAGE_RUNTIME_VERSION}/runtime-x86_64"
  if [[ ! -s "$runtime" ]]; then
    echo "Downloading AppImage type2 runtime ${APPIMAGE_RUNTIME_VERSION}..."
    curl -fsSL -o "$runtime.tmp" "$runtime_url"
    mv -f "$runtime.tmp" "$runtime"
  fi
  verify_sha256 "$runtime" "$APPIMAGE_RUNTIME_SHA256"
  {
    squash="$TMPDIR/thujia-$$.squashfs"
    rm -f "$squash"
    mksquashfs_comp=( -comp gzip -b 256K )
    if mksquashfs -help 2>&1 | grep -qiE '(^|[[:space:]])zstd([[:space:],]|$)'; then
      mksquashfs_comp=( -comp zstd -Xcompression-level 8 -b 256K )
    fi
    mksquashfs "$appdir" "$squash" -all-root -noappend "${mksquashfs_comp[@]}" >/dev/null
    rm -f "$appimage_out"
    cat "$runtime" "$squash" >"$appimage_out"
    chmod 0755 "$appimage_out"
    rm -f "$squash"
    echo "OK  $appimage_out"
  }
  rm -rf "$appdir"
else
  echo "NOTE: skip AppImage (need mksquashfs: sudo apt-get install -y squashfs-tools)."
fi

echo "Done."
