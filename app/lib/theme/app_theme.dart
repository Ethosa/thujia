import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:vpn_mastery/theme/app_palette.dart';

class AppChrome extends ThemeExtension<AppChrome> {
  const AppChrome({required this.showOutlines});

  final bool showOutlines;

  BorderSide? hairlineOrNull(Color color, {double width = 1}) {
    if (!showOutlines) return null;
    return BorderSide(color: color, width: width);
  }

  Border? boxBorder(Color color, {double width = 1}) {
    final side = hairlineOrNull(color, width: width);
    if (side == null) return null;
    return Border.fromBorderSide(side);
  }

  @override
  AppChrome copyWith({bool? showOutlines}) {
    return AppChrome(showOutlines: showOutlines ?? this.showOutlines);
  }

  @override
  AppChrome lerp(ThemeExtension<AppChrome>? other, double t) {
    if (other is! AppChrome) return this;
    return t < 0.5 ? this : other;
  }
}

extension AppChromeX on ThemeData {
  AppChrome get chrome =>
      extension<AppChrome>() ?? const AppChrome(showOutlines: false);
}

class AppTheme {
  static const radius = 14.0;
  static const buttonRadius = 12.0;
  static const themeAnim = Duration(milliseconds: 250);

  static ThemeData light(
    AppPalette palette, {
    bool showOutlines = false,
    ColorScheme? dynamicScheme,
  }) => _build(palette, Brightness.light, showOutlines, dynamicScheme);

  static ThemeData dark(
    AppPalette palette, {
    bool showOutlines = false,
    ColorScheme? dynamicScheme,
  }) => _build(palette, Brightness.dark, showOutlines, dynamicScheme);

  static ThemeData _build(
    AppPalette palette,
    Brightness brightness,
    bool showOutlines,
    ColorScheme? dynamicScheme,
  ) {
    final scheme =
        dynamicScheme ??
        ColorScheme.fromSeed(seedColor: palette.seed, brightness: brightness);
    final dark = brightness == Brightness.dark;
    final base = ThemeData(
      colorScheme: scheme,
      useMaterial3: true,
      brightness: brightness,
      scaffoldBackgroundColor: scheme.surface,
    );
    final outline = scheme.outlineVariant.withValues(alpha: dark ? 0.55 : 0.7);
    final controlOutline = BorderSide(
      color: scheme.outline.withValues(alpha: dark ? 0.7 : 0.85),
    );
    final cardHairline = showOutlines
        ? BorderSide(color: outline)
        : BorderSide.none;
    final cardFill = dark
        ? scheme.surfaceContainerHigh
        : scheme.surfaceContainerHighest;
    return base.copyWith(
      extensions: [AppChrome(showOutlines: showOutlines)],
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: PredictiveBackPageTransitionsBuilder(),
        },
      ),
      appBarTheme: AppBarTheme(
        centerTitle: false,
        scrolledUnderElevation: 0,
        backgroundColor: scheme.surface,
        foregroundColor: scheme.onSurface,
        systemOverlayStyle: SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          systemNavigationBarColor: Colors.transparent,
          statusBarIconBrightness: dark ? Brightness.light : Brightness.dark,
          systemNavigationBarIconBrightness: dark
              ? Brightness.light
              : Brightness.dark,
        ),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: cardFill,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radius),
          side: cardHairline,
        ),
        margin: EdgeInsets.zero,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style:
            FilledButton.styleFrom(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(buttonRadius),
              ),
              minimumSize: const Size(0, 44),
            ).copyWith(
              overlayColor: WidgetStateProperty.resolveWith((states) {
                if (states.contains(WidgetState.hovered)) {
                  return scheme.onPrimary.withValues(alpha: 0.10);
                }
                if (states.contains(WidgetState.pressed)) {
                  return scheme.onPrimary.withValues(alpha: 0.16);
                }
                return null;
              }),
            ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(buttonRadius),
          ),
          side: controlOutline,
          minimumSize: const Size(0, 44),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surfaceContainerHighest.withValues(alpha: 0.55),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(buttonRadius),
          borderSide: controlOutline,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(buttonRadius),
          borderSide: controlOutline,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(buttonRadius),
          borderSide: BorderSide(color: scheme.primary, width: 1.5),
        ),
      ),
      dialogTheme: DialogThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        showDragHandle: true,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      listTileTheme: ListTileThemeData(
        contentPadding: const EdgeInsets.symmetric(horizontal: 14),
        minVerticalPadding: 6,
        visualDensity: const VisualDensity(horizontal: 0, vertical: -2),
        selectedTileColor: scheme.primary.withValues(alpha: 0.08),
      ),
      chipTheme: base.chipTheme.copyWith(
        showCheckmark: false,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 0),
        labelPadding: const EdgeInsets.symmetric(horizontal: 6),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        side: BorderSide.none,
        selectedColor: scheme.secondaryContainer,
        backgroundColor: scheme.surfaceContainerHighest,
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          visualDensity: VisualDensity.compact,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          side: WidgetStatePropertyAll(controlOutline),
        ),
      ),
      dividerTheme: DividerThemeData(
        color: scheme.outline.withValues(alpha: 0.14),
      ),
    );
  }
}
