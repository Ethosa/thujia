import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vpn_mastery/features/settings/bypass_settings_page.dart';
import 'package:vpn_mastery/features/settings/connection_settings_page.dart';
import 'package:vpn_mastery/features/vpn/core_router.dart';
import 'package:vpn_mastery/services/app_bypass.dart';
import 'package:vpn_mastery/services/app_state.dart';
import 'package:vpn_mastery/services/connect_policy.dart';

/// The settings pages moved from per-tile `Radio.groupValue` to `RadioGroup`.
/// These pin the wiring: a tap must still land in `AppState`.
void main() {
  Future<void> pumpPage(WidgetTester tester, AppState state, Widget page) async {
    // Tall viewport: the whole settings page is on screen, so a tap hits the
    // real tile instead of scrolling through the page.
    tester.view.physicalSize = const Size(1000, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(home: AppStateScope(notifier: state, child: page)),
    );
    await tester.pump();
  }

  testWidgets('bypass radio group writes the app bypass mode', (tester) async {
    final state = AppState();
    await pumpPage(tester, state, const BypassSettingsPage());
    expect(state.bypassMode, AppBypassMode.off);

    final include = find.byWidgetPredicate(
      (w) => w is RadioListTile<AppBypassMode> &&
          w.value == AppBypassMode.include,
    );
    expect(include, findsOneWidget);
    await tester.tap(include);
    // Drain the debounced prefs save (`_saveSoon`).
    await tester.pump(const Duration(milliseconds: 250));
    expect(state.bypassMode, AppBypassMode.include);
  });

  testWidgets('core preference radio group writes the core', (tester) async {
    final state = AppState();
    await pumpPage(tester, state, const ConnectionSettingsPage());

    final singbox = find.byWidgetPredicate(
      (w) => w is RadioListTile<VpnCorePreference> &&
          w.value == VpnCorePreference.singbox,
    );
    expect(singbox, findsOneWidget);
    await tester.tap(singbox);
    await tester.pump(const Duration(milliseconds: 250));
    expect(state.corePreference, VpnCorePreference.singbox);
  });

  testWidgets('launch policy radios stay disabled without smart connect', (
    tester,
  ) async {
    final state = AppState();
    state.smartConnect = false;
    await pumpPage(tester, state, const ConnectionSettingsPage());

    final always = find.byWidgetPredicate(
      (w) => w is RadioListTile<LaunchConnectPolicy> &&
          w.value == LaunchConnectPolicy.always,
    );
    expect(always, findsOneWidget);
    await tester.tap(always, warnIfMissed: false);
    await tester.pump();
    expect(state.launchConnectPolicy, isNot(LaunchConnectPolicy.always));
  });
}
