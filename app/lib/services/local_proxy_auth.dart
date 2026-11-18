import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:vpn_mastery/features/vpn/core_router.dart';

/// Username/password on the live tunnel's loopback SOCKS/HTTP inbounds.
///
/// Every app on an Android phone can reach 127.0.0.1; without auth any of
/// them could use the tunnel (skipping per-app rules) or ask it for the
/// server's exit IP. Only the cores we fully control get it: Xray, sing-box
/// and mihomo. Clients offer both "no auth" and "user/pass", so probes keep
/// working against sidecars that have no auth.
class LocalProxyAuth {
  const LocalProxyAuth(this.username, this.password);

  final String username;
  final String password;

  /// Set on Android after [load]; null elsewhere (desktop system-proxy mode
  /// needs an open HTTP port for browsers).
  static LocalProxyAuth? current;

  static const _prefsKey = 'thujia_local_proxy_auth';

  /// Meta key read by the Android services for the hev config; stripped
  /// before the config reaches the core.
  static const metaKey = '_thujia_socks_auth';

  /// Per install, so a UI restart still matches a tunnel that kept running.
  static Future<void> load() async {
    if (!Platform.isAndroid) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_prefsKey);
      final parts = saved?.split(':');
      if (parts != null &&
          parts.length == 2 &&
          parts.every((p) => RegExp(r'^[0-9a-f]{16,64}$').hasMatch(p))) {
        current = LocalProxyAuth(parts[0], parts[1]);
        return;
      }
      final fresh = LocalProxyAuth(_randomHex(8), _randomHex(16));
      await prefs.setString(_prefsKey, '${fresh.username}:${fresh.password}');
      current = fresh;
    } catch (_) {
      current = null;
    }
  }

  static String _randomHex(int bytes) {
    final r = Random.secure();
    return [
      for (var i = 0; i < bytes; i++) r.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ].join();
  }

  /// `PROXY user:pass@127.0.0.1:port` for [HttpClient.findProxy].
  static String httpProxyDirective(int port) {
    final a = current;
    return a == null
        ? 'PROXY 127.0.0.1:$port'
        : 'PROXY ${a.username}:${a.password}@127.0.0.1:$port';
  }

  /// Adds auth to the live config's loopback inbounds; other cores and
  /// unparsable configs pass through unchanged.
  static String apply(VpnCoreId core, String config, {LocalProxyAuth? auth}) {
    final a = auth ?? current;
    if (a == null) return config;
    if (core != VpnCoreId.xray &&
        core != VpnCoreId.singbox &&
        core != VpnCoreId.mihomo) {
      return config;
    }
    final Object? decoded;
    try {
      decoded = jsonDecode(config);
    } catch (_) {
      return config;
    }
    if (decoded is! Map<String, dynamic>) return config;
    final json = decoded;
    var touched = false;
    switch (core) {
      case VpnCoreId.xray:
        for (final ib in (json['inbounds'] as List? ?? const [])) {
          if (ib is! Map) continue;
          final settings = (ib['settings'] as Map?)?.cast<String, dynamic>() ??
              <String, dynamic>{};
          final account = {'user': a.username, 'pass': a.password};
          if (ib['protocol'] == 'socks') {
            settings['auth'] = 'password';
            settings['accounts'] = [account];
          } else if (ib['protocol'] == 'http') {
            settings['accounts'] = [account];
          } else {
            continue;
          }
          ib['settings'] = settings;
          touched = true;
        }
      case VpnCoreId.singbox:
        for (final ib in (json['inbounds'] as List? ?? const [])) {
          if (ib is! Map) continue;
          final type = ib['type'];
          if (type != 'socks' && type != 'mixed' && type != 'http') continue;
          ib['users'] = [
            {'username': a.username, 'password': a.password},
          ];
          touched = true;
        }
      case VpnCoreId.mihomo:
        json['authentication'] = ['${a.username}:${a.password}'];
        // mihomo skips auth for 127.0.0.1 by default, which is exactly where
        // every other app on the phone connects from.
        json['skip-auth-prefixes'] = <String>[];
        touched = true;
      default:
        return config;
    }
    if (!touched) return config;
    json[metaKey] = {'username': a.username, 'password': a.password};
    return jsonEncode(json);
  }
}

/// SOCKS5 greeting + RFC 1929 sub-negotiation shared by the Dart clients.
/// Offers "no auth" too, so it works against sidecars without auth.
List<int> socks5Greeting(LocalProxyAuth? auth) =>
    auth == null ? const [0x05, 0x01, 0x00] : const [0x05, 0x02, 0x00, 0x02];

List<int> socks5UserPassRequest(LocalProxyAuth auth) {
  final u = utf8.encode(auth.username);
  final p = utf8.encode(auth.password);
  return [0x01, u.length, ...u, p.length, ...p];
}
