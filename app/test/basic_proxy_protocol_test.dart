import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vpn_mastery/features/subscription/subscription_parser.dart';
import 'package:vpn_mastery/features/subscription/uri_parsers.dart';
import 'package:vpn_mastery/features/vpn/core_router.dart';
import 'package:vpn_mastery/features/vpn/mihomo_config.dart';
import 'package:vpn_mastery/features/vpn/singbox_config.dart';
import 'package:vpn_mastery/models/profile.dart';
import 'package:vpn_mastery/services/ping_service.dart';
import 'package:vpn_mastery/services/app_state.dart';

void main() {
  test(
    'add subscription imports HTTP CONNECT link as a local profile',
    () async {
      SharedPreferences.setMockInitialValues({});
      final state = AppState();
      await state.addSubscription(
        'https://bob:secret@proxy.example:443',
        name: 'Office',
      );
      expect(state.subscriptions, hasLength(1));
      expect(state.subscriptions.single.isLocal, isTrue);
      expect(state.subscriptions.single.name, 'Office');
      expect(
        state.subscriptions.single.profiles.single.protocol,
        ProxyProtocol.httpProxy,
      );
      state.dispose();
    },
  );

  test('SOCKS5 share link keeps credentials and uses TCP by default', () {
    final profile = UriParsers.parseShareLink(
      'socks5://alice:p%40ss%3Aword@proxy.example:1080#Office',
      id: 'socks',
    )!;
    expect(profile.protocol, ProxyProtocol.socks5);
    expect(profile.name, 'Office');
    expect(profile.outbound['username'], 'alice');
    expect(profile.outbound['password'], 'p@ss:word');
    expect(profile.outbound['network'], 'tcp');
    expect(CoreRouter.resolve(profile).core, VpnCoreId.singbox);
    expect(
      CoreRouter.resolve(profile, preference: VpnCorePreference.mihomo).core,
      VpnCoreId.mihomo,
    );
    expect(SingboxConfigBuilder.supportsUdpRelay(profile), isFalse);
    expect(PingService.canProbeThrough(profile), isTrue);

    final config = jsonDecode(SingboxConfigBuilder.build(profile)) as Map;
    final outbounds = config['outbounds'] as List;
    final proxy = outbounds.cast<Map>().firstWhere((o) => o['tag'] == 'proxy');
    expect(proxy['type'], 'socks');
    expect(proxy['version'], '5');
    expect(proxy['password'], 'p@ss:word');
  });

  test('SOCKS5 UDP is explicit and malformed links are rejected', () {
    final profile = UriParsers.parseShareLink(
      'socks5h://proxy.example:1080?udp=1',
      id: 'udp',
    )!;
    expect(profile.outbound.containsKey('network'), isFalse);
    expect(SingboxConfigBuilder.supportsUdpRelay(profile), isTrue);
    expect(
      UriParsers.parseShareLink(
        'socks5://proxy.example',
        id: 'default',
      )!.serverPort,
      1080,
    );
    expect(
      UriParsers.parseShareLink('socks5://alice@proxy.example:1080', id: 'bad'),
      isNull,
    );
  });

  test('HTTP CONNECT share links require explicit proxy intent', () {
    final profile = UriParsers.parseShareLink(
      'https://bob:p%40ss@proxy.example:443?sni=front.example#Office',
      id: 'http',
    )!;
    expect(profile.protocol, ProxyProtocol.httpProxy);
    expect(profile.outbound['username'], 'bob');
    expect(profile.outbound['password'], 'p@ss');
    expect((profile.outbound['tls'] as Map)['server_name'], 'front.example');
    expect(CoreRouter.resolve(profile).core, VpnCoreId.singbox);
    expect(
      UriParsers.parseShareLink('https://example.com/sub', id: 'site'),
      isNull,
    );
    expect(
      UriParsers.parseShareLink(
        'https://t.me/proxy?server=proxy.example&port=443',
        id: 'telegram',
      ),
      isNull,
    );
    expect(
      UriParsers.parseShareLink(
        'http://proxy.example:8080?proxy=1',
        id: 'open',
      )!.protocol,
      ProxyProtocol.httpProxy,
    );
  });

  test('HTTP CONNECT never advertises UDP relay', () {
    final profile = Profile(
      id: 'http-udp',
      name: 'HTTP CONNECT',
      protocol: ProxyProtocol.httpProxy,
      server: 'proxy.example',
      serverPort: 443,
      outbound: const {
        'type': 'http',
        'server': 'proxy.example',
        'server_port': 443,
        'network': 'udp',
        'transport': {'type': 'ws'},
      },
    );
    expect(SingboxConfigBuilder.supportsUdpRelay(profile), isFalse);
  });

  test('Shadowsocks and Hysteria2 relay UDP unless limited to TCP', () {
    for (final protocol in [
      ProxyProtocol.shadowsocks,
      ProxyProtocol.hysteria2,
    ]) {
      Profile makeProfile(Map<String, dynamic> outbound) => Profile(
        id: protocol.name,
        name: protocol.name,
        protocol: protocol,
        server: 'proxy.example',
        serverPort: 443,
        outbound: outbound,
      );

      expect(
        SingboxConfigBuilder.supportsUdpRelay(makeProfile(const {})),
        isTrue,
        reason: protocol.name,
      );
      expect(
        SingboxConfigBuilder.supportsUdpRelay(
          makeProfile(const {'network': 'tcp'}),
        ),
        isFalse,
        reason: '${protocol.name} restricted to TCP',
      );
    }
  });

  test('Clash SOCKS5 and HTTPS CONNECT nodes use sing-box', () {
    const yaml = '''
proxies:
  - name: Socks
    type: socks5
    server: socks.example
    port: 1080
    username: alice
    password: secret
    udp: true
  - name: Connect
    type: http
    server: http.example
    port: 443
    username: bob
    password: secret2
    tls: true
''';
    final profiles = SubscriptionParser.parse(yaml);
    expect(profiles, hasLength(2));
    expect(profiles[0].protocol, ProxyProtocol.socks5);
    expect(profiles[0].outbound['type'], 'socks');
    expect(SingboxConfigBuilder.supportsUdpRelay(profiles[0]), isTrue);
    expect(profiles[1].protocol, ProxyProtocol.httpProxy);
    expect(profiles[1].outbound['type'], 'http');
    expect((profiles[1].outbound['tls'] as Map)['enabled'], isTrue);
    expect(CoreRouter.resolve(profiles[1]).core, VpnCoreId.singbox);
  });

  test('sing-box JSON SOCKS outbound is imported', () {
    final profiles = SubscriptionParser.parse(
      '{"outbounds":[{"type":"socks","tag":"Proxy","server":"proxy.example","server_port":1080,"version":"5"}]}',
    );
    expect(profiles, hasLength(1));
    expect(profiles.single.protocol, ProxyProtocol.socks5);
    expect(profiles.single.outbound['type'], 'socks');
    final unsupportedVersion = SubscriptionParser.parse(
      '{"type":"socks","server":"proxy.example","server_port":1080,"version":"4"}',
    ).single;
    expect(CoreRouter.resolve(unsupportedVersion).isOk, isFalse);
  });

  test('Mihomo sidecar maps SOCKS5 and HTTPS CONNECT credentials', () {
    final socks = UriParsers.parseShareLink(
      'socks5://alice:secret@proxy.example:1080',
      id: 'socks',
    )!;
    final socksConfig = jsonDecode(MihomoConfigBuilder.build(socks)) as Map;
    expect(
      MihomoConfigBuilder.supportsUdpRelay(jsonEncode(socksConfig)),
      isFalse,
    );
    final socksProxy = (socksConfig['proxies'] as List).single as Map;
    expect(socksProxy['type'], 'socks5');
    expect(socksProxy['username'], 'alice');
    expect(socksProxy['password'], 'secret');
    expect(socksProxy['udp'], isFalse);

    const yaml = '''
proxies:
  - name: HTTPS
    type: http
    server: proxy.example
    port: 443
    username: bob
    password: secret2
    tls: true
    sni: proxy.example
''';
    final http = SubscriptionParser.parse(yaml).single;
    final httpConfig = jsonDecode(MihomoConfigBuilder.build(http)) as Map;
    expect(
      MihomoConfigBuilder.supportsUdpRelay(jsonEncode(httpConfig)),
      isFalse,
    );
    final httpProxy = (httpConfig['proxies'] as List).single as Map;
    expect(httpProxy['type'], 'http');
    expect(httpProxy['username'], 'bob');
    expect(httpProxy['password'], 'secret2');
    expect(httpProxy['tls'], isTrue);
    expect(httpProxy['sni'], 'proxy.example');
    expect(httpProxy.containsKey('udp'), isFalse);
    expect(
      CoreRouter.resolve(http, preference: VpnCorePreference.mihomo).core,
      VpnCoreId.mihomo,
    );
    expect(
      MihomoConfigBuilder.supportsUdpRelay(
        '{"proxies":[{"type":"socks5","udp":true}]}',
      ),
      isTrue,
    );
  });
}
