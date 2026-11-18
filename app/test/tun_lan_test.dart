import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vpn_mastery/features/vpn/singbox_config.dart';
import 'package:vpn_mastery/features/vpn/xray_config.dart';
import 'package:vpn_mastery/models/profile.dart';
import 'package:vpn_mastery/services/geo_route.dart';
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
  test('naive and hysteria2 are not experimental', () {
    expect(ProxyProtocol.naive.isExperimental, isFalse);
    expect(ProxyProtocol.hysteria2.isExperimental, isFalse);
    expect(ProxyProtocol.vless.isExperimental, isFalse);
    expect(ProxyProtocol.awg.isExperimental, isTrue);
    expect(ProxyProtocol.olcrtc.isExperimental, isTrue);
    expect(ProxyProtocol.mieru.isExperimental, isTrue);
    expect(ProxyProtocol.qwdtt.isExperimental, isTrue);
    expect(ProxyProtocol.csqtt.isExperimental, isTrue);
    expect(ProxyProtocol.openflux.isExperimental, isTrue);
  });

  test('android sing-box except WireGuard uses hev+socks', () {
    expect(SingboxConfigBuilder.androidUsesHevSocks(_vless()), isTrue);
    expect(
      SingboxConfigBuilder.androidUsesHevSocks(
        Profile(
          id: 'n',
          name: 'naive',
          protocol: ProxyProtocol.naive,
          server: 'n.example.com',
          serverPort: 443,
          outbound: {'type': 'naive'},
        ),
      ),
      isTrue,
    );
    expect(
      SingboxConfigBuilder.androidUsesHevSocks(
        Profile(
          id: 'w',
          name: 'wg',
          protocol: ProxyProtocol.wireguard,
          server: '1.2.3.4',
          serverPort: 51820,
          outbound: {'type': 'wireguard', 'server': '1.2.3.4'},
        ),
      ),
      isFalse,
    );
    final anytls = Profile(
      id: 'a',
      name: 'anytls',
      protocol: ProxyProtocol.anytls,
      server: 'nl.example.com',
      serverPort: 443,
      outbound: {
        'type': 'anytls',
        'server': 'nl.example.com',
        'server_port': 443,
        'password': 's3cret',
        'tls': {'enabled': true, 'server_name': 'nl.example.com'},
      },
    );
    final hev = SingboxConfigBuilder.build(anytls, androidHevSocks: true);
    expect(hev, contains('"_thujia_path":"hev+socks"'));
    expect(hev, contains('"listen_port":10810'));
    expect(hev, isNot(contains('"type":"tun"')));
    final tun = SingboxConfigBuilder.build(anytls, androidHevSocks: false);
    expect(tun, contains('"type":"tun"'));
    expect(tun, contains('"mixed"'));
  });

  test('sing-box allowLan adds private direct rule', () {
    final on =
        jsonDecode(
              SingboxConfigBuilder.build(
                _vless(),
                tech: const TunTechOptions(allowLan: true),
              ),
            )
            as Map<String, dynamic>;
    final rules = (on['route'] as Map)['rules'] as List;
    expect(
      rules.any(
        (e) =>
            e is Map && e['ip_is_private'] == true && e['outbound'] == 'direct',
      ),
      isTrue,
    );

    final off =
        jsonDecode(
              SingboxConfigBuilder.build(
                _vless(),
                tech: const TunTechOptions(allowLan: false),
              ),
            )
            as Map<String, dynamic>;
    final offRules = (off['route'] as Map)['rules'] as List;
    expect(
      offRules.any((e) => e is Map && e['ip_is_private'] == true),
      isFalse,
    );
  });

  test('xray allowLan puts LAN direct before socks catch-all', () {
    final json =
        jsonDecode(
              XrayConfigBuilder.build(
                _vless(),
                tech: const TunTechOptions(allowLan: true),
              ),
            )
            as Map<String, dynamic>;
    final rules = (json['routing'] as Map)['rules'] as List;
    expect(rules, isNotEmpty);
    expect((rules.first as Map)['outboundTag'], 'direct');
    expect((rules.last as Map)['outboundTag'], 'proxy');
  });

  test('tunOverSocks routes TrustTunnel 172.20/16 to proxy before LAN', () {
    final json =
        jsonDecode(
              SingboxConfigBuilder.tunOverSocks(
                socksPort: 10813,
                tech: const TunTechOptions(allowLan: true),
              ),
            )
            as Map<String, dynamic>;
    final rules = (json['route'] as Map)['rules'] as List;
    final tt = rules.cast<dynamic>().whereType<Map>().firstWhere(
      (e) =>
          e['ip_cidr'] is List &&
          (e['ip_cidr'] as List).contains('172.20.0.0/16'),
    );
    expect(tt['outbound'], 'proxy');
    final lanIdx = rules.indexWhere(
      (e) => e is Map && e['ip_is_private'] == true,
    );
    final ttIdx = rules.indexOf(tt);
    expect(ttIdx, lessThan(lanIdx));
  });

  test('desktop native TUN excludes probe cores including sing-box', () {
    final json =
        jsonDecode(
              SingboxConfigBuilder.build(
                _vless(),
                packageBypass: false,
                androidHevSocks: false,
                tech: const TunTechOptions(stack: TunStackPreference.gvisor),
              ),
            )
            as Map<String, dynamic>;
    final rules = (json['route'] as Map)['rules'] as List;
    expect((json['route'] as Map)['find_process'], isTrue);
    final names = rules
        .whereType<Map>()
        .where((e) => e['process_name'] is List && e['outbound'] == 'direct')
        .expand((e) => (e['process_name'] as List).cast<String>())
        .toSet();
    expect(
      names,
      containsAll(SingboxConfigBuilder.desktopSidecarProcessNames()),
    );
    final tun = ((json['inbounds'] as List).first as Map);
    expect(tun['stack'], 'mixed');
  });

  test('tunOverSocks keeps sidecar processes and the node off TUN', () {
    final json =
        jsonDecode(
              SingboxConfigBuilder.tunOverSocks(
                socksPort: 10808,
                tech: const TunTechOptions(allowLan: false),
                protectProcessNames: const ['xray.exe'],
                protectHosts: const [
                  'utcfetcherdotnet.truemargin.ru',
                  '103.249.132.241',
                ],
              ),
            )
            as Map<String, dynamic>;
    final rules = (json['route'] as Map)['rules'] as List;
    expect(
      rules.any(
        (e) =>
            e is Map &&
            e['outbound'] == 'direct' &&
            e['ip_cidr'] is List &&
            (e['ip_cidr'] as List).contains('127.0.0.0/8'),
      ),
      isTrue,
    );
    expect(
      rules.any(
        (e) =>
            e is Map &&
            e['outbound'] == 'direct' &&
            e['process_name'] is List &&
            (e['process_name'] as List).contains('xray.exe'),
      ),
      isTrue,
    );
    expect(
      rules.any(
        (e) =>
            e is Map &&
            e['outbound'] == 'direct' &&
            e['domain'] is List &&
            (e['domain'] as List).contains('utcfetcherdotnet.truemargin.ru'),
      ),
      isTrue,
    );
    expect(
      rules.any(
        (e) =>
            e is Map &&
            e['outbound'] == 'direct' &&
            e['ip_cidr'] is List &&
            (e['ip_cidr'] as List).contains('103.249.132.241/32'),
      ),
      isTrue,
    );
    final dnsRules = (json['dns'] as Map)['rules'] as List;
    expect(
      dnsRules.any(
        (e) =>
            e is Map &&
            e['server'] == 'local' &&
            e['domain'] is List &&
            (e['domain'] as List).contains('utcfetcherdotnet.truemargin.ru'),
      ),
      isTrue,
    );
  });

  test('protectHostsFromProxyConfig reads xray vnext and clash server', () {
    final xray = XrayConfigBuilder.build(_vless());
    expect(SingboxConfigBuilder.protectHostsFromProxyConfig(xray), [
      'example.com',
    ]);
    expect(
      SingboxConfigBuilder.protectHostsFromProxyConfig(
        jsonEncode({
          'proxies': [
            {'name': 'proxy', 'type': 'vless', 'server': 'nl.example.net'},
          ],
          'dns': {
            'nameserver': ['8.8.8.8'],
          },
        }),
      ),
      ['nl.example.net'],
    );
  });

  test('protectHostsFromProxyConfig reads mieru qwdtt and olcrtc sidecars', () {
    expect(
      SingboxConfigBuilder.protectHostsFromProxyConfig(
        jsonEncode({
          'profiles': [
            {
              'servers': [
                {'domainName': 'nl.mieru.example', 'ipAddress': ''},
              ],
            },
          ],
          'socks5Port': 10811,
        }),
      ),
      ['nl.mieru.example'],
    );
    expect(
      SingboxConfigBuilder.protectHostsFromProxyConfig(
        jsonEncode({
          'peer': '203.0.113.9:56000',
          'hashes': 'vk',
          'password': 'pw',
        }),
      ),
      ['203.0.113.9'],
    );
    expect(
      SingboxConfigBuilder.protectHostsFromProxyConfig(
        jsonEncode({
          'peer': '198.51.100.7:46000',
          'hashes': 'vkhashvalue123456',
          'password': 'pw',
        }),
      ),
      ['198.51.100.7'],
    );
    expect(
      SingboxConfigBuilder.protectHostsFromProxyConfig(
        jsonEncode({
          'transports': [
            {'type': 'direct', 'dial': '203.0.113.8:443'},
            {'type': 'direct', 'dial': '[2001:db8::1]:8443'},
            {'type': 'yandex', 'url': 'https://ya.ru/x'},
          ],
        }),
      ),
      ['2001:db8::1', '203.0.113.8', 'ya.ru'],
    );
    expect(
      SingboxConfigBuilder.desktopSidecarProcessNames(),
      contains(Platform.isWindows ? 'openflux.exe' : 'openflux'),
    );
    expect(
      SingboxConfigBuilder.protectHostsFromProxyConfig(
        jsonEncode({
          'provider': 'telemost',
          'room': 'https://telemost.yandex.ru/j/abcd',
          'key': 'aa',
        }),
      ),
      containsAll(['telemost.yandex.ru', 'cloud-api.yandex.ru']),
    );
  });

  test('remote DNS protocol wires into sing-box and xray', () {
    final https =
        jsonDecode(
              SingboxConfigBuilder.build(
                _vless(),
                tech: const TunTechOptions(
                  dnsRemote: '1.1.1.1',
                  dnsRemoteProtocol: DnsRemoteProtocol.https,
                ),
              ),
            )
            as Map<String, dynamic>;
    final servers = (https['dns'] as Map)['servers'] as List;
    expect(
      servers.any(
        (e) =>
            e is Map &&
            e['tag'] == 'remote' &&
            e['type'] == 'https' &&
            e['server'] == '1.1.1.1',
      ),
      isTrue,
    );

    final xray =
        jsonDecode(
              XrayConfigBuilder.build(
                _vless(),
                tech: const TunTechOptions(
                  dnsRemote: '8.8.8.8',
                  dnsRemoteProtocol: DnsRemoteProtocol.tls,
                ),
              ),
            )
            as Map<String, dynamic>;
    // Xray has no DoT client: DoT maps to DoH on the same resolver.
    expect(
      (xray['dns'] as Map)['servers'],
      contains('https://8.8.8.8/dns-query'),
    );
  });

  test('default tech is mtu 1420, udp DNS, warn logs', () {
    const tech = TunTechOptions();
    expect(tech.mtu, 1420);
    expect(tech.dnsRemoteProtocol, DnsRemoteProtocol.udp);
    expect(tech.logLevel, VpnLogLevel.warn);
    expect(tech.sniffTimeoutMs, 100);
    expect(DnsRemoteProtocolX.fromPrefs(null), DnsRemoteProtocol.udp);
    expect(VpnLogLevelX.fromPrefs(null), VpnLogLevel.warn);

    final sb =
        jsonDecode(SingboxConfigBuilder.build(_vless()))
            as Map<String, dynamic>;
    expect((sb['log'] as Map)['level'], 'warn');
    final servers = (sb['dns'] as Map)['servers'] as List;
    expect(
      servers.any(
        (e) =>
            e is Map &&
            e['tag'] == 'remote' &&
            e['type'] == 'udp' &&
            e['server'] == '8.8.8.8',
      ),
      isTrue,
    );
    expect((sb['inbounds'] as List).first['mtu'], 1420);

    final xray =
        jsonDecode(XrayConfigBuilder.build(_vless())) as Map<String, dynamic>;
    expect((xray['dns'] as Map)['servers'], contains('8.8.8.8'));
    expect((xray['dns'] as Map)['servers'], isNot(contains('tls://8.8.8.8')));
    expect((xray['_thujia_tun'] as Map)['mtu'], 1420);
  });

  test(
    'tunOverSocks uses mixed stack, excludes node IP, sniff only with adblock',
    () {
      final json =
          jsonDecode(
                SingboxConfigBuilder.tunOverSocks(
                  socksPort: 10808,
                  tech: const TunTechOptions(stack: TunStackPreference.gvisor),
                  protectProcessNames: const ['xray.exe'],
                  protectHosts: const [
                    'utcfetcherdotnet.truemargin.ru',
                    '103.249.132.241',
                  ],
                  route: const RoutePolicy(adblockEnabled: false),
                ),
              )
              as Map<String, dynamic>;
      final tun = (json['inbounds'] as List).first as Map;
      expect(tun['stack'], 'mixed');
      expect(tun['route_exclude_address'], contains('103.249.132.241/32'));
      expect((json['route'] as Map)['find_process'], isTrue);
      final rules = (json['route'] as Map)['rules'] as List;
      expect(rules.any((e) => e is Map && e['action'] == 'sniff'), isFalse);
      expect(json.containsKey('experimental'), isFalse);
    },
  );

  test('tunOverSocks sniffs for geo unless tcpOnly', () {
    final geo = const RoutePolicy(
      geoId: 'russia',
      geoDomains: ['vk.com'],
      adblockEnabled: false,
    );
    final withSniff =
        jsonDecode(
              SingboxConfigBuilder.tunOverSocks(
                socksPort: 10812,
                route: geo,
              ),
            )
            as Map<String, dynamic>;
    final sniffRules = (withSniff['route'] as Map)['rules'] as List;
    expect(sniffRules.any((e) => e is Map && e['action'] == 'sniff'), isTrue);

    final tcpOnly =
        jsonDecode(
              SingboxConfigBuilder.tunOverSocks(
                socksPort: 10812,
                tcpOnly: true,
                route: geo,
              ),
            )
            as Map<String, dynamic>;
    final rules = (tcpOnly['route'] as Map)['rules'] as List;
    expect(rules.any((e) => e is Map && e['action'] == 'sniff'), isFalse);
    expect(
      rules.any(
        (e) => e is Map && e['action'] == 'reject' && e['protocol'] == 'quic',
      ),
      isTrue,
    );
    expect(
      rules.any(
        (e) => e is Map && e['action'] == 'reject' && e['network'] == 'udp',
      ),
      isTrue,
    );
  });

  test('tunOverSocks sniffs so adblock matches HTTPS SNI', () {
    final json =
        jsonDecode(
              SingboxConfigBuilder.tunOverSocks(
                socksPort: 10808,
                protectProcessNames: const ['xray.exe'],
                route: const RoutePolicy(
                  adblockEnabled: true,
                  adblockDomains: ['doubleclick.net'],
                ),
              ),
            )
            as Map<String, dynamic>;
    final rules = (json['route'] as Map)['rules'] as List;
    final sniffAt = rules.indexWhere((e) => e is Map && e['action'] == 'sniff');
    final rejectAt = rules.indexWhere(
      (e) =>
          e is Map &&
          e['action'] == 'reject' &&
          e['domain_suffix'] is List &&
          (e['domain_suffix'] as List).contains('doubleclick.net'),
    );
    expect(sniffAt, greaterThanOrEqualTo(0));
    expect(rejectAt, greaterThan(sniffAt));
    expect((rules[sniffAt] as Map)['timeout'], '100ms');
    expect(
      (rules.first as Map)['ip_cidr'],
      containsAll(['198.19.0.0/16', 'fd00:adbf::/48']),
    );
    expect(
      ((json['dns'] as Map)['servers'] as List).any(
        (e) => e is Map && e['type'] == 'fakeip' && e['tag'] == 'ads-fakeip',
      ),
      isTrue,
    );
    final quicAt = rules.indexWhere(
      (e) => e is Map && e['action'] == 'reject' && e['protocol'] == 'quic',
    );
    expect(quicAt, greaterThan(rejectAt));
    expect(
      rules.any(
        (e) => e is Map && e['action'] == 'hijack-dns' && e['port'] == 853,
      ),
      isFalse,
      reason: 'DoT is TLS; hijack-dns cannot parse it',
    );
    expect(
      rules.any(
        (e) =>
            e is Map &&
            e['action'] == 'reject' &&
            e['domain_suffix'] is List &&
            (e['domain_suffix'] as List).contains('dns.google'),
      ),
      isFalse,
    );
    expect(
      rules.any(
        (e) =>
            e is Map &&
            e['action'] == 'reject' &&
            e['port'] == 443 &&
            e['ip_cidr'] is List &&
            (e['ip_cidr'] as List).contains('8.8.8.8/32'),
      ),
      isFalse,
    );
  });

  test('tunOverSocks content MITM is after sniff', () {
    final json =
        jsonDecode(
              SingboxConfigBuilder.tunOverSocks(
                socksPort: 10808,
                protectProcessNames: const ['xray.exe'],
                route: const RoutePolicy(
                  adblockEnabled: true,
                  adblockDomains: ['doubleclick.net'],
                ),
                youtubeMitm: true,
              ),
            )
            as Map<String, dynamic>;
    final rules = (json['route'] as Map)['rules'] as List;
    final sniffAt = rules.indexWhere((e) => e is Map && e['action'] == 'sniff');
    final mitmAt = rules.indexWhere(
      (e) =>
          e is Map &&
          e['outbound'] == 'adblock-mitm' &&
          e['domain_suffix'] is List &&
          (e['domain_suffix'] as List).contains('youtube.com') &&
          (e['domain_suffix'] as List).contains('vk.com'),
    );
    expect(sniffAt, greaterThanOrEqualTo(0));
    expect(mitmAt, greaterThan(sniffAt));
    final mitmRule = rules[mitmAt] as Map;
    expect(mitmRule['override_address'], '127.0.0.1');
    expect(mitmRule['override_port'], 18443);
    expect(
      ((json['outbounds'] as List).cast<dynamic>()).any(
        (e) =>
            e is Map &&
            e['tag'] == 'adblock-mitm' &&
            e['type'] == 'direct' &&
            !e.containsKey('override_address'),
      ),
      isTrue,
    );
  });

  test('resolveProtectHosts keeps IPs without looking them up', () async {
    final out = await SingboxConfigBuilder.resolveProtectHosts(const [
      '103.249.132.241',
      '  ',
    ]);
    expect(out, ['103.249.132.241']);
  });

  test('xray vless and vmess users use xudp packetEncoding', () {
    final vless =
        jsonDecode(XrayConfigBuilder.build(_vless())) as Map<String, dynamic>;
    final vlessUser =
        ((((vless['outbounds'] as List).first as Map)['settings']
                        as Map)['vnext']
                    as List)
                .first['users']
                .first
            as Map;
    expect(vlessUser['packetEncoding'], 'xudp');

    final vmess =
        jsonDecode(
              XrayConfigBuilder.build(
                Profile(
                  id: '2',
                  name: 'vmess',
                  protocol: ProxyProtocol.vmess,
                  server: 'example.com',
                  serverPort: 443,
                  outbound: {
                    'type': 'vmess',
                    'server': 'example.com',
                    'server_port': 443,
                    'uuid': '11111111-1111-1111-1111-111111111111',
                  },
                ),
              ),
            )
            as Map<String, dynamic>;
    final vmessUser =
        ((((vmess['outbounds'] as List).first as Map)['settings']
                        as Map)['vnext']
                    as List)
                .first['users']
                .first
            as Map;
    expect(vmessUser['packetEncoding'], 'xudp');
  });

  test('xray routing is AsIs with keepalive sockopt and no TFO', () {
    final xray =
        jsonDecode(XrayConfigBuilder.build(_vless())) as Map<String, dynamic>;
    expect((xray['routing'] as Map)['domainStrategy'], 'AsIs');
    final outbound = (xray['outbounds'] as List).first as Map;
    final sockopt = (outbound['streamSettings'] as Map)['sockopt'] as Map;
    expect(sockopt['tcpKeepAliveInterval'], 30);
    expect(sockopt['tcpNoDelay'], isTrue);
    expect(sockopt.containsKey('tcpFastOpen'), isFalse);
  });

  test('hysteria2 sniff timeout defaults to 100ms', () {
    final json =
        jsonDecode(
              SingboxConfigBuilder.build(
                Profile(
                  id: 'hy',
                  name: 'hy2',
                  protocol: ProxyProtocol.hysteria2,
                  server: 'example.com',
                  serverPort: 443,
                  outbound: {
                    'type': 'hysteria2',
                    'server': 'example.com',
                    'server_port': 443,
                    'password': 'secret',
                  },
                ),
              ),
            )
            as Map<String, dynamic>;
    final rules = (json['route'] as Map)['rules'] as List;
    expect(
      rules.any(
        (e) => e is Map && e['action'] == 'sniff' && e['timeout'] == '100ms',
      ),
      isTrue,
    );
  });
}
