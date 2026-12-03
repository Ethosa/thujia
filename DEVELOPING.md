<p align="center">
  <img src="app/assets/icon/thujia.png" width="120" alt="Thujia" />
</p>

<h1 align="center">Thujia</h1>

<p align="center">
  <b>One client, every protocol.</b><br />
  A cross-platform, multi-core VPN client for Android, Windows, Linux, iOS and macOS.
</p>

<p align="center">
  <a href="https://github.com/Ethosa/thujia/releases"><img src="https://img.shields.io/github/v/release/Ethosa/thujia?include_prereleases&sort=semver" alt="Latest release" /></a>
  <a href="https://github.com/Ethosa/thujia/actions/workflows/release.yml"><img src="https://img.shields.io/github/actions/workflow/status/Ethosa/thujia/release.yml?branch=main&label=build" alt="Build" /></a>
  <img src="https://img.shields.io/badge/Flutter-3.44.1-02569B?logo=flutter&logoColor=white" alt="Flutter 3.44.1" />
  <img src="https://img.shields.io/badge/Go-1.26.11-00ADD8?logo=go&logoColor=white" alt="Go 1.26.11" />
  <img src="https://img.shields.io/badge/platforms-Android%20%7C%20Windows%20%7C%20Linux%20%7C%20iOS%20%7C%20macOS-5C2D91" alt="Platforms" />
</p>

---

> [!NOTE]
> This is the developer and contributor guide. If you just want to use Thujia,
> start with the [user guide](README.md) (Russian).

Thujia is a Flutter VPN client that aims to speak **every protocol 3x-ui can export**. Classic Xray links (VLESS / VMess / Trojan / Shadowsocks), sing-box natives (Hysteria2, Naive, WireGuard, SOCKS5, HTTP CONNECT) and the exotic stuff (Mieru, qWDTT, CSQTT, olcRTC, OpenFlux, TrustTunnel, AmneziaWG) are all first-class citizens: each link is handed to the core that implements it best instead of being squeezed into one runtime.

Share links, sing-box JSON, Clash YAML and subscriptions all end up in the same server list, so you can mix providers freely.

> [!NOTE]
> Thujia is a personal client, not a hosted VPN service. You bring your own server or subscription.

## Contents

- [Why Thujia](#why-thujia)
- [Quick start](#quick-start)
- [Supported protocols and cores](#supported-protocols-and-cores)
- [Import formats](#import-formats)
- [Platform notes](#platform-notes)
- [Build from source](#build-from-source)
  - [Toolchain](#toolchain)
  - [Android](#android)
  - [Windows](#windows)
  - [Linux](#linux)
  - [iOS and macOS](#ios-and-macos)
- [Pinned versions](#pinned-versions)
- [CI and releases](#ci-and-releases)
- [Configuration notes](#configuration-notes)
- [Project layout](#project-layout)
- [Troubleshooting](#troubleshooting)
- [Contributing](#contributing)
- [Out of scope](#out-of-scope)

## Why Thujia

- **Protocol coverage without compromises.** Xray handles what Xray does best, sing-box covers its native protocols, and isolated sidecars take care of the long tail. Nothing is forced through a single core.
- **One import pipeline.** Share links, plain/base64 subscriptions, sing-box JSON and Clash YAML are parsed by the same code and validated against the real cores in CI.
- **Five platforms, real TUN.** Android `VpnService`, Windows Wintun, Linux TUN, and Packet Tunnel extensions on iOS/macOS.
- **Reproducible builds.** Every core is pinned in [`.github/versions.env`](.github/versions.env), downloaded assets are SHA-256 verified, and the extended sing-box fork is pinned by exact commit with no patches applied.
- **Escape hatches included.** Mihomo can be forced manually, Xray 26 edge cases are routed to a core that accepts them, and exotic cores are isolated from the UI where the platform allows it.

## Quick start

1. Grab the build for your platform from the [latest release](https://github.com/Ethosa/thujia/releases) (or build it yourself — see [Build from source](#build-from-source)).
2. Install it and open the app.
3. Add a subscription URL, paste a share link, or scan a QR code (Android) on the empty home screen.
4. Pick a server, press **Connect**, and allow the VPN permission prompt.

| Platform | What to download | First run |
|----------|------------------|-----------|
| Android | `thujia-<ver>-arm64-v8a.apk`, `-armeabi-v7a.apk` or `-universal.apk` | Allow install from unknown sources; accept the `VpnService` prompt |
| Windows | `thujia-<ver>-windows-x64-setup.exe` or the portable `-windows-x64.zip` | Approve UAC — Wintun needs administrator rights |
| Linux | `.deb`, `.pkg.tar.zst`, `.AppImage` or the portable bundle | `.deb` / `.pkg` set `cap_net_admin,cap_net_raw` on `sing-box` automatically; AppImage and portable need root or `setcap` |
| iOS | `.ipa` (requires your own signing if the release is unsigned) | Allow the Packet Tunnel VPN profile |
| macOS | `*-macos.zip` | Allow the Packet Tunnel VPN profile |

## Supported protocols and cores

**Auto** is the default: Thujia inspects the link and picks the core itself. Mihomo can also be selected manually for the protocols it supports.

| Protocol / link | Android (Auto) | Windows / Linux | iOS / macOS |
|-----------------|----------------|-----------------|-------------|
| VLESS, VMess, Trojan, Shadowsocks | Xray + hev SOCKS | Xray + sing-box TUN→SOCKS | sing-box Packet Tunnel |
| SOCKS5, HTTP CONNECT | sing-box libbox | sing-box TUN | sing-box Packet Tunnel |
| Naive, Hysteria2, WireGuard | sing-box libbox | sing-box TUN | sing-box Packet Tunnel |
| Forced Mihomo (same protocols + HY2/TUIC/WG/AnyTLS, not Naive) | `:mihomo` + hev SOCKS | `mihomo` + sing-box TUN→SOCKS | appex stub until the xcframework is linked |
| TrustTunnel (`tt://`) | sing-box-extended native | sing-box-extended native | not bundled |
| AmneziaWG | isolated `:awg` | sing-box WireGuard (Amnezia junk dropped unless `amneziawg-go` sits next to the app) | appex stub until the xcframework is linked |
| olcRTC | isolated `:olcrtc` | `olcrtc` SOCKS + sing-box TUN | appex stub until the xcframework is linked |
| Mieru, qWDTT | isolated sidecars (experimental) | `mieru` / `qwdtt` SOCKS + sing-box TUN | appex stub until the xcframework is linked |
| CSQTT (`csqtt://`) | isolated `:csqtt` (experimental, PolyForm NC) | `csqtt` SOCKS `:10815` + sing-box TUN | appex stub until the xcframework is linked |
| OpenFlux (`openflux://v1/`) | isolated `:openflux` (experimental, GPL-3.0) | `openflux` SOCKS `:10816` + sing-box TUN | appex stub until the xcframework is linked |
| Panel `tun` / `tunnel` inbound | blocked — a server inbound, not a client link | blocked | blocked |

Notes:

- SOCKS5 and HTTP CONNECT profiles can also use the bundled Mihomo sidecar when Mihomo is selected manually.
- SOCKS5 UDP relay is opt-in for share links (`?udp=1`) and follows the `udp` field in Clash subscriptions.
- CSQTT and OpenFlux carry their upstream licenses (PolyForm NC and GPL-3.0 respectively); review them before redistributing.

## Import formats

### Share links

| Kind | Schemes |
|------|---------|
| Classic | `vless://`, `vmess://`, `trojan://`, `ss://` |
| sing-box natives | `hysteria2://` / `hy2://`, `naive+https://`, `naive+quic://`, `wireguard://` / `wg://`, `anytls://`, `tuic://` |
| Proxies | `socks5://`, `socks5h://` (default port 1080, UDP with `?udp=1`), `http://` / `https://` (`?proxy=1` for an open proxy) |
| Exotic | `mieru://` / `mierus://`, `awg://` / `amneziawg://`, `tt://`, `olcrtc://`, `csqtt://`, `qwdtt://` / `wdtt://`, `openflux://v1/` |

### Subscriptions

- Plain text or base64-encoded share-link lists.
- sing-box JSON outbounds — SOCKS5 and HTTP CONNECT included.
- Clash YAML proxies — SOCKS5 and HTTP CONNECT included.

## Platform notes

**Android.** The app is a thin Flutter UI on top of a local SOCKS listener. Most cores run in their own process (`:xray`, `:mihomo`, `:awg`, `:olcrtc`, `:qwdtt`, `:csqtt`, `:openflux`), so a core crash does not take the whole app down. TrustTunnel is handled natively by the embedded sing-box-extended build. TUN traffic is captured by `VpnService` and forwarded through that listener.

**Windows.** TUN is system-wide and needs Wintun, which requires an elevated runner. The portable folder contains every sidecar plus `wintun.dll`, `libcronet.dll` and Xray geodata.

**Linux.** `.deb` and Arch packages run `setcap cap_net_admin,cap_net_raw+eip` on `sing-box`. The AppImage has a read-only squashfs, so TUN without root requires extracting it and applying `setcap` manually.

**iOS / macOS.** One Packet Tunnel appex per core keeps the same process-isolation model. Today only sing-box is wired to Libbox; the other extensions compile and report unavailable until their xcframework is linked.

> [!NOTE]
> APKs intentionally do **not** embed `geoip.dat` / `geosite.dat` (~90 MB). sing-box Russia routing uses small bundled `.srs` files. For Xray Russia / Iran / China, download the `.dat` files once in **Settings → GeoData** while on Wi-Fi.

## Build from source

### Toolchain

| Tool | Pinned version | Used for |
|------|----------------|----------|
| Flutter | 3.44.1 | Android, Windows, Linux, iOS, macOS |
| Go | 1.26.11 | sing-box / mihomo and all Go sidecars. **Go 1.27.2+ breaks `tfo-go`** — stay on the 1.26 line |
| JDK | 17 | Gradle / Android builds |
| Android SDK + NDK | NDK 28.2.13676358 (r28c) | Flutter 3.44's `flutter.ndkVersion` |
| Rust / Cargo | 1.97.1 | CSQTT |
| gomobile | v0.1.12 | `Libbox.xcframework` for Apple |
| Visual Studio | 2019 / 2022 | **Desktop development with C++** and **C++ CMake tools** for the Windows runner |
| Xcode | 16+ | iOS and macOS builds |

Exact pins, SHA-256 hashes and CI tool versions live in [`.github/versions.env`](.github/versions.env). That file is the single source of truth; nothing else should hard-code a core version.

### Android

Create a release keystore once per machine (optional — without it the APK is signed with the debug key):

```powershell
.\scripts\create-release-keystore.bat
```

The `.bat` starts PowerShell with `Bypass` for this file only, so a restricted script policy will not block it. It writes `app/android/thujia-release.jks` and `app/android/key.properties` (both gitignored). Keep `key.properties` if you want to install future builds over the same APK.

Build APKs:

```bash
bash scripts/build-apk.sh              # arm64-v8a (default)
bash scripts/build-apk.sh arm          # armeabi-v7a
bash scripts/build-apk.sh x64          # x86_64
bash scripts/build-apk.sh universal    # arm + arm64 + x64
bash scripts/build-apk.sh splits       # arm64 + arm
bash scripts/build-apk.sh all          # arm64 + arm + universal
```

```powershell
.\scripts\build-apk.ps1              # arm64-v8a (default)
.\scripts\build-apk.ps1 arm
.\scripts\build-apk.ps1 x64
.\scripts\build-apk.ps1 universal
.\scripts\build-apk.ps1 splits       # arm64 + arm
.\scripts\build-apk.ps1 all          # arm64 + arm + x64 + universal
```

Output: `dist/<version>/thujia-<version>-<abi>.apk`.

Fetch the Mihomo Android binary if `jniLibs/*/libmihomo.so` is missing:

```powershell
.\scripts\fetch-mihomo.ps1
```

```bash
bash scripts/fetch-mihomo.sh
```

Mieru, qWDTT and the isolated olcRTC runtime are rebuilt from their pinned sources in CI. Locally, run `scripts/build-android-sidecars.ps1` and `core/scripts/build_libbox.ps1` before packaging a refreshed APK.

Rebuild libbox only when you change `core/sing-box` — the prebuilt AAR lives at `app/android/app/libs/libbox.aar`.

### Windows

The build needs an elevated Flutter runner so Wintun can create the TUN adapter.

```powershell
.\scripts\build-windows.ps1
```

Output:

- `dist/<version>/thujia-<version>-windows-x64/` — portable folder (`thujia.exe`, every core sidecar, `wintun.dll`, `libcronet.dll`, Xray geodata). Copy it anywhere and run.
- `dist/<version>/thujia-<version>-windows-x64-setup.exe` — single-file installer (default `Program Files\Thujia`, changeable in the wizard; Start Menu entry; Add/Remove Programs). If `ISCC.exe` is not installed, the Inno Setup compiler is fetched as a NuGet zip into `%LOCALAPPDATA%\ThujiaBuild\InnoSetup` on first pack.

Useful flags:

```powershell
.\scripts\build-windows.ps1 -SkipInstaller   # portable folder only
.\scripts\pack-windows.ps1                   # re-pack an existing folder without rebuilding
```

For day-to-day development, run from `app/`:

```powershell
flutter run -d windows
```

Place `sing-box.exe` and `wintun.dll` in `app/windows/bin/` first.

### Linux

Run on Linux or **Ubuntu WSL** (not the `docker-desktop` distro) with a **Linux** Flutter SDK, Go, `clang`, `cmake`, `ninja`, `libgtk-3-dev`, `dpkg-dev`, `zstd` and `squashfs-tools`.

```bash
sudo apt-get install -y clang cmake ninja-build pkg-config libgtk-3-dev liblzma-dev golang-go dpkg-dev zstd squashfs-tools
```

From Windows (via WSL):

```powershell
.\scripts\build-linux.ps1
```

On Linux:

```bash
bash scripts/build-linux.sh
```

Output:

- `dist/<version>/thujia-<version>-linux-amd64/` — portable bundle (mihomo **compatible** build, `GOAMD64=v1`)
- `dist/<version>/thujia-<version>-linux-amd64.deb` — Ubuntu / Debian
- `dist/<version>/thujia-<version>-linux-amd64.pkg.tar.zst` — Arch (ships the default linux-amd64 mihomo when `mihomo-arch` is present)
- `dist/<version>/thujia-<version>-linux-amd64.AppImage` — chmod +x and run; needs GTK 3 on the host

Install:

```bash
sudo dpkg -i thujia-<version>-linux-amd64.deb
sudo pacman -U thujia-<version>-linux-amd64.pkg.tar.zst
chmod +x thujia-<version>-linux-amd64.AppImage && ./thujia-<version>-linux-amd64.AppImage
```

TUN without root still needs `setcap` on `sing-box`. The `.deb` and `.pkg` install scripts do this for you; the AppImage cannot, so extract it and apply `setcap` manually (or run as root).

### iOS and macOS

You need a Mac with Xcode 16+, Flutter, Go and gomobile. A working TUN also needs `Libbox.xcframework` built from `core/sing-box`.

```bash
bash scripts/ci/fetch-sing-box.sh
bash scripts/build-apple.sh          # IPA + macOS .app zip
bash scripts/build-apple.sh ios
bash scripts/build-apple.sh macos
```

Packet Tunnel appexes (one Go runtime each, mirroring the Android process model):

```text
com.vpnmastery.vpn_mastery.tunnel.{singbox,xray,mihomo,awg,trusttunnel,olcrtc,mieru,qwdtt,csqtt}
```

Only **sing-box** is wired to Libbox today. The other extensions compile but report unavailable until their xcframework is linked.

Apple Developer setup:

- App ID: `com.vpnmastery.vpn_mastery`
- App Group: `group.com.vpnmastery.vpn_mastery`
- Network Extension / Packet Tunnel enabled on the app and every appex

Without signing secrets the build produces an unsigned `.app` and an unsigned IPA zip.

## Pinned versions

Bundled core matrix (pins checked against upstream on 2026-12-03):

| Component | Version | Notes |
|-----------|---------|-------|
| sing-box | `extended-ec8956a` | `shtorm-7/sing-box-extended` fork; native TrustTunnel, Mieru and bind-interface. The old SagerNet patches are not applied. |
| Xray-core / AndroidLibXrayLite | `v26.11.9` | Desktop and Android |
| Mihomo | `v1.19.34` | Optional sidecar, forced manually |
| Mieru | `v3.39.0` | Vendored sidecar |
| qWDTT | `v1.4.5` | Vendored sidecar |
| olcRTC | `f3ad8fb` | Pinned commit; later commits only touch docs |
| OpenFlux | `v0.17.1` | GPL-3.0, fetched at build time |
| CSQTT | `2.1.9` | 2.5.0 changed the wire protocol and no longer talks to 2.1.x servers; upstream support has ended |
| AmneziaWG Go | `v3.1.20261116` | Windows module `v3.1.20260814`, Android Maven adapter `2.3.7` |

Other build pins: Wintun `0.14.1`, AppImage runtime `20251108`, gomobile `v0.1.12`.

Every downloaded asset is checked against its SHA-256 pin before use. Android/Dart version labels are generated from the same file by `py scripts/gen-core-versions.py` (CI runs it with `--check`).

## CI and releases

### Continuous integration

[`ci.yml`](.github/workflows/ci.yml) runs on every push to `main` / `core-*` and on pull requests:

- **Analyze and test** — version-label check, `flutter analyze lib test --no-fatal-infos`, `flutter test`.
- **Generated configs vs real cores** — builds the patched sing-box, fetches pinned Xray and Mihomo, then runs [`config_validation_test.dart`](app/test/config_validation_test.dart). It generates a config for every fixture link and feeds it to the real binaries: `sing-box check`, `xray run -test`, `mihomo -t`. Naive is skipped in CI because it needs `libcronet`.
- **Android Kotlin compile** — fetches libbox + libXray AARs and runs `:app:compileDebugKotlin`.

Run the config validation locally with your own subscription (never commit it), from `app/`:

```bash
SINGBOX_BIN=… XRAY_BIN=… MIHOMO_BIN=… SUB_FILE=sub.txt \
  flutter test test/config_validation_test.dart
```

### Build and release pipeline

[`release.yml`](.github/workflows/release.yml) runs on every push to `main`, on `v*` tags, and on manual dispatch (`platforms`: all / android / linux / windows / apple).

| Job | Runner | Artifacts |
|-----|--------|-----------|
| Android | `ubuntu-24.04` | `arm64-v8a.apk`, `armeabi-v7a.apk`; universal APK on release builds |
| Linux | `ubuntu-24.04` | `.deb`, `.AppImage`, `.pkg.tar.zst`, portable `.zip` |
| Windows | `windows-2022` | portable `.zip`, `-setup.exe` |
| Apple | `macos-15` | `.ipa` (unsigned zip without certs), `*-macos.zip` — tags/manual only |

Artifacts are kept on the workflow run for 30 days (Actions → run → Artifacts).

A GitHub Release is published when a commit **subject** contains `[release]` (the commit body is ignored), when a `v*` tag is pushed, or when a manual run has "publish release" enabled. The release body is generated from the commits since the previous `v*` tag, and the same build assets are uploaded together with `SHA256SUMS.txt`. Bump `version:` in [`app/pubspec.yaml`](app/pubspec.yaml) before a stable release; if the tag already exists, the workflow publishes a unique prerelease (`v<version>-<sha>`) instead of moving the old tag. Apple builds are never part of automatic `main` artifacts.

### OTA updates

Settings → About checks the latest stable release of
[`Ethosa/thujia`](https://github.com/Ethosa/thujia/releases), picks the asset
for the current platform/ABI, shows the release notes, downloads it, verifies
`SHA256SUMS.txt`, and hands it to the platform installer. Android launches the
APK installer; Windows launches the setup; Linux replaces the running AppImage
or opens the downloaded package.

Android only accepts an update signed with the same key as the installed app.
Configure the `ANDROID_KEYSTORE_*` secrets for production releases. CI also
caches the debug keystore as a fallback so consecutive debug builds remain
upgradeable, but it is not a production signing identity.

### Secrets (optional)

Without these, Android builds use the debug keystore and Apple builds stay unsigned.

**Android**

- `ANDROID_KEYSTORE_BASE64` — `thujia-release.jks` as base64
- `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_PASSWORD`, `ANDROID_KEY_ALIAS`

**Apple**

- `APPLE_CERTIFICATE_P12_BASE64`, `APPLE_CERTIFICATE_PASSWORD`
- `APPLE_PROVISION_APP` and `APPLE_PROVISION_TUNNEL_*` — one mobileprovision per appex, base64
- Optional notarization later: App Store Connect API key (`APPLE_API_KEY`, issuer, key id); not used by this workflow yet

## Configuration notes

- **sing-box outbounds are whitelisted.** Fields are emitted per outbound type in [`singbox_outbound.dart`](app/lib/features/vpn/singbox_outbound.dart). sing-box rejects unknown JSON fields, so share-link extras never reach the core.
- **Xray 26 rules.** `allowInsecure` is gone: `pcs=` (`pinnedPeerCertSha256`) and `vcn=` pass through, but an insecure link without a pin is routed to sing-box or mihomo. VLESS without TLS/REALITY/encryption and Trojan without TLS are refused by Xray unless the server is a private IP, so those links go to sing-box. There are no `http`/`h2`/`quic` transports and no DoT DNS (`https://` is used).
- **REALITY keys.** `pqv=` in 3x-ui links is the REALITY ML-DSA-65 key (`mldsa65Verify`), not VLESS Encryption.
- **CSQTT is pinned on purpose.** Stay on 2.1.9; 2.5.0 changed the wire protocol and no longer talks to 2.1.x servers.

## Project layout

```text
vpn_mastery/
├─ app/                     Flutter client (android, ios, macos, windows, linux)
│  ├─ lib/features/         dashboard, home, subscriptions, VPN, settings, desktop
│  ├─ assets/geodata/       bundled .srs rulesets + manifest
│  └─ test/                 unit tests + config validation against real cores
├─ core/
│  ├─ sing-box/             sing-box-extended checkout (fetched by build scripts)
│  ├─ patches/              legacy SagerNet patches, not applied to the extended fork
│  └─ scripts/              libbox helpers
├─ third_party/             vendored sidecars (mieru, qwdtt, csqtt)
├─ scripts/                 build, packaging, sidecar and CI helpers
├─ installer/               Inno Setup template
├─ docs/METHODS_TRIED.md    protocol research and field notes
└─ .github/versions.env     single source of truth for every pinned version
```

## Troubleshooting

| Problem | Fix |
|---------|-----|
| TUN adapter fails to start on Windows | Run elevated and approve UAC; make sure `wintun.dll` ships next to `thujia.exe` |
| Linux connects but traffic does not flow | Apply `setcap cap_net_admin,cap_net_raw+eip` to `sing-box`, or run the AppImage / portable bundle as root |
| A node works in another client but not here | Xray 26 refuses VLESS without TLS/REALITY/encryption and Trojan without TLS on public IPs; insecure links without pins are sent to sing-box/mihomo |
| Xray Russia / Iran / China routing is missing | Download `geoip.dat` / `geosite.dat` in **Settings → GeoData** |
| CSQTT server is unreachable | The server must speak 2.1.x; 2.5.0 changed the wire protocol |
| Apple build: only sing-box connects | The other appexes are stubs until their `Libbox.xcframework` is linked |
| Local build breaks after a Go upgrade | Use Go 1.26.11; 1.27.2+ breaks `tfo-go` in sing-box/mihomo |

## Contributing

Issues and PRs are welcome. Please keep `flutter analyze` and `flutter test` green, and update [`.github/versions.env`](.github/versions.env) whenever you bump a core.

## Out of scope

Play Store listing, accounts, a hosted VPN fleet.
