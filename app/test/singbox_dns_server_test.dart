import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:vpn_mastery/features/vpn/singbox_config.dart';
import 'package:vpn_mastery/models/profile.dart';
import 'package:vpn_mastery/services/adblock_catalog.dart';
import 'package:vpn_mastery/services/geo_route.dart';

Profile _trustTunnel() => Profile(
  id: 'tt',
  name: 'TrustTunnel',
  protocol: ProxyProtocol.trusttunnel,
  server: 'example.com',
  serverPort: 443,
  outbound: {
    'type': 'trusttunnel',
    'hostname': 'example.com',
    'addresses': ['example.com:443'],
    'username': 'user',
    'password': 'pass',
  },
);

Map<String, dynamic> _build({required bool androidHevSocks}) {
  final raw = SingboxConfigBuilder.build(
    _trustTunnel(),
    androidHevSocks: androidHevSocks,
    route: const RoutePolicy(adblockDomains: ['ads.example.com']),
  );
  return jsonDecode(raw) as Map<String, dynamic>;
}

void main() {
  test('Android hev path never references a missing FakeIP DNS server', () {
    final config = _build(androidHevSocks: true);
    final dns = config['dns'] as Map<String, dynamic>;
    final servers = (dns['servers'] as List)
        .whereType<Map>()
        .map((s) => s['tag'])
        .toSet();

    for (final rule in (dns['rules'] as List? ?? const []).whereType<Map>()) {
      final server = rule['server'];
      if (server is String && server.isNotEmpty) {
        expect(
          servers,
          contains(server),
          reason: 'DNS rule references missing server $server',
        );
      }
    }
    expect(jsonEncode(config), isNot(contains(AdblockNetwork.fakeIpDnsTag)));
  });

  test('native TUN path keeps the FakeIP server for adblock', () {
    final config = _build(androidHevSocks: false);
    final dns = config['dns'] as Map<String, dynamic>;
    final tags = (dns['servers'] as List)
        .whereType<Map>()
        .map((s) => s['tag'])
        .toSet();

    expect(tags, contains(AdblockNetwork.fakeIpDnsTag));
  });
}
