# Pack the Windows portable folder into a single Inno Setup exe.
#
#   .\scripts\pack-windows.bat
#   powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\pack-windows.ps1
#
# Output: dist/<version>/thujia-<version>-windows-x64-setup.exe
#
# Does not rebuild the app. Run after scripts/build-windows.ps1 (which calls
# this unless -SkipInstaller). Inno Setup 6 compiler is located or downloaded
# (NuGet Tools.InnoSetup zip) to %LOCALAPPDATA%\ThujiaBuild\InnoSetup.

param(
    [string]$SrcDir = '',
    [string]$Version = ''
)

$ErrorActionPreference = 'Stop'

$Root = Split-Path -Parent $PSScriptRoot
$Pubspec = Join-Path $Root 'app\pubspec.yaml'
$Iss = Join-Path $Root 'installer\thujia.iss'
$InnoVer = '6.7.3'
$InnoNupkgUrl = 'https://api.nuget.org/v3-flatcontainer/tools.innosetup/6.7.3/tools.innosetup.6.7.3.nupkg'
$InnoDir = Join-Path $env:LOCALAPPDATA 'ThujiaBuild\InnoSetup'

function Get-AppVersionName {
    foreach ($line in Get-Content $Pubspec) {
        if ($line -match '^version:\s*([0-9][^\s+]*)') {
            return $Matches[1]
        }
    }
    throw "No version: in $Pubspec"
}

function ConvertTo-FourPartVersion {
    param([Parameter(Mandatory = $true)][string]$Name)
    if ($Name -match '^\d+\.\d+\.\d+\.\d+$') { return $Name }
    if ($Name -match '^\d+\.\d+\.\d+$') { return "$Name.0" }
    if ($Name -match '^\d+\.\d+$') { return "$Name.0.0" }
    if ($Name -match '^\d+$') { return "$Name.0.0.0" }
    return '0.0.0.0'
}

function Get-IsccPath {
    $cached = Join-Path $InnoDir 'ISCC.exe'
    $candidates = @(
        $cached,
        (Join-Path ${env:ProgramFiles(x86)} 'Inno Setup 6\ISCC.exe'),
        (Join-Path $env:ProgramFiles 'Inno Setup 6\ISCC.exe')
    )
    foreach ($p in $candidates) {
        if ($p -and (Test-Path $p)) { return $p }
    }
    $cmd = Get-Command ISCC.exe -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    return $null
}

function Install-InnoSetup {
    Write-Host "Downloading Inno Setup $InnoVer compiler (NuGet Tools.InnoSetup)..."
    if (Test-Path $InnoDir) {
        Remove-Item $InnoDir -Recurse -Force
    }
    New-Item -ItemType Directory -Force -Path $InnoDir | Out-Null
    $nupkg = Join-Path $env:TEMP "tools.innosetup.$InnoVer.nupkg"
    $extract = Join-Path $env:TEMP "tools.innosetup.$InnoVer"
    $prevProgress = $ProgressPreference
    try {
        $ProgressPreference = 'SilentlyContinue'
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        Invoke-WebRequest -Uri $InnoNupkgUrl -OutFile $nupkg
    } finally {
        $ProgressPreference = $prevProgress
    }
    if (Test-Path $extract) { Remove-Item $extract -Recurse -Force }
    # nupkg is a zip; Expand-Archive requires .zip
    $zip = "$nupkg.zip"
    Copy-Item $nupkg $zip -Force
    Expand-Archive -Path $zip -DestinationPath $extract -Force
    $isccFound = Get-ChildItem -Path $extract -Recurse -Filter 'ISCC.exe' | Select-Object -First 1
    if (-not $isccFound) {
        throw "ISCC.exe not in Tools.InnoSetup $InnoVer package. Install Inno Setup 6 from https://jrsoftware.org/isinfo.php and re-run, or pass -SkipInstaller to build-windows.ps1."
    }
    $srcRoot = $isccFound.Directory.FullName
    Copy-Item -Path (Join-Path $srcRoot '*') -Destination $InnoDir -Recurse -Force
    $iscc = Join-Path $InnoDir 'ISCC.exe'
    if (-not (Test-Path $iscc)) {
        throw "ISCC.exe missing after extract ($InnoDir). Install Inno Setup 6 from https://jrsoftware.org/isinfo.php and re-run, or pass -SkipInstaller to build-windows.ps1."
    }
    return $iscc
}

function Find-PortableDir {
    param([Parameter(Mandatory = $true)][string]$Ver)
    $dir = Join-Path $Root "dist\$Ver\thujia-$Ver-windows-x64"
    if (-not (Test-Path (Join-Path $dir 'thujia.exe'))) {
        throw "Portable folder missing or incomplete: $dir`nRun .\scripts\build-windows.ps1 first."
    }
    return (Resolve-Path $dir).Path
}

if (-not (Test-Path $Iss)) {
    throw "Missing $Iss"
}

if (-not $Version) {
    $Version = Get-AppVersionName
}

if ($SrcDir) {
    if (-not (Test-Path (Join-Path $SrcDir 'thujia.exe'))) {
        throw "thujia.exe not in $SrcDir"
    }
    $SrcDir = (Resolve-Path $SrcDir).Path
} else {
    $SrcDir = Find-PortableDir -Ver $Version
}

$outDir = Split-Path -Parent $SrcDir
$verInfo = ConvertTo-FourPartVersion -Name $Version

$iscc = Get-IsccPath
if (-not $iscc) {
    $iscc = Install-InnoSetup
}
Write-Host "ISCC  $iscc"

Write-Host "Packing installer from $SrcDir (progress from ISCC; a few minutes is normal)"
$setup = Join-Path $outDir "thujia-$Version-windows-x64-setup.exe"
if (Test-Path $setup) {
    Remove-Item $setup -Force
}
& $iscc `
    "/DMyAppVersion=$Version" `
    "/DMyAppVersionInfo=$verInfo" `
    "/DSrcDir=$SrcDir" `
    "/DOutDir=$outDir" `
    $Iss
if ($LASTEXITCODE -ne 0) {
    throw "ISCC failed with exit $LASTEXITCODE"
}

$setup = Join-Path $outDir "thujia-$Version-windows-x64-setup.exe"
if (-not (Test-Path $setup)) {
    throw "Installer not produced: $setup"
}
$sizeMb = [math]::Round(((Get-Item $setup).Length) / 1MB, 1)
Write-Host "OK  $setup  ${sizeMb} MB"
