# Rebuild libbox.aar for Android (Windows host).
#
#   powershell -NoProfile -ExecutionPolicy Bypass -File .\core\scripts\build_libbox.ps1 [-Platform android/arm64]
#
# Versions (sing-box tag, gomobile, NDK) come from .github/versions.env.
param(
    [string]$Platform = 'android/arm64'
)
$ErrorActionPreference = "Stop"

$Root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$Versions = @{}
Get-Content (Join-Path $Root '.github\versions.env') | ForEach-Object {
    if ($_ -match '^\s*([A-Z0-9_]+)=(.*)$') { $Versions[$Matches[1]] = $Matches[2].Trim() }
}
foreach ($k in 'GOMOBILE_VERSION', 'NDK_VERSION', 'SINGBOX_VERSION', 'SINGBOX_SHA') {
    if (-not $Versions[$k]) { throw "$k missing in .github/versions.env" }
}

$AndroidHome = if ($env:ANDROID_HOME) { $env:ANDROID_HOME } elseif ($env:ANDROID_SDK_ROOT) { $env:ANDROID_SDK_ROOT } else { "E:\Android\Sdk" }
$Ndk = if ($env:ANDROID_NDK_HOME) { $env:ANDROID_NDK_HOME } else { Join-Path $AndroidHome "ndk\$($Versions['NDK_VERSION'])" }
if (-not (Test-Path $Ndk)) {
    throw "Android NDK $($Versions['NDK_VERSION']) not found at $Ndk. Install it (sdkmanager `"ndk;$($Versions['NDK_VERSION'])`") or set ANDROID_NDK_HOME."
}
$env:ANDROID_HOME = $AndroidHome
$env:ANDROID_SDK_ROOT = $AndroidHome
$env:ANDROID_NDK_HOME = $Ndk
Write-Host "NDK: $Ndk"

# Clone/patch sing-box at the pinned tag (idempotent). Needs Git Bash.
# Prefer Git for Windows: System32\bash.exe is WSL and cannot see this tree's git/go.
$bash = Join-Path $env:ProgramFiles 'Git\bin\bash.exe'
if (-not (Test-Path $bash)) {
    $cmd = Get-Command bash -ErrorAction SilentlyContinue
    if ($cmd -and $cmd.Source -notmatch '(?i)\\System32\\') { $bash = $cmd.Source }
}
if (-not (Test-Path $bash)) { throw "bash (Git for Windows) is required to run scripts/ci/fetch-sing-box.sh" }
& $bash (Join-Path $Root 'scripts/ci/fetch-sing-box.sh')
if ($LASTEXITCODE -ne 0) { throw "fetch-sing-box.sh failed ($LASTEXITCODE)" }

$gm = $Versions['GOMOBILE_VERSION']
Write-Host "Building libbox.aar ($Platform, gomobile $gm)..."
Push-Location (Join-Path $Root "core\sing-box")
try {
    go install "github.com/sagernet/gomobile/cmd/gomobile@$gm"
    if ($LASTEXITCODE -ne 0) { throw "go install gomobile failed" }
    go install "github.com/sagernet/gomobile/cmd/gobind@$gm"
    if ($LASTEXITCODE -ne 0) { throw "go install gobind failed" }
    go run ./cmd/internal/build_libbox -target android -platform $Platform
    if ($LASTEXITCODE -ne 0) { throw "build_libbox failed ($LASTEXITCODE)" }
    $OutDir = Join-Path $Root "app\android\app\libs"
    New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
    Copy-Item ".\libbox.aar" (Join-Path $OutDir "libbox.aar") -Force
    Write-Host "Copied to $OutDir\libbox.aar"
} finally {
    Pop-Location
}
