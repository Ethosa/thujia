import 'dart:convert';
import 'dart:io';

import 'package:vpn_mastery/features/subscription/uri_parsers.dart';
import 'package:vpn_mastery/features/vpn/awg_config.dart';
import 'package:vpn_mastery/features/vpn/mieru_config.dart';
import 'package:vpn_mastery/features/vpn/singbox_outbound.dart';
import 'package:vpn_mastery/features/vpn/trusttunnel_config.dart';
import 'package:vpn_mastery/models/profile.dart';
import 'package:vpn_mastery/services/adblock_catalog.dart';
import 'package:vpn_mastery/services/app_bypass.dart';
import 'package:vpn_mastery/services/geo_route.dart';
import 'package:vpn_mastery/services/tun_tech_options.dart';

class SingboxConfigBuilder {
  /// Loopback SOCKS for Naive hev path (must match [VpnMasteryService]).
  static const socksListenHost = '127.0.0.1';
  static const socksListenPort = 10810;

  /// Mixed HTTP+SOCKS on native TUN — live through-ping (desktop / WireGuard).
  static const mixedListenPort = 10814;
  static const hevPath = 'hev+socks';

  /// Honor libbox TUN never delivers app TCP (`found package name` then
  /// silence). Every Android sing-box protocol except WireGuard/AmneziaWG
  /// (endpoint + protect-before-DNS) goes VpnService → hev → SOCKS.
  static bool androidUsesHevSocks(Profile profile) =>
      profile.protocol != ProxyProtocol.wireguard &&
      profile.protocol != ProxyProtocol.awg;

  static String build(
    Profile profile, {
    String tag = 'proxy',
    AppBypassMode bypassMode = AppBypassMode.off,
    List<String> bypassPackages = const [],
    Map<String, dynamic>? outboundOverride,
    TunTechOptions tech = const TunTechOptions(),
    bool packageBypass = true,
    bool androidHevSocks = false,
    RoutePolicy? route,
  }) {
    final policy =
        route ?? RoutePolicy(bypassMode: bypassMode, packages: bypassPackages);
    final effectiveOverride = profile.protocol == ProxyProtocol.awg &&
            outboundOverride == null
        ? AwgConfigBuilder.wireGuardOutbound(profile)
        : outboundOverride;
    final outbound = prepareOutbound(
      profile,
      tag: tag,
      outboundOverride: effectiveOverride,
    );

    // Honor libbox TUN never logs `inbound connection` for app TCP (1.0.31–32).
    // Xray / isolated hev on the same device does. Desktop owns TUN itself.
    if (androidHevSocks && androidUsesHevSocks(profile)) {
      return _buildHevSocks(
        outbound: outbound,
        tag: tag,
        bypassMode: bypassMode,
        bypassPackages: bypassPackages,
        tech: tech,
        route: policy,
        processRules: !packageBypass,
        tcpOnly: !supportsUdpRelay(profile),
      );
    }
    if (profile.protocol == ProxyProtocol.wireguard ||
        profile.protocol == ProxyProtocol.awg) {
      return _buildWireGuardEndpoint(
        outbound: outbound,
        tag: tag,
        bypassMode: bypassMode,
        bypassPackages: bypassPackages,
        tech: tech,
        packageBypass: packageBypass,
        route: policy,
      );
    }

    final sniffMs = tech.sniffTimeoutMs.clamp(50, 5000);
    final tcpOnly = !supportsUdpRelay(profile);
    final routeRules = <Map<String, dynamic>>[
      // UDP stacks need sniff for QUIC. TCP-only (Naive): route sniff never
      // leaves pre-match on this libbox (1.0.31) — DNS-over-TLS through Naive
      // works, app TCP never reaches outbound/naive. UDP reject does not need
      // sniff; skip it so TCP hits final:proxy immediately.
      if (!tcpOnly) {'action': 'sniff', 'timeout': '${sniffMs}ms'},
      // Port 853 is DNS-over-TLS: hijack-dns would parse TLS as plain DNS
      // and break the app's resolver. Let it go through the proxy.
      {'port': 53, 'action': 'hijack-dns'},
      {'protocol': 'dns', 'action': 'hijack-dns'},
    ];
    if (tech.enableIpv6) {
      // Capture IPv6 on TUN then drop so apps fall back to IPv4 via proxy.
      routeRules.add({'ip_version': 6, 'action': 'reject'});
    }
    // TCP-only outbounds (naive): drop UDP/QUIC so apps fall back to TCP.
    if (tcpOnly) {
      routeRules.add({'protocol': 'quic', 'action': 'reject'});
      routeRules.add({'network': 'udp', 'action': 'reject'});
    }
    addLanDirectRule(routeRules, tech);

    final desktopProtect = !packageBypass;
    if (desktopProtect) {
      final names = desktopSidecarProcessNames();
      if (names.isNotEmpty) {
        routeRules.add({'process_name': names, 'outbound': 'direct'});
      }
    }

    final addresses = <String>['172.19.0.1/30'];
    if (tech.enableIpv6) {
      addresses.add('fdfe:dcba:9876::1/126');
    }

    // gvisor has no PID — process_name never fires, ping probes hairpin.
    final stack = desktopProtect && tech.stack == TunStackPreference.gvisor
        ? TunStackPreference.mixed
        : tech.stack;
    final tun = <String, dynamic>{
      'type': 'tun',
      'tag': 'tun-in',
      'address': addresses,
      'mtu': tech.mtu,
      'auto_route': true,
      'strict_route': tech.strictRoute,
      'stack': stack.wireValue,
      if (Platform.isWindows) 'interface_name': _windowsTunInterfaceName(),
    };

    _applyPackageBypass(tun, bypassMode, bypassPackages, packageBypass);

    final config = <String, dynamic>{
      'log': {'level': tech.effectiveSingboxLevel, 'timestamp': true},
      'dns': {
        'servers': dnsServers(
          tech,
          forceTcp: profile.protocol == ProxyProtocol.mieru,
        ),
        'final': 'remote',
        'strategy': tech.dnsStrategy.wireValue,
      },
      'inbounds': [
        tun,
        {
          'type': 'mixed',
          'tag': 'mixed-in',
          'listen': '127.0.0.1',
          'listen_port': mixedListenPort,
        },
      ],
      'outbounds': [
        outbound,
        {'type': 'direct', 'tag': 'direct'},
      ],
      'route': {
        'auto_detect_interface': true,
        if (desktopProtect) 'find_process': true,
        'default_domain_resolver': 'local',
        'final': tag,
        'rules': routeRules,
      },
    };
    applyRoutePolicy(
      config,
      route: policy,
      proxyTag: tag,
      processRules: !packageBypass,
    );
    if (tech.verboseLogs) {
      config['_thujia_trace'] = true;
    }

    return jsonEncode(config);
  }

  static String wireguardFromKeys({
    required String privateKey,
    required String peerPublicKey,
    required String server,
    required int serverPort,
    required String localAddress,
    String preSharedKey = '',
    int? persistentKeepalive,
    int? mtu,
    Map<String, dynamic>? amnezia,
    TunTechOptions tech = const TunTechOptions(),
    RoutePolicy route = const RoutePolicy(),
  }) {
    return _buildWireGuardEndpoint(
      outbound: {
        'private_key': privateKey,
        'peer_public_key': peerPublicKey,
        'server': server,
        'server_port': serverPort,
        'local_address': localAddress,
        if (preSharedKey.isNotEmpty) 'pre_shared_key': preSharedKey,
        'persistent_keepalive_interval': ?persistentKeepalive,
        'mtu': ?mtu,
        if (amnezia != null && amnezia.isNotEmpty) 'amnezia': amnezia,
      },
      tag: 'proxy',
      bypassMode: route.bypassMode,
      bypassPackages: route.packages,
      tech: tech,
      packageBypass: false,
      route: route,
    );
  }

  /// This libbox registers WireGuard as an endpoint, not an outbound
  /// (`unknown outbound type: wireguard` if stuffed into outbounds).
  static String _buildWireGuardEndpoint({
    required Map<String, dynamic> outbound,
    required String tag,
    required AppBypassMode bypassMode,
    required List<String> bypassPackages,
    required TunTechOptions tech,
    bool packageBypass = true,
    RoutePolicy route = const RoutePolicy(),
  }) {
    final server = '${outbound['server'] ?? ''}'.trim();
    final port = outbound['server_port'] is int
        ? outbound['server_port'] as int
        : int.tryParse('${outbound['server_port']}') ?? 51820;
    final privateKey = '${outbound['private_key'] ?? ''}'.trim();
    final publicKey = '${outbound['peer_public_key'] ?? ''}'.trim();
    final local = outbound['local_address'];
    final addresses = <String>[];
    void addAddr(String raw) {
      final s = raw.trim();
      if (s.isEmpty) return;
      if (s == '0.0.0.0/0' || s == '::/0') return;
      addresses.add(s.contains('/') ? s : '$s/32');
    }

    if (local is List) {
      for (final e in local) {
        addAddr('$e');
      }
    } else if (local is String && local.trim().isNotEmpty) {
      for (final e in local.split(',')) {
        addAddr(e);
      }
    }
    if (addresses.isEmpty) addresses.add('10.0.0.2/32');

    final mtu = outbound['mtu'] is int
        ? outbound['mtu'] as int
        : int.tryParse('${outbound['mtu'] ?? ''}') ?? tech.mtu;
    final psk =
        '${outbound['pre_shared_key'] ?? outbound['preshared_key'] ?? ''}'
            .trim();
    final keepAlive = outbound['persistent_keepalive_interval'] is int
        ? outbound['persistent_keepalive_interval'] as int
        : int.tryParse('${outbound['persistent_keepalive_interval'] ?? ''}');
    final amnezia = outbound['amnezia'];
    final hasAmnezia = amnezia is Map && amnezia.isNotEmpty;

    final allowed = <String>['0.0.0.0/0'];
    if (tech.enableIpv6) allowed.add('::/0');

    final tun = <String, dynamic>{
      'type': 'tun',
      'tag': 'tun-in',
      'address': ['172.19.0.1/30'],
      'mtu': tech.mtu,
      'auto_route': true,
      'strict_route': tech.strictRoute,
      'stack': tech.stack.wireValue,
    };
    _applyPackageBypass(tun, bypassMode, bypassPackages, packageBypass);

    final dnsLocal = tech.dnsLocal.trim().isEmpty
        ? '1.1.1.1'
        : tech.dnsLocal.trim();
    final config = <String, dynamic>{
      'log': {'level': tech.effectiveSingboxLevel, 'timestamp': true},
      'dns': {
        'servers': [
          // UDP/53 through AmneziaWG is often blackholed; TCP DNS rides the
          // same TCP path as the apps (and the TT fix proved it on these exits).
          {'type': 'tcp', 'tag': 'local', 'server': dnsLocal},
        ],
        'final': 'local',
        'strategy': tech.dnsStrategy.wireValue,
      },
      'inbounds': [
        tun,
        // Health/leak checks and the exit-IP card use this loopback proxy;
        // the WireGuard endpoint has no SOCKS otherwise.
        {
          'type': 'mixed',
          'tag': 'mixed-in',
          'listen': '127.0.0.1',
          'listen_port': mixedListenPort,
        },
      ],
      'outbounds': [
        {'type': 'direct', 'tag': 'direct'},
      ],
      'endpoints': [
        {
          'type': 'wireguard',
          'tag': tag,
          'mtu': mtu.clamp(1280, 9000),
          'address': addresses,
          'private_key': privateKey,
          if (hasAmnezia) 'amnezia': Map<String, dynamic>.from(amnezia),
          'peers': [
            {
              'address': server,
              'port': port,
              'public_key': publicKey,
              'allowed_ips': allowed,
              if (psk.isNotEmpty) 'pre_shared_key': psk,
              if (keepAlive != null && keepAlive > 0)
                'persistent_keepalive_interval': keepAlive,
            },
          ],
        },
      ],
      'route': {
        'auto_detect_interface': true,
        'default_domain_resolver': 'local',
        'final': tag,
        'rules': [
          // Honor WG: sniff on this path never leaves pre-match (1.0.36).
          {'port': 53, 'action': 'hijack-dns'},
          {'protocol': 'dns', 'action': 'hijack-dns'},
          if (tech.allowLan) {'ip_is_private': true, 'outbound': 'direct'},
        ],
      },
      if (tech.verboseLogs) '_thujia_trace': true,
    };
    applyRoutePolicy(
      config,
      route: route,
      proxyTag: tag,
      processRules: !packageBypass,
    );
    return jsonEncode(config);
  }

  /// Resolve WG peer before TUN is up. Hostname via the tunnel is the
  /// Honor chicken-egg (`no known endpoint` then 15s DNS timeout).
  static Future<Map<String, dynamic>> resolveWireGuardPeer(
    Map<String, dynamic> outbound,
  ) async {
    final out = Map<String, dynamic>.from(outbound);
    final host = '${out['server'] ?? ''}'.trim();
    if (host.isEmpty || InternetAddress.tryParse(host) != null) return out;
    try {
      final list = await InternetAddress.lookup(
        host,
      ).timeout(const Duration(seconds: 3));
      final v4 = list.where((e) => e.type == InternetAddressType.IPv4);
      if (v4.isNotEmpty) out['server'] = v4.first.address;
    } catch (_) {}
    return out;
  }

  /// VpnService TUN → hevtunnel → sing-box SOCKS → outbound.
  /// No tun inbound (libbox mixed/system TCP is dead on Honor).
  static String _buildHevSocks({
    required Map<String, dynamic> outbound,
    required String tag,
    required AppBypassMode bypassMode,
    required List<String> bypassPackages,
    required TunTechOptions tech,
    RoutePolicy route = const RoutePolicy(),
    bool processRules = false,
    bool tcpOnly = false,
  }) {
    if ('${outbound['type']}'.toLowerCase() == 'naive') {
      outbound['udp_over_tcp'] = {'enabled': true};
    }
    final dnsLocal = tech.dnsLocal.trim().isEmpty
        ? '1.1.1.1'
        : tech.dnsLocal.trim();
    final mieruOutbound = '${outbound['type']}'.toLowerCase() == 'mieru';
    final config = <String, dynamic>{
      'log': {'level': tech.effectiveSingboxLevel, 'timestamp': true},
      'dns': {
        'servers': [
          {
            'type': tcpOnly || mieruOutbound ? 'tcp' : 'udp',
            'tag': 'local',
            'server': dnsLocal,
          },
        ],
        'final': 'local',
        'strategy': tech.dnsStrategy.wireValue,
      },
      'inbounds': [
        {
          'type': 'socks',
          'tag': 'socks-in',
          'listen': socksListenHost,
          'listen_port': socksListenPort,
        },
      ],
      'outbounds': [
        outbound,
        {'type': 'direct', 'tag': 'direct'},
      ],
      'route': {
        'auto_detect_interface': true,
        'default_domain_resolver': 'local',
        'final': tag,
        'rules': [
          // TCP-only outbounds have no UDP ASSOCIATE: reject QUIC/UDP instead
          // of letting the SOCKS wrapper time out on every packet.
          if (tcpOnly) {'protocol': 'quic', 'action': 'reject'},
          if (tcpOnly) {'network': 'udp', 'action': 'reject'},
          // TCP-only Naive: sniff stalls at pre-match on this libbox (1.0.32).
          if (tech.allowLan) {'ip_is_private': true, 'outbound': 'direct'},
        ],
      },
      '_thujia_path': hevPath,
      '_thujia_tun': {'mtu': tech.mtu},
      if (tech.verboseLogs) '_thujia_trace': true,
    };
    if (bypassMode != AppBypassMode.off && bypassPackages.isNotEmpty) {
      config['_thujia_bypass'] = {
        'mode': bypassMode.name,
        'packages': bypassPackages,
      };
    }
    applyRoutePolicy(
      config,
      route: route,
      proxyTag: tag,
      processRules: processRules,
      skipFakeipAdblock: true,
    );
    return jsonEncode(config);
  }

  /// HTTP inbound + WireGuard endpoint — through-ping without full TUN stack.
  static String buildWireGuardProbe(
    Map<String, dynamic> outbound, {
    int listenPort = 18800,
  }) {
    // Mirror the live TUN config without the TUN: mixed inbound, one endpoint
    // as the final route, and the same resolver. The batch shape (HTTP inbound
    // + rule routing, final direct) sent DNS outside the tunnel and timed out.
    return jsonEncode({
      'log': {'level': 'warn', 'timestamp': true},
      'dns': {
        'servers': [
          {'type': 'tcp', 'tag': 'local', 'server': '1.1.1.1'},
        ],
        'final': 'local',
        'strategy': 'ipv4_only',
      },
      'inbounds': [
        {
          'type': 'mixed',
          'tag': 'mixed-in',
          'listen': '127.0.0.1',
          'listen_port': listenPort,
        },
      ],
      'outbounds': [
        {'type': 'direct', 'tag': 'direct'},
      ],
      'endpoints': [_wireGuardEndpoint(outbound, tag: 'proxy')],
      'route': {
        'auto_detect_interface': true,
        'default_domain_resolver': 'local',
        'final': 'proxy',
        'rules': [
          {'port': 53, 'action': 'hijack-dns'},
          {'protocol': 'dns', 'action': 'hijack-dns'},
        ],
      },
    });
  }

  /// One libbox process, N HTTP inbounds each routed to its WireGuard endpoint.
  static String buildWireGuardProbeBatch(
    List<Map<String, dynamic>> outbounds, {
    required int basePort,
  }) {
    final inbounds = <Map<String, dynamic>>[];
    final endpoints = <Map<String, dynamic>>[];
    final rules = <Map<String, dynamic>>[];
    for (var i = 0; i < outbounds.length; i++) {
      inbounds.add({
        'type': 'http',
        'tag': 'http-in-$i',
        'listen': '127.0.0.1',
        'listen_port': basePort + i,
      });
      // Keep the address issued by the server. AmneziaWG/WireGuard servers
      // enforce cryptokey routing on the peer's AllowedIPs; overriding it to
      // a synthetic 10.66.x.y made every batch probe time out.
      endpoints.add(_wireGuardEndpoint(outbounds[i], tag: 'proxy-$i'));
      rules.add({
        'inbound': ['http-in-$i'],
        'action': 'route',
        'outbound': 'proxy-$i',
      });
    }
    return jsonEncode({
      'log': {'level': 'warn', 'timestamp': true},
      'dns': {
        'servers': [
          {'type': 'tcp', 'tag': 'local', 'server': '1.1.1.1'},
        ],
        'final': 'local',
        'strategy': 'ipv4_only',
      },
      'inbounds': inbounds,
      'outbounds': [
        {'type': 'direct', 'tag': 'direct'},
      ],
      'endpoints': endpoints,
      'route': {
        'auto_detect_interface': false,
        'final': 'direct',
        'rules': rules,
      },
    });
  }

  static Map<String, dynamic> _wireGuardEndpoint(
    Map<String, dynamic> outbound, {
    required String tag,
  }) {
    final server = '${outbound['server'] ?? ''}'.trim();
    final port = outbound['server_port'] is int
        ? outbound['server_port'] as int
        : int.tryParse('${outbound['server_port']}') ?? 51820;
    final privateKey = '${outbound['private_key'] ?? ''}'.trim();
    final publicKey =
        '${outbound['peer_public_key'] ?? outbound['public_key'] ?? ''}'.trim();
    if (server.isEmpty || privateKey.isEmpty || publicKey.isEmpty) {
      throw StateError('wireguard probe missing keys or server');
    }
    final addresses = _wireGuardLocalAddresses(outbound);
    final mtu = outbound['mtu'] is int
        ? outbound['mtu'] as int
        : int.tryParse('${outbound['mtu'] ?? ''}') ?? 1280;
    final psk =
        '${outbound['pre_shared_key'] ?? outbound['preshared_key'] ?? ''}'
            .trim();
    final keepAlive = outbound['persistent_keepalive_interval'] is int
        ? outbound['persistent_keepalive_interval'] as int
        : int.tryParse('${outbound['persistent_keepalive_interval'] ?? ''}');
    final amnezia = outbound['amnezia'];
    return {
      'type': 'wireguard',
      'tag': tag,
      'mtu': mtu.clamp(1280, 9000),
      'address': addresses,
      'private_key': privateKey,
      if (amnezia is Map && amnezia.isNotEmpty)
        'amnezia': Map<String, dynamic>.from(amnezia),
      'peers': [
        {
          'address': server,
          'port': port,
          'public_key': publicKey,
          'allowed_ips': ['0.0.0.0/0'],
          if (psk.isNotEmpty) 'pre_shared_key': psk,
          if (keepAlive != null && keepAlive > 0)
            'persistent_keepalive_interval': keepAlive,
        },
      ],
    };
  }

  static List<String> _wireGuardLocalAddresses(Map<String, dynamic> outbound) {
    final local = outbound['local_address'];
    final addresses = <String>[];
    void addAddr(String raw) {
      final s = raw.trim();
      if (s.isEmpty || s == '0.0.0.0/0' || s == '::/0') return;
      addresses.add(s.contains('/') ? s : '$s/32');
    }

    if (local is List) {
      for (final e in local) {
        addAddr('$e');
      }
    } else if (local is String && local.trim().isNotEmpty) {
      for (final e in local.split(',')) {
        addAddr(e);
      }
    }
    if (addresses.isEmpty) addresses.add('10.0.0.2/32');
    return addresses;
  }

  /// HTTP inbound on loopback — for through-proxy ping, no TUN.
  static String buildProbe(
    Profile profile, {
    int listenPort = 18765,
    Map<String, dynamic>? outboundOverride,
  }) {
    if (profile.protocol == ProxyProtocol.awg) {
      final outbound =
          outboundOverride ?? AwgConfigBuilder.wireGuardOutbound(profile);
      return buildWireGuardProbe(outbound, listenPort: listenPort);
    }
    final outbound = prepareOutbound(
      profile,
      tag: 'proxy',
      outboundOverride: outboundOverride,
    );
    final config = <String, dynamic>{
      'log': {'level': 'warn', 'timestamp': true},
      'dns': {
        'servers': [
          {'type': 'tcp', 'tag': 'local', 'server': '1.1.1.1'},
        ],
        'final': 'local',
        'strategy': 'ipv4_only',
      },
      'inbounds': [
        {
          'type': 'http',
          'tag': 'http-in',
          'listen': '127.0.0.1',
          'listen_port': listenPort,
        },
      ],
      'outbounds': [
        outbound,
        {'type': 'direct', 'tag': 'direct'},
      ],
      'route': {
        'auto_detect_interface': false,
        'final': 'proxy',
        'rules': <Map<String, dynamic>>[],
      },
    };
    return jsonEncode(config);
  }

  /// One sing-box process, N HTTP inbounds — parallel through-ping.
  static String buildProbeBatch(
    List<Profile> profiles, {
    required int basePort,
  }) {
    final inbounds = <Map<String, dynamic>>[];
    final outbounds = <Map<String, dynamic>>[];
    final rules = <Map<String, dynamic>>[];
    for (var i = 0; i < profiles.length; i++) {
      final Map<String, dynamic> outbound;
      try {
        outbound = prepareOutbound(profiles[i], tag: 'proxy-$i');
      } on SingboxUnsupported {
        // Keep the port layout stable: an unsupported profile probes as dead.
        outbounds.add({'type': 'block', 'tag': 'proxy-$i'});
        inbounds.add({
          'type': 'http',
          'tag': 'http-in-$i',
          'listen': '127.0.0.1',
          'listen_port': basePort + i,
        });
        rules.add({
          'inbound': ['http-in-$i'],
          'action': 'route',
          'outbound': 'proxy-$i',
        });
        continue;
      }
      outbounds.add(outbound);
      inbounds.add({
        'type': 'http',
        'tag': 'http-in-$i',
        'listen': '127.0.0.1',
        'listen_port': basePort + i,
      });
      rules.add({
        'inbound': ['http-in-$i'],
        'action': 'route',
        'outbound': 'proxy-$i',
      });
    }
    outbounds.add({'type': 'direct', 'tag': 'direct'});
    return jsonEncode({
      'log': {'level': 'warn', 'timestamp': true},
      'dns': {
        'servers': [
          {'type': 'tcp', 'tag': 'local', 'server': '1.1.1.1'},
        ],
        'final': 'local',
        'strategy': 'ipv4_only',
      },
      'inbounds': inbounds,
      'outbounds': outbounds,
      'route': {
        'auto_detect_interface': false,
        'final': 'direct',
        'rules': rules,
      },
    });
  }

  /// True when the outbound can relay UDP/QUIC (HY2, WG, gRPC/ws/xhttp, etc.).
  static bool supportsUdpRelay(Profile profile) {
    final ob = profile.outbound;
    if ('${ob['network'] ?? ''}'.toLowerCase() == 'tcp') return false;
    switch (profile.protocol) {
      case ProxyProtocol.hysteria2:
      case ProxyProtocol.wireguard:
      case ProxyProtocol.tuic:
      case ProxyProtocol.shadowsocks:
        return true;
      case ProxyProtocol.socks5:
        return true;
      case ProxyProtocol.httpProxy:
        return false;
      case ProxyProtocol.naive:
        return ob['quic'] == true;
      default:
        break;
    }
    final network = '${ob['network'] ?? ''}'.toLowerCase();
    if (network.contains('udp')) return true;
    final uot = ob['udp_over_tcp'];
    if (uot is Map && uot['enabled'] == true) return true;
    final transport = ob['transport'];
    if (transport is Map) {
      final t = '${transport['type']}'.toLowerCase();
      if (t == 'grpc' ||
          t == 'ws' ||
          t == 'xhttp' ||
          t == 'http' ||
          t == 'httpupgrade' ||
          t == 'quic') {
        return true;
      }
    }
    return false;
  }

  /// Fill gaps in cached/out-of-date profile outbounds so connect works
  /// without forcing a subscription refresh for SNI/ALPN.
  static void normalizeOutbound(
    Map<String, dynamic> outbound, [
    Profile? profile,
  ]) {
    inferTransportFromName(outbound, profile);

    final type = '${outbound['type'] ?? ''}'.toLowerCase();
    if (type == 'vless' || type == 'vmess') {
      // xudp breaks plain TCP on some devices; use only when UDP relay is expected.
      if (profile != null && supportsUdpRelay(profile)) {
        outbound.putIfAbsent('packet_encoding', () => 'xudp');
      } else {
        outbound.remove('packet_encoding');
      }
    }

    // libbox HY2 / TUIC outbounds are QUIC: uTLS fingerprint →
    // "unsupported usage for uTLS".
    if (type == 'hysteria2' || type == 'tuic') {
      final quicTls = outbound['tls'];
      if (quicTls is Map) {
        final tls = Map<String, dynamic>.from(quicTls);
        tls.remove('utls');
        outbound['tls'] = tls;
      }
    }

    final server = '${outbound['server'] ?? ''}';

    if (type == 'anytls') {
      outbound.remove('tcp_fast_open');
      outbound.remove('tcpFastOpen');
      // Password bytes are significant; a leading or trailing space can be
      // part of the server credential.
      final pass = '${outbound['password'] ?? ''}';
      if (pass.isNotEmpty) outbound['password'] = pass;
      final tlsRaw = outbound['tls'];
      if (tlsRaw is Map) {
        final tls = Map<String, dynamic>.from(tlsRaw);
        tls.putIfAbsent('enabled', () => true);
        tls['enabled'] = true;
        if (tls['server_name'] == null || '${tls['server_name']}'.isEmpty) {
          if (server.isNotEmpty) tls['server_name'] = server;
        }
        if (tls['utls'] == null) {
          tls['utls'] = {'enabled': true, 'fingerprint': 'chrome'};
        }
        outbound['tls'] = tls;
      } else if (server.isNotEmpty) {
        outbound['tls'] = {
          'enabled': true,
          'server_name': server,
          'utls': {'enabled': true, 'fingerprint': 'chrome'},
        };
      }
    }

    final transportRaw = outbound['transport'];
    if (transportRaw is Map) {
      final transport = Map<String, dynamic>.from(transportRaw);
      outbound['transport'] = transport;
      final t = '${transport['type']}';
      if (t == 'grpc') {
        final name = '${transport['service_name'] ?? ''}'.trim();
        if (name.isEmpty) {
          transport.remove('service_name');
        } else {
          transport['service_name'] = name;
        }
      }
      if (t == 'grpc' || t == 'xhttp' || t == 'ws' || t == 'httpupgrade') {
        // WebSocket / HTTP-upgrade need HTTP/1.1: a server that picks h2 from
        // ["h2","http/1.1"] answers the Upgrade with a protocol error.
        final alpn = switch (t) {
          'grpc' => <String>['h2'],
          'xhttp' => <String>['h2', 'http/1.1'],
          _ => <String>['http/1.1'],
        };
        final tlsRaw = outbound['tls'];
        if (tlsRaw is Map) {
          final tls = Map<String, dynamic>.from(tlsRaw);
          outbound['tls'] = tls;
          if (tls['enabled'] != false) {
            tls.putIfAbsent('enabled', () => true);
            final reality = tls['reality'];
            final isReality = reality is Map && reality['enabled'] == true;
            // gRPC needs ALPN h2 (plain TLS and REALITY).
            if (t == 'grpc') {
              tls['alpn'] = <String>['h2'];
            } else if (!isReality) {
              tls.putIfAbsent('alpn', () => alpn);
            }
            if (tls['server_name'] == null || '${tls['server_name']}'.isEmpty) {
              if (server.isNotEmpty) tls['server_name'] = server;
            }
          }
        }
        // Do not invent TLS for title-inferred gRPC / h2c (VMess gRPC EOF).
      }
    } else if (outbound['tls'] is Map) {
      final tls = Map<String, dynamic>.from(outbound['tls'] as Map);
      outbound['tls'] = tls;
      if ((tls['server_name'] == null || '${tls['server_name']}'.isEmpty) &&
          server.isNotEmpty) {
        tls['server_name'] = server;
      }
    }
  }

  /// Profile → sing-box 1.14 outbound: fill gaps ([normalizeOutbound]) and
  /// keep only fields sing-box declares ([SingboxOutbound.sanitize]); stock
  /// sing-box rejects any unknown key (`spider_x`, `encryption`, `_thujia_*`).
  /// Throws [SingboxUnsupported] when the profile needs another core.
  static Map<String, dynamic> prepareOutbound(
    Profile profile, {
    required String tag,
    Map<String, dynamic>? outboundOverride,
  }) {
    if (profile.protocol == ProxyProtocol.mieru) {
      // sing-box-extended has a native Mieru outbound with a flat schema.
      final mieru = MieruConfigBuilder.outbound(profile);
      mieru['tag'] = tag;
      return mieru;
    }
    if (profile.protocol == ProxyProtocol.trusttunnel) {
      // sing-box-extended has a native TrustTunnel outbound.
      final trustTunnel = TrustTunnelConfigBuilder.outbound(profile);
      trustTunnel['tag'] = tag;
      return trustTunnel;
    }
    final outbound = _deepCopy(
      outboundOverride ?? UriParsers.effectiveOutbound(profile),
    );
    outbound['tag'] = tag;
    normalizeOutbound(outbound, profile);
    // WireGuard becomes an `endpoints` entry built field-by-field by
    // [_wireGuardEndpoint]; it is never emitted as an outbound.
    if ('${outbound['type'] ?? ''}'.toLowerCase() == 'wireguard') {
      return outbound;
    }
    return SingboxOutbound.sanitize(outbound);
  }

  static Map<String, dynamic> _deepCopy(Map<dynamic, dynamic> src) =>
      Map<String, dynamic>.from(jsonDecode(jsonEncode(src)) as Map);

  /// lucx-ui sometimes exports gRPC nodes with `net=tcp` — infer from title
  /// only when there is a real service-name signal (`path`).
  ///
  /// VMess titled gRPC + empty path + empty tls (1.0.31 port 35455): wrapping
  /// as h2c gRPC → `error reading server preface` / closed TCP. The peer is
  /// not speaking HTTP/2. Keep the share-link transport (tcp). Do not invent
  /// TLS (1.0.24 already died the same way with SNI=host).
  static void inferTransportFromName(
    Map<String, dynamic> outbound,
    Profile? profile,
  ) {
    if (profile == null) return;
    final name = profile.name.toLowerCase();
    if (!name.contains('grpc')) return;
    final tr = outbound['transport'];
    if (tr is Map && '${tr['type']}'.toLowerCase() == 'grpc') {
      _fillGrpcServiceName(outbound, Map<String, dynamic>.from(tr));
      return;
    }
    if ('${outbound['type']}'.toLowerCase() == 'vmess') {
      final path = '${outbound['path'] ?? ''}'.trim();
      if (path.isEmpty || path == '/') return;
    }
    final transport = <String, dynamic>{'type': 'grpc'};
    _fillGrpcServiceName(outbound, transport);
    outbound['transport'] = transport;
  }

  static void _fillGrpcServiceName(
    Map<String, dynamic> outbound,
    Map<String, dynamic> transport,
  ) {
    if ('${transport['service_name'] ?? ''}'.trim().isNotEmpty) {
      outbound['transport'] = transport;
      return;
    }
    final path = '${outbound['path'] ?? ''}'.trim();
    if (path.isNotEmpty && path != '/') {
      transport['service_name'] = path;
    }
    outbound['transport'] = transport;
  }

  static void _applyPackageBypass(
    Map<String, dynamic> tun,
    AppBypassMode bypassMode,
    List<String> bypassPackages,
    bool enabled,
  ) {
    if (!enabled) return;
    final pkgs = bypassPackages
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    if (bypassMode == AppBypassMode.exclude && pkgs.isNotEmpty) {
      tun['exclude_package'] = pkgs;
    } else if (bypassMode == AppBypassMode.include && pkgs.isNotEmpty) {
      tun['include_package'] = pkgs;
    }
  }

  static const _sidecarStems = [
    'sing-box',
    'xray',
    'mihomo',
    'olcrtc',
    'trusttunnel',
    'amneziawg-go',
    'mieru',
    'qwdtt',
    'csqtt',
    'openflux',
    'thujia-adblock',
  ];

  /// Unique Wintun name so a leftover adapter from TerminateProcess does not
  /// block the next TUN (`Cannot create a file when that file already exists`).
  static String _windowsTunInterfaceName() {
    return 'tj${DateTime.now().millisecondsSinceEpoch % 1000000}';
  }

  /// Sidecar EXEs whose sockets must not re-enter TUN (Windows hairpin).
  static List<String> desktopSidecarProcessNames() {
    if (Platform.isWindows) {
      return [for (final s in _sidecarStems) '$s.exe'];
    }
    return List<String>.from(_sidecarStems);
  }

  /// Proxy server host/IP from Xray or Mihomo JSON — exclude from TUN.
  static List<String> protectHostsFromProxyConfig(String configJson) {
    final out = <String>{};
    try {
      final decoded = jsonDecode(configJson);
      if (decoded is! Map) return const [];
      final map = Map<String, dynamic>.from(decoded);

      void addHost(Object? raw) {
        var s = '$raw'.trim();
        if (s.isEmpty || s == 'null') return;
        if (s.startsWith('[') && s.endsWith(']')) {
          s = s.substring(1, s.length - 1);
        }
        if (InternetAddress.tryParse(s) == null &&
            !s.contains('://') &&
            s.contains(':') &&
            !s.contains('::')) {
          final last = s.lastIndexOf(':');
          if (int.tryParse(s.substring(last + 1)) != null) {
            s = s.substring(0, last);
          }
        }
        if (s == '127.0.0.1' ||
            s == 'localhost' ||
            s == '::1' ||
            s == '0.0.0.0' ||
            s == '::') {
          return;
        }
        out.add(s);
      }

      void fromSettings(Map<dynamic, dynamic> settings) {
        final vnext = settings['vnext'];
        if (vnext is List) {
          for (final n in vnext) {
            if (n is Map) addHost(n['address']);
          }
        }
        final servers = settings['servers'];
        if (servers is List) {
          for (final n in servers) {
            if (n is Map) addHost(n['address'] ?? n['server']);
          }
        }
        addHost(settings['address']);
        addHost(settings['server']);
      }

      final outbounds = map['outbounds'];
      if (outbounds is List) {
        for (final ob in outbounds) {
          if (ob is! Map) continue;
          final tag = '${ob['tag'] ?? ''}'.toLowerCase();
          final proto = '${ob['protocol'] ?? ob['type'] ?? ''}'.toLowerCase();
          if (tag == 'direct' ||
              tag == 'block' ||
              tag == 'dns' ||
              proto == 'freedom' ||
              proto == 'blackhole' ||
              proto == 'dns' ||
              proto == 'direct' ||
              proto == 'socks' ||
              proto == 'http') {
            continue;
          }
          addHost(ob['server']);
          addHost(ob['address']);
          final settings = ob['settings'];
          if (settings is Map) fromSettings(settings);
        }
      }

      final proxies = map['proxies'];
      if (proxies is List) {
        for (final p in proxies) {
          if (p is Map) addHost(p['server']);
        }
      }

      // qWDTT / TrustTunnel-style top-level peer.
      addHost(map['peer']);
      addHost(map['server']);

      // OpenFlux client JSON: transports[].dial and optional cover URLs.
      final transports = map['transports'];
      if (transports is List) {
        for (final item in transports) {
          if (item is! Map) continue;
          addHost(_dialHost(item['dial']));
          final url = '${item['url'] ?? ''}'.trim();
          if (url.isEmpty) continue;
          final uri = Uri.tryParse(url);
          if (uri != null && uri.host.isNotEmpty) addHost(uri.host);
        }
      }

      // mieru client JSON: profiles[].servers[].domainName / ipAddress
      final profiles = map['profiles'];
      if (profiles is List) {
        for (final profile in profiles) {
          if (profile is! Map) continue;
          final servers = profile['servers'];
          if (servers is! List) continue;
          for (final server in servers) {
            if (server is! Map) continue;
            addHost(server['domainName']);
            addHost(server['ipAddress']);
          }
        }
      }

      // olcRTC room URL + well-known SFU hosts (sidecar must bypass TUN).
      final room = '${map['room'] ?? ''}'.trim();
      if (room.isNotEmpty) {
        final uri = Uri.tryParse(room.contains('://') ? room : 'https://$room');
        if (uri != null && uri.host.isNotEmpty) addHost(uri.host);
      }
      switch ('${map['provider'] ?? ''}'.trim().toLowerCase()) {
        case 'jitsi':
          addHost('meet.jit.si');
        case 'telemost':
          addHost('telemost.yandex.ru');
          addHost('cloud-api.yandex.ru');
        case 'wbstream':
          addHost('stream.wb.ru');
          addHost('rtc-el-02.wb.ru');
      }
    } catch (_) {}
    return out.toList()..sort();
  }

  /// `host:port` or `[ipv6]:port` from an OpenFlux dial string.
  static String _dialHost(Object? raw) {
    final text = '$raw'.trim();
    if (text.startsWith('[')) {
      final end = text.indexOf(']');
      if (end > 1) return text.substring(1, end);
    }
    return text;
  }

  static String _hostToCidr(String ip) {
    final addr = InternetAddress.tryParse(ip);
    if (addr == null) return ip;
    return addr.type == InternetAddressType.IPv6 ? '$ip/128' : '$ip/32';
  }

  /// Resolve node hostnames to IPs before TUN is up (system DNS).
  /// Domain rules do not match Xray's already-resolved outbound IP.
  static Future<List<String>> resolveProtectHosts(
    List<String> hosts, {
    Duration timeout = const Duration(seconds: 3),
  }) async {
    final out = <String>{};
    final lookups = <Future<Iterable<String>>>[];
    for (final raw in hosts) {
      final h = raw.trim();
      if (h.isEmpty) continue;
      out.add(h);
      if (InternetAddress.tryParse(h) != null) continue;
      lookups.add(() async {
        try {
          final addrs = await InternetAddress.lookup(h).timeout(timeout);
          return [
            for (final a in addrs)
              if (a.address.isNotEmpty) a.address,
          ];
        } catch (_) {
          return const <String>[];
        }
      }());
    }
    if (lookups.isNotEmpty) {
      final resolved = await Future.wait(lookups);
      for (final batch in resolved) {
        out.addAll(batch);
      }
    }
    return out.toList()..sort();
  }

  /// TUN → loopback SOCKS (Xray / olcRTC / TrustTunnel sidecars on Windows).
  ///
  /// [tcpOnly]: qWDTT/mieru SOCKS has no UDP ASSOCIATE. Honor libbox sniff
  /// never leaves `pre-match` on TCP-only wraps (same as Naive 1.0.32).
  static String tunOverSocks({
    required int socksPort,
    String socksHost = '127.0.0.1',
    TunTechOptions tech = const TunTechOptions(),
    RoutePolicy? route,
    List<String>? protectProcessNames,
    List<String> protectHosts = const [],
    bool tcpOnly = false,
    bool youtubeMitm = false,
  }) {
    final addresses = <String>['172.19.0.1/30'];
    if (tech.enableIpv6) {
      addresses.add('fdfe:dcba:9876::1/126');
    }
    final processes = protectProcessNames ?? desktopSidecarProcessNames();
    final cleanHosts = [
      for (final h in protectHosts)
        if (h.trim().isNotEmpty &&
            h.trim() != '127.0.0.1' &&
            h.trim() != 'localhost' &&
            h.trim() != '::1')
          h.trim(),
    ];
    final domainHosts = [
      for (final h in cleanHosts)
        if (InternetAddress.tryParse(h) == null) h,
    ];
    final ipCidrs = [
      for (final h in cleanHosts)
        if (InternetAddress.tryParse(h) != null) _hostToCidr(h),
    ];
    final policy = route ?? RoutePolicy.current;
    // Destination on TUN is usually already an IP. Without sniff, domain
    // adblock/geo never match Chrome DoH (SNI-only). Hairpin was node-IP
    // capture, not sniff — exclude addresses stay in place.
    // TCP-only sidecars: sniff stalls at pre-match on Honor; skip it so TCP
    // hits SOCKS. UDP ASSOCIATE is rejected (SOCKS code=7) — drop QUIC/UDP.
    final needSniff =
        !tcpOnly && (policy.hasAdblock || policy.hasGeo || policy.hasHostRules);
    final sniffMs = tech.sniffTimeoutMs.clamp(50, 5000);
    final routeRules = <Map<String, dynamic>>[
      {'port': 53, 'action': 'hijack-dns'},
      {'protocol': 'dns', 'action': 'hijack-dns'},
      if (needSniff) {'action': 'sniff', 'timeout': '${sniffMs}ms'},
      {
        'ip_cidr': const ['127.0.0.0/8'],
        'outbound': 'direct',
      },
    ];
    if (processes.isNotEmpty) {
      routeRules.add({'process_name': processes, 'outbound': 'direct'});
    }
    if (domainHosts.isNotEmpty) {
      routeRules.add({'domain': domainHosts, 'outbound': 'direct'});
    }
    if (ipCidrs.isNotEmpty) {
      routeRules.add({'ip_cidr': ipCidrs, 'outbound': 'direct'});
    }
    // TrustTunnel client net (172.20.2.13). Must hit SOCKS before LAN direct
    // or Telegram VoIP UDP dies on «exchanging encryption keys…».
    routeRules.add({
      'ip_cidr': const ['172.20.0.0/16'],
      'outbound': 'proxy',
    });
    addLanDirectRule(routeRules, tech);
    if (!tech.enableIpv6) {
      routeRules.add({'ip_version': 6, 'action': 'reject'});
    }
    if (tcpOnly) {
      routeRules.add({'protocol': 'quic', 'action': 'reject'});
      routeRules.add({'network': 'udp', 'action': 'reject'});
    }
    final dns = <String, dynamic>{
      'servers': dnsServers(tech, forceTcp: tcpOnly),
      'final': 'remote',
      'strategy': tech.dnsStrategy.wireValue,
      if (domainHosts.isNotEmpty)
        'rules': [
          {'domain': domainHosts, 'server': 'local'},
        ],
    };
    // gvisor has no PID → process_name never fires → Xray→node hairpins.
    final stack = tech.stack == TunStackPreference.gvisor
        ? TunStackPreference.mixed
        : tech.stack;
    final tun = <String, dynamic>{
      'type': 'tun',
      'tag': 'tun-in',
      'address': addresses,
      'mtu': tech.mtu,
      'auto_route': true,
      'strict_route': tech.strictRoute,
      'stack': stack.wireValue,
      if (ipCidrs.isNotEmpty) 'route_exclude_address': ipCidrs,
      if (Platform.isWindows) 'interface_name': _windowsTunInterfaceName(),
    };
    final config = <String, dynamic>{
      'log': {'level': tech.effectiveSingboxLevel, 'timestamp': true},
      'dns': dns,
      'inbounds': [tun],
      'outbounds': [
        {
          'type': 'socks',
          'tag': 'proxy',
          'server': socksHost,
          'server_port': socksPort,
          'version': '5',
        },
        {'type': 'direct', 'tag': 'direct'},
      ],
      'route': {
        'auto_detect_interface': true,
        'find_process': true,
        'default_domain_resolver': 'local',
        'final': 'proxy',
        'rules': routeRules,
      },
    };
    applyRoutePolicy(
      config,
      route: policy,
      proxyTag: 'proxy',
      processRules: true,
    );
    if (policy.bypassMode != AppBypassMode.off && policy.packages.isNotEmpty) {
      config['_thujia_bypass'] = {
        'mode': policy.bypassMode.name,
        'packages': policy.packages,
      };
    }
    if (youtubeMitm) {
      injectYoutubeMitm(config, nativeCore: false);
    }
    return jsonEncode(config);
  }

  /// Remote (user protocol) + local resolvers.
  ///
  /// [forceTcp] is used by TCP-only sidecars (Mieru/qWDTT): their SOCKS has
  /// no UDP ASSOCIATE, so a UDP DNS server would blackhole every lookup.
  static List<Map<String, dynamic>> dnsServers(
    TunTechOptions tech, {
    bool forceTcp = false,
  }) {
    final dnsRemote = tech.dnsRemote.trim().isEmpty
        ? '8.8.8.8'
        : tech.dnsRemote.trim();
    final dnsLocal = tech.dnsLocal.trim().isEmpty
        ? '1.1.1.1'
        : tech.dnsLocal.trim();
    return [
      {
        'type': forceTcp ? 'tcp' : tech.dnsRemoteProtocol.singboxType,
        'tag': 'remote',
        'server': dnsRemote,
      },
      {'type': 'udp', 'tag': 'local', 'server': dnsLocal},
    ];
  }

  /// Drop `_thujia_*` keys so stock `sing-box run` accepts the JSON.
  /// Clash API is omitted even though the bundled core includes the tag:
  /// desktop runtime does not need an additional controller listener.
  static String stripClientKeys(String configJson) {
    final decoded = jsonDecode(configJson);
    if (decoded is! Map) return configJson;
    final map = Map<String, dynamic>.from(decoded);
    map.removeWhere((key, _) => key.startsWith('_'));
    _stripSingboxUnknownFields(map);
    final exp = map['experimental'];
    if (exp is Map) {
      final next = Map<String, dynamic>.from(exp);
      next.remove('clash_api');
      if (next.isEmpty) {
        map.remove('experimental');
      } else {
        map['experimental'] = next;
      }
    }
    return jsonEncode(map);
  }

  static void _stripSingboxUnknownFields(Object? node) {
    if (node is Map) {
      node.remove('spider_x');
      node.remove('spiderX');
      for (final v in node.values) {
        _stripSingboxUnknownFields(v);
      }
    } else if (node is List) {
      for (final e in node) {
        _stripSingboxUnknownFields(e);
      }
    }
  }

  static void addLanDirectRule(
    List<Map<String, dynamic>> routeRules,
    TunTechOptions tech,
  ) {
    if (tech.allowLan) {
      routeRules.add({'ip_is_private': true, 'outbound': 'direct'});
    }
  }

  static void applyRoutePolicy(
    Map<String, dynamic> config, {
    required RoutePolicy route,
    required String proxyTag,
    required bool processRules,
    bool skipFakeipAdblock = false,
  }) {
    final routeMap = Map<String, dynamic>.from(
      config['route'] is Map ? config['route'] as Map : const {},
    );
    final rules = <Map<String, dynamic>>[
      for (final e in (routeMap['rules'] as List? ?? const []))
        if (e is Map) Map<String, dynamic>.from(e),
    ];
    final dnsMap = Map<String, dynamic>.from(
      config['dns'] is Map ? config['dns'] as Map : const {},
    );
    final dnsRules = <Map<String, dynamic>>[
      for (final e in (dnsMap['rules'] as List? ?? const []))
        if (e is Map) Map<String, dynamic>.from(e),
    ];
    route.applySingbox(
      routeRules: rules,
      dnsRules: dnsRules,
      proxyTag: proxyTag,
      processRules: processRules,
      routeMap: routeMap,
    );
    if (skipFakeipAdblock) {
      // The Android hev+socks path intentionally skips the FakeIP server.
      // RoutePolicy still emits its DNS rules, so drop those rules too or
      // sing-box fails to start with "server not found: ads-fakeip".
      dnsRules.removeWhere(
        (rule) => rule['server'] == AdblockNetwork.fakeIpDnsTag,
      );
    }
    if (route.hasAdblock && !skipFakeipAdblock) {
      // Dest on TUN is an IP. FakeIP for ad names so we can reject without SNI.
      rules.insert(0, {
        'ip_cidr': AdblockNetwork.fakeIpCidrs,
        'action': 'reject',
      });
      final servers = <Map<String, dynamic>>[
        for (final e in (dnsMap['servers'] as List? ?? const []))
          if (e is Map) Map<String, dynamic>.from(e),
      ];
      if (!servers.any((s) => s['tag'] == AdblockNetwork.fakeIpDnsTag)) {
        servers.add({
          'type': 'fakeip',
          'tag': AdblockNetwork.fakeIpDnsTag,
          'inet4_range': AdblockNetwork.fakeIp4,
          'inet6_range': AdblockNetwork.fakeIp6,
        });
      }
      dnsMap['servers'] = servers;
    }
    routeMap['rules'] = rules;
    routeMap['final'] = route.finalOutbound(
      '${routeMap['final'] ?? proxyTag}',
      processRules: processRules,
    );
    config['route'] = routeMap;
    if (dnsRules.isNotEmpty || (route.hasAdblock && !skipFakeipAdblock)) {
      if (dnsRules.isNotEmpty) {
        dnsMap['rules'] = dnsRules;
      }
      config['dns'] = dnsMap;
    }
    config['_thujia_route'] = route.toMeta();
  }

  /// Redirect content-site TLS to [AdblockNetwork.mitmListenPort] after SNI sniff.
  /// [nativeCore]: MITM talks back through a local mixed inbound so the
  /// site→mitm rule does not hairpin.
  static void injectYoutubeMitm(
    Map<String, dynamic> config, {
    required bool nativeCore,
    String proxyTag = 'proxy',
  }) {
    final outbounds = <Map<String, dynamic>>[
      for (final e in (config['outbounds'] as List? ?? const []))
        if (e is Map) Map<String, dynamic>.from(e),
    ];
    // Plain direct — override lives on the route rule (sing-box ≥1.13).
    if (!outbounds.any((e) => e['tag'] == AdblockNetwork.mitmOutboundTag)) {
      outbounds.add({'type': 'direct', 'tag': AdblockNetwork.mitmOutboundTag});
    }
    config['outbounds'] = outbounds;

    if (nativeCore) {
      final inbounds = <Map<String, dynamic>>[
        for (final e in (config['inbounds'] as List? ?? const []))
          if (e is Map) Map<String, dynamic>.from(e),
      ];
      if (!inbounds.any((e) => e['tag'] == AdblockNetwork.mitmInboundTag)) {
        inbounds.add({
          'type': 'mixed',
          'tag': AdblockNetwork.mitmInboundTag,
          'listen': '127.0.0.1',
          'listen_port': AdblockNetwork.mitmUpstreamPort,
        });
      }
      config['inbounds'] = inbounds;
    }

    final routeMap = Map<String, dynamic>.from(
      config['route'] is Map ? config['route'] as Map : const {},
    );
    final rules = <Map<String, dynamic>>[
      for (final e in (routeMap['rules'] as List? ?? const []))
        if (e is Map) Map<String, dynamic>.from(e),
    ];
    var insertAt = 0;
    for (var i = 0; i < rules.length; i++) {
      if (rules[i]['action'] == 'sniff') {
        insertAt = i + 1;
        break;
      }
    }
    if (insertAt == 0) {
      rules.insert(0, {'action': 'sniff', 'timeout': '100ms'});
      insertAt = 1;
    }
    if (nativeCore) {
      rules.insert(insertAt, {
        'inbound': [AdblockNetwork.mitmInboundTag],
        'outbound': proxyTag,
      });
    }
    // After geo/adblock rules so «обход» direct wins over YouTube MITM on ya.ru etc.
    rules.add({
      'domain_suffix': AdblockNetwork.mitmHostSuffixes,
      'action': 'route',
      'outbound': AdblockNetwork.mitmOutboundTag,
      'override_address': '127.0.0.1',
      'override_port': AdblockNetwork.mitmListenPort,
    });
    routeMap['rules'] = rules;
    config['route'] = routeMap;
  }

  static String injectYoutubeMitmJson(
    String configJson, {
    required bool nativeCore,
    String proxyTag = 'proxy',
  }) {
    final decoded = jsonDecode(configJson);
    if (decoded is! Map) return configJson;
    final map = Map<String, dynamic>.from(decoded);
    injectYoutubeMitm(map, nativeCore: nativeCore, proxyTag: proxyTag);
    return jsonEncode(map);
  }

  /// Redacts secrets for diagnostics export.
  static String redact(String configJson) {
    return configJson.replaceAllMapped(
      RegExp(
        r'"(password|uuid|private_key|psk|auth|token|pre_shared_key|username)"\s*:\s*"[^"]*"',
        caseSensitive: false,
      ),
      (m) => '"${m[1]}":"***"',
    );
  }
}
