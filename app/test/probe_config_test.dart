import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:vpn_mastery/features/vpn/singbox_config.dart';
import 'package:vpn_mastery/features/vpn/xray_config.dart';
import 'package:vpn_mastery/models/profile.dart';
import 'package:vpn_mastery/services/tun_tech_options.dart';

Profile _vless() => Profile(
  id: '1',
  name: 'test',
  protocol: ProxyProtocol.vless,
  server: 'example.com',
  serverPort: 443,
  outbound: {
    'type': 'vless',
    'server': 'example.com',
    'server_port': 443,
    'uuid': '11111111-1111-1111-1111-111111111111',
    'tls': {'enabled': true, 'server_name': 'example.com'},
  },
);

void main() {
  test('xray buildProbe has no _thujia keys', () {
    final json =
        jsonDecode(XrayConfigBuilder.buildProbe(_vless(), listenPort: 18765))
            as Map<String, dynamic>;
    expect(json.keys.where((k) => k.startsWith('_thujia')), isEmpty);
    final rules = (json['routing'] as Map)['rules'] as List;
    expect(rules, isNotEmpty);
  });

  test('singbox wireguard probe batch uses endpoints not outbounds', () {
    final a = {
      'server': 'a.example',
      'server_port': 51820,
      'private_key': 'priv-a',
      'peer_public_key': 'pub-a',
      'local_address': '10.0.0.2/32',
    };
    final b = {
      'server': 'b.example',
      'server_port': 51821,
      'private_key': 'priv-b',
      'peer_public_key': 'pub-b',
      'local_address': '10.0.0.2/32',
    };
    final json = jsonDecode(
          SingboxConfigBuilder.buildWireGuardProbeBatch([a, b], basePort: 18850),
        )
        as Map<String, dynamic>;
    final endpoints = json['endpoints'] as List;
    final inbounds = json['inbounds'] as List;
    final outbounds = json['outbounds'] as List;
    expect(inbounds, hasLength(2));
    expect(endpoints, hasLength(2));
    expect(
      outbounds.where((e) => e is Map && e['type'] == 'wireguard'),
      isEmpty,
    );
    expect((endpoints[0] as Map)['tag'], 'proxy-0');
    expect((endpoints[1] as Map)['tag'], 'proxy-1');
    expect((inbounds[0] as Map)['listen_port'], 18850);
    // The server-assigned tunnel address must survive: WireGuard servers drop
    // packets whose source is outside the peer's AllowedIPs.
    expect((endpoints[0] as Map)['address'], ['10.0.0.2/32']);
    expect((endpoints[1] as Map)['address'], ['10.0.0.2/32']);
  });

  test('singbox wireguard single probe routes HTTP inbound to endpoint', () {
    final json = jsonDecode(
          SingboxConfigBuilder.buildWireGuardProbe({
            'server': 'wg.example',
            'server_port': 51820,
            'private_key': 'priv',
            'peer_public_key': 'pub',
            'local_address': '10.0.0.2/32',
          }, listenPort: 18800),
        )
        as Map<String, dynamic>;
    final route = json['route'] as Map;
    expect(route['final'], 'proxy');
    expect(route['default_domain_resolver'], 'local');
    final inbounds = json['inbounds'] as List;
    expect((inbounds.single as Map)['type'], 'mixed');
    expect((json['endpoints'] as List).single, containsPair('tag', 'proxy'));
  });

  test('xray buildProbeBatch wires each inbound to its own outbound', () {
    final a = _vless();
    final b = Profile(
      id: '2',
      name: 'b',
      protocol: ProxyProtocol.trojan,
      server: 'b.example',
      serverPort: 443,
      outbound: {
        'type': 'trojan',
        'server': 'b.example',
        'server_port': 443,
        'password': 'p',
        'tls': {'enabled': true, 'server_name': 'b.example'},
      },
    );
    final vmess = Profile(
      id: '3',
      name: 'vmess',
      protocol: ProxyProtocol.vmess,
      server: 'v.example',
      serverPort: 443,
      outbound: {
        'type': 'vmess',
        'server': 'v.example',
        'server_port': 443,
        'uuid': '11111111-1111-1111-1111-111111111111',
        'security': 'auto',
      },
    );
    final json = jsonDecode(
          XrayConfigBuilder.buildProbeBatch([a, b, vmess], basePort: 18765),
        )
        as Map<String, dynamic>;
    final inbounds = json['inbounds'] as List;
    final outbounds = json['outbounds'] as List;
    final rules = (json['routing'] as Map)['rules'] as List;
    expect(inbounds, hasLength(3));
    expect(outbounds.where((e) => (e as Map)['tag'] == 'proxy-0'), isNotEmpty);
    expect(outbounds.where((e) => (e as Map)['tag'] == 'proxy-1'), isNotEmpty);
    expect(outbounds.where((e) => (e as Map)['tag'] == 'proxy-2'), isNotEmpty);
    // Freedom direct must be first so DNS/dials do not hairpin via proxy-0.
    expect((outbounds.first as Map)['tag'], 'direct');
    expect((outbounds.first as Map)['protocol'], 'freedom');
    final dnsServers = (json['dns'] as Map)['servers'] as List;
    expect(dnsServers.first, '8.8.8.8');
    expect(dnsServers.contains('localhost'), isFalse);
    expect(rules, hasLength(3));
    expect((inbounds[0] as Map)['port'], 18765);
    expect((inbounds[1] as Map)['port'], 18766);
    final vmessOut = outbounds.cast<dynamic>().whereType<Map>().firstWhere(
      (e) => e['tag'] == 'proxy-2',
    );
    final users =
        (((vmessOut['settings'] as Map)['vnext'] as List).first as Map)['users']
            as List;
    expect((users.first as Map)['packetEncoding'], 'xudp');
  });

  test('singbox buildProbeBatch resolves over TCP for AWG-safe DNS', () {
    final a = _vless();
    final b = Profile(
      id: '2',
      name: 'hy2',
      protocol: ProxyProtocol.hysteria2,
      server: 'h.example',
      serverPort: 443,
      outbound: {
        'type': 'hysteria2',
        'server': 'h.example',
        'server_port': 443,
        'password': 'p',
      },
    );
    final json = jsonDecode(
          SingboxConfigBuilder.buildProbeBatch([a, b], basePort: 18820),
        )
        as Map<String, dynamic>;
    final dns = json['dns'] as Map;
    final servers = dns['servers'] as List;
    expect(servers, isNotEmpty);
    expect(
      servers.any((e) => e is Map && e['type'] == 'local'),
      isFalse,
    );
    expect(
      servers.any(
        (e) => e is Map && e['type'] == 'tcp' && e['server'] == '1.1.1.1',
      ),
      isTrue,
    );
    expect((json['route'] as Map)['final'], 'direct');
  });

  test('singbox buildProbe disables auto_detect_interface', () {
    final json =
        jsonDecode(
              SingboxConfigBuilder.buildProbe(_vless(), listenPort: 18766),
            )
            as Map<String, dynamic>;
    expect(json.keys.where((k) => k.startsWith('_thujia')), isEmpty);
    expect((json['route'] as Map)['auto_detect_interface'], isFalse);
  });

  test('naive hev config strips route meta from libbox json', () {
    final json =
        jsonDecode(
              SingboxConfigBuilder.build(
                Profile(
                  id: 'n',
                  name: 'naive',
                  protocol: ProxyProtocol.naive,
                  server: 'n.example.com',
                  serverPort: 443,
                  outbound: {
                    'type': 'naive',
                    'server': 'n.example.com',
                    'server_port': 443,
                    'username': 'u',
                    'password': 'p',
                  },
                ),
                packageBypass: false,
                androidHevSocks: true,
              ),
            )
            as Map<String, dynamic>;
    expect(json.containsKey('_thujia_route'), isTrue);
    final stripped = Map<String, dynamic>.from(json)
      ..removeWhere((k, _) => k.startsWith('_thujia'));
    expect(stripped.containsKey('_thujia_route'), isFalse);
    final dns = json['dns'] as Map?;
    if (dns != null) {
      final servers = dns['servers'] as List? ?? const [];
      final hasFakeIp = servers.any(
        (e) => e is Map && e['type'] == 'fakeip',
      );
      expect(hasFakeIp, isFalse);
    }
  });

  test('xray connect config keeps _thujia_route for strip on native', () {
    final json =
        jsonDecode(
              XrayConfigBuilder.build(
                _vless(),
                tech: const TunTechOptions(allowLan: true),
              ),
            )
            as Map<String, dynamic>;
    expect(json['_thujia_route'], isA<Map>());
  });

  test('xray fragment writes freedom dialerProxy outbound', () {
    final json =
        jsonDecode(
              XrayConfigBuilder.build(
                _vless(),
                tech: const TunTechOptions(useFragment: true),
              ),
            )
            as Map<String, dynamic>;
    final outbounds = json['outbounds'] as List;
    expect(
      outbounds.any(
        (e) =>
            e is Map &&
            e['tag'] == 'frag' &&
            e['protocol'] == 'freedom' &&
            e['settings'] is Map &&
            (e['settings'] as Map)['fragment'] is Map &&
            ((e['settings'] as Map)['fragment'] as Map)['packets'] ==
                'tlshello',
      ),
      isTrue,
    );
    final proxy = outbounds.cast<dynamic>().whereType<Map>().firstWhere(
      (e) => e['tag'] == 'proxy',
    );
    final stream = proxy['streamSettings'] as Map;
    expect((stream['sockopt'] as Map)['dialerProxy'], 'frag');
  });
}
