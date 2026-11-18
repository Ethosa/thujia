# Creates a personal release keystore for sideload APKs (not Play).
# Writes app/android/thujia-release.jks and app/android/key.properties (gitignored).
#
#   .\scripts\create-release-keystore.bat

$ErrorActionPreference = 'Stop'

$Root = Split-Path -Parent $PSScriptRoot
$Android = Join-Path $Root 'app\android'
$Store = Join-Path $Android 'thujia-release.jks'
$Props = Join-Path $Android 'key.properties'

function Find-Keytool {
    if ($env:JAVA_HOME) {
        $fromJava = Join-Path $env:JAVA_HOME 'bin\keytool.exe'
        if (Test-Path $fromJava) { return $fromJava }
    }
    $cmd = Get-Command keytool -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    throw 'keytool not found. Install JDK 17+ and set JAVA_HOME.'
}

if ((Test-Path $Store) -and (Test-Path $Props)) {
    Write-Host "Already exists: $Store"
    Write-Host 'Keep key.properties safe. Losing it means you cannot update this APK in place.'
    exit 0
}

$keytool = Find-Keytool
$bytes = New-Object byte[] 24
[System.Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($bytes)
$password = [Convert]::ToBase64String($bytes).TrimEnd('=').Replace('+', 'A').Replace('/', 'B')

Write-Host "Generating $Store"
& $keytool -genkeypair -v `
    -keystore $Store `
    -storetype JKS `
    -alias thujia `
    -keyalg RSA `
    -keysize 2048 `
    -validity 10000 `
    -storepass $password `
    -keypass $password `
    -dname 'CN=Thujia, OU=Personal, O=Thujia, L=Local, ST=NA, C=RU'
if ($LASTEXITCODE -ne 0) { throw 'keytool failed' }

@(
    "storePassword=$password"
    "keyPassword=$password"
    'keyAlias=thujia'
    'storeFile=thujia-release.jks'
) | Set-Content -Path $Props -Encoding ascii

Write-Host "Wrote $Props (gitignored). Back this file up if you will ship updates."
