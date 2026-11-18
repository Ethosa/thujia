import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vpn_mastery/widgets/sensitive_blur.dart';

void main() {
  testWidgets('SensitiveBlur eases the filter in instead of snapping', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: SensitiveBlur(enabled: false, child: Text('secret')),
      ),
    );
    expect(find.byType(ImageFiltered), findsNothing);

    await tester.pumpWidget(
      const MaterialApp(
        home: SensitiveBlur(enabled: true, child: Text('secret')),
      ),
    );
    await tester.pump();
    expect(find.byType(ImageFiltered), findsNothing);

    await tester.pump(const Duration(milliseconds: 80));
    expect(find.byType(ImageFiltered), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.byType(ImageFiltered), findsOneWidget);
    expect(find.text('secret'), findsOneWidget);
  });
}
