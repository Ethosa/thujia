import 'package:flutter/material.dart';

/// Shared insets for settings-style lists.
const kSettingsListPadding = EdgeInsets.fromLTRB(16, 8, 16, 24);

/// Status / ping colors stay readable across brand palettes.
extension VpnStatusColors on ColorScheme {
  Color get statusConnected => brightness == Brightness.dark
      ? const Color(0xFF4ADE80)
      : const Color(0xFF16A34A);

  Color get statusConnecting => brightness == Brightness.dark
      ? const Color(0xFFFBBF24)
      : const Color(0xFFD97706);

  Color get statusDisconnected => onSurfaceVariant;

  Color get statusMuted => onSurface.withValues(alpha: 0.38);

  Color get statusWarn => brightness == Brightness.dark
      ? const Color(0xFFFB923C)
      : const Color(0xFFEA580C);

  Color pingColor(int? ms) {
    if (ms == null) return statusMuted;
    if (ms < 120) return statusConnected;
    if (ms < 250) return statusConnecting;
    if (ms < 1000) return statusWarn;
    return error;
  }
}
