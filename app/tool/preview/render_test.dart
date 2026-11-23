// Renders the design sheet to PNG files (no device needed):
//
//   flutter test tool/preview/render_test.dart
//
// Output: tool/preview/out/*.png
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vpn_mastery/features/dashboard/dashboard_page.dart';
import 'package:vpn_mastery/features/home/home_page.dart';
import 'package:vpn_mastery/features/settings/settings_page.dart';
import 'package:vpn_mastery/features/subscriptions/subscriptions_page.dart';
import 'package:vpn_mastery/services/app_state.dart';
import 'package:vpn_mastery/theme/app_palette.dart';
import 'package:vpn_mastery/theme/app_theme.dart';

import 'main.dart' show seedState;

void main() {
  Future<void> render(WidgetTester tester, {required bool dark}) async {
    tester.view.physicalSize = const Size(1720, 960);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    // Settings shows About, which asks the platform for the libbox version.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('com.vpnmastery.vpn_mastery/vpn'),
      (call) async => null,
    );
    final state = seedState();
    final theme = dark
        ? AppTheme.dark(AppPalette.indigo, dense: true)
        : AppTheme.light(AppPalette.indigo, dense: true);
    final key = GlobalKey();

    Widget screen(Widget child) => SizedBox(
          width: 390,
          height: 844,
          child: MediaQuery(
            data: const MediaQueryData(
              size: Size(390, 844),
              devicePixelRatio: 1,
              padding: EdgeInsets.only(top: 24, bottom: 8),
              textScaler: TextScaler.noScaling,
            ),
            child: child,
          ),
        );

    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: AppStateScope(
          notifier: state,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: theme,
            home: ColoredBox(
              color: dark ? const Color(0xFF05060A) : const Color(0xFFEFEFF1),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    screen(const HomePage()),
                    const SizedBox(width: 16),
                    screen(const DashboardPage()),
                    const SizedBox(width: 16),
                    screen(const SettingsPage()),
                    const SizedBox(width: 16),
                    screen(const SubscriptionsPage()),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 700));

    final boundary =
        key.currentContext!.findRenderObject() as RenderRepaintBoundary;
    await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 1.5);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      final dir = Directory('tool/preview/out')..createSync(recursive: true);
      File('${dir.path}/sheet-${dark ? 'dark' : 'light'}.png')
          .writeAsBytesSync(data!.buffer.asUint8List());
    });
  }

  testWidgets('dark sheet', (tester) => render(tester, dark: true));

  testWidgets('light sheet', (tester) => render(tester, dark: false));
}
