import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vpn_mastery/features/settings/diagnostics_page.dart';
import 'package:vpn_mastery/platform/desktop_tun_engine.dart';
import 'package:vpn_mastery/platform/libbox_bridge.dart';
import 'package:vpn_mastery/services/app_state.dart';
import 'package:vpn_mastery/theme/app_palette.dart';
import 'package:vpn_mastery/theme/app_theme.dart';

void main() {
  testWidgets('diagnostics exposes the engine inventory', (tester) async {
    // The desktop engine reports every sidecar (present or not), which makes
    // the inventory path testable without a method channel.
    final state = AppState(bridge: LibboxBridge(engine: DesktopTunEngine()));
    await tester.pumpWidget(
      AppStateScope(
        notifier: state,
        child: MaterialApp(
          theme: AppTheme.dark(AppPalette.forest, dense: true),
          home: const DiagnosticsPage(),
        ),
      ),
    );
    // initState schedules both loads for the first frame.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 200));

    // A tile, not an inline list: the diagnostics body is a fixed column, so
    // ten engine rows overflowed short screens.
    expect(find.text('Ядра'), findsOneWidget);
    expect(find.textContaining('движков'), findsOneWidget);

    await tester.tap(find.text('Ядра'));
    await tester.pumpAndSettle();
    expect(find.text('sing-box'), findsWidgets);
    // The inventory runs on every desktop platform. Windows/Linux checkouts
    // with different sidecar sets report either a healthy or a missing icon.
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is Icon &&
            (widget.icon == Icons.check_circle_outline ||
                widget.icon == Icons.error_outline_rounded),
      ),
      findsWidgets,
    );
  });
}
