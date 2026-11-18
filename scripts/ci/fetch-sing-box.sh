#!/usr/bin/env bash
# Clone pinned SagerNet/sing-box and apply Thujia patches into core/sing-box/.
set -euo pipefail
# shellcheck source=common.sh
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/common.sh"

need git
need curl

DEST="$ROOT/core/sing-box"
PATCH="$ROOT/core/patches/0001-thujia-libbox-xhttp.patch"

if [[ -d "$DEST/.git" ]]; then
  current="$(git -C "$DEST" rev-parse HEAD 2>/dev/null || true)"
  if [[ "$current" == "$SINGBOX_SHA"* ]] || [[ "$current" == "$SINGBOX_SHA" ]]; then
    if [[ -f "$DEST/cmd/internal/build_libbox/main.go" ]] &&
      grep -q 'Slim tag set for vpn_mastery' "$DEST/cmd/internal/build_libbox/main.go"; then
      echo "sing-box already at $SINGBOX_SHA with Thujia patches"
      exit 0
    fi
  fi
  echo "Refreshing $DEST"
  rm -rf "$DEST"
fi

mkdir -p "$(dirname "$DEST")"
rm -rf "$DEST"
git init "$DEST"
git -C "$DEST" remote add origin "$SINGBOX_REPO"
git -C "$DEST" fetch --depth 1 origin "$SINGBOX_SHA"
git -C "$DEST" checkout --force FETCH_HEAD
git -C "$DEST" -c advice.detachedHead=false checkout "$SINGBOX_SHA" 2>/dev/null || true

if [[ ! -f "$PATCH" ]]; then
  echo "Missing patch $PATCH" >&2
  exit 1
fi

if ! git -C "$DEST" apply --ignore-whitespace --whitespace=nowarn "$PATCH"; then
  echo "git apply failed; trying patch(1)" >&2
  need patch
  patch -d "$DEST" -p1 --forward --reject-file=- <"$PATCH"
fi

if ! grep -q 'Slim tag set for vpn_mastery' "$DEST/cmd/internal/build_libbox/main.go"; then
  echo "Patch did not apply (build_libbox tags missing)" >&2
  exit 1
fi

echo "OK  $DEST @ $SINGBOX_SHA + Thujia patches"
