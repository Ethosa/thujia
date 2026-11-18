import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:vpn_mastery/features/subscription/uri_parsers.dart';
import 'package:vpn_mastery/features/vpn/core_router.dart';
import 'package:vpn_mastery/features/vpn/singbox_config.dart';
import 'package:vpn_mastery/features/vpn/singbox_outbound.dart';
import 'package:vpn_mastery/features/vpn/xray_config.dart';
import 'package:vpn_mastery/models/profile.dart';
import 'package:vpn_mastery/services/tun_tech_options.dart';

Map<String, dynamic> _proxyOutbound(String json) {
  final map = jsonDecode(json) as Map<String, dynamic>;
  return Map<String, dynamic>.from(
    (map['outbounds'] as List).firstWhere(
      (e) => e is Map && '${e['tag']}'.startsWith('proxy'),
    ) as Map,
  );
}

void main() {
  group('SingboxOutbound.sanitize', () {
    test('drops Xray-only and client-private keys', () {
      final out = SingboxOutbound.sanitize({
        'type': 'vless',
        'tag': 'proxy',
        'server': '1.2.3.4',
        'server_port': '443',
        'uuid': 'u',
        'encryption': 'none',
        'pqv': 'blob',
        'finalmask': {'x': 1},
        '_thujia_meta': 1,
        'path': '/x',
        'host': 'h',
        'tls': {
          'enabled': true,
          'server_name': 'sni.example',
          'reality': {
            'enabled': true,
            'public_key': 'pk',
            'short_id': 'ab',
            'spider_x': '/',
          },
        },
      });
      expect(out.keys.toSet(), {
        'type',
        'tag',
        'server',
        'server_port',
        'uuid',
        'tls',
      });
      expect(out['server_port'], 443);
      final tls = out['tls'] as Map;
      expect((tls['reality'] as Map).containsKey('spider_x'), isFalse);
      // REALITY without fp still gets a TLS 1.3-capable uTLS hello.
      expect(tls['utls'], {'enabled': true, 'fingerprint': 'chrome'});
    });

    test('VLESS encryption other than none needs Xray', () {
      expect(
        () => SingboxOutbound.sanitize({
          'type': 'vless',
          'server': 'a.example',
          'server_port': 443,
          'uuid': 'u',
          'encryption': 'mlkem768x25519plus.native.0rtt.key',
        }),
        throwsA(isA<SingboxUnsupported>()),
      );
    });

    test('vision-udp443 maps to vision and disables multiplex', () {
      final out = SingboxOutbound.sanitize({
        'type': 'vless',
        'server': 'a.example',
        'server_port': 443,
        'uuid': 'u',
        'flow': 'xtls-rprx-vision-udp443',
        'multiplex': {'enabled': true, 'protocol': 'h2mux'},
      });
      expect(out['flow'], 'xtls-rprx-vision');
      expect(out.containsKey('multiplex'), isFalse);
    });

    test('QUIC protocols never get uTLS or REALITY', () {
      final out = SingboxOutbound.sanitize({
        'type': 'hysteria2',
        'server': 'h.example',
        'server_port': 443,
        'password': 'p',
        'tls': {
          'enabled': true,
          'utls': {'enabled': true, 'fingerprint': 'chrome'},
        },
      });
      final tls = out['tls'] as Map;
      expect(tls.containsKey('utls'), isFalse);
      expect(tls['enabled'], isTrue);
    });

    test('Xray XHTTP extra is mapped to sing-box snake_case', () {
      final out = SingboxOutbound.sanitize({
        'type': 'vless',
        'server': 'x.example',
        'server_port': 443,
        'uuid': 'u',
        'transport': {
          'type': 'xhttp',
          'path': '/p',
          'mode': 'packet-up',
          'extra': {
            'xPaddingBytes': '100-1000',
            'noGRPCHeader': true,
            'scMaxEachPostBytes': 1000000,
            'xmux': {'maxConcurrency': '16-32', 'hKeepAlivePeriod': 30},
            'unknownFutureKey': 1,
          },
        },
      });
      final tr = out['transport'] as Map;
      expect(tr['x_padding_bytes'], {'from': 100, 'to': 1000});
      expect(tr['no_grpc_header'], isTrue);
      expect(tr['sc_max_each_post_bytes'], {'from': 1000000, 'to': 1000000});
      expect(tr['xmux'], {
        'max_concurrency': {'from': 16, 'to': 32},
        'h_keep_alive_period': 30,
      });
      expect(tr.containsKey('extra'), isFalse);
      expect(tr.containsKey('unknownFutureKey'), isFalse);
    });

    test('durations become Go strings and SS obfs plugin is normalised', () {
      final out = SingboxOutbound.sanitize({
        'type': 'shadowsocks',
        'server': 's.example',
        'server_port': 8388,
        'method': 'AES-256-GCM',
        'password': 'p',
        'plugin': 'simple-obfs',
        'plugin_opts': 'obfs=http;obfs-host=a.example',
        'connect_timeout': 5,
      });
      expect(out['method'], 'aes-256-gcm');
      expect(out['plugin'], 'obfs-local');
      expect(out['connect_timeout'], '5s');
    });
  });

  group('share links', () {
    test('hysteria2 port hopping, insecure=true and bandwidth', () {
      final p = UriParsers.parseShareLink(
        'hysteria2://p%40ss@h.example:443,20000-30000/'
        '?sni=sni.example&insecure=true&up=50&down=200'
        '&obfs=salamander&obfs-password=o#HY2%20hop',
        id: '1',
      )!;
      expect(p.protocol, ProxyProtocol.hysteria2);
      expect(p.name, 'HY2 hop');
      expect(p.serverPort, 443);
      final ob = p.outbound;
      expect(ob['password'], 'p@ss');
      expect(ob['server_ports'], ['443:443', '20000:30000']);
      expect(ob['up_mbps'], 50);
      expect(ob['down_mbps'], 200);
      expect((ob['tls'] as Map)['insecure'], isTrue);
      final sb = _proxyOutbound(SingboxConfigBuilder.build(p));
      expect(sb['server_ports'], ['443:443', '20000:30000']);
    });

    test('hysteria2 mport query and IPv6 host', () {
      final p = UriParsers.parseShareLink(
        'hy2://secret@[2001:db8::1]:8443?mport=10000-11000',
        id: '1',
      )!;
      expect(p.server, '2001:db8::1');
      expect(p.serverPort, 8443);
      expect(p.outbound['server_ports'], ['8443:8443', '10000:11000']);
    });

    test('query keeps a literal + (base64 keys)', () {
      final p = UriParsers.parseShareLink(
        'vless://u@1.2.3.4:443?security=reality&pbk=ab+cd/ef&sni=a.example'
        '&type=tcp#R',
        id: '1',
      )!;
      final reality = (p.outbound['tls'] as Map)['reality'] as Map;
      expect(reality['public_key'], 'ab+cd/ef');
    });

    test('malformed percent escapes do not throw', () {
      final p = UriParsers.parseShareLink(
        'vless://u@1.2.3.4:443?security=tls&sni=a%ZZb.example&type=tcp#X',
        id: '1',
      );
      expect(p, isNotNull);
      expect((p!.outbound['tls'] as Map)['server_name'], 'a%ZZb.example');
    });

    test('anytls port followed by a slash', () {
      final p = UriParsers.parseShareLink(
        'anytls://secret@a.example:8443/?sni=b.example#A',
        id: '1',
      )!;
      expect(p.serverPort, 8443);
    });

    test('ws early data from path and HTTP/1.1 ALPN', () {
      final p = UriParsers.parseShareLink(
        'vless://u@1.2.3.4:443?security=tls&sni=a.example&type=ws'
        '&host=a.example&path=%2Fws%3Fed%3D2048#WS',
        id: '1',
      )!;
      final sb = _proxyOutbound(SingboxConfigBuilder.build(p));
      final tr = sb['transport'] as Map;
      expect(tr['path'], '/ws');
      expect(tr['max_early_data'], 2048);
      expect(tr['early_data_header_name'], 'Sec-WebSocket-Protocol');
      expect((sb['tls'] as Map)['alpn'], ['http/1.1']);

      final xray = jsonDecode(XrayConfigBuilder.build(p)) as Map;
      final ws = ((xray['outbounds'] as List).first as Map)['streamSettings']
          as Map;
      expect((ws['wsSettings'] as Map)['path'], '/ws?ed=2048');
      expect((ws['wsSettings'] as Map)['host'], 'a.example');
    });

    test('xhttp extra survives into Xray and sing-box', () {
      final extra = Uri.encodeComponent(
        jsonEncode({
          'xPaddingBytes': '100-1000',
          'noGRPCHeader': true,
          'downloadSettings': {
            'address': 'dl.example',
            'port': 443,
            'network': 'xhttp',
            'security': 'tls',
            'tlsSettings': {'serverName': 'dl.example'},
            'xhttpSettings': {'path': '/dl'},
          },
        }),
      );
      final p = UriParsers.parseShareLink(
        'vless://u@1.2.3.4:443?security=tls&sni=a.example&type=xhttp'
        '&path=%2Fx&mode=auto&extra=$extra#XH',
        id: '1',
      )!;
      final xray = XrayConfigBuilder.build(p);
      expect(xray, contains('"xPaddingBytes":"100-1000"'));
      expect(xray, contains('"downloadSettings"'));
      final sb = _proxyOutbound(SingboxConfigBuilder.build(p));
      final tr = sb['transport'] as Map;
      expect(tr['x_padding_bytes'], {'from': 100, 'to': 1000});
      final dl = tr['download_settings'] as Map;
      expect(dl['server'], 'dl.example');
      expect(dl['path'], '/dl');
      expect((dl['tls'] as Map)['server_name'], 'dl.example');
    });
  });

  group('core routing and Xray builder', () {
    test('h2 transport goes to sing-box; Xray refuses it', () {
      final p = UriParsers.parseShareLink(
        'vless://u@1.2.3.4:443?security=tls&sni=a.example&type=h2&path=%2Fh#H2',
        id: '1',
      )!;
      expect(CoreRouter.autoCoreFor(p), VpnCoreId.singbox);
      expect(
        CoreRouter.resolve(p, preference: VpnCorePreference.xray).errorKey,
        'coreProtocolMismatch',
      );
      expect(() => XrayConfigBuilder.build(p), throwsUnsupportedError);
      expect(_proxyOutbound(SingboxConfigBuilder.build(p))['transport'], {
        'type': 'http',
        'path': '/h',
      });
    });

    test('mux is never combined with a Vision flow', () {
      final p = UriParsers.parseShareLink(
        'vless://u@1.2.3.4:443?security=reality&pbk=pk&sid=ab&sni=a.example'
        '&flow=xtls-rprx-vision&type=tcp#V',
        id: '1',
      )!;
      final xray = XrayConfigBuilder.build(
        p,
        tech: const TunTechOptions(useMux: true),
      );
      expect(xray, isNot(contains('"mux"')));
    });

    test('Xray DNS never uses unsupported tls://', () {
      expect(
        XrayConfigBuilder.xrayDnsAddress('1.1.1.1', DnsRemoteProtocol.tls),
        'https://1.1.1.1/dns-query',
      );
      expect(
        XrayConfigBuilder.xrayDnsAddress(
          'tls://dns.example:853',
          DnsRemoteProtocol.udp,
        ),
        'https://dns.example/dns-query',
      );
    });
  });
}
