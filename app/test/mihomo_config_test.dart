import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:vpn_mastery/features/vpn/mihomo_config.dart';
import 'package:vpn_mastery/models/profile.dart';
import 'package:vpn_mastery/services/adblock_catalog.dart';
import 'package:vpn_mastery/services/geo_route.dart';
import 'package:vpn_mastery/services/geodata_catalog.dart';
import 'package:vpn_mastery/services/tun_tech_options.dart';

Profile _profile(
  ProxyProtocol protocol, {
  Map<String, dynamic>? outbound,
}) =>
    Profile(
      id: '1',
      name: 'test',
      protocol: protocol,
      server: 'example.com',
      serverPort: 443,
      outbound: outbound ??
          {
            'type': protocol.name,
            'server': 'example.com',
            'server_port': 443,
            'uuid': '11111111-1111-1111-1111-111111111111',
            'password': 'secret',
            'method': 'aes-128-gcm',
            'tls': {'enabled': true, 'server_name': 'example.com'},
          },
    );

void main() {
  test('mihomo config is socks sidecar without tun', () {
    final json = MihomoConfigBuilder.build(_profile(ProxyProtocol.vless));
    final map = jsonDecode(json) as Map<String, dynamic>;
    expect(map['socks-port'], MihomoConfigBuilder.socksPort);
    expect(map['bind-address'], '127.0.0.1');
    expect(map['external-controller'], '');
    expect((map['tun'] as Map)['enable'], isFalse);
    expect(json, contains('"type":"vless"'));
    expect(json, contains('"uuid":"11111111-1111-1111-1111-111111111111"'));
    expect(json, isNot(contains('"tun":{"enable":true}')));
  });

  test('mihomo maps vmess ws and reality', () {
    final json = MihomoConfigBuilder.build(
      _profile(
        ProxyProtocol.vmess,
        outbound: {
          'type': 'vmess',
          'server': 'example.com',
          'server_port': 443,
          'uuid': '11111111-1111-1111-1111-111111111111',
          'security': 'auto',
          'transport': {'type': 'ws', 'path': '/ray'},
          'tls': {
            'enabled': true,
            'server_name': 'cdn.example.com',
            'utls': {'enabled': true, 'fingerprint': 'chrome'},
            'reality': {
              'enabled': true,
              'public_key': 'abc',
              'short_id': '12',
            },
          },
        },
      ),
    );
    expect(json, contains('"network":"ws"'));
    expect(json, contains('"path":"/ray"'));
    expect(json, contains('"servername":"cdn.example.com"'));
    expect(json, contains('"client-fingerprint":"chrome"'));
    expect(json, contains('"public-key":"abc"'));
  });

  test('mihomo maps hysteria2 obfs', () {
    final json = MihomoConfigBuilder.build(
      _profile(
        ProxyProtocol.hysteria2,
        outbound: {
          'type': 'hysteria2',
          'server': 'example.com',
          'server_port': 443,
          'password': 'pw',
          'obfs': {'type': 'salamander', 'password': 'obfs-pw'},
          'tls': {'enabled': true, 'server_name': 'example.com'},
        },
      ),
    );
    expect(json, contains('"type":"hysteria2"'));
    expect(json, contains('"obfs":"salamander"'));
    expect(json, contains('"obfs-password":"obfs-pw"'));
  });

  test('mihomo json keeps raw slashes for yaml parsers', () {
    final json = MihomoConfigBuilder.build(
      _profile(ProxyProtocol.wireguard, outbound: {
        'type': 'wireguard',
        'server': 'example.com',
        'server_port': 51820,
        'private_key': 'priv',
        'peer_public_key': 'pub',
        'local_address': ['10.0.0.2/32'],
      }),
      tech: const TunTechOptions(allowLan: true),
    );
    expect(json, contains('10.0.0.2/32'));
    expect(json, contains('0.0.0.0/8'));
    expect(json, isNot(contains(r'\/')));
  });

  test('mihomo strip removes thujia keys', () {
    final json = MihomoConfigBuilder.build(
      _profile(ProxyProtocol.trojan),
      tech: const TunTechOptions(trafficTrace: true),
    );
    expect(json, contains('_thujia_tun'));
    final stripped = MihomoConfigBuilder.stripClientKeysJson(json);
    expect(stripped, isNot(contains('_thujia_')));
    expect(stripped, contains('"type":"trojan"'));
  });

  test('mihomo redact hides secrets', () {
    final redacted = MihomoConfigBuilder.redact(
      MihomoConfigBuilder.build(_profile(ProxyProtocol.trojan)),
    );
    expect(redacted, contains('"password":"***"'));
    expect(redacted, isNot(contains('"password":"secret"')));
  });

  test('mihomo injects DOMAIN-SUFFIX REJECT for adblock', () {
    AdblockCatalog.resetForTest(domains: const ['doubleclick.net']);
    final json = MihomoConfigBuilder.build(
      _profile(ProxyProtocol.vless),
      route: RoutePolicy(
        adblockEnabled: true,
        adblockDomains: AdblockCatalog.domains,
      ),
    );
    expect(json, contains('DOMAIN-SUFFIX,doubleclick.net,REJECT'));
    expect(json, contains('MATCH,PROXY'));
    AdblockCatalog.resetForTest();
  });

  test('mihomo geodata adds GEOIP DIRECT before MATCH', () {
    GeodataCatalog.resetForTest(dir: '/tmp/geodata', ready: true);
    final json = MihomoConfigBuilder.build(
      _profile(ProxyProtocol.vless),
      route: const RoutePolicy(
        geoId: 'russia',
        geoRoutingMode: GeoRoutingMode.geodata,
        geodataDir: '/tmp/geodata',
      ),
    );
    expect(json, contains('GEOIP,RU,DIRECT'));
    expect(json, contains('"geodata-mode":true'));
    GeodataCatalog.resetForTest();
  });

  test('mihomo buildProbe is socks without thujia keys', () {
    final json =
        jsonDecode(
              MihomoConfigBuilder.buildProbe(
                _profile(ProxyProtocol.vless),
                listenPort: 18790,
              ),
            )
            as Map<String, dynamic>;
    expect(json['socks-port'], 18790);
    expect(json.keys.where((k) => k.startsWith('_thujia')), isEmpty);
  });
}
