/// Whitelist emitter for sing-box 1.14 outbounds.
///
/// Profiles store a "sing-box-shaped" outbound that also carries Xray-only
/// keys (`encryption`, `pqv`, `spider_x`, `finalmask`, VMess `path`/`host`,
/// raw XHTTP `extra`, ...). sing-box rejects every unknown JSON field
/// (`json: unknown field "spider_x"`), so instead of deleting known-bad keys
/// this module copies only the fields sing-box declares for each type
/// (option/*.go in sing-box v1.14.4) and normalises their value types.
library;

/// Raised when a profile needs a feature sing-box cannot speak (the caller
/// should route it to Xray/mihomo or show the message).
class SingboxUnsupported implements Exception {
  SingboxUnsupported(this.message);
  final String message;
  @override
  String toString() => message;
}

class SingboxOutbound {
  SingboxOutbound._();

  static const _dialerKeys = {
    'detour',
    'bind_interface',
    'inet4_bind_address',
    'inet6_bind_address',
    'bind_address_no_port',
    'routing_mark',
    'reuse_addr',
    'netns',
    'connect_timeout',
    'tcp_fast_open',
    'tcp_multi_path',
    'disable_tcp_keep_alive',
    'tcp_keep_alive',
    'tcp_keep_alive_interval',
    'udp_fragment',
    'domain_resolver',
    'network_strategy',
    'network_type',
    'fallback_network_type',
    'fallback_delay',
  };

  static const _durationKeys = {
    'connect_timeout',
    'tcp_keep_alive',
    'tcp_keep_alive_interval',
    'fallback_delay',
    'hop_interval',
    'hop_interval_max',
    'heartbeat',
    'idle_session_check_interval',
    'idle_session_timeout',
    'idle_timeout',
    'ping_timeout',
    'keep_alive_period',
    'handshake_timeout',
    'fragment_fallback_delay',
  };

  static const _quicOptionKeys = {
    'idle_timeout',
    'keep_alive_period',
    'stream_receive_window',
    'connection_receive_window',
    'max_concurrent_streams',
    'initial_packet_size',
    'disable_path_mtu_discovery',
  };

  static const _typeKeys = <String, Set<String>>{
    'vless': {
      'uuid', 'flow', 'network', 'tls', 'multiplex', 'transport', //
      'packet_encoding',
    },
    'vmess': {
      'uuid', 'security', 'alter_id', 'global_padding', //
      'authenticated_length', 'network', 'tls', 'packet_encoding',
      'multiplex', 'transport',
    },
    'trojan': {'password', 'network', 'tls', 'multiplex', 'transport'},
    'shadowsocks': {
      'method', 'password', 'plugin', 'plugin_opts', 'network', //
      'udp_over_tcp', 'multiplex',
    },
    'socks': {'version', 'username', 'password', 'network', 'udp_over_tcp'},
    'http': {'username', 'password', 'tls', 'path', 'headers'},
    'hysteria2': {
      'server_ports', 'hop_interval', 'hop_interval_max', 'up_mbps', //
      'down_mbps', 'obfs', 'password', 'network', 'tls', 'bbr_profile',
      'brutal_debug', 'disable_chrome_parrot', ..._quicOptionKeys,
    },
    'tuic': {
      'uuid', 'password', 'congestion_control', 'udp_relay_mode', //
      'udp_over_stream', 'zero_rtt_handshake', 'heartbeat', 'network', 'tls',
      ..._quicOptionKeys,
    },
    'anytls': {
      'tls', 'password', 'idle_session_check_interval', //
      'idle_session_timeout', 'min_idle_session',
    },
    'naive': {
      'username', 'password', 'insecure_concurrency', 'extra_headers', //
      'stream_receive_window', 'udp_over_tcp', 'quic',
      'quic_congestion_control', 'quic_session_receive_window', 'tls',
    },
    'direct': <String>{},
    'block': <String>{},
  };

  static const _utlsFingerprints = {
    'chrome_psk',
    'chrome_psk_shuffle',
    'chrome_padding_psk_shuffle',
    'chrome_pq',
    'chrome_pq_psk',
    'chrome',
    'firefox',
    'edge',
    'safari',
    '360',
    'qq',
    'ios',
    'android',
    'random',
    'randomized',
  };

  static const _vmessSecurity = {
    'auto',
    'none',
    'zero',
    'aes-128-cfb',
    'aes-128-gcm',
    'chacha20-poly1305',
  };

  static const _ssMethods = {
    'none',
    'aes-128-gcm',
    'aes-192-gcm',
    'aes-256-gcm',
    'chacha20-ietf-poly1305',
    'xchacha20-ietf-poly1305',
    '2022-blake3-aes-128-gcm',
    '2022-blake3-aes-256-gcm',
    '2022-blake3-chacha20-poly1305',
    'aes-128-ctr',
    'aes-192-ctr',
    'aes-256-ctr',
    'aes-128-cfb',
    'aes-192-cfb',
    'aes-256-cfb',
    'rc4-md5',
    'chacha20-ietf',
    'xchacha20',
  };

  /// Returns a new outbound containing only fields sing-box 1.14 accepts.
  /// Throws [SingboxUnsupported] for profiles sing-box cannot carry.
  static Map<String, dynamic> sanitize(Map<String, dynamic> input) {
    final type = '${input['type'] ?? ''}'.trim().toLowerCase();
    final allowed = _typeKeys[type];
    if (allowed == null) {
      throw SingboxUnsupported('sing-box has no "$type" outbound');
    }
    final out = <String, dynamic>{'type': type};
    final tag = '${input['tag'] ?? ''}'.trim();
    if (tag.isNotEmpty) out['tag'] = tag;
    if (type == 'direct' || type == 'block') return out;

    final server = _host('${input['server'] ?? ''}');
    if (server.isEmpty) throw SingboxUnsupported('outbound has no server');
    out['server'] = server;
    final port = _int(input['server_port']);
    if (port != null) {
      if (port < 1 || port > 65535) {
        throw SingboxUnsupported('invalid server port $port');
      }
      out['server_port'] = port;
    }

    for (final key in input.keys) {
      if (key == 'type' || key == 'tag' || key == 'server') continue;
      if (key == 'server_port') continue;
      if (!allowed.contains(key) && !_dialerKeys.contains(key)) continue;
      final value = input[key];
      if (value == null) continue;
      final cleaned = _field(type, key, value, input);
      if (cleaned != null) out[key] = cleaned;
    }

    _typeRules(type, out, input);
    return out;
  }

  static dynamic _field(
    String type,
    String key,
    dynamic value,
    Map<String, dynamic> input,
  ) {
    if (_durationKeys.contains(key)) return _duration(value);
    switch (key) {
      case 'tls':
        return value is Map ? _tls(type, Map<String, dynamic>.from(value)) : null;
      case 'transport':
        return value is Map ? _transport(Map<String, dynamic>.from(value)) : null;
      case 'multiplex':
        return value is Map ? _multiplex(Map<String, dynamic>.from(value)) : null;
      case 'udp_over_tcp':
        return _uot(value);
      case 'obfs':
        return value is Map ? _hy2Obfs(Map<String, dynamic>.from(value)) : null;
      case 'network':
        return _network(value);
      case 'headers':
      case 'extra_headers':
        return _headers(value);
      case 'server_ports':
        return _portRanges(value);
      case 'alter_id':
      case 'up_mbps':
      case 'down_mbps':
      case 'min_idle_session':
      case 'insecure_concurrency':
      case 'max_concurrent_streams':
      case 'initial_packet_size':
        return _int(value);
      case 'tcp_fast_open':
      case 'tcp_multi_path':
      case 'disable_tcp_keep_alive':
      case 'reuse_addr':
      case 'bind_address_no_port':
      case 'global_padding':
      case 'authenticated_length':
      case 'udp_over_stream':
      case 'zero_rtt_handshake':
      case 'quic':
      case 'brutal_debug':
      case 'disable_chrome_parrot':
      case 'disable_path_mtu_discovery':
      case 'udp_fragment':
        return _bool(value);
      case 'domain_resolver':
        if (value is String) return value.trim().isEmpty ? null : value.trim();
        return value is Map ? Map<String, dynamic>.from(value) : null;
      default:
        if (value is String) return value;
        if (value is num || value is bool) return value;
        if (value is List) return List<dynamic>.from(value);
        if (value is Map) return Map<String, dynamic>.from(value);
        return '$value';
    }
  }

  static void _typeRules(
    String type,
    Map<String, dynamic> out,
    Map<String, dynamic> input,
  ) {
    switch (type) {
      case 'vless':
        final enc = '${input['encryption'] ?? 'none'}'.trim().toLowerCase();
        // `pqv` (REALITY mldsa65Verify) is optional extra verification
        // sing-box lacks; the handshake works without it.
        if (enc.isNotEmpty && enc != 'none') {
          throw SingboxUnsupported(
            'VLESS Encryption (encryption=$enc) needs the Xray core',
          );
        }
        final flow = '${out['flow'] ?? ''}'.trim().toLowerCase();
        if (flow.isEmpty) {
          out.remove('flow');
        } else if (flow.startsWith('xtls-rprx-vision')) {
          // sing-box knows only plain vision; "-udp443" is an Xray variant.
          out['flow'] = 'xtls-rprx-vision';
        } else {
          throw SingboxUnsupported('VLESS flow "$flow" is not supported');
        }
        if (out['flow'] != null) out.remove('multiplex');
        _packetEncoding(out);
      case 'vmess':
        final sec = '${out['security'] ?? ''}'.trim().toLowerCase();
        out['security'] = _vmessSecurity.contains(sec) ? sec : 'auto';
        _packetEncoding(out);
      case 'shadowsocks':
        final method = '${out['method'] ?? ''}'.trim().toLowerCase();
        if (!_ssMethods.contains(method)) {
          throw SingboxUnsupported('Shadowsocks method "$method"');
        }
        out['method'] = method;
        final plugin = '${out['plugin'] ?? ''}'.trim().toLowerCase();
        if (plugin.isEmpty) {
          out.remove('plugin');
          out.remove('plugin_opts');
        } else if (plugin == 'obfs-local' ||
            plugin == 'simple-obfs' ||
            plugin == 'obfs') {
          out['plugin'] = 'obfs-local';
        } else if (plugin == 'v2ray-plugin') {
          out['plugin'] = 'v2ray-plugin';
        } else {
          throw SingboxUnsupported('Shadowsocks plugin "$plugin"');
        }
      case 'socks':
        final v = '${out['version'] ?? '5'}'.trim();
        out['version'] = (v == '4' || v == '4a') ? v : '5';
      case 'hysteria2':
        final profile = '${out['bbr_profile'] ?? ''}'.trim().toLowerCase();
        if (profile == 'standard' ||
            profile == 'conservative' ||
            profile == 'aggressive') {
          out['bbr_profile'] = profile;
        } else {
          out.remove('bbr_profile');
        }
        if (out['disable_chrome_parrot'] != true) {
          out.remove('disable_chrome_parrot');
        }
        final ports = out['server_ports'];
        if (ports is List && ports.isEmpty) out.remove('server_ports');
        if (out['server_ports'] == null) {
          out.remove('hop_interval');
          out.remove('hop_interval_max');
        }
        _requireTls(out);
      case 'tuic':
        final cc = '${out['congestion_control'] ?? ''}'.trim().toLowerCase();
        if (cc == 'cubic' || cc == 'new_reno' || cc == 'bbr') {
          out['congestion_control'] = cc;
        } else {
          out.remove('congestion_control');
        }
        final relay = '${out['udp_relay_mode'] ?? ''}'.trim().toLowerCase();
        if (relay == 'native' || relay == 'quic') {
          out['udp_relay_mode'] = relay;
        } else {
          out.remove('udp_relay_mode');
        }
        _requireTls(out);
      case 'anytls':
      case 'naive':
        _requireTls(out);
        if (type == 'naive') {
          final cc = '${out['quic_congestion_control'] ?? ''}'.toLowerCase();
          if (!{'bbr', 'bbr2', 'cubic', 'reno'}.contains(cc)) {
            out.remove('quic_congestion_control');
          }
        }
      default:
        break;
    }
  }

  static void _packetEncoding(Map<String, dynamic> out) {
    final pe = '${out['packet_encoding'] ?? ''}'.trim().toLowerCase();
    if (pe == 'xudp' || pe == 'packetaddr') {
      out['packet_encoding'] = pe;
    } else {
      out.remove('packet_encoding');
    }
  }

  static void _requireTls(Map<String, dynamic> out) {
    final tls = out['tls'];
    if (tls is Map && tls['enabled'] == true) return;
    final server = '${out['server'] ?? ''}';
    out['tls'] = {
      'enabled': true,
      if (server.isNotEmpty && !_isIp(server)) 'server_name': server,
    };
  }

  // ---------------------------------------------------------------- TLS

  static Map<String, dynamic>? _tls(String type, Map<String, dynamic> t) {
    if (_bool(t['enabled']) != true) return null;
    final quic = type == 'hysteria2' || type == 'tuic';
    final naive = type == 'naive';
    final out = <String, dynamic>{'enabled': true};

    final sni = '${t['server_name'] ?? ''}'.trim();
    if (sni.isNotEmpty) out['server_name'] = sni;
    if (_bool(t['disable_sni']) == true && !naive) out['disable_sni'] = true;
    if (_bool(t['insecure']) == true && !naive) out['insecure'] = true;

    if (!naive) {
      final alpn = _stringList(t['alpn']);
      if (alpn.isNotEmpty) out['alpn'] = alpn;
      for (final k in const ['min_version', 'max_version']) {
        final v = '${t[k] ?? ''}'.trim();
        if (const {'1.0', '1.1', '1.2', '1.3'}.contains(v)) out[k] = v;
      }
      final suites = _stringList(t['cipher_suites']);
      if (suites.isNotEmpty) out['cipher_suites'] = suites;
    }
    for (final k in const ['certificate', 'certificate_public_key_sha256']) {
      final v = _stringList(t[k]);
      if (v.isNotEmpty) out[k] = v;
    }
    final certPath = '${t['certificate_path'] ?? ''}'.trim();
    if (certPath.isNotEmpty) out['certificate_path'] = certPath;
    final hs = _duration(t['handshake_timeout']);
    if (hs != null) out['handshake_timeout'] = hs;

    final ech = t['ech'];
    if (ech is Map && _bool(ech['enabled']) == true) {
      final e = <String, dynamic>{'enabled': true};
      final cfg = _stringList(ech['config']);
      if (cfg.isNotEmpty) e['config'] = cfg;
      final path = '${ech['config_path'] ?? ''}'.trim();
      if (path.isNotEmpty) e['config_path'] = path;
      final q = '${ech['query_server_name'] ?? ''}'.trim();
      if (q.isNotEmpty) e['query_server_name'] = q;
      out['ech'] = e;
    }

    if (quic || naive) return out; // no uTLS / REALITY / fragment on QUIC/cronet

    if (_bool(t['fragment']) == true) out['fragment'] = true;
    if (_bool(t['record_fragment']) == true) out['record_fragment'] = true;

    final reality = t['reality'];
    final realityOn = reality is Map && _bool(reality['enabled']) == true;
    final utls = t['utls'];
    var fp = '';
    if (utls is Map && _bool(utls['enabled']) != false) {
      fp = '${utls['fingerprint'] ?? ''}'.trim().toLowerCase();
    }
    if (fp.isNotEmpty || realityOn) {
      // Android 11 ClientHello has no TLS 1.3 → REALITY always fails.
      if (!_utlsFingerprints.contains(fp) || (realityOn && fp == 'android')) {
        fp = 'chrome';
      }
      out['utls'] = {'enabled': true, 'fingerprint': fp};
    }
    if (realityOn) {
      final pbk = '${reality['public_key'] ?? ''}'.trim();
      if (pbk.isEmpty) throw SingboxUnsupported('REALITY public key is empty');
      out['reality'] = {
        'enabled': true,
        'public_key': pbk,
        if ('${reality['short_id'] ?? ''}'.trim().isNotEmpty)
          'short_id': '${reality['short_id']}'.trim(),
      };
    }
    return out;
  }

  // ---------------------------------------------------------- transport

  static Map<String, dynamic>? _transport(Map<String, dynamic> t) {
    var type = '${t['type'] ?? ''}'.trim().toLowerCase();
    switch (type) {
      case '':
      case 'tcp':
      case 'raw':
      case 'none':
        return null;
      case 'h2':
        type = 'http';
      case 'splithttp':
      case 'split-http':
        type = 'xhttp';
      case 'http_upgrade':
        type = 'httpupgrade';
      case 'kcp':
      case 'mkcp':
        throw SingboxUnsupported('mKCP transport is not supported by sing-box');
    }
    final out = <String, dynamic>{'type': type};
    final path = '${t['path'] ?? ''}'.trim();
    final headers = _headers(t['headers']);
    switch (type) {
      case 'http':
        final hosts = _stringList(t['host']);
        if (hosts.isNotEmpty) out['host'] = hosts;
        if (path.isNotEmpty) out['path'] = path;
        final method = '${t['method'] ?? ''}'.trim();
        if (method.isNotEmpty) out['method'] = method;
        if (headers != null) out['headers'] = headers;
        _copyDurations(t, out, const ['idle_timeout', 'ping_timeout']);
      case 'ws':
        if (path.isNotEmpty) out['path'] = path;
        final wsHeaders = headers ?? <String, dynamic>{};
        final host = '${t['host'] ?? ''}'.trim();
        if (host.isNotEmpty && !_hasHeader(wsHeaders, 'host')) {
          wsHeaders['Host'] = host;
        }
        if (wsHeaders.isNotEmpty) out['headers'] = wsHeaders;
        final early = _int(t['max_early_data']);
        if (early != null && early > 0) out['max_early_data'] = early;
        final earlyHeader = '${t['early_data_header_name'] ?? ''}'.trim();
        if (earlyHeader.isNotEmpty) out['early_data_header_name'] = earlyHeader;
      case 'quic':
        break;
      case 'grpc':
        final service = '${t['service_name'] ?? ''}'.trim();
        if (service.isNotEmpty) out['service_name'] = service;
        _copyDurations(t, out, const ['idle_timeout', 'ping_timeout']);
        if (_bool(t['permit_without_stream']) == true) {
          out['permit_without_stream'] = true;
        }
      case 'httpupgrade':
        final hosts = _stringList(t['host']);
        if (hosts.isNotEmpty) out['host'] = hosts.first;
        if (path.isNotEmpty) out['path'] = path;
        if (headers != null) out['headers'] = headers;
      case 'xhttp':
        _xhttp(t, out);
      default:
        throw SingboxUnsupported('transport "$type" is not supported');
    }
    return out;
  }

  static bool _hasHeader(Map<String, dynamic> headers, String name) =>
      headers.keys.any((k) => k.toLowerCase() == name);

  static void _copyDurations(
    Map<String, dynamic> from,
    Map<String, dynamic> to,
    List<String> keys,
  ) {
    for (final k in keys) {
      final d = _duration(from[k]);
      if (d != null) to[k] = d;
    }
  }

  /// XHTTP: snake_case keys from the share link plus the raw Xray `extra`
  /// object (camelCase) under `extra`.
  static void _xhttp(Map<String, dynamic> t, Map<String, dynamic> out) {
    final extra = t['extra'] is Map
        ? Map<String, dynamic>.from(t['extra'] as Map)
        : const <String, dynamic>{};
    String str(String snake, [String? camel]) {
      final v = t[snake] ?? (camel == null ? null : extra[camel]);
      return v == null ? '' : '$v'.trim();
    }

    final host = str('host', 'host');
    if (host.isNotEmpty) out['host'] = host;
    final path = str('path', 'path');
    out['path'] = path.isEmpty ? '/' : path;
    final mode = str('mode', 'mode');
    if (mode.isNotEmpty) out['mode'] = mode;
    final headers = _headers(t['headers']) ?? _headers(extra['headers']);
    if (headers != null) out['headers'] = headers;

    const strings = {
      'x_padding_key': 'xPaddingKey',
      'x_padding_header': 'xPaddingHeader',
      'x_padding_placement': 'xPaddingPlacement',
      'x_padding_method': 'xPaddingMethod',
      'uplink_http_method': 'uplinkHTTPMethod',
      'session_id_placement': 'sessionPlacement',
      'session_id_key': 'sessionKey',
      'session_id_table': 'sessionIdTable',
      'seq_placement': 'seqPlacement',
      'seq_key': 'seqKey',
      'uplink_data_placement': 'uplinkDataPlacement',
      'uplink_data_key': 'uplinkDataKey',
    };
    strings.forEach((snake, camel) {
      final v = str(snake, camel);
      if (v.isNotEmpty) out[snake] = v;
    });
    const ranges = {
      'x_padding_bytes': 'xPaddingBytes',
      'session_id_length': 'sessionIdLength',
      'uplink_chunk_size': 'uplinkChunkSize',
      'sc_max_each_post_bytes': 'scMaxEachPostBytes',
      'sc_min_posts_interval_ms': 'scMinPostsIntervalMs',
      'sc_stream_up_server_secs': 'scStreamUpServerSecs',
    };
    ranges.forEach((snake, camel) {
      final r = _range(t[snake] ?? extra[camel]);
      if (r != null) out[snake] = r;
    });
    const bools = {
      'x_padding_obfs_mode': 'xPaddingObfsMode',
      'no_grpc_header': 'noGRPCHeader',
      'no_sse_header': 'noSSEHeader',
    };
    bools.forEach((snake, camel) {
      if (_bool(t[snake] ?? extra[camel]) == true) out[snake] = true;
    });
    final buffered = _int(t['sc_max_buffered_posts'] ?? extra['scMaxBufferedPosts']);
    if (buffered != null && buffered > 0) out['sc_max_buffered_posts'] = buffered;

    final xmuxRaw = t['xmux'] ?? extra['xmux'];
    if (xmuxRaw is Map) {
      final x = Map<String, dynamic>.from(xmuxRaw);
      final xmux = <String, dynamic>{};
      const xr = {
        'max_concurrency': 'maxConcurrency',
        'max_connections': 'maxConnections',
        'c_max_reuse_times': 'cMaxReuseTimes',
        'h_max_request_times': 'hMaxRequestTimes',
        'h_max_reusable_secs': 'hMaxReusableSecs',
      };
      xr.forEach((snake, camel) {
        final r = _range(x[snake] ?? x[camel]);
        if (r != null) xmux[snake] = r;
      });
      final ka = _int(x['h_keep_alive_period'] ?? x['hKeepAlivePeriod']);
      if (ka != null && ka != 0) xmux['h_keep_alive_period'] = ka;
      // max_connections and max_concurrency are mutually exclusive.
      if (xmux.containsKey('max_connections')) xmux.remove('max_concurrency');
      if (xmux.isNotEmpty) out['xmux'] = xmux;
    }

    final dl = t['download_settings'] ?? extra['downloadSettings'];
    if (dl is Map) {
      final d = _xhttpDownload(Map<String, dynamic>.from(dl));
      if (d != null) out['download_settings'] = d;
    }
  }

  /// Xray `downloadSettings` (address/port/security/tlsSettings/
  /// realitySettings/xhttpSettings) or an already snake_case object.
  static Map<String, dynamic>? _xhttpDownload(Map<String, dynamic> d) {
    final server = _host('${d['server'] ?? d['address'] ?? ''}');
    if (server.isEmpty) return null;
    final out = <String, dynamic>{'server': server};
    final port = _int(d['server_port'] ?? d['port']);
    if (port != null) out['server_port'] = port;

    Map<String, dynamic>? tls;
    if (d['tls'] is Map) {
      tls = _tls('vless', Map<String, dynamic>.from(d['tls'] as Map));
    } else {
      final security = '${d['security'] ?? ''}'.toLowerCase();
      if (security == 'tls' || security == 'reality') {
        final ts = (security == 'reality'
                ? d['realitySettings']
                : d['tlsSettings']) ??
            const {};
        final s = ts is Map ? Map<String, dynamic>.from(ts) : <String, dynamic>{};
        tls = _tls('vless', {
          'enabled': true,
          'server_name': s['serverName'] ?? server,
          if (s['alpn'] != null) 'alpn': s['alpn'],
          if (_bool(s['allowInsecure']) == true) 'insecure': true,
          'utls': {'enabled': true, 'fingerprint': s['fingerprint'] ?? 'chrome'},
          if (security == 'reality')
            'reality': {
              'enabled': true,
              'public_key': s['publicKey'] ?? s['password'] ?? '',
              'short_id': s['shortId'] ?? '',
            },
        });
      }
    }
    if (tls != null) out['tls'] = tls;

    final inner = d['xhttpSettings'] is Map
        ? Map<String, dynamic>.from(d['xhttpSettings'] as Map)
        : d;
    final x = <String, dynamic>{};
    _xhttp({
      for (final e in inner.entries)
        if (e.key != 'download_settings' && e.key != 'downloadSettings')
          e.key: e.value,
      if (inner['extra'] is Map) 'extra': inner['extra'],
    }, x);
    x.remove('download_settings');
    out.addAll(x);
    return out;
  }

  /// Xray Int32Range: 100, "100", "100-1000" or {from,to}.
  static Map<String, int>? _range(dynamic v) {
    if (v == null) return null;
    if (v is Map) {
      final from = _int(v['from']);
      final to = _int(v['to']) ?? from;
      if (from == null) return null;
      return {'from': from, 'to': to!};
    }
    final s = '$v'.trim();
    if (s.isEmpty) return null;
    final m = RegExp(r'^(\d+)\s*-\s*(\d+)$').firstMatch(s);
    if (m != null) {
      return {'from': int.parse(m[1]!), 'to': int.parse(m[2]!)};
    }
    final n = int.tryParse(s);
    return n == null ? null : {'from': n, 'to': n};
  }

  // --------------------------------------------------------- small types

  static Map<String, dynamic>? _multiplex(Map<String, dynamic> m) {
    if (_bool(m['enabled']) != true) return null;
    final out = <String, dynamic>{'enabled': true};
    final proto = '${m['protocol'] ?? ''}'.trim().toLowerCase();
    if (proto == 'h2mux' || proto == 'smux' || proto == 'yamux') {
      out['protocol'] = proto;
    }
    for (final k in const ['max_connections', 'min_streams', 'max_streams']) {
      final v = _int(m[k]);
      if (v != null && v > 0) out[k] = v;
    }
    if (_bool(m['padding']) == true) out['padding'] = true;
    final brutal = m['brutal'];
    if (brutal is Map && _bool(brutal['enabled']) == true) {
      out['brutal'] = {
        'enabled': true,
        'up_mbps': _int(brutal['up_mbps']) ?? 0,
        'down_mbps': _int(brutal['down_mbps']) ?? 0,
      };
    }
    return out;
  }

  static dynamic _uot(dynamic v) {
    if (v is bool) return v ? true : null;
    if (v is Map) {
      if (_bool(v['enabled']) != true) return null;
      final version = _int(v['version']);
      if (version == 1) return {'enabled': true, 'version': 1};
      return true;
    }
    return _bool(v) == true ? true : null;
  }

  static Map<String, dynamic>? _hy2Obfs(Map<String, dynamic> o) {
    final type = '${o['type'] ?? ''}'.trim().toLowerCase();
    final password = '${o['password'] ?? ''}';
    if (type.isEmpty && password.isEmpty) return null;
    final out = <String, dynamic>{
      'type': type.isEmpty ? 'salamander' : type,
      if (password.isNotEmpty) 'password': password,
    };
    if (out['type'] == 'gecko') {
      final min = _int(o['min_packet_size']);
      final max = _int(o['max_packet_size']);
      if (min != null) out['min_packet_size'] = min;
      if (max != null) out['max_packet_size'] = max;
    } else if (out['type'] != 'salamander') {
      throw SingboxUnsupported('Hysteria2 obfs "${out['type']}"');
    }
    return out;
  }

  static dynamic _network(dynamic v) {
    final parts = _stringList(v)
        .map((e) => e.toLowerCase())
        .where((e) => e == 'tcp' || e == 'udp')
        .toSet()
        .toList();
    if (parts.isEmpty || parts.length == 2) return null; // both = default
    return parts.first;
  }

  static Map<String, dynamic>? _headers(dynamic v) {
    if (v is! Map || v.isEmpty) return null;
    final out = <String, dynamic>{};
    v.forEach((key, value) {
      final k = '$key'.trim();
      if (k.isEmpty || value == null) return;
      if (value is List) {
        final list = value.map((e) => '$e').where((e) => e.isNotEmpty).toList();
        if (list.isNotEmpty) out[k] = list.length == 1 ? list.first : list;
      } else {
        final s = '$value';
        if (s.isNotEmpty) out[k] = s;
      }
    });
    return out.isEmpty ? null : out;
  }

  /// Hysteria2 hopping ranges: sing-box wants "20000:30000".
  static List<String>? _portRanges(dynamic v) {
    final out = <String>[];
    for (final raw in _stringList(v)) {
      for (final part in raw.split(',')) {
        final p = part.trim();
        if (p.isEmpty) continue;
        final m = RegExp(r'^(\d+)\s*[-:]\s*(\d+)$').firstMatch(p);
        if (m != null) {
          final a = int.parse(m[1]!);
          final b = int.parse(m[2]!);
          if (a >= 1 && b <= 65535 && a <= b) out.add('$a:$b');
        } else {
          final n = int.tryParse(p);
          if (n != null && n >= 1 && n <= 65535) out.add('$n:$n');
        }
      }
    }
    return out.isEmpty ? null : out;
  }

  static List<String> _stringList(dynamic v) {
    if (v == null) return const [];
    if (v is List) {
      return [
        for (final e in v)
          if ('$e'.trim().isNotEmpty) '$e'.trim(),
      ];
    }
    return [
      for (final e in '$v'.split(','))
        if (e.trim().isNotEmpty) e.trim(),
    ];
  }

  /// sing-box durations are Go strings ("30s", "1m"). Bare numbers are
  /// seconds (Clash/Xray convention).
  static String? _duration(dynamic v) {
    if (v == null) return null;
    if (v is num) return v <= 0 ? null : '${v.toInt()}s';
    final s = '$v'.trim();
    if (s.isEmpty) return null;
    final n = int.tryParse(s);
    if (n != null) return n <= 0 ? null : '${n}s';
    return RegExp(r'^(\d+(\.\d+)?(ns|us|µs|ms|s|m|h))+$').hasMatch(s) ? s : null;
  }

  static int? _int(dynamic v) {
    if (v is int) return v;
    if (v is num) return v.toInt();
    if (v is String) return int.tryParse(v.trim());
    return null;
  }

  static bool? _bool(dynamic v) {
    if (v is bool) return v;
    if (v is num) return v != 0;
    if (v is String) {
      final s = v.trim().toLowerCase();
      if (s == 'true' || s == '1' || s == 'yes') return true;
      if (s == 'false' || s == '0' || s == 'no' || s.isEmpty) return false;
    }
    return null;
  }

  /// Strip IPv6 brackets: sing-box takes a bare address in `server`.
  static String _host(String raw) {
    var s = raw.trim();
    if (s.startsWith('[') && s.endsWith(']')) s = s.substring(1, s.length - 1);
    return s;
  }

  static bool _isIp(String s) =>
      RegExp(r'^\d{1,3}(\.\d{1,3}){3}$').hasMatch(s) || s.contains(':');
}
