import 'dart:convert';

import 'package:vpn_mastery/features/subscription/csqtt_uri.dart';
import 'package:vpn_mastery/models/profile.dart';
import 'package:vpn_mastery/services/app_bypass.dart';
import 'package:vpn_mastery/services/geo_route.dart';
import 'package:vpn_mastery/services/tun_tech_options.dart';

class CsqttConfigBuilder {
  static const socksPort = 10815;
  static const udpListenPort = 9010;
  static const probeUdpListenPort = 9210;
  static const probeSocksBasePort = 10835;
  static const tunUdsName = 'csqtt_tun_uds';

  /// Live tunnel keeps UDP :9010. Through-ping uses :9210+ so it cannot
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
    int workers = CsqttUri.defaultWorkers,
    int socksListenPort = socksPort,
    int? udpListenPort,
    bool tunUds = false,
  }) {
    final udp = udpListenPort ?? udpPortForSocks(socksListenPort);
    return [
      '-peer',
      peer,
      '-n',
      '${workers.clamp(9, 126)}',
      '-listen',
      '127.0.0.1:$udp',
      '-vk',
      hashes,
      '-vk-hash-mode',
      'manual',
      '-password',
      password,
      '-vk-auth-mode',
      'vkcalls',
      '-captcha-mode',
      'auto',
      '-obfs',
      'video',
      '-turn-transport',
      'udp',
      '-fingerprint',
      'firefox',
      if (tunUds) ...['-tun-uds', tunUdsName],
      if (!tunUds) ...['-socks', '127.0.0.1:$socksListenPort'],
    ];
  }

  static String build(
    Profile profile, {
    AppBypassMode bypassMode = AppBypassMode.off,
    List<String> bypassPackages = const [],
    TunTechOptions tech = const TunTechOptions(),
    RoutePolicy? route,
    int socksListenPort = socksPort,
    bool tunUds = false,
  }) {
    if (!CsqttUri.isConnectable(profile)) {
      throw StateError('CSQTT profile missing peer/hashes/password');
    }
    final policy = route ??
        RoutePolicy(bypassMode: bypassMode, packages: bypassPackages);
    final ob = profile.outbound;
    final udp = udpPortForSocks(socksListenPort);
    return jsonEncode({
      'peer': '${ob['peer']}'.trim(),
      'hashes': '${ob['hashes']}'.trim(),
      'password': '${ob['password']}'.trim(),
      'workers': ob['workers'] is int
          ? ob['workers']
          : int.tryParse('${ob['workers'] ?? ''}') ?? CsqttUri.defaultWorkers,
      'socks_port': socksListenPort,
      'udp_listen_port': udp,
      if (tunUds) 'tun_uds': tunUdsName,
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
