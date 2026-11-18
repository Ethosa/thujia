@echo off
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0create-release-keystore.ps1" %*
