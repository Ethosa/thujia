import 'package:flutter/material.dart';
import 'package:vpn_mastery/platform/host.dart';

const kDesktopUiScalePercents = [100, 125, 150];
// 100 % by default: the system already scales by DPI, and 125 % on top of a
// 150 % display made every label read as oversized. 125/150 stay opt-in.
const kDefaultDesktopUiScalePercent = 100;

int clampDesktopUiScalePercent(int? raw) {
  if (raw == 100 || raw == 125 || raw == 150) return raw!;
  return kDefaultDesktopUiScalePercent;
}

VisualDensity desktopVisualDensity(int percent) {
  return percent >= 150 ? VisualDensity.standard : VisualDensity.compact;
}

/// Matches [MediaQuery] text scaling applied by the desktop shell.
double desktopUiScaleOf(BuildContext context) {
  if (!isDesktopHost) return 1.0;
  return MediaQuery.textScalerOf(context).scale(1.0);
}

double desktopIconSize(BuildContext context, double size) {
  return size * desktopUiScaleOf(context);
}

int desktopGridColumnCount(
  double width, {
  double minWidth = 360,
  int maxColumns = 3,
}) {
  if (!width.isFinite || width <= 0) return 1;
  return (width / minWidth).floor().clamp(1, maxColumns);
}

/// Settings / card pages: one column on phones and narrow windows, more when wide.
/// Same breakpoints on Android, Windows, and Linux — host OS does not matter.
int adaptiveFlexColumnCount(
  double width, {
  int maxColumns = 2,
  double twoColumnMin = 780,
  double threeColumnMin = 1180,
}) {
  if (!width.isFinite || width <= 0) return 1;
  if (maxColumns <= 1 || width < twoColumnMin) return 1;
  if (maxColumns >= 3 && width >= threeColumnMin) return 3;
  return 2;
}
