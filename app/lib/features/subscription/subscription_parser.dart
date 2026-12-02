import 'dart:convert';

import 'package:uuid/uuid.dart';
import 'package:vpn_mastery/features/subscription/awg_subscription_parser.dart';
import 'package:vpn_mastery/features/subscription/subscription_kind.dart';
import 'package:vpn_mastery/features/subscription/trusttunnel_deep_link.dart';
import 'package:vpn_mastery/features/subscription/uri_parsers.dart';
import 'package:vpn_mastery/models/profile.dart';
import 'package:vpn_mastery/models/proxy_group.dart';
import 'package:yaml/yaml.dart';

class SubscriptionParseResult {
  const SubscriptionParseResult({
    this.profiles = const [],
    this.groups = const [],
  });

  final List<Profile> profiles;
  final List<ProxyGroup> groups;

  static const empty = SubscriptionParseResult();
}

class SubscriptionParser {
  static const _uuid = Uuid();

  /// Parses subscription HTTP body; routes `/awg/` URLs to [AwgSubscriptionParser].
  static SubscriptionParseResult parseSubscriptionDetailed(
    String raw, {
    String? subscriptionUrl,
  }) {
    if (SubscriptionKind.isAwgUrl(subscriptionUrl)) {
      final awg = AwgSubscriptionParser.parse(raw);
      if (awg.isNotEmpty) return SubscriptionParseResult(profiles: awg);
    }
    return parseDetailed(raw);
  }

  /// Backwards-compatible profile-only entry point.
  static List<Profile> parseSubscription(
    String raw, {
    String? subscriptionUrl,
  }) =>
      parseSubscriptionDetailed(raw, subscriptionUrl: subscriptionUrl).profiles;

  /// Backwards-compatible profile-only entry point.
  static List<Profile> parse(String raw) => parseDetailed(raw).profiles;

  static SubscriptionParseResult parseDetailed(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return SubscriptionParseResult.empty;

    if (trimmed.startsWith('{') || trimmed.startsWith('[')) {
      final fromJson = _parseJsonDetailed(trimmed);
      if (fromJson.profiles.isNotEmpty) {
        return _withConfBlocks(fromJson, trimmed);
      }
    }

    if (trimmed.contains('proxies:')) {
      final clash = _parseClashDetailed(trimmed);
      if (clash.profiles.isNotEmpty) {
        return _withConfBlocks(clash, trimmed);
      }
    }

    final decoded = _tryBase64(trimmed);
    if (decoded != null) {
      final lines = _parseLines(decoded);
      if (lines.isNotEmpty) {
        return _withConfBlocks(
          SubscriptionParseResult(profiles: lines),
          decoded,
        );
      }
      final decodedTrimmed = decoded.trimLeft();
      if (decodedTrimmed.startsWith('{') || decodedTrimmed.startsWith('[')) {
        final fromJson = _parseJsonDetailed(decoded);
        if (fromJson.profiles.isNotEmpty) {
          return _withConfBlocks(fromJson, decoded);
        }
      }
      if (decoded.contains('proxies:')) {
        final clash = _parseClashDetailed(decoded);
        if (clash.profiles.isNotEmpty) {
          return _withConfBlocks(clash, decoded);
        }
      }
      final onlyConf = AwgSubscriptionParser.parseConfBlocks(decoded);
      if (onlyConf.isNotEmpty) {
        return SubscriptionParseResult(profiles: onlyConf);
      }
    }

    final lines = _parseLines(trimmed);
    if (lines.isNotEmpty) {
      return _withConfBlocks(SubscriptionParseResult(profiles: lines), trimmed);
    }
    final conf = AwgSubscriptionParser.parseConfBlocks(trimmed);
    return SubscriptionParseResult(profiles: conf);
  }

  static SubscriptionParseResult _withConfBlocks(
    SubscriptionParseResult found,
    String text,
  ) {
    if (!text.contains('[Interface]')) return found;
    final extra = AwgSubscriptionParser.parseConfBlocks(text);
    if (extra.isEmpty) return found;
    return SubscriptionParseResult(
      profiles: [...found.profiles, ...extra],
      groups: found.groups,
    );
  }

  static String? _tryBase64(String input) {
    try {
      var s = input.replaceAll(RegExp(r'\s+'), '');
      s = s.replaceAll('-', '+').replaceAll('_', '/');
      final pad = s.length % 4;
      if (pad != 0) s = s.padRight(s.length + (4 - pad), '=');
      final text = utf8.decode(base64.decode(s), allowMalformed: true);
      if (text.contains('://') ||
          text.contains('proxies:') ||
          text.contains('[Interface]') ||
          text.trimLeft().startsWith('{')) {
        return text;
      }
    } catch (_) {}
    return null;
  }

  static List<Profile> _parseLines(String text) {
    final out = <Profile>[];
    var samples = 0;
    for (final line in text.split(RegExp(r'[\r\n]+'))) {
      final t = line.trim();
      if (t.isEmpty || t.startsWith('#')) continue;
      if (t.toLowerCase().startsWith('vpn://')) {
        final vpn = AwgSubscriptionParser.parse(
          t,
          // Do not fall back into SubscriptionParser.parse for a single line:
          // that is the cycle a broken vpn:// blob used to trigger.
          allowGenericFallback: false,
        );
        if (vpn.isNotEmpty) {
          out.addAll(vpn);
        } else if (samples < 20) {
          samples++;
          // ignore: avoid_print
          print('THUJIA_SUBS_DROP scheme=vpn len=${t.length}');
        }
        // A failed Amnezia blob must not become a bogus generic profile.
        continue;
      }
      final profile = UriParsers.parseShareLink(t, id: _uuid.v4());
      if (profile != null) {
        out.add(profile);
      } else if (samples < 20) {
        samples++;
        final colon = t.indexOf(':');
        final scheme = colon > 0 ? t.substring(0, colon).toLowerCase() : '?';
        final diag = scheme == 'tt' ? ' ${TrustTunnelDeepLink.diagnose(t)}' : '';
        // ignore: avoid_print
        print('THUJIA_SUBS_DROP scheme=$scheme len=${t.length}$diag');
      }
    }
    return out;
  }
  static SubscriptionParseResult _parseJsonDetailed(String text) {
    try {
      final decoded = jsonDecode(text);
      final items = <dynamic>[];
      if (decoded is List) {
        items.addAll(decoded);
      } else if (decoded is Map) {
        final o = decoded['outbounds'];
        if (o is List) {
          items.addAll(o);
        } else if (decoded['type'] != null || decoded['protocol'] != null) {
          items.add(decoded);
        }
      }
      final result = <Profile>[];
      for (final item in items) {
        if (item is! Map) continue;
        final map = Map<String, dynamic>.from(item);
        final type =
            (map['type'] as String?)?.toLowerCase() ??
            (map['protocol'] as String?)?.toLowerCase();
        final protocol = switch (type) {
          'vless' => ProxyProtocol.vless,
          'vmess' => ProxyProtocol.vmess,
          'trojan' => ProxyProtocol.trojan,
          'shadowsocks' => ProxyProtocol.shadowsocks,
          'socks' || 'socks5' => ProxyProtocol.socks5,
          'http' => ProxyProtocol.httpProxy,
          'wireguard' => ProxyProtocol.wireguard,
          'hysteria2' || 'hy2' => ProxyProtocol.hysteria2,
          'naive' => ProxyProtocol.naive,
          'anytls' || 'any-tls' => ProxyProtocol.anytls,
          'tuic' => ProxyProtocol.tuic,
          'mieru' => ProxyProtocol.mieru,
          'qwdtt' || 'wdtt' => ProxyProtocol.qwdtt,
          'csqtt' => ProxyProtocol.csqtt,
          'openflux' => ProxyProtocol.openflux,
          'olcrtc' => ProxyProtocol.olcrtc,
          'awg' || 'amnezia-wireguard' || 'amneziawg' => ProxyProtocol.awg,
          // mtproto / mtg — Telegram-only, never a system VPN
          'tun' || 'tunnel' => ProxyProtocol.panelInbound,
          _ => ProxyProtocol.unknown,
        };
        if (protocol == ProxyProtocol.unknown) continue;
        final outbound = _asSingboxOutbound(map);
        if (outbound.isEmpty) continue;
        final name = (map['tag'] as String?)?.isNotEmpty == true
            ? map['tag'] as String
            : (map['ps'] as String?)?.isNotEmpty == true
            ? map['ps'] as String
            : '${protocol.label} ${outbound['server'] ?? ''}';
        result.add(
          Profile(
            id: _uuid.v4(),
            name: name,
            protocol: protocol,
            server: '${outbound['server'] ?? ''}',
            serverPort: _asInt(outbound['server_port']) ?? 0,
            outbound: outbound,
          ),
        );
      }
      return SubscriptionParseResult(
        profiles: result,
        groups: _parseJsonGroups(decoded),
      );
    } catch (_) {
      return SubscriptionParseResult.empty;
    }
  }

  static List<ProxyGroup> _parseJsonGroups(dynamic decoded) {
    if (decoded is! Map) return const [];
    final groups = <ProxyGroup>[];
    final outbounds = decoded['outbounds'];
    if (outbounds is List) {
      for (final item in outbounds) {
        if (item is! Map) continue;
        final map = Map<String, dynamic>.from(item);
        final type = ProxyGroupTypeX.fromWire('${map['type'] ?? ''}');
        if (type == ProxyGroupType.unknown) continue;
        final name = '${map['tag'] ?? ''}'.trim();
        final members = (map['outbounds'] as List? ?? const [])
            .map((e) => '$e'.trim())
            .where((e) => e.isNotEmpty)
            .toList();
        if (name.isEmpty || members.isEmpty) continue;
        final def = '${map['default'] ?? ''}'.trim();
        groups.add(
          ProxyGroup(
            name: name,
            type: type,
            members: members,
            url: map['url']?.toString(),
            intervalSeconds: _asInt(map['interval']),
            toleranceMs: _asInt(map['tolerance']),
            selected: def.isEmpty ? null : def,
          ),
        );
      }
    }
    // Xray JSON keeps balancers under routing.balancers.
    final routing = decoded['routing'];
    if (routing is Map) {
      final balancers = routing['balancers'];
      if (balancers is List) {
        for (final item in balancers) {
          if (item is! Map) continue;
          final map = Map<String, dynamic>.from(item);
          final name = '${map['tag'] ?? ''}'.trim();
          final selector = (map['selector'] as List? ?? const [])
              .map((e) => '$e'.trim())
              .where((e) => e.isNotEmpty)
              .toList();
          if (name.isEmpty || selector.isEmpty) continue;
          final rawStrategy = map['strategy'];
          final strategy = rawStrategy is Map
              ? '${rawStrategy['type'] ?? ''}'
              : '${rawStrategy ?? ''}';
          groups.add(
            ProxyGroup(
              name: name,
              type: ProxyGroupTypeX.fromWire(strategy),
              members: selector,
            ),
          );
        }
      }
    }
    return groups;
  }

  static SubscriptionParseResult _parseClashDetailed(String text) {
    try {
      final doc = loadYaml(text);
      if (doc is! YamlMap) return SubscriptionParseResult.empty;
      final proxies = doc['proxies'];
      if (proxies is! YamlList) return SubscriptionParseResult.empty;
      final result = <Profile>[];
      for (final item in proxies) {
        if (item is! YamlMap) continue;
        final map = _yamlMap(item);
        final profile = ClashMapper.toProfile(map, id: _uuid.v4());
        if (profile != null) result.add(profile);
      }
      final groups = <ProxyGroup>[];
      final rawGroups = doc['proxy-groups'] ?? doc['proxy_groups'];
      if (rawGroups is YamlList) {
        for (final item in rawGroups) {
          if (item is! YamlMap) continue;
          final map = _yamlMap(item);
          final name = '${map['name'] ?? ''}'.trim();
          final type = ProxyGroupTypeX.fromWire('${map['type'] ?? ''}');
          final members = (map['proxies'] as List? ?? const [])
              .map((e) => '$e'.trim())
              .where((e) => e.isNotEmpty)
              .toList();
          if (name.isEmpty ||
              members.isEmpty ||
              type == ProxyGroupType.unknown) {
            continue;
          }
          groups.add(
            ProxyGroup(
              name: name,
              type: type,
              members: members,
              url: map['url']?.toString(),
              intervalSeconds: _asInt(map['interval']),
              toleranceMs: _asInt(map['tolerance']),
            ),
          );
        }
      }
      return SubscriptionParseResult(profiles: result, groups: groups);
    } catch (_) {
      return SubscriptionParseResult.empty;
    }
  }

  static Map<String, dynamic> _yamlMap(YamlMap map) {
    final out = <String, dynamic>{};
    map.forEach((k, v) => out[k.toString()] = _yamlVal(v));
    return out;
  }

  static dynamic _yamlVal(dynamic v) {
    if (v is YamlMap) return _yamlMap(v);
    if (v is YamlList) return v.map(_yamlVal).toList();
    return v;
  }

  static int? _asInt(dynamic v) {
    if (v is int) return v;
    if (v is num) return v.toInt();
    if (v is String) return int.tryParse(v);
    return null;
  }

  /// sing-box outbound as-is, or Xray outbound (`protocol` + streamSettings).
  static Map<String, dynamic> _asSingboxOutbound(Map<String, dynamic> map) {
    final protocol = '${map['protocol'] ?? map['type'] ?? ''}'.toLowerCase();
    if (protocol == 'tun' || protocol == 'tunnel') {
      return {
        'type': 'direct',
        'panel_protocol': protocol,
        'server': '${map['listen'] ?? map['server'] ?? ''}',
        'server_port': _asInt(map['listen_port'] ?? map['port']) ?? 0,
      };
    }
    if (protocol == 'qwdtt' || protocol == 'wdtt') {
      final peer = '${map['peer'] ?? ''}'.trim().isNotEmpty
          ? '${map['peer']}'.trim()
          : (map['server'] != null
                ? '${map['server']}:${map['server_port'] ?? map['port'] ?? 0}'
                : '');
      if (peer.isEmpty) return {};
      final hostPort = peer.split(':');
      return {
        'type': 'qwdtt',
        'peer': peer,
        'server': '${map['server'] ?? hostPort.first}',
        'server_port':
            _asInt(map['server_port'] ?? map['port']) ??
            (hostPort.length > 1 ? int.tryParse(hostPort.last) ?? 0 : 0),
        if (map['hashes'] != null || map['vk'] != null)
          'hashes': '${map['hashes'] ?? map['vk']}',
        if (map['password'] != null || map['pass'] != null)
          'password': '${map['password'] ?? map['pass']}',
        'workers': _asInt(map['workers'] ?? map['n']) ?? 16,
      };
    }
    if (protocol == 'csqtt') {
      final peer = '${map['peer'] ?? ''}'.trim().isNotEmpty
          ? '${map['peer']}'.trim()
          : (map['server'] != null
                ? '${map['server']}:${map['server_port'] ?? map['port'] ?? 0}'
                : '');
      if (peer.isEmpty) return {};
      final hostPort = peer.split(':');
      return {
        'type': 'csqtt',
        'peer': peer,
        'server': '${map['server'] ?? hostPort.first}',
        'server_port':
            _asInt(map['server_port'] ?? map['port']) ??
            (hostPort.length > 1 ? int.tryParse(hostPort.last) ?? 0 : 0),
        if (map['hashes'] != null || map['vk'] != null)
          'hashes': '${map['hashes'] ?? map['vk']}'.replaceAll('+', ','),
        if (map['password'] != null || map['pass'] != null)
          'password': '${map['password'] ?? map['pass']}',
        'workers': _asInt(map['workers'] ?? map['n']) ?? 18,
      };
    }
    if (map['server'] != null && map['type'] != null) {
      final outbound = Map<String, dynamic>.from(map)..remove('tag');
      if (protocol == 'socks5') outbound['type'] = 'socks';
      return outbound;
    }
    final settings = map['settings'];
    final stream = map['streamSettings'] ?? map['stream_settings'];
    if (settings is! Map) {
      if (map['server'] != null) {
        return Map<String, dynamic>.from(map)..remove('tag');
      }
      return {};
    }

    String server = '';
    int port = 0;
    final outbound = <String, dynamic>{'type': protocol};

    if (protocol == 'vless' || protocol == 'vmess') {
      final vnext = settings['vnext'];
      if (vnext is List && vnext.isNotEmpty && vnext.first is Map) {
        final node = Map<String, dynamic>.from(vnext.first as Map);
        server = '${node['address'] ?? ''}';
        port = _asInt(node['port']) ?? 0;
        final users = node['users'];
        if (users is List && users.isNotEmpty && users.first is Map) {
          final user = Map<String, dynamic>.from(users.first as Map);
          outbound['uuid'] = user['id'] ?? user['uuid'];
          if (user['flow'] != null) outbound['flow'] = user['flow'];
          if (user['alterId'] != null || user['alter_id'] != null) {
            outbound['alter_id'] = _asInt(user['alterId'] ?? user['alter_id']);
          }
          if (user['security'] != null) outbound['security'] = user['security'];
        }
      }
    } else if (protocol == 'trojan' || protocol == 'shadowsocks') {
      final servers = settings['servers'];
      if (servers is List && servers.isNotEmpty && servers.first is Map) {
        final node = Map<String, dynamic>.from(servers.first as Map);
        server = '${node['address'] ?? ''}';
        port = _asInt(node['port']) ?? 0;
        if (node['password'] != null) outbound['password'] = node['password'];
        if (node['method'] != null) outbound['method'] = node['method'];
      }
    }

    if (server.isEmpty) return {};
    outbound['server'] = server;
    outbound['server_port'] = port;

    if (stream is Map) {
      final net = '${stream['network'] ?? 'tcp'}'.toLowerCase();
      if (net != 'tcp' && net.isNotEmpty) {
        outbound['transport'] = _xrayTransport(net, stream);
      }
      final security = '${stream['security'] ?? ''}'.toLowerCase();
      if (security == 'tls' || security == 'reality' || security == 'xtls') {
        outbound['tls'] = _xrayTls(stream, server);
      }
      final mask = stream['finalmask'];
      if (mask is Map && mask.isNotEmpty) {
        outbound['finalmask'] = Map<String, dynamic>.from(mask);
      }
    }
    return outbound;
  }

  static Map<String, dynamic> _xrayTransport(String net, Map stream) {
    switch (net) {
      case 'grpc':
        final g = stream['grpcSettings'] ?? stream['grpc_settings'];
        final service = g is Map
            ? '${g['serviceName'] ?? g['service_name'] ?? ''}'.trim()
            : '';
        return {
          'type': 'grpc',
          if (service.isNotEmpty) 'service_name': service,
        };
      case 'ws':
        final w = stream['wsSettings'] ?? stream['ws_settings'];
        return {
          'type': 'ws',
          if (w is Map && w['path'] != null) 'path': w['path'],
          if (w is Map && w['headers'] != null) 'headers': w['headers'],
        };
      case 'xhttp':
      case 'splithttp':
        final x =
            stream['xhttpSettings'] ??
            stream['xhttp_settings'] ??
            stream['splithttpSettings'];
        return {
          'type': 'xhttp',
          'path': x is Map ? (x['path'] ?? '/') : '/',
          if (x is Map && x['host'] != null) 'host': x['host'],
          if (x is Map && x['mode'] != null) 'mode': x['mode'],
        };
      default:
        return {'type': net};
    }
  }

  static Map<String, dynamic> _xrayTls(Map stream, String fallbackServer) {
    final security = '${stream['security']}'.toLowerCase();
    if (security == 'reality') {
      final r = stream['realitySettings'] ?? stream['reality_settings'];
      final rm = r is Map ? Map<String, dynamic>.from(r) : <String, dynamic>{};
      return {
        'enabled': true,
        'server_name': rm['serverName'] ?? rm['server_name'] ?? fallbackServer,
        'utls': {'enabled': true, 'fingerprint': rm['fingerprint'] ?? 'chrome'},
        'reality': {
          'enabled': true,
          'public_key': rm['publicKey'] ?? rm['public_key'],
          if ((rm['shortId'] ?? rm['short_id']) != null)
            'short_id': rm['shortId'] ?? rm['short_id'],
        },
      };
    }
    final t = stream['tlsSettings'] ?? stream['tls_settings'];
    final tm = t is Map ? Map<String, dynamic>.from(t) : <String, dynamic>{};
    return {
      'enabled': true,
      'server_name': tm['serverName'] ?? tm['server_name'] ?? fallbackServer,
      if (tm['allowInsecure'] == true) 'insecure': true,
      if (tm['alpn'] is List) 'alpn': tm['alpn'],
      if (tm['fingerprint'] != null)
        'utls': {'enabled': true, 'fingerprint': tm['fingerprint']},
    };
  }
}

class ClashMapper {
  static Profile? toProfile(Map<String, dynamic> p, {required String id}) {
    final type = (p['type'] as String?)?.toLowerCase();
    final name = (p['name'] as String?) ?? 'node';
    final server = p['server']?.toString() ?? '';
    final port = _int(p['port']) ?? 0;
    const panelTypes = {'tun', 'tunnel'};
    if (type == null) return null;
    if (!panelTypes.contains(type) && (server.isEmpty || port == 0)) {
      return null;
    }

    late final ProxyProtocol protocol;
    late final Map<String, dynamic> outbound;

    switch (type) {
      case 'vless':
        protocol = ProxyProtocol.vless;
        outbound = {
          'type': 'vless',
          'server': server,
          'server_port': port,
          'uuid': p['uuid'],
          if (p['flow'] != null) 'flow': p['flow'],
          ..._tls(p, fallbackServer: server),
          ..._transport(p),
        };
        _ensureTransportTls(outbound);
      case 'vmess':
        protocol = ProxyProtocol.vmess;
        outbound = {
          'type': 'vmess',
          'server': server,
          'server_port': port,
          'uuid': p['uuid'],
          'security': p['cipher'] ?? 'auto',
          'alter_id': _int(p['alterId']) ?? 0,
          ..._tls(p, fallbackServer: server),
          ..._transport(p),
        };
        _ensureTransportTls(outbound);
      case 'trojan':
        protocol = ProxyProtocol.trojan;
        outbound = {
          'type': 'trojan',
          'server': server,
          'server_port': port,
          'password': p['password'],
          ..._tls(p, defaultOn: true, fallbackServer: server),
          ..._transport(p),
        };
        _ensureTransportTls(outbound);
      case 'ss':
      case 'shadowsocks':
        protocol = ProxyProtocol.shadowsocks;
        final pluginRaw = '${p['plugin'] ?? ''}'.trim();
        String? pluginName;
        String? pluginOpts;
        if (pluginRaw.isNotEmpty) {
          final semi = pluginRaw.indexOf(';');
          if (semi < 0) {
            pluginName = pluginRaw;
          } else {
            pluginName = pluginRaw.substring(0, semi);
            pluginOpts = pluginRaw.substring(semi + 1);
          }
        }
        final optsFromClash = p['plugin-opts'] ?? p['plugin_opts'];
        if (optsFromClash != null) {
          pluginOpts = optsFromClash is Map
              ? optsFromClash.entries
                    .map((e) => '${e.key}=${e.value}')
                    .join(';')
              : '$optsFromClash';
        }
        outbound = {
          'type': 'shadowsocks',
          'server': server,
          'server_port': port,
          'method': p['cipher'],
          'password': p['password'],
          if (pluginName != null && pluginName.isNotEmpty) 'plugin': pluginName,
          if (pluginOpts != null && pluginOpts.isNotEmpty)
            'plugin_opts': pluginOpts,
        };
      case 'socks5':
        protocol = ProxyProtocol.socks5;
        outbound = {
          'type': 'socks',
          'server': server,
          'server_port': port,
          'version': '5',
          if ('${p['username'] ?? ''}'.isNotEmpty) 'username': p['username'],
          if ('${p['password'] ?? ''}'.isNotEmpty) 'password': p['password'],
          if (p['udp'] != true) 'network': 'tcp',
        };
      case 'http':
        protocol = ProxyProtocol.httpProxy;
        outbound = {
          'type': 'http',
          'server': server,
          'server_port': port,
          if ('${p['username'] ?? ''}'.isNotEmpty) 'username': p['username'],
          if ('${p['password'] ?? ''}'.isNotEmpty) 'password': p['password'],
          ..._tls(p, fallbackServer: server),
        };
      case 'wireguard':
        protocol = ProxyProtocol.wireguard;
        outbound = {
          'type': 'wireguard',
          'server': server,
          'server_port': port,
          'private_key': p['private-key'] ?? p['privateKey'],
          'peer_public_key': p['public-key'] ?? p['publicKey'],
          'local_address': [
            if (p['ip'] != null)
              p['ip'].toString().contains('/') ? p['ip'] : '${p['ip']}/32',
            if (p['ipv6'] != null)
              p['ipv6'].toString().contains('/')
                  ? p['ipv6']
                  : '${p['ipv6']}/128',
          ],
          if (_int(p['mtu']) != null) 'mtu': _int(p['mtu']),
          if (p['preshared-key'] != null || p['preshared_key'] != null)
            'pre_shared_key': p['preshared-key'] ?? p['preshared_key'],
          if (_int(p['persistent-keepalive'] ?? p['keepalive']) != null)
            'persistent_keepalive_interval': _int(
              p['persistent-keepalive'] ?? p['keepalive'],
            ),
        };
      case 'hysteria2':
        protocol = ProxyProtocol.hysteria2;
        final obfsType = '${p['obfs'] ?? p['obfuscation'] ?? ''}'.toLowerCase();
        final obfsPass =
            p['obfs-password'] ?? p['obfs_password'] ?? p['obfsPassword'];
        outbound = {
          'type': 'hysteria2',
          'server': server,
          'server_port': port,
          if (p['password'] != null) 'password': p['password'],
          if (obfsType == 'salamander' ||
              obfsType == 'gecko' ||
              (obfsPass != null && '$obfsPass'.isNotEmpty))
            'obfs': {
              'type': obfsType.isEmpty ? 'salamander' : obfsType,
              if (obfsPass != null && '$obfsPass'.isNotEmpty)
                'password': obfsPass,
            },
          ..._tls(p, defaultOn: true),
        };
        final hyTls = outbound['tls'];
        if (hyTls is Map) {
          // libbox HY2 is QUIC; fingerprint/uTLS is not supported.
          hyTls.remove('utls');
        }
      case 'naive':
      case 'naiveproxy':
        protocol = ProxyProtocol.naive;
        final sni = p['sni'] ?? p['servername'] ?? p['server_name'] ?? server;
        outbound = {
          'type': 'naive',
          'server': server,
          'server_port': port,
          if (p['username'] != null) 'username': p['username'],
          if (p['password'] != null) 'password': p['password'],
          if (p['quic'] == true ||
              '${p['network'] ?? ''}'.toLowerCase() == 'quic')
            'quic': true,
          if (_int(p['insecure-concurrency'] ?? p['insecure_concurrency']) !=
              null)
            'insecure_concurrency': _int(
              p['insecure-concurrency'] ?? p['insecure_concurrency'],
            ),
          if (p['udp-over-tcp'] == true || p['udp_over_tcp'] == true)
            'udp_over_tcp': {'enabled': true},
          if (p['headers'] is Map)
            'extra_headers': Map<String, dynamic>.from(p['headers'] as Map),
          'tls': {'enabled': true, 'server_name': sni},
        };
      case 'anytls':
      case 'any-tls':
        final pass = '${p['password'] ?? p['pass'] ?? ''}'.trim();
        if (pass.isEmpty) return null;
        protocol = ProxyProtocol.anytls;
        final idleCheck =
            p['idle-session-check-interval'] ??
            p['idle_session_check_interval'];
        final idleTimeout =
            p['idle-session-timeout'] ?? p['idle_session_timeout'];
        final minIdle = _int(p['min-idle-session'] ?? p['min_idle_session']);
        final padding =
            p['padding-scheme'] ?? p['padding_scheme'] ?? p['paddingScheme'];
        outbound = {
          'type': 'anytls',
          'server': server,
          'server_port': port,
          'password': pass,
          'idle_session_check_interval': ?idleCheck,
          'idle_session_timeout': ?idleTimeout,
          'min_idle_session': ?minIdle,
          if (padding is List)
            'padding_scheme': padding.map((e) => '$e').toList(),
          if (padding is String && padding.trim().isNotEmpty)
            'padding_scheme': padding
                .split(',')
                .map((e) => e.trim())
                .where((e) => e.isNotEmpty)
                .toList(),
          ..._tls(p, defaultOn: true, fallbackServer: server),
        };
      case 'tuic':
        protocol = ProxyProtocol.tuic;
        outbound = {
          'type': 'tuic',
          'server': server,
          'server_port': port,
          if (p['uuid'] != null) 'uuid': p['uuid'],
          if (p['password'] != null) 'password': p['password'],
          if (p['congestion-control'] != null ||
              p['congestion_control'] != null)
            'congestion_control':
                p['congestion-control'] ?? p['congestion_control'],
          if (p['udp-relay-mode'] != null || p['udp_relay_mode'] != null)
            'udp_relay_mode': p['udp-relay-mode'] ?? p['udp_relay_mode'],
          if (p['udp-over-stream'] == true || p['udp_over_stream'] == true)
            'udp_over_stream': true,
          ..._tls(p, defaultOn: true, fallbackServer: server),
        };
        final tuicTls = outbound['tls'];
        if (tuicTls is Map) {
          tuicTls.remove('utls');
        }
      case 'mieru':
        protocol = ProxyProtocol.mieru;
        outbound = {
          'type': 'mieru',
          'server': server,
          'server_port': port,
          'username': p['username'],
          'password': p['password'],
          'transport': '${p['transport'] ?? 'TCP'}'.toUpperCase() == 'UDP'
              ? 'UDP'
              : 'TCP',
          if (p['port-range'] != null || p['port_range'] != null)
            'server_ports': ['${p['port-range'] ?? p['port_range']}'],
          if (p['multiplexing'] != null) 'multiplexing': p['multiplexing'],
          if (p['handshake-mode'] != null || p['handshake_mode'] != null)
            'handshake_mode': p['handshake-mode'] ?? p['handshake_mode'],
        };
      case 'qwdtt':
      case 'wdtt':
        protocol = ProxyProtocol.qwdtt;
        final peer = '${p['peer'] ?? ''}'.trim().isNotEmpty
            ? '${p['peer']}'.trim()
            : '$server:$port';
        outbound = {
          'type': 'qwdtt',
          'peer': peer,
          if ('${p['hashes'] ?? p['vk'] ?? p['vk-hashes'] ?? p['vkHashes'] ?? ''}'
              .trim()
              .isNotEmpty)
            'hashes':
                '${p['hashes'] ?? p['vk'] ?? p['vk-hashes'] ?? p['vkHashes']}',
          if ('${p['password'] ?? p['pass'] ?? ''}'.trim().isNotEmpty)
            'password': '${p['password'] ?? p['pass']}',
          'workers': _int(p['workers'] ?? p['n']) ?? 16,
        };
      case 'csqtt':
        protocol = ProxyProtocol.csqtt;
        final csqttPeer = '${p['peer'] ?? ''}'.trim().isNotEmpty
            ? '${p['peer']}'.trim()
            : '$server:$port';
        outbound = {
          'type': 'csqtt',
          'peer': csqttPeer,
          if ('${p['hashes'] ?? p['vk'] ?? p['vk-hashes'] ?? p['vkHashes'] ?? ''}'
              .trim()
              .isNotEmpty)
            'hashes':
                '${p['hashes'] ?? p['vk'] ?? p['vk-hashes'] ?? p['vkHashes']}'
                    .replaceAll('+', ','),
          if ('${p['password'] ?? p['pass'] ?? ''}'.trim().isNotEmpty)
            'password': '${p['password'] ?? p['pass']}',
          'workers': _int(p['workers'] ?? p['n']) ?? 18,
        };
      case 'mtproto':
      case 'mtg':
        return null;
      case 'tun':
      case 'tunnel':
        protocol = ProxyProtocol.panelInbound;
        outbound = {
          'type': 'direct',
          'panel_protocol': type,
          'server': server,
          'server_port': port,
        };
      default:
        return null;
    }

    return Profile(
      id: id,
      name: name,
      protocol: protocol,
      server: server,
      serverPort: port,
      outbound: outbound,
    );
  }

  static Map<String, dynamic> _tls(
    Map<String, dynamic> p, {
    bool defaultOn = false,
    String? fallbackServer,
  }) {
    final reality = p['reality-opts'] ?? p['reality_opts'] ?? p['realityOpts'];
    final pbk =
        p['public-key'] ??
        p['public_key'] ??
        p['pbk'] ??
        (reality is Map
            ? (reality['public-key'] ?? reality['public_key'])
            : null);
    final fp = p['client-fingerprint'] ?? p['fingerprint'] ?? p['fp'];
    final security = '${p['security'] ?? ''}'.toLowerCase();
    if (security == 'none') return {};
    final tlsFlag = '${p['tls'] ?? ''}'.toLowerCase().trim();
    if (tlsFlag == 'false' || tlsFlag == '0' || tlsFlag == 'off') return {};
    final on =
        _truthy(p['tls']) ||
        defaultOn ||
        reality != null ||
        (pbk != null && '$pbk'.isNotEmpty) ||
        fp != null ||
        security == 'tls' ||
        security == 'reality';
    if (!on) return {};
    final sni =
        _nonEmpty(p['servername']) ??
        _nonEmpty(p['sni']) ??
        _nonEmpty(p['server_name']) ??
        _nonEmpty(p['server-name']) ??
        _nonEmpty(p['peer']) ??
        _nonEmpty(fallbackServer);
    final shortId =
        (reality is Map
            ? (reality['short-id'] ?? reality['short_id'] ?? reality['shortId'])
            : null) ??
        p['short-id'] ??
        p['short_id'] ??
        p['sid'];
    final tls = <String, dynamic>{
      'enabled': true,
      'server_name': ?sni,
      if (_truthy(p['skip-cert-verify']) || _truthy(p['insecure']))
        'insecure': true,
      if (fp != null && '$fp'.isNotEmpty)
        'utls': {'enabled': true, 'fingerprint': fp},
    };
    final alpnRaw = p['alpn'];
    if (alpnRaw is List) {
      final alpn = alpnRaw
          .map((e) => '$e'.trim())
          .where((e) => e.isNotEmpty)
          .toList();
      if (alpn.isNotEmpty) tls['alpn'] = alpn;
    } else if (alpnRaw is String && alpnRaw.trim().isNotEmpty) {
      final alpn = alpnRaw
          .split(',')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList();
      if (alpn.isNotEmpty) tls['alpn'] = alpn;
    }
    if (pbk != null && '$pbk'.isNotEmpty) {
      tls['reality'] = {
        'enabled': true,
        'public_key': pbk,
        if (shortId != null && '$shortId'.isNotEmpty) 'short_id': shortId,
      };
    }
    return {'tls': tls};
  }

  static bool _truthy(dynamic v) {
    if (v == true || v == 1) return true;
    final s = '$v'.toLowerCase().trim();
    return s == 'true' || s == '1' || s == 'tls' || s == 'reality';
  }

  static String? _nonEmpty(dynamic v) {
    if (v == null) return null;
    final s = '$v'.trim();
    return s.isEmpty ? null : s;
  }

  static Map<String, dynamic> _transport(Map<String, dynamic> p) {
    var network = (p['network'] as String?)?.toLowerCase();
    // Clash Meta often sets *-opts without network — infer transport type.
    if (network == null || network.isEmpty || network == 'tcp') {
      if (p['grpc-opts'] != null ||
          p['grpc_opts'] != null ||
          p['grpcOpts'] != null) {
        network = 'grpc';
      } else if (p['ws-opts'] != null ||
          p['ws_opts'] != null ||
          p['wsOpts'] != null) {
        network = 'ws';
      } else if (p['xhttp-opts'] != null ||
          p['xhttp_opts'] != null ||
          p['splithttp-opts'] != null) {
        network = 'xhttp';
      } else if (p['httpupgrade-opts'] != null ||
          p['http-upgrade-opts'] != null) {
        network = 'httpupgrade';
      } else if (p['h2-opts'] != null || p['http-opts'] != null) {
        network = 'h2';
      } else if (network == null || network.isEmpty || network == 'tcp') {
        return {};
      }
    }
    final opts =
        p['ws-opts'] ??
        p['ws_opts'] ??
        p['grpc-opts'] ??
        p['grpc_opts'] ??
        p['h2-opts'] ??
        p['http-opts'] ??
        p['httpupgrade-opts'] ??
        p['http-upgrade-opts'] ??
        p['xhttp-opts'] ??
        p['xhttp_opts'] ??
        p['splithttp-opts'] ??
        p['extra'];
    switch (network) {
      case 'ws':
        final ws = opts is Map
            ? Map<String, dynamic>.from(opts)
            : <String, dynamic>{};
        return {
          'transport': {
            'type': 'ws',
            if (ws['path'] != null) 'path': ws['path'],
            if (ws['headers'] != null) 'headers': ws['headers'],
          },
        };
      case 'grpc':
        final grpc = opts is Map
            ? Map<String, dynamic>.from(opts)
            : <String, dynamic>{};
        final service =
            '${grpc['grpc-service-name'] ?? grpc['service_name'] ?? grpc['serviceName'] ?? p['grpc-service-name'] ?? p['serviceName'] ?? p['path'] ?? ''}'
                .trim();
        return {
          'transport': {
            'type': 'grpc',
            if (service.isNotEmpty) 'service_name': service,
          },
        };
      case 'http':
      case 'h2':
        final http = opts is Map
            ? Map<String, dynamic>.from(opts)
            : <String, dynamic>{};
        return {
          'transport': {
            'type': 'http',
            if (http['path'] != null) 'path': http['path'],
            if (http['host'] != null)
              'host': http['host'] is List ? http['host'] : [http['host']],
          },
        };
      case 'httpupgrade':
      case 'http_upgrade':
        final hu = opts is Map
            ? Map<String, dynamic>.from(opts)
            : <String, dynamic>{};
        return {
          'transport': {
            'type': 'httpupgrade',
            if (hu['host'] != null || p['host'] != null)
              'host': hu['host'] ?? p['host'],
            if (hu['path'] != null || p['path'] != null)
              'path': hu['path'] ?? p['path'],
          },
        };
      case 'xhttp':
      case 'splithttp':
      case 'split-http':
        final xh = opts is Map
            ? Map<String, dynamic>.from(opts)
            : <String, dynamic>{};
        return {
          'transport': {
            'type': 'xhttp',
            if (xh['host'] != null || p['host'] != null)
              'host': xh['host'] ?? p['host'],
            'path': xh['path'] ?? p['path'] ?? '/',
            if (xh['mode'] != null || p['mode'] != null)
              'mode': xh['mode'] ?? p['mode'],
            if (xh['headers'] != null) 'headers': xh['headers'],
          },
        };
      default:
        return {};
    }
  }

  static int? _int(dynamic v) {
    if (v is int) return v;
    if (v is num) return v.toInt();
    if (v is String) return int.tryParse(v);
    return null;
  }

  static void _ensureTransportTls(Map<String, dynamic> outbound) {
    final transport = outbound['transport'];
    if (transport is! Map) return;
    final t = '${transport['type']}';
    if (t != 'xhttp' && t != 'grpc' && t != 'ws' && t != 'httpupgrade') return;
    final alpn = t == 'grpc' ? <String>['h2'] : <String>['h2', 'http/1.1'];
    final tlsRaw = outbound['tls'];
    if (tlsRaw is Map) {
      final tls = Map<String, dynamic>.from(tlsRaw);
      outbound['tls'] = tls;
      if (tls['enabled'] == false) return;
      final reality = tls['reality'];
      final isReality = reality is Map && reality['enabled'] == true;
      // gRPC requires h2 even with REALITY.
      if (t == 'grpc') {
        tls['alpn'] = <String>['h2'];
      } else if (!isReality) {
        tls.putIfAbsent('alpn', () => alpn);
      }
      if (tls['server_name'] == null || '${tls['server_name']}'.isEmpty) {
        tls['server_name'] = outbound['server'];
      }
    }
    // Do not invent TLS for grpc-opts without tls/sni (h2c / security=none).
  }
}
