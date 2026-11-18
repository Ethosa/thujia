import 'package:flutter_test/flutter_test.dart';
import 'package:vpn_mastery/models/profile.dart';
import 'package:vpn_mastery/services/ping_service.dart';

Profile _p(String id) => Profile(
      id: id,
      name: id,
      protocol: ProxyProtocol.vless,
      server: 'example.com',
      serverPort: 443,
      outbound: const {'type': 'vless'},
    );

void main() {
  test('picks the lowest non-null ping among eligible profiles', () {
    final a = _p('a');
    final b = _p('b');
    final c = _p('c');
    final d = _p('d');
    final best = pickLowestPingProfile(
      profiles: [a, b, c, d],
      pings: {'a': 80, 'b': null, 'c': 40, 'd': 40},
      eligible: (p) => p.id != 'c',
    );
    expect(best?.id, 'd');
  });

  test('returns null when nothing is alive and eligible', () {
    final a = _p('a');
    expect(
      pickLowestPingProfile(
        profiles: [a],
        pings: {'a': null},
        eligible: (_) => true,
      ),
      isNull,
    );
  });

  test('picks the highest download speed among eligible profiles', () {
    final a = _p('a');
    final b = _p('b');
    final c = _p('c');
    final best = pickHighestSpeedProfile(
      profiles: [a, b, c],
      speeds: {'a': 4.2, 'b': null, 'c': 11.5},
      eligible: (_) => true,
    );
    expect(best?.id, 'c');
  });

  test('TCP jitter of a few ms is not a better ping', () {
    expect(isMeaningfullyBetterPing(75, 71), isFalse);
    expect(isMeaningfullyBetterPing(71, 71), isFalse);
    expect(isMeaningfullyBetterPing(150, 71), isFalse);
  });

  test('a clearly lower ping is better', () {
    expect(isMeaningfullyBetterPing(71, 150), isTrue);
    expect(isMeaningfullyBetterPing(40, 100), isTrue);
  });

  test('small speed gaps are not a better download', () {
    expect(isMeaningfullyBetterSpeed(11.2, 11.0), isFalse);
    expect(isMeaningfullyBetterSpeed(8.0, 10.0), isFalse);
    expect(isMeaningfullyBetterSpeed(5.0, 4.0), isFalse);
  });

  test('a clearly faster download is better', () {
    expect(isMeaningfullyBetterSpeed(8.0, 4.0), isTrue);
  });
}
