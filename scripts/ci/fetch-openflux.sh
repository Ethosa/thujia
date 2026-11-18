#!/usr/bin/env bash
# Clone the pinned OpenFlux client (GPL-3.0). tmp_olcbox is gitignored.
set -euo pipefail
# shellcheck source=common.sh
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/common.sh"

need git

: "${OPENFLUX_REPO:?OPENFLUX_REPO is not set}"
: "${OPENFLUX_SHA:?OPENFLUX_SHA is not set}"

DEST="$ROOT/tmp_olcbox/openflux"
if [[ -d "$DEST/.git" ]]; then
  current="$(git -C "$DEST" rev-parse HEAD 2>/dev/null || true)"
  if [[ "$current" == "$OPENFLUX_SHA"* ]]; then
    echo "OpenFlux already at $OPENFLUX_SHA"
    exit 0
  fi
fi

rm -rf "$DEST"
mkdir -p "$(dirname "$DEST")"
git init "$DEST"
git -C "$DEST" remote add origin "$OPENFLUX_REPO"
git -C "$DEST" fetch --depth 1 origin "$OPENFLUX_SHA"
git -C "$DEST" checkout --force FETCH_HEAD
echo "OK  $DEST @ $OPENFLUX_SHA"
