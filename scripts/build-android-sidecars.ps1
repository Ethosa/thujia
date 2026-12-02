param(
    [ValidateSet('arm64', 'arm', 'x64', 'all')]
    [string]$Target = 'all'
)

$ErrorActionPreference = 'Stop'
$Root = Split-Path -Parent $PSScriptRoot
$Versions = @{}
Get-Content (Join-Path $Root '.github\versions.env') | ForEach-Object {
    if ($_ -match '^\s*([A-Z0-9_]+)=(.*)$') {
        $Versions[$Matches[1]] = $Matches[2].Trim()
    }
}

$openflux = Join-Path $Root 'tmp_olcbox\openflux'
$openfluxSha = $Versions['OPENFLUX_SHA']
$openfluxRepo = $Versions['OPENFLUX_REPO']
if (-not (Test-Path (Join-Path $openflux '.git')) -or
    -not ("$(git -C $openflux rev-parse HEAD 2>$null)".StartsWith($openfluxSha))) {
    if (Test-Path $openflux) { Remove-Item $openflux -Recurse -Force }
    New-Item -ItemType Directory -Force -Path (Split-Path $openflux) | Out-Null
    git init $openflux
    git -C $openflux remote add origin $openfluxRepo
    git -C $openflux fetch --depth 1 origin $openfluxSha
    if ($LASTEXITCODE -ne 0) { throw 'OpenFlux fetch failed' }
    git -C $openflux checkout --force FETCH_HEAD
}

$targets = [ordered]@{
    arm64 = @{ Abi = 'arm64-v8a'; Arch = 'arm64' }
    arm   = @{ Abi = 'armeabi-v7a'; Arch = 'arm' }
    x64   = @{ Abi = 'x86_64'; Arch = 'amd64' }
}
$names = if ($Target -eq 'all') { @($targets.Keys) } else { @($Target) }

function Set-AndroidCgo {
    param([Parameter(Mandatory = $true)][string]$Arch)
    $env:CGO_ENABLED = '0'
    $env:CC = ''
    $triple = switch ($Arch) {
        'arm' { 'armv7a-linux-androideabi26' }
        'amd64' { 'x86_64-linux-android26' }
        default { '' }
    }
    if (-not $triple) { return }
    # Go's android/arm and android/amd64 PIE links need external linking.
    $ndk = $env:ANDROID_NDK_HOME
    if (-not $ndk) { $ndk = $env:ANDROID_NDK_ROOT }
    if (-not $ndk) {
        throw 'ANDROID_NDK_HOME required for Android cgo linking'
    }
    $bin = Join-Path $ndk 'toolchains\llvm\prebuilt\windows-x86_64\bin'
    $cc = Join-Path $bin "$triple-clang.cmd"
    if (-not (Test-Path $cc)) {
        $cc = Join-Path $bin "$triple-clang.exe"
    }
    if (-not (Test-Path $cc)) { throw "Missing NDK clang: $cc" }
    $env:CGO_ENABLED = '1'
    $env:CC = $cc
}

foreach ($name in $names) {
    $t = $targets[$name]
    $out = Join-Path $Root "app\android\app\src\main\jniLibs\$($t.Abi)"
    New-Item -ItemType Directory -Force $out | Out-Null
    $env:GOOS = 'android'
    $env:GOARCH = $t.Arch
    Set-AndroidCgo -Arch $t.Arch

    Push-Location (Join-Path $Root 'third_party\qwdtt\go_client')
    try {
        go build -trimpath -buildmode=pie -ldflags='-s -w -checklinkname=0' `
            -o (Join-Path $out 'libqwdtt.so') .
        if ($LASTEXITCODE -ne 0) { throw "qWDTT build failed for $($t.Abi)" }
    } finally { Pop-Location }

    Set-AndroidCgo -Arch $t.Arch

    Push-Location $openflux
    try {
        Copy-Item (Join-Path $Root 'third_party\openflux\dns_android.go') `
            (Join-Path $openflux 'dns_android.go') -Force
        # -checklinkname=0: Go 1.26 dropped net.zoneCache; anet v0.0.5 still
        # references it. The cache update is a no-op; the binary still links.
        go build -trimpath -buildmode=pie -ldflags='-s -w -checklinkname=0' `
            -o (Join-Path $out 'libopenflux.so') .
        if ($LASTEXITCODE -ne 0) { throw "OpenFlux build failed for $($t.Abi)" }
    } finally { Pop-Location }

    $csqttSrc = Join-Path $Root 'third_party\csqtt\rust-client'
    if (-not (Get-Command cargo -ErrorAction SilentlyContinue)) {
        throw "cargo missing — required to build libcsqtt.so for $($t.Abi)"
    }
    Push-Location $csqttSrc
    try {
        if (-not (Get-Command cargo-ndk -ErrorAction SilentlyContinue)) {
            cargo install cargo-ndk --locked
        }
        cargo ndk -t $t.Abi -P 26 build --release
        if ($LASTEXITCODE -ne 0) { throw "CSQTT build failed for $($t.Abi)" }
        $triple = switch ($t.Abi) {
            'arm64-v8a' { 'aarch64-linux-android' }
            'armeabi-v7a' { 'armv7-linux-androideabi' }
            default { 'x86_64-linux-android' }
        }
        $built = Join-Path $csqttSrc "target\$triple\release\csqtt"
        if (-not (Test-Path $built)) {
            $built = Join-Path $csqttSrc "target\$triple\release\client"
        }
        if (-not (Test-Path $built)) {
            throw "libcsqtt.so source binary missing for $($t.Abi)"
        }
        Copy-Item $built (Join-Path $out 'libcsqtt.so') -Force
    } finally { Pop-Location }

    Set-Content (Join-Path $out 'libqwdtt.version.txt') $Versions['QWDTT_VERSION'] -Encoding ascii
    Set-Content (Join-Path $out 'libcsqtt.version.txt') $Versions['CSQTT_VERSION'] -Encoding ascii
    Set-Content (Join-Path $out 'libopenflux.version.txt') $Versions['OPENFLUX_SHA'] -Encoding ascii
}
