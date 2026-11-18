#!/usr/bin/env bash
# Clone SagerNet/sing-box at the pinned tag and apply every Thujia patch
# (core/patches/*.patch, in name order) into core/sing-box/.
#
# Pins come from .github/versions.env: SINGBOX_VERSION (tag) + SINGBOX_SHA
# (commit the tag must resolve to). Any patch that does not apply cleanly is a
# hard failure: a fuzzy partial apply produces a core that builds but behaves
# differently from what was tested.
set -euo pipefail
# shellcheck source=common.sh
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/common.sh"

need git

: "${SINGBOX_REPO:?SINGBOX_REPO missing in versions.env}"
: "${SINGBOX_VERSION:?SINGBOX_VERSION missing in versions.env}"
: "${SINGBOX_SHA:?SINGBOX_SHA missing in versions.env}"

DEST="$ROOT/core/sing-box"
PATCH_DIR="$ROOT/core/patches"
MARKER_FILE="cmd/internal/build_libbox/main.go"
MARKER='Slim tag set for vpn_mastery'
STAMP_NAME=".thujia-patches"

shopt -s nullglob
patches=("$PATCH_DIR"/*.patch)
shopt -u nullglob
if [[ ${#patches[@]} -eq 0 ]]; then
  echo "No patches in $PATCH_DIR" >&2
  exit 1
fi

# Fingerprint of the patch set: re-apply whenever any patch changes.
patch_fingerprint() {
  need sha256sum
  cat "${patches[@]}" | sha256sum | awk '{print $1}'
}
want_stamp="$SINGBOX_VERSION $SINGBOX_SHA $(patch_fingerprint)"

if [[ -d "$DEST/.git" ]]; then
  current="$(git -C "$DEST" rev-parse HEAD 2>/dev/null || true)"
  stamp="$(cat "$DEST/.git/$STAMP_NAME" 2>/dev/null || true)"
  if [[ "$current" == "$SINGBOX_SHA" && "$stamp" == "$want_stamp" ]] &&
    grep -q "$MARKER" "$DEST/$MARKER_FILE" 2>/dev/null; then
    echo "sing-box already at $SINGBOX_VERSION ($SINGBOX_SHA) with current Thujia patches"
    exit 0
  fi
  echo "Refreshing $DEST"
fi

rm -rf "$DEST"
mkdir -p "$(dirname "$DEST")"
git init -q "$DEST"
git -C "$DEST" remote add origin "$SINGBOX_REPO"
git -C "$DEST" fetch -q --depth 1 origin "refs/tags/$SINGBOX_VERSION:refs/tags/$SINGBOX_VERSION"
tag_sha="$(git -C "$DEST" rev-parse "refs/tags/$SINGBOX_VERSION^{commit}")"
if [[ "$tag_sha" != "$SINGBOX_SHA" ]]; then
  echo "Tag $SINGBOX_VERSION resolves to $tag_sha, expected $SINGBOX_SHA (tag moved?)" >&2
  exit 1
fi
git -C "$DEST" -c advice.detachedHead=false checkout -q --force "$tag_sha"

for p in "${patches[@]}"; do
  echo "apply $(basename "$p")"
  if ! git -C "$DEST" apply --check --whitespace=nowarn "$p"; then
    echo "Patch $(basename "$p") does not apply to $SINGBOX_VERSION — rebase it." >&2
    exit 1
  fi
  git -C "$DEST" apply --whitespace=nowarn "$p"
done

if ! grep -q "$MARKER" "$DEST/$MARKER_FILE"; then
  echo "Patch did not apply (build_libbox tags missing)" >&2
  exit 1
fi

echo "$want_stamp" >"$DEST/.git/$STAMP_NAME"
echo "OK  $DEST @ $SINGBOX_VERSION ($SINGBOX_SHA) + ${#patches[@]} Thujia patches"
