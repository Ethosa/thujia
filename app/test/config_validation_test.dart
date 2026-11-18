// Generated configs must be accepted by the real cores.
//
//   SINGBOX_BIN=path/to/sing-box XRAY_BIN=path/to/xray MIHOMO_BIN=... \
//   SUB_FILE=path/to/subscription.txt flutter test \
//     test/config_validation_test.dart
//
// Without the *_BIN env vars the test still builds every config (catches
// throws) but skips the external check. SUB_FILE adds a real subscription
// (raw/base64/Clash) on top of the built-in links; it is never committed.
// SINGBOX_SKIP=naive,... skips protocols the sing-box binary cannot load
// (CI has no libcronet for naive).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vpn_mastery/features/subscription/subscription_parser.dart';
import 'package:vpn_mastery/features/subscription/uri_parsers.dart';
import 'package:vpn_mastery/features/vpn/core_router.dart';
import 'package:vpn_mastery/features/vpn/mihomo_config.dart';
import 'package:vpn_mastery/features/vpn/singbox_config.dart';
import 'package:vpn_mastery/features/vpn/xray_config.dart';
import 'package:vpn_mastery/models/profile.dart';
import 'package:vpn_mastery/services/tun_tech_options.dart';

const _links = <String>[
  'vless://11111111-1111-1111-1111-111111111111@1.2.3.4:443?security=reality'
      '&pbk=SbVKOEMjK0sIlbwg4akyBg5mL5KZwwB-ed4eEE7YnRc&sid=ab&sni=www.amd.com'
      '&fp=chrome&flow=xtls-rprx-vision&type=tcp&spx=%2F&pqv=PQV#reality-vision',
  'vless://11111111-1111-1111-1111-111111111111@1.2.3.4:443?security=reality'
      '&pbk=SbVKOEMjK0sIlbwg4akyBg5mL5KZwwB-ed4eEE7YnRc&sid=ab&sni=www.amd.com'
      '&type=grpc&serviceName=svc#reality-grpc',
  'vless://11111111-1111-1111-1111-111111111111@a.example:443?security=tls'
      '&sni=a.example&type=ws&host=a.example&path=%2Fws%3Fed%3D2048#tls-ws',
  'vless://11111111-1111-1111-1111-111111111111@a.example:443?security=tls'
      '&sni=a.example&type=xhttp&path=%2Fx&mode=packet-up&extra=%7B%22xPaddingBytes%22%3A%22100-1000%22%2C%22noGRPCHeader%22%3Atrue%2C%22xmux%22%3A%7B%22maxConcurrency%22%3A%2216-32%22%7D%7D#xhttp',
  'vless://11111111-1111-1111-1111-111111111111@a.example:443?security=tls'
      '&sni=a.example&type=httpupgrade&host=a.example&path=%2Fu#httpupgrade',
  'vless://11111111-1111-1111-1111-111111111111@a.example:443?security=tls'
      '&sni=a.example&type=h2&path=%2Fh#h2',
  'trojan://secret@a.example:443?security=tls&sni=a.example&type=tcp'
      '&allowInsecure=1#trojan',
  'ss://YWVzLTI1Ni1nY206c2VjcmV0@1.2.3.4:8388#ss',
  'ss://MjAyMi1ibGFrZTMtYWVzLTI1Ni1nY206WVdGaFlXRmhZV0ZoWVdGaFlXRmhZV0ZoWVdGaFlXRmhZV0ZoWVdGaFlXRT0@1.2.3.4:8388#ss2022',
  'ss://YWVzLTI1Ni1nY206c2VjcmV0@1.2.3.4:8388'
      '?plugin=obfs-local%3Bobfs%3Dhttp%3Bobfs-host%3Da.example#ss-obfs',
  'hysteria2://pass@h.example:443,20000-30000/?sni=h.example&insecure=1'
      '&obfs=salamander&obfs-password=o&up=50&down=200#hy2',
  'tuic://11111111-1111-1111-1111-111111111111:pass@t.example:443'
      '?sni=t.example&alpn=h3&congestion_control=bbr#tuic',
  'anytls://secret@a.example:8443/?sni=b.example#anytls',
  'naive+https://user:pass@n.example:443?sni=n.example#naive',
  'socks://dXNlcjpwYXNz@1.2.3.4:1080#socks',
];

// ML-DSA-65 public key: 1952 bytes, raw URL base64 (Xray checks the size).
final _pqv = base64Url.encode(List<int>.filled(1952, 7)).replaceAll('=', '');

List<Profile> _profiles() {
  final out = <Profile>[];
  for (var i = 0; i < _links.length; i++) {
    final link = _links[i].replaceFirst('pqv=PQV', 'pqv=$_pqv');
    final p = UriParsers.parseShareLink(link, id: 'v$i');
    expect(p, isNotNull, reason: link);
    out.add(p!);
  }
  for (final path in [
    '../app_logs/subs/sub_main.txt',
    Platform.environment['SUB_FILE'] ?? '',
  ]) {
    if (path.isEmpty) continue;
    final f = File(path);
    if (f.existsSync()) out.addAll(SubscriptionParser.parse(f.readAsStringSync()));
  }
  return out;
}

String? _check(String bin, List<String> args, String config, String ext) {
  final dir = Directory.systemTemp.createTempSync('thujia-check');
  try {
    final file = File('${dir.path}${Platform.pathSeparator}config.$ext')
      ..writeAsStringSync(config);
    final r = Process.runSync(bin, [...args, file.path]);
    if (r.exitCode == 0) return null;
    final lines = '${r.stdout}\n${r.stderr}'
        .split('\n')
        .where((l) => RegExp('FATAL|ERROR|Failed|error', caseSensitive: false)
            .hasMatch(l))
        .join(' | ');
    return lines.isEmpty ? 'exit ${r.exitCode}' : lines;
  } finally {
    dir.deleteSync(recursive: true);
  }
}

void _report(String core, List<String> failures, int checked) {
  // ignore: avoid_print
  print('$core: $checked configs checked, ${failures.length} failed');
  expect(failures, isEmpty, reason: failures.join('\n\n'));
}

void main() {
  final singbox = Platform.environment['SINGBOX_BIN'] ?? '';
  final xray = Platform.environment['XRAY_BIN'] ?? '';
  final mihomo = Platform.environment['MIHOMO_BIN'] ?? '';
  final singboxSkip = (Platform.environment['SINGBOX_SKIP'] ?? '')
      .split(',')
      .map((e) => e.trim())
      .where((e) => e.isNotEmpty)
      .toSet();
  late final List<Profile> profiles;
  setUpAll(() => profiles = _profiles());

  test('every profile parses and routes to a core', () {
    final byProto = <String, int>{};
    final unrouted = <String>[];
    for (final p in profiles) {
      byProto[p.protocol.name] = (byProto[p.protocol.name] ?? 0) + 1;
      final r = CoreRouter.resolve(p);
      if (r.core == null) unrouted.add('${p.name}: ${r.errorKey}');
    }
    // ignore: avoid_print
    print('profiles: ${profiles.length} $byProto');
    final unknown = [
      for (final p in profiles)
        if (p.protocol == ProxyProtocol.unknown)
          '${p.name} <${(p.rawUri ?? '').split('://').first}>',
    ];
    expect(unknown, isEmpty, reason: unknown.join('\n'));
    expect(unrouted, isEmpty, reason: unrouted.join('\n'));
  });

  test('sing-box accepts every generated config', () {
    final failures = <String>[];
    var checked = 0;
    for (final p in profiles) {
      final core = CoreRouter.resolve(p, preference: VpnCorePreference.singbox);
      if (core.core != VpnCoreId.singbox) continue;
      if (singboxSkip.contains(p.protocol.name)) continue;
      final Map<String, String> configs;
      try {
        configs = {
          'tun': SingboxConfigBuilder.stripClientKeys(
            SingboxConfigBuilder.build(
              p,
              packageBypass: false,
              tech: const TunTechOptions(),
            ),
          ),
          'probe': SingboxConfigBuilder.stripClientKeys(
            SingboxConfigBuilder.buildProbe(p),
          ),
        };
      } catch (e) {
        failures.add('${p.name}: build threw $e');
        continue;
      }
      if (singbox.isEmpty) continue;
      for (final e in configs.entries) {
        checked++;
        final err = _check(singbox, ['check', '-c'], e.value, 'json');
        if (err != null) failures.add('${p.name} (${e.key}): $err');
      }
    }
    _report('sing-box', failures, checked);
  });

  test('Xray accepts every generated config', () {
    final failures = <String>[];
    var checked = 0;
    for (final p in profiles) {
      final core = CoreRouter.resolve(p, preference: VpnCorePreference.xray);
      if (core.core != VpnCoreId.xray) continue;
      final String config;
      try {
        config = XrayConfigBuilder.build(p);
      } catch (e) {
        failures.add('${p.name}: build threw $e');
        continue;
      }
      if (xray.isEmpty) continue;
      checked++;
      final err = _check(xray, ['run', '-test', '-c'], config, 'json');
      if (err != null) failures.add('${p.name}: $err');
    }
    _report('Xray', failures, checked);
  });

  test('mihomo accepts every generated config', () {
    final failures = <String>[];
    var checked = 0;
    for (final p in profiles) {
      final core = CoreRouter.resolve(p, preference: VpnCorePreference.mihomo);
      if (core.core != VpnCoreId.mihomo) continue;
      final String config;
      try {
        config = MihomoConfigBuilder.stripClientKeysJson(
          MihomoConfigBuilder.build(p),
        );
      } catch (e) {
        failures.add('${p.name}: build threw $e');
        continue;
      }
      if (mihomo.isEmpty) continue;
      checked++;
      final home = Directory.systemTemp.createTempSync('thujia-mihomo');
      try {
        final err = _check(mihomo, ['-d', home.path, '-t', '-f'], config, 'yaml');
        if (err != null) failures.add('${p.name}: $err');
      } finally {
        home.deleteSync(recursive: true);
      }
    }
    _report('mihomo', failures, checked);
  });
}
