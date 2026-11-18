import 'dart:convert';
import 'dart:io';

import 'package:vpn_mastery/models/profile.dart';

/// lucx-ui / OpenFlux share links (`openflux://v1/` + raw DEFLATE + base64url).
///
/// The payload is the JSON the OpenFlux `share` package encodes: secret,
/// context, negotiate, and transports. Lucx always includes `direct`.
class OpenfluxUri {
  static const prefix = 'openflux://v1/';
  static const minSecretChars = 16;
  static const defaultContext = 'http://openflux';

  static Profile? parseShareLink(String raw, {required String id}) {
    final text = raw.trim();
    if (!text.startsWith(prefix)) return null;
    final fragmentName = _fragmentName(text);
    final body = _stripFragment(text).substring(prefix.length);
    final payload = _decodePayload(body);
    if (payload == null) return null;
    return _profile(payload, id: id, raw: text, fragmentName: fragmentName);
  }

  static bool isConnectable(Profile profile) {
    if (profile.protocol != ProxyProtocol.openflux) return false;
    final ob = profile.outbound;
    if (_mode(ob) == 'stream') return false;
    if (secretChars('${ob['secret'] ?? ''}') < minSecretChars) return false;
    if (ob['negotiate'] != true) return false;
    final dial = directDial(ob);
    return dial != null;
  }

  /// UTF-16 code units, matching OpenFlux `SecretChars`.
  static int secretChars(String value) {
    var n = 0;
    for (final rune in value.runes) {
      n += rune > 0xFFFF ? 2 : 1;
    }
    return n;
  }

  static String? directDial(Map<String, dynamic> ob) {
    final transports = ob['transports'];
    if (transports is! List) return null;
    Map<String, dynamic>? best;
    var bestPriority = -1 << 30;
    for (final item in transports) {
      if (item is! Map) continue;
      final map = Map<String, dynamic>.from(item);
      if ('${map['type'] ?? ''}'.trim().toLowerCase() != 'direct') continue;
      final dial = '${map['dial'] ?? ''}'.trim();
      if (parseDial(dial) == null) continue;
      final priority = map['priority'] is int
          ? map['priority'] as int
          : int.tryParse('${map['priority'] ?? ''}') ?? 50;
      if (best == null || priority > bestPriority) {
        best = map;
        bestPriority = priority;
      }
    }
    if (best == null) return null;
    return '${best['dial']}'.trim();
  }

  static ({String host, int port})? parseDial(String dial) {
    final text = dial.trim();
    if (text.isEmpty) return null;
    String host;
    String portText;
    if (text.startsWith('[')) {
      final end = text.indexOf(']');
      if (end < 2 || end + 1 >= text.length || text[end + 1] != ':') {
        return null;
      }
      host = text.substring(1, end);
      portText = text.substring(end + 2);
    } else {
      final colon = text.lastIndexOf(':');
      if (colon <= 0 || colon == text.length - 1) return null;
      host = text.substring(0, colon);
      portText = text.substring(colon + 1);
    }
    final port = int.tryParse(portText);
    if (host.isEmpty || port == null || port < 1 || port > 65535) return null;
    return (host: host, port: port);
  }

  static String _mode(Map<String, dynamic> ob) =>
      '${ob['mode'] ?? ''}'.trim().toLowerCase();

  static Profile? _profile(
    Map<String, dynamic> payload, {
    required String id,
    required String raw,
    String? fragmentName,
  }) {
    if (_mode(payload) == 'stream') return null;
    final secret = '${payload['secret'] ?? ''}'.trim();
    if (secretChars(secret) < minSecretChars) return null;
    if (payload['negotiate'] != true) return null;
    final transports = _transports(payload['transports']);
    if (transports == null) return null;
    final outbound = <String, dynamic>{
      'type': 'openflux',
      'secret': secret,
      'context': _context(payload),
      'negotiate': true,
      'codec': _codec(payload),
      'transports': transports,
    };
    final dial = directDial(outbound);
    final parsed = dial == null ? null : parseDial(dial);
    if (parsed == null) return null;
    final name = fragmentName ??
        ('${payload['name'] ?? ''}'.trim().isNotEmpty
            ? '${payload['name']}'.trim()
            : 'OpenFlux ${parsed.host}');
    return Profile(
      id: id,
      name: name,
      protocol: ProxyProtocol.openflux,
      server: parsed.host,
      serverPort: parsed.port,
      outbound: outbound,
      rawUri: raw,
    );
  }

  static List<Map<String, dynamic>>? _transports(dynamic raw) {
    if (raw is! List || raw.isEmpty) return null;
    final out = <Map<String, dynamic>>[];
    for (final item in raw) {
      if (item is! Map) return null;
      final map = Map<String, dynamic>.from(item);
      final type = '${map['type'] ?? ''}'.trim().toLowerCase();
      const known = {
        'direct',
        'yandex',
        'vyandex',
        'boards',
        'mailru',
        'cupsonline',
      };
      if (!known.contains(type)) return null;
      final priority = map['priority'] is int
          ? map['priority'] as int
          : int.tryParse('${map['priority'] ?? ''}') ?? 50;
      final dial = '${map['dial'] ?? ''}'.trim();
      final url = '${map['url'] ?? ''}'.trim();
      if (type == 'direct' && parseDial(dial) == null) return null;
      out.add({
        'type': type,
        'priority': priority,
        if ('${map['name'] ?? ''}'.trim().isNotEmpty)
          'name': '${map['name']}'.trim(),
        if (dial.isNotEmpty) 'dial': dial,
        if (url.isNotEmpty) 'url': url,
      });
    }
    return out;
  }

  static String _context(Map<String, dynamic> payload) {
    final context = '${payload['context'] ?? ''}'.trim();
    return context.isEmpty ? defaultContext : context;
  }

  static String _codec(Map<String, dynamic> payload) {
    final codec = '${payload['codec'] ?? ''}'.trim().toLowerCase();
    if (codec.isEmpty) return 'batched';
    if (codec == 'batched' || codec == 'legacy') return codec;
    return 'batched';
  }

  static Map<String, dynamic>? _decodePayload(String body) {
    final normalized = body
        .replaceAll(RegExp(r'[\s\u00a0\u200b]'), '')
        .replaceAll('+', '-')
        .replaceAll('/', '_')
        .replaceAll(RegExp(r'=+$'), '');
    if (normalized.isEmpty) return null;
    List<int> packed;
    try {
      packed = base64.decode(base64.normalize(normalized));
    } catch (_) {
      return null;
    }
    List<int> raw;
    try {
      raw = ZLibDecoder(raw: true).convert(packed);
    } catch (_) {
      return null;
    }
    if (raw.length > 64 * 1024) return null;
    try {
      final decoded = jsonDecode(utf8.decode(raw));
      if (decoded is! Map) return null;
      return Map<String, dynamic>.from(decoded);
    } catch (_) {
      return null;
    }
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
}
