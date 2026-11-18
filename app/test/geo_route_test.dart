import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:vpn_mastery/features/vpn/singbox_config.dart';
import 'package:vpn_mastery/features/vpn/xray_config.dart';
import 'package:vpn_mastery/models/profile.dart';
import 'package:vpn_mastery/services/adblock_catalog.dart';
import 'package:vpn_mastery/services/app_bypass.dart';
import 'package:vpn_mastery/services/geo_route.dart';
import 'package:vpn_mastery/services/geodata_catalog.dart';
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
  test('geodata mode xray uses geosite and geoip rules', () {
    GeodataCatalog.resetForTest(dir: '/tmp/geodata', ready: true);
    final json =
        jsonDecode(
              XrayConfigBuilder.build(
                _vless(),
                tech: const TunTechOptions(allowLan: true),
                route: RoutePolicy(
                  geoId: 'russia',
                  geoRoutingMode: GeoRoutingMode.geodata,
                  geodataDir: '/tmp/geodata',
                  geoDomains: GeoRouteCatalog.builtins
                      .firstWhere((e) => e.id == 'russia')
                      .domains,
                ),
              ),
            )
            as Map<String, dynamic>;
    final rules = (json['routing'] as Map)['rules'] as List;
    expect((json['routing'] as Map)['domainStrategy'], 'IPIfNonMatch');
    expect(
      rules.any(
        (e) =>
            e is Map &&
            e['outboundTag'] == 'direct' &&
            e['domain'] is List &&
            (e['domain'] as List).contains('geosite:ru-available-only-inside'),
      ),
      isTrue,
    );
    expect(
      rules.any(
        (e) =>
            e is Map &&
            e['outboundTag'] == 'direct' &&
            e['ip'] is List &&
            (e['ip'] as List).contains('geoip:ru'),
      ),
      isTrue,
    );
    expect(
      rules.any(
        (e) =>
            e is Map &&
            e['outboundTag'] == 'direct' &&
            e['domain'] is List &&
            (e['domain'] as List).contains('domain:yandex.ru'),
      ),
      isTrue,
    );
    GeodataCatalog.resetForTest();
  });

  test('android xray geo=russia uses suffixes not geosite tags', () {
    GeodataCatalog.resetForTest(dir: '/tmp/geodata', ready: true);
    final json =
        jsonDecode(
              XrayConfigBuilder.build(
                _vless(),
                route: RoutePolicy(
                  geoId: 'russia',
                  geoRoutingMode: GeoRoutingMode.geodata,
                  geodataDir: '/tmp/geodata',
                  forceSkipXrayGeodataTags: true,
                  geoDomains: GeoRouteCatalog.builtins
                      .firstWhere((e) => e.id == 'russia')
                      .domains,
                ),
              ),
            )
            as Map<String, dynamic>;
    final rules = (json['routing'] as Map)['rules'] as List;
    expect(
      rules.any(
        (e) =>
            e is Map &&
            e['domain'] is List &&
            (e['domain'] as List).contains('geosite:ru-available-only-inside'),
      ),
      isFalse,
    );
    expect(
      rules.any(
        (e) =>
            e is Map &&
            e['ip'] is List &&
            (e['ip'] as List).contains('geoip:ru'),
      ),
      isFalse,
    );
    expect(
      rules.any(
        (e) =>
            e is Map &&
            e['outboundTag'] == 'direct' &&
            e['domain'] is List &&
            (e['domain'] as List).contains('domain:yandex.ru'),
      ),
      isTrue,
    );
    GeodataCatalog.resetForTest();
  });

  test('srs-only geodata does not emit Xray geosite tags', () {
    GeodataCatalog.resetForTest(
      dir: '/tmp/geodata',
      xrayDatReady: false,
      srsReady: true,
    );
    final json =
        jsonDecode(
              XrayConfigBuilder.build(
                _vless(),
                route: RoutePolicy(
                  geoId: 'russia',
                  geoRoutingMode: GeoRoutingMode.geodata,
                  geodataDir: '/tmp/geodata',
                  geoDomains: GeoRouteCatalog.builtins
                      .firstWhere((e) => e.id == 'russia')
                      .domains,
                ),
              ),
            )
            as Map<String, dynamic>;
    final rules = (json['routing'] as Map)['rules'] as List;
    expect(
      rules.any(
        (e) =>
            e is Map &&
            e['domain'] is List &&
            (e['domain'] as List).contains('geosite:ru-available-only-inside'),
      ),
      isFalse,
    );
    expect(
      rules.any(
        (e) =>
            e is Map &&
            e['ip'] is List &&
            (e['ip'] as List).contains('geoip:ru'),
      ),
      isFalse,
    );
    expect(
      rules.any(
        (e) =>
            e is Map &&
            e['outboundTag'] == 'direct' &&
            e['domain'] is List &&
            (e['domain'] as List).any(
              (d) => d is String && d.startsWith('domain:'),
            ),
      ),
      isTrue,
    );
    GeodataCatalog.resetForTest();
  });

  test('host parser splits domains and CIDRs', () {
    final parsed = BypassHostLists.parse(const [
      'YouTube.com',
      '*.telegram.org',
      'full:exact.test',
      '10.0.0.0/8',
      '1.1.1.1',
      '# comment',
      '',
    ]);
    expect(parsed.domainSuffixes, containsAll(['youtube.com', 'telegram.org']));
    expect(parsed.domains, ['exact.test']);
    expect(parsed.ipCidrs, containsAll(['10.0.0.0/8', '1.1.1.1']));
  });

  test('catalog merge keeps builtin overrides and customs', () {
    final merged = GeoRouteCatalog.merge([
      const GeoRouteSet(
        id: 'russia',
        iso: 'RU',
        nameRu: 'Россия',
        nameEn: 'Russia',
        domains: ['yandex.ru', 'custom.ru'],
        builtin: true,
      ),
      const GeoRouteSet(
        id: 'custom-kz',
        iso: 'KZ',
        nameRu: 'Казахстан',
        nameEn: 'Kazakhstan',
        domains: ['kz'],
      ),
    ]);
    final ru = merged.firstWhere((e) => e.id == 'russia');
    expect(ru.domains, ['yandex.ru', 'custom.ru']);
    expect(merged.any((e) => e.id == 'custom-kz'), isTrue);
    expect(merged.any((e) => e.id == 'iran'), isTrue);
  });

  test('russia geo set sends yandex direct in sing-box', () {
    final json =
        jsonDecode(
              SingboxConfigBuilder.build(
                _vless(),
                route: RoutePolicy(
                  geoId: 'russia',
                  geoDomains: GeoRouteCatalog.builtins
                      .firstWhere((e) => e.id == 'russia')
                      .domains,
                ),
                packageBypass: false,
              ),
            )
            as Map<String, dynamic>;
    final rules = (json['route'] as Map)['rules'] as List;
    expect(
      rules.any(
        (e) =>
            e is Map &&
            e['outbound'] == 'direct' &&
            e['domain_suffix'] is List &&
            (e['domain_suffix'] as List).contains('yandex.ru'),
      ),
      isTrue,
    );
  });

  test('include hosts flips sing-box final to direct', () {
    final json =
        jsonDecode(
              SingboxConfigBuilder.build(
                _vless(),
                route: const RoutePolicy(
                  bypassMode: AppBypassMode.include,
                  hosts: ['only.example'],
                ),
                packageBypass: false,
              ),
            )
            as Map<String, dynamic>;
    expect((json['route'] as Map)['final'], 'direct');
    final rules = (json['route'] as Map)['rules'] as List;
    expect(
      rules.any(
        (e) =>
            e is Map &&
            e['outbound'] == 'proxy' &&
            e['domain_suffix'] is List &&
            (e['domain_suffix'] as List).contains('only.example'),
      ),
      isTrue,
    );
  });

  test('windows process names become process_name rules', () {
    final json =
        jsonDecode(
              SingboxConfigBuilder.build(
                _vless(),
                route: const RoutePolicy(
                  bypassMode: AppBypassMode.exclude,
                  packages: ['chrome', 'Telegram.exe'],
                ),
                packageBypass: false,
              ),
            )
            as Map<String, dynamic>;
    expect(json, isNot(contains('exclude_package')));
    final rules = (json['route'] as Map)['rules'] as List;
    final processRules = rules
        .cast<dynamic>()
        .whereType<Map>()
        .where((e) => e['process_name'] is List)
        .toList();
    expect(
      processRules.any(
        (e) => SingboxConfigBuilder.desktopSidecarProcessNames().any(
          (n) => (e['process_name'] as List).contains(n),
        ),
      ),
      isTrue,
    );
    final hit = processRules.firstWhere(
      (e) => (e['process_name'] as List).contains('chrome.exe'),
    );
    expect(hit['outbound'], 'direct');
    expect(hit['process_name'], containsAll(['chrome.exe', 'Telegram.exe']));
  });

  test('xray geo uses domain: prefix and keeps proxy catch-all', () {
    final json =
        jsonDecode(
              XrayConfigBuilder.build(
                _vless(),
                tech: const TunTechOptions(allowLan: true),
                route: RoutePolicy(
                  geoId: 'china',
                  geoDomains: GeoRouteCatalog.builtins
                      .firstWhere((e) => e.id == 'china')
                      .domains,
                ),
              ),
            )
            as Map<String, dynamic>;
    final rules = (json['routing'] as Map)['rules'] as List;
    expect(
      rules.any(
        (e) =>
            e is Map &&
            e['outboundTag'] == 'direct' &&
            e['domain'] is List &&
            (e['domain'] as List).contains('domain:qq.com'),
      ),
      isTrue,
    );
    expect((rules.last as Map)['outboundTag'], 'proxy');
  });

  test('fromMeta restores domains without catalog', () {
    final policy = RoutePolicy.fromMeta({
      'geo': 'custom-1',
      'domains': ['example.kz'],
      'mode': 'off',
      'packages': <String>[],
      'hosts': <String>[],
    });
    expect(policy.geoId, 'custom-1');
    expect(policy.geoDomains, ['example.kz']);
    expect(policy.hasGeo, isTrue);
  });

  test('adblock rejects domains in sing-box and xray', () {
    AdblockCatalog.resetForTest(
      domains: const ['doubleclick.net', 'adnxs.com'],
    );
    final policy = RoutePolicy(
      adblockEnabled: true,
      adblockDomains: AdblockCatalog.domains,
    );
    final sb =
        jsonDecode(
              SingboxConfigBuilder.build(
                _vless(),
                route: policy,
                packageBypass: false,
              ),
            )
            as Map<String, dynamic>;
    final routeRules = (sb['route'] as Map)['rules'] as List;
    expect(
      routeRules.any(
        (e) =>
            e is Map &&
            e['action'] == 'reject' &&
            e['domain_suffix'] is List &&
            (e['domain_suffix'] as List).contains('doubleclick.net'),
      ),
      isTrue,
    );
    final dnsRules = (sb['dns'] as Map)['rules'] as List;
    expect(
      dnsRules.any(
        (e) =>
            e is Map &&
            e['server'] == 'ads-fakeip' &&
            e['domain_suffix'] is List &&
            (e['domain_suffix'] as List).contains('adnxs.com'),
      ),
      isTrue,
    );
    expect(
      ((sb['dns'] as Map)['servers'] as List).any(
        (e) =>
            e is Map &&
            e['type'] == 'fakeip' &&
            e['tag'] == 'ads-fakeip' &&
            e['inet4_range'] == '198.19.0.0/16',
      ),
      isTrue,
    );
    expect((routeRules.first as Map)['ip_cidr'], contains('198.19.0.0/16'));

    final xr =
        jsonDecode(XrayConfigBuilder.build(_vless(), route: policy))
            as Map<String, dynamic>;
    final xrRules = (xr['routing'] as Map)['rules'] as List;
    expect(
      xrRules.any(
        (e) =>
            e is Map &&
            e['outboundTag'] == 'block' &&
            e['domain'] is List &&
            (e['domain'] as List).contains('domain:doubleclick.net'),
      ),
      isTrue,
    );

    final off =
        jsonDecode(
              SingboxConfigBuilder.build(
                _vless(),
                route: const RoutePolicy(
                  adblockEnabled: false,
                  adblockDomains: ['doubleclick.net'],
                ),
                packageBypass: false,
              ),
            )
            as Map<String, dynamic>;
    final offRules = (off['route'] as Map)['rules'] as List;
    expect(
      offRules.any(
        (e) =>
            e is Map &&
            e['action'] == 'reject' &&
            e['domain_suffix'] is List &&
            (e['domain_suffix'] as List).contains('doubleclick.net'),
      ),
      isFalse,
    );
    AdblockCatalog.resetForTest();
  });

  test('catalog always keeps YouTube ad hosts', () {
    AdblockCatalog.resetForTest(domains: const ['doubleclick.net']);
    expect(AdblockCatalog.domains, contains('s.youtube.com'));
    expect(AdblockCatalog.domains, contains('ads.youtube.com'));
    expect(AdblockCatalog.domains, contains('doubleclick.net'));
    AdblockCatalog.resetForTest();
  });

  test('adblock reject is before geo direct and does not reject DoH', () {
    final policy = RoutePolicy(
      geoId: 'russia',
      geoDomains: const ['yandex.ru', 'vk.com'],
      adblockEnabled: true,
      adblockDomains: const ['an.yandex.ru', 'doubleclick.net'],
    );
    final sb =
        jsonDecode(
              SingboxConfigBuilder.build(
                _vless(),
                route: policy,
                packageBypass: false,
              ),
            )
            as Map<String, dynamic>;
    final rules = (sb['route'] as Map)['rules'] as List;
    final adAt = rules.indexWhere(
      (e) =>
          e is Map &&
          e['action'] == 'reject' &&
          e['domain_suffix'] is List &&
          (e['domain_suffix'] as List).contains('an.yandex.ru'),
    );
    final geoAt = rules.indexWhere(
      (e) =>
          e is Map &&
          e['outbound'] == 'direct' &&
          e['domain_suffix'] is List &&
          (e['domain_suffix'] as List).contains('yandex.ru'),
    );
    expect(adAt, greaterThanOrEqualTo(0));
    expect(geoAt, greaterThan(adAt));
    for (final d in AdblockNetwork.dohSuffixes) {
      expect(
        rules.any(
          (e) =>
              e is Map &&
              e['action'] == 'reject' &&
              e['domain_suffix'] is List &&
              (e['domain_suffix'] as List).contains(d),
        ),
        isFalse,
        reason: 'DoH $d must go through the tunnel (Cursor/Chrome)',
      );
    }
    expect((rules.first as Map)['ip_cidr'], contains('198.19.0.0/16'));

    final xr =
        jsonDecode(XrayConfigBuilder.build(_vless(), route: policy))
            as Map<String, dynamic>;
    final xrRules = (xr['routing'] as Map)['rules'] as List;
    expect(
      xrRules.any(
        (e) =>
            e is Map &&
            e['outboundTag'] == 'block' &&
            e['protocol'] is List &&
            (e['protocol'] as List).contains('quic'),
      ),
      isTrue,
    );
  });

  test('geodata mode xray uses geoip:ir and geosite:ir', () {
    GeodataCatalog.resetForTest(dir: '/tmp/geodata', ready: true);
    final json =
        jsonDecode(
              XrayConfigBuilder.build(
                _vless(),
                route: RoutePolicy(
                  geoId: 'iran',
                  geoRoutingMode: GeoRoutingMode.geodata,
                  geodataDir: '/tmp/geodata',
                  geoDomains: GeoRouteCatalog.builtins
                      .firstWhere((e) => e.id == 'iran')
                      .domains,
                ),
              ),
            )
            as Map<String, dynamic>;
    final rules = (json['routing'] as Map)['rules'] as List;
    expect(
      rules.any(
        (e) =>
            e is Map &&
            e['outboundTag'] == 'direct' &&
            e['domain'] is List &&
            (e['domain'] as List).contains('geosite:ir'),
      ),
      isTrue,
    );
    expect(
      rules.any(
        (e) =>
            e is Map &&
            e['outboundTag'] == 'direct' &&
            e['ip'] is List &&
            (e['ip'] as List).contains('geoip:ir'),
      ),
      isTrue,
    );
    GeodataCatalog.resetForTest();
  });

  test('fromMeta hydrates adblock domains from catalog', () {
    AdblockCatalog.resetForTest(domains: const ['ads.example']);
    final policy = RoutePolicy.fromMeta({
      'geo': 'off',
      'adblock': true,
      'adblock_count': 1,
    });
    expect(policy.hasAdblock, isTrue);
    expect(policy.adblockDomains, contains('ads.example'));
    AdblockCatalog.resetForTest();
  });
}
