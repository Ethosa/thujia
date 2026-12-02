import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vpn_mastery/models/profile.dart';
import 'package:vpn_mastery/models/subscription.dart';
import 'package:vpn_mastery/services/app_state.dart';

/// Rough cost of the work a ping tick repeats on the UI isolate: filter, sort
/// and the preference save. Numbers only need to be comparable between runs.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Profile node(int i) => Profile(
    id: 'p$i',
    name: '🇳🇱 NL · Amsterdam-$i',
    protocol: ProxyProtocol.vless,
    server: 'n$i.example.net',
    serverPort: 443,
    outbound: const {'type': 'vless', 'server': 'n.example.net'},
  );

  test('ping tick cost with 1500 nodes', () async {
    SharedPreferences.setMockInitialValues({});
    const n = 1500;
    final state = AppState();
    final profiles = List<Profile>.generate(n, node);
    state.subscriptions = [
      Subscription(
        id: 's',
        name: 'Big',
        url: 'https://example.com/sub',
        profiles: profiles,
        updatedAt: DateTime.now(),
      ),
    ];
    state.activeSubscriptionId = 's';
    state.selectedProfileId = profiles.first.id;
    state.sortMode = ServerSortMode.ping;
    for (var i = 0; i < n; i++) {
      state.pings[profiles[i].id] = 20 + (i % 400);
      state.pingMeasuredAt[profiles[i].id] = DateTime.now();
    }

    // Warm up caches, then measure 30 ticks the way the ping timer drives them.
    state.visibleProfiles;
    final sw = Stopwatch()..start();
    for (var tick = 0; tick < 30; tick++) {
      for (var i = 0; i < n; i += 7) {
        state.pings[profiles[i].id] = 20 + ((i + tick) % 400);
      }
      state.invalidateViewsForTest();
      state.visibleProfiles;
    }
    sw.stop();
    final perTick = sw.elapsedMicroseconds / 30 / 1000;
    // ignore: avoid_print
    print('visibleProfiles rebuild: ${perTick.toStringAsFixed(2)} ms/tick');
    expect(
      perTick,
      lessThan(50),
      reason: 'a single tick must stay well under a frame',
    );
  });

  test('save cost with 1500 ping entries', () async {
    SharedPreferences.setMockInitialValues({});
    const n = 1500;
    final state = AppState();
    final profiles = List<Profile>.generate(n, node);
    state.subscriptions = [
      Subscription(
        id: 's',
        name: 'Big',
        url: 'https://example.com/sub',
        profiles: profiles,
        updatedAt: DateTime.now(),
      ),
    ];
    state.activeSubscriptionId = 's';
    for (var i = 0; i < n; i++) {
      state.pings[profiles[i].id] = 20 + (i % 400);
      state.pingMeasuredAt[profiles[i].id] = DateTime.now();
    }
    await state.flushSaves();
    final sw = Stopwatch()..start();
    for (var i = 0; i < 10; i++) {
      state.pings[profiles[i].id] = 30 + i;
      await state.flushSaves();
    }
    sw.stop();
    final perSave = sw.elapsedMicroseconds / 10 / 1000;
    // ignore: avoid_print
    print('flushSaves: ${perSave.toStringAsFixed(2)} ms/save');
  });
}
