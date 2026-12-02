# Thujia

Попытка сделать кроссплатформенный мультипротокольный VPN клиент, который будет поддерживать все протоколы, которые есть lucx-ui из коробки. Поддерживаются как уже стандартные протоколы (VLESS/VMess/Trojan/Hysteria2, SOCKS5 и HTTP CONNECT), так и другие (Mieru, Naive, qWDTT, CSQTT, olcRTC, OpenFlux). SOCKS5-ссылки `socks5://` и `socks5h://` импортируются напрямую (порт по умолчанию 1080); UDP включается параметром `?udp=1`. HTTP CONNECT можно импортировать ссылкой `http://user:pass@host:port` или `https://user:pass@host:port`; открытый прокси требует `?proxy=1`. SOCKS5 и HTTP CONNECT также импортируются из sing-box JSON и Clash YAML.

---

## What it connects

| Protocol | Android (Auto) | Windows / Linux | iOS / macOS |
|----------|----------------|-----------------|-------------|
| VLESS, VMess, Trojan, Shadowsocks | Xray + hev SOCKS | Xray + sing-box TUN→SOCKS | sing-box Packet Tunnel |
| SOCKS5, HTTP CONNECT | sing-box libbox | sing-box TUN | sing-box Packet Tunnel |
| Naive, Hysteria2, WireGuard | sing-box libbox | sing-box TUN | sing-box Packet Tunnel |
| Forced Mihomo (same protocols + HY2/TUIC/WG/AnyTLS, not Naive) | `:mihomo` + hev SOCKS | `mihomo` + sing-box TUN→SOCKS | appex stub until xcframework |
| TrustTunnel (`tt://`) | native `:tt` | bundled `trusttunnel` sidecar | not bundled |
| AWG | isolated `:awg` | sing-box WireGuard (Amnezia junk dropped unless `amneziawg-go` is next to the app) | appex stub until xcframework |
| olcRTC | isolated `:olcrtc` | `olcrtc` SOCKS + sing-box TUN | appex stub until xcframework |
| mieru, qWDTT | isolated sidecars (experimental) | `mieru` / `qwdtt` SOCKS + sing-box TUN | appex stub until xcframework |
| CSQTT (`csqtt://`) | isolated `:csqtt` (experimental, PolyForm NC) | `csqtt` SOCKS `:10815` + sing-box TUN | appex stub until xcframework |
| OpenFlux (`openflux://v1/`) | isolated `:openflux` (experimental, GPL-3.0) | `openflux` SOCKS `:10816` + sing-box TUN | appex stub until xcframework |
| Panel `tun` / `tunnel` | blocked (server inbound, not a client link) | blocked | blocked |

SOCKS5 and HTTP CONNECT profiles can also use the bundled Mihomo sidecar when Mihomo is selected manually. SOCKS5 UDP relay is opt-in for share links (`?udp=1`) and follows the `udp` field in Clash subscriptions.

## Requirements (Windows)

- Flutter 3.44+ (`flutter doctor` green for Android; Visual Studio **2019/2022** with the **Desktop development with C++** workload **and C++ CMake tools** for the Windows app)
- Linux desktop: Flutter Linux GTK toolchain (`clang`, `cmake`, `ninja`, `libgtk-3-dev`) plus Go (see below)
- Android SDK + NDK **28.2.13676358** (r28c; the version Flutter 3.44 selects — `NDK_VERSION` in `versions.env`)
- JDK 17 or 21
- Go **1.26.x** (`GO_VERSION` in `versions.env`; Go 1.27.2+ breaks tfo-go in sing-box/mihomo)
- Git for Windows (the build scripts run `scripts/ci/fetch-sing-box.sh` through its bash), Rust/cargo for CSQTT

## Release signing (sideload)

Once per machine:

```powershell
.\scripts\create-release-keystore.bat
```

(Windows may block `.ps1` if script execution is disabled. The `.bat` starts PowerShell with Bypass for this file only.)

This writes `app/android/thujia-release.jks` and `app/android/key.properties` (gitignored). Keep `key.properties` if you will install updates over the same APK.

Without a keystore, `flutter build apk --release` still builds but signs with the debug key.

## Build APK

```bash
bash scripts/build-apk.sh              # arm64
bash scripts/build-apk.sh arm
bash scripts/build-apk.sh universal
bash scripts/build-apk.sh splits       # arm64 + arm (no universal)
bash scripts/build-apk.sh all          # arm64 + arm + universal
```

```powershell
.\scripts\build-apk.ps1              # arm64
.\scripts\build-apk.ps1 arm
.\scripts\build-apk.ps1 universal
```

Output: `dist/<version>/thujia-<version>-<abi>.apk`

The APK does **not** embed `geoip.dat` / `geosite.dat` (~90 MB). sing-box Russia routing uses small bundled `.srs` files. For Xray Russia / Iran / China, download the `.dat` files once in **Settings → GeoData** (Wi-Fi).

Mihomo Android binary (`jniLibs/*/libmihomo.so`) is fetched with:

```powershell
.\scripts\fetch-mihomo.ps1
```

Mieru/qWDTT and the isolated olcRTC runtime are rebuilt from their pinned
sources in CI. Locally, use `scripts/build-android-sidecars.ps1` and
`core/scripts/build_libbox.ps1` before packaging a refreshed APK.

Rebuild libbox only if you change `core/sing-box`:

```powershell
# See core/scripts/build_libbox.ps1 — prebuilt AAR is at
# app/android/app/libs/libbox.aar
```

## Build Windows

Needs an elevated Flutter runner (UAC) so Wintun can create the TUN adapter.

```powershell
.\scripts\build-windows.ps1
```

Output (two artifacts; portable is unchanged):

- `dist/<version>/thujia-<version>-windows-x64/` — portable folder (`thujia.exe`, all core sidecars, `wintun.dll`, `libcronet.dll`, and Xray geodata). Copy and run.
- `dist/<version>/thujia-<version>-windows-x64-setup.exe` — single-file installer (default `Program Files\Thujia`, folder can be changed in the wizard; Start Menu; Add/Remove Programs). The Inno Setup compiler is fetched as a NuGet zip into `%LOCALAPPDATA%\ThujiaBuild\InnoSetup` on first pack if `ISCC.exe` is not already on the machine.

Portable only: `.\scripts\build-windows.ps1 -SkipInstaller`. Re-pack an existing folder without rebuilding: `.\scripts\pack-windows.ps1`.

Or from `app/`: `flutter run -d windows` (place `sing-box.exe` and `wintun.dll` in `app/windows/bin/` first).

## Build Linux

Needs Linux or **Ubuntu WSL** (not the `docker-desktop` distro) with a **Linux** Flutter SDK, Go, `clang`, `cmake`, `ninja`, `libgtk-3-dev`, `dpkg-dev`, `zstd`, and `squashfs-tools` (AppImage). Packaged `.deb` / Arch `.pkg` run `setcap cap_net_admin,cap_net_raw+eip` on `sing-box` so TUN works without running the UI as root.

```bash
sudo apt-get install -y clang cmake ninja-build pkg-config libgtk-3-dev liblzma-dev golang-go dpkg-dev zstd squashfs-tools
```

```powershell
.\scripts\build-linux.ps1
```

```bash
bash scripts/build-linux.sh
```

Output:

- `dist/<version>/thujia-<version>-linux-amd64/` (portable bundle; mihomo **compatible** / GOAMD64=v1)
- `dist/<version>/thujia-<version>-linux-amd64.deb` (Ubuntu/Debian)
- `dist/<version>/thujia-<version>-linux-amd64.pkg.tar.zst` (Arch; ships default linux-amd64 mihomo when `mihomo-arch` is present)
- `dist/<version>/thujia-<version>-linux-amd64.AppImage` (chmod +x and run; needs GTK 3 on the host)

Install: `sudo dpkg -i …deb` or `sudo pacman -U …pkg.tar.zst`. AppImage: `chmod +x …AppImage && ./…AppImage`. TUN without root still needs `setcap` on `sing-box` (`.deb`/`.pkg` do this in the install script; AppImage squashfs is read-only, so extract or run as root).

## Build iOS / macOS

Needs a Mac with Xcode 16+, Flutter, Go, and (for a working TUN) gomobile `Libbox.xcframework` from `core/sing-box`.

```bash
bash scripts/ci/fetch-sing-box.sh
bash scripts/build-apple.sh          # IPA + macOS .app zip
bash scripts/build-apple.sh ios
bash scripts/build-apple.sh macos
```

Packet Tunnel appex (one Go runtime each, same idea as Android `:xray` processes): `com.vpnmastery.vpn_mastery.tunnel.{singbox,xray,mihomo,awg,trusttunnel,olcrtc,mieru,qwdtt,csqtt}`. Today only **sing-box** is wired to Libbox; other cores compile as extensions and report unavailable until their xcframework is linked.

Apple Developer: App ID `com.vpnmastery.vpn_mastery`, App Group `group.com.vpnmastery.vpn_mastery`, Network Extension / Packet Tunnel on the app and every appex.

## GitHub Actions

Workflow [`.github/workflows/release.yml`](.github/workflows/release.yml) runs on **manual dispatch** (`platforms`: all / android / linux / windows / apple) and on tags `v*`. Artifacts stay 30 days.

| Job | Runner | Artifacts |
|-----|--------|-----------|
| Android | `ubuntu-24.04` | `thujia-<ver>-arm64-v8a.apk`, `armeabi-v7a.apk`, `universal.apk` |
| Linux | `ubuntu-24.04` | `.deb`, `.AppImage`, portable `.zip` (Arch `.pkg.tar.zst` if built) |
| Windows | `windows-2022` | portable `.zip`, `-setup.exe` |
| Apple | `macos-15` | `.ipa` (unsigned zip if no certs), `*-macos.zip` |

Pinned versions live only in [`.github/versions.env`](.github/versions.env).
Build scripts clone sing-box at the pinned tag (the SHA it must resolve to is
checked) and apply every patch in [`core/patches/`](core/patches) with
`git apply`; any rejected hunk fails the build. Android/Dart version labels
are generated from the same file: `py scripts/gen-core-versions.py`
(`--check` in CI).

Bundled core matrix (checked 2026-11-18):
- sing-box `v1.14.4` with the Thujia XHTTP patch and the REALITY
  X25519MLKEM768 fix (current Xray REALITY servers reject ClientHellos
  without it);
- Xray desktop and AndroidLibXrayLite `v26.11.9`;
- Mihomo `v1.19.34`;
- TrustTunnel desktop `v1.1.12`; Android `v1.0.1.3731-release` is the
  newest publicly downloadable Android artifact (newer AARs require
  authenticated GitHub Packages access);
- Mieru `v3.39.0`, qWDTT `v1.4.5`, olcRTC `f3ad8fb…`, OpenFlux `v0.17.1`;
- CSQTT `2.1.9` (2.5.0 changed the wire protocol and no longer talks to
  2.1.x servers; upstream support has ended);
- AmneziaWG Go `v3.1.20261116`, Windows module `v3.1.20260814`,
  Android Maven adapter `2.3.7`.

Downloaded release assets are checked against SHA-256 pins before use.

### CI and config validation

[`ci.yml`](.github/workflows/ci.yml) runs on every push/PR: version-label
check, `flutter analyze`, `flutter test`, the patched sing-box XHTTP tests,
an Android Kotlin compile, and
[`config_validation_test.dart`](app/test/config_validation_test.dart), which
builds a config for every fixture link and feeds it to the real pinned cores
(`sing-box check`, `xray run -test`, `mihomo -t`). Run it locally with a
subscription of your own (never committed):

```
SINGBOX_BIN=… XRAY_BIN=… MIHOMO_BIN=… SUB_FILE=sub.txt   flutter test test/config_validation_test.dart
```

sing-box outbounds are emitted from a per-type field whitelist
([`singbox_outbound.dart`](app/lib/features/vpn/singbox_outbound.dart)):
sing-box rejects unknown JSON fields, so share-link extras never reach it.

Xray 26 notes the builders and core router follow:
- `allowInsecure` is gone. `pcs=` (`pinnedPeerCertSha256`) / `vcn=` are
  passed through; an insecure link without a pin is routed to sing-box or
  mihomo instead of Xray.
- VLESS without TLS/REALITY/encryption and Trojan without TLS are refused
  by Xray unless the server is a private IP; such links go to sing-box.
- No `http`/`h2`/`quic` transports and no DoT DNS (`https://` is used).
- `pqv=` in 3x-ui links is the REALITY ML-DSA-65 key (`mldsa65Verify`),
  not VLESS Encryption.

### Secrets (optional)

Without them, Android uses the debug keystore and Apple produces unsigned artifacts.

**Android**

- `ANDROID_KEYSTORE_BASE64` — `thujia-release.jks` as base64
- `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_PASSWORD`, `ANDROID_KEY_ALIAS`

**Apple**

- `APPLE_CERTIFICATE_P12_BASE64`, `APPLE_CERTIFICATE_PASSWORD`
- `APPLE_PROVISION_APP` and `APPLE_PROVISION_TUNNEL_*` (one mobileprovision per appex, base64)
- Optional notarization later: App Store Connect API key (`APPLE_API_KEY`, issuer, key id) — not used by this workflow yet

## CI and releases

Every push to `main` builds the Windows portable + Inno Setup installer, the
Linux `.deb` / AppImage / pacman package / portable zip, and the Android
`arm64-v8a` and `armeabi-v7a` APKs. Release builds also add the universal APK,
so the always-on artifacts stay smaller. The files are attached to the workflow
run (Actions → the run → Artifacts) for 30 days.

Include `[release]` in the commit message, push a `v*` tag, or run the workflow
manually with “publish release” enabled to create a GitHub Release. The release
body is generated from the commits since the previous `v*` tag and the same
build assets are uploaded. Bump `version:` in `app/pubspec.yaml` before a
stable release; if the version tag already exists, the workflow publishes a
unique prerelease (`v<version>-<sha>`) instead of moving the old tag.

Apple builds are kept for tags/manual runs and are not part of the automatic
main-branch artifacts.

## Usage

1. Open the app
2. Paste a subscription URL (or scan QR on Android) on the empty home screen
3. Pick a server → **Connect**
4. Android: accept the VPN permission prompt. iOS/macOS: allow the Packet Tunnel VPN profile. Windows: approve UAC; TUN is system-wide. Linux: `.deb` / Arch `.pkg` use `setcap` on `sing-box`; AppImage and the portable folder need `CAP_NET_ADMIN` or root.

## Project layout

```
vpn_mastery/
  app/                 Flutter client (android, ios, macos, windows, linux)
  core/patches/        Thujia diffs applied on top of the pinned sing-box tag
  core/scripts/        libbox helpers
  scripts/             APK, Windows, Linux, Apple, mihomo fetch, keystore, CI
  .github/workflows/   release.yml
  docs/METHODS_TRIED.md
  README.md
```

## Out of scope

Play Store listing, accounts, a hosted VPN fleet.
