// Renders the main screens to PNG files (no device needed):
//
//   flutter test tool/preview/render_test.dart
//
// Output: tool/preview/out/<screen>-<theme>.png
//
// Note: `flutter test` has no system font, so every glyph is drawn as a
// placeholder box. Colours, spacing, borders and iconography are real.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vpn_mastery/features/dashboard/dashboard_page.dart';
import 'package:vpn_mastery/features/home/home_page.dart';
import 'package:vpn_mastery/features/settings/settings_page.dart';
import 'package:vpn_mastery/features/subscriptions/subscriptions_page.dart';
import 'package:vpn_mastery/theme/app_palette.dart';
import 'package:vpn_mastery/theme/app_theme.dart';

import 'main.dart' show seedState;

const _size = Size(390, 844);

void main() {
  final screens = <String, Widget>{
    'home': const HomePage(),
    'dashboard': const DashboardPage(),
    'settings': const SettingsPage(),
    'subscriptions': const SubscriptionsPage(),
  };

  setUpAll(() {
    // Settings asks the platform for the libbox version.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('com.vpnmastery.vpn_mastery/vpn'),
      (call) async => null,
    );
  });

  for (final dark in [true, false]) {
    for (final entry in screens.entries) {
      testWidgets('${entry.key} (${dark ? 'dark' : 'light'})', (tester) async {
        tester.view.physicalSize = _size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final key = GlobalKey();
        await tester.pumpWidget(
          RepaintBoundary(
            key: key,
            child: AppStateScope(
              notifier: seedState(),
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                theme: dark
                    ? AppTheme.dark(AppPalette.indigo, dense: true)
                    : AppTheme.light(AppPalette.indigo, dense: true),
                home: MediaQuery(
                  data: const MediaQueryData(
                    size: _size,
                    devicePixelRatio: 1,
                    padding: EdgeInsets.only(top: 24, bottom: 8),
                    textScaler: TextScaler.noScaling,
                  ),
                  child: entry.value,
                ),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 700));

        final boundary =
            key.currentContext!.findRenderObject() as RenderRepaintBoundary;
        await tester.runAsync(() async {
          final image = await boundary.toImage(pixelRatio: 2);
          final data = await image.toByteData(format: ui.ImageByteFormat.png);
          final dir = Directory('tool/preview/out')
            ..createSync(recursive: true);
          File('${dir.path}/${entry.key}-${dark ? 'dark' : 'light'}.png')
              .writeAsBytesSync(data!.buffer.asUint8List());
        });
      });
    }
  }
}
