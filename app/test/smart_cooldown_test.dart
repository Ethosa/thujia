import 'package:flutter_test/flutter_test.dart';
import 'package:vpn_mastery/services/smart_connect/cooldown.dart';

void main() {
  test('failed node is quarantined only on its network and expires', () {
    final start = DateTime(2026, 1, 1);
    final cooldowns = SmartCooldowns();
    cooldowns.fail('wifi', 'node-a', 1, start);

    expect(cooldowns.contains('wifi', 'node-a', start), isTrue);
    expect(cooldowns.contains('cellular', 'node-a', start), isFalse);
    expect(cooldowns.contains('wifi', 'node-b', start), isFalse);
    expect(
      cooldowns.contains(
        'wifi',
        'node-a',
        start.add(const Duration(minutes: 2)),
      ),
      isFalse,
    );
  });

  test('repeat failures lengthen cooldown and success clears it', () {
    final start = DateTime(2026, 1, 1);
    final cooldowns = SmartCooldowns();
    cooldowns.fail('wifi', 'node', 3, start);
    final restored = SmartCooldowns.decode(cooldowns.encode());

    expect(
      restored.contains('wifi', 'node', start.add(const Duration(minutes: 14))),
      isTrue,
    );
    restored.success('wifi', 'node');
    expect(restored.contains('wifi', 'node', start), isFalse);
  });
}
