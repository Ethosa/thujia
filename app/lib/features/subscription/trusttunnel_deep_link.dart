import 'dart:convert';
import 'dart:typed_data';

import 'package:vpn_mastery/models/profile.dart';

/// TrustTunnel `tt://?<base64url TLV>` decoder (DEEP_LINK.md version 1).
class TrustTunnelDeepLink {
  static const maxVersion = 2;

  static const tagVersion = 0x00;
  static const tagHostname = 0x01;
  static const tagAddress = 0x02;
  static const tagCustomSni = 0x03;
  static const tagHasIpv6 = 0x04;
  static const tagUsername = 0x05;
  static const tagPassword = 0x06;
  static const tagSkipVerification = 0x07;
  static const tagCertificate = 0x08;
  static const tagUpstreamProtocol = 0x09;
  static const tagAntiDpi = 0x0A;
  static const tagClientRandom = 0x0B;
  static const tagName = 0x0C;
  static const tagDnsUpstreams = 0x0D;

  /// Parses a share URI. Returns null when the payload is missing or invalid.
  static Profile? parseShareLink(String raw, {required String id}) {
    final text = raw.trim();
    final uri = Uri.tryParse(text);
    if (uri == null || uri.scheme.toLowerCase() != 'tt') return null;
    final payload = _payloadFromUri(uri);
    if (payload == null || payload.isEmpty) return null;
    final fields = decodeFields(payload);
    if (fields == null) return null;

    final hostname = fields.hostname;
    final addresses = fields.addresses;
    if (hostname.isEmpty ||
        addresses.isEmpty ||
        fields.username.isEmpty ||
        fields.password.isEmpty) {
      return null;
    }
    if (fields.version > maxVersion) return null;

    final first = _splitHostPort(addresses.first);
    final display = fields.name.isNotEmpty
        ? fields.name
        : (uri.fragment.isNotEmpty
            ? _decodeFragment(uri.fragment)
            : 'TrustTunnel $hostname');

    return Profile(
      id: id,
      name: display,
      protocol: ProxyProtocol.trusttunnel,
      server: first.$1.isEmpty ? hostname : first.$1,
      serverPort: first.$2,
      outbound: {
        'type': 'trusttunnel',
        'hostname': hostname,
        'addresses': addresses,
        'username': fields.username,
        'password': fields.password,
        'custom_sni': fields.customSni,
        'has_ipv6': fields.hasIpv6,
        'skip_verification': fields.skipVerification,
        'certificate_der': base64Encode(fields.certificate),
        'certificate_pem': derCertificatesToPem(fields.certificate),
        'upstream_protocol': fields.upstreamProtocol,
        'anti_dpi': fields.antiDpi,
        'client_random': fields.clientRandom,
        'dns_upstreams': fields.dnsUpstreams,
        'name': display,
      },
      rawUri: text,
    );
  }

  static String? _payloadFromUri(Uri uri) {
    var q = uri.query;
    if (q.isEmpty && uri.path.startsWith('?')) {
      q = uri.path.substring(1);
    }
    if (q.isEmpty) return null;
    // Some panels wrap the payload as `tt://?AAAA` with extra `&x=`.
    final amp = q.indexOf('&');
    if (amp >= 0) q = q.substring(0, amp);
    return q;
  }

  /// Diagnostic for a rejected `tt://` line. Logs only lengths/tags, never
  /// credentials or the payload itself.
  static String diagnose(String raw) {
    final uri = Uri.tryParse(raw);
    final payload =
        (uri == null ? null : _payloadFromUri(uri)) ?? _payloadFromRaw(raw);
    if (payload == null) return 'no-payload uri=${uri != null}';
    var clean = payload;
    try {
      if (clean.contains('%')) clean = Uri.decodeComponent(clean);
    } catch (_) {
      // Keep the raw payload; the decoder will report the failure.
    }
    final bytes = _decodeBase64Url(clean);
    if (bytes == null) {
      final prefix = clean.length > 8 ? clean.substring(0, 8) : clean;
      return 'b64=null len=${clean.length} prefix=$prefix';
    }
    final fields = decodeFields(clean);
    if (fields == null) {
      final hex = bytes
          .take(12)
          .map((b) => b.toRadixString(16).padLeft(2, '0'))
          .join();
      return 'tlv=null bytes=${bytes.length} hex=$hex';
    }
    return 'v=${fields.version} host=${fields.hostname.length} '
        'addr=${fields.addresses.length} user=${fields.username.length} '
        'pass=${fields.password.length} sni=${fields.customSni.length} '
        'proto=${fields.upstreamProtocol}';
  }

  static String? _payloadFromRaw(String raw) {
    final q = raw.indexOf('?');
    if (q < 0) return null;
    var payload = raw.substring(q + 1);
    final amp = payload.indexOf('&');
    if (amp >= 0) payload = payload.substring(0, amp);
    return payload.isEmpty ? null : payload;
  }

  static String _decodeFragment(String fragment) {
    try {
      return Uri.decodeComponent(fragment);
    } catch (_) {
      return fragment;
    }
  }

  static (String, int) _splitHostPort(String address) {
    final trimmed = address.trim();
    if (trimmed.startsWith('[')) {
      final end = trimmed.indexOf(']');
      if (end > 0) {
        final host = trimmed.substring(1, end);
        final rest = trimmed.substring(end + 1);
        if (rest.startsWith(':')) {
          return (host, int.tryParse(rest.substring(1)) ?? 443);
        }
        return (host, 443);
      }
    }
    final colon = trimmed.lastIndexOf(':');
    if (colon > 0 && colon == trimmed.indexOf(':')) {
      return (
        trimmed.substring(0, colon),
        int.tryParse(trimmed.substring(colon + 1)) ?? 443,
      );
    }
    return (trimmed, 443);
  }

  static TrustTunnelFields? decodeFields(String base64url) {
    final bytes = _decodeBase64Url(base64url);
    if (bytes == null || bytes.isEmpty) return null;
    try {
      return _parseTlv(bytes);
    } catch (_) {
      return null;
    }
  }

  /// Builds a `tt://?` URI. Used by tests to pin the TLV codec.
  static String encodeShareLink(TrustTunnelFields fields) {
    final payload = encodeTlv(fields);
    final b64 = base64Url.encode(payload).replaceAll('=', '');
    return 'tt://?$b64';
  }

  static Uint8List encodeTlv(TrustTunnelFields fields) {
    final out = BytesBuilder(copy: false);
    void add(int tag, List<int> value) {
      out.add(_encodeVarint(tag));
      out.add(_encodeVarint(value.length));
      out.add(value);
    }

    add(tagVersion, _encodeVarint(fields.version));
    add(tagHostname, utf8.encode(fields.hostname));
    for (final addr in fields.addresses) {
      add(tagAddress, utf8.encode(addr));
    }
    if (fields.customSni.isNotEmpty) {
      add(tagCustomSni, utf8.encode(fields.customSni));
    }
    add(tagHasIpv6, [fields.hasIpv6 ? 0x01 : 0x00]);
    add(tagUsername, utf8.encode(fields.username));
    add(tagPassword, utf8.encode(fields.password));
    if (fields.skipVerification) {
      add(tagSkipVerification, [0x01]);
    }
    if (fields.certificate.isNotEmpty) {
      add(tagCertificate, fields.certificate);
    }
    add(
      tagUpstreamProtocol,
      _encodeVarint(fields.upstreamProtocol == 'http3' ? 0x02 : 0x01),
    );
    if (fields.antiDpi) {
      add(tagAntiDpi, [0x01]);
    }
    if (fields.clientRandom.isNotEmpty) {
      add(tagClientRandom, utf8.encode(fields.clientRandom));
    }
    if (fields.name.isNotEmpty) {
      add(tagName, utf8.encode(fields.name));
    }
    if (fields.dnsUpstreams.isNotEmpty) {
      add(tagDnsUpstreams, _encodeStringList(fields.dnsUpstreams));
    }
    return out.toBytes();
  }

  static TrustTunnelFields _parseTlv(Uint8List bytes) {
    var offset = 0;
    var version = 0;
    var hostname = '';
    final addresses = <String>[];
    var customSni = '';
    var hasIpv6 = true;
    var username = '';
    var password = '';
    var skipVerification = false;
    var certificate = Uint8List(0);
    var upstreamProtocol = 'http2';
    var antiDpi = false;
    var clientRandom = '';
    var name = '';
    var dnsUpstreams = const <String>[];

    while (offset < bytes.length) {
      final tag = _readVarint(bytes, offset);
      offset = tag.offset;
      final len = _readVarint(bytes, offset);
      offset = len.offset;
      if (len.value < 0 || offset + len.value > bytes.length) {
        throw const FormatException('truncated TLV');
      }
      final value = bytes.sublist(offset, offset + len.value);
      offset += len.value;

      switch (tag.value) {
        case tagVersion:
          version = _readVarint(value, 0).value;
        case tagHostname:
          hostname = utf8.decode(value);
        case tagAddress:
          addresses.add(utf8.decode(value));
        case tagCustomSni:
          customSni = utf8.decode(value);
        case tagHasIpv6:
          hasIpv6 = value.isNotEmpty && value[0] == 0x01;
        case tagUsername:
          username = utf8.decode(value);
        case tagPassword:
          password = utf8.decode(value);
        case tagSkipVerification:
          skipVerification = value.isNotEmpty && value[0] == 0x01;
        case tagCertificate:
          certificate = value;
        case tagUpstreamProtocol:
          final code = _readVarint(value, 0).value;
          upstreamProtocol = code == 0x02 ? 'http3' : 'http2';
        case tagAntiDpi:
          antiDpi = value.isNotEmpty && value[0] == 0x01;
        case tagClientRandom:
          clientRandom = utf8.decode(value);
        case tagName:
          name = utf8.decode(value);
        case tagDnsUpstreams:
          dnsUpstreams = _decodeStringList(value);
        default:
          break;
      }
    }

    return TrustTunnelFields(
      version: version,
      hostname: hostname,
      addresses: addresses,
      customSni: customSni,
      hasIpv6: hasIpv6,
      username: username,
      password: password,
      skipVerification: skipVerification,
      certificate: certificate,
      upstreamProtocol: upstreamProtocol,
      antiDpi: antiDpi,
      clientRandom: clientRandom,
      name: name,
      dnsUpstreams: dnsUpstreams,
    );
  }

  static Uint8List? _decodeBase64Url(String raw) {
    var s = raw.replaceAll('-', '+').replaceAll('_', '/');
    final pad = s.length % 4;
    if (pad != 0) s = s.padRight(s.length + (4 - pad), '=');
    try {
      return Uint8List.fromList(base64.decode(s));
    } catch (_) {
      return null;
    }
  }

  static List<int> _encodeVarint(int value) {
    if (value < 0) throw ArgumentError.value(value);
    if (value <= 63) return [value];
    if (value <= 16383) {
      final n = value | (1 << 14);
      return [(n >> 8) & 0xff, n & 0xff];
    }
    if (value <= 1073741823) {
      final n = value | (2 << 30);
      return [
        (n >> 24) & 0xff,
        (n >> 16) & 0xff,
        (n >> 8) & 0xff,
        n & 0xff,
      ];
    }
    throw ArgumentError.value(value, 'value', 'varint too large');
  }

  static ({int value, int offset}) _readVarint(List<int> bytes, int offset) {
    if (offset >= bytes.length) {
      throw const FormatException('truncated varint');
    }
    final first = bytes[offset];
    final size = 1 << (first >> 6);
    if (offset + size > bytes.length) {
      throw const FormatException('truncated varint');
    }
    var n = first & 0x3f;
    for (var i = 1; i < size; i++) {
      n = (n << 8) | bytes[offset + i];
    }
    return (value: n, offset: offset + size);
  }

  static List<int> _encodeStringList(List<String> items) {
    final out = BytesBuilder(copy: false);
    for (final item in items) {
      final raw = utf8.encode(item);
      out.add(_encodeVarint(raw.length));
      out.add(raw);
    }
    return out.toBytes();
  }

  static List<String> _decodeStringList(List<int> bytes) {
    final out = <String>[];
    var offset = 0;
    while (offset < bytes.length) {
      final len = _readVarint(bytes, offset);
      offset = len.offset;
      if (offset + len.value > bytes.length) {
        throw const FormatException('truncated string list');
      }
      out.add(utf8.decode(bytes.sublist(offset, offset + len.value)));
      offset += len.value;
    }
    return out;
  }

  /// Concatenated DER certificates → PEM. Empty input stays empty.
  static String derCertificatesToPem(List<int> der) {
    if (der.isEmpty) return '';
    final chunks = splitDerCertificates(der);
    return chunks.map(_oneDerToPem).join('\n');
  }

  static List<Uint8List> splitDerCertificates(List<int> der) {
    final data = der is Uint8List ? der : Uint8List.fromList(der);
    final out = <Uint8List>[];
    var i = 0;
    while (i < data.length) {
      if (data[i] != 0x30) break;
      final start = i;
      if (i + 1 >= data.length) break;
      final lenByte = data[i + 1];
      var header = 2;
      var length = lenByte;
      if (lenByte > 127) {
        final n = lenByte & 0x7f;
        if (n == 0 || i + 1 + n >= data.length) break;
        length = 0;
        for (var b = 0; b < n; b++) {
          length = (length << 8) | data[i + 2 + b];
        }
        header = 2 + n;
      }
      final end = start + header + length;
      if (end > data.length) break;
      out.add(Uint8List.fromList(data.sublist(start, end)));
      i = end;
    }
    if (out.isEmpty) out.add(Uint8List.fromList(data));
    return out;
  }

  static String _oneDerToPem(List<int> der) {
    final b64 = base64.encode(der);
    final lines = <String>[];
    for (var i = 0; i < b64.length; i += 64) {
      final end = i + 64 > b64.length ? b64.length : i + 64;
      lines.add(b64.substring(i, end));
    }
    return '-----BEGIN CERTIFICATE-----\n${lines.join('\n')}\n-----END CERTIFICATE-----';
  }
}

class TrustTunnelFields {
  const TrustTunnelFields({
    this.version = 1,
    required this.hostname,
    required this.addresses,
    this.customSni = '',
    this.hasIpv6 = true,
    required this.username,
    required this.password,
    this.skipVerification = false,
    this.certificate = const [],
    this.upstreamProtocol = 'http2',
    this.antiDpi = false,
    this.clientRandom = '',
    this.name = '',
    this.dnsUpstreams = const [],
  });

  final int version;
  final String hostname;
  final List<String> addresses;
  final String customSni;
  final bool hasIpv6;
  final String username;
  final String password;
  final bool skipVerification;
  final List<int> certificate;
  final String upstreamProtocol;
  final bool antiDpi;
  final String clientRandom;
  final String name;
  final List<String> dnsUpstreams;
}
