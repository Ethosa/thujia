import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/io_client.dart';
import 'package:vpn_mastery/features/subscription/mirror_fetch.dart';
import 'package:vpn_mastery/features/subscription/socks_http_bridge.dart';
import 'package:vpn_mastery/features/subscription/subscription_fetcher.dart';

/// Minimal no-auth SOCKS5 server that connects to the requested host:port
/// and records every target it was asked for.
Future<(ServerSocket, List<String>)> _fakeSocks() async {
  final targets = <String>[];
  final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((client) {
    final buf = <int>[];
    Socket? up;
    var stage = 0;
    client.listen(
      (data) async {
        if (up != null) {
          up!.add(data);
          return;
        }
        buf.addAll(data);
        if (stage == 0 && buf.length >= 3) {
          buf.removeRange(0, 3);
          client.add([5, 0]);
          stage = 1;
        }
        if (stage == 1 && buf.length >= 5) {
          final len = buf[4];
          if (buf.length < 5 + len + 2) return;
          final host = utf8.decode(buf.sublist(5, 5 + len));
          final port = (buf[5 + len] << 8) | buf[6 + len];
          final rest = buf.sublist(7 + len);
          buf.clear();
          stage = 2;
          targets.add('$host:$port');
          final s = await Socket.connect(host, port);
          up = s;
          s.listen(
            client.add,
            onDone: client.destroy,
            onError: (_) => client.destroy(),
          );
          client.add([5, 0, 0, 1, 127, 0, 0, 1, 0, 0]);
          if (rest.isNotEmpty) s.add(rest);
        }
      },
      onDone: () => up?.destroy(),
      onError: (_) => up?.destroy(),
    );
  });
  return (server, targets);
}

Future<String> _rawProxy(
  int proxyPort,
  int originPort, {
  BridgeAuth? auth,
}) async {
  final socket = await Socket.connect(InternetAddress.loopbackIPv4, proxyPort);
  final got = <int>[];
  final done = Completer<void>();
  socket.listen(
    got.addAll,
    onDone: () {
      if (!done.isCompleted) done.complete();
    },
    onError: (_) {
      if (!done.isCompleted) done.complete();
    },
  );
  final authLine = auth == null
      ? ''
      : 'Proxy-Authorization: Basic '
            '${base64.encode(utf8.encode('${auth.username}:${auth.password}'))}\r\n';
  socket.add(
    ascii.encode(
      'CONNECT 127.0.0.1:$originPort HTTP/1.1\r\n'
      'Host: 127.0.0.1:$originPort\r\n'
      '$authLine\r\n'
      'GET / HTTP/1.1\r\nHost: 127.0.0.1\r\nConnection: close\r\n\r\n',
    ),
  );
  await done.future.timeout(const Duration(seconds: 10));
  socket.destroy();
  return latin1.decode(got);
}

void main() {
  test('HTTP proxy bridge forwards plain http through SOCKS5', () async {
    final origin = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    origin.listen((req) {
      req.response
        ..headers.set(
          'profile-title',
          'base64:${base64.encode(utf8.encode('Мой VPN'))}',
        )
        ..write('path=${req.uri.path}?${req.uri.query}')
        ..close();
    });
    final (socks, targets) = await _fakeSocks();
    addTearDown(() async {
      await origin.close(force: true);
      await socks.close();
    });

    final body = await withSocksHttpBridge(socks.port, (proxyPort, auth) async {
      final client = IOClient(bridgeHttpClient(proxyPort, auth));
      try {
        final r = await client.get(
          Uri.parse('http://localhost:${origin.port}/sub/tok?x=1'),
        );
        expect(
          SubscriptionFetcher.decodeProfileTitle(r.headers['profile-title']),
          'Мой VPN',
        );
        return r.body;
      } finally {
        client.close();
      }
    });
    expect(body, 'path=/sub/tok?x=1');
    expect(targets, ['localhost:${origin.port}']);
  });

  test('HTTP proxy bridge tunnels CONNECT (https path)', () async {
    final origin = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    origin.listen(
      (req) => req.response
        ..write('ok')
        ..close(),
    );
    final (socks, targets) = await _fakeSocks();
    addTearDown(() async {
      await origin.close(force: true);
      await socks.close();
    });
    final reply = await withSocksHttpBridge(socks.port, (
      proxyPort,
      auth,
    ) async {
      final s = await Socket.connect(InternetAddress.loopbackIPv4, proxyPort);
      final got = <int>[];
      final done = Completer<void>();
      s.listen(got.addAll, onDone: done.complete);
      s.add(
        ascii.encode(
          'CONNECT 127.0.0.1:${origin.port} HTTP/1.1\r\n\r\n'
          'GET / HTTP/1.1\r\nHost: x\r\nConnection: close\r\n\r\n',
        ),
      );
      await done.future.timeout(const Duration(seconds: 10));
      s.destroy();
      return latin1.decode(got);
    }, requireAuth: false);
    expect(reply, startsWith('HTTP/1.1 200 Connection Established'));
    expect(reply, contains('\r\nok\r\n'));
    expect(targets, ['127.0.0.1:${origin.port}']);
  });

  test('bridge rejects a client without its per-call password', () async {
    final origin = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    origin.listen(
      (req) => req.response
        ..write('ok')
        ..close(),
    );
    final (socks, targets) = await _fakeSocks();
    addTearDown(() async {
      await origin.close(force: true);
      await socks.close();
    });

    final reply = await withSocksHttpBridge(socks.port, (
      proxyPort,
      auth,
    ) async {
      expect(auth, isNotNull);
      final denied = await _rawProxy(proxyPort, origin.port);
      expect(denied, startsWith('HTTP/1.1 407'));
      return _rawProxy(proxyPort, origin.port, auth: auth);
    }, requireAuth: true);
    expect(reply, startsWith('HTTP/1.1 200 Connection Established'));
    expect(reply, contains('\r\nok\r\n'));
    expect(targets, ['127.0.0.1:${origin.port}']);
  });

  test('bridgeHttpClient answers a 407 with the per-call password', () async {
    final origin = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    origin.listen(
      (req) => req.response
        ..write('ok')
        ..close(),
    );
    final (socks, targets) = await _fakeSocks();
    addTearDown(() async {
      await origin.close(force: true);
      await socks.close();
    });

    final body = await withSocksHttpBridge(socks.port, (proxyPort, auth) async {
      final client = bridgeHttpClient(proxyPort, auth);
      try {
        final req = await client.getUrl(
          Uri.parse('http://127.0.0.1:${origin.port}/sub/token'),
        );
        final res = await req.close();
        return await res.transform(utf8.decoder).join();
      } finally {
        client.close(force: true);
      }
    }, requireAuth: true);
    expect(body, 'ok');
    expect(targets, ['127.0.0.1:${origin.port}']);
  });

  test('bridge answers 502 when SOCKS refuses', () async {
    final dead = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    dead.listen((c) => c.destroy());
    addTearDown(dead.close);
    await expectLater(
      withSocksHttpBridge(dead.port, (proxyPort, auth) async {
        final client = IOClient(bridgeHttpClient(proxyPort, auth));
        try {
          final r = await client.get(Uri.parse('http://example.invalid/'));
          if (r.statusCode != 200) throw HttpException('${r.statusCode}');
        } finally {
          client.close();
        }
      }),
      throwsA(anything),
    );
  });

  test('errors never carry the subscription token', () async {
    const url = 'https://panel.example.com:2096/secretTOKEN123/fmly';
    await expectLater(
      fetchFirstValidSubscription(
        urls: [url],
        fetch: (u) async => throw Exception('ClientException: failed, uri=$u'),
      ),
      throwsA(
        predicate(
          (e) =>
              !'$e'.contains('secretTOKEN123') &&
              '$e'.contains('panel.example.com'),
        ),
      ),
    );
  });
}
