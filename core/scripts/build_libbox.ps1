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

# Go on Windows adds the hidden per-drive variable "=E:=E:\..." to a child's
# environment when it sets cmd.Dir; gomobile then panics with
# `malformed env var "=E:=..." from input`. Rebuild gomobile with the same
# pass-through it already applies to os.Environ() entries. Windows-only; CI
# (Linux) uses the stock binary.
function Install-PatchedGomobile {
    param([Parameter(Mandatory = $true)][string]$Version)
    $modCache = (go env GOMODCACHE).Trim()
    $src = Join-Path $modCache "github.com\sagernet\gomobile@$Version"
    if (-not (Test-Path $src)) { throw "gomobile $Version not in module cache ($src)" }
    $work = Join-Path $env:TEMP "thujia-gomobile-$Version"
    if (Test-Path $work) { Remove-Item $work -Recurse -Force }
    Copy-Item $src $work -Recurse
    Get-ChildItem $work -Recurse | ForEach-Object { $_.Attributes = 'Normal' }
    $envGo = Join-Path $work 'cmd\gomobile\env.go'
    $text = [IO.File]::ReadAllText($envGo)
    $needle = "`tfor _, ev := range kv {`n`t`telem := strings.SplitN(ev, `"=`", 2)"
    $text = $text -replace "`r`n", "`n"
    if (-not $text.Contains($needle)) { throw "gomobile env.go layout changed; update Install-PatchedGomobile" }
    $patched = "`tfor _, ev := range kv {`n`t`tif strings.HasPrefix(ev, `"=`") {`n`t`t`tnew = append(new, ev)`n`t`t`tcontinue`n`t`t}`n`t`telem := strings.SplitN(ev, `"=`", 2)"
    [IO.File]::WriteAllText($envGo, $text.Replace($needle, $patched))
    $gobin = (go env GOBIN).Trim()
    if (-not $gobin) { $gobin = Join-Path (go env GOPATH).Trim() 'bin' }
    Push-Location $work
    try {
        go build -o (Join-Path $gobin 'gomobile.exe') ./cmd/gomobile
        if ($LASTEXITCODE -ne 0) { throw "patched gomobile build failed" }
    } finally {
        Pop-Location
    }
    Write-Host "gomobile $Version patched for Windows drive env vars"
}

$gm = $Versions['GOMOBILE_VERSION']
Write-Host "Building libbox.aar ($Platform, gomobile $gm)..."
Push-Location (Join-Path $Root "core\sing-box")
try {
    go install "github.com/sagernet/gomobile/cmd/gomobile@$gm"
    if ($LASTEXITCODE -ne 0) { throw "go install gomobile failed" }
    go install "github.com/sagernet/gomobile/cmd/gobind@$gm"
    if ($LASTEXITCODE -ne 0) { throw "go install gobind failed" }
    Install-PatchedGomobile -Version $gm
    go run ./cmd/internal/build_libbox -target android -platform $Platform
    if ($LASTEXITCODE -ne 0) { throw "build_libbox failed ($LASTEXITCODE)" }
    $OutDir = Join-Path $Root "app\android\app\libs"
    New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
    Copy-Item ".\libbox.aar" (Join-Path $OutDir "libbox.aar") -Force
    Write-Host "Copied to $OutDir\libbox.aar"
} finally {
    Pop-Location
}
