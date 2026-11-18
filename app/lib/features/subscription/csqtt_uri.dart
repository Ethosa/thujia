import 'package:vpn_mastery/models/profile.dart';

/// lucx-ui / CSQTT share links from amurcanov/csqtt.
///
/// v1: `csqtt://password@host:port` — no hashes, not a tunnel (returns null).
/// v2: `csqtt://connect?v=2&host=…&peer=PORT&password=…&hashes=h1+h2`
class CsqttUri {
  static const defaultPeerPort = 46000;
  static const defaultWorkers = 18;

  static Profile? parseShareLink(String raw, {required String id}) {
    final text = raw.trim();
    if (!text.toLowerCase().startsWith('csqtt://')) return null;
    final fragmentName = _fragmentName(text);
    final withoutHash = _stripFragment(text);
    return _parse(
      withoutHash,
      id: id,
      original: text,
      fragmentName: fragmentName,
    );
  }

  static bool isConnectable(Profile profile) {
    if (profile.protocol != ProxyProtocol.csqtt) return false;
    final ob = profile.outbound;
    final peer = '${ob['peer'] ?? ''}'.trim();
    final hashes = '${ob['hashes'] ?? ''}'.trim();
    final pass = '${ob['password'] ?? ''}'.trim();
    return peer.contains(':') && hashes.isNotEmpty && pass.isNotEmpty;
  }

  static Profile? _parse(
    String raw, {
    required String id,
    required String original,
    String? fragmentName,
  }) {
    final uri = Uri.tryParse(raw);
    if (uri == null || uri.scheme.toLowerCase() != 'csqtt') return null;
    if (uri.host.toLowerCase() == 'connect') {
      return _v2(uri, id: id, raw: original, fragmentName: fragmentName);
    }
    return _v1(uri, id: id, raw: original, fragmentName: fragmentName);
  }

  /// `csqtt://password@host:port` — missing VK hashes; never a connectable tunnel.
  static Profile? _v1(
    Uri uri, {
    required String id,
    required String raw,
    String? fragmentName,
  }) {
    return null;
  }

  /// `csqtt://connect?v=2&host=&peer=&password=&hashes=`
  static Profile? _v2(
    Uri uri, {
    required String id,
    required String raw,
    String? fragmentName,
  }) {
    if (uri.userInfo.isNotEmpty || uri.hasPort || uri.path.isNotEmpty) {
      return null;
    }
    final q = uri.queryParameters;
    if ((q['v'] ?? '') != '2') return null;
    final host = (q['host'] ?? '').trim();
    final port = int.tryParse((q['peer'] ?? '').trim()) ?? 0;
    final password = (q['password'] ?? '').trim();
    if (host.isEmpty ||
        password.isEmpty ||
        port < 1 ||
        port > 65535 ||
        host.contains(RegExp(r'\s')) ||
        password.contains(RegExp(r'\s'))) {
      return null;
    }
    // `+` separates hashes; Uri.queryParameters would turn it into a space.
    final hashesRaw = _queryValueRaw(uri.query, 'hashes');
    final hashes = _parseHashes(hashesRaw);
    if (hashesRaw != null && hashes.isEmpty) return null;
    final workers =
        int.tryParse(q['workers'] ?? q['n'] ?? '') ?? defaultWorkers;
    final name = fragmentName ?? (q['name'] ?? 'CSQTT $host');
    return Profile(
      id: id,
      name: name,
      protocol: ProxyProtocol.csqtt,
      server: host,
      serverPort: port,
      outbound: {
        'type': 'csqtt',
        'peer': _peerAddress(host, port),
        'password': password,
        'hashes': hashes.join(','),
        'workers': workers.clamp(9, 126),
      },
      rawUri: raw,
    );
  }

  static String _peerAddress(String host, int port) {
    final formatted =
        host.contains(':') && !host.startsWith('[') ? '[$host]' : host;
    return '$formatted:$port';
  }

  /// Raw query value without treating `+` as space (hash separator).
  static String? _queryValueRaw(String query, String key) {
    for (final part in query.split('&')) {
      if (part.isEmpty) continue;
      final eq = part.indexOf('=');
      final name = eq < 0 ? part : part.substring(0, eq);
      if (Uri.decodeQueryComponent(name) != key) continue;
      return eq < 0 ? '' : part.substring(eq + 1);
    }
    return null;
  }

  static List<String> _parseHashes(String? rawHashes) {
    if (rawHashes == null || rawHashes.isEmpty) return const [];
    final parts = rawHashes.split('+');
    if (parts.isEmpty || parts.length > 6 || parts.any((p) => p.isEmpty)) {
      return const [];
    }
    final hashes = <String>[];
    for (final encoded in parts) {
      final decoded = Uri.decodeComponent(encoded);
      final hash = stripVkUrlStatic(decoded);
      if (hash.length < 16 || hash.contains(RegExp(r'\s'))) return const [];
      hashes.add(hash);
    }
    if (hashes.toSet().length != hashes.length) return const [];
    return hashes;
  }

  static String? _fragmentName(String raw) {
    final hash = raw.indexOf('#');
    if (hash < 0 || hash == raw.length - 1) return null;
    return Uri.decodeComponent(raw.substring(hash + 1));
  }

  static String _stripFragment(String raw) {
    final hash = raw.indexOf('#');
    if (hash < 0) return raw;
    return raw.substring(0, hash);
  }

  static String stripVkUrlStatic(String input) {
    var s = input.trim();
    final lower = s.toLowerCase();
    const prefixes = [
      'https://vk.com/call/join/',
      'http://vk.com/call/join/',
      'https://m.vk.com/call/join/',
      'http://m.vk.com/call/join/',
      'm.vk.com/call/join/',
      'vk.com/call/join/',
      'https://vk.ru/call/join/',
      'http://vk.ru/call/join/',
      'https://m.vk.ru/call/join/',
      'http://m.vk.ru/call/join/',
      'm.vk.ru/call/join/',
      'vk.ru/call/join/',
    ];
    for (final prefix in prefixes) {
      if (lower.startsWith(prefix)) {
        s = s.substring(prefix.length);
        break;
      }
    }
    final qIdx = s.indexOf('?');
    if (qIdx != -1) s = s.substring(0, qIdx);
    final hIdx = s.indexOf('#');
    if (hIdx != -1) s = s.substring(0, hIdx);
    return s.replaceAll(RegExp(r'/+$'), '');
  }
}
