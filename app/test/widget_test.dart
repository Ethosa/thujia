import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vpn_mastery/app.dart';
import 'package:vpn_mastery/features/settings/connection_settings_page.dart';
import 'package:vpn_mastery/models/profile.dart';
import 'package:vpn_mastery/models/proxy_group.dart';
import 'package:vpn_mastery/models/subscription.dart';
import 'package:vpn_mastery/services/app_state.dart';
import 'package:vpn_mastery/services/smart_connect/smart_connect.dart';
import 'package:vpn_mastery/widgets/leak_test_sheet.dart';
import 'package:vpn_mastery/widgets/priority_sheet.dart';

void main() {
  testWidgets('home shows brand and empty state', (tester) async {
    final state = AppState();
    await tester.pumpWidget(VpnMasteryApp(state: state));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Thujia'), findsOneWidget);
    expect(find.text('Сначала добавьте подписку'), findsOneWidget);
    expect(find.text('VPN выключен'), findsNothing);
    expect(find.text('Моя подписка'), findsNothing);
    expect(find.text('Пинг'), findsNothing);
  });

  testWidgets('smart connect hides the server list', (tester) async {
    final state = AppState();
    state.smartConnect = true;
    state.subscriptions = [
      Subscription(
        id: 's',
        name: 'Mine',
        url: 'https://example.com/sub',
        profiles: [
          Profile(
            id: 'p',
            name: 'Alpha Node',
            protocol: ProxyProtocol.vless,
            server: 'nl.example.com',
            serverPort: 443,
            outbound: const {'type': 'vless'},
          ),
        ],
      ),
    ];
    state.activeSubscriptionId = 's';
    state.selectedProfileId = 'p';
    await tester.pumpWidget(VpnMasteryApp(state: state));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Умное подключение'), findsWidgets);
    expect(find.text('VPN выключен'), findsWidgets);
    expect(find.text('Серверы (1)'), findsNothing);
    expect(find.text('Пинг'), findsNothing);
    expect(find.text('Alpha Node'), findsNothing);
    expect(find.text('Показать список · 1'), findsOneWidget);
  });

  testWidgets('smart connect can reveal the server list', (tester) async {
    final state = AppState();
    state.smartConnect = true;
    state.subscriptions = [
      Subscription(
        id: 's',
        name: 'Mine',
        url: 'https://example.com/sub',
        profiles: [
          Profile(
            id: 'p',
            name: 'Alpha Node',
            protocol: ProxyProtocol.vless,
            server: 'nl.example.com',
            serverPort: 443,
            outbound: const {'type': 'vless'},
          ),
        ],
      ),
    ];
    state.activeSubscriptionId = 's';
    state.selectedProfileId = 'p';
    await tester.pumpWidget(VpnMasteryApp(state: state));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.ensureVisible(find.text('Показать список · 1'));
    await tester.tap(find.text('Показать список · 1'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Скрыть список · 1'), findsOneWidget);
    expect(find.text('Alpha Node'), findsOneWidget);
  });

  testWidgets('panel groups render at the top and select opens members', (
    tester,
  ) async {
    final state = AppState();
    state.subscriptions = [
      Subscription(
        id: 'groups',
        name: 'Panel',
        url: 'https://example.com/sub',
        profiles: [
          Profile(
            id: 'a',
            name: 'Alpha',
            protocol: ProxyProtocol.vless,
            server: 'a.example.com',
            serverPort: 443,
            outbound: const {'type': 'vless'},
          ),
          Profile(
            id: 'b',
            name: 'Beta',
            protocol: ProxyProtocol.vless,
            server: 'b.example.com',
            serverPort: 443,
            outbound: const {'type': 'vless'},
          ),
        ],
        groups: [
          ProxyGroup(
            name: 'Auto',
            type: ProxyGroupType.urlTest,
            members: const ['Alpha', 'Beta'],
          ),
          ProxyGroup(
            name: 'Pick',
            type: ProxyGroupType.select,
            members: const ['Auto', 'Beta'],
          ),
        ],
      ),
    ];
    state.activeSubscriptionId = 'groups';
    state.selectedProfileId = 'a';
    await tester.pumpWidget(VpnMasteryApp(state: state));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('Auto'), findsOneWidget);
    expect(find.text('Pick'), findsOneWidget);
    expect(find.text(state.t.groupLowest), findsNothing);

    await tester.tap(find.text('Pick'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Pick'), findsWidgets);
    expect(find.text('Alpha'), findsWidgets);
    expect(find.text('Beta'), findsWidgets);
  });

  testWidgets('points help is a compact sheet, not a wall of text', (
    tester,
  ) async {
    final state = AppState();
    await tester.pumpWidget(
      MaterialApp(
        home: AppStateScope(
          notifier: state,
          child: const ConnectionSettingsPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(state.t.pointsTitle), findsOneWidget);
    expect(find.text(state.t.pointsSummary), findsOneWidget);

    await tester.tap(find.text(state.t.pointsTitle));
    await tester.pumpAndSettle();
    expect(find.text(state.t.pointsPing), findsOneWidget);
    expect(find.text(state.t.pointsProtocol), findsOneWidget);
    expect(find.text(state.t.pointsCountry), findsOneWidget);
    expect(find.text(state.t.pointsHistory), findsOneWidget);
    expect(find.text(state.t.pointsHigher), findsOneWidget);
    expect(find.text('Максимум 21 балл'), findsOneWidget);
    expect(find.text(state.t.pointsHistoryHint), findsOneWidget);
    expect(find.textContaining('35 мс'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  test('direct TCP ping is only a fallback for display', () {
    final state = AppState();
    final now = DateTime.now();
    state.tcpPings['a'] = 42;
    state.tcpPingMeasuredAt['a'] = now;
    expect(state.displayPing('a', now: now), 42);
    expect(state.isTcpPing('a', now: now), isTrue);
    expect(state.isTcpDisplayPing('a', now: now), isTrue);

    state.pings['a'] = 99;
    state.pingMeasuredAt['a'] = now;
    expect(state.displayPing('a', now: now), 99);
    expect(state.isTcpPing('a', now: now), isFalse);

    state.pings['a'] = null;
    expect(state.displayPing('a', now: now), isNull);
  });

  testWidgets('priority sheet explains one node and offers actions', (
    tester,
  ) async {
    final state = AppState();
    state.smartConnect = true;
    state.smartCountryMode = SmartCountryMode.prefer;
    state.smartCountries = {'NL'};
    state.smartFavoriteCountry = 'NL';
    state.smartPreferredProtocol = ProxyProtocol.vless;
    final profile = Profile(
      id: 'nl',
      name: '🇳🇱 Amsterdam',
      protocol: ProxyProtocol.vless,
      server: 'nl.example.com',
      serverPort: 443,
      outbound: const {'type': 'vless'},
    );
    state.pings[profile.id] = 90;
    state.pingMeasuredAt[profile.id] = DateTime.now();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () =>
                  showPrioritySheet(context, state: state, profile: profile),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('БАЛЛЫ'), findsOneWidget);
    expect(find.textContaining('/21'), findsWidgets);
    expect(find.text(state.t.pointsPing), findsWidgets);
    expect(find.text(state.t.pointsProtocol), findsOneWidget);
    expect(find.text(state.t.pointsCountry), findsOneWidget);
    expect(find.text(state.t.pointsHistory), findsOneWidget);
    expect(find.text('Готово'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('excluded nodes still show points with a note', (tester) async {
    final state = AppState();
    state.smartConnect = true;
    state.smartCountryMode = SmartCountryMode.exclude;
    state.smartCountries = {'RU'};
    final profile = Profile(
      id: 'ru',
      name: '🇷🇺 Moscow',
      protocol: ProxyProtocol.vless,
      server: 'ru.example.com',
      serverPort: 443,
      outbound: const {'type': 'vless'},
    );
    expect(state.smartPriorityOf(profile), isNull);
    expect(state.smartPriorityOf(profile, forDisplay: true), isNotNull);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () =>
                  showPrioritySheet(context, state: state, profile: profile),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Правило стран'), findsOneWidget);
    expect(find.text('БАЛЛЫ'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('leak sheet explains the disconnected state', (tester) async {
    final state = AppState();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showLeakTestSheet(context, state),
              child: const Text('check'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('check'));
    await tester.pumpAndSettle();
    expect(find.text(state.t.leakNeedVpn), findsOneWidget);
    expect(find.text(state.t.leakRetry), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('smart connect stays usable on a short phone screen', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1.0;
    try {
      final state = AppState();
      state.smartConnect = true;
      state.subscriptions = [
        Subscription(
          id: 'short',
          name: 'Servers',
          url: 'https://example.com/sub',
          profiles: [
            Profile(
              id: 'node',
              name: 'Tokyo',
              protocol: ProxyProtocol.vless,
              server: 'tokyo.example.com',
              serverPort: 443,
              outbound: const {'type': 'vless'},
            ),
          ],
        ),
      ];
      state.activeSubscriptionId = 'short';
      state.selectedProfileId = 'node';
      await tester.pumpWidget(VpnMasteryApp(state: state));
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.takeException(), isNull);
      expect(find.text('Умное подключение'), findsWidgets);
      expect(find.text('Показать список · 1'), findsOneWidget);
    } finally {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    }
  });

  testWidgets('desktop shell shows sidebar on Windows', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
      final state = AppState();
      await tester.pumpWidget(VpnMasteryApp(state: state));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byTooltip('Серверы'), findsOneWidget);
      expect(find.text('Сначала добавьте подписку'), findsOneWidget);
    } finally {
      debugDefaultTargetPlatformOverride = null;
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    }
  });
}
