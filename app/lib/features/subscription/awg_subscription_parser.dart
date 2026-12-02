import 'dart:convert';

import 'package:uuid/uuid.dart';
import 'package:vpn_mastery/features/subscription/amnezia_vpn_uri.dart';
import 'package:vpn_mastery/features/subscription/subscription_parser.dart';
import 'package:vpn_mastery/models/profile.dart';

/// Parses AWG / Amnezia subscription bodies (`/awg/` URLs, vpn://, .conf).
class AwgSubscriptionParser {
  static const _uuid = Uuid();

  /// Re-entrancy guard: a broken `vpn://` line used to bounce
  /// `SubscriptionParser.parse` → here → `SubscriptionParser.parse` until the
  /// process allocated gigabytes and aborted.
  static var _active = 0;

  static List<Profile> parse(String raw, {bool allowGenericFallback = true}) {
    if (_active > 0) return const [];
    _active++;
    try {
      return _parse(raw, allowGenericFallback: allowGenericFallback);
    } finally {
      _active--;
    }
  }

  static List<Profile> _parse(
    String raw, {
    required bool allowGenericFallback,
  }) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return [];

    final fromVpn = _parseVpnLines(trimmed);
    if (fromVpn.isNotEmpty) return fromVpn;

    if (allowGenericFallback) {
      final decoded = SubscriptionParser.parse(trimmed);
      if (decoded.isNotEmpty) return decoded;
    }

    final b64 = _tryBase64(trimmed);
    if (b64 != null) {
      final fromB64Vpn = _parseVpnLines(b64);
      if (fromB64Vpn.isNotEmpty) return fromB64Vpn;
      final fromB64Conf = _parseWireGuardConfs(b64);
      if (fromB64Conf.isNotEmpty) return fromB64Conf;
      if (allowGenericFallback) {
        final fromB64Generic = SubscriptionParser.parse(b64);
        if (fromB64Generic.isNotEmpty) return fromB64Generic;
      }
    }

    final fromConf = _parseWireGuardConfs(trimmed);
    if (fromConf.isNotEmpty) return fromConf;

    final fromJson = _parseJsonFeed(trimmed);
    if (fromJson.isNotEmpty) return fromJson;

    return [];
  }

  static List<Profile> _parseVpnLines(String text) {
    final out = <Profile>[];
    for (final line in text.split(RegExp(r'[\r\n]+'))) {
      final t = line.trim();
      if (!t.startsWith('vpn://')) continue;
      final p = _profileFromVpnUri(t);
      if (p != null) out.add(p);
    }
    if (out.isEmpty && text.trim().startsWith('vpn://')) {
      final p = _profileFromVpnUri(text.trim());
      if (p != null) out.add(p);
    }
    return out;
  }

  static Profile? _profileFromVpnUri(String vpnUri) {
    final json = AmneziaVpnUri.decodeJson(vpnUri);
    // Undecodable blob: drop it. Re-feeding it to parseShareLink only produced
    // an "unknown" placeholder (and could bounce back here).
    if (json == null) return null;
    final name =
        (AmneziaVpnUri.fragmentName(vpnUri) ??
                '${json['name'] ?? json['description'] ?? 'AWG'}')
            .trim();
    final host =
        '${json['hostName'] ?? json['hostname'] ?? json['api_endpoint'] ?? ''}';
    String server = host;
    var port = 51820;
    if (host.contains('://')) {
      final u = Uri.tryParse(host);
      if (u != null && u.host.isNotEmpty) {
        server = u.host;
        if (u.hasPort) port = u.port;
      }
    } else if (host.contains(':')) {
      final parts = host.split(':');
      server = parts.first;
      port = int.tryParse(parts.last) ?? port;
    }

    String? confText;
    final containers = json['containers'];
    if (containers is List && containers.isNotEmpty) {
      final c0 = containers.first;
      if (c0 is Map) {
        final awg = c0['awg'];
        if (awg is Map) {
          final last = awg['last_config'] ?? awg['lastConfig'];
          if (last is String) {
            try {
              final inner = jsonDecode(last);
              if (inner is Map) {
                confText = '${inner['config'] ?? ''}';
              }
            } catch (_) {
              confText = last;
            }
          }
        }
      }
    }

    if (confText != null && confText.contains('[Interface]')) {
      final fromConf = _parseWireGuardConf(
        confText,
        name: name,
        rawUri: vpnUri,
      );
      if (fromConf != null) return fromConf;
    }

    return Profile(
      id: _uuid.v4(),
      name: name.isEmpty ? 'AWG' : name,
      protocol: ProxyProtocol.awg,
      server: server.isEmpty ? 'awg' : server,
      serverPort: port,
      outbound: {
        'type': 'awg',
        'amnezia': json,
        if (confText != null && confText.isNotEmpty) 'awg_conf': confText,
      },
      rawUri: vpnUri,
    );
  }

  static List<Profile> parseConfBlocks(String text) =>
      _parseWireGuardConfs(text);

  static List<Profile> _parseWireGuardConfs(String text) {
    final blocks = text.split(RegExp(r'(?=\[Interface\])'));
    final out = <Profile>[];
    var i = 0;
    for (final block in blocks) {
      final b = block.trim();
      if (!b.contains('[Interface]')) continue;
      final p = _parseWireGuardConf(b, name: 'AWG ${++i}');
      if (p != null) out.add(p);
    }
    return out;
  }

  static Profile? _parseWireGuardConf(
    String conf, {
    required String name,
    String? rawUri,
  }) {
    final lines = conf.split(RegExp(r'[\r\n]+'));
    final iface = <String, String>{};
    final peer = <String, String>{};
    var section = '';
    for (final line in lines) {
      final t = line.trim();
      if (t.isEmpty || t.startsWith('#')) continue;
      if (t.startsWith('[') && t.endsWith(']')) {
        section = t.substring(1, t.length - 1).toLowerCase();
        continue;
      }
      final eq = t.indexOf('=');
      if (eq <= 0) continue;
      final key = t.substring(0, eq).trim();
      final val = t.substring(eq + 1).trim();
      if (section == 'interface') {
        iface[key] = val;
      } else if (section == 'peer') {
        peer[key] = val;
      }
    }

    final endpoint = peer['Endpoint'] ?? peer['endpoint'] ?? '';
    if (endpoint.isEmpty && iface['PrivateKey'] == null) return null;

    var server = '';
    var port = 51820;
    if (endpoint.isNotEmpty) {
      final hostPort = endpoint.split(':');
      server = hostPort.first;
      if (hostPort.length > 1) {
        port = int.tryParse(hostPort.last) ?? port;
      }
    }

    final isAwg = iface.keys.any((k) {
      final lk = k.toLowerCase();
      return lk == 'jc' ||
          lk == 'jmin' ||
          lk == 'jmax' ||
          (lk.startsWith('h') && lk.length == 2);
    });

    final protocol = isAwg ? ProxyProtocol.awg : ProxyProtocol.wireguard;

    return Profile(
      id: _uuid.v4(),
      name: name,
      protocol: protocol,
      server: server,
      serverPort: port,
      outbound: {
        'type': protocol == ProxyProtocol.awg ? 'awg' : 'wireguard',
        'awg_conf': conf,
        'interface': iface,
        'peer': peer,
        'server': server,
        'server_port': port,
        if (iface['PrivateKey'] != null) 'private_key': iface['PrivateKey'],
        if (peer['PublicKey'] != null) 'peer_public_key': peer['PublicKey'],
        if (peer['PresharedKey'] != null)
          'pre_shared_key': peer['PresharedKey'],
        if ((iface['Address'] ?? iface['address']) != null)
          'local_address': (iface['Address'] ?? iface['address'])!
              .split(',')
              .map((e) => e.trim())
              .where((e) => e.isNotEmpty)
              .toList(),
        if (int.tryParse(iface['MTU'] ?? iface['mtu'] ?? '') != null)
          'mtu': int.parse(iface['MTU'] ?? iface['mtu']!),
        if (int.tryParse(
              peer['PersistentKeepalive'] ?? peer['persistentkeepalive'] ?? '',
            ) !=
            null)
          'persistent_keepalive_interval': int.parse(
            peer['PersistentKeepalive'] ?? peer['persistentkeepalive']!,
          ),
      },
      rawUri: rawUri,
    );
  }

  static List<Profile> _parseJsonFeed(String text) {
    try {
      final decoded = jsonDecode(text);
      if (decoded is! Map) return [];
      final tunnels = decoded['tunnels'];
      if (tunnels is List) {
        final out = <Profile>[];
        for (final t in tunnels) {
          if (t is! Map) continue;
          final conf = t['wg_quick_config'] ?? t['config'];
          if (conf is! String) continue;
          final name = '${t['name'] ?? t['id'] ?? 'AWG'}';
          final p = _parseWireGuardConf(conf, name: name);
          if (p != null) out.add(p);
        }
        return out;
      }
    } catch (_) {}
    return [];
  }

  static String? _tryBase64(String input) {
    try {
      var s = input.replaceAll(RegExp(r'\s+'), '');
      s = s.replaceAll('-', '+').replaceAll('_', '/');
      final pad = s.length % 4;
      if (pad != 0) s = s.padRight(s.length + (4 - pad), '=');
      final text = utf8.decode(base64.decode(s), allowMalformed: true);
      if (text.contains('vpn://') ||
          text.contains('[Interface]') ||
          text.contains('://') ||
          text.trimLeft().startsWith('{')) {
        return text;
      }
    } catch (_) {}
    return null;
  }
}
