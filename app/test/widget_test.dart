import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vpn_mastery/app.dart';
import 'package:vpn_mastery/models/profile.dart';
import 'package:vpn_mastery/models/subscription.dart';
import 'package:vpn_mastery/services/app_state.dart';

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

  testWidgets('smart connect stays usable on a short phone screen', (tester) async {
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
