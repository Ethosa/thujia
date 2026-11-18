import 'dart:convert';

import 'package:vpn_mastery/features/subscription/uri_parsers.dart';
import 'package:vpn_mastery/features/vpn/singbox_config.dart';
import 'package:vpn_mastery/models/profile.dart';
import 'package:vpn_mastery/services/app_bypass.dart';
import 'package:vpn_mastery/services/geo_route.dart';
import 'package:vpn_mastery/services/tun_tech_options.dart';

/// Builds Xray-core JSON from a [Profile] (sing-box-shaped outbound).
///
/// Traffic path (v2rayNG-style): VpnService TUN → hevtunnel → local SOCKS
/// inbound below. Native Xray TUN is avoided (ClassLoader / protect issues).
class XrayConfigBuilder {
  static const socksTag = 'proxy';
  static const directTag = 'direct';
  static const blockTag = 'block';

  /// Loopback SOCKS for hevtunnel (must match [XrayVpnService] / hev yaml).
  static const socksListenHost = '127.0.0.1';
  static const socksListenPort = 10808;

  /// Loopback HTTP inbound — Dart [HttpClient] PROXY for live through-ping.
  static const httpListenPort = 10807;

  static String build(
    Profile profile, {
    AppBypassMode bypassMode = AppBypassMode.off,
    List<String> bypassPackages = const [],
    TunTechOptions tech = const TunTechOptions(),
    RoutePolicy? route,
  }) {
    final policy = route ??
        RoutePolicy(
          bypassMode: bypassMode,
          packages: bypassPackages,
        );
    final ob = Map<String, dynamic>.from(UriParsers.effectiveOutbound(profile));
    SingboxConfigBuilder.normalizeOutbound(ob, profile);
    final outbound = _toXrayOutbound(profile, ob, tech: tech);

    final routingRules = <Map<String, dynamic>>[
      if (tech.allowLan)
        {
          'type': 'field',
          'ip': const [
            '0.0.0.0/8',
            '10.0.0.0/8',
            '127.0.0.0/8',
            '169.254.0.0/16',
            '172.16.0.0/12',
            '192.168.0.0/16',
            '224.0.0.0/4',
            '255.255.255.255/32',
          ],
          'outboundTag': directTag,
        },
    ];
    if (tech.enableIpv6) {
      routingRules.add({
        'type': 'field',
        'ip': const ['::/0'],
        'outboundTag': blockTag,
      });
    }
    policy.applyXray(
      routingRules: routingRules,
      proxyTag: socksTag,
      blockTag: blockTag,
    );

    final catchAll = policy.splitsInclude(processRules: false)
        ? directTag
        : socksTag;

    final dnsRemote =
        tech.dnsRemote.trim().isEmpty ? '8.8.8.8' : tech.dnsRemote.trim();
    final dnsLocal =
        tech.dnsLocal.trim().isEmpty ? '1.1.1.1' : tech.dnsLocal.trim();

    final config = <String, dynamic>{
      'log': {
        'loglevel': tech.effectiveXrayLevel,
      },
      'dns': {
        'servers': [
          xrayDnsAddress(dnsRemote, tech.dnsRemoteProtocol),
          dnsLocal,
        ],
        'queryStrategy': switch (tech.dnsStrategy) {
          DnsStrategyPreference.ipv4Only => 'UseIPv4',
          DnsStrategyPreference.ipv6Only => 'UseIPv6',
          _ => 'UseIP',
        },
      },
      'inbounds': [
        {
          'tag': 'socks-in',
          'listen': socksListenHost,
          'port': socksListenPort,
          'protocol': 'socks',
          'settings': {
            'udp': true,
            'auth': 'noauth',
          },
          'sniffing': {
            'enabled': true,
            'destOverride': ['http', 'tls', 'quic'],
            'routeOnly': true,
          },
        },
        {
          'tag': 'http-in',
          'listen': socksListenHost,
          'port': httpListenPort,
          'protocol': 'http',
          'settings': <String, dynamic>{},
        },
      ],
      'outbounds': [
        outbound,
        if (tech.useFragment) _fragmentOutbound(),
        {
          'protocol': 'freedom',
          'tag': directTag,
        },
        {
          'protocol': 'blackhole',
          'tag': blockTag,
        },
      ],
      'routing': {
        'domainStrategy': policy.usesGeodataIpTags ? 'IPIfNonMatch' : 'AsIs',
        'rules': [
          ...routingRules,
          {
            'type': 'field',
            'inboundTag': ['socks-in', 'http-in'],
            'outboundTag': catchAll,
          },
        ],
      },
      '_thujia_tun': {
        'mtu': tech.mtu,
      },
      '_thujia_route': policy.toMeta(),
    };

    if (bypassMode != AppBypassMode.off && bypassPackages.isNotEmpty) {
      config['_thujia_bypass'] = {
        'mode': bypassMode.name,
        'packages': bypassPackages,
      };
    }
    if (tech.verboseLogs) {
      config['_thujia_trace'] = true;
    }

    return jsonEncode(config);
  }

  /// HTTP inbound on loopback — through-proxy ping, no TUN / tun fd.
  static String buildProbe(Profile profile, {int listenPort = 18765}) {
    final ob = Map<String, dynamic>.from(UriParsers.effectiveOutbound(profile));
    SingboxConfigBuilder.normalizeOutbound(ob, profile);
    final outbound = _toXrayOutbound(profile, ob);
    final config = <String, dynamic>{
      'log': {'loglevel': 'warning'},
      'dns': {
        'servers': ['8.8.8.8', '1.1.1.1'],
        'queryStrategy': 'UseIPv4',
      },
      'inbounds': [
        {
          'tag': 'http-in',
          'listen': '127.0.0.1',
          'port': listenPort,
          'protocol': 'http',
          'settings': <String, dynamic>{},
        },
      ],
      'outbounds': [
        outbound,
        {
          'protocol': 'freedom',
          'tag': directTag,
        },
        {
          'protocol': 'blackhole',
          'tag': blockTag,
        },
      ],
      'routing': {
        'domainStrategy': 'AsIs',
        'rules': [
          {
            'type': 'field',
            'inboundTag': ['http-in'],
            'outboundTag': socksTag,
          },
        ],
      },
    };
    return jsonEncode(config);
  }

  /// One Xray process, N HTTP inbounds. libv2ray cannot run many cores at once.
  static String buildProbeBatch(
    List<Profile> profiles, {
    required int basePort,
  }) {
    final inbounds = <Map<String, dynamic>>[];
    final outbounds = <Map<String, dynamic>>[];
    final rules = <Map<String, dynamic>>[];
    // Freedom first — default outbound for DNS / dials, not proxy-0.
    outbounds.add({'protocol': 'freedom', 'tag': directTag});
    outbounds.add({'protocol': 'blackhole', 'tag': blockTag});
    for (var i = 0; i < profiles.length; i++) {
      final p = profiles[i];
      final ob = Map<String, dynamic>.from(UriParsers.effectiveOutbound(p));
      SingboxConfigBuilder.normalizeOutbound(ob, p);
      final outbound = _toXrayOutbound(p, ob);
      outbound['tag'] = 'proxy-$i';
      outbounds.add(outbound);
      inbounds.add({
        'tag': 'http-in-$i',
        'listen': '127.0.0.1',
        'port': basePort + i,
        'protocol': 'http',
        'settings': <String, dynamic>{},
      });
      rules.add({
        'type': 'field',
        'inboundTag': ['http-in-$i'],
        'outboundTag': 'proxy-$i',
      });
    }
    return jsonEncode({
      'log': {'loglevel': 'warning'},
      'dns': {
        'servers': ['8.8.8.8', '1.1.1.1'],
        'queryStrategy': 'UseIPv4',
      },
      'inbounds': inbounds,
      'outbounds': outbounds,
      'routing': {
        'domainStrategy': 'AsIs',
        'rules': rules,
      },
    });
  }

  static Map<String, dynamic> _toXrayOutbound(
    Profile profile,
    Map<String, dynamic> ob, {
    TunTechOptions tech = const TunTechOptions(),
  }) {
    final outbound = switch (profile.protocol) {
      ProxyProtocol.vless => _vless(ob),
      ProxyProtocol.vmess => _vmess(ob),
      ProxyProtocol.trojan => _trojan(ob),
      ProxyProtocol.shadowsocks => _shadowsocks(ob),
      _ => throw UnsupportedError(
          'Xray does not support ${profile.protocol.label}',
        ),
    };
    // Mux breaks Vision (XTLS splice needs the raw TLS stream) and is
    // redundant on XHTTP (its own xmux); Xray rejects or silently degrades.
    if (tech.useMux && _muxAllowed(ob)) {
      outbound['mux'] = {'enabled': true, 'concurrency': 8};
    }
    if (tech.useFragment) {
      final stream = Map<String, dynamic>.from(
        outbound['streamSettings'] as Map? ?? const {},
      );
      final sockopt = Map<String, dynamic>.from(
        stream['sockopt'] as Map? ?? const {},
      );
      sockopt['dialerProxy'] = 'frag';
      sockopt.putIfAbsent('tcpKeepAliveInterval', () => 30);
      sockopt.putIfAbsent('tcpNoDelay', () => true);
      stream['sockopt'] = sockopt;
      outbound['streamSettings'] = stream;
    }
    return outbound;
  }

  static bool _muxAllowed(Map<String, dynamic> ob) {
    final flow = '${ob['flow'] ?? ''}'.trim();
    if (flow.isNotEmpty) return false;
    final tr = ob['transport'];
    final t = tr is Map ? '${tr['type'] ?? ''}'.toLowerCase() : '';
    return t != 'xhttp' && t != 'splithttp';
  }

  /// v2rayN-style TLS ClientHello fragment via freedom dialerProxy.
  static Map<String, dynamic> _fragmentOutbound() {
    return {
      'protocol': 'freedom',
      'tag': 'frag',
      'settings': {
        'fragment': {
          'packets': 'tlshello',
          'length': '100-200',
          'interval': '10-20',
        },
      },
    };
  }

  static Map<String, dynamic> _vless(Map<String, dynamic> ob) {
    final server = '${ob['server'] ?? ''}';
    final port = _asInt(ob['server_port']) ?? 443;
    final uuid = '${ob['uuid'] ?? ''}';
    final transport = ob['transport'];
    final transportType =
        transport is Map ? '${transport['type']}'.toLowerCase() : 'tcp';
    // Vision flow is TCP-only — never attach on gRPC/WS/xhttp.
    final flow = '${ob['flow'] ?? ''}'.trim();
    final allowFlow = flow.isNotEmpty &&
        (transportType.isEmpty || transportType == 'tcp');
    final users = <Map<String, dynamic>>[
      {
        'id': uuid,
        'encryption': _vlessEncryption(ob),
        'packetEncoding': 'xudp',
        if (allowFlow) 'flow': flow,
      },
    ];
    return {
      'protocol': 'vless',
      'tag': socksTag,
      'settings': {
        'vnext': [
          {
            'address': server,
            'port': port,
            'users': users,
          },
        ],
      },
      'streamSettings': _streamSettings(ob),
    };
  }

  /// VLESS Encryption is the whole `encryption=` value
  /// (`mlkem768x25519plus.native.0rtt.<key>`). `pqv=` is REALITY
  /// mldsa65Verify, handled in [_streamSettings].
  static String _vlessEncryption(Map<String, dynamic> ob) {
    final enc = '${ob['encryption'] ?? 'none'}'.trim();
    return enc.isEmpty ? 'none' : enc;
  }

  static Map<String, dynamic> _vmess(Map<String, dynamic> ob) {
    final server = '${ob['server'] ?? ''}';
    final port = _asInt(ob['server_port']) ?? 443;
    final uuid = '${ob['uuid'] ?? ''}';
    return {
      'protocol': 'vmess',
      'tag': socksTag,
      'settings': {
        'vnext': [
          {
            'address': server,
            'port': port,
            'users': [
              {
                'id': uuid,
                'alterId': _asInt(ob['alter_id']) ?? 0,
                'security': '${ob['security'] ?? 'auto'}',
                'packetEncoding': 'xudp',
              },
            ],
          },
        ],
      },
      'streamSettings': _streamSettings(ob),
    };
  }

  static Map<String, dynamic> _trojan(Map<String, dynamic> ob) {
    final server = '${ob['server'] ?? ''}';
    final port = _asInt(ob['server_port']) ?? 443;
    return {
      'protocol': 'trojan',
      'tag': socksTag,
      'settings': {
        'servers': [
          {
            'address': server,
            'port': port,
            'password': '${ob['password'] ?? ''}',
          },
        ],
      },
      'streamSettings': _streamSettings(ob),
    };
  }

  static Map<String, dynamic> _shadowsocks(Map<String, dynamic> ob) {
    final server = '${ob['server'] ?? ''}';
    final port = _asInt(ob['server_port']) ?? 443;
    final plugin = '${ob['plugin'] ?? ''}'.trim();
    if (plugin.isNotEmpty) {
      // Xray has no SIP003 plugin host; sing-box / mihomo carry obfs/v2ray.
      throw UnsupportedError(
        'Xray cannot run the Shadowsocks plugin "$plugin"; use sing-box',
      );
    }
    return {
      'protocol': 'shadowsocks',
      'tag': socksTag,
      'settings': {
        'servers': [
          {
            'address': server,
            'port': port,
            'method': '${ob['method'] ?? 'aes-128-gcm'}',
            'password': '${ob['password'] ?? ''}',
            if (_uotEnabled(ob['udp_over_tcp'])) 'uot': true,
          },
        ],
      },
    };
  }

  static bool _uotEnabled(dynamic v) {
    if (v == true) return true;
    return v is Map && v['enabled'] == true;
  }

  static Map<String, dynamic> _streamSettings(
    Map<String, dynamic> ob, {
    bool defaultTls = false,
  }) {
    final stream = <String, dynamic>{
      'network': 'tcp',
    };

    final transport = ob['transport'];
    String? transportType;
    if (transport is Map) {
      transportType = '${transport['type']}'.toLowerCase();
      switch (transportType) {
        case 'ws':
          stream['network'] = 'ws';
          final headers = <String, dynamic>{
            if (transport['headers'] is Map)
              ...Map<String, dynamic>.from(transport['headers'] as Map),
          };
          // Xray 25+: `host` field; a Host header is deprecated.
          var host = '${transport['host'] ?? ''}'.trim();
          headers.removeWhere((k, v) {
            if (k.toLowerCase() != 'host') return false;
            if (host.isEmpty) host = '$v'.trim();
            return true;
          });
          var path = '${transport['path'] ?? ''}'.trim();
          final early = _asInt(transport['max_early_data']) ?? 0;
          if (early > 0 && !path.contains('ed=')) {
            final base = path.isEmpty ? '/' : path;
            path = '$base${base.contains('?') ? '&' : '?'}ed=$early';
          }
          stream['wsSettings'] = {
            if (path.isNotEmpty) 'path': path,
            if (host.isNotEmpty) 'host': host,
            if (headers.isNotEmpty) 'headers': headers,
          };
        case 'grpc':
          stream['network'] = 'grpc';
          var service = '${transport['service_name'] ?? ''}'.trim();
          if (service.isEmpty) {
            service = '${ob['path'] ?? transport['path'] ?? ''}'.trim();
            if (service == '/') service = '';
          }
          stream['grpcSettings'] = <String, dynamic>{
            if (service.isNotEmpty) 'serviceName': service,
          };
        case 'http':
        case 'h2':
        case 'quic':
          // Removed from Xray-core (h2 -> XHTTP, QUIC dropped). CoreRouter
          // sends these profiles to sing-box.
          throw UnsupportedError(
            'Xray no longer has the "$transportType" transport; use sing-box',
          );
        case 'httpupgrade':
          stream['network'] = 'httpupgrade';
          stream['httpupgradeSettings'] = {
            if (transport['path'] != null) 'path': transport['path'],
            if (transport['host'] != null) 'host': transport['host'],
          };
        case 'xhttp':
        case 'splithttp':
          stream['network'] = 'xhttp';
          // `extra` carries the rest of the share link's xhttpSettings
          // (xPaddingBytes, noGRPCHeader, xmux, downloadSettings, ...);
          // Xray reads it natively.
          final extra = transport['extra'];
          stream['xhttpSettings'] = {
            'path': transport['path'] ?? '/',
            if (transport['host'] != null) 'host': transport['host'],
            if (transport['mode'] != null) 'mode': transport['mode'],
            if (transport['headers'] != null) 'headers': transport['headers'],
            if (extra is Map && extra.isNotEmpty) 'extra': extra,
          };
        default:
          stream['network'] = 'tcp';
      }
    }

    final needsTls = defaultTls || _transportNeedsTls(transportType);
    final tlsRaw = ob['tls'];
    if (tlsRaw is Map) {
      final tls = Map<String, dynamic>.from(tlsRaw);
      final tlsOn = tls['enabled'] == true ||
          (needsTls && tls['enabled'] != false);
      if (tlsOn) {
        final reality = tls['reality'];
        if (reality is Map && reality['enabled'] == true) {
          stream['security'] = 'reality';
          final sid = '${reality['short_id'] ?? ''}'.trim();
          final spx = '${reality['spider_x'] ?? ''}'.trim();
          final pbk =
              '${reality['public_key'] ?? reality['password'] ?? ''}'.trim();
          if (pbk.isEmpty) {
            throw UnsupportedError('REALITY public key (pbk) is missing');
          }
          stream['realitySettings'] = {
            'serverName': _effectiveSni(ob, tls),
            'fingerprint': _fingerprint(
              (tls['utls'] is Map) ? (tls['utls'] as Map)['fingerprint'] : null,
            ),
            'publicKey': pbk,
            if (sid.isNotEmpty) 'shortId': sid,
            if (spx.isNotEmpty) 'spiderX': spx,
            if ('${ob['pqv'] ?? ''}'.trim().isNotEmpty)
              'mldsa65Verify': '${ob['pqv']}'.trim(),
          };
        } else {
          stream['security'] = 'tls';
          final alpn = tls['alpn'];
          stream['tlsSettings'] = {
            'serverName': _effectiveSni(ob, tls),
            'fingerprint': _fingerprint(
              (tls['utls'] is Map) ? (tls['utls'] as Map)['fingerprint'] : null,
            ),
            // Xray 26 removed allowInsecure: pin the certificate instead.
            ...?_certPin(tls),
            // Only keep explicit ALPN — never invent h2 for plain TCP Trojan.
            if (alpn is List && alpn.isNotEmpty) 'alpn': alpn,
          };
        }
      }
    }

    stream['sockopt'] = {
      'tcpKeepAliveInterval': 30,
      'tcpNoDelay': true,
    };

    // Xray 26.9.30 XDNS: object-form finalmask from a JSON subscription.
    final mask = ob['finalmask'];
    if (mask is Map && mask.isNotEmpty) {
      stream['finalmask'] = mask;
    }

    return stream;
  }

  static String _fingerprint(dynamic raw) {
    final fp = '${raw ?? 'chrome'}'.trim().toLowerCase();
    if (fp.isEmpty || fp == 'null') return 'chrome';
    // Xray maps `android` → Android 11 ClientHello, which has no TLS 1.3.
    // REALITY (and most gRPC/h2) then dies: "fingerprint Android11 does not
    // support TLS 1.3" (1.0.25, nederlands Trojan TCP REALITY).
    if (fp == 'android') return 'chrome';
    // Xray-core preset names; sing-box-only names (chrome_psk, chrome_pq...)
    // make Xray fail with "unknown fingerprint".
    const known = {
      'chrome',
      'firefox',
      'safari',
      'ios',
      'edge',
      '360',
      'qq',
      'random',
      'randomized',
      'randomizednoalpn',
    };
    return known.contains(fp) ? fp : 'chrome';
  }

  static Map<String, dynamic>? _certPin(Map<String, dynamic> tls) {
    final pcs = '${tls['pinned_peer_cert_sha256'] ?? ''}'.trim();
    final vcn = '${tls['verify_peer_cert_by_name'] ?? ''}'.trim();
    if (pcs.isEmpty && vcn.isEmpty) {
      if (tls['insecure'] == true) {
        throw UnsupportedError(
          'Xray no longer skips certificate checks (allowInsecure); '
          'add pcs= to the link or use sing-box',
        );
      }
      return null;
    }
    return {
      if (pcs.isNotEmpty) 'pinnedPeerCertSha256': pcs,
      if (vcn.isNotEmpty) 'verifyPeerCertByName': vcn,
    };
  }

  static bool _transportNeedsTls(String? type) {
    if (type == null || type.isEmpty) return false;
    return type == 'grpc' ||
        type == 'ws' ||
        type == 'xhttp' ||
        type == 'splithttp' ||
        type == 'httpupgrade' ||
        type == 'http' ||
        type == 'h2';
  }

  static String _effectiveSni(Map<String, dynamic> ob, Map tls) {
    final sni = '${tls['server_name'] ?? ''}'.trim();
    if (sni.isNotEmpty) return sni;
    return '${ob['server'] ?? ''}'.trim();
  }

  static int? _asInt(dynamic v) {
    if (v is int) return v;
    if (v is num) return v.toInt();
    if (v is String) return int.tryParse(v);
    return null;
  }

  /// Map Tech VPN remote protocol to an Xray DNS server string.
  static String xrayDnsAddress(String host, DnsRemoteProtocol protocol) {
    final h = host.trim();
    if (h.isEmpty) return '8.8.8.8';
    if (h.startsWith('tls://')) {
      return 'https://${h.substring(6).split(':').first}/dns-query';
    }
    if (h.contains('://')) return h;
    return switch (protocol) {
      DnsRemoteProtocol.udp => h,
      // Xray has no DNS-over-TLS client; DoH to the same resolver.
      DnsRemoteProtocol.tls => 'https://$h/dns-query',
      DnsRemoteProtocol.https => 'https://$h/dns-query',
    };
  }

  static String redact(String configJson) {
    return configJson.replaceAllMapped(
      RegExp(
        r'"(password|id|uuid|private_key|psk|auth|token|publicKey|public_key)"\s*:\s*"[^"]*"',
        caseSensitive: false,
      ),
      (m) => '"${m[1]}":"***"',
    );
  }
}
