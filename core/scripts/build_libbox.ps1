# Rebuild libbox.aar for Android arm64 (Windows)
$ErrorActionPreference = "Stop"

$Root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
if (-not (Test-Path (Join-Path $Root "core\sing-box"))) {
  $Root = Split-Path -Parent $PSScriptRoot
}

$AndroidHome = if ($env:ANDROID_HOME) { $env:ANDROID_HOME } else { "E:\Android\Sdk" }
$Ndk = if ($env:ANDROID_NDK_HOME) {
  $env:ANDROID_NDK_HOME
} else {
  Get-ChildItem (Join-Path $AndroidHome "ndk") -Directory |
    Sort-Object { [version]$_.Name } -Descending |
    Select-Object -First 1 -ExpandProperty FullName
}
if (-not (Test-Path $Ndk)) {
  throw "Android NDK not found. Install NDK or set ANDROID_NDK_HOME."
}

$env:ANDROID_HOME = $AndroidHome
$env:ANDROID_SDK_ROOT = $AndroidHome
$env:ANDROID_NDK_HOME = $Ndk

Write-Host "Building libbox.aar..."
Set-Location (Join-Path $Root "core\sing-box")
go install github.com/sagernet/gomobile/cmd/gomobile@v0.1.12
go install github.com/sagernet/gomobile/cmd/gobind@v0.1.12
go run ./cmd/internal/build_libbox -target android -platform android/arm64

$OutDir = Join-Path $Root "app\android\app\libs"
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
Copy-Item ".\libbox.aar" (Join-Path $OutDir "libbox.aar") -Force
Write-Host "Copied to $OutDir\libbox.aar"
