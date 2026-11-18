import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vpn_mastery/features/subscription/mirror_fetch.dart';
import 'package:vpn_mastery/features/subscription/subscription_fetcher.dart';
import 'package:vpn_mastery/models/profile.dart';
import 'package:vpn_mastery/models/subscription.dart';
import 'package:vpn_mastery/services/geo_route.dart';
import 'package:vpn_mastery/services/app_state.dart';
import 'package:vpn_mastery/services/russian_service_routes.dart';
import 'package:vpn_mastery/services/smart_connect/reserve.dart';
import 'package:vpn_mastery/services/smart_connect/source_quota.dart';

Profile node(String id, {String? raw}) => Profile(
  id: id, name: id, protocol: ProxyProtocol.vless,
  server: '$id.example.com', serverPort: 443,
  outbound: {'type': 'vless', 'server': '$id.example.com'}, rawUri: raw,
);

Subscription sub(String id, List<Profile> nodes, int quota) => Subscription(
  id: id, name: id, url: 'https://$id.example.com/sub',
  profiles: nodes, smartQuota: quota,
);

void main() {
  const valid = 'vless://11111111-1111-1111-1111-111111111111@1.2.3.4:443?encryption=none#Node';

  test('mirror skips fetch errors and invalid content', () async {
    final tried = <String>[];
    final result = await fetchFirstValidSubscription(
      urls: ['https://one', 'https://two', 'https://three'],
      fetch: (url) async {
        tried.add(url);
        if (url.endsWith('one')) throw StateError('offline');
        return SubscriptionFetchResult(body: url.endsWith('two') ? 'garbage' : valid);
      },
    );
    expect(tried, hasLength(3));
    expect(result.profiles, hasLength(1));
  });

  test('all mirrors fail with sources identified', () async {
    await expectLater(
      fetchFirstValidSubscription(urls: ['https://one', 'https://two'],
        fetch: (_) async => const SubscriptionFetchResult(body: 'garbage')),
      throwsA(isA<StateError>().having((e) => e.message, 'message', allOf(contains('two:'), isNot(contains('https://two'))))),
    );
  });

  test('quotas redistribute empty sources and honor filters', () {
    final a = [node('a1'), node('a2'), node('a3')];
    final b = [node('b1'), node('b2')];
    final groups = [sub('a', a, 80), sub('b', b, 20), sub('empty', [node('x')], 90)];
    final result = distributeSmartCandidates([...a, ...b], groups);
    expect(result.map((e) => e.id).toSet(), {'a1', 'a2', 'a3', 'b1', 'b2'});
    expect(result.first.id, 'a1');
    expect(distributeSmartCandidates(b, groups).map((e) => e.id), ['b1', 'b2']);
  });

  test('reserve rejects expired, removed and changed nodes', () {
    final now = DateTime.utc(2026, 10, 8);
    final original = node('one', raw: 'vless://old');
    final entry = ReserveNode(profileId: 'one',
      fingerprint: reserveFingerprint(original), verifiedAt: now, latencyMs: 80);
    expect(validReserve([entry], [original], now.add(const Duration(minutes: 1))), hasLength(1));
    expect(validReserve([entry], [original], now.add(const Duration(hours: 7))), isEmpty);
    expect(validReserve([entry], [], now), isEmpty);
    expect(validReserve([entry], [node('one', raw: 'vless://new')], now), isEmpty);
    expect(decodeReserve(encodeReserve({'network': [entry]}))['network'], hasLength(1));
  });

  test('Russian service preset is explicit direct suffix list', () {
    final parsed = BypassHostLists.parse(russianServiceDomains);
    expect(parsed.domainSuffixes, contains('gosuslugi.ru'));
    expect(parsed.domainSuffixes, contains('sber.ru'));
  });

  test('subscription mirror and quota round trip through backup', () async {
    SharedPreferences.setMockInitialValues({});
    final state = AppState();
    final source = sub('mine', [node('n1')], 35);
    source.mirrors = ['https://backup.example/sub'];
    await state.applyBackupJson(jsonEncode({
      'thujiaBackup': 1,
      'subscriptions': [source.toJson()],
      'settings': {'russianServicesDirect': true},
    }));
    expect(state.subscriptions.single.mirrors, source.mirrors);
    expect(state.subscriptions.single.smartQuota, 35);
    expect(state.russianServicesDirect, isTrue);
    expect(state.routePolicy.parsedHosts.domainSuffixes, contains('gosuslugi.ru'));
    state.dispose();
  });
}
