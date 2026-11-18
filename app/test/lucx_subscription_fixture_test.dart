import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vpn_mastery/features/subscription/awg_subscription_parser.dart';
import 'package:vpn_mastery/features/subscription/subscription_parser.dart';
import 'package:vpn_mastery/features/vpn/core_router.dart';
import 'package:vpn_mastery/features/vpn/singbox_config.dart';
import 'package:vpn_mastery/features/vpn/xray_config.dart';
import 'package:vpn_mastery/models/profile.dart';

void main() {
  test('current Lucx subscription parses and routes every profile', () {
    final fixture = File('../app_logs/subs/sub_main.txt');
    if (!fixture.existsSync()) return;
    final profiles = SubscriptionParser.parse(fixture.readAsStringSync());
    // One qwdtt:// row without VK hashes is skipped (not a connectable tunnel).
    expect(profiles, hasLength(15));
    for (final extraPath in const [
      '../app_logs/subs/awg_raw.txt',
      '../app_logs/subs/awg_vpn.txt',
    ]) {
      final extra = File(extraPath);
      if (extra.existsSync()) {
        profiles.addAll(AwgSubscriptionParser.parse(extra.readAsStringSync()));
      }
    }
    // 15 main nodes (hash-less qWDTT dropped) plus two AWG feeds.
    expect(profiles, hasLength(17));
    expect(
      profiles.where((profile) => profile.protocol == ProxyProtocol.unknown),
      isEmpty,
    );
    final unrouted = <Profile>[];
    for (final profile in profiles) {
      if (CoreRouter.resolve(profile).core == null) {
        unrouted.add(profile);
        continue;
      }
      switch (profile.protocol) {
        case ProxyProtocol.vless:
        case ProxyProtocol.vmess:
        case ProxyProtocol.trojan:
        case ProxyProtocol.shadowsocks:
          expect(XrayConfigBuilder.buildProbe(profile), isNotEmpty);
          expect(SingboxConfigBuilder.buildProbe(profile), isNotEmpty);
        case ProxyProtocol.hysteria2:
        case ProxyProtocol.anytls:
        case ProxyProtocol.tuic:
        case ProxyProtocol.naive:
        case ProxyProtocol.wireguard:
          expect(SingboxConfigBuilder.buildProbe(profile), isNotEmpty);
        default:
          break;
      }
    }
    // Incomplete qWDTT (peer/password, no VK hashes) is no longer imported.
    expect(unrouted, isEmpty);
    expect(
      profiles.where((p) => p.protocol == ProxyProtocol.qwdtt),
      isEmpty,
    );
  });
}
