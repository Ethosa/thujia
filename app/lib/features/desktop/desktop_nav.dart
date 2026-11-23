import 'package:flutter/material.dart';
import 'package:vpn_mastery/widgets/app_page_route.dart';

class DesktopNavDispatch {
  static bool Function()? back;
  static bool Function()? forward;

  /// Set by the shell so the title bar and status bar can open the palette.
  static void Function()? palette;

  static bool goBack() => back?.call() ?? false;
  static bool goForward() => forward?.call() ?? false;
  static void openPalette() => palette?.call();
}

class DesktopNavScope extends InheritedWidget {
  const DesktopNavScope({
    super.key,
    required this.goBack,
    required this.goForward,
    required this.contentNavigator,
    required super.child,
  });

  final bool Function() goBack;
  final bool Function() goForward;
  final NavigatorState? Function() contentNavigator;

  static DesktopNavScope? maybeOf(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<DesktopNavScope>();
  }

  static Future<T?>? openPage<T>(BuildContext context, Widget page) {
    return maybeOf(context)?.contentNavigator()?.push<T>(
      AppPageRoute(builder: (_) => page),
    );
  }

  @override
  bool updateShouldNotify(DesktopNavScope oldWidget) =>
      goBack != oldWidget.goBack ||
      goForward != oldWidget.goForward ||
      contentNavigator != oldWidget.contentNavigator;
}
