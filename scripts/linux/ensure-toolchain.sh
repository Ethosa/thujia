#!/usr/bin/env bash
# Ensure Linux Go (pinned) + Rust/cargo for Thujia WSL/native builds.
# Idempotent. Installs under $HOME (no sudo).
set -euo pipefail

ROOT="${THUJIA_SRC:-${THUJIA_ROOT:-}}"
if [[ -z "$ROOT" && -n "${BASH_SOURCE[0]:-}" ]]; then
  ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
fi
if [[ -f "${ROOT:-}/.github/versions.env" ]]; then
  # shellcheck disable=SC1091
  . <(sed 's/\r$//' "$ROOT/.github/versions.env")
fi

GO_WANT="${GO_VERSION:-1.26.4}"
RUST_WANT="${CSQTT_RUST:-1.97.1}"
GO_SDK="${HOME}/sdk/go"
CARGO_BIN="${HOME}/.cargo/bin"

# Prefer Linux SDKs; never use Windows cargo.exe / go.exe from /mnt/c.
export PATH="${HOME}/flutter/bin:${CARGO_BIN}:${GO_SDK}/bin:/usr/local/go/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"

go_ok() {
  command -v go >/dev/null 2>&1 || return 1
  local v
  v="$(go env GOVERSION 2>/dev/null || true)"
  [[ "$v" == "go${GO_WANT}" ]]
}

ensure_go() {
  if go_ok; then
    echo "go=$(command -v go) $(go version)"
    return 0
  fi
  echo "== installing Go ${GO_WANT} → ${GO_SDK} =="
  local arch tarball url tmp
  case "$(uname -m)" in
    x86_64|amd64) arch=amd64 ;;
    aarch64|arm64) arch=arm64 ;;
    *) echo "ERROR: unsupported arch $(uname -m) for Go install" >&2; exit 1 ;;
  esac
  tarball="go${GO_WANT}.linux-${arch}.tar.gz"
  url="https://go.dev/dl/${tarball}"
  tmp="$(mktemp -d)"
  if command -v curl >/dev/null 2>&1; then
    curl -fsSL "$url" -o "$tmp/$tarball"
  else
    wget -qO "$tmp/$tarball" "$url"
  fi
  mkdir -p "${HOME}/sdk"
  rm -rf "$GO_SDK"
  tar -C "${HOME}/sdk" -xzf "$tmp/$tarball"
  rm -rf "$tmp"
  export PATH="${GO_SDK}/bin:$PATH"
  if ! go_ok; then
    echo "ERROR: Go ${GO_WANT} install failed (got: $(go version 2>/dev/null || echo none))" >&2
    exit 1
  fi
  echo "go=$(command -v go) $(go version)"
}

ensure_rust() {
  export PATH="${CARGO_BIN}:$PATH"
  if [[ -x "${CARGO_BIN}/cargo" ]]; then
    echo "cargo=${CARGO_BIN}/cargo"
  else
    echo "== installing rustup (default toolchain ${RUST_WANT}) =="
    if ! command -v curl >/dev/null 2>&1; then
      echo "ERROR: curl required to install rustup" >&2
      exit 1
    fi
    curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | \
      sh -s -- -y --no-modify-path --default-toolchain "$RUST_WANT"
    export PATH="${CARGO_BIN}:$PATH"
  fi
  if [[ ! -x "${CARGO_BIN}/cargo" ]]; then
    echo "ERROR: cargo missing after rustup — ${CARGO_BIN}/cargo" >&2
    exit 1
  fi
  if command -v rustup >/dev/null 2>&1; then
    local active
    active="$(rustup show active-toolchain 2>/dev/null || true)"
    if [[ "$active" != *"$RUST_WANT"* ]]; then
      echo "Ensuring rustc ${RUST_WANT} for CSQTT..."
      rustup toolchain install "$RUST_WANT"
    fi
  fi
  echo "cargo=$(command -v cargo) rustc=$(rustc --version 2>/dev/null || true)"
}

ensure_go
ensure_rust
