// Live-tunnel loopback auth. The real-core part needs the binaries:
//
//   XRAY_BIN=... SINGBOX_BIN=... MIHOMO_BIN=... flutter test \
//     test/local_proxy_auth_test.dart
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vpn_mastery/features/subscription/socks_http_bridge.dart';
import 'package:vpn_mastery/features/subscription/uri_parsers.dart';
import 'package:vpn_mastery/features/vpn/core_router.dart';
import 'package:vpn_mastery/features/vpn/mihomo_config.dart';
import 'package:vpn_mastery/features/vpn/singbox_config.dart';
import 'package:vpn_mastery/features/vpn/xray_config.dart';
import 'package:vpn_mastery/services/local_proxy_auth.dart';
import 'package:vpn_mastery/services/smart_connect/tunnel_verify.dart';

const _auth = LocalProxyAuth(
  '0123456789abcdef',
  'fedcba9876543210fedcba9876543210',
);
const _link =
    'vless://11111111-1111-1111-1111-111111111111@1.2.3.4:443?security=tls'
    '&sni=a.example&type=ws&host=a.example&path=%2Fws#ws';

Map<String, dynamic> _j(String s) => jsonDecode(s) as Map<String, dynamic>;

Future<int> _freePort() async {
  final s = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final p = s.port;
  await s.close();
  return p;
}

/// Raw SOCKS5 greeting offering only "no auth"; returns the chosen method.
Future<int> _noAuthMethod(int port) async {
  final s = await Socket.connect(InternetAddress.loopbackIPv4, port);
  final got = Completer<int>();
  s.listen(
    (d) {
      if (!got.isCompleted && d.length >= 2) got.complete(d[1]);
    },
    onDone: () {
      if (!got.isCompleted) got.complete(-1);
    },
    onError: (_) {
      if (!got.isCompleted) got.complete(-1);
    },
  );
  s.add(const [0x05, 0x01, 0x00]);
  final m = await got.future.timeout(
    const Duration(seconds: 5),
    onTimeout: () => -1,
  );
  s.destroy();
  return m;
}

Future<void> _waitPort(int port, Process p) async {
  for (var i = 0; i < 100; i++) {
    try {
      final s = await Socket.connect(InternetAddress.loopbackIPv4, port);
      s.destroy();
      return;
    } catch (_) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
  }
  p.kill();
  fail('core did not open :$port');
}

void main() {
  tearDown(() => LocalProxyAuth.current = null);

  group('apply()', () {
    final profile = UriParsers.parseShareLink(_link, id: 'p')!;

    test('Xray: socks + http inbounds get accounts, meta added', () {
      final out = _j(
        LocalProxyAuth.apply(
          VpnCoreId.xray,
          XrayConfigBuilder.build(profile),
          auth: _auth,
        ),
      );
      final ibs = (out['inbounds'] as List).cast<Map<String, dynamic>>();
      final socks = ibs.firstWhere((i) => i['protocol'] == 'socks');
      expect(socks['settings']['auth'], 'password');
      expect(socks['settings']['udp'], true);
      expect(socks['settings']['accounts'], [
        {'user': _auth.username, 'pass': _auth.password},
      ]);
      final http = ibs.firstWhere((i) => i['protocol'] == 'http');
      expect(http['settings']['accounts'], hasLength(1));
      expect(out[LocalProxyAuth.metaKey]['password'], _auth.password);
    });

    test('sing-box: hev socks and mixed inbounds get users', () {
      for (final hev in [true, false]) {
        final out = _j(
          LocalProxyAuth.apply(
            VpnCoreId.singbox,
            SingboxConfigBuilder.build(profile, androidHevSocks: hev),
            auth: _auth,
          ),
        );
        final ibs = (out['inbounds'] as List).cast<Map<String, dynamic>>();
        final local = ibs.where(
          (i) => i['type'] == 'socks' || i['type'] == 'mixed',
        );
        expect(local, isNotEmpty);
        for (final ib in local) {
          expect(ib['users'], [
            {'username': _auth.username, 'password': _auth.password},
          ]);
        }
        expect(
          ibs.where((i) => i['type'] == 'tun').every((i) => i['users'] == null),
          isTrue,
        );
      }
    });

    test('mihomo: authentication without the loopback exemption', () {
      final out = _j(
        LocalProxyAuth.apply(
          VpnCoreId.mihomo,
          MihomoConfigBuilder.build(profile),
          auth: _auth,
        ),
      );
      expect(out['authentication'], ['${_auth.username}:${_auth.password}']);
      expect(out['skip-auth-prefixes'], isEmpty);
    });

    test('other cores and no credentials pass through untouched', () {
      const cfg = '{"socks_port":10811}';
      expect(LocalProxyAuth.apply(VpnCoreId.mieru, cfg, auth: _auth), cfg);
      expect(
        LocalProxyAuth.apply(VpnCoreId.xray, '{"inbounds":[]}'),
        '{"inbounds":[]}',
      );
    });
  });

  group('real cores', () {
    late HttpServer origin;
    setUp(() async {
      origin = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      origin.listen(
        (r) => r.response
          ..write('hello')
          ..close(),
      );
    });
    tearDown(() => origin.close(force: true));

    Future<void> check(
      String bin,
      List<String> args,
      String config,
      int port,
      String ext,
    ) async {
      final dir = await Directory.systemTemp.createTemp('lpa');
      final file = File('${dir.path}${Platform.pathSeparator}config.$ext')
        ..writeAsStringSync(config);
      final p = await Process.start(bin, [
        ...args,
        file.path,
      ], workingDirectory: dir.path);
      final log = StringBuffer();
      p.stdout.transform(utf8.decoder).listen(log.write);
      p.stderr.transform(utf8.decoder).listen(log.write);
      try {
        await _waitPort(port, p);
        // Another app on the phone: offers only "no auth" -> not granted
        // (0xff; mihomo answers 0x02 and then requires the password).
        expect(await _noAuthMethod(port), isNot(0x00), reason: '$log');
        final url = 'http://127.0.0.1:${origin.port}/x';
        LocalProxyAuth.current = null;
        expect(
          await socks5HttpRequestMs(
            proxyHost: '127.0.0.1',
            proxyPort: port,
            url: url,
            timeout: const Duration(seconds: 5),
            method: 'GET',
          ),
          isNull,
        );
        // This app: user/pass.
        LocalProxyAuth.current = _auth;
        expect(
          await socks5HttpRequestMs(
            proxyHost: '127.0.0.1',
            proxyPort: port,
            url: url,
            timeout: const Duration(seconds: 5),
            method: 'GET',
          ),
          isNotNull,
          reason: '$log',
        );
        final body = await withSocksHttpBridge(port, (proxy, auth) async {
          final c = bridgeHttpClient(proxy, auth);
          try {
            final r = await (await c.getUrl(Uri.parse(url))).close();
            return await r.transform(utf8.decoder).join();
          } finally {
            c.close(force: true);
          }
        });
        expect(body, 'hello');
      } finally {
        p.kill();
        await p.exitCode.timeout(
          const Duration(seconds: 5),
          onTimeout: () => -1,
        );
        try {
          dir.deleteSync(recursive: true);
        } catch (_) {}
      }
    }

    test('Xray', () async {
      final bin = Platform.environment['XRAY_BIN'];
      if (bin == null) return markTestSkipped('XRAY_BIN not set');
      final port = await _freePort();
      final cfg = LocalProxyAuth.apply(
        VpnCoreId.xray,
        jsonEncode({
          'inbounds': [
            {
              'tag': 'socks-in',
              'listen': '127.0.0.1',
              'port': port,
              'protocol': 'socks',
              'settings': {'udp': true, 'auth': 'noauth'},
            },
          ],
          'outbounds': [
            {'protocol': 'freedom', 'tag': 'direct'},
          ],
        }),
        auth: _auth,
      );
      final clean = _j(cfg)..remove(LocalProxyAuth.metaKey);
      await check(bin, ['run', '-c'], jsonEncode(clean), port, 'json');
    }, timeout: const Timeout(Duration(seconds: 60)));

    test('sing-box', () async {
      final bin = Platform.environment['SINGBOX_BIN'];
      if (bin == null) return markTestSkipped('SINGBOX_BIN not set');
      final port = await _freePort();
      final cfg = LocalProxyAuth.apply(
        VpnCoreId.singbox,
        jsonEncode({
          'inbounds': [
            {
              'type': 'mixed',
              'tag': 'mixed-in',
              'listen': '127.0.0.1',
              'listen_port': port,
            },
          ],
          'outbounds': [
            {'type': 'direct', 'tag': 'direct'},
          ],
        }),
        auth: _auth,
      );
      final clean = _j(cfg)..remove(LocalProxyAuth.metaKey);
      await check(bin, ['run', '-c'], jsonEncode(clean), port, 'json');
    }, timeout: const Timeout(Duration(seconds: 60)));

    test('mihomo', () async {
      final bin = Platform.environment['MIHOMO_BIN'];
      if (bin == null) return markTestSkipped('MIHOMO_BIN not set');
      final port = await _freePort();
      final cfg = LocalProxyAuth.apply(
        VpnCoreId.mihomo,
        jsonEncode({
          'socks-port': port,
          'bind-address': '127.0.0.1',
          'allow-lan': false,
          'mode': 'direct',
          'log-level': 'warning',
          'external-controller': '',
          'geo-auto-update': false,
        }),
        auth: _auth,
      );
      final clean = _j(cfg)..remove(LocalProxyAuth.metaKey);
      await check(bin, ['-d', '.', '-f'], jsonEncode(clean), port, 'yaml');
    }, timeout: const Timeout(Duration(seconds: 60)));
  });
}
