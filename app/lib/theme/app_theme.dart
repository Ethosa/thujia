import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:vpn_mastery/theme/app_palette.dart';

/// Extra chrome flags carried through the theme so plain widgets can read the
/// selected look without touching [AppState].
class AppChrome extends ThemeExtension<AppChrome> {
  const AppChrome({
    required this.showOutlines,
    this.dense = true,
  });

  final bool showOutlines;

  /// Dense (IDE-like) spacing. Off = comfortable, roomier rows.
  final bool dense;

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
  AppChrome copyWith({bool? showOutlines, bool? dense}) {
    return AppChrome(
      showOutlines: showOutlines ?? this.showOutlines,
      dense: dense ?? this.dense,
    );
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

  bool get isDense => chrome.dense;
}

/// Monospace / numeric text helpers — the "IDE" half of the look: metrics,
/// addresses, ports and log lines get a stable, tabular grid.
abstract final class AppType {
  /// Bundled on Android as `monospace`, `Consolas` on Windows, Menlo on macOS.
  static String get monoFamily {
    if (Platform.isWindows) return 'Consolas';
    if (Platform.isMacOS) return 'Menlo';
    return 'monospace';
  }

  static const numeric = <FontFeature>[FontFeature.tabularFigures()];

  static TextStyle mono({
    double? size,
    FontWeight? weight,
    Color? color,
    double? height,
    double? letterSpacing,
  }) {
    return TextStyle(
      fontFamily: monoFamily,
      fontFamilyFallback: const ['monospace', 'Courier New'],
      fontSize: size ?? 12,
      fontWeight: weight ?? FontWeight.w500,
      color: color,
      height: height ?? 1.25,
      letterSpacing: letterSpacing ?? 0,
      fontFeatures: numeric,
    );
  }
}

class AppTheme {
  // Linear-ish geometry: small radii, hairline borders, flat surfaces.
  static const radius = 8.0; // cards / groups (requested ramp: 4-8 px)
  static const buttonRadius = 6.0; // buttons, fields, chips
  static const fieldRadius = 7.0;
  static const themeAnim = Duration(milliseconds: 160);
  static const hairlineWidth = 1.0;

  static ThemeData light(
    AppPalette palette, {
    bool showOutlines = false,
    bool dense = true,
    ColorScheme? dynamicScheme,
  }) =>
      _build(
        palette,
        Brightness.light,
        showOutlines,
        dense,
        dynamicScheme,
      );

  static ThemeData dark(
    AppPalette palette, {
    bool showOutlines = false,
    bool dense = true,
    ColorScheme? dynamicScheme,
  }) =>
      _build(
        palette,
        Brightness.dark,
        showOutlines,
        dense,
        dynamicScheme,
      );

  /// Linear-style neutral ramp. The brand palette only supplies the accent, so
  /// every theme keeps the same calm chrome.
  static ColorScheme _neutrals(
    ColorScheme base,
    bool dark,
    AppPalette palette,
  ) {
    if (palette.hasCustomNeutrals) return _sand(base, dark);
    if (dark) {
      final accent = base.primary;
      return base.copyWith(
        surface: const Color(0xFF0B0C0E),
        surfaceDim: const Color(0xFF09090B),
        surfaceBright: const Color(0xFF1B1D21),
        surfaceContainerLowest: const Color(0xFF08090A),
        surfaceContainerLow: const Color(0xFF101113),
        surfaceContainer: const Color(0xFF141518),
        surfaceContainerHigh: const Color(0xFF17191C),
        surfaceContainerHighest: const Color(0xFF1C1E22),
        onSurface: const Color(0xFFE7E9EC),
        onSurfaceVariant: const Color(0xFF9BA2AC),
        outline: const Color(0xFF3A3E45),
        outlineVariant: const Color(0xFF24262B),
        inverseSurface: const Color(0xFFE7E9EC),
        onInverseSurface: const Color(0xFF101113),
        surfaceTint: Colors.transparent,
        primary: accent,
        onPrimary: _onAccent(accent),
        primaryContainer: Color.alphaBlend(
          accent.withValues(alpha: 0.20),
          const Color(0xFF141518),
        ),
        onPrimaryContainer: const Color(0xFFE7E9EC),
        secondaryContainer: const Color(0xFF1C1E22),
        onSecondaryContainer: const Color(0xFFE7E9EC),
        tertiaryContainer: const Color(0xFF1C1E22),
        onTertiaryContainer: const Color(0xFFE7E9EC),
        errorContainer: Color.alphaBlend(
          base.error.withValues(alpha: 0.22),
          const Color(0xFF141518),
        ),
        onErrorContainer: const Color(0xFFFFD9D6),
      );
    }
    final accent = base.primary;
    // A slightly grey page with pure-white cards: on #FAFAFA the card and the
    // page were the same colour and only the hairline told them apart.
    return base.copyWith(
      surface: const Color(0xFFF6F6F7),
      surfaceDim: const Color(0xFFEDEDEE),
      surfaceBright: const Color(0xFFFFFFFF),
      surfaceContainerLowest: const Color(0xFFFFFFFF),
      surfaceContainerLow: const Color(0xFFFFFFFF),
      surfaceContainer: const Color(0xFFFFFFFF),
      surfaceContainerHigh: const Color(0xFFFFFFFF),
      surfaceContainerHighest: const Color(0xFFEFEFF1),
      onSurface: const Color(0xFF18181B),
      onSurfaceVariant: const Color(0xFF5F6368),
      outline: const Color(0xFFC9CACE),
      outlineVariant: const Color(0xFFE4E4E7),
      inverseSurface: const Color(0xFF18181B),
      onInverseSurface: const Color(0xFFFAFAFA),
      surfaceTint: Colors.transparent,
      primary: accent,
      onPrimary: _onAccent(accent),
      primaryContainer: Color.alphaBlend(
        accent.withValues(alpha: 0.14),
        const Color(0xFFFFFFFF),
      ),
      onPrimaryContainer: const Color(0xFF18181B),
      secondaryContainer: const Color(0xFFEFEFF1),
      onSecondaryContainer: const Color(0xFF18181B),
      tertiaryContainer: const Color(0xFFEFEFF1),
      onTertiaryContainer: const Color(0xFF18181B),
      errorContainer: Color.alphaBlend(
        base.error.withValues(alpha: 0.16),
        const Color(0xFFFFFFFF),
      ),
      onErrorContainer: const Color(0xFF3B0A0A),
    );
  }

  /// Warm grey ramp: background 18 18 18, panels 20 20 20, borders 30 30 30,
  /// text E7E7E7, accent A6A092. Muted shadows, hairlines, no tint.
  static ColorScheme _sand(ColorScheme base, bool dark) {
    final accent = base.primary;
    final onAccent =
        AppPalette.sand.accentForeground(dark) ?? _onAccent(accent);
    if (dark) {
      return base.copyWith(
        surface: const Color(0xFF181818),
        surfaceDim: const Color(0xFF131313),
        surfaceBright: const Color(0xFF262626),
        surfaceContainerLowest: const Color(0xFF141414),
        surfaceContainerLow: const Color(0xFF202020),
        surfaceContainer: const Color(0xFF232323),
        surfaceContainerHigh: const Color(0xFF262626),
        surfaceContainerHighest: const Color(0xFF2C2C2C),
        onSurface: const Color(0xFFE7E7E7),
        onSurfaceVariant: const Color(0xFFA5A49E),
        outline: const Color(0xFF3C3C3B),
        outlineVariant: const Color(0xFF303030),
        inverseSurface: const Color(0xFFE7E7E7),
        onInverseSurface: const Color(0xFF181818),
        surfaceTint: Colors.transparent,
        primary: accent,
        onPrimary: onAccent,
        primaryContainer: Color.alphaBlend(
          accent.withValues(alpha: 0.22),
          const Color(0xFF232323),
        ),
        onPrimaryContainer: const Color(0xFFF2EFE6),
        secondaryContainer: const Color(0xFF2C2C2C),
        onSecondaryContainer: const Color(0xFFE7E7E7),
        tertiaryContainer: const Color(0xFF2C2C2C),
        onTertiaryContainer: const Color(0xFFE7E7E7),
        errorContainer: Color.alphaBlend(
          base.error.withValues(alpha: 0.22),
          const Color(0xFF232323),
        ),
        onErrorContainer: const Color(0xFFFFD9D6),
      );
    }
    return base.copyWith(
      surface: const Color(0xFFF4F2ED),
      surfaceDim: const Color(0xFFEAE7E0),
      surfaceBright: const Color(0xFFFFFFFF),
      surfaceContainerLowest: const Color(0xFFFFFFFF),
      surfaceContainerLow: const Color(0xFFFFFFFF),
      surfaceContainer: const Color(0xFFFBF9F5),
      surfaceContainerHigh: const Color(0xFFFFFFFF),
      surfaceContainerHighest: const Color(0xFFEDEAE3),
      onSurface: const Color(0xFF1C1B17),
      onSurfaceVariant: const Color(0xFF5E5B52),
      outline: const Color(0xFFCFCBC0),
      outlineVariant: const Color(0xFFE2DED4),
      inverseSurface: const Color(0xFF1C1B17),
      onInverseSurface: const Color(0xFFF4F2ED),
      surfaceTint: Colors.transparent,
      primary: accent,
      onPrimary: onAccent,
      primaryContainer: Color.alphaBlend(
        accent.withValues(alpha: 0.16),
        const Color(0xFFFFFFFF),
      ),
      onPrimaryContainer: const Color(0xFF1C1B17),
      secondaryContainer: const Color(0xFFEDEAE3),
      onSecondaryContainer: const Color(0xFF1C1B17),
      tertiaryContainer: const Color(0xFFEDEAE3),
      onTertiaryContainer: const Color(0xFF1C1B17),
      errorContainer: Color.alphaBlend(
        base.error.withValues(alpha: 0.16),
        const Color(0xFFFFFFFF),
      ),
      onErrorContainer: const Color(0xFF3B0A0A),
    );
  }

  static Color _onAccent(Color accent) =>
      accent.computeLuminance() > 0.55 ? const Color(0xFF0B0C0E) : Colors.white;

  static TextTheme _text(bool dark) {
    final fg = dark ? const Color(0xFFE7E9EC) : const Color(0xFF18181B);
    final dim = dark ? const Color(0xFF9BA2AC) : const Color(0xFF5F6368);
    TextStyle s(
      double size,
      FontWeight weight, {
      double ls = 0,
      double height = 1.32,
      Color? color,
    }) =>
        TextStyle(
          fontSize: size,
          fontWeight: weight,
          letterSpacing: ls,
          height: height,
          color: color ?? fg,
          fontFeatures: AppType.numeric,
        );

    return TextTheme(
      displayLarge: s(34, FontWeight.w700, ls: -0.9, height: 1.15),
      displayMedium: s(28, FontWeight.w700, ls: -0.7, height: 1.15),
      displaySmall: s(24, FontWeight.w600, ls: -0.5, height: 1.18),
      headlineMedium: s(21, FontWeight.w600, ls: -0.4, height: 1.2),
      headlineSmall: s(18, FontWeight.w600, ls: -0.3, height: 1.22),
      titleLarge: s(16, FontWeight.w600, ls: -0.2, height: 1.25),
      titleMedium: s(14, FontWeight.w600, ls: -0.1, height: 1.28),
      titleSmall: s(12.5, FontWeight.w600, ls: 0, height: 1.3),
      bodyLarge: s(14, FontWeight.w400, height: 1.4),
      bodyMedium: s(13, FontWeight.w400, height: 1.4),
      bodySmall: s(11.8, FontWeight.w400, height: 1.4, color: dim),
      labelLarge: s(13, FontWeight.w600, ls: 0, height: 1.25),
      labelMedium: s(11.5, FontWeight.w500, ls: 0.1, height: 1.25, color: dim),
      labelSmall: s(10.5, FontWeight.w600, ls: 0.7, height: 1.2, color: dim),
    );
  }

  static ThemeData _build(
    AppPalette palette,
    Brightness brightness,
    bool showOutlines,
    bool dense,
    ColorScheme? dynamicScheme,
  ) {
    final bright = brightness == Brightness.dark;
    final seedScheme =
        dynamicScheme ??
        ColorScheme.fromSeed(
          seedColor: palette.seedFor(bright),
          brightness: brightness,
        );
    final scheme = _neutrals(seedScheme, bright, palette);
    final base = ThemeData(
      colorScheme: scheme,
      useMaterial3: true,
      brightness: brightness,
      // Inter where the platform has it, then the next best grotesque. A
      // missing family falls back to the system font, so this is safe on
      // Android, where none of them are bundled.
      fontFamily: 'Inter',
      fontFamilyFallback: const ['Geist', 'IBM Plex Sans', 'Roboto'],
    );
    final text = _text(bright);
    final hairline = scheme.outlineVariant;
    final borderSide = BorderSide(color: hairline, width: hairlineWidth);
    final fieldSide = BorderSide(color: scheme.outline.withValues(alpha: 0.55));
    final textButtonPadding = dense
        ? const EdgeInsets.symmetric(horizontal: 10, vertical: 6)
        : const EdgeInsets.symmetric(horizontal: 14, vertical: 10);
    final controlHeight = dense ? 34.0 : 42.0;
    final controlRadius = BorderRadius.circular(buttonRadius);

    return base.copyWith(
      textTheme: text,
      primaryTextTheme: text,
      extensions: [
        AppChrome(showOutlines: showOutlines, dense: dense),
      ],
      visualDensity: dense
          ? VisualDensity.compact
          : VisualDensity.standard,
      // Compact visuals, but never below the 48 dp touch target: this ships
      // on phones, where shrinkWrap makes rows hard to hit.
      materialTapTargetSize: MaterialTapTargetSize.padded,
      splashFactory: InkSparkle.splashFactory,
      scaffoldBackgroundColor: scheme.surface,
      canvasColor: scheme.surface,
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: PredictiveBackPageTransitionsBuilder(),
        },
      ),
      iconTheme: IconThemeData(size: 20, color: scheme.onSurfaceVariant),
      primaryIconTheme: IconThemeData(size: 20, color: scheme.onSurface),
      appBarTheme: AppBarTheme(
        centerTitle: false,
        elevation: 0,
        scrolledUnderElevation: 0,
        toolbarHeight: dense ? 52 : 58,
        titleSpacing: dense ? 14 : 18,
        backgroundColor: scheme.surface,
        surfaceTintColor: Colors.transparent,
        foregroundColor: scheme.onSurface,
        titleTextStyle: text.titleLarge?.copyWith(fontSize: 15.5),
        systemOverlayStyle: SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          systemNavigationBarColor: Colors.transparent,
          statusBarIconBrightness: bright ? Brightness.light : Brightness.dark,
          systemNavigationBarIconBrightness:
              bright ? Brightness.light : Brightness.dark,
        ),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: scheme.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTheme.radius),
          side: borderSide,
        ),
      ),
      dividerTheme: DividerThemeData(
        color: hairline,
        thickness: hairlineWidth,
        space: hairlineWidth,
      ),
      listTileTheme: ListTileThemeData(
        dense: dense,
        contentPadding: EdgeInsets.symmetric(horizontal: dense ? 12 : 16),
        horizontalTitleGap: dense ? 10 : 14,
        minVerticalPadding: dense ? 2 : 6,
        minLeadingWidth: dense ? 28 : 34,
        iconColor: scheme.onSurfaceVariant,
        textColor: scheme.onSurface,
        titleTextStyle: text.titleSmall?.copyWith(
          fontSize: dense ? 13.5 : 14,
          fontWeight: FontWeight.w500,
        ),
        subtitleTextStyle: text.bodySmall,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(7)),
        selectedColor: scheme.onSurface,
        selectedTileColor: scheme.primary.withValues(alpha: bright ? 0.10 : 0.08),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          shape: RoundedRectangleBorder(borderRadius: controlRadius),
          minimumSize: Size(0, controlHeight),
          padding: const EdgeInsets.symmetric(horizontal: 14),
          textStyle: text.labelLarge,
          elevation: 0,
        ).copyWith(
          overlayColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.hovered)) {
              return scheme.onPrimary.withValues(alpha: 0.12);
            }
            if (states.contains(WidgetState.pressed)) {
              return scheme.onPrimary.withValues(alpha: 0.2);
            }
            return null;
          }),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          shape: RoundedRectangleBorder(borderRadius: controlRadius),
          side: fieldSide,
          minimumSize: Size(0, controlHeight),
          padding: const EdgeInsets.symmetric(horizontal: 14),
          textStyle: text.labelLarge,
          foregroundColor: scheme.onSurface,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          shape: RoundedRectangleBorder(borderRadius: controlRadius),
          padding: textButtonPadding,
          minimumSize: Size(0, dense ? 30 : 38),
          textStyle: text.labelLarge,
          foregroundColor: scheme.primary,
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          minimumSize: Size.square(dense ? 32 : 40),
          padding: EdgeInsets.all(dense ? 6 : 8),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(7)),
          foregroundColor: scheme.onSurfaceVariant,
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        isDense: dense,
        fillColor: scheme.surfaceContainerHighest.withValues(
          alpha: bright ? 0.5 : 0.7,
        ),
        contentPadding: EdgeInsets.symmetric(
          horizontal: dense ? 10 : 14,
          vertical: dense ? 9 : 13,
        ),
        hintStyle: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
        labelStyle: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(fieldRadius),
          borderSide: fieldSide,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(fieldRadius),
          borderSide: fieldSide,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(fieldRadius),
          borderSide: BorderSide(color: scheme.primary, width: 1.4),
        ),
      ),
      chipTheme: base.chipTheme.copyWith(
        showCheckmark: false,
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 0),
        labelPadding: const EdgeInsets.symmetric(horizontal: 4),
        labelStyle: text.labelMedium?.copyWith(
          color: scheme.onSurfaceVariant,
          fontSize: dense ? 10.5 : 11.5,
          letterSpacing: 0.15,
        ),
        side: BorderSide(color: hairline),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)),
        backgroundColor: Colors.transparent,
        selectedColor: scheme.primaryContainer,
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          visualDensity: dense ? VisualDensity.compact : VisualDensity.standard,
          tapTargetSize: dense
              ? MaterialTapTargetSize.shrinkWrap
              : MaterialTapTargetSize.padded,
          textStyle: WidgetStatePropertyAll(text.labelLarge),
          side: WidgetStatePropertyAll(fieldSide),
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(borderRadius: controlRadius),
          ),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: scheme.surfaceContainer,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: borderSide,
        ),
        titleTextStyle: text.titleLarge,
        contentTextStyle: text.bodyMedium,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        showDragHandle: true,
        backgroundColor: scheme.surfaceContainer,
        surfaceTintColor: Colors.transparent,
        modalBarrierColor: Colors.black.withValues(alpha: bright ? 0.6 : 0.35),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(14)),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: bright ? scheme.surfaceContainerHighest : scheme.inverseSurface,
        contentTextStyle: text.bodyMedium?.copyWith(
          color: bright ? scheme.onSurface : scheme.onInverseSurface,
        ),
        insetPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: borderSide,
        ),
      ),
      tooltipTheme: TooltipThemeData(
        waitDuration: const Duration(milliseconds: 400),
        textStyle: text.bodySmall?.copyWith(
          color: bright ? scheme.onSurface : scheme.onInverseSurface,
          fontSize: 11.5,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        decoration: BoxDecoration(
          color: bright ? scheme.surfaceContainerHighest : scheme.inverseSurface,
          borderRadius: BorderRadius.circular(6),
          border: Border.fromBorderSide(borderSide),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: scheme.surfaceContainerHigh,
        surfaceTintColor: Colors.transparent,
        elevation: 8,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: borderSide,
        ),
        textStyle: text.bodyMedium,
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: dense ? 58 : 68,
        elevation: 0,
        backgroundColor: scheme.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        indicatorShape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(7),
        ),
        indicatorColor: scheme.primary.withValues(alpha: bright ? 0.16 : 0.12),
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        labelTextStyle: WidgetStatePropertyAll(
          text.labelMedium?.copyWith(fontSize: 10.5),
        ),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: scheme.surfaceContainerLow,
        indicatorColor: scheme.primary.withValues(alpha: bright ? 0.16 : 0.12),
        indicatorShape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(7),
        ),
        labelType: NavigationRailLabelType.all,
        selectedLabelTextStyle: text.labelSmall?.copyWith(
          color: scheme.onSurface,
        ),
        unselectedLabelTextStyle: text.labelSmall,
        useIndicator: true,
        selectedIconTheme: IconThemeData(size: 19, color: scheme.primary),
        unselectedIconTheme: IconThemeData(
          size: 19,
          color: scheme.onSurfaceVariant,
        ),
      ),
      tabBarTheme: TabBarThemeData(
        indicatorSize: TabBarIndicatorSize.label,
        dividerColor: hairline,
        labelStyle: text.labelLarge?.copyWith(fontSize: 12.5),
        unselectedLabelStyle: text.labelLarge?.copyWith(
          fontSize: 12.5,
          fontWeight: FontWeight.w500,
          color: scheme.onSurfaceVariant,
        ),
        indicator: UnderlineTabIndicator(
          borderSide: BorderSide(color: scheme.primary, width: 1.6),
          insets: const EdgeInsets.symmetric(horizontal: 6),
        ),
      ),
      sliderTheme: base.sliderTheme.copyWith(
        trackHeight: 3,
        activeTrackColor: scheme.primary,
        inactiveTrackColor: scheme.surfaceContainerHighest,
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
        valueIndicatorShape: const RectangularSliderValueIndicatorShape(),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected)
              ? scheme.onPrimary
              : scheme.onSurfaceVariant,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected)
              ? scheme.primary
              : scheme.surfaceContainerHighest,
        ),
        trackOutlineColor: WidgetStatePropertyAll(fieldSide.color),
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      checkboxTheme: CheckboxThemeData(
        visualDensity: VisualDensity.compact,
        side: fieldSide,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
        fillColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? scheme.primary : null,
        ),
      ),
      radioTheme: RadioThemeData(
        visualDensity: VisualDensity.compact,
        // The whole row is tappable, so the radio itself does not need a
        // 48 dp halo on top of it — that halo was what padded radio rows.
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        fillColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected)
              ? scheme.primary
              : scheme.outline,
        ),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: scheme.primary,
        linearTrackColor: scheme.surfaceContainerHighest,
        circularTrackColor: scheme.surfaceContainerHighest,
      ),
      scrollbarTheme: ScrollbarThemeData(
        thickness: const WidgetStatePropertyAll(6),
        radius: const Radius.circular(3),
        thumbColor: WidgetStatePropertyAll(
          scheme.onSurface.withValues(alpha: 0.22),
        ),
        crossAxisMargin: 2,
      ),
      expansionTileTheme: ExpansionTileThemeData(
        shape: const Border(),
        collapsedShape: const Border(),
        tilePadding: EdgeInsets.symmetric(horizontal: dense ? 12 : 16),
        childrenPadding: EdgeInsets.fromLTRB(
          dense ? 12 : 16,
          0,
          dense ? 12 : 16,
          dense ? 8 : 12,
        ),
        textColor: scheme.onSurface,
        collapsedTextColor: scheme.onSurface,
        iconColor: scheme.onSurfaceVariant,
        collapsedIconColor: scheme.onSurfaceVariant,
      ),
    );
  }
}
