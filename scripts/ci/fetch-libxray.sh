#!/usr/bin/env bash
# Download libXray.aar and run tools/prepare_libxray.py (dex + jni AAR + stub jar).
set -euo pipefail
# shellcheck source=common.sh
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/common.sh"

need curl
need python3
need sha256sum

LIBS="$APP_DIR/android/app/libs"
mkdir -p "$LIBS"
SRC="$LIBS/libXray.aar"
URL="${LIBXRAY_AAR_URL:-}"

if [[ -f "$SRC" ]]; then
  actual="$(sha256sum "$SRC" | awk '{print $1}')"
  if [[ "${actual,,}" != "${LIBXRAY_AAR_SHA256:-}" ]]; then
    echo "Refreshing stale libXray.aar"
    rm -f "$SRC"
  fi
fi

if [[ ! -f "$SRC" ]]; then
  if [[ -z "$URL" ]]; then
    echo "libXray.aar missing and LIBXRAY_AAR_URL empty" >&2
    exit 1
  fi
  echo "GET $URL"
  if ! curl -fsSL -o "$SRC" "$URL"; then
    echo "Failed to download libXray.aar from $URL" >&2
    echo "Place app/android/app/libs/libXray.aar or set LIBXRAY_AAR_URL" >&2
    exit 1
  fi
fi

if [[ ! -s "$SRC" ]]; then
  echo "libXray.aar is empty" >&2
  exit 1
fi
verify_sha256 "$SRC" "${LIBXRAY_AAR_SHA256:-}"

python3 "$ROOT/tools/prepare_libxray.py"
echo "OK  libXray-jni.aar + libxray.dex"
