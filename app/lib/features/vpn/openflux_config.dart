import 'dart:convert';

import 'package:vpn_mastery/features/subscription/openflux_uri.dart';
import 'package:vpn_mastery/models/profile.dart';
import 'package:vpn_mastery/services/app_bypass.dart';
import 'package:vpn_mastery/services/geo_route.dart';
import 'package:vpn_mastery/services/tun_tech_options.dart';

class OpenfluxConfigBuilder {
  static const socksPort = 10816;
  static const probeSocksBasePort = 10910;

  static String build(
    Profile profile, {
    AppBypassMode bypassMode = AppBypassMode.off,
    List<String> bypassPackages = const [],
    TunTechOptions tech = const TunTechOptions(),
    RoutePolicy? route,
    int socksListenPort = socksPort,
  }) {
    if (!OpenfluxUri.isConnectable(profile)) {
      throw StateError('OpenFlux profile missing direct dial or secret');
    }
    final policy = route ??
        RoutePolicy(bypassMode: bypassMode, packages: bypassPackages);
    final ob = profile.outbound;
    return jsonEncode({
      'secret': '${ob['secret']}'.trim(),
      'context': '${ob['context'] ?? OpenfluxUri.defaultContext}'.trim(),
      'negotiate': true,
      'codec': '${ob['codec'] ?? 'batched'}'.trim(),
      'socks_port': socksListenPort,
      'transports': ob['transports'],
      if (policy.bypassMode != AppBypassMode.off && policy.packages.isNotEmpty)
        '_thujia_bypass': {
          'mode': policy.bypassMode.name,
          'packages': policy.packages,
        },
      '_thujia_tun': {'mtu': tech.mtu},
      '_thujia_route': policy.toMeta(),
      if (tech.verboseLogs) '_thujia_trace': true,
    });
  }

  /// Client `.conf`. [secretPath] is written beside it; the secret stays out
  /// of the conf so a log of the file is not the key.
  static String renderConf({
    required String configJson,
    required String secretPath,
    required int socksListenPort,
  }) {
    final map = _map(configJson);
    final context = '${map['context'] ?? OpenfluxUri.defaultContext}'.trim();
    final codec = '${map['codec'] ?? 'batched'}'.trim();
    final buf = StringBuffer()
      ..writeln('[Interface]')
      ..writeln('Role = client')
      ..writeln('Inbound = socks5')
      ..writeln('Codec = $codec')
      ..writeln('Socks5 = 127.0.0.1:$socksListenPort')
      ..writeln('EncryptionKeyFile = $secretPath')
      ..writeln('URL = $context')
      ..writeln('SessionContext = $context');
    final transports = map['transports'];
    if (transports is List) {
      for (final item in transports) {
        if (item is! Map) continue;
        final type = '${item['type'] ?? ''}'.trim();
        if (type.isEmpty) continue;
        final name = '${item['name'] ?? type}'.trim();
        final priority = item['priority'] is int
            ? item['priority']
            : int.tryParse('${item['priority'] ?? ''}') ?? 50;
        buf
          ..writeln()
          ..writeln('[Transport "$name"]')
          ..writeln('Type = $type')
          ..writeln('Priority = $priority');
        final dial = '${item['dial'] ?? ''}'.trim();
        final url = '${item['url'] ?? ''}'.trim();
        if (dial.isNotEmpty) buf.writeln('Dial = $dial');
        if (url.isNotEmpty) buf.writeln('URL = $url');
      }
    }
    return buf.toString();
  }

  static List<String> cliArgs({
    required String confPath,
    required String secretPath,
    required String context,
    required int socksListenPort,
    required String codec,
  }) {
    return [
      '--config',
      confPath,
      '--role',
      'client',
      '--inbound',
      'socks5',
      '--negotiate',
      '--codec',
      codec.isEmpty ? 'batched' : codec,
      '--socks5',
      '127.0.0.1:$socksListenPort',
      '--encryption-key-file',
      secretPath,
      '--session-context',
      context.isEmpty ? OpenfluxUri.defaultContext : context,
    ];
  }

  static String redact(String json) {
    return json.replaceAllMapped(
      RegExp(r'("secret"\s*:\s*")[^"]*(")'),
      (m) => '${m[1]}***${m[2]}',
    );
  }

  static Map<String, dynamic> _map(String configJson) {
    final decoded = jsonDecode(configJson);
    if (decoded is! Map) {
      throw StateError('OpenFlux config is not JSON');
    }
    return Map<String, dynamic>.from(decoded);
  }
}
