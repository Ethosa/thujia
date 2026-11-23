import 'package:flutter/material.dart';

enum AppPalette {
  system,
  forest,
  ocean,
  indigo,
  ember,
  slate,
  sand;

  Color get seed => switch (this) {
    AppPalette.system => const Color(0xFF0B6E4F),
    AppPalette.forest => const Color(0xFF0B6E4F),
    AppPalette.ocean => const Color(0xFF0E7490),
    AppPalette.indigo => const Color(0xFF4F46E5),
    AppPalette.ember => const Color(0xFFC2410C),
    AppPalette.slate => const Color(0xFF475569),
    AppPalette.sand => const Color(0xFFA6A092),
  };

  /// Accent used for the generated scheme. Warm sand is deliberately light, so
  /// in light mode it has to be darkened to stay readable as text.
  Color seedFor(bool dark) => switch (this) {
    AppPalette.sand => dark ? const Color(0xFFA6A092) : const Color(0xFF6F6A5C),
    _ => seed,
  };

  /// Foreground on top of a filled accent. `#A6A092` is light enough that
  /// white text on it fails contrast, so it takes near-black ink instead of the
  /// luminance-derived white.
  Color? accentForeground(bool dark) => switch (this) {
    AppPalette.sand => dark ? const Color(0xFF17160F) : Colors.white,
    _ => null,
  };

  /// Sand carries a hand-tuned warm neutral ramp instead of the default one.
  bool get hasCustomNeutrals => this == AppPalette.sand;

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
