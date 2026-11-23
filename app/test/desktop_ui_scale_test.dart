import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vpn_mastery/widgets/desktop_metrics.dart';

void main() {
  test('desktop UI scale snaps to 100, 125 or 150', () {
    // 100 % is the default: the OS already scales for DPI, and compounding the
    // two made the desktop UI read as oversized.
    expect(kDefaultDesktopUiScalePercent, 100);
    expect(clampDesktopUiScalePercent(null), 100);
    expect(clampDesktopUiScalePercent(100), 100);
    expect(clampDesktopUiScalePercent(125), 125);
    expect(clampDesktopUiScalePercent(150), 150);
    expect(clampDesktopUiScalePercent(110), 100);
    expect(clampDesktopUiScalePercent(0), 100);
  });

  test('desktop density stays compact below 150%', () {
    expect(desktopVisualDensity(100), VisualDensity.compact);
    expect(desktopVisualDensity(125), VisualDensity.compact);
    expect(desktopVisualDensity(150), VisualDensity.standard);
  });

  test('wide settings pages use two columns', () {
    expect(desktopGridColumnCount(500, minWidth: 400, maxColumns: 2), 1);
    expect(desktopGridColumnCount(820, minWidth: 400, maxColumns: 2), 2);
    expect(desktopGridColumnCount(1600, minWidth: 400, maxColumns: 2), 2);
    expect(desktopGridColumnCount(1600, minWidth: 320, maxColumns: 3), 3);
  });

  test('adaptive flex columns follow width, not host OS', () {
    expect(adaptiveFlexColumnCount(400), 1);
    expect(adaptiveFlexColumnCount(779), 1);
    expect(adaptiveFlexColumnCount(780), 2);
    expect(adaptiveFlexColumnCount(1000), 2);
    expect(adaptiveFlexColumnCount(1200, maxColumns: 3), 3);
    expect(adaptiveFlexColumnCount(1200, maxColumns: 2), 2);
  });
}
