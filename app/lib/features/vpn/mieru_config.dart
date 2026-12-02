import 'dart:convert';
import 'dart:io';

import 'package:vpn_mastery/models/profile.dart';
import 'package:vpn_mastery/services/app_bypass.dart';
import 'package:vpn_mastery/services/geo_route.dart';
import 'package:vpn_mastery/services/local_proxy_auth.dart';
import 'package:vpn_mastery/services/tun_tech_options.dart';

/// JSON for official `mieru run` (`MIERU_CONFIG_JSON_FILE`) and the embedded
/// `mieru` sing-box outbound (`profile_json`).
class MieruConfigBuilder {
  static const socksPort = 10811;

  /// 0 disables the unauthenticated local management RPC. The mobile app owns
  /// the process lifecycle and never talks to that RPC.
  static const rpcPort = 0;

  /// Flat outbound schema used by sing-box-extended (`type: mieru`).
  /// The old `profile_json` form only exists in the Thujia upstream patch.
  static Map<String, dynamic> outbound(Profile profile) {
    final ob = profile.outbound;
    final host = '${ob['server'] ?? profile.server}'.trim();
    final user = '${ob['username'] ?? ''}'.trim();
    final pass = '${ob['password'] ?? ''}';
    if (user.isEmpty || pass.isEmpty || host.isEmpty) {
      throw StateError('mieru profile missing username/password/server');
    }
    final extraPorts = ob['server_ports'];
    final ports = <String>[];
    if (extraPorts is List) {
      for (final raw in extraPorts) {
        final s = '$raw'.trim();
        if (s.isNotEmpty) ports.add(s);
      }
    }
    if (ports.isEmpty) ports.add('${profile.serverPort}');
    // sing-box-extended's server_ports entries must be "start-end" ranges.
    // The primary server_port already covers the first plain port.
    final portRanges = <String>[];
    for (final raw in ports) {
      if (raw == '${profile.serverPort}') continue;
      portRanges.add(raw.contains('-') ? raw : '$raw-$raw');
    }
    final mtu = ob['mtu'] is int
        ? ob['mtu'] as int
        : int.tryParse('${ob['mtu'] ?? ''}') ?? 1400;
    final transport = '${ob['transport'] ?? 'TCP'}'.trim().toUpperCase();
    return {
      'type': 'mieru',
      'server': host,
      'server_port': profile.serverPort,
      if (portRanges.isNotEmpty) 'server_ports': portRanges,
      'transport': transport == 'UDP' ? 'UDP' : 'TCP',
      'username': user,
      'password': pass,
      'multiplexing': '${ob['multiplexing'] ?? 'MULTIPLEXING_LOW'}'.trim(),
      'mtu': mtu.clamp(1280, 1400),
      'handshake_mode': '${ob['handshake_mode'] ?? 'HANDSHAKE_STANDARD'}'.trim(),
      if ('${ob['traffic_pattern'] ?? ''}'.trim().isNotEmpty)
        'traffic_pattern': '${ob['traffic_pattern']}'.trim(),
    };
  }

  /// Probe uses [socksListenPort] so it does not collide with a live tunnel.
  static String build(
    Profile profile, {
    AppBypassMode bypassMode = AppBypassMode.off,
    List<String> bypassPackages = const [],
    TunTechOptions tech = const TunTechOptions(),
    RoutePolicy? route,
    int socksListenPort = socksPort,
    int rpcListenPort = rpcPort,
  }) {
    final policy =
        route ?? RoutePolicy(bypassMode: bypassMode, packages: bypassPackages);
    final ob = profile.outbound;
    final user = '${ob['username'] ?? ''}'.trim();
    final pass = '${ob['password'] ?? ''}';
    final host = '${ob['server'] ?? profile.server}'.trim();
    if (user.isEmpty || pass.isEmpty || host.isEmpty) {
      throw StateError('mieru profile missing username/password/server');
    }
    final bindings = <Map<String, dynamic>>[];
    final extraPorts = ob['server_ports'];
    if (extraPorts is List && extraPorts.isNotEmpty) {
      for (final raw in extraPorts) {
        final s = '$raw'.trim();
        if (s.isEmpty) continue;
        bindings.add(_binding(s, '${ob['transport'] ?? 'TCP'}'));
      }
    }
    if (bindings.isEmpty) {
      bindings.add(
        _binding('${profile.serverPort}', '${ob['transport'] ?? 'TCP'}'),
      );
    }
    final isIp = InternetAddress.tryParse(host) != null;
    final mux = '${ob['multiplexing'] ?? 'MULTIPLEXING_LOW'}'.trim();
    final handshake = '${ob['handshake_mode'] ?? 'HANDSHAKE_STANDARD'}'.trim();
    final mtu = ob['mtu'] is int
        ? ob['mtu'] as int
        : int.tryParse('${ob['mtu'] ?? ''}') ?? 1400;
    return jsonEncode({
      'profiles': [
        {
          'profileName': 'default',
          'user': {'name': user, 'password': pass},
          'servers': [
            {
              if (isIp) 'ipAddress': host else 'domainName': host,
              if (isIp) 'domainName': '' else 'ipAddress': '',
              'portBindings': bindings,
            },
          ],
          'mtu': mtu.clamp(1280, 1400),
          'multiplexing': {'level': mux.isEmpty ? 'MULTIPLEXING_LOW' : mux},
          'handshakeMode': handshake.isEmpty ? 'HANDSHAKE_STANDARD' : handshake,
        },
      ],
      'activeProfile': 'default',
      'rpcPort': rpcListenPort,
      'socks5Port': socksListenPort,
      'loggingLevel': tech.verboseLogs ? 'DEBUG' : 'INFO',
      'socks5ListenLAN': false,
      if (LocalProxyAuth.current != null)
        'socks5Authentication': [
          {
            'user': LocalProxyAuth.current!.username,
            'password': LocalProxyAuth.current!.password,
          },
        ],
      if (policy.bypassMode != AppBypassMode.off && policy.packages.isNotEmpty)
        '_thujia_bypass': {
          'mode': policy.bypassMode.name,
          'packages': policy.packages,
        },
      '_thujia_tun': {'mtu': tech.mtu},
      '_thujia_route': policy.toMeta(),
      if (tech.verboseLogs) '_thujia_trace': true,
    });
  }

  static Map<String, dynamic> _binding(String portOrRange, String transport) {
    final proto = transport.toUpperCase() == 'UDP' ? 'UDP' : 'TCP';
    if (portOrRange.contains('-')) {
      return {'portRange': portOrRange, 'protocol': proto};
    }
    final p = int.tryParse(portOrRange) ?? 20100;
    return {'port': p, 'protocol': proto};
  }

  static String redact(String json) {
    return json.replaceAllMapped(
      RegExp(r'("password"\s*:\s*")[^"]*(")'),
      (m) => '${m[1]}***${m[2]}',
    );
  }
}
