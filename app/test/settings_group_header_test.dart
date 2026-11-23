import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vpn_mastery/theme/app_palette.dart';
import 'package:vpn_mastery/theme/app_theme.dart';
import 'package:vpn_mastery/widgets/settings_group.dart';

/// The section caption sits above a card and used to place its icon against
/// the whole title+subtitle block, which pushed the glyph between the two
/// lines instead of onto the caption line.
void main() {
  Future<void> pumpGroup(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(AppPalette.forest, dense: true),
        home: Scaffold(
          body: ListView(
            children: const [
              SettingsGroup(
                title: 'Режим подключения',
                subtitle: 'Авто выбирает ядро по протоколу и больше не '
                    'переключает его само',
                icon: Icons.tune_rounded,
                children: [SizedBox(height: 40)],
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('section icon lines up with the caption, not the subtitle', (
    tester,
  ) async {
    await pumpGroup(tester);

    final icon = tester.getRect(find.byIcon(Icons.tune_rounded));
    final title = tester.getRect(find.text('РЕЖИМ ПОДКЛЮЧЕНИЯ'));
    final subtitle = tester.getRect(
      find.textContaining('Авто выбирает ядро'),
    );

    // Same line as the caption.
    expect(
      (icon.center.dy - title.center.dy).abs(),
      lessThanOrEqualTo(2.0),
      reason: 'icon centre must match the caption centre',
    );
    // And well above the subtitle, not floating between the two lines.
    expect(icon.bottom, lessThanOrEqualTo(subtitle.top + 1));
    // Indented caption stays to the right of the icon.
    expect(title.left, greaterThan(icon.right));
  });

  testWidgets('header without a subtitle stays centred', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(AppPalette.forest, dense: true),
        home: Scaffold(
          body: ListView(
            children: const [
              SettingsGroup(
                title: 'Обновлять подписки',
                icon: Icons.sync_rounded,
                children: [SizedBox(height: 20)],
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final icon = tester.getRect(find.byIcon(Icons.sync_rounded));
    final title = tester.getRect(find.text('ОБНОВЛЯТЬ ПОДПИСКИ'));
    expect((icon.center.dy - title.center.dy).abs(), lessThanOrEqualTo(2.0));
  });
}
