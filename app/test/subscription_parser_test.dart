import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:vpn_mastery/features/subscription/subscription_parser.dart';
import 'package:vpn_mastery/features/subscription/trusttunnel_deep_link.dart';
import 'package:vpn_mastery/features/subscription/uri_parsers.dart';
import 'package:vpn_mastery/features/vpn/core_router.dart';
import 'package:vpn_mastery/features/vpn/mieru_config.dart';
import 'package:vpn_mastery/features/vpn/olcrtc_config.dart';
import 'package:vpn_mastery/features/vpn/csqtt_config.dart';
import 'package:vpn_mastery/features/vpn/qwdtt_config.dart';
import 'package:vpn_mastery/features/vpn/singbox_config.dart';
import 'package:vpn_mastery/features/vpn/trusttunnel_config.dart';
import 'package:vpn_mastery/features/vpn/xray_config.dart';
import 'package:vpn_mastery/models/profile.dart';
import 'package:vpn_mastery/services/app_bypass.dart';
import 'package:vpn_mastery/services/local_proxy_auth.dart';
import 'package:vpn_mastery/services/tun_tech_options.dart';

void main() {
  test('parses vless share link', () {
    const link =
        'vless://11111111-1111-1111-1111-111111111111@1.2.3.4:443?encryption=none&security=reality&sni=www.example.com&fp=chrome&pbk=abc&sid=abcd&type=tcp#TestNode';
    final profiles = SubscriptionParser.parse(link);
    expect(profiles, hasLength(1));
    expect(profiles.first.protocol, ProxyProtocol.vless);
    expect(profiles.first.server, '1.2.3.4');
    final config = SingboxConfigBuilder.build(profiles.first);
    expect(config, contains('"type":"vless"'));
    expect(config, contains('"strict_route":false'));
    expect(config, contains('"stack":"gvisor"'));
    expect(config, contains('"tls":{"enabled":true'));
    expect(config, isNot(contains('"detour"')));
    expect(config, contains('"port":53'));
    expect(config, isNot(contains('"action":"sniff"')));
    expect(config, isNot(contains('"ip_version":6')));
    expect(config, isNot(contains('fdfe:dcba:9876::1/126')));
    expect(config, contains('"protocol":"quic"'));
    expect(config, contains('"network":"udp"'));
    expect(config, isNot(contains('"packet_encoding"')));
  });

  test('trojan TCP rejects quic/udp on route', () {
    final profile = Profile(
      id: '1',
      name: 'TROJAN TCP',
      protocol: ProxyProtocol.trojan,
      server: 'example.com',
      serverPort: 443,
      outbound: {
        'type': 'trojan',
        'server': 'example.com',
        'server_port': 443,
        'password': 'x',
        'tls': {'enabled': true, 'server_name': 'example.com'},
      },
    );
    expect(SingboxConfigBuilder.supportsUdpRelay(profile), isFalse);
    final config = SingboxConfigBuilder.build(profile);
    expect(config, isNot(contains('"network":"tcp"')));
    expect(config, contains('"protocol":"quic"'));
    expect(config, contains('"network":"udp"'));
    expect(config, isNot(contains('"ip_version":6')));
  });

  test('naive uses hev+socks not libbox TUN', () {
    final profile = Profile(
      id: 'n',
      name: 'naive',
      protocol: ProxyProtocol.naive,
      server: 'example.com',
      serverPort: 443,
      outbound: {
        'type': 'naive',
        'server': 'example.com',
        'server_port': 443,
        'username': 'u',
        'password': 'p',
        'tls': {'enabled': true, 'server_name': 'example.com'},
      },
    );
    expect(SingboxConfigBuilder.supportsUdpRelay(profile), isFalse);
    final config = SingboxConfigBuilder.build(profile, androidHevSocks: true);
    // Honor libbox TUN never delivers app TCP; Naive uses the Xray hev path.
    expect(config, contains('"_thujia_path":"hev+socks"'));
    expect(config, contains('"listen_port":10810'));
    expect(config, contains('"udp_over_tcp"'));
    expect(config, isNot(contains('"type":"tun"')));
    expect(config, isNot(contains('"action":"sniff"')));
  });

  test('desktop naive uses TUN not hev socks', () {
    final profile = Profile(
      id: 'n',
      name: 'naive',
      protocol: ProxyProtocol.naive,
      server: 'example.com',
      serverPort: 443,
      outbound: {
        'type': 'naive',
        'server': 'example.com',
        'server_port': 443,
        'username': 'u',
        'password': 'p',
        'tls': {'enabled': true, 'server_name': 'example.com'},
      },
    );
    final config = SingboxConfigBuilder.build(profile, androidHevSocks: false);
    expect(config, contains('"type":"tun"'));
    expect(config, contains('"auto_route":true'));
    expect(config, isNot(contains('hev+socks')));
  });

  test('package bypass omitted when disabled', () {
    final profile = Profile(
      id: 'v',
      name: 'vless',
      protocol: ProxyProtocol.vless,
      server: 'example.com',
      serverPort: 443,
      outbound: {
        'type': 'vless',
        'server': 'example.com',
        'server_port': 443,
        'uuid': '11111111-1111-1111-1111-111111111111',
      },
    );
    final withPkgs = SingboxConfigBuilder.build(
      profile,
      bypassMode: AppBypassMode.exclude,
      bypassPackages: const ['com.example.app'],
    );
    expect(withPkgs, contains('"exclude_package"'));
    final desktop = SingboxConfigBuilder.build(
      profile,
      bypassMode: AppBypassMode.exclude,
      bypassPackages: const ['com.example.app'],
      packageBypass: false,
    );
    expect(desktop, isNot(contains('exclude_package')));
    expect(
      SingboxConfigBuilder.stripClientKeys('{"_thujia_path":"x","type":"tun"}'),
      isNot(contains('_thujia')),
    );
    expect(
      SingboxConfigBuilder.stripClientKeys(
        '{"experimental":{"clash_api":{"external_controller":"127.0.0.1:9090"}},'
        '"outbounds":[{"tls":{"reality":{"spider_x":"/x"}}}]}',
      ),
      allOf(
        isNot(contains('clash_api')),
        isNot(contains('spider_x')),
        isNot(contains('experimental')),
      ),
    );
  });

  test('traffic trace sets sing-box trace and _thujia_trace', () {
    final profile = Profile(
      id: 'n',
      name: 'naive',
      protocol: ProxyProtocol.naive,
      server: 'example.com',
      serverPort: 443,
      outbound: {
        'type': 'naive',
        'server': 'example.com',
        'server_port': 443,
        'username': 'u',
        'password': 'p',
        'tls': {'enabled': true, 'server_name': 'example.com'},
      },
    );
    final config = SingboxConfigBuilder.build(
      profile,
      androidHevSocks: true,
      tech: const TunTechOptions(trafficTrace: true),
    );
    expect(config, contains('"level":"trace"'));
    expect(config, contains('"_thujia_trace":true'));
  });

  test('trojan grpc does not reject quic', () {
    final profile = Profile(
      id: '2',
      name: 'grpc',
      protocol: ProxyProtocol.trojan,
      server: 'example.com',
      serverPort: 443,
      outbound: {
        'type': 'trojan',
        'server': 'example.com',
        'server_port': 443,
        'password': 'x',
        'tls': {'enabled': true},
        'transport': {'type': 'grpc', 'service_name': 'svc'},
      },
    );
    expect(SingboxConfigBuilder.supportsUdpRelay(profile), isTrue);
    final config = SingboxConfigBuilder.build(profile);
    expect(config, isNot(contains('"protocol":"quic"')));
  });

  test('normalizes grpc outbound missing sni', () {
    final profile = Profile(
      id: '1',
      name: 'grpc',
      protocol: ProxyProtocol.trojan,
      server: 'example.com',
      serverPort: 443,
      outbound: {
        'type': 'trojan',
        'server': 'example.com',
        'server_port': 443,
        'password': 'x',
        'tls': {'enabled': true},
        'transport': {'type': 'grpc', 'service_name': ''},
      },
    );
    final config = SingboxConfigBuilder.build(profile);
    expect(config, contains('"server_name":"example.com"'));
    expect(config, contains('"alpn":["h2"]'));
    expect(config, isNot(contains('"service_name":""')));
  });

  test('vless grpc reality keeps alpn h2', () {
    const link =
        'vless://11111111-1111-1111-1111-111111111111@1.2.3.4:443?encryption=none&security=reality&sni=www.amd.com&fp=chrome&pbk=abc&sid=abcd&type=grpc#grpc';
    final p = UriParsers.parseShareLink(link, id: '1')!;
    expect(p.outbound['tls'], isA<Map>());
    final tls = p.outbound['tls'] as Map;
    expect(tls['reality'], isA<Map>());
    expect(tls['alpn'], ['h2']);
    final config = SingboxConfigBuilder.build(p);
    expect(config, contains('"type":"grpc"'));
    expect(config, contains('"alpn":["h2"]'));
  });

  test('trojan reality is parsed from pbk', () {
    const link =
        'trojan://secret@1.2.3.4:443?security=reality&sni=www.amd.com&fp=chrome&pbk=abc&sid=abcd&type=tcp#t';
    final p = UriParsers.parseShareLink(link, id: '1')!;
    final tls = p.outbound['tls'] as Map;
    expect(tls['reality'], isA<Map>());
    expect((tls['reality'] as Map)['enabled'], isTrue);
    final xray = XrayConfigBuilder.build(p);
    expect(xray, contains('"security":"reality"'));
  });

  test('xray remaps fp=android to chrome (Android11 has no TLS 1.3)', () {
    const link =
        'trojan://secret@1.2.3.4:443?security=reality&sni=connect-sit.amd.com'
        '&fp=android&pbk=abc&sid=f14fc6dd&type=tcp#nederlands';
    final p = UriParsers.parseShareLink(link, id: '1')!;
    expect(
      ((p.outbound['tls'] as Map)['utls'] as Map)['fingerprint'],
      'android',
    );
    final xray = XrayConfigBuilder.build(p);
    expect(xray, contains('"security":"reality"'));
    expect(xray, contains('"fingerprint":"chrome"'));
    expect(xray, isNot(contains('"fingerprint":"android"')));
  });

  test('clash vless tcp with string tls and public-key becomes reality', () {
    const yaml = '''
proxies:
  - name: VLESS | TCP-test
    type: vless
    server: 1.2.3.4
    port: 39319
    uuid: 11111111-1111-1111-1111-111111111111
    tls: "true"
    sni: www.amd.com
    fingerprint: chrome
    public-key: abc
    short-id: abcd
    network: tcp
''';
    final profiles = SubscriptionParser.parse(yaml);
    expect(profiles, hasLength(1));
    final tls = profiles.first.outbound['tls'] as Map;
    expect(tls['server_name'], 'www.amd.com');
    expect((tls['reality'] as Map)['enabled'], isTrue);
    final xray = XrayConfigBuilder.build(profiles.first);
    expect(xray, contains('"security":"reality"'));
    expect(xray, contains('"serverName":"www.amd.com"'));
  });

  test('imports olcrtc share link with dedicated protocol', () {
    const link = 'olcrtc://jitsi?datachannel@https://meet.jit.si/123#Test';
    final p = UriParsers.parseShareLink(link, id: 'x');
    expect(p, isNotNull);
    expect(p!.protocol, ProxyProtocol.olcrtc);
    expect(p.rawUri, link);
    expect(p.outbound['provider'], 'jitsi');
    expect(p.outbound['transport'], 'datachannel');
    expect(p.outbound['room'], 'https://meet.jit.si/123');
    expect(p.outbound['key'], 'Test');
    expect(p.server, 'meet.jit.si');
    expect(p.serverPort, 443);
    expect(CoreRouter.resolve(p).isOk, isFalse);
  });

  test('imports olcrtc vp8 payload and valid key as connectable', () {
    const key =
        'd823fa01cb3e0609b67322f7cf984c4ee2e4ce2e294936fc24ef38c9e59f4799';
    final link =
        'olcrtc://wbstream?vp8channel<vp8-fps=60&vp8-batch=64>@room-01#$key\$RU / olc';
    final p = UriParsers.parseShareLink(link, id: 'x');
    expect(p, isNotNull);
    expect(p!.protocol, ProxyProtocol.olcrtc);
    expect(p.outbound['provider'], 'wbstream');
    expect(p.outbound['transport'], 'vp8channel');
    expect(p.outbound['vp8_fps'], 60);
    expect(p.outbound['vp8_batch'], 64);
    expect(p.name, 'RU / olc');
    expect(CoreRouter.resolve(p).core, VpnCoreId.olcrtc);
    final json = OlcrtcConfigBuilder.build(p);
    expect(json, contains('"socks_port":10809'));
    expect(OlcrtcConfigBuilder.redact(json), isNot(contains(key)));
    expect(json, isNot(contains('_thujia_trace')));
    final traced = OlcrtcConfigBuilder.build(
      p,
      tech: const TunTechOptions(trafficTrace: true),
    );
    expect(traced, contains('"_thujia_trace":true'));

    final previousAuth = LocalProxyAuth.current;
    LocalProxyAuth.current = const LocalProxyAuth(
      '0123456789abcdef',
      'fedcba9876543210',
    );
    addTearDown(() => LocalProxyAuth.current = previousAuth);
    final secured = jsonDecode(OlcrtcConfigBuilder.build(p)) as Map;
    expect(secured['_thujia_socks_auth'], {
      'username': '0123456789abcdef',
      'password': 'fedcba9876543210',
    });
    final yaml = OlcrtcConfigBuilder.toCliYaml(OlcrtcConfigBuilder.build(p));
    expect(yaml, contains('user: "0123456789abcdef"'));
    expect(yaml, contains('pass: "fedcba9876543210"'));
  });

  /// Golden: Clash Meta often ships grpc-opts without network=grpc.
  test('clash trojan grpc-opts infers transport and tls for xray', () {
    const yaml = '''
proxies:
  - name: Trojan gRPC
    type: trojan
    server: 1.2.3.4
    port: 443
    password: secret
    sni: www.example.com
    grpc-opts:
      grpc-service-name: GunService
''';
    final profiles = SubscriptionParser.parse(yaml);
    expect(profiles, hasLength(1));
    final ob = profiles.first.outbound;
    expect(ob['transport'], isA<Map>());
    expect((ob['transport'] as Map)['type'], 'grpc');
    expect((ob['transport'] as Map)['service_name'], 'GunService');
    final xray = XrayConfigBuilder.build(profiles.first);
    expect(xray, contains('"network":"grpc"'));
    expect(xray, contains('"serviceName":"GunService"'));
    expect(xray, contains('"security":"tls"'));
    expect(xray, contains('"protocol":"socks"'));
  });

  test('clash vmess grpc-opts without network still builds grpc+tls', () {
    const yaml = '''
proxies:
  - name: VMESS | gRPC
    type: vmess
    server: 1.2.3.4
    port: 443
    uuid: 11111111-1111-1111-1111-111111111111
    alterId: 0
    cipher: auto
    tls: true
    servername: www.example.com
    grpc-opts:
      grpc-service-name: ""
''';
    final profiles = SubscriptionParser.parse(yaml);
    expect(profiles, hasLength(1));
    expect((profiles.first.outbound['transport'] as Map)['type'], 'grpc');
    final xray = XrayConfigBuilder.build(profiles.first);
    expect(xray, contains('"network":"grpc"'));
    expect(xray, isNot(contains('"serviceName":""')));
    expect(xray, contains('"security":"tls"'));
  });

  test('clash vless network grpc + reality golden', () {
    const yaml = '''
proxies:
  - name: VLESS | gRPC
    type: vless
    server: 1.2.3.4
    port: 443
    uuid: 11111111-1111-1111-1111-111111111111
    tls: true
    servername: www.amd.com
    fingerprint: chrome
    public-key: abc
    short-id: abcd
    network: grpc
    grpc-opts:
      grpc-service-name: ""
''';
    final profiles = SubscriptionParser.parse(yaml);
    expect(profiles, hasLength(1));
    expect((profiles.first.outbound['transport'] as Map)['type'], 'grpc');
    final xray = XrayConfigBuilder.build(profiles.first);
    expect(xray, contains('"network":"grpc"'));
    expect(xray, contains('"security":"reality"'));
    expect(xray, contains('"serverName":"www.amd.com"'));
    expect(xray, isNot(contains('"serviceName":""')));
    final sing = SingboxConfigBuilder.build(profiles.first);
    expect(sing, contains('"alpn":["h2"]'));
    expect(sing, contains('"type":"grpc"'));
  });

  test('vmess title grpc without path stays tcp (not invented h2c)', () {
    final profile = Profile(
      id: '1',
      name: 'VMESS | gRPC',
      protocol: ProxyProtocol.vmess,
      server: 'example.com',
      serverPort: 443,
      outbound: {
        'type': 'vmess',
        'server': 'example.com',
        'server_port': 443,
        'uuid': '11111111-1111-1111-1111-111111111111',
        'security': 'auto',
        'alter_id': 0,
      },
    );
    final json = SingboxConfigBuilder.build(profile);
    expect(json, isNot(contains('"type":"grpc"')));
    expect(json, isNot(contains('"alpn":["h2"]')));
    expect(json, isNot(contains('"server_name":"example.com"')));
    final xray = XrayConfigBuilder.build(profile);
    expect(xray, contains('"network":"tcp"'));
    expect(xray, isNot(contains('"network":"grpc"')));
    expect(xray, isNot(contains('"security":"tls"')));
    expect(xray, isNot(contains('"serverName":"example.com"')));
  });

  test('vmess share link empty tls + title gRPC stays tcp in Xray', () {
    final payload = base64Encode(
      utf8.encode(
        jsonEncode({
          'v': '2',
          'ps': 'VMESS | gRPC',
          'add': 'host.example',
          'port': '35455',
          'id': '11111111-1111-1111-1111-111111111111',
          'aid': '0',
          'scy': 'auto',
          'net': 'tcp',
          'tls': '',
        }),
      ),
    );
    final p = UriParsers.parseShareLink('vmess://$payload', id: '1')!;
    expect(p.outbound['tls'], isNull);
    expect(p.outbound['transport'], isNull);
    final xray = XrayConfigBuilder.build(p);
    expect(xray, contains('"network":"tcp"'));
    expect(xray, isNot(contains('"network":"grpc"')));
    expect(xray, isNot(contains('"security":"tls"')));
    expect(xray, isNot(contains('"serverName":"host.example"')));
  });

  test('vmess net=tcp title gRPC copies path into grpc serviceName', () {
    final payload = base64Encode(
      utf8.encode(
        jsonEncode({
          'v': '2',
          'ps': 'VMESS | gRPC',
          'add': 'host.example',
          'port': '35455',
          'id': '11111111-1111-1111-1111-111111111111',
          'aid': '0',
          'scy': 'auto',
          'net': 'tcp',
          'tls': '',
          'path': 'GunService',
        }),
      ),
    );
    final p = UriParsers.parseShareLink('vmess://$payload', id: '1')!;
    expect(p.outbound['path'], 'GunService');
    expect(p.outbound['tls'], isNull);
    final xray = XrayConfigBuilder.build(p);
    expect(xray, contains('"network":"grpc"'));
    expect(xray, contains('"serviceName":"GunService"'));
    expect(xray, isNot(contains('"security":"tls"')));
  });

  test('hysteria2 URI keeps obfs salamander alpn and drops utls fingerprint', () {
    const link =
        'hysteria2://secret@1.2.3.4:443?obfs=salamander&obfs-password=obfs-secret'
        '&alpn=h3&fp=ios&sni=www.example.com&ech=deadbeef#hy2';
    final p = UriParsers.parseShareLink(link, id: '1')!;
    expect(p.protocol, ProxyProtocol.hysteria2);
    final obfs = p.outbound['obfs'] as Map;
    expect(obfs['type'], 'salamander');
    expect(obfs['password'], 'obfs-secret');
    final tls = p.outbound['tls'] as Map;
    expect(tls['alpn'], ['h3']);
    expect(tls.containsKey('utls'), isFalse);
    expect(p.outbound.containsKey('ech'), isFalse);
    final config = SingboxConfigBuilder.build(p);
    expect(config, contains('"type":"hysteria2"'));
    expect(config, contains('"action":"sniff"'));
    expect(config, contains('"obfs"'));
    expect(config, contains('"salamander"'));
    expect(config, contains('"alpn":["h3"]'));
    expect(config, isNot(contains('"utls"')));
    expect(config, isNot(contains('"fingerprint"')));
    expect(config, isNot(contains('"ech"')));
    expect(config, isNot(contains('"detour"')));
  });

  test('trojan URI security=none has no TLS in sing-box or Xray', () {
    const link = 'trojan://secret@1.2.3.4:443?security=none&type=tcp#plain';
    final p = UriParsers.parseShareLink(link, id: '1')!;
    expect(p.outbound['tls'], isA<Map>());
    expect((p.outbound['tls'] as Map)['enabled'], isFalse);
    final singMap =
        jsonDecode(SingboxConfigBuilder.build(p)) as Map<String, dynamic>;
    final singOut = (singMap['outbounds'] as List).first as Map;
    expect(singOut.containsKey('tls'), isFalse);
    expect(jsonEncode(singMap), isNot(contains('"detour"')));
    final xray = XrayConfigBuilder.build(p);
    expect(xray, contains('"protocol":"trojan"'));
    expect(xray, isNot(contains('"security":"tls"')));
    expect(xray, isNot(contains('"tlsSettings"')));
  });

  test('trojan gRPC security=none does not invent TLS SNI=host', () {
    const link =
        'trojan://secret@host.example:34956?security=none&serviceName=&type=grpc#TROJAN gRPC';
    final p = UriParsers.parseShareLink(link, id: '1')!;
    expect((p.outbound['tls'] as Map)['enabled'], isFalse);
    final xray = XrayConfigBuilder.build(p);
    expect(xray, contains('"network":"grpc"'));
    expect(xray, isNot(contains('"security":"tls"')));
    expect(xray, isNot(contains('"serverName":"host.example"')));
  });

  test('huge vless pqv still keeps sid sni type grpc', () {
    final pqv = 'A' * 8000;
    final link =
        'vless://11111111-1111-1111-1111-111111111111@utcfetcherdotnet.truemargin.ru:25320'
        '?encryption=none&fp=chrome&pbk=abc&pqv=$pqv&security=reality'
        '&serviceName=&sid=b81f885868&sni=www.amd.com&spx=%2F904a&type=grpc#VLESS gRPC';
    final p = UriParsers.parseShareLink(link, id: '1')!;
    final tls = p.outbound['tls'] as Map;
    expect(tls['server_name'], 'www.amd.com');
    expect((tls['reality'] as Map)['short_id'], 'b81f885868');
    expect((tls['reality'] as Map)['spider_x'], '/904a');
    expect((p.outbound['transport'] as Map)['type'], 'grpc');
    expect(p.outbound['encryption'], 'none');
    expect(p.outbound['pqv'], pqv);
    final xray = XrayConfigBuilder.build(p);
    expect(xray, contains('"shortId":"b81f885868"'));
    expect(xray, contains('"serverName":"www.amd.com"'));
    expect(xray, contains('"spiderX":"/904a"'));
    expect(xray, contains('"network":"grpc"'));
    // pqv is REALITY mldsa65Verify; VLESS encryption stays none.
    expect(xray, contains('"encryption":"none"'));
    expect(xray, contains('"mldsa65Verify":"$pqv"'));
    final sing = SingboxConfigBuilder.build(p);
    expect(sing, isNot(contains('"spider_x"')));
    expect(sing, isNot(contains('"spiderX"')));
  });

  test('vless encryption and pqv round-trip into Xray JSON', () {
    const link =
        'vless://11111111-1111-1111-1111-111111111111@1.2.3.4:443'
        '?encryption=mlkem768x25519plus&pqv=PQpublicKeyBlob&security=reality'
        '&sni=www.example.com&fp=chrome&pbk=abc&sid=abcd&type=tcp#PQ';
    final p = UriParsers.parseShareLink(link, id: '1')!;
    expect(p.outbound['encryption'], 'mlkem768x25519plus');
    expect(p.outbound['pqv'], 'PQpublicKeyBlob');
    expect(CoreRouter.resolve(p).core, VpnCoreId.xray);
    expect(
      CoreRouter.resolve(p, preference: VpnCorePreference.singbox).errorKey,
      'coreProtocolMismatch',
    );
    final xray = XrayConfigBuilder.build(p);
    expect(xray, contains('"encryption":"mlkem768x25519plus"'));
    expect(xray, contains('"mldsa65Verify":"PQpublicKeyBlob"'));
  });

  test('ss SIP002 plugin and plugin-opts are kept', () {
    // method:password base64 of aes-256-gcm:secret
    const userInfo = 'YWVzLTI1Ni1nY206c2VjcmV0';
    final link =
        'ss://$userInfo@1.2.3.4:8388'
        '?plugin=v2ray-plugin%3Bmode%3Dwebsocket%3Btls%3Bhost%3Dexample.com'
        '#SS%20WS';
    final p = UriParsers.parseShareLink(link, id: '1')!;
    expect(p.protocol, ProxyProtocol.shadowsocks);
    expect(p.outbound['plugin'], 'v2ray-plugin');
    expect(p.outbound['plugin_opts'], 'mode=websocket;tls;host=example.com');
    // Xray has no SIP003 host: Auto routes plugin profiles to sing-box.
    expect(() => XrayConfigBuilder.build(p), throwsUnsupportedError);
    expect(CoreRouter.autoCoreFor(p), VpnCoreId.singbox);
    final sing = SingboxConfigBuilder.build(p);
    expect(sing, contains('"plugin":"v2ray-plugin"'));
    expect(
      sing,
      contains('"plugin_opts":"mode=websocket;tls;host=example.com"'),
    );
  });

  test('lucx masking Naive keeps SNI distinct from TCP host', () {
    const link =
        'naive+https://user:pass@public.example.com:443'
        '?sni=naive.example.com#Naive%20Masking';
    final p = UriParsers.parseShareLink(link, id: '1')!;
    expect(p.server, 'public.example.com');
    expect(p.serverPort, 443);
    expect((p.outbound['tls'] as Map)['server_name'], 'naive.example.com');
    final sing = jsonDecode(SingboxConfigBuilder.build(p)) as Map;
    Map? findNaive(dynamic node) {
      if (node is Map) {
        if (node['type'] == 'naive') return Map<String, dynamic>.from(node);
        for (final v in node.values) {
          final hit = findNaive(v);
          if (hit != null) return hit;
        }
      } else if (node is List) {
        for (final v in node) {
          final hit = findNaive(v);
          if (hit != null) return hit;
        }
      }
      return null;
    }

    final naive = findNaive(sing)!;
    expect(naive['server'], 'public.example.com');
    expect((naive['tls'] as Map)['server_name'], 'naive.example.com');
  });

  test('lucx masking REALITY keeps dest SNI while address is public host', () {
    const link =
        'vless://11111111-1111-1111-1111-111111111111@public.example.com:443'
        '?encryption=none&security=reality&sni=i.s-microsoft.com'
        '&fp=chrome&pbk=abc&sid=abcd&type=tcp#VLESS%20Masking';
    final p = UriParsers.parseShareLink(link, id: '1')!;
    expect(p.server, 'public.example.com');
    expect((p.outbound['tls'] as Map)['server_name'], 'i.s-microsoft.com');
    SingboxConfigBuilder.normalizeOutbound(p.outbound, p);
    expect((p.outbound['tls'] as Map)['server_name'], 'i.s-microsoft.com');
    final xray = XrayConfigBuilder.build(p);
    expect(xray, contains('"address":"public.example.com"'));
    expect(xray, contains('"serverName":"i.s-microsoft.com"'));
  });

  test('lucx masking XHTTP keeps explicit SNI', () {
    const link =
        'vless://11111111-1111-1111-1111-111111111111@public.example.com:443'
        '?encryption=none&security=tls&sni=xhttp.example.com'
        '&type=xhttp&path=%2Fx&host=xhttp.example.com#XHTTP';
    final p = UriParsers.parseShareLink(link, id: '1')!;
    expect(p.server, 'public.example.com');
    expect((p.outbound['tls'] as Map)['server_name'], 'xhttp.example.com');
    expect((p.outbound['transport'] as Map)['type'], 'xhttp');
    SingboxConfigBuilder.normalizeOutbound(p.outbound, p);
    expect((p.outbound['tls'] as Map)['server_name'], 'xhttp.example.com');
  });

  test('effectiveOutbound ignores rawUri from a different vless port', () {
    const tcpLink =
        'vless://11111111-1111-1111-1111-111111111111@utcfetcherdotnet.truemargin.ru:39319'
        '?encryption=none&security=none&type=tcp#VLESS TCP';
    const grpcLink =
        'vless://11111111-1111-1111-1111-111111111111@utcfetcherdotnet.truemargin.ru:25320'
        '?encryption=none&fp=chrome&pbk=abc&security=reality'
        '&serviceName=&sid=b81f885868&sni=www.amd.com&type=grpc#VLESS gRPC';
    final tcp = UriParsers.parseShareLink(tcpLink, id: 'tcp')!;
    final mismatched = Profile(
      id: tcp.id,
      name: tcp.name,
      protocol: tcp.protocol,
      server: tcp.server,
      serverPort: tcp.serverPort,
      outbound: tcp.outbound,
      rawUri: grpcLink,
    );
    final ob = UriParsers.effectiveOutbound(mismatched);
    expect(ob['server_port'], 39319);
    expect((ob['transport'] as Map?)?['type'], anyOf(isNull, 'tcp'));
    final xray = XrayConfigBuilder.build(mismatched);
    expect(xray, contains('"port":39319'));
    expect(xray, isNot(contains('"port":25320')));
    expect(xray, isNot(contains('"network":"grpc"')));
  });

  test('clash hysteria2 copies obfs and alpn', () {
    const yaml = '''
proxies:
  - name: HY2
    type: hysteria2
    server: 1.2.3.4
    port: 443
    password: secret
    sni: www.example.com
    obfs: salamander
    obfs-password: hop
    alpn:
      - h3
    fingerprint: ios
''';
    final profiles = SubscriptionParser.parse(yaml);
    expect(profiles, hasLength(1));
    final ob = profiles.first.outbound;
    expect((ob['obfs'] as Map)['type'], 'salamander');
    expect((ob['obfs'] as Map)['password'], 'hop');
    expect((ob['tls'] as Map)['alpn'], ['h3']);
    expect((ob['tls'] as Map).containsKey('utls'), isFalse);
    final sing = SingboxConfigBuilder.build(profiles.first);
    expect(sing, contains('"obfs"'));
    expect(sing, isNot(contains('"utls"')));
    expect(sing, isNot(contains('"fingerprint"')));
    expect(sing, isNot(contains('"detour"')));
  });

  test('tt share link without TLV stays unknown, not tuic', () {
    final p = UriParsers.parseShareLink('tt://host.example:443#node', id: '1')!;
    expect(p.protocol, ProxyProtocol.unknown);
    expect(p.outbound['type'], 'direct');
  });

  test('tt://? TLV deep link is TrustTunnel not unknown', () {
    final uri = TrustTunnelDeepLink.encodeShareLink(
      const TrustTunnelFields(
        hostname: 'vpn.example.com',
        addresses: ['1.2.3.4:443'],
        customSni: 'example.org',
        username: 'premium',
        password: 's3cretPass',
        name: 'Finland TT',
      ),
    );
    expect(uri.startsWith('tt://?'), isTrue);
    final p = UriParsers.parseShareLink(uri, id: '1')!;
    expect(p.protocol, ProxyProtocol.trusttunnel);
    expect(p.server, '1.2.3.4');
    expect(p.serverPort, 443);
    expect(p.name, 'Finland TT');
    expect(p.outbound['hostname'], 'vpn.example.com');
    expect(p.outbound['username'], 'premium');
    expect(p.outbound['upstream_protocol'], 'http2');
    expect(p.outbound['custom_sni'], 'example.org');
    final ini = TrustTunnelConfigBuilder.build(p);
    expect(ini, contains('hostname = "vpn.example.com"'));
    expect(ini, contains('1.2.3.4:443'));
    expect(ini, contains('upstream_protocol = "http2"'));
    expect(ini, contains('killswitch_enabled = false'));
    expect(ini, contains('has_ipv6 = false'));
    expect(ini, contains('dns_upstreams = ["1.1.1.1", "8.8.8.8"]'));
    expect(ini, contains('10.0.0.0/8'));
    expect(ini, contains('s3cretPass'));
    expect(TrustTunnelConfigBuilder.redact(ini), contains('password = "***"'));
    expect(TrustTunnelConfigBuilder.redact(ini), isNot(contains('s3cretPass')));
  });

  test('tt://? TLV v2 deep link is accepted', () {
    final uri = TrustTunnelDeepLink.encodeShareLink(
      const TrustTunnelFields(
        version: 2,
        hostname: 'v2.example.com',
        addresses: ['5.6.7.8:443'],
        username: 'u2',
        password: 'p2',
        name: 'TT v2',
      ),
    );
    final p = UriParsers.parseShareLink(uri, id: 'v2');
    expect(p, isNotNull);
    expect(p!.protocol, ProxyProtocol.trusttunnel);
    expect(p.outbound['hostname'], 'v2.example.com');
    expect(p.name, 'TT v2');
  });

  test('lucx credential-style tt link builds TrustTunnel config', () {
    const link =
        'tt://premium:s3cret@vpn.example.com:443?security=tls'
        '&sni=edge.example.com&alpn=h2&client_random_prefix=abc#TT';
    final p = UriParsers.parseShareLink(link, id: '1')!;
    expect(p.protocol, ProxyProtocol.trusttunnel);
    expect(p.outbound['addresses'], ['vpn.example.com:443']);
    expect(p.outbound['custom_sni'], 'edge.example.com');
    expect(p.outbound['client_random'], 'abc');
    final ini = TrustTunnelConfigBuilder.build(p);
    expect(ini, contains('username = "premium"'));
    expect(ini, contains('custom_sni = "edge.example.com"'));
  });

  test('incomplete qwdtt link without hashes is not imported', () {
    final p = UriParsers.parseShareLink(
      'qwdtt://config?peer=1.2.3.4:56000&workers=16',
      id: '1',
    );
    expect(p, isNull);
  });

  test('qwdtt://config with live VK hashes is connectable', () {
    const link =
        'qwdtt://config?name=NL&peer=1.2.3.4:56000&hashes=vkhash1,vkhash2'
        '&pass=s3cret&workers=16';
    final p = UriParsers.parseShareLink(link, id: '1')!;
    expect(p.protocol, ProxyProtocol.qwdtt);
    expect(p.server, '1.2.3.4');
    expect(p.serverPort, 56000);
    expect(p.outbound['peer'], '1.2.3.4:56000');
    expect(p.outbound['hashes'], 'vkhash1,vkhash2');
    expect(p.canConnect(), isTrue);
    expect(CoreRouter.resolve(p).core, VpnCoreId.qwdtt);
    final qJson = QwdttConfigBuilder.build(p);
    expect(qJson, contains('"peer":"1.2.3.4:56000"'));
    expect(qJson, contains('"udp_listen_port":9000'));
    expect(
      QwdttConfigBuilder.udpPortForSocks(QwdttConfigBuilder.socksPort),
      9000,
    );
    expect(
      QwdttConfigBuilder.udpPortForSocks(QwdttConfigBuilder.probeSocksBasePort),
      9100,
    );
    expect(
      QwdttConfigBuilder.udpPortForSocks(
        QwdttConfigBuilder.probeSocksBasePort + 2,
      ),
      9102,
    );
    final liveArgs = QwdttConfigBuilder.cliArgs(
      peer: '1.2.3.4:56000',
      hashes: 'h',
      password: 'p',
    );
    expect(liveArgs, containsAllInOrder(['-listen', '127.0.0.1:9000']));
    expect(liveArgs, containsAllInOrder(['-socks', '127.0.0.1:10812']));
    final probeArgs = QwdttConfigBuilder.cliArgs(
      peer: '1.2.3.4:56000',
      hashes: 'h',
      password: 'p',
      socksListenPort: 10822,
    );
    expect(probeArgs, containsAllInOrder(['-listen', '127.0.0.1:9100']));
    expect(QwdttConfigBuilder.redact(qJson), isNot(contains('s3cret')));
    expect(QwdttConfigBuilder.redact(qJson), isNot(contains('vkhash1')));

    final previousAuth = LocalProxyAuth.current;
    LocalProxyAuth.current = const LocalProxyAuth(
      '0123456789abcdef',
      'fedcba9876543210',
    );
    addTearDown(() => LocalProxyAuth.current = previousAuth);
    final authJson = jsonDecode(QwdttConfigBuilder.build(p)) as Map;
    expect(authJson['_thujia_socks_auth'], {
      'username': '0123456789abcdef',
      'password': 'fedcba9876543210',
    });
    final authArgs = QwdttConfigBuilder.cliArgs(
      peer: '1.2.3.4:56000',
      hashes: 'h',
      password: 'p',
    );
    expect(
      authArgs,
      containsAllInOrder([
        '-socks-auth',
        '-socks-user',
        '0123456789abcdef',
        '-socks-pass',
        'fedcba9876543210',
      ]),
    );
  });

  test('incomplete csqtt v1 link without hashes is not imported', () {
    final p = UriParsers.parseShareLink(
      'csqtt://s3cret@1.2.3.4:46000#NL',
      id: '1',
    );
    expect(p, isNull);
  });

  test('csqtt v2 link with VK hashes is connectable', () {
    const link =
        'csqtt://connect?v=2&host=1.2.3.4&peer=46000&password=s3cret'
        '&hashes=vkhashvalue123456+secondhashvalue12#NL%20CSQTT';
    final p = UriParsers.parseShareLink(link, id: '1')!;
    expect(p.protocol, ProxyProtocol.csqtt);
    expect(p.server, '1.2.3.4');
    expect(p.serverPort, 46000);
    expect(p.name, 'NL CSQTT');
    expect(p.outbound['peer'], '1.2.3.4:46000');
    expect(p.outbound['hashes'], 'vkhashvalue123456,secondhashvalue12');
    expect(p.canConnect(), isTrue);
    expect(CoreRouter.resolve(p).core, VpnCoreId.csqtt);
    final json = CsqttConfigBuilder.build(p);
    expect(json, contains('"peer":"1.2.3.4:46000"'));
    expect(json, contains('"udp_listen_port":9010'));
    expect(
      CsqttConfigBuilder.udpPortForSocks(CsqttConfigBuilder.socksPort),
      9010,
    );
    expect(
      CsqttConfigBuilder.udpPortForSocks(CsqttConfigBuilder.probeSocksBasePort),
      9210,
    );
    final liveArgs = CsqttConfigBuilder.cliArgs(
      peer: '1.2.3.4:46000',
      hashes: 'h',
      password: 'p',
    );
    expect(liveArgs, containsAllInOrder(['-listen', '127.0.0.1:9010']));
    expect(liveArgs, containsAllInOrder(['-socks', '127.0.0.1:10815']));
    final probeArgs = CsqttConfigBuilder.cliArgs(
      peer: '1.2.3.4:46000',
      hashes: 'h',
      password: 'p',
      socksListenPort: 10835,
    );
    expect(probeArgs, containsAllInOrder(['-listen', '127.0.0.1:9210']));
    expect(CsqttConfigBuilder.redact(json), isNot(contains('s3cret')));
    expect(CsqttConfigBuilder.redact(json), isNot(contains('vkhashvalue')));
  });

  test('csqtt v2 strips VK call join URLs from hashes', () {
    const link =
        'csqtt://connect?v=2&host=203.0.113.9&peer=46000&password=pw'
        '&hashes=https://vk.com/call/join/vkhashvalue123456';
    final p = UriParsers.parseShareLink(link, id: '1')!;
    expect(p.outbound['hashes'], 'vkhashvalue123456');
    expect(p.canConnect(), isTrue);
  });

  test('Clash csqtt proxy is kept on refresh', () {
    const yaml = '''
proxies:
  - name: NL CSQTT
    type: csqtt
    server: 203.0.113.9
    port: 46000
    password: s3cret
    hashes: vkhashvalue123456
    workers: 18
''';
    final profiles = SubscriptionParser.parse(yaml);
    expect(profiles, hasLength(1));
    expect(profiles.first.protocol, ProxyProtocol.csqtt);
    expect(profiles.first.outbound['peer'], '203.0.113.9:46000');
    expect(profiles.first.outbound['hashes'], 'vkhashvalue123456');
    expect(profiles.first.canConnect(), isTrue);
  });

  test('JSON csqtt proxy is kept on refresh', () {
    const json = '''
[
  {
    "name": "NL CSQTT",
    "type": "csqtt",
    "server": "203.0.113.9",
    "port": 46000,
    "password": "s3cret",
    "hashes": "vkhashvalue123456+secondhashvalue12"
  }
]
''';
    final profiles = SubscriptionParser.parse(json);
    expect(profiles, hasLength(1));
    expect(profiles.first.protocol, ProxyProtocol.csqtt);
    expect(profiles.first.outbound['peer'], '203.0.113.9:46000');
    expect(
      profiles.first.outbound['hashes'],
      'vkhashvalue123456,secondhashvalue12',
    );
    expect(profiles.first.canConnect(), isTrue);
  });

  test('wdtt:// compact link is connectable qWDTT', () {
    final p = UriParsers.parseShareLink(
      'wdtt://203.0.113.9:3478:51820:1080:passw:hashvalue',
      id: '1',
    )!;
    expect(p.protocol, ProxyProtocol.qwdtt);
    expect(p.outbound['peer'], '203.0.113.9:3478');
    expect(p.outbound['password'], 'passw');
    expect(p.outbound['hashes'], 'hashvalue');
    expect(p.canConnect(), isTrue);
  });

  test('wireguard:// becomes sing-box endpoints not outbound type', () {
    const link =
        'wireguard://cHJpdmF0ZWtleQ==@nl.example.com:40199'
        '?publickey=cHVibGlja2V5&address=10.0.0.2/32&mtu=1420#NL%20WG';
    final p = UriParsers.parseShareLink(link, id: '1')!;
    expect(p.protocol, ProxyProtocol.wireguard);
    expect(p.server, 'nl.example.com');
    expect(p.serverPort, 40199);
    expect(p.canConnect(), isTrue);
    final decoded =
        jsonDecode(SingboxConfigBuilder.build(p)) as Map<String, dynamic>;
    expect(decoded['endpoints'], isA<List>());
    final ep = (decoded['endpoints'] as List).first as Map;
    expect(ep['type'], 'wireguard');
    expect(ep['tag'], 'proxy');
    expect(ep['address'], ['10.0.0.2/32']);
    expect(ep['private_key'], 'cHJpdmF0ZWtleQ==');
    final peer = (ep['peers'] as List).first as Map;
    expect(peer['address'], 'nl.example.com');
    expect(peer['port'], 40199);
    expect(peer['public_key'], 'cHVibGlja2V5');
    expect(peer['allowed_ips'], ['0.0.0.0/0']);
    final outs = decoded['outbounds'] as List;
    expect(outs, hasLength(1));
    expect((outs.first as Map)['type'], 'direct');
    expect(decoded['route']['final'], 'proxy');
    expect(jsonEncode(decoded['route']), isNot(contains('"sniff"')));
  });

  test('stock WireGuard conf is WG not AWG and uses endpoints', () {
    const conf = '''
[Interface]
PrivateKey = clientPriv=
Address = 10.0.0.2/32
MTU = 1420

[Peer]
PublicKey = serverPub=
Endpoint = 203.0.113.24:40199
AllowedIPs = 0.0.0.0/0, ::/0
PersistentKeepalive = 25
''';
    final profiles = SubscriptionParser.parse(conf);
    expect(profiles, hasLength(1));
    final p = profiles.first;
    expect(p.protocol, ProxyProtocol.wireguard);
    expect(p.server, '203.0.113.24');
    expect(p.serverPort, 40199);
    expect(p.outbound['private_key'], 'clientPriv=');
    expect(p.outbound['peer_public_key'], 'serverPub=');
    expect(p.outbound['local_address'], ['10.0.0.2/32']);
    final decoded =
        jsonDecode(SingboxConfigBuilder.build(p)) as Map<String, dynamic>;
    expect((decoded['endpoints'] as List).first['type'], 'wireguard');
    expect(((decoded['outbounds'] as List).first as Map)['type'], 'direct');
  });

  test('mierus:// is parsed and routes to embedded sing-box on mobile', () {
    const link =
        'mierus://alice:s3cret@nl.example.com?port=20100&protocol=TCP'
        '&mtu=1400&multiplexing=MULTIPLEXING_LOW#NL%20Mieru';
    final p = UriParsers.parseShareLink(link, id: '1')!;
    expect(p.protocol, ProxyProtocol.mieru);
    expect(p.server, 'nl.example.com');
    expect(p.serverPort, 20100);
    expect(p.outbound['username'], 'alice');
    expect(p.outbound['password'], 's3cret');
    expect(p.canConnect(), isTrue);
    expect(p.connectBlockKey(), isNull);
    expect(CoreRouter.resolve(p).core, VpnCoreId.singbox);
    final mieruJson = jsonDecode(MieruConfigBuilder.build(p)) as Map;
    expect(mieruJson['socks5Port'], 10811);
    expect(mieruJson['activeProfile'], 'default');
    expect(
      MieruConfigBuilder.redact(MieruConfigBuilder.build(p)),
      isNot(contains('s3cret')),
    );
    expect(SubscriptionParser.parse(link), hasLength(1));

    final spaced = UriParsers.parseShareLink(
      'mierus://alice:%20secret%20@nl.example.com?port=20100',
      id: '2',
    )!;
    final spacedConfig = jsonDecode(MieruConfigBuilder.build(spaced)) as Map;
    final spacedProfile = (spacedConfig['profiles'] as List).single as Map;
    expect((spacedProfile['user'] as Map)['password'], ' secret ');
  });

  test('mieru disables RPC and adds loopback SOCKS auth', () {
    final p = UriParsers.parseShareLink(
      'mierus://alice:s3cret@nl.example.com?port=20100',
      id: 'auth',
    )!;
    final previous = LocalProxyAuth.current;
    LocalProxyAuth.current = const LocalProxyAuth(
      '0123456789abcdef',
      'fedcba9876543210',
    );
    addTearDown(() => LocalProxyAuth.current = previous);
    final config = jsonDecode(MieruConfigBuilder.build(p)) as Map;
    expect(config['rpcPort'], 0);
    final auth = (config['socks5Authentication'] as List).single as Map;
    expect(auth['user'], '0123456789abcdef');
    expect(auth['password'], 'fedcba9876543210');
    expect(
      MieruConfigBuilder.redact(MieruConfigBuilder.build(p)),
      isNot(contains('fedcba9876543210')),
    );
  });

  test('tg://proxy and t.me/proxy are ignored (MTProto is not a VPN)', () {
    expect(
      UriParsers.parseShareLink(
        'tg://proxy?server=nl.example.com&port=44630&secret=eesecret#NL%20MTProto',
        id: '1',
      ),
      isNull,
    );
    expect(
      UriParsers.parseShareLink(
        'https://t.me/proxy?server=1.2.3.4&port=443&secret=aabb',
        id: '1',
      ),
      isNull,
    );
  });

  test('Clash mieru and tun inbound parse; tun cannot connect', () {
    const yaml = '''
proxies:
  - name: NL Mieru
    type: mieru
    server: nl.example.com
    port: 20100
    username: alice
    password: s3cret
    transport: TCP
  - name: NL TUN
    type: tun
  - name: NL Tunnel
    type: tunnel
    server: 127.0.0.1
    port: 40497
''';
    final profiles = SubscriptionParser.parse(yaml);
    expect(profiles, hasLength(3));
    expect(profiles[0].protocol, ProxyProtocol.mieru);
    expect(profiles[0].canConnect(), isTrue);
    expect(CoreRouter.resolve(profiles[0]).core, VpnCoreId.singbox);
    expect(profiles[1].protocol, ProxyProtocol.panelInbound);
    expect(profiles[1].outbound['panel_protocol'], 'tun');
    expect(profiles[1].canConnect(), isFalse);
    expect(profiles[1].connectBlockKey(), 'panelInboundNotClient');
    expect(profiles[2].protocol, ProxyProtocol.panelInbound);
    expect(profiles[2].outbound['panel_protocol'], 'tunnel');
  });

  test('anytls share link and Clash type map to sing-box', () {
    final p = UriParsers.parseShareLink(
      'anytls://s3cret@nl.example.com:443?sni=www.cloudflare.com&insecure=1#NL AnyTLS',
      id: '1',
    )!;
    expect(p.protocol, ProxyProtocol.anytls);
    expect(p.server, 'nl.example.com');
    expect(p.serverPort, 443);
    expect(p.outbound['password'], 's3cret');
    expect((p.outbound['tls'] as Map)['server_name'], 'www.cloudflare.com');
    expect((p.outbound['tls'] as Map)['insecure'], isTrue);
    expect(p.canConnect(), isTrue);
    expect(CoreRouter.resolve(p).core, VpnCoreId.singbox);
    final json = SingboxConfigBuilder.build(p);
    expect(json, contains('"type":"anytls"'));
    expect(json, contains('"password":"s3cret"'));
    expect(json, contains('"mixed"'));
    expect(json, contains('10814'));

    final atInPass = UriParsers.parseShareLink(
      'anytls://p%40ss@nl.example.com:8443?fp=chrome&alpn=h2#AT',
      id: '2',
    )!;
    expect(atInPass.server, 'nl.example.com');
    expect(atInPass.serverPort, 8443);
    expect(atInPass.outbound['password'], 'p@ss');
    expect((atInPass.outbound['tls'] as Map)['utls'], isNotNull);

    final colonInPass = UriParsers.parseShareLink(
      'anytls://part%3Asecret@nl.example.com:443',
      id: '3',
    )!;
    expect(colonInPass.outbound['password'], 'part:secret');
    final spacedPassword = UriParsers.parseShareLink(
      'anytls://%20secret%20@nl.example.com:443',
      id: '5',
    )!;
    final spacedJson = SingboxConfigBuilder.build(spacedPassword);
    expect(spacedJson, contains('"password":" secret "'));
    expect(
      UriParsers.parseShareLink('anytls://secret@nl.example.com:0', id: '4'),
      isNull,
    );

    const yaml = '''
proxies:
  - name: Clash AnyTLS
    type: anytls
    server: 1.2.3.4
    port: 8443
    password: clash-pass
    sni: a.example.com
    skip-cert-verify: true
''';
    final clash = SubscriptionParser.parse(yaml);
    expect(clash, hasLength(1));
    expect(clash.first.protocol, ProxyProtocol.anytls);
    expect(clash.first.outbound['password'], 'clash-pass');
    expect(clash.first.canConnect(), isTrue);
  });

  test('Clash qwdtt proxy is kept on refresh', () {
    const yaml = '''
proxies:
  - name: NL qWDTT
    type: qwdtt
    server: 203.0.113.9
    port: 56000
    password: s3cret
    hashes: vkhash1,vkhash2
    workers: 8
''';
    final profiles = SubscriptionParser.parse(yaml);
    expect(profiles, hasLength(1));
    expect(profiles.first.protocol, ProxyProtocol.qwdtt);
    expect(profiles.first.outbound['peer'], '203.0.113.9:56000');
    expect(profiles.first.outbound['hashes'], 'vkhash1,vkhash2');
    expect(profiles.first.canConnect(), isTrue);
  });

  test('anytls without password is not connectable', () {
    final p = Profile(
      id: '1',
      name: 'Bad AnyTLS',
      protocol: ProxyProtocol.anytls,
      server: '1.2.3.4',
      serverPort: 443,
      outbound: {'type': 'anytls', 'server': '1.2.3.4', 'server_port': 443},
    );
    expect(p.canConnect(), isFalse);
    expect(p.connectBlockKey(), 'coreNotReady');
  });

  test('tuic share link is not TrustTunnel and builds QUIC outbound', () {
    final p = UriParsers.parseShareLink(
      'tuic://11111111-1111-1111-1111-111111111111:pw@quic.example.com:443?sni=quic.example.com&alpn=h3&congestion_control=bbr#TUIC NL',
      id: '1',
    )!;
    expect(p.protocol, ProxyProtocol.tuic);
    expect(p.server, 'quic.example.com');
    expect(p.outbound['uuid'], '11111111-1111-1111-1111-111111111111');
    expect(p.outbound['password'], 'pw');
    expect(p.outbound['congestion_control'], 'bbr');
    expect((p.outbound['tls'] as Map)['alpn'], ['h3']);
    expect(p.canConnect(), isTrue);
    expect(CoreRouter.resolve(p).core, VpnCoreId.singbox);
    expect(SingboxConfigBuilder.supportsUdpRelay(p), isTrue);
    final json = SingboxConfigBuilder.build(p);
    expect(json, contains('"type":"tuic"'));
    expect(json, isNot(contains('"utls"')));

    const yaml = '''
proxies:
  - name: Clash TUIC
    type: tuic
    server: 5.6.7.8
    port: 443
    uuid: 11111111-1111-1111-1111-111111111111
    password: tuic-pass
    sni: tuic.example.com
    alpn:
      - h3
    congestion-control: bbr
    udp-relay-mode: native
''';
    final clash = SubscriptionParser.parse(yaml);
    expect(clash, hasLength(1));
    expect(clash.first.protocol, ProxyProtocol.tuic);
    expect(clash.first.outbound['congestion_control'], 'bbr');
    expect(clash.first.outbound['udp_relay_mode'], 'native');
    expect((clash.first.outbound['tls'] as Map).containsKey('utls'), isFalse);
  });

  test('hysteria2 gecko obfs is kept, not rewritten to salamander', () {
    final p = UriParsers.parseShareLink(
      'hysteria2://secret@hy2.example.com:443?obfs=gecko&obfs-password=hop&sni=hy2.example.com#HY2 gecko',
      id: '1',
    )!;
    expect(p.protocol, ProxyProtocol.hysteria2);
    expect((p.outbound['obfs'] as Map)['type'], 'gecko');
    expect((p.outbound['obfs'] as Map)['password'], 'hop');
  });

  test('TrustTunnel on Windows uses SOCKS listener for TUN wrap', () {
    final p = UriParsers.parseShareLink(
      TrustTunnelDeepLink.encodeShareLink(
        const TrustTunnelFields(
          hostname: 'vpn.example.com',
          addresses: ['1.2.3.4:443'],
          customSni: 'example.org',
          username: 'premium',
          password: 's3cretPass',
          name: 'Finland TT',
        ),
      ),
      id: '1',
    )!;
    final ini = TrustTunnelConfigBuilder.build(p, windowsSocks: true);
    expect(ini, contains('[listener.socks]'));
    expect(
      ini,
      contains(
        'address = "${TrustTunnelConfigBuilder.socksListenHost}:${TrustTunnelConfigBuilder.socksListenPort}"',
      ),
    );
    expect(ini, isNot(contains('[listener.tun]')));
  });
}
