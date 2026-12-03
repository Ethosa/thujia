import 'package:flutter/foundation.dart';
import 'package:vpn_mastery/platform/host.dart';
import 'package:vpn_mastery/features/subscription/csqtt_uri.dart';
import 'package:vpn_mastery/features/subscription/openflux_uri.dart';
import 'package:vpn_mastery/features/subscription/olcrtc_uri.dart';
import 'package:vpn_mastery/features/subscription/qwdtt_uri.dart';
import 'package:vpn_mastery/models/profile.dart';

/// Native / process engines that can own the TUN session.
enum VpnCoreId {
  /// sing-box libbox (current Android AAR).
  singbox,

  /// Xray via libXray (isolated :xray process) + hevtunnel → SOCKS.
  xray,

  /// AWG via isolated `:awg` process (native amneziawg-android).
  amneziaWg,

  /// TrustTunnel via isolated `:tt` process (libtrusttunnel_android).
  trusttunnel,

  /// olcRTC via isolated `:olcrtc` process (gomobile + hev SOCKS).
  olcrtc,

  /// Mieru: embedded `mieru` outbound in sing-box on mobile; desktop sidecar.
  mieru,

  /// qWDTT / WDTT client (GPL-3.0) in isolated `:qwdtt` + hev SOCKS.
  qwdtt,

  /// CSQTT client (PolyForm Noncommercial) in isolated `:csqtt`.
  csqtt,

  /// OpenFlux client (GPL-3.0) in isolated `:openflux`.
  openflux,

  /// Mihomo / Clash Meta SOCKS sidecar + hev (Android) or sing-box TUN (desktop).
  mihomo,

  /// Opens `tg://proxy` in Telegram — not a system VPN.
  telegram,
}

extension VpnCoreIdX on VpnCoreId {
  String get wireName => name;

  String get label => switch (this) {
    VpnCoreId.singbox => 'sing-box',
    VpnCoreId.xray => 'Xray',
    VpnCoreId.amneziaWg => 'AmneziaWG',
    VpnCoreId.trusttunnel => 'TrustTunnel',
    VpnCoreId.olcrtc => 'olcRTC',
    VpnCoreId.mieru => 'Mieru',
    VpnCoreId.qwdtt => 'qWDTT',
    VpnCoreId.csqtt => 'CSQTT',
    VpnCoreId.openflux => 'OpenFlux',
    VpnCoreId.mihomo => 'Mihomo',
    VpnCoreId.telegram => 'Telegram',
  };

  static bool get _isApple =>
      defaultTargetPlatform == TargetPlatform.iOS ||
      defaultTargetPlatform == TargetPlatform.macOS;

  /// Cores bundled in this build.
  ///
  /// Apple Packet Tunnel appex exist for every engine; only sing-box is
  /// linked to Libbox today. TrustTunnel has no iOS SDK in-tree.
  bool get isAvailable => switch (this) {
    VpnCoreId.singbox => true,
    VpnCoreId.telegram => true,
    VpnCoreId.trusttunnel => !_isApple,
    // Android Mieru is the embedded sing-box outbound, not a sidecar.
    VpnCoreId.mieru => isDesktopHost && !_isApple,
    VpnCoreId.xray ||
    VpnCoreId.mihomo ||
    VpnCoreId.amneziaWg ||
    VpnCoreId.olcrtc ||
    VpnCoreId.qwdtt ||
    VpnCoreId.csqtt ||
    VpnCoreId.openflux => !_isApple,
  };

  static VpnCoreId fromWire(String? raw) {
    for (final e in VpnCoreId.values) {
      if (e.name == raw) return e;
    }
    return VpnCoreId.singbox;
  }
}

/// User preference for which engine to use.
enum VpnCorePreference {
  /// Pick by protocol via [CoreRouter.resolve].
  auto,
  singbox,
  xray,
  mihomo,
}

extension VpnCorePreferenceX on VpnCorePreference {
  String get prefsValue => name;

  static VpnCorePreference fromPrefs(String? raw) {
    for (final e in VpnCorePreference.values) {
      if (e.name == raw) return e;
    }
    return VpnCorePreference.auto;
  }
}

class CoreResolveResult {
  const CoreResolveResult.ok(this.core) : errorKey = null;

  const CoreResolveResult.fail(this.errorKey) : core = null;

  final VpnCoreId? core;
  final String? errorKey;

  bool get isOk => core != null;
}

extension ProfileConnectX on Profile {
  /// Whether this profile can connect with the given core preference.
  bool canConnect({VpnCorePreference preference = VpnCorePreference.auto}) {
    return CoreRouter.resolve(this, preference: preference).isOk;
  }

  String? connectBlockKey({
    VpnCorePreference preference = VpnCorePreference.auto,
  }) {
    return CoreRouter.resolve(this, preference: preference).errorKey;
  }
}

/// Maps profiles → engine.
class CoreRouter {
  /// Protocols that sing-box libbox can connect today.
  static const supportedBySingbox = {
    ProxyProtocol.vless,
    ProxyProtocol.vmess,
    ProxyProtocol.trojan,
    ProxyProtocol.shadowsocks,
    ProxyProtocol.socks5,
    ProxyProtocol.httpProxy,
    ProxyProtocol.wireguard,
    ProxyProtocol.awg,
    ProxyProtocol.hysteria2,
    ProxyProtocol.naive,
    ProxyProtocol.anytls,
    ProxyProtocol.tuic,
    ProxyProtocol.mieru,
    ProxyProtocol.trusttunnel,
  };

  /// Protocols that Xray/libXray can connect today.
  static const supportedByXray = {
    ProxyProtocol.vless,
    ProxyProtocol.vmess,
    ProxyProtocol.trojan,
    ProxyProtocol.shadowsocks,
  };

  /// Protocols Clash Meta / mihomo can carry as a SOCKS sidecar.
  static const supportedByMihomo = {
    ProxyProtocol.vless,
    ProxyProtocol.vmess,
    ProxyProtocol.trojan,
    ProxyProtocol.shadowsocks,
    ProxyProtocol.socks5,
    ProxyProtocol.httpProxy,
    ProxyProtocol.wireguard,
    ProxyProtocol.hysteria2,
    ProxyProtocol.anytls,
    ProxyProtocol.tuic,
  };

  /// Auto: Xray+hev for protocols libXray can carry. No silent hop to
  /// sing-box on connect errors — the user picks Xray/sing-box/mihomo.
  /// sing-box for Naive/HY2/WG, and AWG on mobile. Desktop AWG → `:awg`.
  /// TrustTunnel → `:tt` (the native outbound is not in the pinned source).
  /// olcRTC → `:olcrtc`. Mieru → embedded in sing-box (desktop: `:mieru`).
  /// qWDTT → `:qwdtt`. CSQTT → `:csqtt`.
  /// OpenFlux → `:openflux`.
  /// MTProto → open Telegram. Panel tun/tunnel stay blocked.
  static VpnCoreId? autoCoreFor(Profile profile) {
    final protocol = profile.protocol;
    if (protocol == ProxyProtocol.panelInbound ||
        protocol == ProxyProtocol.unknown) {
      return null;
    }
    if (protocol == ProxyProtocol.awg) {
      return isDesktopHost ? VpnCoreId.amneziaWg : VpnCoreId.singbox;
    }
    if (protocol == ProxyProtocol.trusttunnel) {
      // The pinned sing-box source has no TrustTunnel outbound (only the
      // manually placed extended AAR does). Keep the bundled sidecar on every
      // platform until that outbound is reproducible in CI.
      return VpnCoreId.trusttunnel;
    }
    if (protocol == ProxyProtocol.olcrtc) return VpnCoreId.olcrtc;
    // Mieru is embedded in the Thujia sing-box fork on mobile. Desktop keeps
    // the isolated sidecar until its TUN hairpin path is verified.
    if (protocol == ProxyProtocol.mieru) {
      return isDesktopHost ? VpnCoreId.mieru : VpnCoreId.singbox;
    }
    if (protocol == ProxyProtocol.qwdtt) return VpnCoreId.qwdtt;
    if (protocol == ProxyProtocol.csqtt) return VpnCoreId.csqtt;
    if (protocol == ProxyProtocol.openflux) return VpnCoreId.openflux;
    if (supportedByXray.contains(protocol) &&
        VpnCoreId.xray.isAvailable &&
        xrayCarries(profile)) {
      return VpnCoreId.xray;
    }
    if (supportedBySingbox.contains(protocol)) return VpnCoreId.singbox;
    return null;
  }

  /// Xray 26 has no `quic` / `http` (h2) transport and no SIP003 plugins.
  /// Those profiles go to sing-box (or mihomo when the user picks it).
  static bool xrayCarries(Profile profile) {
    final ob = profile.outbound;
    final plugin = '${ob['plugin'] ?? ''}'.trim();
    if (profile.protocol == ProxyProtocol.shadowsocks && plugin.isNotEmpty) {
      return false;
    }
    final tr = ob['transport'];
    if (tr is Map) {
      final t = '${tr['type'] ?? ''}'.trim().toLowerCase();
      if (t == 'quic' || t == 'http' || t == 'h2') return false;
    }
    final tls = ob['tls'];
    // Xray 26 refuses plaintext VLESS (no TLS/REALITY, encryption=none) and
    // Trojan without TLS to public addresses; sing-box still carries them.
    final tlsOn = tls is Map && tls['enabled'] != false;
    final server = '${ob['server'] ?? profile.server}'.trim();
    if (!tlsOn &&
        !_isPrivateIp(server) &&
        ((profile.protocol == ProxyProtocol.vless &&
                !_hasVlessPqEncryption(profile)) ||
            profile.protocol == ProxyProtocol.trojan)) {
      return false;
    }
    // Xray 26 removed allowInsecure; without a pcs pin it cannot connect to
    // a self-signed server. sing-box still honours `insecure`.
    if (tls is Map &&
        tls['insecure'] == true &&
        tls['reality'] is! Map &&
        '${tls['pinned_peer_cert_sha256'] ?? ''}'.trim().isEmpty) {
      return false;
    }
    return true;
  }

  /// Other engine for Auto failover. Only VLESS/VMess/Trojan/SS (both cores).
  /// Skip sing-box when VLESS Encryption / PQ is set — sing-box cannot speak it.
  static VpnCoreId? alternateCore(Profile profile, VpnCoreId failed) {
    final protocol = profile.protocol;
    final both =
        supportedByXray.contains(protocol) &&
        supportedBySingbox.contains(protocol);
    if (!both) return null;
    if (protocol == ProxyProtocol.vless && _hasVlessPqEncryption(profile)) {
      return null;
    }
    if (!xrayCarries(profile)) return null;
    if (failed == VpnCoreId.xray && VpnCoreId.singbox.isAvailable) {
      return VpnCoreId.singbox;
    }
    if (failed == VpnCoreId.singbox && VpnCoreId.xray.isAvailable) {
      return VpnCoreId.xray;
    }
    return null;
  }

  static VpnCorePreference? preferenceForCore(VpnCoreId core) {
    return switch (core) {
      VpnCoreId.xray => VpnCorePreference.xray,
      VpnCoreId.singbox => VpnCorePreference.singbox,
      VpnCoreId.mihomo => VpnCorePreference.mihomo,
      _ => null,
    };
  }

  static CoreResolveResult resolve(
    Profile profile, {
    VpnCorePreference preference = VpnCorePreference.auto,
  }) {
    final protocol = profile.protocol;
    if (protocol == ProxyProtocol.unknown) {
      return const CoreResolveResult.fail('unsupportedProtocol');
    }
    if (protocol == ProxyProtocol.panelInbound) {
      return const CoreResolveResult.fail('panelInboundNotClient');
    }
    if ((protocol == ProxyProtocol.socks5 ||
            protocol == ProxyProtocol.httpProxy) &&
        !_hasBasicProxy(profile)) {
      return const CoreResolveResult.fail('coreNotReady');
    }
    if (protocol == ProxyProtocol.mieru && !_hasMieru(profile)) {
      return const CoreResolveResult.fail('coreNotReady');
    }
    if (protocol == ProxyProtocol.anytls && !_hasAnytls(profile)) {
      return const CoreResolveResult.fail('coreNotReady');
    }
    if (protocol == ProxyProtocol.qwdtt && !_hasQwdtt(profile)) {
      return const CoreResolveResult.fail('coreNotReady');
    }
    if (protocol == ProxyProtocol.csqtt && !_hasCsqtt(profile)) {
      return const CoreResolveResult.fail('coreNotReady');
    }
    if (protocol == ProxyProtocol.openflux && !_hasOpenflux(profile)) {
      return const CoreResolveResult.fail('coreNotReady');
    }
    if (protocol == ProxyProtocol.mtproto) {
      return const CoreResolveResult.fail('mtprotoTelegramOnly');
    }
    if (protocol == ProxyProtocol.awg && !_hasAwgConf(profile)) {
      return const CoreResolveResult.fail('coreNotReady');
    }
    if (protocol == ProxyProtocol.trusttunnel && !_hasTrustTunnel(profile)) {
      return const CoreResolveResult.fail('coreNotReady');
    }
    if (protocol == ProxyProtocol.olcrtc && !_hasOlcrtc(profile)) {
      return const CoreResolveResult.fail('coreNotReady');
    }

    switch (preference) {
      case VpnCorePreference.auto:
        final core = autoCoreFor(profile);
        if (core == null) {
          return const CoreResolveResult.fail('coreNotReady');
        }
        if (!core.isAvailable) {
          return const CoreResolveResult.fail('coreNotReady');
        }
        return CoreResolveResult.ok(core);

      case VpnCorePreference.singbox:
        final locked = _protocolLocked(protocol);
        if (locked != null) return locked;
        if (!supportedBySingbox.contains(protocol)) {
          return const CoreResolveResult.fail('coreProtocolMismatch');
        }
        // sing-box does not speak VLESS Encryption / PQ (encryption≠none).
        if (protocol == ProxyProtocol.vless && _hasVlessPqEncryption(profile)) {
          return const CoreResolveResult.fail('coreProtocolMismatch');
        }
        return const CoreResolveResult.ok(VpnCoreId.singbox);

      case VpnCorePreference.xray:
        final locked = _protocolLocked(protocol);
        if (locked != null) return locked;
        if (!supportedByXray.contains(protocol) || !xrayCarries(profile)) {
          return const CoreResolveResult.fail('coreProtocolMismatch');
        }
        return const CoreResolveResult.ok(VpnCoreId.xray);

      case VpnCorePreference.mihomo:
        final locked = _protocolLocked(protocol);
        if (locked != null) return locked;
        if (!supportedByMihomo.contains(protocol)) {
          return const CoreResolveResult.fail('coreProtocolMismatch');
        }
        return const CoreResolveResult.ok(VpnCoreId.mihomo);
    }
  }

  /// Engines that are protocol-specific even when the user forced sing-box/Xray/mihomo.
  static CoreResolveResult? _protocolLocked(ProxyProtocol protocol) {
    if (protocol == ProxyProtocol.awg) {
      return CoreResolveResult.ok(
        isDesktopHost ? VpnCoreId.amneziaWg : VpnCoreId.singbox,
      );
    }
    if (protocol == ProxyProtocol.trusttunnel) {
      return const CoreResolveResult.ok(VpnCoreId.trusttunnel);
    }
    if (protocol == ProxyProtocol.olcrtc) {
      return const CoreResolveResult.ok(VpnCoreId.olcrtc);
    }
    if (protocol == ProxyProtocol.mieru) {
      return CoreResolveResult.ok(
        isDesktopHost ? VpnCoreId.mieru : VpnCoreId.singbox,
      );
    }
    if (protocol == ProxyProtocol.qwdtt) {
      return const CoreResolveResult.ok(VpnCoreId.qwdtt);
    }
    if (protocol == ProxyProtocol.csqtt) {
      return const CoreResolveResult.ok(VpnCoreId.csqtt);
    }
    if (protocol == ProxyProtocol.openflux) {
      return const CoreResolveResult.ok(VpnCoreId.openflux);
    }
    if (protocol == ProxyProtocol.mtproto) {
      return const CoreResolveResult.fail('mtprotoTelegramOnly');
    }
    return null;
  }

  static bool _hasAwgConf(Profile profile) {
    final conf = '${profile.outbound['awg_conf'] ?? ''}'.trim();
    return conf.contains('[Interface]');
  }

  static bool _hasBasicProxy(Profile profile) {
    final outbound = profile.outbound;
    final type = '${outbound['type'] ?? ''}'.toLowerCase();
    if (profile.protocol == ProxyProtocol.socks5 && type != 'socks') {
      return false;
    }
    if (profile.protocol == ProxyProtocol.httpProxy && type != 'http') {
      return false;
    }
    if (profile.protocol == ProxyProtocol.socks5 &&
        '${outbound['version'] ?? '5'}' != '5') {
      return false;
    }
    final server = '${outbound['server'] ?? profile.server}'.trim();
    final port = outbound['server_port'] is int
        ? outbound['server_port'] as int
        : int.tryParse('${outbound['server_port'] ?? profile.serverPort}') ?? 0;
    if (server.isEmpty || port < 1 || port > 65535) return false;
    final user = '${outbound['username'] ?? ''}';
    final pass = '${outbound['password'] ?? ''}';
    return user.isEmpty == pass.isEmpty;
  }

  static bool _hasTrustTunnel(Profile profile) {
    final host = '${profile.outbound['hostname'] ?? profile.server}'.trim();
    final addrs = profile.outbound['addresses'];
    final user = '${profile.outbound['username'] ?? ''}'.trim();
    final pass = '${profile.outbound['password'] ?? ''}'.trim();
    final hasAddr = addrs is List && addrs.isNotEmpty;
    return host.isNotEmpty && hasAddr && user.isNotEmpty && pass.isNotEmpty;
  }

  static bool _hasOlcrtc(Profile profile) {
    return OlcrtcUri.isConnectable(profile);
  }

  static bool _hasMieru(Profile profile) {
    final ob = profile.outbound;
    return '${ob['username'] ?? ''}'.trim().isNotEmpty &&
        '${ob['password'] ?? ''}'.trim().isNotEmpty &&
        ('${ob['server'] ?? profile.server}'.trim().isNotEmpty);
  }

  static bool _hasAnytls(Profile profile) {
    final ob = profile.outbound;
    final pass = '${ob['password'] ?? ''}'.trim();
    final server = '${ob['server'] ?? profile.server}'.trim();
    var port = profile.serverPort;
    if (port <= 0) {
      if (ob['server_port'] is int) {
        port = ob['server_port'] as int;
      } else {
        port = int.tryParse('${ob['server_port'] ?? ''}') ?? 0;
      }
    }
    return pass.isNotEmpty && server.isNotEmpty && port > 0;
  }

  static bool _hasQwdtt(Profile profile) {
    return QwdttUri.isConnectable(profile);
  }

  static bool _hasCsqtt(Profile profile) {
    return CsqttUri.isConnectable(profile);
  }

  static bool _hasOpenflux(Profile profile) {
    return OpenfluxUri.isConnectable(profile);
  }

  /// RFC 1918 / loopback / link-local / ULA literal (Xray's own exemption).
  static bool _isPrivateIp(String host) {
    var h = host.toLowerCase();
    if (h.startsWith('[') && h.endsWith(']')) h = h.substring(1, h.length - 1);
    final v4 = RegExp(r'^(\d{1,3})\.(\d{1,3})\.\d{1,3}\.\d{1,3}$').firstMatch(h);
    if (v4 != null) {
      final a = int.parse(v4[1]!);
      final b = int.parse(v4[2]!);
      return a == 10 ||
          a == 127 ||
          (a == 172 && b >= 16 && b <= 31) ||
          (a == 192 && b == 168) ||
          (a == 169 && b == 254) ||
          (a == 100 && b >= 64 && b <= 127);
    }
    if (!h.contains(':')) return false;
    return h == '::1' ||
        h.startsWith('fc') ||
        h.startsWith('fd') ||
        h.startsWith('fe80:');
  }

  /// True when the share link needs Xray VLESS Encryption (not `none`).
  static bool _hasVlessPqEncryption(Profile profile) {
    final ob = profile.outbound;
    final enc = '${ob['encryption'] ?? 'none'}'.trim().toLowerCase();
    return enc.isNotEmpty && enc != 'none';
  }
}
