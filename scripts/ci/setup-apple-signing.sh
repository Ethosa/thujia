#!/usr/bin/env bash
# Import Apple signing material from GitHub Actions secrets into a temporary keychain.
set -euo pipefail
# shellcheck source=common.sh
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/common.sh"

if [[ -z "${APPLE_CERTIFICATE_P12_BASE64:-}" ]]; then
  echo "NOTE: APPLE_CERTIFICATE_P12_BASE64 unset — Apple builds will be unsigned"
  exit 0
fi

KEYCHAIN_PATH="${RUNNER_TEMP:-/tmp}/thujia-signing.keychain-db"
KEYCHAIN_PASSWORD="${KEYCHAIN_PASSWORD:-$(openssl rand -base64 24)}"
P12="${RUNNER_TEMP:-/tmp}/thujia.p12"
b64d() {
  openssl base64 -d -A
}

echo "$APPLE_CERTIFICATE_P12_BASE64" | b64d >"$P12"

security create-keychain -p "$KEYCHAIN_PASSWORD" "$KEYCHAIN_PATH"
security set-keychain-settings -lut 21600 "$KEYCHAIN_PATH"
security unlock-keychain -p "$KEYCHAIN_PASSWORD" "$KEYCHAIN_PATH"
security import "$P12" -P "${APPLE_CERTIFICATE_PASSWORD:-}" -A -t cert -f pkcs12 \
  -k "$KEYCHAIN_PATH"
security list-keychain -d user -s "$KEYCHAIN_PATH" login.keychain
security set-key-partition-list -S apple-tool:,apple: -s -k "$KEYCHAIN_PASSWORD" "$KEYCHAIN_PATH"

PROFILES_DIR="$HOME/Library/MobileDevice/Provisioning Profiles"
mkdir -p "$PROFILES_DIR"
for var in APPLE_PROVISION_APP \
  APPLE_PROVISION_TUNNEL_SINGBOX \
  APPLE_PROVISION_TUNNEL_XRAY \
  APPLE_PROVISION_TUNNEL_MIHOMO \
  APPLE_PROVISION_TUNNEL_AWG \
  APPLE_PROVISION_TUNNEL_TRUSTTUNNEL \
  APPLE_PROVISION_TUNNEL_OLCRTC \
  APPLE_PROVISION_TUNNEL_MIERU \
  APPLE_PROVISION_TUNNEL_QWDTT; do
  raw="${!var:-}"
  if [[ -z "$raw" ]]; then
    continue
  fi
  dest="$PROFILES_DIR/${var}.mobileprovision"
  echo "$raw" | openssl base64 -d -A >"$dest"
  echo "Installed $var"
done

echo "Apple signing keychain ready"
