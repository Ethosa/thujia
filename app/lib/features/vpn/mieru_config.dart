import 'dart:convert';
import 'dart:io';

import 'package:vpn_mastery/models/profile.dart';
import 'package:vpn_mastery/services/app_bypass.dart';
import 'package:vpn_mastery/services/geo_route.dart';
import 'package:vpn_mastery/services/tun_tech_options.dart';

/// JSON for official `mieru run` (`MIERU_CONFIG_JSON_FILE`).
class MieruConfigBuilder {
  static const socksPort = 10811;
  static const rpcPort = 8964;

  /// Probe uses [socksListenPort]/[rpcListenPort] so it does not collide with a live tunnel.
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
