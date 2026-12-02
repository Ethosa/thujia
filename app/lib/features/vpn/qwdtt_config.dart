import 'dart:convert';

import 'package:vpn_mastery/features/subscription/qwdtt_uri.dart';
import 'package:vpn_mastery/models/profile.dart';
import 'package:vpn_mastery/services/app_bypass.dart';
import 'package:vpn_mastery/services/geo_route.dart';
import 'package:vpn_mastery/services/local_proxy_auth.dart';
import 'package:vpn_mastery/services/tun_tech_options.dart';

class QwdttConfigBuilder {
  static const socksPort = 10812;
  static const udpListenPort = 9000;
  static const probeUdpListenPort = 9100;
  static const probeSocksBasePort = 10822;

  /// Live tunnel keeps UDP :9000. Through-ping uses :9100+ so it cannot
  /// steal the bind (Windows has no SO_REUSEADDR on this socket).
  static int udpPortForSocks(int socksListenPort) {
    if (socksListenPort == socksPort) return udpListenPort;
    final slot = socksListenPort - probeSocksBasePort;
    if (slot >= 0 && slot < 32) return probeUdpListenPort + slot;
    return probeUdpListenPort;
  }

  static List<String> cliArgs({
    required String peer,
    required String hashes,
    required String password,
    int workers = 16,
    int socksListenPort = socksPort,
    int? udpListenPort,
  }) {
    final udp = udpListenPort ?? udpPortForSocks(socksListenPort);
    return [
      '-mode',
      'socks',
      '-socks',
      '127.0.0.1:$socksListenPort',
      '-listen',
      '127.0.0.1:$udp',
      '-peer',
      peer,
      '-vk',
      hashes,
      '-password',
      password,
      '-n',
      '${workers.clamp(4, 108)}',
      '-vk-auth',
      'anonymous',
      '-captcha-mode',
      'auto',
      if (LocalProxyAuth.current != null) ...{
        '-socks-auth',
        '-socks-user',
        LocalProxyAuth.current!.username,
        '-socks-pass',
        LocalProxyAuth.current!.password,
      },
    ];
  }

  static String build(
    Profile profile, {
    AppBypassMode bypassMode = AppBypassMode.off,
    List<String> bypassPackages = const [],
    TunTechOptions tech = const TunTechOptions(),
    RoutePolicy? route,
    int socksListenPort = socksPort,
  }) {
    if (!QwdttUri.isConnectable(profile)) {
      throw StateError('qWDTT profile missing peer/hashes/password');
    }
    final policy =
        route ?? RoutePolicy(bypassMode: bypassMode, packages: bypassPackages);
    final ob = profile.outbound;
    final udp = udpPortForSocks(socksListenPort);
    return jsonEncode({
      'peer': '${ob['peer']}'.trim(),
      'hashes': '${ob['hashes']}'.trim(),
      'password': '${ob['password']}'.trim(),
      'workers': ob['workers'] is int
          ? ob['workers']
          : int.tryParse('${ob['workers'] ?? ''}') ?? 16,
      'socks_port': socksListenPort,
      'udp_listen_port': udp,
      if (LocalProxyAuth.current != null)
        '_thujia_socks_auth': {
          'username': LocalProxyAuth.current!.username,
          'password': LocalProxyAuth.current!.password,
        },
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

  static String redact(String json) {
    return json
        .replaceAllMapped(
          RegExp(r'("password"\s*:\s*")[^"]*(")'),
          (m) => '${m[1]}***${m[2]}',
        )
        .replaceAllMapped(
          RegExp(r'("hashes"\s*:\s*")[^"]*(")'),
          (m) => '${m[1]}***${m[2]}',
        );
  }
}
