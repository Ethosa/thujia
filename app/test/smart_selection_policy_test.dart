import 'package:flutter_test/flutter_test.dart';
import 'package:vpn_mastery/models/profile.dart';
import 'package:vpn_mastery/services/smart_connect/ping_policy.dart';
import 'package:vpn_mastery/services/smart_connect/preferences.dart';
import 'package:vpn_mastery/services/through_http_probe.dart';

Profile node(String id, String name) => Profile(
      id: id,
      name: name,
      protocol: ProxyProtocol.vless,
      server: 'example.com',
      serverPort: 443,
      outbound: const {'type': 'vless', 'uuid': 'same'},
    );

void main() {
  test('country exclusions and profile blacklist are hard filters', () {
    final ru = node('ru', '🇷🇺 RU');
    final unknown = node('unknown', 'No country');
    expect(smartCandidateAllowed(ru, SmartCountryMode.exclude,
        {'RU'}, {}), isFalse);
    expect(smartCandidateAllowed(unknown, SmartCountryMode.exclude,
        {'RU'}, {}), isTrue);
    expect(smartCandidateAllowed(unknown, SmartCountryMode.exclude,
        {'RU'}, {'unknown'}), isFalse);
    expect(smartCandidateAllowed(unknown, SmartCountryMode.only,
        {'NL'}, {}), isFalse);
  });

  test('blacklisted profile keeps its ID across subscription refresh', () {
    final old = node('stable-id', 'Old name');
    final refreshed = node('new-id', 'New name');
    final retained = retainProfileIds([old], [refreshed]).single;
    expect(retained.id, 'stable-id');
    expect(smartCandidateAllowed(retained, SmartCountryMode.exclude,
        {}, {'stable-id'}), isFalse);
  });

  test('stale ping cannot be used for selection', () {
    final now = DateTime.utc(2026, 10, 18, 12);
    expect(pingIsFresh(now.subtract(const Duration(seconds: 44)), now,
        smartPingMaxAge), isTrue);
    expect(pingIsFresh(now.subtract(const Duration(seconds: 46)), now,
        smartPingMaxAge), isFalse);
    expect(pingIsFresh(null, now, smartPingMaxAge), isFalse);
  });

  test('better server needs three stable samples and a quiet link', () {
    expect(shouldSwitchToBetterServer(
      currentSamples: [100, 105, 95],
      alternativeSamples: [60, 65],
      sinceLastSwitch: const Duration(minutes: 20),
      bytesPerSecond: 0,
    ), isFalse);
    expect(shouldSwitchToBetterServer(
      currentSamples: [100, 105, 95],
      alternativeSamples: [60, 65, 70],
      sinceLastSwitch: const Duration(minutes: 20),
      bytesPerSecond: 0,
    ), isTrue);
    expect(shouldSwitchToBetterServer(
      currentSamples: [100, 105, 95],
      alternativeSamples: [60, 65, 70],
      sinceLastSwitch: const Duration(minutes: 9),
      bytesPerSecond: 0,
    ), isFalse);
    expect(shouldSwitchToBetterServer(
      currentSamples: [100, 105, 95],
      alternativeSamples: [60, 65, 70],
      sinceLastSwitch: const Duration(minutes: 20),
      bytesPerSecond: 300000,
    ), isFalse);
  });

  test('generate_204 accepts only 204', () {
    const url = 'https://www.gstatic.com/generate_204';
    expect(isThroughProbeStatusOk(204, url: url), isTrue);
    for (final code in [200, 302, 403, 407, 499, 500]) {
      expect(isThroughProbeStatusOk(code, url: url), isFalse);
    }
  });
}
