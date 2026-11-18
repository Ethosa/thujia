@echo off
REM Flutter GTK bundle + .deb + Arch pkg.tar.zst + AppImage (via WSL).
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0build-linux.ps1" %*
