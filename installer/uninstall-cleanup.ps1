param([Parameter(Mandatory=$true)][string]$InstallDir)

$ErrorActionPreference = 'Continue'
$root = [IO.Path]::GetFullPath($InstallDir).TrimEnd('\')
$appExe = Join-Path $root 'thujia.exe'

# Match the executable path, never a generic core process name.
Get-Process -ErrorAction SilentlyContinue | ForEach-Object {
    try {
        $path = $_.Path
        if ($path -and [IO.Path]::GetFullPath($path).StartsWith(
                "$root\", [StringComparison]::OrdinalIgnoreCase)) {
            Stop-Process -Id $_.Id -Force -ErrorAction SilentlyContinue
        }
    } catch { }
}

try {
    $task = Get-ScheduledTask -TaskName 'Thujia' -ErrorAction Stop
    if ($task.Actions | Where-Object {
        $_.Execute -and [IO.Path]::GetFullPath($_.Execute).Equals(
            $appExe, [StringComparison]::OrdinalIgnoreCase)
    }) {
        Unregister-ScheduledTask -TaskName 'Thujia' -Confirm:$false -ErrorAction SilentlyContinue
    }
} catch { }

$schemes = @('vless','vmess','trojan','ss','ssr','hysteria2','hy2',
    'wireguard','wg','naive','mieru','mierus','tt','olcrtc','qwdtt','wdtt',
    'csqtt','awg','amneziawg','anytls','tuic','socks','socks5','socks5h','tg')
foreach ($scheme in $schemes) {
    $key = "Software\Classes\$scheme"
    try {
        $command = (Get-ItemProperty -LiteralPath "Registry::HKEY_CURRENT_USER\$key\shell\open\command" -ErrorAction Stop).'(default)'
        if ($command -and $command.IndexOf($appExe, [StringComparison]::OrdinalIgnoreCase) -ge 0) {
            Remove-Item -LiteralPath "Registry::HKEY_CURRENT_USER\$key" -Recurse -Force -ErrorAction SilentlyContinue
        }
    } catch { }
}

# New runtime configs carry an owner marker; older unrelated temp folders stay untouched.
Get-ChildItem -LiteralPath $env:TEMP -Directory -Filter 'thujia-config-*' -ErrorAction SilentlyContinue |
    ForEach-Object {
        try {
            $marker = Join-Path $_.FullName 'owner.txt'
            if ((Get-Content -LiteralPath $marker -Raw -ErrorAction Stop).Trim() -eq $appExe) {
                Remove-Item -LiteralPath $_.FullName -Recurse -Force -ErrorAction SilentlyContinue
            }
        } catch { }
    }

Get-ChildItem -LiteralPath $env:TEMP -Directory -Filter 'thujia-*' -ErrorAction SilentlyContinue |
    Where-Object { $_.Name -match '^thujia-(openflux|mieru|qwdtt|csqtt)(-probe-\d+)?$' } |
    ForEach-Object {
        $marker = Join-Path $_.FullName 'owner.txt'
        $owner = Get-Content -LiteralPath $marker -Raw -ErrorAction SilentlyContinue
        if ($owner -and $owner.Trim() -eq $appExe) {
            Remove-Item -LiteralPath $_.FullName -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

# Remove only the CA whose certificate was created by this installation.
$caDir = Join-Path $env:LOCALAPPDATA 'Thujia\adblock-ca'
$caPath = Join-Path $caDir 'ca.crt'
if (Test-Path -LiteralPath $caPath) {
    try {
        $certificate = [System.Security.Cryptography.X509Certificates.X509Certificate2]::new($caPath)
        foreach ($location in @(
            [System.Security.Cryptography.X509Certificates.StoreLocation]::LocalMachine,
            [System.Security.Cryptography.X509Certificates.StoreLocation]::CurrentUser)) {
            $store = [System.Security.Cryptography.X509Certificates.X509Store]::new(
                'Root', $location)
            $store.Open([System.Security.Cryptography.X509Certificates.OpenFlags]::ReadWrite)
            try {
                foreach ($match in $store.Certificates.Find(
                    [System.Security.Cryptography.X509Certificates.X509FindType]::FindByThumbprint,
                    $certificate.Thumbprint, $false)) {
                    $store.Remove($match)
                }
            } finally { $store.Close() }
        }
        Remove-Item -LiteralPath $caDir -Recurse -Force -ErrorAction SilentlyContinue
    } catch { }
}
