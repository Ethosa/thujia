#!/usr/bin/env bash
# Write Android release keystore from GitHub Actions secrets.
# Without secrets, Gradle signs with the debug key (same as local).
set -euo pipefail
# shellcheck source=common.sh
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/common.sh"

ANDROID_DIR="$APP_DIR/android"
STORE="$ANDROID_DIR/thujia-release.jks"
PROPS="$ANDROID_DIR/key.properties"

if [[ -z "${ANDROID_KEYSTORE_BASE64:-}" ]]; then
  echo "NOTE: ANDROID_KEYSTORE_BASE64 unset — release APK will use debug signing"
  exit 0
fi

if ! command -v openssl >/dev/null 2>&1; then
  echo "openssl not found" >&2
  exit 1
fi

echo "$ANDROID_KEYSTORE_BASE64" | openssl base64 -d -A >"$STORE"
if [[ ! -s "$STORE" ]]; then
  echo "Decoded keystore is empty" >&2
  exit 1
fi

alias_name="${ANDROID_KEY_ALIAS:-thujia}"
store_pass="${ANDROID_KEYSTORE_PASSWORD:-}"
key_pass="${ANDROID_KEY_PASSWORD:-$store_pass}"
if [[ -z "$store_pass" ]]; then
  echo "ANDROID_KEYSTORE_PASSWORD required when ANDROID_KEYSTORE_BASE64 is set" >&2
  exit 1
fi

cat >"$PROPS" <<EOF
storePassword=$store_pass
keyPassword=$key_pass
keyAlias=$alias_name
storeFile=thujia-release.jks
EOF
chmod 600 "$PROPS" "$STORE"
echo "Wrote $PROPS (release signing enabled)"
