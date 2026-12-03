import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:vpn_mastery/services/local_proxy_auth.dart';

/// Runs [body] with a throwaway local HTTP proxy that forwards every request
/// through the SOCKS5 port [socksPort] (no auth).
///
/// Dart's [HttpClient] only speaks HTTP proxies, and every tunnel core has a
/// SOCKS5 port while only some have an HTTP one. Supports `CONNECT` (https)
/// and absolute-form requests (plain http, forced to `Connection: close` so
/// a pooled proxy connection is never reused for another host).
class BridgeAuth {
  const BridgeAuth(this.username, this.password);

  final String username;
  final String password;

  String get header =>
      'Basic ${base64.encode(utf8.encode('$username:$password'))}';
}

Future<T> withSocksHttpBridge<T>(
  int socksPort,
  Future<T> Function(int httpProxyPort, BridgeAuth? auth) body, {
  bool? requireAuth,
}) async {
  // The bridge forwards to the authenticated live SOCKS. Without its own
  // check it would be a loopback bypass for every other app on the phone, so
  // always require a fresh per-call password. Tests that only exercise the
  // transport can opt out with requireAuth: false.
  final secured = requireAuth ?? true;
  final auth = secured ? BridgeAuth(_randomHex(8), _randomHex(16)) : null;
  final expected = auth?.header;

  final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final clients = <Socket>{};
  final sub = server.listen((client) {
    clients.add(client);
    _serve(client, socksPort, expected, () => clients.remove(client));
  });
  try {
    return await body(server.port, auth);
  } finally {
    await sub.cancel();
    await server.close();
    for (final c in clients.toList()) {
      c.destroy();
    }
  }
}

String _randomHex(int bytes) {
  final r = Random.secure();
  return [
    for (var i = 0; i < bytes; i++)
      r.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ].join();
}

/// HttpClient pointed at the bridge, with the per-call proxy credentials
/// installed when the bridge is authenticated.
HttpClient bridgeHttpClient(int proxyPort, BridgeAuth? auth) {
  final client = HttpClient();
  client.findProxy = (_) => 'PROXY 127.0.0.1:$proxyPort';
  installBridgeProxyAuth(client, auth);
  return client;
}

void installBridgeProxyAuth(HttpClient client, BridgeAuth? auth) {
  if (auth == null) return;
  client.authenticateProxy = (host, port, scheme, realm) async {
    client.addProxyCredentials(
      host,
      port,
      realm ?? '',
      HttpClientBasicCredentials(auth.username, auth.password),
    );
    return true;
  };
}

class _Upstream {
  _Upstream(this.socket, this.sub, this.leftover);
  final Socket socket;
  final StreamSubscription<Uint8List> sub;
  final List<int> leftover;
}

void _serve(
  Socket client,
  int socksPort,
  String? expectedAuth,
  void Function() onClosed,
) {
  final head = <int>[];
  _Upstream? up;
  var closed = false;
  late final StreamSubscription<Uint8List> sub;

  void close() {
    if (closed) return;
    closed = true;
    client.destroy();
    up?.socket.destroy();
    onClosed();
  }

  Future<void> open(List<int> header, List<int> rest) async {
    final text = latin1.decode(header);
    final lines = text.split('\r\n');
    final parts = lines.first.split(' ');
    if (parts.length < 3) throw const FormatException('bad request line');
    if (expectedAuth != null) {
      String? presented;
      for (final line in lines.skip(1)) {
        final lower = line.toLowerCase();
        if (lower.startsWith('proxy-authorization:')) {
          presented = line.substring(line.indexOf(':') + 1).trim();
          break;
        }
      }
      if (presented != expectedAuth) {
        client.add(
          ascii.encode(
            'HTTP/1.1 407 Proxy Authentication Required\r\n'
            'Proxy-Authenticate: Basic realm="Thujia"\r\n'
            'Connection: close\r\n\r\n',
          ),
        );
        close();
        return;
      }
    }
    final method = parts[0];
    if (method.toUpperCase() == 'CONNECT') {
      final target = parts[1];
      final colon = target.lastIndexOf(':');
      if (colon <= 0) throw const FormatException('bad CONNECT target');
      final host = target
          .substring(0, colon)
          .replaceAll('[', '')
          .replaceAll(']', '');
      final port = int.parse(target.substring(colon + 1));
      final u = await _socksOpen(socksPort, host, port);
      _attach(u, client, close);
      up = u;
      client.add(ascii.encode('HTTP/1.1 200 Connection Established\r\n\r\n'));
      if (rest.isNotEmpty) u.socket.add(rest);
      return;
    }
    final uri = Uri.parse(parts[1]);
    if (!uri.hasAuthority) throw const FormatException('not a proxy request');
    final u = await _socksOpen(
      socksPort,
      uri.host,
      uri.hasPort ? uri.port : 80,
    );
    _attach(u, client, close);
    up = u;
    final path = uri.hasQuery ? '${uri.path}?${uri.query}' : uri.path;
    final out = <String>['$method ${path.isEmpty ? '/' : path} ${parts[2]}'];
    for (final line in lines.skip(1)) {
      final lower = line.toLowerCase();
      if (lower.startsWith('connection:') ||
          lower.startsWith('proxy-connection:') ||
          lower.startsWith('keep-alive:')) {
        continue;
      }
      out.add(line);
    }
    out.add('Connection: close');
    _safeAdd(u.socket, latin1.encode('${out.join('\r\n')}\r\n\r\n'));
    if (rest.isNotEmpty) _safeAdd(u.socket, rest);
  }

  sub = client.listen(
    (data) {
      final u = up;
      if (u != null) {
        _safeAdd(u.socket, data);
        return;
      }
      head.addAll(data);
      final end = _indexOf(head, const [13, 10, 13, 10]);
      if (end < 0) {
        if (head.length > 32 * 1024) close();
        return;
      }
      sub.pause();
      final header = head.sublist(0, end);
      final rest = head.sublist(end + 4);
      head.clear();
      open(header, rest).then(
        (_) => sub.resume(),
        onError: (_) {
          if (!closed) {
            _safeAdd(
              client,
              ascii.encode(
                'HTTP/1.1 502 Bad Gateway\r\nConnection: close\r\n\r\n',
              ),
            );
          }
          close();
        },
      );
    },
    onError: (_) => close(),
    onDone: close,
    cancelOnError: true,
  );
}

void _attach(_Upstream u, Socket client, void Function() close) {
  if (u.leftover.isNotEmpty) _safeAdd(client, u.leftover);
  u.sub
    ..onData((data) => _safeAdd(client, data))
    ..onError((_) => close())
    ..onDone(close);
}

/// A peer reset can race any write; a dead loopback client must not become an
/// unhandled SocketException in the app or in tests.
void _safeAdd(Socket socket, List<int> data) {
  try {
    socket.add(data);
  } catch (_) {}
}

/// SOCKS5 CONNECT; the returned subscription stays live so the caller can
/// redirect its data (a [Socket] can be listened to only once).
Future<_Upstream> _socksOpen(int socksPort, String host, int port) async {
  final sock = await Socket.connect(
    InternetAddress.loopbackIPv4,
    socksPort,
    timeout: const Duration(seconds: 10),
  );
  final buf = <int>[];
  Completer<void>? waiter;
  Object? error;
  var done = false;
  void wake() {
    final w = waiter;
    waiter = null;
    if (w != null && !w.isCompleted) w.complete();
  }

  final sub = sock.listen(
    (d) {
      buf.addAll(d);
      wake();
    },
    onError: (Object e) {
      error = e;
      wake();
    },
    onDone: () {
      done = true;
      wake();
    },
  );

  Future<List<int>> read(int n) async {
    while (buf.length < n) {
      if (error != null) throw error!;
      if (done) throw const SocketException('SOCKS5 proxy closed');
      waiter = Completer<void>();
      await waiter!.future.timeout(const Duration(seconds: 15));
    }
    final out = buf.sublist(0, n);
    buf.removeRange(0, n);
    return out;
  }

  try {
    final auth = LocalProxyAuth.current;
    sock.add(socks5Greeting(auth));
    final greet = await read(2);
    if (greet[0] != 0x05) throw const SocketException('SOCKS5: bad greeting');
    if (greet[1] == 0x02 && auth != null) {
      sock.add(socks5UserPassRequest(auth));
      final ok = await read(2);
      if (ok[1] != 0x00) throw const SocketException('SOCKS5: auth rejected');
    } else if (greet[1] != 0x00) {
      throw const SocketException('SOCKS5: no acceptable auth method');
    }
    final name = utf8.encode(host);
    if (name.isEmpty || name.length > 255) {
      throw const SocketException('SOCKS5: bad host');
    }
    sock.add([
      0x05,
      0x01,
      0x00,
      0x03,
      name.length,
      ...name,
      (port >> 8) & 0xff,
      port & 0xff,
    ]);
    final reply = await read(4);
    if (reply[0] != 0x05 || reply[1] != 0x00) {
      throw SocketException('SOCKS5: connect failed (${reply[1]})');
    }
    final addrLen = switch (reply[3]) {
      0x01 => 4,
      0x04 => 16,
      0x03 => (await read(1))[0],
      _ => throw const SocketException('SOCKS5: bad address type'),
    };
    await read(addrLen + 2);
    return _Upstream(sock, sub, List.of(buf));
  } catch (_) {
    await sub.cancel();
    sock.destroy();
    rethrow;
  }
}

int _indexOf(List<int> data, List<int> needle) {
  outer:
  for (var i = 0; i + needle.length <= data.length; i++) {
    for (var j = 0; j < needle.length; j++) {
      if (data[i + j] != needle[j]) continue outer;
    }
    return i;
  }
  return -1;
}
