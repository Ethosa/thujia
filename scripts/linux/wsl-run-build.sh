#!/bin/bash
set -euo pipefail
export PATH="$HOME/flutter/bin:$HOME/.cargo/bin:$HOME/sdk/go/bin:/usr/local/go/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"
export PUB_CACHE="$HOME/.pub-cache"
export THUJIA_ROOT="$HOME/thujia-build"
SRC="${THUJIA_SRC:-/mnt/e/vpn_mastery}"

echo "== toolchain =="
echo "flutter=$(command -v flutter)"
echo "dart=$(command -v dart)"
if [[ ! -x "$HOME/flutter/bin/flutter" ]]; then
  echo "Linux Flutter SDK missing at $HOME/flutter" >&2
  exit 1
fi
# Pinned Go + rustup (csqtt / qwdtt need these; apt golang is too old).
export THUJIA_SRC="$SRC"
sed 's/\r$//' "$SRC/scripts/linux/ensure-toolchain.sh" > /tmp/thujia-ensure-toolchain.sh
bash /tmp/thujia-ensure-toolchain.sh
export PATH="$HOME/flutter/bin:$HOME/.cargo/bin:$HOME/sdk/go/bin:/usr/local/go/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"

echo "== rsync to $THUJIA_ROOT =="
mkdir -p "$THUJIA_ROOT"
# Keep third_party/ out of the main tree (huge / often incomplete on Windows),
# then pull only the sidecar sources the Linux build compiles.
rsync -a --delete \
  --exclude '.git/' \
  --exclude 'app/build/' \
  --exclude 'app/.dart_tool/' \
  --exclude 'app_logs/' \
  --exclude 'dist/' \
  --exclude 'third_party/' \
  --exclude 'app/android/app/src/main/jniLibs/' \
  --exclude 'app/windows/bin/' \
  --exclude 'app/linux/bin/mihomo' \
  --exclude 'app/linux/bin/mihomo-arch' \
  "$SRC/" "$THUJIA_ROOT/"
mkdir -p "$THUJIA_ROOT/app/linux/bin"
for f in mihomo mihomo-arch; do
  if [[ -f "$SRC/app/linux/bin/$f" && ! -f "$THUJIA_ROOT/app/linux/bin/$f" ]]; then
    cp -f "$SRC/app/linux/bin/$f" "$THUJIA_ROOT/app/linux/bin/$f"
    chmod +x "$THUJIA_ROOT/app/linux/bin/$f" || true
  fi
done
if [[ -d "$SRC/core/sing-box/.git" ]]; then
  rsync -a "$SRC/core/sing-box/.git/" "$THUJIA_ROOT/core/sing-box/.git/"
fi

sync_tp() {
  local rel="$1"
  local from="$SRC/third_party/$rel"
  local to="$THUJIA_ROOT/third_party/$rel"
  if [[ ! -d "$from" ]]; then
    echo "WARN: missing third_party/$rel (needed for Linux sidecars)" >&2
    return 0
  fi
  mkdir -p "$(dirname "$to")"
  rsync -a --delete \
    --exclude '.git/' \
    --exclude 'target/' \
    --exclude 'node_modules/' \
    "$from/" "$to/"
}
sync_tp 'csqtt'
sync_tp 'mieru'
sync_tp 'qwdtt/go_client'

# Windows checkout → CRLF. bash `source` and pacman .INSTALL die on `$'\r'`.
find "$THUJIA_ROOT/scripts" -type f \( \
  -name '*.sh' -o -name '*.install' -o -name 'postinst' -o -name 'AppRun' \
  -o -name '*.desktop' \
\) -print0 | xargs -0 -r sed -i 's/\r$//'
find "$THUJIA_ROOT/.github" -type f \( -name '*.env' -o -name '*.sh' \) \
  -print0 2>/dev/null | xargs -0 -r sed -i 's/\r$//'

echo "== build =="
sed 's/\r$//' "$THUJIA_ROOT/scripts/build-linux.sh" > /tmp/thujia-build-linux.sh
chmod +x /tmp/thujia-build-linux.sh
bash /tmp/thujia-build-linux.sh

echo "== copy dist back =="
mkdir -p "$SRC/dist"
rsync -a "$THUJIA_ROOT/dist/" "$SRC/dist/"
echo Done.
find "$SRC/dist" -maxdepth 2 -type f -printf '%p %s\n'
