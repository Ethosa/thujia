import 'dart:convert';
import 'dart:io';

/// Decodes Amnezia `vpn://` blobs (base64url + zlib, optional 4-byte QT header).
class AmneziaVpnUri {
  static Map<String, dynamic>? decodeJson(String raw) {
    final text = decodeText(raw);
    if (text == null) return null;
    try {
      final decoded = jsonDecode(text);
      if (decoded is Map) {
        return Map<String, dynamic>.from(decoded);
      }
    } catch (_) {}
    return null;
  }

  static String? decodeText(String raw) {
    var s = raw.trim();
    if (s.isEmpty) return null;
    if (s.startsWith('vpn://')) s = s.substring(6);
    s = s.replaceAll('-', '+').replaceAll('_', '/');
    final pad = s.length % 4;
    if (pad != 0) s = s.padRight(s.length + (4 - pad), '=');
    List<int> bytes;
    try {
      bytes = base64.decode(s);
    } catch (_) {
      return null;
    }
    for (final slice in [bytes, if (bytes.length > 4) bytes.sublist(4)]) {
      try {
        return utf8.decode(ZLibCodec().decode(slice), allowMalformed: true);
      } catch (_) {}
    }
    return null;
  }
}
