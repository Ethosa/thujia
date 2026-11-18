# Fetch pinned MetaCubeX/mihomo binaries into the Thujia tree.
#
#   powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\fetch-mihomo.ps1
#
# Stages:
#   app/windows/bin/mihomo.exe
#   app/android/app/src/main/jniLibs/<abi>/libmihomo.so
#   app/linux/bin/mihomo            (linux-amd64-compatible, Ubuntu-like)
#   app/linux/bin/mihomo-arch       (linux-amd64, newer ISAs / Arch)
#
# Official assets: https://github.com/MetaCubeX/mihomo/releases

param(
    [string]$Version = ''
)

$ErrorActionPreference = 'Stop'

$Root = Split-Path -Parent $PSScriptRoot
$Versions = @{}
Get-Content (Join-Path $Root '.github\versions.env') | ForEach-Object {
    if ($_ -match '^\s*([A-Z0-9_]+)=(.*)$') {
        $Versions[$Matches[1]] = $Matches[2].Trim()
    }
}
if (-not $Version) { $Version = $Versions['MIHOMO_VERSION'] }
if (-not $Version) { throw 'MIHOMO_VERSION is not pinned' }
$WinBin = Join-Path $Root 'app\windows\bin'
$LinuxBin = Join-Path $Root 'app\linux\bin'
$Jni = Join-Path $Root 'app\android\app\src\main\jniLibs'
$Base = "https://github.com/MetaCubeX/mihomo/releases/download/$Version"

New-Item -ItemType Directory -Force -Path $WinBin | Out-Null
New-Item -ItemType Directory -Force -Path $LinuxBin | Out-Null

function Get-GzipBinary {
    param(
        [Parameter(Mandatory = $true)][string]$Url,
        [Parameter(Mandatory = $true)][string]$Dest,
        [Parameter(Mandatory = $true)][string]$Sha256
    )
    $tmp = Join-Path $env:TEMP ("mihomo-" + [IO.Path]::GetRandomFileName() + ".gz")
    Write-Host "GET $Url"
    Invoke-WebRequest -Uri $Url -OutFile $tmp -UseBasicParsing
    $actual = (Get-FileHash -Algorithm SHA256 $tmp).Hash.ToLowerInvariant()
    if ($actual -ne $Sha256.ToLowerInvariant()) {
        Remove-Item $tmp -Force -ErrorAction SilentlyContinue
        throw "SHA-256 mismatch for $Url (expected $Sha256, got $actual)"
    }
    $in = [IO.File]::OpenRead($tmp)
    try {
        $gz = New-Object IO.Compression.GzipStream($in, [IO.Compression.CompressionMode]::Decompress)
        try {
            $out = [IO.File]::Create($Dest)
            try { $gz.CopyTo($out) } finally { $out.Dispose() }
        } finally { $gz.Dispose() }
    } finally {
        $in.Dispose()
        Remove-Item $tmp -Force -ErrorAction SilentlyContinue
    }
}

function Write-VersionTxt {
    param(
        [Parameter(Mandatory = $true)][string]$NextTo,
        [Parameter(Mandatory = $true)][string]$Text
    )
    $dir = Split-Path $NextTo
    $stem = [IO.Path]::GetFileNameWithoutExtension($NextTo)
    $utf8 = New-Object System.Text.UTF8Encoding $false
    [IO.File]::WriteAllText((Join-Path $dir "$stem.version.txt"), ($Text + [Environment]::NewLine), $utf8)
}

# Windows GOAMD64=v1 (compatible), same idea as Xray fetch.
$winZipUrl = "$Base/mihomo-windows-amd64-compatible-$Version.zip"
$winZip = Join-Path $env:TEMP "mihomo-windows-amd64-compatible.zip"
Write-Host "GET $winZipUrl"
Invoke-WebRequest -Uri $winZipUrl -OutFile $winZip -UseBasicParsing
$winActual = (Get-FileHash -Algorithm SHA256 $winZip).Hash.ToLowerInvariant()
$winExpected = $Versions['MIHOMO_WINDOWS_SHA256'].ToLowerInvariant()
if ($winActual -ne $winExpected) {
    throw "SHA-256 mismatch for $winZipUrl (expected $winExpected, got $winActual)"
}
$extract = Join-Path $env:TEMP 'mihomo-win-extract'
if (Test-Path $extract) { Remove-Item $extract -Recurse -Force }
Expand-Archive -Path $winZip -DestinationPath $extract -Force
$exe = Get-ChildItem $extract -Recurse -Filter 'mihomo.exe' | Select-Object -First 1
if (-not $exe) { $exe = Get-ChildItem $extract -Recurse -Filter '*.exe' | Select-Object -First 1 }
if (-not $exe) { throw "mihomo.exe not in $winZipUrl" }
Copy-Item $exe.FullName (Join-Path $WinBin 'mihomo.exe') -Force
Write-VersionTxt -NextTo (Join-Path $WinBin 'mihomo.exe') -Text $Version
Write-Host "OK  app/windows/bin/mihomo.exe"

# Android: official gz binaries renamed to libmihomo.so (exec from nativeLibraryDir).
$androidMap = @{
    'arm64-v8a'   = @("mihomo-android-arm64-v8-$Version.gz", $Versions['MIHOMO_ANDROID_ARM64_SHA256'])
    'armeabi-v7a' = @("mihomo-android-armv7-$Version.gz", $Versions['MIHOMO_ANDROID_ARMV7_SHA256'])
    'x86_64'      = @("mihomo-android-amd64-$Version.gz", $Versions['MIHOMO_ANDROID_AMD64_SHA256'])
}
foreach ($abi in $androidMap.Keys) {
    $dir = Join-Path $Jni $abi
    New-Item -ItemType Directory -Force -Path $dir | Out-Null
    $dest = Join-Path $dir 'libmihomo.so'
    $asset = $androidMap[$abi]
    Get-GzipBinary -Url "$Base/$($asset[0])" -Dest $dest -Sha256 $asset[1]
    Write-VersionTxt -NextTo $dest -Text $Version
    Write-Host "OK  jniLibs/$abi/libmihomo.so"
}

# Linux: ubuntu-like = compatible (GOAMD64=v1); arch = default linux-amd64.
Get-GzipBinary -Url "$Base/mihomo-linux-amd64-compatible-$Version.gz" `
    -Dest (Join-Path $LinuxBin 'mihomo') -Sha256 $Versions['MIHOMO_LINUX_COMPAT_SHA256']
Write-VersionTxt -NextTo (Join-Path $LinuxBin 'mihomo') -Text $Version
Get-GzipBinary -Url "$Base/mihomo-linux-amd64-$Version.gz" `
    -Dest (Join-Path $LinuxBin 'mihomo-arch') -Sha256 $Versions['MIHOMO_LINUX_SHA256']
Write-VersionTxt -NextTo (Join-Path $LinuxBin 'mihomo-arch') -Text $Version
Write-Host "OK  app/linux/bin/mihomo (+ mihomo-arch)"
Write-Host "Pinned $Version"
