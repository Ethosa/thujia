import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vpn_mastery/widgets/traffic_strip.dart';

void main() {
  testWidgets('TrafficStrip uses download/upload icons not text arrows', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: TrafficStrip(
            rxBps: 1 * 1000 * 1000,
            txBps: 211 * 1000,
            rxTotal: 20 * 1000 * 1000,
            txTotal: 4 * 1000 * 1000,
          ),
        ),
      ),
    );

    expect(find.byIcon(Icons.download_rounded), findsOneWidget);
    expect(find.byIcon(Icons.upload_rounded), findsOneWidget);
    expect(find.byIcon(Icons.data_usage_rounded), findsOneWidget);
    expect(find.textContaining('↓'), findsNothing);
    expect(find.textContaining('↑'), findsNothing);
    expect(find.text('1.0MB/s'), findsOneWidget);
    expect(find.text('211KB/s'), findsOneWidget);
    expect(find.text('24MB'), findsOneWidget);
  });
}
