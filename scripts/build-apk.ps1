# Build Thujia APKs. thujiaAbis MUST be written to android/gradle.properties —
# Gradle daemons ignore ORG_GRADLE_PROJECT_thujiaAbis.
#
#   .\scripts\build-apk.ps1              # arm64 (Honor)
#   .\scripts\build-apk.ps1 arm
#   .\scripts\build-apk.ps1 x64
#   .\scripts\build-apk.ps1 universal    # arm + arm64 + x64
#   .\scripts\build-apk.ps1 splits       # arm64 + arm (no universal/x64)
#   .\scripts\build-apk.ps1 all          # four APKs
#
# Output: dist/<version>/thujia-<version>-<abi>.apk
#
# Size: APK does not embed geoip.dat / geosite.dat (~90 MB). sing-box Russia
# uses bundled .srs; Xray downloads those .dat from Settings → GeoData.
#
# Mihomo sidecar: run scripts/fetch-mihomo.ps1 if jniLibs/*/libmihomo.so is missing.

param(
    [Parameter(Position = 0)]
    [ValidateSet('arm64', 'arm', 'x64', 'universal', 'splits', 'all')]
    [string]$Target = 'arm64'
)

$ErrorActionPreference = 'Stop'

$Root = Split-Path -Parent $PSScriptRoot
$AppDir = Join-Path $Root 'app'
$Props = Join-Path $AppDir 'android\gradle.properties'
$Pubspec = Join-Path $AppDir 'pubspec.yaml'
$ApkSrc = Join-Path $AppDir 'build\app\outputs\flutter-apk\app-release.apk'

$Variants = [ordered]@{
    arm64     = @{ Abis = 'arm64-v8a';                         Platforms = 'android-arm64';                              Label = 'arm64-v8a' }
    arm       = @{ Abis = 'armeabi-v7a';                       Platforms = 'android-arm';                                Label = 'armeabi-v7a' }
    x64       = @{ Abis = 'x86_64';                            Platforms = 'android-x64';                                Label = 'x86_64' }
    universal = @{ Abis = 'armeabi-v7a,arm64-v8a,x86_64';      Platforms = 'android-arm,android-arm64,android-x64';      Label = 'universal' }
}

function Get-AppVersionInfo {
    foreach ($line in Get-Content $Pubspec) {
        if ($line -match '^version:\s*([0-9][^\s+]*)(?:\+(\d+))?') {
            return [pscustomobject]@{
                Name = $Matches[1]
                Code = $(if ($Matches[2]) { $Matches[2] } else { '0' })
            }
        }
    }
    throw "No version: in $Pubspec"
}

function Set-ThujiaAbis([string]$Abis) {
    $text = Get-Content $Props -Raw
    if ($text -notmatch '(?m)^thujiaAbis=') {
        throw "thujiaAbis= missing in $Props"
    }
    $updated = [regex]::Replace($text, '(?m)^thujiaAbis=.*$', "thujiaAbis=$Abis")
    Set-Content -Path $Props -Value $updated -NoNewline
}

function Stop-GradleDaemon {
    Push-Location (Join-Path $AppDir 'android')
    try {
        if (Test-Path '.\gradlew.bat') {
            & .\gradlew.bat --stop | Out-Null
        }
    } catch {
        Write-Host "gradlew --stop skipped: $($_.Exception.Message)"
    } finally {
        Pop-Location
    }
}

function Invoke-ApkBuild([string]$Name) {
    $v = $Variants[$Name]
    foreach ($abi in $v.Abis.Split(',')) {
        $so = Join-Path $Root "app\android\app\src\main\jniLibs\$abi\libopenflux.so"
        if (-not (Test-Path $so)) {
            throw "libopenflux.so missing for $abi. Run scripts\build-android-sidecars.ps1"
        }
    }
    Write-Host ""
    Write-Host "=== $Name  abis=$($v.Abis)  platform=$($v.Platforms) ==="
    Set-ThujiaAbis $v.Abis
    Stop-GradleDaemon
    $appVer = Get-AppVersionInfo
    $splitDebug = Join-Path $Root 'build\android-debug-info'
    New-Item -ItemType Directory -Force -Path $splitDebug | Out-Null
    Push-Location $AppDir
    try {
        flutter build apk --release --target-platform $v.Platforms `
            --tree-shake-icons `
            --obfuscate `
            --split-debug-info=$splitDebug `
            --dart-define=THUJIA_VERSION=$($appVer.Name) `
            --dart-define=THUJIA_VERSION_CODE=$($appVer.Code)
        if ($LASTEXITCODE -ne 0) { throw "flutter build failed ($Name)" }
    } finally {
        Pop-Location
    }
    if (-not (Test-Path $ApkSrc)) { throw "APK missing: $ApkSrc" }
    $version = $appVer.Name
    $outDir = Join-Path $Root "dist\$version"
    New-Item -ItemType Directory -Force -Path $outDir | Out-Null
    $dest = Join-Path $outDir "thujia-$version-$($v.Label).apk"
    Copy-Item $ApkSrc $dest -Force
    $sizeMb = [math]::Round((Get-Item $dest).Length / 1MB, 1)
    Write-Host "OK  $dest  ${sizeMb} MB"
}

$original = (Select-String -Path $Props -Pattern '^thujiaAbis=(.*)$').Matches[0].Groups[1].Value
try {
    $names = if ($Target -eq 'all') {
        @('arm64', 'arm', 'x64', 'universal')
    } elseif ($Target -eq 'splits') {
        @('arm64', 'arm')
    } else {
        @($Target)
    }
    foreach ($n in $names) { Invoke-ApkBuild $n }
} finally {
    Set-ThujiaAbis $original
    Write-Host ""
    Write-Host "restored thujiaAbis=$original"
}
