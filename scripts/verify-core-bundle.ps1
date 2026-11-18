param(
    [string]$BundleDir = ''
)

$ErrorActionPreference = 'Stop'
$Root = Split-Path -Parent $PSScriptRoot
if (-not $BundleDir) {
    $version = (Select-String -Path (Join-Path $Root 'app\pubspec.yaml') -Pattern '^version:\s*([^+\s]+)').
        Matches[0].Groups[1].Value
    $BundleDir = Join-Path $Root "dist\$version\thujia-$version-windows-x64"
}

$required = @(
    'sing-box.exe', 'xray.exe', 'mihomo.exe', 'trusttunnel.exe',
    'olcrtc.exe', 'mieru.exe', 'qwdtt.exe', 'csqtt.exe', 'openflux.exe', 'amneziawg-go.exe',
    'libcronet.dll', 'wintun.dll',
    'geodata\geoip.dat', 'geodata\geosite.dat'
)
foreach ($name in $required) {
    if (-not (Test-Path (Join-Path $BundleDir $name))) {
        throw "Missing core bundle asset: $name"
    }
}

$tmp = Join-Path $env:TEMP 'thujia-core-schema'
New-Item -ItemType Directory -Force $tmp | Out-Null
$singConfig = Join-Path $tmp 'sing-box.json'
$xrayConfig = Join-Path $tmp 'xray.json'

@'
{
  "inbounds": [{"type":"mixed","listen":"127.0.0.1","listen_port":10999}],
  "outbounds": [
    {
      "type":"vless","tag":"proxy","server":"example.com","server_port":443,
      "uuid":"11111111-1111-1111-1111-111111111111",
      "tls":{"enabled":true,"server_name":"example.com"},
      "transport":{"type":"xhttp","path":"/"}
    },
    {"type":"direct","tag":"direct"}
  ],
  "route": {
    "final":"proxy",
    "rules":[{
      "domain_suffix":["example.invalid"],"action":"route","outbound":"direct",
      "override_address":"127.0.0.1","override_port":8080
    }]
  }
}
'@ | Set-Content $singConfig -Encoding ascii

@'
{
  "inbounds": [{"listen":"127.0.0.1","port":10998,"protocol":"socks"}],
  "outbounds": [{
    "protocol":"vless","tag":"proxy",
    "settings":{"vnext":[{
      "address":"example.com","port":443,
      "users":[{"id":"11111111-1111-1111-1111-111111111111","encryption":"none"}]
    }]},
    "streamSettings":{
      "network":"grpc","security":"tls",
      "tlsSettings":{"serverName":"example.com","alpn":["h2"]},
      "grpcSettings":{"serviceName":"lucx"}
    }
  }]
}
'@ | Set-Content $xrayConfig -Encoding ascii

& (Join-Path $BundleDir 'sing-box.exe') check -c $singConfig
if ($LASTEXITCODE -ne 0) { throw 'sing-box schema check failed' }
& (Join-Path $BundleDir 'xray.exe') run -test -config $xrayConfig
if ($LASTEXITCODE -ne 0) { throw 'Xray schema check failed' }

Write-Host "OK core bundle and config schemas: $BundleDir"
