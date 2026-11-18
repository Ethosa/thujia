# Build Thujia Linux artifacts via WSL Ubuntu (not docker-desktop) or Docker.
#
#   .\scripts\build-linux.bat
#   powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\build-linux.ps1
#
# Requires on the Linux side: Flutter, Go, clang, cmake, ninja, libgtk-3-dev,
# dpkg-dev, zstd, squashfs-tools (AppImage). Inside Ubuntu WSL:
#
#   sudo apt-get install -y clang cmake ninja-build pkg-config libgtk-3-dev \
#     liblzma-dev golang-go dpkg-dev zstd squashfs-tools
#
# Default WSL distro on this machine may be docker-desktop (no bash). This
# script prefers a distro named Ubuntu*.

$ErrorActionPreference = 'Stop'
# PS 7+: do not treat native stderr as a terminating error (WSL prints a
# localhost-proxy warning on this machine).
if (Test-Path Variable:PSNativeCommandUseErrorActionPreference) {
    $PSNativeCommandUseErrorActionPreference = $false
}

$Root = Split-Path -Parent $PSScriptRoot

function Invoke-Wsl {
    param([Parameter(Mandatory)][string[]]$ArgumentList)
    $old = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        # Pipe to Out-Host so `$code = Invoke-Wsl` does not capture the log.
        # Otherwise `-ne 0` compares an array of lines and always throws.
        & wsl.exe @ArgumentList | Out-Host
        if ($null -eq $LASTEXITCODE) { return 0 }
        return [int]$LASTEXITCODE
    } finally {
        $ErrorActionPreference = $old
    }
}

function Get-WslStdout {
    param([Parameter(Mandatory)][string[]]$ArgumentList)
    $old = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $raw = & wsl.exe @ArgumentList 2>&1
        $code = $LASTEXITCODE
        $lines = foreach ($item in @($raw)) {
            $s = ("$item" -replace "`0", '').Trim()
            if (-not $s) { continue }
            # WSL 2 NAT: "localhost proxy configuration is detected..."
            if ($s -match '(?i)^wsl:') { continue }
            $s
        }
        return [pscustomobject]@{ ExitCode = $code; Lines = @($lines) }
    } finally {
        $ErrorActionPreference = $old
    }
}

function ConvertTo-WslMountPath {
    param([Parameter(Mandatory)][string]$WinPath)
    $full = [System.IO.Path]::GetFullPath($WinPath)
    if ($full.StartsWith('\\')) {
        throw "UNC path is not mounted in WSL: $full"
    }
    if ($full.Length -lt 2 -or $full[1] -ne ':') {
        throw "Not a drive path: $full"
    }
    $drive = [char]::ToLowerInvariant($full[0])
    $rest = $full.Substring(2).Replace('\', '/')
    if (-not $rest.StartsWith('/')) {
        $rest = "/$rest"
    }
    return "/mnt/$drive$rest"
}

function Get-WslUbuntu {
    $raw = Get-WslStdout -ArgumentList @('-l', '-q')
    if (-not $raw.Lines) { return $null }
    $names = @()
    foreach ($line in $raw.Lines) {
        $n = ($line -replace "`0", '').Trim()
        if ($n) { $names += $n }
    }
    foreach ($n in $names) {
        if ($n -match '^Ubuntu') { return $n }
    }
    foreach ($n in $names) {
        if ($n -notmatch 'docker') { return $n }
    }
    return $null
}

function Invoke-WslBuild {
    param([string]$Distro, [string]$UnixRoot)
    Write-Host "WSL -$Distro $UnixRoot"
    # Strip CRLF and run from a Linux PATH so Windows dart.exe is not picked up.
    return Invoke-Wsl -ArgumentList @(
        '-d', $Distro, '--', 'bash', '-lc',
        "export THUJIA_SRC='$UnixRoot'; sed 's/\r`$//' '$UnixRoot/scripts/linux/wsl-run-build.sh' > /tmp/wsl-run-build.sh && bash /tmp/wsl-run-build.sh"
    )
}

if (-not (Get-Command wsl -ErrorAction SilentlyContinue)) {
    throw @'
WSL is not installed. Linux builds must run on Linux.

Install WSL (Ubuntu), then Flutter + Go + clang/cmake/ninja/libgtk-3-dev
inside it, and re-run this script — or copy the repo to a Linux machine:

  bash scripts/build-linux.sh
'@
}

$distro = Get-WslUbuntu
if (-not $distro) {
    throw 'No Ubuntu (or non-docker) WSL distro found. Install Ubuntu from Microsoft Store.'
}

$wslPath = ConvertTo-WslMountPath $Root
$probe = Get-WslStdout -ArgumentList @(
    '-d', $distro, '--', 'bash', '-c',
    "test -d '$wslPath' && printf ok"
)
if ($probe.Lines -notcontains 'ok') {
    throw "WSL distro $distro cannot see $wslPath (from $Root). Open Ubuntu and check /mnt."
}

$code = Invoke-WslBuild -Distro $distro -UnixRoot $wslPath
if ($code -ne 0) {
    throw @"
build-linux.sh failed with exit $code.

Ubuntu WSL deps (one line):
  sudo apt-get update && sudo apt-get install -y clang cmake ninja-build pkg-config libgtk-3-dev liblzma-dev dpkg-dev zstd squashfs-tools curl

Pinned Go + Rust are installed automatically by scripts/linux/ensure-toolchain.sh (no sudo).
Flutter must be a Linux SDK under ~/flutter (Windows /mnt/.../flutter is not enough).
"@
}

Write-Host "OK  Linux build finished (exit $code)"
