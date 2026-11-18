#!/usr/bin/env bash
# Shared paths for CI helper scripts. Source this file; do not execute.

_ci_common_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$_ci_common_dir/../.." && pwd)"
APP_DIR="$ROOT/app"
VERSIONS_FILE="$ROOT/.github/versions.env"

if [[ -f "$VERSIONS_FILE" ]]; then
  set -a
  # shellcheck disable=SC1090
  . "$VERSIONS_FILE"
  set +a
fi

need() {
  command -v "$1" >/dev/null 2>&1 || {
    echo "Missing command: $1" >&2
    exit 1
  }
}

verify_sha256() {
  local file="$1" expected="$2"
  [[ -n "$expected" ]] || {
    echo "Missing SHA-256 pin for $file" >&2
    exit 1
  }
  need sha256sum
  local actual
  actual="$(sha256sum "$file" | awk '{print $1}')"
  if [[ "${actual,,}" != "${expected,,}" ]]; then
    echo "SHA-256 mismatch for $file" >&2
    echo "expected: $expected" >&2
    echo "actual:   $actual" >&2
    exit 1
  fi
}

app_version_name() {
  sed -n 's/^version:[[:space:]]*\([0-9][^+[:space:]]*\).*/\1/p' "$APP_DIR/pubspec.yaml" | head -n1
}

app_version_code() {
  local code
  code="$(sed -n 's/^version:.*+\([0-9][0-9]*\).*/\1/p' "$APP_DIR/pubspec.yaml" | head -n1)"
  echo "${code:-0}"
}
