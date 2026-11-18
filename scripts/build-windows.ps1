# Build Thujia for Windows (sing-box TUN + Wintun).
#
#   .\scripts\build-windows.bat
#   powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\build-windows.ps1
#
# Output:
#   dist/<version>/thujia-<version>-windows-x64/              portable folder
#   dist/<version>/thujia-<version>-windows-x64-setup.exe     Inno Setup (unless -SkipInstaller)
#
# Requires: Flutter (Visual Studio C++ desktop workload), Go (GO_VERSION in
# .github/versions.env), Git for Windows (bash), Rust (cargo) for csqtt.
#
# Size notes:
# - sing-box uses slim DEFAULT_BUILD_TAGS_WINDOWS (no Tailscale/OpenVPN/...).
# - flag SVGs are pruned to 1x1 countries we ship.
# - Flutter release uses --tree-shake-icons --obfuscate --split-debug-info.
#
# sing-box is cloned at SINGBOX_VERSION + core/patches/*.patch
# (scripts/ci/fetch-sing-box.sh) and rebuilt when the tag, the patch set or
# release/DEFAULT_BUILD_TAGS_WINDOWS change (or -ForceSingBox).
# Every sidecar is required: a failed build stops the script instead of
# shipping a package with a core silently missing.

param(
    [switch]$ForceSingBox,
    # Kept so old command lines still parse. olcRTC is always shipped when sources exist.
    [switch]$IncludeOlcrtc,
    [switch]$SkipInstaller
)

$ErrorActionPreference = 'Stop'

$Root = Split-Path -Parent $PSScriptRoot
$AppDir = Join-Path $Root 'app'
$BinDir = Join-Path $AppDir 'windows\bin'
$Pubspec = Join-Path $AppDir 'pubspec.yaml'
$SingBoxSrc = Join-Path $Root 'core\sing-box'
$TagsFile = Join-Path $SingBoxSrc 'release\DEFAULT_BUILD_TAGS_WINDOWS'
$LdflagsFile = Join-Path $SingBoxSrc 'release\LDFLAGS'
$Versions = @{}
Get-Content (Join-Path $Root '.github\versions.env') | ForEach-Object {
    if ($_ -match '^\s*([A-Z0-9_]+)=(.*)$') {
        $Versions[$Matches[1]] = $Matches[2].Trim()
    }
}
$XrayVersion = $Versions['XRAY_VERSION']
$MihomoVersion = $Versions['MIHOMO_VERSION']
$TrustTunnelVersion = $Versions['TRUSTTUNNEL_VERSION']
$WintunVersion = $Versions['WINTUN_VERSION']
if (-not $WintunVersion) { throw 'WINTUN_VERSION missing in .github/versions.env' }
$WintunZipUrl = "https://www.wintun.net/builds/wintun-$WintunVersion.zip"

function Assert-FileSha256 {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][string]$Expected
    )
    if (-not $Expected) { throw "Missing SHA-256 pin for $Path" }
    $actual = (Get-FileHash -Algorithm SHA256 $Path).Hash.ToLowerInvariant()
    if ($actual -ne $Expected.ToLowerInvariant()) {
        throw "SHA-256 mismatch for $Path (expected $Expected, got $actual)"
    }
}

function Test-PinnedVersion {
    param(
        [Parameter(Mandatory = $true)][string]$VersionFile,
        [Parameter(Mandatory = $true)][string]$Expected
    )
    if (-not (Test-Path $VersionFile)) { return $false }
    return (Get-Content $VersionFile -Raw).Contains($Expected)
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

function Get-SingBoxVersion {
    # Pinned tag, not `git describe`: the patched tree is always "dirty".
    return $Versions['SINGBOX_VERSION'].TrimStart('v')
}

function Invoke-GitBash {
    param([Parameter(Mandatory = $true)][string]$Script)
    $bash = Join-Path $env:ProgramFiles 'Git\bin\bash.exe'
    if (-not (Test-Path $bash)) {
        $cmd = Get-Command bash -ErrorAction SilentlyContinue
        # System32\bash.exe is WSL, which cannot see Windows Go/git state.
        if ($cmd -and $cmd.Source -notmatch '(?i)\\System32\\') { $bash = $cmd.Source }
    }
    if (-not (Test-Path $bash)) { throw "Git for Windows bash is required for $Script" }
    & $bash $Script
    if ($LASTEXITCODE -ne 0) { throw "$Script failed ($LASTEXITCODE)" }
}

function Ensure-GitSource {
    param(
        [Parameter(Mandatory = $true)][string]$Name,
        [string]$Repo,
        [string]$Sha,
        [Parameter(Mandatory = $true)][string]$Dest
    )
    if (-not $Sha -or -not $Repo) { throw "$Name repo/SHA is not pinned in versions.env" }
    if (Test-Path (Join-Path $Dest '.git')) {
        $current = "$(& git -C $Dest rev-parse HEAD 2>$null)".Trim()
        $dirty = "$(& git -C $Dest status --porcelain --untracked-files=no 2>$null)".Trim()
        if ($current -eq $Sha -and -not $dirty) { return }
    }
    Write-Host "Fetching $Name @ $Sha"
    if (Test-Path $Dest) { Remove-Item $Dest -Recurse -Force }
    New-Item -ItemType Directory -Force -Path (Split-Path $Dest) | Out-Null
    & git init -q $Dest
    if ($LASTEXITCODE -ne 0) { throw "git init $Name failed" }
    & git -C $Dest remote add origin $Repo
    & git -C $Dest fetch -q --depth 1 origin $Sha
    if ($LASTEXITCODE -ne 0) { throw "git fetch $Name failed" }
    & git -C $Dest -c advice.detachedHead=false checkout -q --force FETCH_HEAD
    if ($LASTEXITCODE -ne 0) { throw "git checkout $Name failed" }
}

function Write-ExeVersion {
    param(
        [Parameter(Mandatory = $true)][string]$ExePath,
        [string[]]$VersionArgs = @('version')
    )
    if (-not (Test-Path $ExePath)) { return }
    $stem = [IO.Path]::GetFileNameWithoutExtension($ExePath)
    $out = Join-Path (Split-Path $ExePath) "$stem.version.txt"
    try {
        $raw = & $ExePath @VersionArgs 2>&1 | Out-String
        $line = ($raw -split "[\r\n]+" | Where-Object { $_.Trim() } | Select-Object -First 1)
        if ($line -and $line -notmatch '(?i)not found|error|failed') {
            $utf8 = New-Object System.Text.UTF8Encoding $false
            [System.IO.File]::WriteAllText($out, ($line.Trim() + [Environment]::NewLine), $utf8)
            return
        }
    } catch {}
    $utf8 = New-Object System.Text.UTF8Encoding $false
    [System.IO.File]::WriteAllText($out, ('bundled' + [Environment]::NewLine), $utf8)
}

function Copy-Sidecar {
    param(
        [Parameter(Mandatory = $true)][string]$Name,
        [Parameter(Mandatory = $true)][string]$DestDir
    )
    $src = Join-Path $BinDir $Name
    if (-not (Test-Path $src)) { return $false }
    Copy-Item $src (Join-Path $DestDir $Name) -Force
    $ver = Join-Path $BinDir ([IO.Path]::GetFileNameWithoutExtension($Name) + '.version.txt')
    if (Test-Path $ver) {
        Copy-Item $ver $DestDir -Force
    }
    return $true
}

New-Item -ItemType Directory -Force -Path $BinDir | Out-Null

$appVer = Get-AppVersionInfo
$version = $appVer.Name
$versionCode = $appVer.Code

$singBox = Join-Path $BinDir 'sing-box.exe'
$stamp = Join-Path $BinDir 'sing-box.build-tags.txt'
# Clone/patch at the pinned tag (no-op when already current).
Invoke-GitBash -Script (Join-Path $Root 'scripts/ci/fetch-sing-box.sh')
$patchStamp = ''
$patchStampFile = Join-Path $SingBoxSrc '.git\.thujia-patches'
if (Test-Path $patchStampFile) { $patchStamp = (Get-Content -Path $patchStampFile -Raw).Trim() }
if (-not (Test-Path $TagsFile)) {
    throw "Missing $TagsFile"
}
$tags = (Get-Content -Path $TagsFile -Raw).Trim()
$singBoxBuildStamp = "$patchStamp`n$tags"
$ldflagsShared = ''
if (Test-Path $LdflagsFile) {
    $ldflagsShared = (Get-Content -Path $LdflagsFile -Raw).Trim()
}

$needSingBox = $ForceSingBox -or -not (Test-Path $singBox)
if (-not $needSingBox) {
    if (-not (Test-Path $stamp)) {
        $needSingBox = $true
    } else {
        $prev = (Get-Content -Path $stamp -Raw).Trim()
        if ($prev -ne $singBoxBuildStamp) { $needSingBox = $true }
    }
}

if ($needSingBox) {
    if (-not (Get-Command go -ErrorAction SilentlyContinue)) {
        throw 'Go is required to build sing-box.exe (or place it in app/windows/bin).'
    }
    Write-Host "Building sing-box.exe with tags: $tags"
    if (Test-Path $singBox) {
        Remove-Item $singBox -Force
    }
    $sbVer = Get-SingBoxVersion
    $ldflags = "-s -w -buildid= -X github.com/sagernet/sing-box/constant.Version=$sbVer $ldflagsShared"
    Push-Location $SingBoxSrc
    try {
        $env:CGO_ENABLED = '0'
        $env:GOOS = 'windows'
        $env:GOARCH = 'amd64'
        go build -trimpath -o $singBox -tags $tags "-ldflags=$ldflags" .\cmd\sing-box
        if ($LASTEXITCODE -ne 0) { throw 'go build sing-box failed' }
    } finally {
        Pop-Location
    }
    Set-Content -Path $stamp -Value $singBoxBuildStamp -Encoding UTF8
}
Write-ExeVersion -ExePath $singBox -VersionArgs @('version', '-n')

$adblockSrc = Join-Path $Root 'core\adblock'
$adblockExe = Join-Path $BinDir 'thujia-adblock.exe'
if (-not (Get-Command go -ErrorAction SilentlyContinue)) {
    throw 'Go is required to build thujia-adblock.exe'
}
Write-Host 'Building thujia-adblock.exe'
Push-Location $adblockSrc
try {
    $env:CGO_ENABLED = '0'
    $env:GOOS = 'windows'
    $env:GOARCH = 'amd64'
    go build -trimpath -o $adblockExe '-ldflags=-s -w' .
    if ($LASTEXITCODE -ne 0) { throw 'go build thujia-adblock failed' }
} finally {
    Pop-Location
}
Write-ExeVersion -ExePath $adblockExe -VersionArgs @('-version')

$wintun = Join-Path $BinDir 'wintun.dll'
$wintunStamp = Join-Path $BinDir 'wintun.version.txt'
if (-not (Test-Path $wintun) -or
    -not (Test-PinnedVersion -VersionFile $wintunStamp -Expected $WintunVersion)) {
    Write-Host "Downloading wintun.dll ($WintunVersion)..."
    $zip = Join-Path $env:TEMP "wintun-$WintunVersion.zip"
    Invoke-WebRequest -Uri $WintunZipUrl -OutFile $zip -UseBasicParsing
    Assert-FileSha256 -Path $zip -Expected $Versions['WINTUN_SHA256']
    $extract = Join-Path $env:TEMP 'wintun-extract'
    if (Test-Path $extract) { Remove-Item $extract -Recurse -Force }
    Expand-Archive -Path $zip -DestinationPath $extract -Force
    $dll = Get-ChildItem -Path $extract -Recurse -Filter 'wintun.dll' |
        Where-Object { $_.FullName -match '\\amd64\\' } |
        Select-Object -First 1
    if (-not $dll) { throw 'wintun.dll (amd64) not found in zip' }
    Copy-Item $dll.FullName $wintun -Force
    Set-Content -Path $wintunStamp -Value $WintunVersion -Encoding ascii
}

function Ensure-CronetDll {
    param([Parameter(Mandatory = $true)][string]$DestDir)
    $dll = Join-Path $DestDir 'libcronet.dll'
    $stamp = Join-Path $DestDir 'libcronet.version.txt'
    $verFile = Join-Path $SingBoxSrc '.github\CRONET_GO_VERSION'
    if (-not (Test-Path $verFile)) {
        throw "Missing $verFile (sing-box checkout incomplete)"
    }
    $cronetVer = (Get-Content -Path $verFile -Raw).Trim()
    if ((Test-Path $dll) -and (Test-Path $stamp)) {
        $prev = (Get-Content -Path $stamp -Raw).Trim()
        if ($prev -eq $cronetVer) { return }
    }
    Write-Host "Downloading libcronet.dll ($cronetVer) for Naive outbound..."
    # Commit-addressed URL: content is fixed by the pinned cronet-go commit.
    $url = "https://raw.githubusercontent.com/SagerNet/cronet-go/$cronetVer/lib/windows_amd64/libcronet.dll"
    $tmp = "$dll.tmp"
    Invoke-WebRequest -Uri $url -OutFile $tmp -UseBasicParsing
    $head = [IO.File]::ReadAllBytes($tmp)[0..1]
    if ($head[0] -ne 0x4D -or $head[1] -ne 0x5A) {
        Remove-Item $tmp -Force
        throw 'libcronet.dll download is not a PE file (LFS pointer?)'
    }
    Move-Item $tmp $dll -Force
    Set-Content -Path $stamp -Value $cronetVer -Encoding ascii
}

Ensure-CronetDll -DestDir $BinDir

$xray = Join-Path $BinDir 'xray.exe'
$xrayVersionFile = Join-Path $BinDir 'xray.version.txt'
if (-not (Test-Path $xray) -or
    -not (Test-PinnedVersion -VersionFile $xrayVersionFile -Expected $XrayVersion.TrimStart('v'))) {
    Write-Host "Downloading xray.exe ($XrayVersion)..."
    try {
        $zip = Join-Path $env:TEMP 'xray-windows-64.zip'
        $xrayUrl = "https://github.com/XTLS/Xray-core/releases/download/$XrayVersion/Xray-windows-64.zip"
        Invoke-WebRequest -Uri $xrayUrl -OutFile $zip
        Assert-FileSha256 -Path $zip -Expected $Versions['XRAY_WINDOWS_SHA256']
        $extract = Join-Path $env:TEMP 'xray-extract'
        if (Test-Path $extract) { Remove-Item $extract -Recurse -Force }
        Expand-Archive -Path $zip -DestinationPath $extract -Force
        $exe = Get-ChildItem -Path $extract -Recurse -Filter 'xray.exe' | Select-Object -First 1
        if (-not $exe) { throw 'xray.exe not found in zip' }
        Copy-Item $exe.FullName $xray -Force
    } catch {
        throw "xray.exe download failed: $($_.Exception.Message)"
    }
}
if (Test-Path $xray) {
    Write-ExeVersion -ExePath $xray
}

$mihomo = Join-Path $BinDir 'mihomo.exe'
$mihomoVersionFile = Join-Path $BinDir 'mihomo.version.txt'
if (-not (Test-Path $mihomo) -or
    -not (Test-PinnedVersion -VersionFile $mihomoVersionFile -Expected $MihomoVersion)) {
    Write-Host 'Fetching mihomo.exe...'
    try {
        $fetch = Join-Path $Root 'scripts\fetch-mihomo.ps1'
        & powershell -NoProfile -ExecutionPolicy Bypass -File $fetch
        if (-not (Test-Path $mihomo)) { throw 'mihomo.exe still missing after fetch-mihomo.ps1' }
    } catch {
        throw "mihomo.exe download failed: $($_.Exception.Message)"
    }
}
if (Test-Path $mihomo) {
    Write-ExeVersion -ExePath $mihomo -VersionArgs @('-v')
}

$trusttunnel = Join-Path $BinDir 'trusttunnel.exe'
$trustTunnelVersionFile = Join-Path $BinDir 'trusttunnel.version.txt'
if (-not (Test-Path $trusttunnel) -or
    -not (Test-PinnedVersion -VersionFile $trustTunnelVersionFile -Expected $TrustTunnelVersion)) {
    Write-Host 'Downloading TrustTunnel CLI (windows-x86_64)...'
    try {
        $ttUrl = "https://github.com/TrustTunnel/TrustTunnelClient/releases/download/$TrustTunnelVersion/trusttunnel_client-$TrustTunnelVersion-windows-x86_64.zip"
        $ttZip = Join-Path $env:TEMP 'trusttunnel_client-windows-x86_64.zip'
        Invoke-WebRequest -Uri $ttUrl -OutFile $ttZip
        Assert-FileSha256 -Path $ttZip -Expected $Versions['TRUSTTUNNEL_WINDOWS_SHA256']
        $ttExtract = Join-Path $env:TEMP 'trusttunnel_client-extract'
        if (Test-Path $ttExtract) { Remove-Item $ttExtract -Recurse -Force }
        Expand-Archive -Path $ttZip -DestinationPath $ttExtract -Force
        $ttExe = Get-ChildItem -Path $ttExtract -Recurse -Filter 'trusttunnel_client.exe' |
            Select-Object -First 1
        if (-not $ttExe) { throw 'trusttunnel_client.exe not in zip' }
        Copy-Item $ttExe.FullName $trusttunnel -Force
        $utf8 = New-Object System.Text.UTF8Encoding $false
        [System.IO.File]::WriteAllText(
            (Join-Path $BinDir 'trusttunnel.version.txt'),
            ($TrustTunnelVersion + [Environment]::NewLine),
            $utf8
        )
    } catch {
        throw "trusttunnel.exe download failed: $($_.Exception.Message)"
    }
}

$awgGo = Join-Path $BinDir 'amneziawg-go.exe'
$awgSrc = Join-Path $Root 'tools\amneziawg-sidecar'
$awgVersionFile = Join-Path $BinDir 'amneziawg-go.version.txt'
if ((Test-Path $awgGo) -and
    -not (Test-PinnedVersion -VersionFile $awgVersionFile -Expected $Versions['AMNEZIAWG_GO_VERSION'])) {
    Remove-Item $awgGo -Force
    Remove-Item $awgVersionFile -Force -ErrorAction SilentlyContinue
}
if (-not (Test-Path $awgGo) -and (Test-Path (Join-Path $awgSrc 'main.go'))) {
    if (Get-Command go -ErrorAction SilentlyContinue) {
        Write-Host 'Building amneziawg-go.exe sidecar...'
        Push-Location $awgSrc
        try {
            $env:CGO_ENABLED = '0'
            $env:GOOS = 'windows'
            $env:GOARCH = 'amd64'
            go build -trimpath -ldflags='-s -w' -o $awgGo .
            if ($LASTEXITCODE -ne 0) { throw 'amneziawg-go.exe build failed' }
        } finally {
            Pop-Location
        }
        Write-ExeVersion -ExePath $awgGo -VersionArgs @('--version')
    } else {
        throw 'Go is required to build amneziawg-go.exe'
    }
}

function Build-GoSidecar {
    param(
        [Parameter(Mandatory = $true)][string]$Name,
        [Parameter(Mandatory = $true)][string]$SrcDir,
        [Parameter(Mandatory = $true)][string]$Package,
        [string]$ExpectedVersion = '',
        [string[]]$VersionArgs = @('version')
    )
    $exe = Join-Path $BinDir $Name
    $versionFile = Join-Path $BinDir ([IO.Path]::GetFileNameWithoutExtension($Name) + '.version.txt')
    if (Test-Path $exe) {
        if (-not $ExpectedVersion -or
            (Test-PinnedVersion -VersionFile $versionFile -Expected $ExpectedVersion)) {
            return
        }
        Remove-Item $exe -Force
        Remove-Item $versionFile -Force -ErrorAction SilentlyContinue
    }
    if (-not (Test-Path $SrcDir)) {
        throw "$Name source missing ($SrcDir)"
    }
    if (-not (Get-Command go -ErrorAction SilentlyContinue)) {
        throw "Go is required to build $Name"
    }
    Write-Host "Building $Name..."
    Push-Location $SrcDir
    try {
        $env:CGO_ENABLED = '0'
        $env:GOOS = 'windows'
        $env:GOARCH = 'amd64'
        go build -trimpath -ldflags='-s -w -checklinkname=0' -o $exe $Package
        if ($LASTEXITCODE -ne 0) { throw "$Name build failed" }
    } finally {
        Pop-Location
    }
    if (-not (Test-Path $exe)) { throw "$Name missing after go build" }
    # Sources are verified against versions.env before building (git HEAD for
    # fetched trees, gen-core-versions.py --check for vendored ones), so the
    # pinned version is the real one.
    if ($ExpectedVersion) {
        Set-Content -Path $versionFile -Value $ExpectedVersion -Encoding ascii
    } else {
        Write-ExeVersion -ExePath $exe -VersionArgs $VersionArgs
    }
}

Ensure-GitSource -Name 'OpenFlux' -Repo $Versions['OPENFLUX_REPO'] -Sha $Versions['OPENFLUX_SHA'] `
    -Dest (Join-Path $Root 'tmp_olcbox\openflux')
Ensure-GitSource -Name 'olcRTC' -Repo $Versions['OLCRTC_REPO'] -Sha $Versions['OLCRTC_SHA'] `
    -Dest (Join-Path $Root 'tmp_olcbox\olcrtc')
$py = Get-Command py -ErrorAction SilentlyContinue
$pyExe = if ($py) { $py.Source } else { 'python' }
& $pyExe (Join-Path $Root 'scripts\gen-core-versions.py') --check
if ($LASTEXITCODE -ne 0) { throw 'Vendored sidecars / version labels do not match .github/versions.env' }

Build-GoSidecar -Name 'openflux.exe' -SrcDir (Join-Path $Root 'tmp_olcbox\openflux') `
    -Package '.' -ExpectedVersion $Versions['OPENFLUX_SHA']
Build-GoSidecar -Name 'olcrtc.exe' -SrcDir (Join-Path $Root 'tmp_olcbox\olcrtc') `
    -Package '.\cmd\olcrtc' -ExpectedVersion $Versions['OLCRTC_SHA']
Build-GoSidecar -Name 'mieru.exe' -SrcDir (Join-Path $Root 'third_party\mieru') `
    -Package '.\cmd\mieru' -ExpectedVersion $Versions['MIERU_VERSION']
Build-GoSidecar -Name 'qwdtt.exe' -SrcDir (Join-Path $Root 'third_party\qwdtt\go_client') `
    -Package '.' -ExpectedVersion $Versions['QWDTT_VERSION']

function Build-CsqttSidecar {
    $exe = Join-Path $BinDir 'csqtt.exe'
    $versionFile = Join-Path $BinDir 'csqtt.version.txt'
    $src = Join-Path $Root 'third_party\csqtt\rust-client'
    $expected = $Versions['CSQTT_VERSION']
    if (Test-Path $exe) {
        if (-not $expected -or
            (Test-PinnedVersion -VersionFile $versionFile -Expected $expected)) {
            return
        }
        Remove-Item $exe -Force
        Remove-Item $versionFile -Force -ErrorAction SilentlyContinue
    }
    if (-not (Test-Path (Join-Path $src 'Cargo.toml'))) {
        throw 'CSQTT rust-client missing — cannot ship without csqtt.exe'
    }
    # rustup installs here; PATH may be stale until the shell is restarted.
    $cargoHomeBin = Join-Path $env:USERPROFILE '.cargo\bin'
    if ((Test-Path (Join-Path $cargoHomeBin 'cargo.exe')) -and
        -not (Get-Command cargo -ErrorAction SilentlyContinue)) {
        $env:PATH = "$cargoHomeBin;$env:PATH"
    }
    if (-not (Get-Command cargo -ErrorAction SilentlyContinue)) {
        throw 'cargo missing — install Rust (rustup) then re-run. Required to build csqtt.exe'
    }
    $pinnedRust = $Versions['CSQTT_RUST']
    if ($pinnedRust -and (Get-Command rustup -ErrorAction SilentlyContinue)) {
        $active = (& rustup show active-toolchain 2>$null)
        if ("$active" -notmatch [regex]::Escape($pinnedRust)) {
            Write-Host "Ensuring rustc $pinnedRust for CSQTT..."
            & rustup toolchain install $pinnedRust
            if ($LASTEXITCODE -ne 0) { throw "rustup toolchain install $pinnedRust failed" }
        }
    }
    Write-Host "Building csqtt.exe ($expected)..."
    Push-Location $src
    try {
        # Cursor/CI may set CARGO_TARGET_DIR to a sandbox cache; force local output
        # so we can copy target\release\csqtt.exe next to the app.
        $prevTargetDir = $env:CARGO_TARGET_DIR
        $env:CARGO_TARGET_DIR = Join-Path $src 'target'
        try {
            if ($pinnedRust) {
                & rustup run $pinnedRust cargo build --release
            } else {
                cargo build --release
            }
        } finally {
            if ($null -eq $prevTargetDir) {
                Remove-Item Env:CARGO_TARGET_DIR -ErrorAction SilentlyContinue
            } else {
                $env:CARGO_TARGET_DIR = $prevTargetDir
            }
        }
        if ($LASTEXITCODE -ne 0) {
            throw 'csqtt.exe build failed'
        }
        $built = Join-Path $src 'target\release\csqtt.exe'
        if (-not (Test-Path $built)) {
            $built = Join-Path $src 'target\release\client.exe'
        }
        if (-not (Test-Path $built)) {
            throw 'csqtt.exe binary not found after cargo build'
        }
        Copy-Item $built $exe -Force
        Set-Content -Path $versionFile -Value $expected -Encoding UTF8
    } finally {
        Pop-Location
    }
}

Build-CsqttSidecar
$global:LASTEXITCODE = 0

Write-Host "flutter build windows --release ($version+$versionCode)"
$splitDebug = Join-Path $Root 'build\windows-debug-info'
New-Item -ItemType Directory -Force -Path $splitDebug | Out-Null
Push-Location $AppDir
try {
    flutter build windows --release `
        --tree-shake-icons `
        --obfuscate `
        --split-debug-info=$splitDebug `
        --dart-define=THUJIA_VERSION=$version `
        --dart-define=THUJIA_VERSION_CODE=$versionCode
    if ($LASTEXITCODE -ne 0) { throw 'flutter build windows failed' }
} finally {
    Pop-Location
}

$built = Join-Path $AppDir 'build\windows\x64\runner\Release'
if (-not (Test-Path (Join-Path $built 'thujia.exe'))) {
    throw "thujia.exe missing in $built"
}

function Optimize-WindowsAssets {
    param([Parameter(Mandatory = $true)][string]$ReleaseDir)

    $assets = Join-Path $ReleaseDir 'data\flutter_assets\packages\flag\res'
    if (-not (Test-Path $assets)) { return }

    $keep = [System.Collections.Generic.HashSet[string]]::new(
        [StringComparer]::OrdinalIgnoreCase
    )
    foreach ($code in @(
            'us', 'gb', 'de', 'fr', 'nl', 'fi', 'se', 'no', 'pl', 'it', 'es', 'pt',
            'tr', 'jp', 'kr', 'sg', 'hk', 'tw', 'cn', 'in', 'au', 'ca', 'br', 'ar',
            'mx', 'ae', 'il', 'ru', 'ir', 'ua', 'kz', 'ch', 'at', 'be', 'cz', 'ro',
            'hu', 'bg', 'lv', 'lt', 'ee', 'md', 'rs', 'vn', 'th', 'my', 'id', 'ph', 'za'
        )) {
        [void]$keep.Add($code)
    }

    $removed = 0
    $bytes = 0L
    # App only uses FlagSize.size_1x1 — drop all 4x3 artwork.
    $fourByThree = Join-Path $assets '4x3'
    if (Test-Path $fourByThree) {
        Get-ChildItem $fourByThree -File | ForEach-Object {
            $bytes += $_.Length
            $removed++
            Remove-Item $_.FullName -Force
        }
    }
    $oneByOne = Join-Path $assets '1x1'
    if (Test-Path $oneByOne) {
        Get-ChildItem $oneByOne -File -Filter '*.svg' | ForEach-Object {
            $stem = [IO.Path]::GetFileNameWithoutExtension($_.Name)
            if (-not $keep.Contains($stem)) {
                $bytes += $_.Length
                $removed++
                Remove-Item $_.FullName -Force
            }
        }
    }
    Write-Host ("Pruned flag assets: {0} files, {1:N1} MB" -f $removed, ($bytes / 1MB))
}

Optimize-WindowsAssets -ReleaseDir $built

function Copy-DesktopGeodata {
    $src = Join-Path $AppDir 'assets\geodata'
    if (-not (Test-Path (Join-Path $src 'geoip.dat')) -or
        -not (Test-Path (Join-Path $src 'geosite.dat'))) {
        Write-Host 'Desktop Xray geodata missing; downloading verified manifest...'
        $fetchGeo = Join-Path $Root 'scripts\fetch-russia-geodata.py'
        $py = Get-Command py -ErrorAction SilentlyContinue
        if ($py) {
            & $py.Source -3 $fetchGeo
        } else {
            & python $fetchGeo
        }
        if ($LASTEXITCODE -ne 0) { throw 'geodata download failed' }
    }
    $dest = Join-Path $built 'geodata'
    New-Item -ItemType Directory -Force -Path $dest | Out-Null
    $copied = 0
    foreach ($name in @(
            'geoip.dat',
            'geosite.dat',
            'geoip-ru.srs',
            'geosite-ru-available-only-inside.srs'
        )) {
        $f = Join-Path $src $name
        if (-not (Test-Path $f)) { continue }
        Copy-Item $f $dest -Force
        $copied++
    }
    if ($copied -lt 4) { throw "Incomplete desktop geodata: copied $copied/4 files" }
    Write-Host "Copied $copied geodata file(s) next to thujia.exe"
}

Copy-DesktopGeodata

Copy-Item $singBox (Join-Path $built 'sing-box.exe') -Force
Copy-Item $wintun (Join-Path $built 'wintun.dll') -Force
Ensure-CronetDll -DestDir $built
$cronet = Join-Path $BinDir 'libcronet.dll'
if (Test-Path $cronet) {
    Copy-Item $cronet (Join-Path $built 'libcronet.dll') -Force
    $cronetStamp = Join-Path $BinDir 'libcronet.version.txt'
    if (Test-Path $cronetStamp) {
        Copy-Item $cronetStamp (Join-Path $built 'libcronet.version.txt') -Force
    }
}
Copy-Sidecar -Name 'sing-box.version.txt' -DestDir $built | Out-Null
if (Test-Path $xray) {
    Copy-Item $xray (Join-Path $built 'xray.exe') -Force
    Copy-Sidecar -Name 'xray.version.txt' -DestDir $built | Out-Null
}
if (Test-Path (Join-Path $BinDir 'mihomo.exe')) {
    Copy-Item (Join-Path $BinDir 'mihomo.exe') (Join-Path $built 'mihomo.exe') -Force
    Copy-Sidecar -Name 'mihomo.version.txt' -DestDir $built | Out-Null
}

foreach ($sidecar in @('amneziawg-go.exe', 'awg.exe', 'trusttunnel.exe', 'olcrtc.exe', 'mieru.exe', 'qwdtt.exe', 'csqtt.exe', 'openflux.exe', 'thujia-adblock.exe')) {
    $exe = Join-Path $BinDir $sidecar
    if (-not (Test-Path $exe)) {
        if ($sidecar -eq 'awg.exe') { continue }  # optional amneziawg-windows CLI
        throw "$sidecar missing in $BinDir"
    }
    $sidecarVersion = Join-Path $BinDir ([IO.Path]::GetFileNameWithoutExtension($sidecar) + '.version.txt')
    if (-not (Test-Path $sidecarVersion)) {
        Write-ExeVersion -ExePath $exe
    }
    if (Copy-Sidecar -Name $sidecar -DestDir $built) {
        Write-Host "Copied $sidecar"
    }
}

$outDir = Join-Path $Root "dist\$version\thujia-$version-windows-x64"
if (Test-Path $outDir) {
    $prefix = $outDir.TrimEnd('\') + '\'
    $holders = @(Get-CimInstance Win32_Process | Where-Object {
        $_.ExecutablePath -and
        $_.ExecutablePath.StartsWith($prefix, [System.StringComparison]::OrdinalIgnoreCase)
    })
    if ($holders.Count -gt 0) {
        Write-Host "Stopping running app in $outDir (files are locked)..."
        foreach ($p in $holders) {
            Stop-Process -Id $p.ProcessId -Force -ErrorAction SilentlyContinue
        }
        Start-Sleep -Seconds 1
    }
}
New-Item -ItemType Directory -Force -Path $outDir | Out-Null
try {
    # Mirror so pruned sidecars/assets do not linger from a previous fat build.
    $robocopy = Get-Command robocopy -ErrorAction SilentlyContinue
    if ($robocopy) {
        & robocopy $built $outDir /MIR /NFL /NDL /NJH /NJS /nc /ns /np | Out-Null
        # robocopy exit codes 0-7 are success
        if ($LASTEXITCODE -ge 8) {
            throw "robocopy failed with exit $LASTEXITCODE"
        }
        $global:LASTEXITCODE = 0
    } else {
        Get-ChildItem $outDir -Force | Remove-Item -Recurse -Force -ErrorAction Stop
        Copy-Item -Path (Join-Path $built '*') -Destination $outDir -Recurse -Force
    }
} catch {
    throw @"
Cannot write $outDir - a file is still locked.
Close Thujia (including the tray icon) and run the script again.
$($_.Exception.Message)
"@
}

$sizeMb = [math]::Round(((Get-ChildItem $outDir -Recurse -File | Measure-Object Length -Sum).Sum) / 1MB, 1)
Write-Host "OK  $outDir  ${sizeMb} MB"

if (-not $SkipInstaller) {
    $pack = Join-Path $PSScriptRoot 'pack-windows.ps1'
    & $pack -SrcDir $outDir -Version $version
}
