import 'dart:convert';

import 'package:vpn_mastery/features/subscription/csqtt_uri.dart';
import 'package:vpn_mastery/features/subscription/openflux_uri.dart';
import 'package:vpn_mastery/features/subscription/olcrtc_uri.dart';
import 'package:vpn_mastery/features/subscription/qwdtt_uri.dart';
import 'package:vpn_mastery/features/subscription/trusttunnel_deep_link.dart';
import 'package:vpn_mastery/features/vpn/awg_config.dart';
import 'package:vpn_mastery/models/profile.dart';

class UriParsers {
  static Profile? parseShareLink(String raw, {required String id}) {
    final text = raw.trim();
    if (text.toLowerCase().startsWith('olcrtc://')) {
      return OlcrtcUri.parseShareLink(text, id: id);
    }
    if (text.toLowerCase().startsWith('csqtt://')) {
      // Incomplete / v1-without-hashes → null (not a connectable tunnel).
      return CsqttUri.parseShareLink(text, id: id);
    }
    if (text.startsWith(OpenfluxUri.prefix)) {
      return OpenfluxUri.parseShareLink(text, id: id);
    }
    if (text.toLowerCase().startsWith('qwdtt://') ||
        text.toLowerCase().startsWith('wdtt://')) {
      // Incomplete (no VK hashes) → null.
      return QwdttUri.parseShareLink(text, id: id);
    }
    final lower = text.toLowerCase();
    if (lower.startsWith('hysteria2://') || lower.startsWith('hy2://')) {
      // Port-hopping authorities (`host:443,20000-30000`) are not valid URIs.
      return _hy2(text, id: id);
    }
    final uri = Uri.tryParse(text);
    if (uri == null || uri.scheme.isEmpty) return null;
    switch (uri.scheme.toLowerCase()) {
      case 'vless':
        return _vless(uri, id: id, raw: text);
      case 'vmess':
        return _vmess(text, id: id);
      case 'trojan':
        return _trojan(uri, id: id, raw: text);
      case 'ss':
        return _ss(uri, id: id, raw: text);
      case 'socks':
      case 'socks5':
      case 'socks5h':
        return _socks5(uri, id: id, raw: text);
      case 'anytls':
      case 'any-tls':
        return _anytls(uri, id: id, raw: text);
      case 'tuic':
        return _tuic(uri, id: id, raw: text);
      case 'wireguard':
      case 'wg':
        return _wg(uri, id: id, raw: text);
      case 'naive':
      case 'naive+https':
      case 'naive+quic':
        return _naive(uri, id: id, raw: text);
      case 'mieru':
      case 'mierus':
        return _mieru(uri, id: id, raw: text);
      case 'tg':
        // MTProto / tg://proxy is Telegram-only and never a system VPN — ignore.
        return null;
      case 'http':
      case 'https':
        return _telegramHttps(uri, id: id, raw: text) ??
            _httpProxy(uri, id: id, raw: text);
      case 'awg':
      case 'amneziawg':
        return _amneziaWg(uri, id: id, raw: text);
      case 'tt':
        return TrustTunnelDeepLink.parseShareLink(text, id: id) ??
            _trustTunnelUri(uri, id: id, raw: text);
      case 'csqtt':
        return CsqttUri.parseShareLink(text, id: id);
      case 'qwdtt':
      case 'wdtt':
        return QwdttUri.parseShareLink(text, id: id);
      default:
        return _generic(uri, id: id, raw: text);
    }
  }

  /// Store unsupported share links in local collections.
  static Profile? _generic(Uri uri, {required String id, required String raw}) {
    final scheme = uri.scheme.toLowerCase();
    if (scheme == 'http' || scheme == 'https' || scheme == 'file') return null;
    String host = uri.host;
    if (host.isEmpty) {
      for (final part in uri.path.split('/')) {
        if (part.isNotEmpty) {
          host = part;
          break;
        }
      }
      if (host.isEmpty) host = scheme;
    }
    final port = uri.hasPort ? uri.port : 0;
    return Profile(
      id: id,
      name: _name(uri, '${scheme.toUpperCase()} $host'),
      protocol: ProxyProtocol.unknown,
      server: host,
      serverPort: port,
      outbound: {'type': 'direct', 'tag': 'unsupported-$scheme'},
      rawUri: raw,
    );
  }

  /// Credential-style TrustTunnel URI exported by Lucx-ui:
  /// `tt://user:pass@host:443?sni=...&alpn=h2`.
  static Profile? _trustTunnelUri(
    Uri uri, {
    required String id,
    required String raw,
  }) {
    final host = uri.host.trim();
    final port = uri.hasPort ? uri.port : 443;
    final userInfo = Uri.decodeComponent(uri.userInfo);
    final colon = userInfo.indexOf(':');
    if (host.isEmpty || colon <= 0 || colon == userInfo.length - 1) {
      return _generic(uri, id: id, raw: raw);
    }
    final q = _queryOf(raw);
    final alpn = (q['alpn'] ?? '').toLowerCase();
    return Profile(
      id: id,
      name: _name(uri, 'TrustTunnel $host'),
      protocol: ProxyProtocol.trusttunnel,
      server: host,
      serverPort: port,
      outbound: {
        'type': 'trusttunnel',
        'hostname': host,
        'addresses': ['$host:$port'],
        'username': userInfo.substring(0, colon),
        'password': userInfo.substring(colon + 1),
        'custom_sni': _nonEmpty(q['sni']) ?? '',
        'has_ipv6': host.contains(':'),
        'skip_verification': q['insecure'] == '1' || q['allowInsecure'] == '1',
        'certificate_der': '',
        'certificate_pem': '',
        'upstream_protocol': alpn.contains('h3') ? 'http3' : 'http2',
        'anti_dpi': q['anti_dpi'] == '1',
        'client_random': q['client_random'] ?? q['client_random_prefix'] ?? '',
        'dns_upstreams': const ['1.1.1.1', '8.8.8.8'],
        'name': _name(uri, 'TrustTunnel $host'),
      },
      rawUri: raw,
    );
  }

  static String _name(Uri uri, String fallback) {
    if (uri.fragment.isEmpty) return fallback;
    try {
      return Uri.decodeComponent(uri.fragment);
    } catch (_) {
      return uri.fragment;
    }
  }

  static Profile? _socks5(Uri uri, {required String id, required String raw}) {
    final host = uri.host.trim();
    final port = uri.hasPort ? uri.port : 1080;
    if (host.isEmpty || port < 1 || port > 65535) {
      return null;
    }
    final credentials = _userInfoParts(uri.userInfo);
    final username = credentials.isEmpty
        ? ''
        : Uri.decodeComponent(credentials.first);
    final password = credentials.length < 2
        ? ''
        : Uri.decodeComponent(credentials.sublist(1).join(':'));
    if (uri.userInfo.isNotEmpty && (username.isEmpty || password.isEmpty)) {
      return null;
    }
    final udp = uri.queryParameters['udp'] == '1';
    return Profile(
      id: id,
      name: _name(uri, 'SOCKS5 $host'),
      protocol: ProxyProtocol.socks5,
      server: host,
      serverPort: port,
      outbound: {
        'type': 'socks',
        'server': host,
        'server_port': port,
        'version': '5',
        if (username.isNotEmpty) 'username': username,
        if (password.isNotEmpty) 'password': password,
        if (!udp) 'network': 'tcp',
      },
      rawUri: raw,
    );
  }

  static Profile? _vless(Uri uri, {required String id, required String raw}) {
    final uuid = uri.userInfo;
    final host = uri.host;
    final port = uri.hasPort ? uri.port : 443;
    if (uuid.isEmpty || host.isEmpty) return null;
    final q = _queryOf(raw);
    final security = (q['security'] ?? '').toLowerCase();
    final pbk = q['pbk'] ?? '';
    final hasReality = security == 'reality' || pbk.isNotEmpty;
    // lucx-ui exports some gRPC nodes as security=none. Honor that: do not
    // invent TLS with SNI=host (1.0.23 Trojan gRPC / 1.0.24 VMess gRPC).
    final explicitNone = security == 'none' && !hasReality;
    final hasTls =
        !explicitNone &&
        (hasReality ||
            security == 'tls' ||
            security == 'xtls' ||
            _nonEmpty(q['sni']) != null ||
            (q['fp'] ?? '').isNotEmpty);
    final encryption = (q['encryption'] ?? 'none').trim();
    final pqv = (q['pqv'] ?? '').trim();
    final outbound = <String, dynamic>{
      'type': 'vless',
      'server': host,
      'server_port': port,
      'uuid': uuid,
      'encryption': encryption.isEmpty ? 'none' : encryption,
      if (pqv.isNotEmpty) 'pqv': pqv,
      if ((q['flow'] ?? '').isNotEmpty) 'flow': q['flow'],
    };
    if (hasTls) {
      outbound['tls'] = {
        'enabled': true,
        'server_name': _nonEmpty(q['sni']) ?? _nonEmpty(q['host']) ?? host,
        if ((q['fp'] ?? '').isNotEmpty)
          'utls': {'enabled': true, 'fingerprint': q['fp']},
        if (!hasReality && (q['alpn'] ?? '').isNotEmpty)
          'alpn': [
            for (final a in q['alpn']!.split(','))
              if (a.trim().isNotEmpty) a.trim(),
          ],
        if (_truthy(q['allowInsecure']) || _truthy(q['insecure']))
          'insecure': true,
        // Xray 26: allowInsecure is gone; pcs/vcn replace it.
        if (_nonEmpty(q['pcs']) != null)
          'pinned_peer_cert_sha256': q['pcs']!.trim(),
        if (_nonEmpty(q['vcn']) != null)
          'verify_peer_cert_by_name': q['vcn']!.trim(),
        if (hasReality)
          'reality': {
            'enabled': true,
            'public_key': pbk,
            if ((q['sid'] ?? '').isNotEmpty) 'short_id': q['sid'],
            if (_nonEmpty(q['spx']) != null) 'spider_x': q['spx'],
          },
      };
    } else if (explicitNone) {
      outbound['tls'] = {'enabled': false};
    }
    final transport = _transport((q['type'] ?? 'tcp').toLowerCase(), q);
    if (transport != null) {
      outbound['transport'] = transport;
      _ensureTransportTls(outbound, transport);
    }
    return Profile(
      id: id,
      name: _name(uri, 'VLESS $host'),
      protocol: ProxyProtocol.vless,
      server: host,
      serverPort: port,
      outbound: outbound,
      rawUri: raw,
    );
  }

  static Profile? _vmess(String raw, {required String id}) {
    try {
      var payload = raw.substring('vmess://'.length);
      payload = payload.replaceAll('-', '+').replaceAll('_', '/');
      final pad = payload.length % 4;
      if (pad != 0) payload = payload.padRight(payload.length + (4 - pad), '=');
      final json =
          jsonDecode(utf8.decode(base64.decode(payload)))
              as Map<String, dynamic>;
      final host = json['add']?.toString() ?? '';
      final port = int.tryParse('${json['port']}') ?? 0;
      final uuid = json['id']?.toString() ?? '';
      if (host.isEmpty || port == 0 || uuid.isEmpty) return null;
      final network = (json['net']?.toString() ?? 'tcp').toLowerCase();
      final tlsFlag = (json['tls']?.toString() ?? '').toLowerCase();
      final outbound = <String, dynamic>{
        'type': 'vmess',
        'server': host,
        'server_port': port,
        'uuid': uuid,
        'security': json['scy'] ?? 'auto',
        'alter_id': int.tryParse('${json['aid'] ?? 0}') ?? 0,
      };
      // Empty/none tls is h2c on this panel (1.0.24 VMess gRPC: invented TLS
      // with SNI=host → gRPC preface EOF). Do not treat net=grpc as TLS.
      if (tlsFlag == 'tls' || tlsFlag == 'reality') {
        final pbk = '${json['pbk'] ?? json['publicKey'] ?? ''}';
        final hasReality = tlsFlag == 'reality' || pbk.isNotEmpty;
        outbound['tls'] = {
          'enabled': true,
          'server_name': _nonEmpty(json['sni']) ?? host,
          if (_nonEmpty(json['fp']) != null)
            'utls': {'enabled': true, 'fingerprint': json['fp']},
          if (hasReality)
            'reality': {
              'enabled': true,
              'public_key': pbk,
              if (_nonEmpty('${json['sid'] ?? ''}') != null)
                'short_id': json['sid'],
            },
        };
      }
      final q = <String, String>{
        if (json['path'] != null) 'path': '${json['path']}',
        if (json['host'] != null) 'host': '${json['host']}',
        if (json['servicename'] != null)
          'serviceName': '${json['servicename']}',
      };
      final transport = _transport(network, q);
      if (transport != null) {
        outbound['transport'] = transport;
        _ensureTransportTls(outbound, transport);
      }
      // lucx-ui VMess gRPC is often net=tcp with the service name in `path`.
      // Keep path/host so title-infer can copy them into grpc.service_name.
      final path = _nonEmpty(json['path']);
      if (path != null && outbound['path'] == null) outbound['path'] = path;
      final hostHeader = _nonEmpty(json['host']);
      if (hostHeader != null && outbound['host'] == null) {
        outbound['host'] = hostHeader;
      }
      return Profile(
        id: id,
        name: '${json['ps'] ?? 'VMess $host'}',
        protocol: ProxyProtocol.vmess,
        server: host,
        serverPort: port,
        outbound: outbound,
        rawUri: raw,
      );
    } catch (_) {
      return null;
    }
  }

  static Profile? _trojan(Uri uri, {required String id, required String raw}) {
    final password = Uri.decodeComponent(uri.userInfo);
    final host = uri.host;
    final port = uri.hasPort ? uri.port : 443;
    if (password.isEmpty || host.isEmpty) return null;
    final q = _queryOf(raw);
    final security = (q['security'] ?? 'tls').toLowerCase();
    final pbk = q['pbk'] ?? '';
    final hasReality = security == 'reality' || pbk.isNotEmpty;
    final transportType = (q['type'] ?? 'tcp').toLowerCase();
    final explicitNone = security == 'none' && !hasReality;
    final tlsOn =
        !explicitNone &&
        (security == 'tls' ||
            security == 'reality' ||
            hasReality ||
            _nonEmpty(q['sni']) != null ||
            (q['fp'] ?? '').isNotEmpty);
    final outbound = <String, dynamic>{
      'type': 'trojan',
      'server': host,
      'server_port': port,
      'password': password,
    };
    if (tlsOn) {
      outbound['tls'] = {
        'enabled': true,
        'server_name': _nonEmpty(q['sni']) ?? _nonEmpty(q['host']) ?? host,
        if ((q['fp'] ?? '').isNotEmpty)
          'utls': {'enabled': true, 'fingerprint': q['fp']},
        if (!hasReality && (q['alpn'] ?? '').isNotEmpty)
          'alpn': [
            for (final a in q['alpn']!.split(','))
              if (a.trim().isNotEmpty) a.trim(),
          ],
        if (_truthy(q['allowInsecure']) || _truthy(q['insecure']))
          'insecure': true,
        // Xray 26: allowInsecure is gone; pcs/vcn replace it.
        if (_nonEmpty(q['pcs']) != null)
          'pinned_peer_cert_sha256': q['pcs']!.trim(),
        if (_nonEmpty(q['vcn']) != null)
          'verify_peer_cert_by_name': q['vcn']!.trim(),
        if (hasReality)
          'reality': {
            'enabled': true,
            'public_key': pbk,
            if ((q['sid'] ?? '').isNotEmpty) 'short_id': q['sid'],
            if (_nonEmpty(q['spx']) != null) 'spider_x': q['spx'],
          },
      };
    } else if (explicitNone) {
      outbound['tls'] = {'enabled': false};
    }
    final transport = _transport(transportType, q);
    if (transport != null) {
      outbound['transport'] = transport;
      _ensureTransportTls(outbound, transport);
    }
    return Profile(
      id: id,
      name: _name(uri, 'Trojan $host'),
      protocol: ProxyProtocol.trojan,
      server: host,
      serverPort: port,
      outbound: outbound,
      rawUri: raw,
    );
  }

  static Profile? _ss(Uri uri, {required String id, required String raw}) {
    try {
      late String method;
      late String password;
      late String host;
      late int port;

      if (uri.userInfo.isNotEmpty) {
        final rawInfo = _pctDecode(uri.userInfo);
        final userInfo = rawInfo.contains(':')
            ? rawInfo
            : (_tryBase64(rawInfo) ?? rawInfo);
        final idx = userInfo.indexOf(':');
        if (idx <= 0) return null;
        method = userInfo.substring(0, idx);
        password = userInfo.substring(idx + 1);
        host = uri.host;
        port = uri.hasPort ? uri.port : 8388;
      } else {
        var payload = raw.substring('ss://'.length);
        final hash = payload.indexOf('#');
        if (hash >= 0) payload = payload.substring(0, hash);
        final qMark = payload.indexOf(RegExp(r'[?/]'));
        if (qMark >= 0) payload = payload.substring(0, qMark);
        final decoded = _tryBase64(_pctDecode(payload));
        if (decoded == null) return null;
        final at = decoded.lastIndexOf('@');
        if (at < 0) return null;
        final left = decoded.substring(0, at);
        final right = decoded.substring(at + 1);
        final colon = left.indexOf(':');
        if (colon < 0) return null;
        method = left.substring(0, colon);
        password = left.substring(colon + 1);
        final colonAt = right.lastIndexOf(':');
        if (colonAt <= 0) return null;
        host = right.substring(0, colonAt);
        if (host.startsWith('[') && host.endsWith(']')) {
          host = host.substring(1, host.length - 1);
        }
        port = int.tryParse(right.substring(colonAt + 1)) ?? 0;
        if (port < 1 || port > 65535) return null;
      }

      final q = _queryOf(raw);
      final plugin = (q['plugin'] ?? '').trim();
      // SIP002: plugin=name;opt=val;opt2=val2
      String? pluginName;
      String? pluginOpts;
      if (plugin.isNotEmpty) {
        final semi = plugin.indexOf(';');
        if (semi < 0) {
          pluginName = plugin;
        } else {
          pluginName = plugin.substring(0, semi);
          pluginOpts = plugin.substring(semi + 1);
        }
      }

      return Profile(
        id: id,
        name: _name(uri, 'SS $host'),
        protocol: ProxyProtocol.shadowsocks,
        server: host,
        serverPort: port,
        outbound: {
          'type': 'shadowsocks',
          'server': host,
          'server_port': port,
          'method': method,
          'password': password,
          if (pluginName != null && pluginName.isNotEmpty) 'plugin': pluginName,
          if (pluginOpts != null && pluginOpts.isNotEmpty)
            'plugin_opts': pluginOpts,
        },
        rawUri: raw,
      );
    } catch (_) {
      return null;
    }
  }

  /// hysteria2://auth@host:443,20000-30000/?sni=&insecure=1&obfs=salamander
  /// &obfs-password=&mport=&up=&down=#name
  static Profile? _hy2(String raw, {required String id}) {
    final hash = raw.indexOf('#');
    final body0 = hash < 0 ? raw : raw.substring(0, hash);
    final fragment = hash < 0 ? '' : _pctDecode(raw.substring(hash + 1));
    final schemeAt = body0.indexOf('://');
    if (schemeAt < 0) return null;
    var authority = body0.substring(schemeAt + 3);
    final stop = authority.indexOf(RegExp(r'[/?]'));
    if (stop >= 0) authority = authority.substring(0, stop);
    final at = authority.lastIndexOf('@');
    final password = at < 0 ? '' : _pctDecode(authority.substring(0, at));
    final hostPort = authority.substring(at + 1);

    String host;
    var portSpec = '';
    if (hostPort.startsWith('[')) {
      final end = hostPort.indexOf(']');
      if (end < 0) return null;
      host = hostPort.substring(1, end);
      if (end + 1 < hostPort.length && hostPort[end + 1] == ':') {
        portSpec = hostPort.substring(end + 2);
      }
    } else {
      final colon = hostPort.indexOf(':');
      host = colon < 0 ? hostPort : hostPort.substring(0, colon);
      if (colon >= 0) portSpec = hostPort.substring(colon + 1);
    }
    host = host.trim();
    if (host.isEmpty) return null;

    final q = _queryOf(raw);
    // Port list: authority (`443,20000-30000`) or `mport=` / `ports=`.
    final hopSpec = _nonEmpty(q['mport']) ?? _nonEmpty(q['ports']);
    final ranges = <String>[];
    var port = 0;
    for (final part in [
      ...portSpec.split(','),
      if (hopSpec != null) ...hopSpec.split(','),
    ]) {
      final t = part.trim();
      if (t.isEmpty) continue;
      final m = RegExp(r'^(\d+)\s*[-:]\s*(\d+)$').firstMatch(t);
      if (m != null) {
        final from = int.parse(m[1]!);
        final to = int.parse(m[2]!);
        if (from < 1 || to > 65535 || from > to) return null;
        ranges.add('$from:$to');
        if (port == 0) port = from;
        continue;
      }
      final n = int.tryParse(t);
      if (n == null || n < 1 || n > 65535) return null;
      if (port == 0) {
        port = n;
      } else {
        ranges.add('$n:$n');
      }
    }
    if (port == 0) port = 443;
    if (ranges.isNotEmpty && !ranges.contains('$port:$port')) {
      final covered = ranges.any((r) {
        final ab = r.split(':').map(int.parse).toList();
        return port >= ab[0] && port <= ab[1];
      });
      if (!covered) ranges.insert(0, '$port:$port');
    }

    final obfsType = (q['obfs'] ?? q['obfuscation'] ?? '').toLowerCase();
    final obfsPass =
        q['obfs-password'] ?? q['obfs_password'] ?? q['obfsPassword'];
    final alpnRaw = q['alpn'];
    final insecure = _truthy(q['insecure']) || _truthy(q['allowInsecure']);
    final tls = <String, dynamic>{
      'enabled': true,
      'server_name': _nonEmpty(q['sni']) ?? _nonEmpty(q['peer']) ?? host,
      if (insecure) 'insecure': true,
      if (alpnRaw != null && alpnRaw.trim().isNotEmpty)
        'alpn': alpnRaw
            .split(',')
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toList(),
      // libbox HY2 is QUIC: uTLS fingerprint -> "unsupported usage for uTLS".
    };
    final up = _mbps(q['up'] ?? q['upmbps']);
    final down = _mbps(q['down'] ?? q['downmbps']);
    final hop = _nonEmpty(q['hop_interval'] ?? q['hopInterval']);
    final name = fragment.isNotEmpty ? fragment : 'Hysteria2 $host';
    return Profile(
      id: id,
      name: name,
      protocol: ProxyProtocol.hysteria2,
      server: host,
      serverPort: port,
      outbound: {
        'type': 'hysteria2',
        'server': host,
        'server_port': port,
        if (ranges.isNotEmpty) 'server_ports': ranges,
        if (ranges.isNotEmpty && hop != null) 'hop_interval': hop,
        if (password.isNotEmpty) 'password': password,
        'up_mbps': ?up,
        'down_mbps': ?down,
        if (obfsType == 'salamander' ||
            obfsType == 'gecko' ||
            (obfsPass != null && obfsPass.isNotEmpty))
          'obfs': {
            'type': obfsType.isEmpty ? 'salamander' : obfsType,
            if (obfsPass != null && obfsPass.isNotEmpty) 'password': obfsPass,
          },
        'tls': tls,
      },
      rawUri: raw,
    );
  }

  static bool _truthy(String? v) {
    final s = (v ?? '').trim().toLowerCase();
    return s == '1' || s == 'true' || s == 'yes';
  }

  /// `100`, `100mbps`, `100 Mbps` -> 100. Other units are ignored.
  static int? _mbps(String? v) {
    final m = RegExp(r'^\s*(\d+)\s*(m|mbps)?\s*$', caseSensitive: false)
        .firstMatch(v ?? '');
    if (m == null) return null;
    final n = int.parse(m[1]!);
    return n > 0 ? n : null;
  }

  /// anytls://password@host:port?sni=&insecure=1&fp=chrome#name
  static Profile? _anytls(Uri uri, {required String id, required String raw}) {
    final parsed = _anytlsAuthority(raw);
    var host = parsed?.$1 ?? uri.host;
    var port = parsed?.$2 ?? (uri.hasPort ? uri.port : 443);
    final q = _queryOf(raw);
    var password = parsed?.$3 ?? '';
    if (password.isEmpty) {
      password = Uri.decodeComponent(uri.userInfo);
      if (password.contains(':')) {
        password = password.substring(password.indexOf(':') + 1);
      }
    }
    if (password.isEmpty) {
      password = q['password'] ?? q['pass'] ?? '';
    }
    if (host.isEmpty || password.isEmpty || port < 1 || port > 65535) {
      return null;
    }
    final sni = (q['sni'] ?? q['servername'] ?? q['server_name'] ?? host)
        .trim();
    final insecure =
        q['insecure'] == '1' ||
        q['insecure'] == 'true' ||
        q['allowInsecure'] == '1' ||
        q['allow_insecure'] == '1';
    final fp = (q['fp'] ?? q['fingerprint'] ?? q['client-fingerprint'] ?? '')
        .trim();
    final alpnRaw = q['alpn'] ?? '';
    final alpn = alpnRaw
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    final padding =
        q['paddingScheme'] ?? q['padding-scheme'] ?? q['padding_scheme'] ?? '';
    return Profile(
      id: id,
      name: _name(uri, 'AnyTLS $host'),
      protocol: ProxyProtocol.anytls,
      server: host,
      serverPort: port,
      outbound: {
        'type': 'anytls',
        'server': host,
        'server_port': port,
        'password': password,
        if (padding.isNotEmpty)
          'padding_scheme': padding
              .split(',')
              .map((e) => e.trim())
              .where((e) => e.isNotEmpty)
              .toList(),
        'tls': {
          'enabled': true,
          if (sni.isNotEmpty) 'server_name': sni,
          if (insecure) 'insecure': true,
          if (fp.isNotEmpty) 'utls': {'enabled': true, 'fingerprint': fp},
          if (alpn.isNotEmpty) 'alpn': alpn,
        },
      },
      rawUri: raw,
    );
  }

  /// Last `@` before `?` splits password from host when the password has `@`.
  static (String host, int port, String password)? _anytlsAuthority(
    String raw,
  ) {
    final noHash = raw.split('#').first;
    final schemeAt = noHash.indexOf('://');
    if (schemeAt < 0) return null;
    var body = noHash.substring(schemeAt + 3);
    final qIdx = body.indexOf('?');
    if (qIdx >= 0) body = body.substring(0, qIdx);
    final at = body.lastIndexOf('@');
    final slash = body.indexOf('/', at < 0 ? 0 : at);
    if (slash >= 0) body = body.substring(0, slash);
    if (at < 0) return null;
    var password = body.substring(0, at);
    // Split a literal user:pass prefix before decoding. An encoded colon is
    // part of the AnyTLS password and must survive unchanged.
    if (password.contains(':') && !password.startsWith('[')) {
      password = password.substring(password.indexOf(':') + 1);
    }
    try {
      password = Uri.decodeComponent(password);
    } catch (_) {}
    var hostPort = body.substring(at + 1);
    if (hostPort.startsWith('[')) {
      final end = hostPort.indexOf(']');
      if (end < 0) return null;
      final host = hostPort.substring(1, end);
      var port = 443;
      if (end + 2 < hostPort.length && hostPort[end + 1] == ':') {
        port = int.tryParse(hostPort.substring(end + 2)) ?? 443;
      }
      return (host, port, password);
    }
    final colon = hostPort.lastIndexOf(':');
    if (colon <= 0) return (hostPort, 443, password);
    final host = hostPort.substring(0, colon);
    final port = int.tryParse(hostPort.substring(colon + 1)) ?? 443;
    return (host, port, password);
  }

  /// tuic://uuid:password@host:port?sni=&alpn=h3&congestion_control=bbr
  static Profile? _tuic(Uri uri, {required String id, required String raw}) {
    final host = uri.host;
    if (host.isEmpty) return null;
    final port = uri.hasPort ? uri.port : 443;
    final q = uri.queryParameters;
    var uuid = '';
    var password = q['password'] ?? '';
    final userInfo = Uri.decodeComponent(uri.userInfo);
    if (userInfo.isNotEmpty) {
      final colon = userInfo.indexOf(':');
      if (colon >= 0) {
        uuid = userInfo.substring(0, colon);
        if (password.isEmpty) password = userInfo.substring(colon + 1);
      } else {
        uuid = userInfo;
      }
    }
    uuid = (q['uuid'] ?? uuid).trim();
    if (uuid.isEmpty) return null;
    final sni = (q['sni'] ?? q['server_name'] ?? host).trim();
    final alpnRaw = q['alpn'];
    final insecure =
        q['insecure'] == '1' ||
        q['allow_insecure'] == '1' ||
        q['allowInsecure'] == '1';
    final congestion = q['congestion_control'] ?? q['congestion-control'];
    final udpRelay = q['udp_relay_mode'] ?? q['udp-relay-mode'];
    return Profile(
      id: id,
      name: _name(uri, 'TUIC $host'),
      protocol: ProxyProtocol.tuic,
      server: host,
      serverPort: port,
      outbound: {
        'type': 'tuic',
        'server': host,
        'server_port': port,
        'uuid': uuid,
        if (password.isNotEmpty) 'password': password,
        if (congestion != null && congestion.isNotEmpty)
          'congestion_control': congestion,
        if (udpRelay != null && udpRelay.isNotEmpty) 'udp_relay_mode': udpRelay,
        if (q['udp_over_stream'] == '1' || q['udp-over-stream'] == '1')
          'udp_over_stream': true,
        'tls': {
          'enabled': true,
          if (sni.isNotEmpty) 'server_name': sni,
          if (insecure) 'insecure': true,
          if (alpnRaw != null && alpnRaw.trim().isNotEmpty)
            'alpn': alpnRaw
                .split(',')
                .map((e) => e.trim())
                .where((e) => e.isNotEmpty)
                .toList(),
        },
      },
      rawUri: raw,
    );
  }

  /// Formats:
  /// - naive+https://user:pass@host:port/?sni=...&extra-headers=...#name
  /// - naive+quic://user:pass@host:port/#name
  /// - naive://user:pass@host:port/?quic=1&sni=...
  static Profile? _naive(Uri uri, {required String id, required String raw}) {
    final host = uri.host;
    if (host.isEmpty) return null;
    final port = uri.hasPort ? uri.port : 443;
    final q = uri.queryParameters;
    final scheme = uri.scheme.toLowerCase();
    final quic =
        scheme == 'naive+quic' ||
        q['quic'] == '1' ||
        q['quic'] == 'true' ||
        (q['network'] ?? '').toLowerCase() == 'quic';

    String username = '';
    String password = '';
    final userInfo = uri.userInfo;
    if (userInfo.isNotEmpty) {
      final decoded = Uri.decodeComponent(userInfo);
      final colon = decoded.indexOf(':');
      if (colon >= 0) {
        username = decoded.substring(0, colon);
        password = decoded.substring(colon + 1);
      } else {
        password = decoded;
      }
    }

    final sni = (q['sni'] ?? q['server_name'] ?? host).trim();
    final outbound = <String, dynamic>{
      'type': 'naive',
      'server': host,
      'server_port': port,
      if (username.isNotEmpty) 'username': username,
      if (password.isNotEmpty) 'password': password,
      if (quic) 'quic': true,
      'tls': {'enabled': true, if (sni.isNotEmpty) 'server_name': sni},
    };

    final headers = _naiveExtraHeaders(
      q['extra-headers'] ?? q['extra_headers'],
    );
    if (headers.isNotEmpty) outbound['extra_headers'] = headers;

    final concurrency = int.tryParse(
      q['insecure-concurrency'] ?? q['insecure_concurrency'] ?? '',
    );
    if (concurrency != null && concurrency > 0) {
      outbound['insecure_concurrency'] = concurrency;
    }

    if (q['udp-over-tcp'] == '1' ||
        q['udp_over_tcp'] == '1' ||
        q['uot'] == '1') {
      outbound['udp_over_tcp'] = {'enabled': true};
    }

    return Profile(
      id: id,
      name: _name(uri, 'Naive $host'),
      protocol: ProxyProtocol.naive,
      server: host,
      serverPort: port,
      outbound: outbound,
      rawUri: raw,
    );
  }

  static Map<String, String> _naiveExtraHeaders(String? raw) {
    if (raw == null || raw.trim().isEmpty) return const {};
    final decoded = Uri.decodeComponent(raw);
    final out = <String, String>{};
    for (final part in decoded.split(RegExp(r'\r?\n'))) {
      final line = part.trim();
      if (line.isEmpty) continue;
      final idx = line.indexOf(':');
      if (idx <= 0) continue;
      final key = line.substring(0, idx).trim();
      final value = line.substring(idx + 1).trim();
      if (key.isNotEmpty) out[key] = value;
    }
    return out;
  }

  static Profile? _wg(Uri uri, {required String id, required String raw}) {
    final privateKey = Uri.decodeComponent(uri.userInfo);
    final host = uri.host;
    final port = uri.hasPort ? uri.port : 51820;
    final q = _queryOf(raw);
    final publicKey = q['publickey'] ?? q['publicKey'] ?? q['peer_public_key'];
    if (privateKey.isEmpty || host.isEmpty || publicKey == null) return null;
    final address = q['address'] ?? q['ip'] ?? '10.0.0.2/32';
    final mtu = int.tryParse(q['mtu'] ?? '');
    final psk = q['presharedkey'] ?? q['preshared_key'] ?? q['psk'];
    final keepAlive = int.tryParse(
      q['keepalive'] ??
          q['persistentkeepalive'] ??
          q['persistent_keepalive'] ??
          '',
    );
    return Profile(
      id: id,
      name: _name(uri, 'WG $host'),
      protocol: ProxyProtocol.wireguard,
      server: host,
      serverPort: port,
      outbound: {
        'type': 'wireguard',
        'server': host,
        'server_port': port,
        'private_key': privateKey,
        'peer_public_key': publicKey,
        'local_address': address
            .split(',')
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toList(),
        if (mtu != null && mtu > 0) 'mtu': mtu,
        if (psk != null && psk.isNotEmpty) 'pre_shared_key': psk,
        if (keepAlive != null && keepAlive > 0)
          'persistent_keepalive_interval': keepAlive,
      },
      rawUri: raw,
    );
  }

  /// lucx-ui / mieru `mierus://user:pass@host?port=20100&protocol=TCP&...`
  static Profile? _mieru(Uri uri, {required String id, required String raw}) {
    final userInfo = uri.userInfo;
    final colon = userInfo.indexOf(':');
    final username = colon < 0
        ? userInfo
        : Uri.decodeComponent(userInfo.substring(0, colon));
    final password = colon < 0
        ? ''
        : Uri.decodeComponent(userInfo.substring(colon + 1));
    final host = uri.host;
    if (username.isEmpty || password.isEmpty || host.isEmpty) return null;
    final qAll = uri.queryParametersAll;
    final ports = qAll['port'] ?? [];
    final protocols = qAll['protocol'] ?? [];
    final firstPort = ports.isNotEmpty
        ? ports.first
        : (uri.hasPort ? '${uri.port}' : '20100');
    final portNum = int.tryParse(firstPort.split('-').first) ?? 20100;
    final transport = (protocols.isNotEmpty ? protocols.first : 'TCP')
        .toUpperCase();
    final q = _queryOf(raw);
    final mtu = int.tryParse(q['mtu'] ?? '');
    final mux = q['multiplexing'];
    final handshake = q['handshake-mode'] ?? q['handshake_mode'];
    return Profile(
      id: id,
      name: _name(uri, 'Mieru $host'),
      protocol: ProxyProtocol.mieru,
      server: host,
      serverPort: portNum,
      outbound: {
        'type': 'mieru',
        'server': host,
        'server_port': portNum,
        'username': username,
        'password': password,
        'transport': transport == 'UDP' ? 'UDP' : 'TCP',
        if (ports.length > 1) 'server_ports': ports,
        if (mtu != null && mtu > 0) 'mtu': mtu,
        if (mux != null && mux.isNotEmpty) 'multiplexing': mux,
        if (handshake != null && handshake.isNotEmpty)
          'handshake_mode': handshake,
        if ((q['traffic-pattern'] ?? '').isNotEmpty)
          'traffic_pattern': q['traffic-pattern'],
      },
      rawUri: raw,
    );
  }

  static Profile? _telegramHttps(
    Uri uri, {
    required String id,
    required String raw,
  }) {
    final host = uri.host.toLowerCase();
    if (host != 't.me' && host != 'telegram.me') return null;
    if (uri.path != '/proxy' && uri.path != '/socks') return null;
    // Same as tg:// — not a Thujia tunnel.
    return null;
  }

  static Profile? _httpProxy(
    Uri uri, {
    required String id,
    required String raw,
  }) {
    final host = uri.host.trim();
    final lowerHost = host.toLowerCase();
    if (lowerHost == 't.me' || lowerHost == 'telegram.me') return null;
    if (host.isEmpty || uri.port < 1 || uri.port > 65535) {
      return null;
    }
    if (uri.path.isNotEmpty && uri.path != '/') return null;
    final credentials = _userInfoParts(uri.userInfo);
    final username = credentials.isEmpty
        ? ''
        : Uri.decodeComponent(credentials.first);
    final password = credentials.length < 2
        ? ''
        : Uri.decodeComponent(credentials.sublist(1).join(':'));
    if (uri.userInfo.isNotEmpty && (username.isEmpty || password.isEmpty)) {
      return null;
    }
    if (uri.userInfo.isEmpty && uri.queryParameters['proxy'] != '1') {
      return null;
    }
    final tls = uri.scheme.toLowerCase() == 'https';
    final q = _queryOf(raw);
    return Profile(
      id: id,
      name: _name(uri, 'HTTP CONNECT $host'),
      protocol: ProxyProtocol.httpProxy,
      server: host,
      serverPort: uri.port,
      outbound: {
        'type': 'http',
        'server': host,
        'server_port': uri.port,
        if (username.isNotEmpty) 'username': username,
        if (password.isNotEmpty) 'password': password,
        if (tls)
          'tls': {
            'enabled': true,
            'server_name': q['sni']?.trim().isNotEmpty == true
                ? q['sni']
                : host,
            if (q['insecure'] == '1' || q['allowInsecure'] == '1')
              'insecure': true,
          },
      },
      rawUri: raw,
    );
  }

  /// lucx-ui / 3x-ui `amneziawg://` share links → native AWG conf for `:awg`.
  static Profile? _amneziaWg(
    Uri uri, {
    required String id,
    required String raw,
  }) {
    final privateKey = Uri.decodeComponent(uri.userInfo);
    final host = uri.host;
    final port = uri.hasPort ? uri.port : 51820;
    if (privateKey.isEmpty || host.isEmpty) return null;
    final q = {
      for (final e in _queryOf(raw).entries) e.key.toLowerCase(): e.value,
    };
    final publicKey = q['publickey'] ?? q['peer_public_key'] ?? '';
    if (publicKey.isEmpty) return null;

    final address = (q['address'] ?? '10.8.0.2/32').trim();
    final dns = (q['dns'] ?? '').trim().replaceAll('+', ' ');
    final mtu = (q['mtu'] ?? '').trim();
    final allowed = (q['allowedips'] ?? q['allowed_ips'] ?? '0.0.0.0/0, ::/0')
        .trim()
        .replaceAll('+', ' ');
    final psk = (q['presharedkey'] ?? q['psk'] ?? '').trim();
    final keepalive = (q['persistentkeepalive'] ?? q['keepalive'] ?? '').trim();

    final buf = StringBuffer()
      ..writeln('[Interface]')
      ..writeln('PrivateKey = $privateKey')
      ..writeln('Address = $address');
    if (dns.isNotEmpty) buf.writeln('DNS = $dns');
    if (dns.isEmpty) buf.writeln('DNS = ${AwgConfigBuilder.defaultDns}');
    if (mtu.isNotEmpty) buf.writeln('MTU = $mtu');
    for (final k in const [
      'jc',
      'jmin',
      'jmax',
      's1',
      's2',
      's3',
      's4',
      'h1',
      'h2',
      'h3',
      'h4',
      'i1',
      'i2',
      'i3',
      'i4',
      'i5',
      'j1',
      'j2',
      'j3',
      'itime',
    ]) {
      // lucx-ui puts spaces in I1..I5 as `+` in the query. Keys are
      // percent-decoded with `+` preserved (base64 needs it), so normalize
      // just the AWG junk/config fields here.
      final v = (q[k] ?? '').trim().replaceAll('+', ' ');
      if (v.isEmpty) continue;
      buf.writeln('${_awgConfKey(k)} = $v');
    }
    buf
      ..writeln()
      ..writeln('[Peer]')
      ..writeln('PublicKey = $publicKey');
    if (psk.isNotEmpty) buf.writeln('PresharedKey = $psk');
    buf
      ..writeln('AllowedIPs = $allowed')
      ..writeln('Endpoint = $host:$port');
    if (keepalive.isNotEmpty) {
      buf.writeln('PersistentKeepalive = $keepalive');
    }

    return Profile(
      id: id,
      name: _name(uri, 'AWG $host'),
      protocol: ProxyProtocol.awg,
      server: host,
      serverPort: port,
      outbound: {
        'type': 'awg',
        'server': host,
        'server_port': port,
        'awg_conf': buf.toString(),
      },
      rawUri: raw,
    );
  }

  static String _awgConfKey(String lower) {
    if (lower.isEmpty) return lower;
    return '${lower[0].toUpperCase()}${lower.substring(1)}';
  }

  static Map<String, dynamic>? _transport(String type, Map<String, String> q) {
    switch (type) {
      case 'ws':
        return _wsTransport(q);
      case 'grpc':
        final service =
            (q['serviceName'] ??
                    q['servicename'] ??
                    q['service'] ??
                    q['path'] ??
                    '')
                .trim();
        return {
          'type': 'grpc',
          if (service.isNotEmpty) 'service_name': service,
        };
      case 'http':
      case 'h2':
        return {
          'type': 'http',
          if ((q['path'] ?? '').isNotEmpty) 'path': q['path'],
          if ((q['host'] ?? '').isNotEmpty) 'host': [q['host']],
        };
      case 'httpupgrade':
      case 'http_upgrade':
        return {
          'type': 'httpupgrade',
          if ((q['host'] ?? '').isNotEmpty) 'host': q['host'],
          if ((q['path'] ?? '').isNotEmpty) 'path': q['path'],
        };
      case 'xhttp':
      case 'splithttp':
      case 'split-http':
        // Xray XHTTP / SplitHTTP — requires sing-box build with xhttp support.
        return {
          'type': 'xhttp',
          if ((q['host'] ?? '').isNotEmpty) 'host': q['host'],
          'path': (q['path'] ?? '/').isEmpty ? '/' : (q['path'] ?? '/'),
          if ((q['mode'] ?? q['xhttpMode'] ?? '').isNotEmpty)
            'mode': q['mode'] ?? q['xhttpMode'],
          if ((q['extra'] ?? '').isNotEmpty) ..._xhttpExtra(q['extra']!),
        };
      case 'quic':
        return {'type': 'quic'};
      default:
        return null;
    }
  }

  /// Fresh outbound from the original share link when the cached profile
  /// dropped TLS/REALITY (common for older VLESS TCP imports).
  ///
  /// Only reuse [rawUri] when it is the **same** node. A stale grpc/REALITY
  /// link on a TCP profile would connect to the wrong port (Cursor then dies
  /// with `REALITY: processed invalid connection`).
  static Map<String, dynamic> effectiveOutbound(Profile profile) {
    final raw = profile.rawUri?.trim() ?? '';
    if (raw.contains('://')) {
      final parsed = parseShareLink(raw, id: profile.id);
      if (parsed != null &&
          parsed.protocol == profile.protocol &&
          _sameShareEndpoint(parsed, profile)) {
        return Map<String, dynamic>.from(parsed.outbound);
      }
    }
    return Map<String, dynamic>.from(profile.outbound);
  }

  static bool _sameShareEndpoint(Profile parsed, Profile listed) {
    final a = parsed.server.trim().toLowerCase();
    final b = listed.server.trim().toLowerCase();
    if (a.isEmpty || b.isEmpty || a != b) return false;
    return parsed.serverPort == listed.serverPort;
  }

  /// gRPC needs ALPN h2 for plain TLS and REALITY.
  /// Never invent TLS when the share link omitted it (`security=none` / empty
  /// VMess tls). lucx-ui gRPC is often h2c; invented SNI=host → preface EOF.
  static void _ensureTransportTls(
    Map<String, dynamic> outbound,
    Map<String, dynamic> transport,
  ) {
    final t = '${transport['type']}';
    if (!_transportNeedsTls(t)) return;
    final server = '${outbound['server'] ?? ''}';
    // WebSocket / HTTP-upgrade must negotiate HTTP/1.1.
    final alpn = switch (t) {
      'grpc' => <String>['h2'],
      'ws' || 'httpupgrade' => <String>['http/1.1'],
      _ => <String>['h2', 'http/1.1'],
    };
    final tlsRaw = outbound['tls'];
    if (tlsRaw is! Map) return;
    final tls = Map<String, dynamic>.from(tlsRaw);
    outbound['tls'] = tls;
    if (tls['enabled'] == false) return;
    tls.putIfAbsent('enabled', () => true);
    if (t == 'grpc') {
      tls['alpn'] = <String>['h2'];
    } else if (!_isReality(tls)) {
      tls.putIfAbsent('alpn', () => alpn);
    }
    if (_nonEmpty(tls['server_name']) == null && server.isNotEmpty) {
      tls['server_name'] = server;
    }
  }

  static bool _transportNeedsTls(String type) {
    final t = type.toLowerCase();
    return t == 'grpc' ||
        t == 'xhttp' ||
        t == 'ws' ||
        t == 'httpupgrade' ||
        t == 'http' ||
        t == 'h2';
  }

  static String? _nonEmpty(dynamic v) {
    if (v == null) return null;
    final s = '$v'.trim();
    return s.isEmpty ? null : s;
  }

  /// v2rayNG-style query split. Dart `Uri.queryParameters` can drop
  /// `sid`/`sni`/`type` after a huge lucx-ui `pqv=` blob.
  static Map<String, String> _queryOf(String raw) {
    final noFrag = raw.split('#').first;
    final qIdx = noFrag.indexOf('?');
    if (qIdx < 0 || qIdx >= noFrag.length - 1) return const {};
    final out = <String, String>{};
    for (final part in noFrag.substring(qIdx + 1).split('&')) {
      if (part.isEmpty) continue;
      final eq = part.indexOf('=');
      final rawKey = eq < 0 ? part : part.substring(0, eq);
      final rawVal = eq < 0 ? '' : part.substring(eq + 1);
      // Percent-decode only: `+` stays `+` (WireGuard/AWG keys, base64
      // passwords). Share links encode spaces as %20.
      String decode(String s) => _pctDecode(s);

      final key = decode(rawKey);
      if (key.isEmpty) continue;
      out[key] = decode(rawVal);
    }
    return out;
  }

  static bool _isReality(Map tls) {
    final reality = tls['reality'];
    return reality is Map && reality['enabled'] == true;
  }

  /// Standard or URL-safe base64, padded or not. Null when [s] is not
  /// base64 of valid UTF-8.
  static String? _tryBase64(String s) {
    var b64 = s.trim().replaceAll('-', '+').replaceAll('_', '/');
    if (b64.isEmpty || !RegExp(r'^[A-Za-z0-9+/]+=*$').hasMatch(b64)) {
      return null;
    }
    b64 = b64.replaceAll('=', '');
    final pad = b64.length % 4;
    if (pad == 1) return null;
    if (pad != 0) b64 = b64.padRight(b64.length + (4 - pad), '=');
    try {
      return utf8.decode(base64.decode(b64));
    } catch (_) {
      return null;
    }
  }

  /// `user:pass` userinfo, or v2rayN's base64(`user:pass`). Parts stay
  /// percent-encoded (callers decode each part).
  static List<String> _userInfoParts(String userInfo) {
    if (userInfo.isNotEmpty && !userInfo.contains(':')) {
      final decoded = _tryBase64(_pctDecode(userInfo));
      if (decoded != null && decoded.contains(':')) {
        final i = decoded.indexOf(':');
        return [
          Uri.encodeComponent(decoded.substring(0, i)),
          Uri.encodeComponent(decoded.substring(i + 1)),
        ];
      }
    }
    return userInfo.split(':');
  }

  /// Percent-decoding that never throws on a stray `%` and keeps `+`.
  static String _pctDecode(String s) {
    if (!s.contains('%')) return s;
    try {
      return Uri.decodeComponent(s);
    } catch (_) {
      final bytes = <int>[];
      for (var i = 0; i < s.length; i++) {
        final c = s.codeUnitAt(i);
        if (c == 0x25 && i + 2 < s.length) {
          final v = int.tryParse(s.substring(i + 1, i + 3), radix: 16);
          if (v != null) {
            bytes.add(v);
            i += 2;
            continue;
          }
        }
        bytes.addAll(utf8.encode(String.fromCharCode(c)));
      }
      return utf8.decode(bytes, allowMalformed: true);
    }
  }

  /// `type=ws`: Host header, and v2rayN early data (`path=/ws?ed=2048`).
  static Map<String, dynamic> _wsTransport(Map<String, String> q) {
    var path = q['path'] ?? '';
    int? early;
    final m = RegExp(r'[?&]ed=(\d+)').firstMatch(path);
    if (m != null) {
      early = int.tryParse(m[1]!);
      path = path
          .replaceFirstMapped(RegExp(r'([?&])ed=\d+&?'), (m) => m[1]!)
          .replaceFirst(RegExp(r'[?&]$'), '');
    }
    return {
      'type': 'ws',
      if (path.isNotEmpty) 'path': path,
      if ((q['host'] ?? '').isNotEmpty) 'headers': {'Host': q['host']},
      if (early != null && early > 0) ...{
        'max_early_data': early,
        'early_data_header_name': 'Sec-WebSocket-Protocol',
      },
    };
  }

  /// Xray share links stuff the whole `xhttpSettings` JSON into `extra=`
  /// (already percent-decoded by [_queryOf]). mode/host/path/headers are
  /// lifted; the full object is kept under `extra` for the Xray builder and
  /// the sing-box XHTTP mapper (padding, xmux, downloadSettings...).
  static Map<String, dynamic> _xhttpExtra(String raw) {
    Object? json;
    for (final candidate in [raw, _pctDecode(raw)]) {
      try {
        json = jsonDecode(candidate);
        break;
      } catch (_) {}
    }
    if (json is! Map) return const {};
    final map = Map<String, dynamic>.from(json);
    final out = <String, dynamic>{};
    if (map['mode'] != null) out['mode'] = map['mode'];
    if (map['host'] != null) out['host'] = map['host'];
    if (map['path'] != null) out['path'] = map['path'];
    if (map['headers'] is Map) {
      out['headers'] = Map<String, dynamic>.from(map['headers'] as Map);
    }
    final rest = Map<String, dynamic>.from(map)
      ..remove('mode')
      ..remove('host')
      ..remove('path')
      ..remove('headers');
    if (rest.isNotEmpty) out['extra'] = rest;
    return out;
  }
}
