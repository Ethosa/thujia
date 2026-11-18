import 'package:flutter/material.dart';
import 'package:vpn_mastery/features/dashboard/dashboard_page.dart';
import 'package:vpn_mastery/features/desktop/desktop_home.dart';
import 'package:vpn_mastery/features/desktop/desktop_log_pane.dart';
import 'package:vpn_mastery/features/desktop/desktop_nav.dart';
import 'package:vpn_mastery/features/desktop/desktop_sidebar.dart';
import 'package:vpn_mastery/features/desktop/desktop_status_bar.dart';
import 'package:vpn_mastery/features/desktop/desktop_title_bar.dart';
import 'package:vpn_mastery/features/settings/settings_page.dart';
import 'package:vpn_mastery/l10n/app_strings.dart';
import 'package:vpn_mastery/features/subscriptions/subscriptions_page.dart';
import 'package:vpn_mastery/platform/host.dart';
import 'package:vpn_mastery/services/app_state.dart';
import 'package:vpn_mastery/widgets/app_page_route.dart';
import 'package:vpn_mastery/widgets/desktop_metrics.dart';

class DesktopShell extends StatefulWidget {
  const DesktopShell({super.key});

  @override
  State<DesktopShell> createState() => _DesktopShellState();
}

class _DesktopShellState extends State<DesktopShell> {
  var _index = 0;
  final _history = <int>[0];
  var _historyPos = 0;
  var _navKey = GlobalKey<NavigatorState>();

  @override
  void initState() {
    super.initState();
    DesktopNavDispatch.back = _goBack;
    DesktopNavDispatch.forward = _goForward;
  }

  @override
  void dispose() {
    DesktopNavDispatch.back = null;
    DesktopNavDispatch.forward = null;
    super.dispose();
  }

  Widget _rootFor(int index) {
    return switch (index) {
      1 => const DashboardPage(),
      2 => const SubscriptionsPage(),
      3 => const SettingsPage(),
      _ => const DesktopHomePage(),
    };
  }

  void _selectRail(int i) {
    if (i == _index) {
      _navKey.currentState?.popUntil((r) => r.isFirst);
      return;
    }
    _history.removeRange(_historyPos + 1, _history.length);
    _history.add(i);
    if (_history.length > 32) {
      _history.removeAt(0);
    }
    _historyPos = _history.length - 1;
    _navKey = GlobalKey<NavigatorState>();
    setState(() => _index = i);
  }

  bool _goBackRail() {
    if (_historyPos > 0) {
      _navKey = GlobalKey<NavigatorState>();
      setState(() {
        _historyPos--;
        _index = _history[_historyPos];
      });
      return true;
    }
    return false;
  }

  bool _goForward() {
    if (_historyPos < _history.length - 1) {
      _navKey = GlobalKey<NavigatorState>();
      setState(() {
        _historyPos++;
        _index = _history[_historyPos];
      });
      return true;
    }
    return false;
  }

  bool _goBack() {
    final nav = _navKey.currentState;
    if (nav != null && nav.canPop()) {
      nav.pop();
      return true;
    }
    return _goBackRail();
  }

  NavigatorState? _contentNav() => _navKey.currentState;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return DesktopNavScope(
      goBack: _goBack,
      goForward: _goForward,
      contentNavigator: _contentNav,
      child: Scaffold(
        backgroundColor: scheme.surfaceContainerLow,
        body: Column(
          children: [
            if (isWindowsHost) const DesktopTitleBar(),
            Expanded(
              child: _DesktopUiHost(
                child: Column(
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          _DesktopSidebarHost(
                            index: _index,
                            onSelect: _selectRail,
                          ),
                          Expanded(
                            child: ColoredBox(
                              color: scheme.surface,
                              child: Column(
                                children: [
                                  Expanded(
                                    child: RepaintBoundary(
                                      child: KeyedSubtree(
                                        key: ValueKey(_index),
                                        child: Navigator(
                                          key: _navKey,
                                          onGenerateRoute: (_) {
                                            return AppPageRoute<void>(
                                              builder: (_) => _rootFor(_index),
                                            );
                                          },
                                        ),
                                      ),
                                    ),
                                  ),
                                  if (_index == 0) const DesktopLogPane(),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const DesktopStatusBar(),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DesktopUiHost extends StatelessWidget {
  const _DesktopUiHost({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return ValueListenableBuilder<int>(
      valueListenable: AppStateScope.read(context).uiScaleListenable,
      builder: (context, percent, child) {
        final scale = percent / 100.0;
        final density = desktopVisualDensity(percent);
        final btnH = 36.0 * scale;
        final desktopTheme = theme.copyWith(
          visualDensity: density,
          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
          iconTheme: theme.iconTheme.copyWith(size: 24 * scale),
          listTileTheme: theme.listTileTheme.copyWith(
            dense: true,
            minVerticalPadding: percent >= 150 ? 8 : 4,
            contentPadding: EdgeInsets.symmetric(
              horizontal: percent >= 150 ? 16 : 14,
            ),
          ),
          chipTheme: theme.chipTheme.copyWith(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 0),
            labelPadding: const EdgeInsets.symmetric(horizontal: 4),
          ),
          switchTheme: theme.switchTheme.copyWith(
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          scrollbarTheme: ScrollbarThemeData(
            thickness: const WidgetStatePropertyAll(8),
            radius: const Radius.circular(8),
            thumbColor: WidgetStatePropertyAll(
              scheme.outline.withValues(alpha: 0.45),
            ),
          ),
          filledButtonTheme: FilledButtonThemeData(
            style: FilledButton.styleFrom(
              minimumSize: Size(0, btnH),
              visualDensity: density,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
          ),
          outlinedButtonTheme: OutlinedButtonThemeData(
            style: OutlinedButton.styleFrom(
              minimumSize: Size(0, btnH),
              visualDensity: density,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
          ),
          textButtonTheme: TextButtonThemeData(
            style: TextButton.styleFrom(
              minimumSize: Size(0, btnH),
              visualDensity: density,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
          ),
          cardTheme: theme.cardTheme.copyWith(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: theme.cardTheme.shape is RoundedRectangleBorder
                  ? (theme.cardTheme.shape as RoundedRectangleBorder).side
                  : BorderSide.none,
            ),
          ),
        );
        return MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(
              MediaQuery.textScalerOf(context).scale(1.0) * scale,
            ),
          ),
          child: IconTheme(
            data: IconTheme.of(context).copyWith(size: 24 * scale),
            child: Theme(data: desktopTheme, child: child!),
          ),
        );
      },
      child: child,
    );
  }
}

class _DesktopSidebarHost extends StatefulWidget {
  const _DesktopSidebarHost({required this.index, required this.onSelect});

  final int index;
  final ValueChanged<int> onSelect;

  @override
  State<_DesktopSidebarHost> createState() => _DesktopSidebarHostState();
}

class _DesktopSidebarHostState extends State<_DesktopSidebarHost> {
  AppState? _state;
  var _smart = false;
  var _locale = AppLocale.ru;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final next = AppStateScope.read(context);
    if (!identical(_state, next)) {
      _state?.removeListener(_onState);
      _state = next;
      _smart = next.smartConnect;
      _locale = next.locale;
      _state!.addListener(_onState);
    }
  }

  void _onState() {
    final s = _state;
    if (s == null) return;
    if (s.smartConnect == _smart && s.locale == _locale) return;
    setState(() {
      _smart = s.smartConnect;
      _locale = s.locale;
    });
  }

  @override
  void dispose() {
    _state?.removeListener(_onState);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = _state ?? AppStateScope.read(context);
    final t = state.t;
    return DesktopSidebar(
      index: widget.index,
      onSelect: widget.onSelect,
      servers: state.smartConnect ? t.smartConnectNav : t.navServers,
      dashboard: t.navDashboard,
      subscriptions: t.subscriptions,
      settings: t.settings,
    );
  }
}
