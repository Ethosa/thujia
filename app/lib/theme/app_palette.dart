import 'package:flutter/material.dart';

enum AppPalette {
  system,
  forest,
  ocean,
  indigo,
  ember,
  slate;

  Color get seed => switch (this) {
        AppPalette.system => const Color(0xFF0B6E4F),
        AppPalette.forest => const Color(0xFF0B6E4F),
        AppPalette.ocean => const Color(0xFF0E7490),
        AppPalette.indigo => const Color(0xFF4F46E5),
        AppPalette.ember => const Color(0xFFC2410C),
        AppPalette.slate => const Color(0xFF475569),
      };

  String get prefsValue => name;

  static AppPalette fromPrefs(String? raw) {
    for (final e in AppPalette.values) {
      if (e.name == raw) return e;
    }
    return AppPalette.forest;
  }
}

enum AppThemeMode {
  system,
  light,
  dark;

  ThemeMode get material => switch (this) {
        AppThemeMode.system => ThemeMode.system,
        AppThemeMode.light => ThemeMode.light,
        AppThemeMode.dark => ThemeMode.dark,
      };

  String get prefsValue => name;

  static AppThemeMode fromPrefs(String? raw) {
    return switch (raw) {
      'light' => AppThemeMode.light,
      'system' => AppThemeMode.system,
      _ => AppThemeMode.dark,
    };
  }
}
