import 'dart:convert';

import 'package:vpn_mastery/features/subscription/uri_parsers.dart';
import 'package:vpn_mastery/features/vpn/singbox_config.dart';
import 'package:vpn_mastery/models/profile.dart';
import 'package:vpn_mastery/services/app_bypass.dart';
import 'package:vpn_mastery/services/geo_route.dart';
import 'package:vpn_mastery/services/tun_tech_options.dart';

/// Clash Meta (mihomo) JSON. TUN stays with hev / sing-box.
///
/// Path: system TUN → hev or sing-box TUN→SOCKS → 127.0.0.1:[socksPort].
class MihomoConfigBuilder {
  static const proxyName = 'proxy';
  static const groupName = 'PROXY';
  static const socksListenHost = '127.0.0.1';
  static const socksPort = 10813;

  static String build(
    Profile profile, {
    AppBypassMode bypassMode = AppBypassMode.off,
    List<String> bypassPackages = const [],
    TunTechOptions tech = const TunTechOptions(),
    RoutePolicy? route,
    int socksListenPort = socksPort,
  }) {
    final policy =
        route ?? RoutePolicy(bypassMode: bypassMode, packages: bypassPackages);
    final ob = Map<String, dynamic>.from(UriParsers.effectiveOutbound(profile));
    SingboxConfigBuilder.normalizeOutbound(ob, profile);
    final proxy = _toClashProxy(profile, ob);
    final dnsRemote = tech.dnsRemote.trim().isEmpty
        ? '8.8.8.8'
        : tech.dnsRemote.trim();
    final dnsLocal = tech.dnsLocal.trim().isEmpty
        ? '1.1.1.1'
        : tech.dnsLocal.trim();
    final rules = <String>[
      if (tech.allowLan) ...[
        'IP-CIDR,0.0.0.0/8,DIRECT,no-resolve',
        'IP-CIDR,10.0.0.0/8,DIRECT,no-resolve',
        'IP-CIDR,127.0.0.0/8,DIRECT,no-resolve',
        'IP-CIDR,169.254.0.0/16,DIRECT,no-resolve',
        'IP-CIDR,172.16.0.0/12,DIRECT,no-resolve',
        'IP-CIDR,192.168.0.0/16,DIRECT,no-resolve',
        'IP-CIDR,224.0.0.0/4,DIRECT,no-resolve',
      ],
    ];
    policy.applyMihomo(rules);
    rules.add('MATCH,$groupName');
    final config = <String, dynamic>{
      'socks-port': socksListenPort,
      'bind-address': socksListenHost,
      'allow-lan': false,
      'mode': 'rule',
      'log-level': tech.verboseLogs ? 'debug' : 'warning',
      'ipv6': tech.enableIpv6,
      'find-process-mode': 'off',
      'external-controller': '',
      'geo-auto-update': false,
      if (policy.usesGeodataIpTags) 'geodata-mode': true,
      'unified-delay': true,
      'tun': {'enable': false},
      'dns': {
        'enable': true,
        'ipv6': tech.enableIpv6,
        'enhanced-mode': 'redir-host',
        'nameserver': [dnsRemote, dnsLocal],
      },
      'proxies': [proxy],
      'proxy-groups': [
        {
          'name': groupName,
          'type': 'select',
          'proxies': [proxyName],
        },
      ],
      'rules': rules,
      if (policy.bypassMode != AppBypassMode.off && policy.packages.isNotEmpty)
        '_thujia_bypass': {
          'mode': policy.bypassMode.name,
          'packages': policy.packages,
        },
      '_thujia_tun': {'mtu': tech.mtu},
      '_thujia_route': policy.toMeta(),
      if (tech.verboseLogs) '_thujia_trace': true,
    };
    return jsonEncode(config);
  }

  /// SOCKS inbound only — through-proxy ping, no TUN.
  static String buildProbe(Profile profile, {int listenPort = 18790}) {
    return stripClientKeysJson(build(profile, socksListenPort: listenPort));
  }

  /// Whether the generated outbound can carry UDP through Mihomo's SOCKS port.
  static bool supportsUdpRelay(String configJson) {
    try {
      final config = jsonDecode(configJson);
      if (config is! Map) return false;
      final proxies = config['proxies'];
      if (proxies is! List || proxies.isEmpty || proxies.first is! Map) {
        return false;
      }
      final proxy = proxies.first as Map;
      if ('${proxy['type'] ?? ''}'.toLowerCase() == 'http') return false;
      return proxy['udp'] == true;
    } catch (_) {
      return false;
    }
  }

  static Map<String, dynamic> _toClashProxy(
    Profile profile,
    Map<String, dynamic> ob,
  ) {
    return switch (profile.protocol) {
      ProxyProtocol.vless => _vless(ob),
      ProxyProtocol.vmess => _vmess(ob),
      ProxyProtocol.trojan => _trojan(ob),
      ProxyProtocol.shadowsocks => _shadowsocks(ob),
      ProxyProtocol.socks5 => _socks5(ob),
      ProxyProtocol.httpProxy => _httpProxy(ob),
      ProxyProtocol.hysteria2 => _hysteria2(ob),
      ProxyProtocol.tuic => _tuic(ob),
      ProxyProtocol.wireguard => _wireguard(ob),
      ProxyProtocol.anytls => _anytls(ob),
      _ => throw UnsupportedError(
        'mihomo does not support ${profile.protocol.label}',
      ),
    };
  }

  static Map<String, dynamic> _base(
    Map<String, dynamic> ob, {
    required String type,
  }) {
    return {
      'name': proxyName,
      'type': type,
      'server': '${ob['server'] ?? ''}',
      'port': _asInt(ob['server_port']) ?? 443,
      'udp': true,
    };
  }

  static Map<String, dynamic> _vless(Map<String, dynamic> ob) {
    final proxy = _base(ob, type: 'vless');
    proxy['uuid'] = '${ob['uuid'] ?? ''}';
    proxy['encryption'] = _vlessEncryption(ob);
    final transport = ob['transport'];
    final transportType = transport is Map
        ? '${transport['type']}'.toLowerCase()
        : '';
    final flow = '${ob['flow'] ?? ''}'.trim();
    if (flow.isNotEmpty && (transportType.isEmpty || transportType == 'tcp')) {
      proxy['flow'] = flow;
    }
    if ('${ob['packet_encoding'] ?? ''}'.trim().isNotEmpty) {
      proxy['packet-encoding'] = '${ob['packet_encoding']}'.trim();
    }
    _applyTlsAndNetwork(proxy, ob);
    return proxy;
  }

  static String _vlessEncryption(Map<String, dynamic> ob) {
    // `pqv` is REALITY mldsa65Verify, not part of VLESS Encryption.
    final enc = '${ob['encryption'] ?? 'none'}'.trim();
    return enc.isEmpty ? 'none' : enc;
  }

  static Map<String, dynamic> _vmess(Map<String, dynamic> ob) {
    final proxy = _base(ob, type: 'vmess');
    proxy['uuid'] = '${ob['uuid'] ?? ''}';
    proxy['alterId'] = _asInt(ob['alter_id']) ?? 0;
    proxy['cipher'] = '${ob['security'] ?? 'auto'}';
    _applyTlsAndNetwork(proxy, ob);
    return proxy;
  }

  static Map<String, dynamic> _trojan(Map<String, dynamic> ob) {
    final proxy = _base(ob, type: 'trojan');
    proxy['password'] = '${ob['password'] ?? ''}';
    _applyTlsAndNetwork(proxy, ob, defaultTls: true);
    return proxy;
  }

  static Map<String, dynamic> _shadowsocks(Map<String, dynamic> ob) {
    final proxy = _base(ob, type: 'ss');
    proxy['cipher'] = '${ob['method'] ?? 'aes-128-gcm'}';
    proxy['password'] = '${ob['password'] ?? ''}';
    final plugin = '${ob['plugin'] ?? ''}'.trim().toLowerCase();
    if (plugin.isNotEmpty) {
      final opts = ob['plugin_opts'] ?? ob['plugin-opts'];
      final mapped = _ssPlugin(plugin, opts);
      proxy['plugin'] = mapped.$1;
      if (mapped.$2.isNotEmpty) proxy['plugin-opts'] = mapped.$2;
    }
    return proxy;
  }

  /// SIP003 name + `k=v;flag` string -> mihomo plugin name + opts map.
  static (String, Map<String, dynamic>) _ssPlugin(String name, Object? raw) {
    if (raw is Map) return (name, Map<String, dynamic>.from(raw));
    final kv = <String, String>{};
    for (final part in '${raw ?? ''}'.split(';')) {
      final t = part.trim();
      if (t.isEmpty) continue;
      final eq = t.indexOf('=');
      if (eq < 0) {
        kv[t.toLowerCase()] = 'true';
      } else {
        kv[t.substring(0, eq).trim().toLowerCase()] = t.substring(eq + 1).trim();
      }
    }
    bool flag(String k) => kv[k] == 'true' || kv[k] == '1';
    switch (name) {
      case 'obfs-local':
      case 'simple-obfs':
      case 'obfs':
        return (
          'obfs',
          {
            'mode': kv['obfs'] ?? kv['mode'] ?? 'http',
            if ((kv['obfs-host'] ?? kv['host'] ?? '').isNotEmpty)
              'host': kv['obfs-host'] ?? kv['host'],
          },
        );
      case 'v2ray-plugin':
        return (
          'v2ray-plugin',
          {
            'mode': kv['mode'] ?? 'websocket',
            if (flag('tls')) 'tls': true,
            if ((kv['host'] ?? '').isNotEmpty) 'host': kv['host'],
            if ((kv['path'] ?? '').isNotEmpty) 'path': kv['path'],
            if (flag('mux')) 'mux': true,
            if (flag('skip-cert-verify') || flag('allowinsecure'))
              'skip-cert-verify': true,
          },
        );
      default:
        return (name, {for (final e in kv.entries) e.key: e.value});
    }
  }

  static Map<String, dynamic> _socks5(Map<String, dynamic> ob) {
    final proxy = _base(ob, type: 'socks5');
    proxy['udp'] = '${ob['network'] ?? ''}'.toLowerCase() != 'tcp';
    final username = '${ob['username'] ?? ''}';
    final password = '${ob['password'] ?? ''}';
    if (username.isNotEmpty) proxy['username'] = username;
    if (password.isNotEmpty) proxy['password'] = password;
    _applyTlsAndNetwork(proxy, ob, skipNetwork: true);
    return proxy;
  }

  static Map<String, dynamic> _httpProxy(Map<String, dynamic> ob) {
    final proxy = _base(ob, type: 'http')..remove('udp');
    final username = '${ob['username'] ?? ''}';
    final password = '${ob['password'] ?? ''}';
    if (username.isNotEmpty) proxy['username'] = username;
    if (password.isNotEmpty) proxy['password'] = password;
    _applyTlsAndNetwork(proxy, ob, skipNetwork: true);
    return proxy;
  }

  static Map<String, dynamic> _hysteria2(Map<String, dynamic> ob) {
    final proxy = _base(ob, type: 'hysteria2');
    proxy['password'] = '${ob['password'] ?? ''}';
    final obfs = ob['obfs'];
    if (obfs is Map) {
      final obfsType = '${obfs['type'] ?? ''}'.trim();
      final obfsPass = '${obfs['password'] ?? ''}'.trim();
      if (obfsType.isNotEmpty) proxy['obfs'] = obfsType;
      if (obfsPass.isNotEmpty) proxy['obfs-password'] = obfsPass;
    }
    _applyTlsAndNetwork(proxy, ob, defaultTls: true, skipNetwork: true);
    return proxy;
  }

  static Map<String, dynamic> _tuic(Map<String, dynamic> ob) {
    final proxy = _base(ob, type: 'tuic');
    final uuid = '${ob['uuid'] ?? ''}'.trim();
    final pass = '${ob['password'] ?? ''}'.trim();
    if (uuid.isNotEmpty) proxy['uuid'] = uuid;
    if (pass.isNotEmpty) proxy['password'] = pass;
    final cc = '${ob['congestion_control'] ?? ''}'.trim();
    if (cc.isNotEmpty) proxy['congestion-controller'] = cc;
    final udpMode = '${ob['udp_relay_mode'] ?? ''}'.trim();
    if (udpMode.isNotEmpty) proxy['udp-relay-mode'] = udpMode;
    if (ob['udp_over_stream'] == true) proxy['udp-over-stream'] = true;
    _applyTlsAndNetwork(proxy, ob, defaultTls: true, skipNetwork: true);
    return proxy;
  }

  static Map<String, dynamic> _wireguard(Map<String, dynamic> ob) {
    final proxy = _base(ob, type: 'wireguard');
    proxy['private-key'] = '${ob['private_key'] ?? ''}';
    proxy['public-key'] = '${ob['peer_public_key'] ?? ''}';
    final addrs = ob['local_address'];
    if (addrs is List) {
      for (final raw in addrs) {
        final s = '$raw'.trim();
        if (s.isEmpty) continue;
        if (s.contains(':')) {
          proxy['ipv6'] = s.contains('/') ? s : '$s/128';
        } else {
          proxy['ip'] = s.contains('/') ? s : '$s/32';
        }
      }
    }
    final psk = '${ob['pre_shared_key'] ?? ''}'.trim();
    if (psk.isNotEmpty) proxy['preshared-key'] = psk;
    final keepalive = _asInt(ob['persistent_keepalive_interval']);
    if (keepalive != null) proxy['persistent-keepalive'] = keepalive;
    final mtu = _asInt(ob['mtu']);
    if (mtu != null) proxy['mtu'] = mtu;
    proxy.remove('udp');
    return proxy;
  }

  static Map<String, dynamic> _anytls(Map<String, dynamic> ob) {
    final proxy = _base(ob, type: 'anytls');
    proxy['password'] = '${ob['password'] ?? ''}';
    _applyTlsAndNetwork(proxy, ob, defaultTls: true, skipNetwork: true);
    return proxy;
  }

  static void _applyTlsAndNetwork(
    Map<String, dynamic> proxy,
    Map<String, dynamic> ob, {
    bool defaultTls = false,
    bool skipNetwork = false,
  }) {
    if (!skipNetwork) {
      _applyNetwork(proxy, ob);
    }
    final tlsRaw = ob['tls'];
    final tls = tlsRaw is Map ? Map<String, dynamic>.from(tlsRaw) : null;
    final tlsOn =
        tls != null &&
        (tls['enabled'] == true || (defaultTls && tls['enabled'] != false));
    if (!tlsOn) return;
    proxy['tls'] = true;
    final sni = '${tls['server_name'] ?? ''}'.trim();
    if (sni.isNotEmpty) {
      proxy['servername'] = sni;
      proxy['sni'] = sni;
    }
    if (tls['insecure'] == true) proxy['skip-cert-verify'] = true;
    final alpn = tls['alpn'];
    if (alpn is List && alpn.isNotEmpty) {
      proxy['alpn'] = alpn.map((e) => '$e').toList();
    }
    final utls = tls['utls'];
    if (utls is Map) {
      final fp = '${utls['fingerprint'] ?? ''}'.trim();
      if (fp.isNotEmpty) proxy['client-fingerprint'] = fp;
    }
    final reality = tls['reality'];
    if (reality is Map && reality['enabled'] == true) {
      final pbk = '${reality['public_key'] ?? ''}'.trim();
      final sid = '${reality['short_id'] ?? ''}'.trim();
      proxy['reality-opts'] = {
        if (pbk.isNotEmpty) 'public-key': pbk,
        if (sid.isNotEmpty) 'short-id': sid,
      };
    }
  }

  static void _applyNetwork(
    Map<String, dynamic> proxy,
    Map<String, dynamic> ob,
  ) {
    final transport = ob['transport'];
    if (transport is! Map) return;
    final type = '${transport['type'] ?? ''}'.toLowerCase();
    if (type.isEmpty || type == 'tcp') return;
    switch (type) {
      case 'ws':
        proxy['network'] = 'ws';
        proxy['ws-opts'] = {
          if (transport['path'] != null) 'path': transport['path'],
          if (transport['headers'] != null) 'headers': transport['headers'],
        };
      case 'grpc':
        proxy['network'] = 'grpc';
        var service = '${transport['service_name'] ?? ''}'.trim();
        if (service.isEmpty) {
          service = '${ob['path'] ?? transport['path'] ?? ''}'.trim();
          if (service == '/') service = '';
        }
        proxy['grpc-opts'] = {
          if (service.isNotEmpty) 'grpc-service-name': service,
        };
      case 'http':
      case 'h2':
        proxy['network'] = 'h2';
        proxy['h2-opts'] = {
          if (transport['path'] != null) 'path': transport['path'],
          if (transport['host'] != null) 'host': transport['host'],
        };
      case 'httpupgrade':
        proxy['network'] = 'ws';
        proxy['ws-opts'] = {
          'v2ray-http-upgrade': true,
          if (transport['path'] != null) 'path': transport['path'],
          if (transport['host'] != null) 'headers': {'Host': transport['host']},
        };
      case 'xhttp':
      case 'splithttp':
        proxy['network'] = 'xhttp';
        proxy['xhttp-opts'] = {
          'path': transport['path'] ?? '/',
          if (transport['host'] != null) 'host': transport['host'],
          if (transport['mode'] != null) 'mode': transport['mode'],
          if (transport['headers'] != null) 'headers': transport['headers'],
        };
    }
  }

  static Map<String, dynamic> stripClientKeys(Map<String, dynamic> raw) {
    final out = Map<String, dynamic>.from(raw);
    out.remove('_thujia_bypass');
    out.remove('_thujia_tun');
    out.remove('_thujia_route');
    out.remove('_thujia_trace');
    return out;
  }

  static String stripClientKeysJson(String configJson) {
    final decoded = jsonDecode(configJson);
    if (decoded is! Map) return configJson;
    return jsonEncode(stripClientKeys(Map<String, dynamic>.from(decoded)));
  }

  static String redact(String configJson) {
    return configJson.replaceAllMapped(
      RegExp(
        r'"(password|uuid|private-key|preshared-key|public-key|token|auth)"\s*:\s*"[^"]*"',
        caseSensitive: false,
      ),
      (m) => '"${m[1]}":"***"',
    );
  }

  static int? _asInt(dynamic v) {
    if (v is int) return v;
    if (v is num) return v.toInt();
    if (v is String) return int.tryParse(v);
    return null;
  }
}
