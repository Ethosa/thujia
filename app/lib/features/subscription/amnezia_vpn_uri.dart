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
    // Subscriptions append `#name` (and sometimes `?...`) to the blob.
    final cut = s.indexOf(RegExp(r'[#?]'));
    if (cut >= 0) s = s.substring(0, cut);
    s = s.replaceAll(RegExp(r'\s'), '');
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
        final out = ZLibCodec().decode(slice);
        // A real Amnezia config is a few KiB; refuse zip bombs.
        if (out.length > _maxDecoded) return null;
        return utf8.decode(out, allowMalformed: true);
      } catch (_) {}
    }
    return null;
  }

  static const _maxDecoded = 1 << 20;

  /// Display name from the `#fragment`, if any.
  static String? fragmentName(String raw) {
    final i = raw.indexOf('#');
    if (i < 0 || i == raw.length - 1) return null;
    final frag = raw.substring(i + 1);
    try {
      final name = Uri.decodeComponent(frag).trim();
      return name.isEmpty ? null : name;
    } catch (_) {
      return frag.trim().isEmpty ? null : frag.trim();
    }
  }
}
