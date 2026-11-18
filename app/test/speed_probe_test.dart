import 'package:flutter_test/flutter_test.dart';
import 'package:vpn_mastery/services/speed_probe.dart';

void main() {
  test('formatMbps rounds sensibly', () {
    expect(formatMbps(0.6), '0.6');
    expect(formatMbps(2.54), '2.5');
    expect(formatMbps(12.3), '12');
  });

  test('transferMbps is megabits after first body byte', () {
    // 1 MiB in 127 ms ≈ 66 Mbit/s — Speedtest-class, not 0.2 from TLS.
    final mbps = transferMbps(bytes: 1048576, elapsedMs: 127);
    expect(mbps, isNotNull);
    expect(mbps!, closeTo(66.0, 2));
  });

  test('transferMbps ignores handshake-sized samples', () {
    expect(transferMbps(bytes: 100, elapsedMs: 1200), isNull);
    expect(transferMbps(bytes: 262144, elapsedMs: 0), isNull);
  });
}
