#!/usr/bin/env bash
# Clone the pinned sing-box source and apply any Thujia patches.
#
# Pins come from .github/versions.env:
#   SINGBOX_REPO, SINGBOX_VERSION, SINGBOX_REF (tag/branch/SHA), SINGBOX_SHA.
#   SINGBOX_PATCHES=none skips core/patches (the extended fork already carries
#   Mieru, TrustTunnel and the bind-interface hook).
set -euo pipefail
# shellcheck source=common.sh
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/common.sh"

need git

: "${SINGBOX_REPO:?SINGBOX_REPO missing in versions.env}"
: "${SINGBOX_VERSION:?SINGBOX_VERSION missing in versions.env}"
: "${SINGBOX_SHA:?SINGBOX_SHA missing in versions.env}"

REF="${SINGBOX_REF:-refs/tags/$SINGBOX_VERSION}"
DEST="$ROOT/core/sing-box"
PATCH_DIR="$ROOT/core/patches"
MARKER_FILE="cmd/internal/build_libbox/main.go"
MARKER='Slim tag set for vpn_mastery'
STAMP_NAME=".thujia-patches"

patches=()
if [[ "${SINGBOX_PATCHES:-}" != "none" ]]; then
  shopt -s nullglob
  patches=("$PATCH_DIR"/*.patch)
  shopt -u nullglob
  if [[ ${#patches[@]} -eq 0 ]]; then
    echo "No patches in $PATCH_DIR (set SINGBOX_PATCHES=none to build unpatched)" >&2
    exit 1
  fi
fi

patch_fingerprint() {
  if [[ ${#patches[@]} -eq 0 ]]; then
    echo none
    return
  fi
  need sha256sum
  cat "${patches[@]}" | sha256sum | awk '{print $1}'
}
want_stamp="$SINGBOX_VERSION $SINGBOX_SHA $(patch_fingerprint)"

if [[ -d "$DEST/.git" ]]; then
  current="$(git -C "$DEST" rev-parse HEAD 2>/dev/null || true)"
  stamp="$(cat "$DEST/.git/$STAMP_NAME" 2>/dev/null || true)"
  marker_ok=1
  if [[ ${#patches[@]} -gt 0 ]]; then
    grep -q "$MARKER" "$DEST/$MARKER_FILE" 2>/dev/null || marker_ok=0
  fi
  if [[ "$current" == "$SINGBOX_SHA" && "$stamp" == "$want_stamp" && "$marker_ok" == 1 ]]; then
    echo "sing-box already at $SINGBOX_VERSION ($SINGBOX_SHA)"
    exit 0
  fi
  echo "Refreshing $DEST"
fi

rm -rf "$DEST"
mkdir -p "$(dirname "$DEST")"
git init -q "$DEST"
git -C "$DEST" remote add origin "$SINGBOX_REPO"
git -C "$DEST" fetch -q --depth 1 origin "$REF"
fetched_sha="$(git -C "$DEST" rev-parse FETCH_HEAD)"
if [[ "$fetched_sha" != "$SINGBOX_SHA" ]]; then
  echo "Ref $REF resolves to $fetched_sha, expected $SINGBOX_SHA" >&2
  exit 1
fi
git -C "$DEST" -c advice.detachedHead=false checkout -q --force "$fetched_sha"

for p in "${patches[@]}"; do
  echo "apply $(basename "$p")"
  if ! git -C "$DEST" apply --check --whitespace=nowarn "$p"; then
    echo "Patch $(basename "$p") does not apply to $SINGBOX_VERSION — rebase it." >&2
    exit 1
  fi
  git -C "$DEST" apply --whitespace=nowarn "$p"
done

if [[ ${#patches[@]} -gt 0 ]] && ! grep -q "$MARKER" "$DEST/$MARKER_FILE"; then
  echo "Patch did not apply (build_libbox tags missing)" >&2
  exit 1
fi

echo "$want_stamp" >"$DEST/.git/$STAMP_NAME"
echo "OK  $DEST @ $SINGBOX_VERSION ($SINGBOX_SHA) + ${#patches[@]} Thujia patches"
