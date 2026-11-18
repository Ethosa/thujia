#!/usr/bin/env bash
# Build the pinned olcRTC gomobile runtime and package it as isolated assets.
set -euo pipefail
# shellcheck source=common.sh
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/common.sh"

need go
need python3

src="$ROOT/tmp_olcbox/olcrtc"
[[ -d "$src/mobile" ]] || bash "$ROOT/scripts/ci/fetch-olcrtc.sh"

tools="$ROOT/build/gomobile-olcrtc"
mkdir -p "$tools" "$ROOT/build"
xmobile="$(cd "$src" && go list -m -f '{{.Version}}' golang.org/x/mobile)"
GOBIN="$tools" go install "golang.org/x/mobile/cmd/gomobile@$xmobile"
GOBIN="$tools" go install "golang.org/x/mobile/cmd/gobind@$xmobile"

(
  cd "$src"
  PATH="$tools:$PATH" gomobile bind \
    -target android/arm64 \
    -androidapi 26 \
    -ldflags '-s -w -checklinkname=0' \
    -o "$ROOT/build/olcrtc.aar" \
    ./mobile
)
python3 "$ROOT/tools/prepare_olcrtc.py"
