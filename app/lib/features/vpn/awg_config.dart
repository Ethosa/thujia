import 'dart:convert';

import 'package:vpn_mastery/features/vpn/singbox_config.dart';
import 'package:vpn_mastery/models/profile.dart';
import 'package:vpn_mastery/services/app_bypass.dart';
import 'package:vpn_mastery/services/geo_route.dart';
import 'package:vpn_mastery/services/tun_tech_options.dart';

/// Native AmneziaWG connect payload — passes full [awg_conf] to :awg process.
class AwgConfigBuilder {
  static const defaultDns = '1.1.1.1';

  static String buildConnectPayload(
    Profile profile, {
    AppBypassMode bypassMode = AppBypassMode.off,
    List<String> bypassPackages = const [],
    RoutePolicy? route,
  }) {
    final policy = route ??
        RoutePolicy(bypassMode: bypassMode, packages: bypassPackages);
    final raw = '${profile.outbound['awg_conf'] ?? ''}'.trim();
    if (!raw.contains('[Interface]')) {
      throw StateError('AWG profile missing awg_conf');
    }
    final conf = prepareNativeConf(raw);
    return jsonEncode({
      'awg_conf': conf,
      if (policy.bypassMode != AppBypassMode.off &&
          policy.packages.isNotEmpty)
        '_thujia_bypass': {
          'mode': policy.bypassMode.name,
          'packages': policy.packages,
        },
      '_thujia_route': policy.toMeta(),
    });
  }

  /// Native AWG VpnService reads Interface DNS into the Android VPN builder.
  static String ensureInterfaceDns(String conf) {
    if (RegExp(r'^\s*DNS\s*=', multiLine: true, caseSensitive: false)
        .hasMatch(conf)) {
      return conf;
    }
    final iface =
        RegExp(r'\[Interface\]', caseSensitive: false).firstMatch(conf);
    if (iface == null) return conf;
    return '${conf.substring(0, iface.end)}\nDNS = $defaultDns${conf.substring(iface.end)}';
  }

  /// v4-only Address + AllowedIPs ::/0 blackholes IPv6 (apps look "dead").
  static String dropOrphanIpv6AllowedIps(String conf) {
    final hasV6Addr = RegExp(
      r'^\s*Address\s*=\s*.*:',
      multiLine: true,
      caseSensitive: false,
    ).hasMatch(conf);
    if (hasV6Addr) return conf;
    return conf.replaceAllMapped(
      RegExp(
        r'^(\s*AllowedIPs\s*=\s*)(.+)$',
        multiLine: true,
        caseSensitive: false,
      ),
      (m) {
        final parts = m[2]!
            .split(',')
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty && !e.contains(':'))
            .toList();
        final v4 = parts.isEmpty ? '0.0.0.0/0' : parts.join(', ');
        return '${m[1]}$v4';
      },
    );
  }

  static String prepareNativeConf(String conf) {
    return expandConcatenatedByteJunk(
      normalizeAmneziaJunk(dropOrphanIpv6AllowedIps(ensureInterfaceDns(conf))),
    );
  }

  /// Cached lucx AWG links used `+` for spaces in `I1..I5`; normalize at
  /// connect time too, so an old cached profile does not need a refresh.
  static String normalizeAmneziaJunk(String conf) {
    return conf.replaceAllMapped(
      RegExp(
        r'^(\s*I[1-5]\s*=\s*)(.+)$',
        multiLine: true,
        caseSensitive: false,
      ),
      (m) => '${m[1]}${m[2]!.replaceAll('+', ' ')}',
    );
  }

  /// Keep Amnezia junk; send only probe destinations through the TUN.
  static String restrictAllowedIps(String conf, List<String> cidrs) {
    if (cidrs.isEmpty) return conf;
    final line = cidrs.join(', ');
    final re = RegExp(
      r'^(\s*AllowedIPs\s*=\s*).+$',
      multiLine: true,
      caseSensitive: false,
    );
    if (re.hasMatch(conf)) {
      return conf.replaceAllMapped(re, (m) => '${m[1]}$line');
    }
    return '$conf\nAllowedIPs = $line\n';
  }

  /// AmneziaWG 2.0 `I1 = <b 0x160301…>` (one blob) is not the same as
  /// `<b 0x16><b 0x03><b 0x01>…`. Official GUI emits one `<b 0xHH>` per byte.
  static String expandConcatenatedByteJunk(String conf) {
    return conf.replaceAllMapped(
      RegExp(
        r'(I[1-5]\s*=\s*)<b\s+0x([0-9a-fA-F]{4,})>',
        caseSensitive: false,
      ),
      (m) {
        final hex = m[2]!;
        if (hex.length.isOdd) return m[0]!;
        final buf = StringBuffer(m[1]!);
        for (var i = 0; i < hex.length; i += 2) {
          buf.write('<b 0x${hex.substring(i, i + 2).toLowerCase()}>');
        }
        return buf.toString();
      },
    );
  }

  /// Maps AWG conf to sing-box WireGuard JSON for TCP ping probes only.
  /// Connect never uses this — real AWG requires amneziawg-go.
  static String toSingboxTun(
    String connectJson, {
    TunTechOptions tech = const TunTechOptions(),
  }) {
    final decoded = jsonDecode(connectJson);
    final raw = decoded is Map
        ? '${decoded['awg_conf'] ?? connectJson}'
        : connectJson;
    final conf = prepareNativeConf(raw);
    final iface = _iniSection(conf, 'interface');
    final peer = _iniSection(conf, 'peer');
    final privateKey = iface['privatekey'] ?? '';
    final publicKey = peer['publickey'] ?? '';
    if (privateKey.isEmpty || publicKey.isEmpty) {
      throw StateError('AWG conf missing PrivateKey / PublicKey');
    }
    final endpoint = peer['endpoint'] ?? '';
    var host = endpoint;
    var port = 51820;
    if (endpoint.startsWith('[') && endpoint.contains(']:')) {
      final end = endpoint.indexOf(']:');
      host = endpoint.substring(1, end);
      port = int.tryParse(endpoint.substring(end + 2)) ?? 51820;
    } else {
      final colon = endpoint.lastIndexOf(':');
      if (colon > 0) {
        host = endpoint.substring(0, colon);
        port = int.tryParse(endpoint.substring(colon + 1)) ?? 51820;
      }
    }
    final keepAlive = int.tryParse(peer['persistentkeepalive'] ?? '');
    final route = decoded is Map
        ? RoutePolicy.fromMeta(
            decoded['_thujia_route'] is Map
                ? Map<dynamic, dynamic>.from(decoded['_thujia_route'] as Map)
                : null,
          )
        : RoutePolicy.current;
    return SingboxConfigBuilder.wireguardFromKeys(
      privateKey: privateKey,
      peerPublicKey: publicKey,
      server: host,
      serverPort: port,
      localAddress: iface['address'] ?? '10.0.0.2/32',
      preSharedKey: peer['presharedkey'] ?? '',
      persistentKeepalive: keepAlive,
      mtu: int.tryParse(iface['mtu'] ?? ''),
      amnezia: amneziaOptions(iface),
      tech: tech,
      route: route,
    );
  }

  /// Keys for sing-box WireGuard endpoint (probe / fallback path).
  static Map<String, dynamic> wireGuardOutbound(Profile profile) {
    final raw = '${profile.outbound['awg_conf'] ?? ''}'.trim();
    if (!raw.contains('[Interface]')) {
      // Old cached profiles may already carry the mapped WireGuard outbound;
      // accept it instead of failing the whole native probe batch.
      final ob = profile.outbound;
      final privateKey = '${ob['private_key'] ?? ''}'.trim();
      final publicKey =
          '${ob['peer_public_key'] ?? ob['public_key'] ?? ''}'.trim();
      if (privateKey.isNotEmpty && publicKey.isNotEmpty) {
        return Map<String, dynamic>.from(ob);
      }
      throw StateError('AWG profile missing awg_conf');
    }
    final conf = prepareNativeConf(raw);
    final iface = _iniSection(conf, 'interface');
    final peer = _iniSection(conf, 'peer');
    final privateKey = iface['privatekey'] ?? '';
    final publicKey = peer['publickey'] ?? '';
    if (privateKey.isEmpty || publicKey.isEmpty) {
      throw StateError('AWG conf missing PrivateKey / PublicKey');
    }
    final endpoint = peer['endpoint'] ?? '';
    var host = endpoint;
    var port = 51820;
    if (endpoint.startsWith('[') && endpoint.contains(']:')) {
      final end = endpoint.indexOf(']:');
      host = endpoint.substring(1, end);
      port = int.tryParse(endpoint.substring(end + 2)) ?? 51820;
    } else {
      final colon = endpoint.lastIndexOf(':');
      if (colon > 0) {
        host = endpoint.substring(0, colon);
        port = int.tryParse(endpoint.substring(colon + 1)) ?? 51820;
      }
    }
    final keepAlive = int.tryParse(peer['persistentkeepalive'] ?? '');
    final amnezia = amneziaOptions(iface);
    return {
      'type': 'wireguard',
      'private_key': privateKey,
      'peer_public_key': publicKey,
      'server': host,
      'server_port': port,
      'local_address': iface['address'] ?? '10.0.0.2/32',
      if (peer['presharedkey']?.toString().trim().isNotEmpty ?? false)
        'pre_shared_key': peer['presharedkey']!.trim(),
      if (keepAlive != null && keepAlive > 0)
        'persistent_keepalive_interval': keepAlive,
      if (int.tryParse(iface['mtu'] ?? '') case final mtu? when mtu > 0)
        'mtu': mtu,
      if (amnezia.isNotEmpty) 'amnezia': amnezia,
    };
  }

  /// Map AmneziaWG 2.x/3.x INI junk to the fork's WireGuard endpoint.
  static Map<String, dynamic> amneziaOptions(Map<String, String> iface) {
    final out = <String, dynamic>{};
    for (final key in const ['jc', 'jmin', 'jmax', 's1', 's2', 's3', 's4']) {
      final value = int.tryParse(iface[key] ?? '');
      if (value != null) out[key] = value;
    }
    for (final key in const ['h1', 'h2', 'h3', 'h4']) {
      final value = (iface[key] ?? '').trim();
      if (value.isNotEmpty && value != '0' && value != '0-0') {
        out[key] = value;
      }
    }
    for (final key in const ['i1', 'i2', 'i3', 'i4', 'i5']) {
      final value = (iface[key] ?? '').trim();
      if (value.isNotEmpty) out[key] = value;
    }
    final headerKey = (iface['headerprotectionkey'] ?? '').trim();
    if (headerKey.isNotEmpty) out['header_protection_key'] = headerKey;
    const ranges = {
      'contentpaddingaddition': 'content_padding_addition',
      'rekeyaftertime': 'rekey_after_time',
      'rekeytimeout': 'rekey_timeout',
      'rejectaftertime': 'reject_after_time',
      'keepalivetimeout': 'keepalive_timeout',
      'maxhandshakeattempts': 'max_handshake_attempts',
    };
    for (final entry in ranges.entries) {
      final value = (iface[entry.key] ?? '').trim();
      if (value.isNotEmpty && RegExp(r'^\d+(-\d+)?$').hasMatch(value)) {
        out[entry.value] = value;
      }
    }
    for (final entry in const {
      'randomtrailers': 'random_trailers',
      'disablecookies': 'disable_cookies',
    }.entries) {
      final value = (iface[entry.key] ?? '').trim().toLowerCase();
      if (value == 'true' || value == '1' || value == 'yes') {
        out[entry.value] = true;
      }
    }
    return out;
  }

  static bool hasAmneziaJunk(String conf) {
    return RegExp(
      r'^\s*(Jc|Jmin|Jmax|S1|S2|H1|H2|H3|H4|I1|I2|I3|I4|I5)\s*=',
      multiLine: true,
      caseSensitive: false,
    ).hasMatch(conf);
  }

  static Map<String, String> _iniSection(String conf, String name) {
    final out = <String, String>{};
    final want = name.toLowerCase();
    var inSection = false;
    for (final raw in conf.split(RegExp(r'\r?\n'))) {
      final line = raw.trim();
      if (line.isEmpty || line.startsWith('#') || line.startsWith(';')) {
        continue;
      }
      if (line.startsWith('[') && line.endsWith(']')) {
        inSection = line.substring(1, line.length - 1).toLowerCase() == want;
        continue;
      }
      if (!inSection) continue;
      final eq = line.indexOf('=');
      if (eq <= 0) continue;
      out[line.substring(0, eq).trim().toLowerCase()] =
          line.substring(eq + 1).trim();
    }
    return out;
  }

  static String redact(String configJson) {
    return configJson.replaceAllMapped(
      RegExp(r'"(PrivateKey|private_key|password)"\s*:\s*"[^"]*"'),
      (m) => '"${m[1]}":"***"',
    );
  }
}
