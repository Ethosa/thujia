#!/usr/bin/env bash
# Clone pinned olcRTC sources for desktop sidecars (tmp_olcbox is gitignored).
set -euo pipefail
# shellcheck source=common.sh
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/common.sh"

need git

DEST="$ROOT/tmp_olcbox/olcrtc"
if [[ -d "$DEST/.git" ]]; then
  current="$(git -C "$DEST" rev-parse HEAD 2>/dev/null || true)"
  if [[ "$current" == "$OLCRTC_SHA"* ]]; then
    echo "olcRTC already at $OLCRTC_SHA"
    exit 0
  fi
fi

rm -rf "$DEST"
mkdir -p "$(dirname "$DEST")"
git init "$DEST"
git -C "$DEST" remote add origin "$OLCRTC_REPO"
git -C "$DEST" fetch --depth 1 origin "$OLCRTC_SHA"
git -C "$DEST" checkout --force FETCH_HEAD
echo "OK  $DEST @ $OLCRTC_SHA"
