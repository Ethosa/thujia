#!/usr/bin/env bash
set -euo pipefail
echo "distro=$(cat /etc/os-release | head -n 2)"
echo "uname=$(uname -a)"
echo "flutter=$(command -v flutter || echo MISSING)"
echo "go=$(command -v go || echo MISSING)"
echo "dpkg-deb=$(command -v dpkg-deb || echo MISSING)"
echo "zstd=$(command -v zstd || echo MISSING)"
echo "cmake=$(command -v cmake || echo MISSING)"
echo "ninja=$(command -v ninja || echo MISSING)"
echo "clang=$(command -v clang || echo MISSING)"
echo "pkg-config=$(command -v pkg-config || echo MISSING)"
if command -v flutter >/dev/null; then flutter --version | head -n 3; fi
if command -v go >/dev/null; then go version; fi
if command -v dpkg-deb >/dev/null; then dpkg-deb --version | head -n 1; fi
if command -v pkg-config >/dev/null; then pkg-config --exists gtk+-3.0 && echo gtk3=ok || echo gtk3=MISSING; fi
