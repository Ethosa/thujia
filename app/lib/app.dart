import 'package:dynamic_color/dynamic_color.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:vpn_mastery/features/desktop/desktop_nav.dart';
import 'package:vpn_mastery/features/desktop/desktop_shell.dart';
import 'package:vpn_mastery/features/home/home_page.dart';
import 'package:vpn_mastery/platform/host.dart';
import 'package:vpn_mastery/platform/pending_action_binder.dart';
import 'package:vpn_mastery/platform/windows_host.dart';
import 'package:vpn_mastery/services/app_state.dart';
import 'package:vpn_mastery/theme/app_palette.dart';
import 'package:vpn_mastery/theme/app_theme.dart';
import 'package:vpn_mastery/theme/theme_reveal.dart';
import 'package:vpn_mastery/widgets/app_lock_gate.dart';

class VpnMasteryApp extends StatefulWidget {
  const VpnMasteryApp({super.key, required this.state});

  final AppState state;

  @override
  State<VpnMasteryApp> createState() => _VpnMasteryAppState();
}

class _VpnMasteryAppState extends State<VpnMasteryApp> {
  final _navKey = GlobalKey<NavigatorState>();
  late AppThemeMode _themeMode;
  late AppPalette _palette;
  late bool _outlines;

  @override
  void initState() {
    super.initState();
    _syncFlags();
    widget.state.addListener(_onState);
  }

  @override
  void didUpdateWidget(VpnMasteryApp oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.state != widget.state) {
      oldWidget.state.removeListener(_onState);
      widget.state.addListener(_onState);
      _syncFlags();
    }
  }

  @override
  void dispose() {
    widget.state.removeListener(_onState);
    super.dispose();
  }

  void _onState() {
    final s = widget.state;
    if (s.appThemeMode == _themeMode &&
        s.appPalette == _palette &&
        s.showOutlines == _outlines) {
      return;
    }
    setState(_syncFlags);
  }

  void _syncFlags() {
    final s = widget.state;
    _themeMode = s.appThemeMode;
    _palette = s.appPalette;
    _outlines = s.showOutlines;
  }

  Widget _app({ColorScheme? lightDynamic, ColorScheme? darkDynamic}) {
    final useDynamic = _palette == AppPalette.system && !isDesktopHost;
    final light = AppTheme.light(
      _palette,
      showOutlines: _outlines,
      dynamicScheme: useDynamic ? lightDynamic : null,
    );
    final dark = AppTheme.dark(
      _palette,
      showOutlines: _outlines,
      dynamicScheme: useDynamic ? darkDynamic : null,
    );
    return MaterialApp(
      navigatorKey: _navKey,
      title: widget.state.t.appName,
      debugShowCheckedModeBanner: false,
      theme: light,
      darkTheme: dark,
      themeMode: _themeMode.material,
      themeAnimationDuration: Duration.zero,
      builder: (context, child) {
        Widget wrapped = ThemeReveal(child: child ?? const SizedBox.shrink());
        if (isDesktopHost) {
          wrapped = CallbackShortcuts(
            bindings: {
              const SingleActivator(LogicalKeyboardKey.arrowLeft, alt: true):
                  DesktopNavDispatch.goBack,
              const SingleActivator(LogicalKeyboardKey.arrowRight, alt: true):
                  DesktopNavDispatch.goForward,
            },
            child: Focus(
              autofocus: true,
              child: Listener(
                behavior: HitTestBehavior.translucent,
                onPointerDown: (e) {
                  if (e.buttons & kBackMouseButton != 0) {
                    DesktopNavDispatch.goBack();
                  } else if (e.buttons & kForwardMouseButton != 0) {
                    DesktopNavDispatch.goForward();
                  }
                },
                child: wrapped,
              ),
            ),
          );
        }
        return PendingActionBinder(
          navigatorKey: _navKey,
          child: WindowsShellBinder(child: AppLockGate(child: wrapped)),
        );
      },
      home: isDesktopHost ? const DesktopShell() : const HomePage(),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AppStateScope(
      notifier: widget.state,
      child: DynamicColorBuilder(
        builder: (lightDynamic, darkDynamic) =>
            _app(lightDynamic: lightDynamic, darkDynamic: darkDynamic),
      ),
    );
  }
}
