import 'package:flutter/material.dart';
import 'package:vpn_mastery/features/subscriptions/first_run_import.dart';
import 'package:vpn_mastery/features/subscriptions/share_subscription_sheet.dart';
import 'package:vpn_mastery/l10n/app_strings.dart';
import 'package:vpn_mastery/models/profile.dart';
import 'package:vpn_mastery/models/subscription.dart';
import 'package:vpn_mastery/services/app_state.dart';
import 'package:vpn_mastery/services/ping_service.dart';
import 'package:vpn_mastery/services/protocol_filter.dart';
import 'package:vpn_mastery/services/speed_probe.dart';
import 'package:vpn_mastery/theme/app_theme.dart';
import 'package:vpn_mastery/theme/status_colors.dart';
import 'package:vpn_mastery/utils/display_labels.dart';
import 'package:vpn_mastery/widgets/country_flag_icon.dart';
import 'package:vpn_mastery/widgets/desktop_metrics.dart';
import 'package:vpn_mastery/widgets/desktop_scroll.dart';
import 'package:vpn_mastery/widgets/desktop_table_cols.dart';
import 'package:vpn_mastery/widgets/empty_state.dart';
import 'package:vpn_mastery/widgets/node_actions.dart';
import 'package:vpn_mastery/widgets/ping_progress_banner.dart';
import 'package:vpn_mastery/widgets/sensitive_blur.dart';
import 'package:vpn_mastery/widgets/smart_connect_board.dart';
import 'package:vpn_mastery/widgets/ui_feedback.dart';

const _kMenuAnim = AnimationStyle(
  duration: Duration(milliseconds: 70),
  reverseDuration: Duration(milliseconds: 50),
  curve: Curves.easeOut,
);

class DesktopHomePage extends StatefulWidget {
  const DesktopHomePage({super.key});

  @override
  State<DesktopHomePage> createState() => _DesktopHomePageState();
}

class _DesktopHomePageState extends State<DesktopHomePage> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  List<Profile> _visible(AppState state, Subscription sub) {
    final base = state.paneProfiles(sub);
    final q = _search.text.trim().toLowerCase();
    if (q.isEmpty) return base;
    return base.where((p) {
      final name = DisplayLabels.node(p, unnamed: state.t.unnamedServer);
      return name.toLowerCase().contains(q) ||
          p.server.toLowerCase().contains(q) ||
          '${p.serverPort}'.contains(q) ||
          p.protocol.label.toLowerCase().contains(q) ||
          DisplayLabels.tableTransport(p).contains(q);
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    if (!state.ready) {
      return const Center(child: CircularProgressIndicator());
    }
    if (state.subscriptions.isEmpty) {
      return const FirstRunImport();
    }
    final sub = state.activeSubscription ?? state.subscriptions.first;
    final rows = _visible(state, sub);
    if (state.smartConnect) {
      final showList = state.smartConnectShowList;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _SmartToolbar(state: state, subscription: sub),
          PingProgressBanner(
            state: state,
            dense: true,
            margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          ),
          if (state.profiles.isEmpty)
            Expanded(
              child: SmartConnectBoard(
                desktop: true,
                onToggle: () => state.toggleConnection(),
              ),
            )
          else if (!showList)
            Expanded(
              child: SmartConnectBoard(
                desktop: true,
                onToggle: () => state.toggleConnection(),
              ),
            )
          else ...[
            SmartConnectBoard(
              desktop: true,
              fill: false,
              onToggle: () => state.toggleConnection(),
            ),
            Expanded(
              child: _ServerTable(state: state, subscription: sub, rows: rows),
            ),
          ],
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Toolbar(
          state: state,
          subscription: sub,
          shown: rows.length,
          search: _search,
          onSearch: () => setState(() {}),
        ),
        PingProgressBanner(
          state: state,
          dense: true,
          margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        ),
        _FilterMenus(state: state),
        Expanded(
          child: _ServerTable(state: state, subscription: sub, rows: rows),
        ),
      ],
    );
  }
}

class _SmartToolbar extends StatelessWidget {
  const _SmartToolbar({required this.state, required this.subscription});

  final AppState state;
  final Subscription subscription;

  @override
  Widget build(BuildContext context) {
    final t = state.t;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final name = DisplayLabels.subscription(subscription.name, t);

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      child: SizedBox(
        height: 28,
        child: Row(
          children: [
            if (state.subscriptions.length == 1)
              Text(
                name,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                  height: 1,
                  leadingDistribution: TextLeadingDistribution.even,
                ),
              )
            else
              PopupMenuButton<String>(
                tooltip: t.subscriptions,
                padding: EdgeInsets.zero,
                offset: const Offset(0, 36),
                popUpAnimationStyle: _kMenuAnim,
                onSelected: state.switchSubscription,
                itemBuilder: (context) => [
                  for (final s in state.subscriptions)
                    PopupMenuItem(
                      value: s.id,
                      child: Row(
                        children: [
                          SizedBox(
                            width: 22,
                            child: s.id == subscription.id
                                ? Icon(
                                    Icons.check_rounded,
                                    size: 18,
                                    color: scheme.primary,
                                  )
                                : null,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              DisplayLabels.subscription(s.name, t),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
                child: _MenuChip(
                  icon: Icons.folder_outlined,
                  label: name,
                  chevron: true,
                ),
              ),
            const Spacer(),
            IconButton(
              tooltip: t.shareSubscription,
              visualDensity: VisualDensity.compact,
              onPressed: () =>
                  showShareSubscriptionSheet(context, subscription),
              icon: const Icon(Icons.qr_code_2_rounded, size: 16),
            ),
          ],
        ),
      ),
    );
  }
}

class _Toolbar extends StatelessWidget {
  const _Toolbar({
    required this.state,
    required this.subscription,
    required this.shown,
    required this.search,
    required this.onSearch,
  });

  final AppState state;
  final Subscription subscription;
  final int shown;
  final TextEditingController search;
  final VoidCallback onSearch;

  @override
  Widget build(BuildContext context) {
    final t = state.t;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final name = DisplayLabels.subscription(subscription.name, t);

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      child: SizedBox(
        height: 28,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            if (state.subscriptions.length == 1)
              Text(
                name,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                  height: 1,
                  leadingDistribution: TextLeadingDistribution.even,
                ),
              )
            else
              PopupMenuButton<String>(
                tooltip: t.subscriptions,
                padding: EdgeInsets.zero,
                offset: const Offset(0, 36),
                popUpAnimationStyle: _kMenuAnim,
                onSelected: state.switchSubscription,
                itemBuilder: (context) => [
                  for (final s in state.subscriptions)
                    PopupMenuItem(
                      value: s.id,
                      child: Row(
                        children: [
                          SizedBox(
                            width: 22,
                            child: s.id == subscription.id
                                ? Icon(
                                    Icons.check_rounded,
                                    size: 18,
                                    color: scheme.primary,
                                  )
                                : null,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              DisplayLabels.subscription(s.name, t),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
                child: _MenuChip(
                  icon: Icons.folder_outlined,
                  label: name,
                  chevron: true,
                ),
              ),
            const SizedBox(width: 10),
            Text(
              t.nodesHeader(shown).toUpperCase(),
              style: AppType.mono(
                size: 9.5,
                weight: FontWeight.w700,
                color: scheme.onSurfaceVariant,
                letterSpacing: 0.9,
              ),
            ),
            const Spacer(),
            if (state.hasActiveFilters)
              TextButton(
                onPressed: state.clearFilters,
                child: Text(t.clearFilters),
              ),
            SizedBox(
              width: 216,
              height: 28,
              child: TextField(
                controller: search,
                onChanged: (_) => onSearch(),
                style: theme.textTheme.bodySmall?.copyWith(
                  height: 1,
                  leadingDistribution: TextLeadingDistribution.even,
                ),
                textAlignVertical: TextAlignVertical.center,
                decoration: InputDecoration(
                  isDense: true,
                  hintText: t.searchServers,
                  prefixIcon: const Icon(Icons.search_rounded, size: 18),
                  prefixIconConstraints: const BoxConstraints(
                    minWidth: 30,
                    minHeight: 26,
                  ),
                  suffixIcon: search.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: t.clearFilters,
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(Icons.close_rounded, size: 16),
                          onPressed: () {
                            search.clear();
                            onSearch();
                          },
                        ),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                ),
              ),
            ),
            IconButton(
              tooltip: state.hidePersonalInfo
                  ? t.showAddresses
                  : t.hideAddresses,
              visualDensity: VisualDensity.compact,
              isSelected: state.hidePersonalInfo,
              onPressed: () =>
                  state.setHidePersonalInfo(!state.hidePersonalInfo),
              icon: const Icon(Icons.blur_off_rounded, size: 16),
              selectedIcon: const Icon(Icons.blur_on_rounded, size: 16),
            ),
            IconButton(
              tooltip: t.shareSubscription,
              visualDensity: VisualDensity.compact,
              onPressed: () =>
                  showShareSubscriptionSheet(context, subscription),
              icon: const Icon(Icons.qr_code_2_rounded, size: 16),
            ),
          ],
        ),
      ),
    );
  }
}

class _FilterMenus extends StatelessWidget {
  const _FilterMenus({required this.state});

  final AppState state;

  @override
  Widget build(BuildContext context) {
    final t = state.t;
    final countries = state.availableCountries;
    final protocols = state.availableProtocols;
    final countryLabel = state.countryFilter == null
        ? t.allCountries
        : state.countryLabel(state.countryFilter!);
    final protocolLabel = state.protocolFilterSummary(t);
    final latencyLabel = switch (state.latencyFilter) {
      LatencyFilter.all => t.latencyAll,
      LatencyFilter.lt100 => t.latencyLt100,
      LatencyFilter.lt200 => t.latencyLt200,
      LatencyFilter.lt300 => t.latencyLt300,
      LatencyFilter.alive => t.latencyAlive,
      LatencyFilter.dead => t.latencyDead,
    };

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (countries.isNotEmpty)
            PopupMenuButton<String>(
              tooltip: t.filterCountry,
              padding: EdgeInsets.zero,
              offset: const Offset(0, 36),
              popUpAnimationStyle: _kMenuAnim,
              onSelected: (v) => state.setCountryFilter(v.isEmpty ? null : v),
              itemBuilder: (context) => [
                PopupMenuItem(value: '', child: Text(t.allCountries)),
                const PopupMenuDivider(),
                for (final code in countries)
                  PopupMenuItem(
                    value: code,
                    child: Row(
                      children: [
                        CountryFlagIcon(iso: code, size: 16, radius: 3),
                        const SizedBox(width: 8),
                        Text(state.countryLabel(code)),
                      ],
                    ),
                  ),
              ],
              child: _MenuChip(
                icon: Icons.public_rounded,
                label: countryLabel,
                active: state.countryFilter != null,
                leading: state.countryFilter == null
                    ? null
                    : CountryFlagIcon(
                        iso: state.countryFilter!,
                        size: 14,
                        radius: 3,
                      ),
              ),
            ),
          if (countries.isNotEmpty) const SizedBox(width: 8),
          if (protocols.isNotEmpty)
            PopupMenuButton<Object>(
              tooltip: t.protocol,
              padding: EdgeInsets.zero,
              offset: const Offset(0, 36),
              popUpAnimationStyle: _kMenuAnim,
              onSelected: (v) {
                if (v is ProtocolFilterMode) {
                  state.setProtocolFilterMode(v);
                  return;
                }
                if (v is ProxyProtocol) {
                  state.toggleProtocolInFilter(v);
                }
              },
              itemBuilder: (context) => [
                CheckedPopupMenuItem(
                  value: ProtocolFilterMode.any,
                  checked: state.protocolFilterMode == ProtocolFilterMode.any,
                  child: Text(t.protocolFilterAny),
                ),
                CheckedPopupMenuItem(
                  value: ProtocolFilterMode.only,
                  checked: state.protocolFilterMode == ProtocolFilterMode.only,
                  child: Text(t.protocolFilterOnly),
                ),
                CheckedPopupMenuItem(
                  value: ProtocolFilterMode.except,
                  checked:
                      state.protocolFilterMode == ProtocolFilterMode.except,
                  child: Text(t.protocolFilterExcept),
                ),
                const PopupMenuDivider(),
                for (final p in protocols)
                  CheckedPopupMenuItem(
                    value: p,
                    checked:
                        state.protocolFilterMode != ProtocolFilterMode.any &&
                        state.protocolSelection.contains(p),
                    child: Text(
                      p.isExperimental
                          ? '${p.label} · ${t.experimentalBadge}'
                          : p.label,
                    ),
                  ),
              ],
              child: _MenuChip(
                icon: Icons.hub_outlined,
                label: protocolLabel,
                active: state.protocolFilterMode != ProtocolFilterMode.any,
              ),
            ),
          if (protocols.isNotEmpty) const SizedBox(width: 8),
          PopupMenuButton<LatencyFilter>(
            tooltip: t.latency,
            padding: EdgeInsets.zero,
            offset: const Offset(0, 36),
            popUpAnimationStyle: _kMenuAnim,
            onSelected: state.setLatencyFilter,
            itemBuilder: (context) => [
              for (final f in LatencyFilter.values)
                PopupMenuItem(
                  value: f,
                  child: Text(switch (f) {
                    LatencyFilter.all => t.latencyAll,
                    LatencyFilter.lt100 => t.latencyLt100,
                    LatencyFilter.lt200 => t.latencyLt200,
                    LatencyFilter.lt300 => t.latencyLt300,
                    LatencyFilter.alive => t.latencyAlive,
                    LatencyFilter.dead => t.latencyDead,
                  }),
                ),
            ],
            child: _MenuChip(
              icon: Icons.speed_rounded,
              label: latencyLabel,
              active: state.latencyFilter != LatencyFilter.all,
            ),
          ),
        ],
      ),
    );
  }
}

class _MenuChip extends StatelessWidget {
  const _MenuChip({
    required this.label,
    this.icon,
    this.leading,
    this.active = false,
    this.chevron = true,
  });

  final String label;
  final IconData? icon;
  final Widget? leading;
  final bool active;
  final bool chevron;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fg = active ? scheme.primary : scheme.onSurface;
    final dense = MediaQuery.textScalerOf(context).scale(1.0) < 1.4;
    return SizedBox(
      height: dense ? 28 : 34,
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: dense ? 8 : 10),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: active
              ? scheme.primary.withValues(alpha: 0.14)
              : scheme.surfaceContainerHighest.withValues(alpha: 0.7),
          borderRadius: BorderRadius.circular(AppTheme.buttonRadius),
          border: Border.all(
            color: active
                ? scheme.primary.withValues(alpha: 0.45)
                : scheme.outlineVariant,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            if (leading != null) ...[
              leading!,
              const SizedBox(width: 6),
            ] else if (icon != null) ...[
              Icon(icon, size: 16, color: fg),
              const SizedBox(width: 6),
            ],
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 220),
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelLarge?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: fg,
                  height: 1,
                  leadingDistribution: TextLeadingDistribution.even,
                ),
              ),
            ),
            if (chevron) ...[
              const SizedBox(width: 2),
              Icon(Icons.expand_more_rounded, size: 16, color: fg),
            ],
          ],
        ),
      ),
    );
  }
}

class _ServerTable extends StatefulWidget {
  const _ServerTable({
    required this.state,
    required this.subscription,
    required this.rows,
  });

  final AppState state;
  final Subscription subscription;
  final List<Profile> rows;

  @override
  State<_ServerTable> createState() => _ServerTableState();
}

class _ServerTableState extends State<_ServerTable> {
  final _widths = <String, double>{};
  final _scroll = ScrollController();
  var _ids = <String>['name', 'ping'];
  var _dragging = false;
  double? _fittedTo;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  bool _sameIds(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  void _applyLayout(double tableWidth) {
    if (!tableWidth.isFinite || tableWidth < 8) return;
    final state = widget.state;
    final ids = desktopColIds(
      simple: state.simpleServerList,
      showSpeed: state.showServerSpeedColumn,
    );
    final available = desktopColsAvailable(tableWidth, ids.length);
    final idsChanged = !_sameIds(ids, _ids);
    if (_widths.isEmpty || idsChanged) {
      _ids = ids;
      _widths
        ..clear()
        ..addAll(desktopColsInit(ids, state.desktopTableCols, available));
      _fittedTo = available;
      return;
    }
    _ids = ids;
    if (_dragging) return;
    if (_fittedTo != null && (available - _fittedTo!).abs() < 1) return;
    desktopColsApplyFit(_widths, ids, available);
    _fittedTo = available;
  }

  void _onDrag(String left, String right, double dx) {
    setState(() {
      _dragging = true;
      desktopColsResize(_widths, left, right, dx);
    });
  }

  void _onDragEnd() {
    _dragging = false;
    AppStateScope.read(context).setDesktopTableCols({
      for (final e in _widths.entries) e.key: e.value.round(),
    });
  }

  void _reset() {
    final available = _fittedTo;
    if (available == null) return;
    setState(() {
      _widths
        ..clear()
        ..addAll(desktopColsInit(_ids, const {}, available));
    });
    AppStateScope.read(context).setDesktopTableCols({
      for (final e in _widths.entries) e.key: e.value.round(),
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final t = state.t;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final source = widget.subscription.id == state.activeSubscriptionId
        ? state.profiles
        : widget.subscription.profiles;
    final rows = widget.rows;

    Widget body;
    if (source.isEmpty) {
      body = AppEmptyState(
        key: const ValueKey('empty-source'),
        icon: Icons.cloud_download_outlined,
        message: t.noNodesEmpty,
      );
    } else if (rows.isEmpty) {
      body = AppEmptyState(
        key: const ValueKey('empty-filter'),
        icon: Icons.filter_alt_off_rounded,
        message: t.noMatchingServers,
        action: state.hasActiveFilters
            ? FilledButton.tonal(
                onPressed: state.clearFilters,
                child: Text(t.clearFilters),
              )
            : null,
      );
    } else {
      final canConnect = <String, bool>{
        for (final p in rows) p.id: state.canConnectProfile(p),
      };
      body = LayoutBuilder(
        builder: (context, constraints) {
          _applyLayout(constraints.maxWidth);
          return Column(
            children: [
              _HeaderRow(
                t: t,
                theme: theme,
                ids: _ids,
                widths: _widths,
                pingIsTcp: state.pingMethod == PingMethod.tcp,
                onDrag: _onDrag,
                onDragEnd: _onDragEnd,
                onReset: _reset,
              ),
              Expanded(
                child: AppListViewBuilder(
                  controller: _scroll,
                  padding: EdgeInsets.zero,
                  itemCount: rows.length,
                  itemExtent: 30 * desktopUiScaleOf(context),
                  itemBuilder: (_, i) {
                    final p = rows[i];
                    return _DataRow(
                      key: ValueKey(p.id),
                      state: state,
                      profile: p,
                      index: i + 1,
                      selected: p.id == state.selectedProfileId,
                      blocked: !(canConnect[p.id] ?? true),
                      odd: i.isOdd,
                      ids: _ids,
                      widths: _widths,
                    );
                  },
                ),
              ),
            ],
          );
        },
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: scheme.surface,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: _tableFrame(scheme), width: 1),
        ),
        child: ClipRRect(borderRadius: BorderRadius.circular(10), child: body),
      ),
    );
  }
}

class _HeaderRow extends StatelessWidget {
  const _HeaderRow({
    required this.t,
    required this.theme,
    required this.ids,
    required this.widths,
    required this.pingIsTcp,
    required this.onDrag,
    required this.onDragEnd,
    required this.onReset,
  });

  final AppStrings t;
  final ThemeData theme;
  final List<String> ids;
  final Map<String, double> widths;
  final bool pingIsTcp;
  final void Function(String left, String right, double dx) onDrag;
  final VoidCallback onDragEnd;
  final VoidCallback onReset;

  String _label(String id) => switch (id) {
    'index' => t.colIndex,
    'name' => t.colRemarks,
    'type' => t.colType,
    'address' => t.colAddress,
    'port' => t.colPort,
    'ping' => pingIsTcp ? t.colDelayTcp : t.colDelay,
    'speed' => t.colSpeed,
    _ => id,
  };

  Alignment _align(String id) => switch (id) {
    'index' || 'port' || 'ping' || 'speed' => Alignment.centerRight,
    _ => Alignment.centerLeft,
  };

  @override
  Widget build(BuildContext context) {
    final scheme = theme.colorScheme;
    final rule = _tableRule(scheme);
    final style = AppType.mono(
      size: 9.5,
      weight: FontWeight.w700,
      color: scheme.onSurfaceVariant,
      letterSpacing: 0.9,
    );
    final children = <Widget>[];
    for (var i = 0; i < ids.length; i++) {
      final last = i == ids.length - 1;
      children.add(
        _TableCell(
          width: widths[ids[i]],
          last: last,
          alignment: _align(ids[i]),
          child: Text(_label(ids[i]).toUpperCase(), style: style),
        ),
      );
      if (!last) {
        children.add(
          _ColHandle(
            tooltip: t.colResize,
            resetHint: t.colResizeReset,
            onDrag: (dx) => onDrag(ids[i], ids[i + 1], dx),
            onDragEnd: onDragEnd,
            onReset: onReset,
          ),
        );
      }
    }
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        border: Border(bottom: BorderSide(color: rule)),
      ),
      child: SizedBox(
        height: 24,
        width: double.infinity,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
    );
  }
}

class _ColHandle extends StatefulWidget {
  const _ColHandle({
    required this.tooltip,
    required this.resetHint,
    required this.onDrag,
    required this.onDragEnd,
    required this.onReset,
  });

  final String tooltip;
  final String resetHint;
  final ValueChanged<double> onDrag;
  final VoidCallback onDragEnd;
  final VoidCallback onReset;

  @override
  State<_ColHandle> createState() => _ColHandleState();
}

class _ColHandleState extends State<_ColHandle> {
  var _over = false;
  var _drag = false;

  @override
  Widget build(BuildContext context) {
    final active = _over || _drag;
    return Tooltip(
      message: '${widget.tooltip}\n${widget.resetHint}',
      waitDuration: const Duration(milliseconds: 700),
      child: MouseRegion(
        cursor: SystemMouseCursors.resizeColumn,
        onEnter: (_) => setState(() => _over = true),
        onExit: (_) => setState(() => _over = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragStart: (_) => setState(() => _drag = true),
          onHorizontalDragUpdate: (d) => widget.onDrag(d.delta.dx),
          onHorizontalDragEnd: (_) {
            setState(() => _drag = false);
            widget.onDragEnd();
          },
          onDoubleTap: widget.onReset,
          child: _TableVLine(emphasized: active),
        ),
      ),
    );
  }
}

class _TableCell extends StatelessWidget {
  const _TableCell({
    required this.width,
    required this.last,
    required this.child,
    this.alignment = Alignment.centerLeft,
  });

  final double? width;
  final bool last;
  final Alignment alignment;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final body = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Align(alignment: alignment, child: child),
    );
    if (last) return Expanded(child: body);
    return SizedBox(width: width, child: body);
  }
}

class _TableVLine extends StatelessWidget {
  const _TableVLine({this.emphasized = false});

  final bool emphasized;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = emphasized ? scheme.primary : _tableRule(scheme);
    return SizedBox(
      width: kDesktopColHandle,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: emphasized ? 4 : 4.5),
        child: ColoredBox(color: color),
      ),
    );
  }
}

class _DataRow extends StatelessWidget {
  const _DataRow({
    super.key,
    required this.state,
    required this.profile,
    required this.index,
    required this.selected,
    required this.blocked,
    required this.odd,
    required this.ids,
    required this.widths,
  });

  final AppState state;
  final Profile profile;
  final int index;
  final bool selected;
  final bool blocked;
  final bool odd;
  final List<String> ids;
  final Map<String, double> widths;

  Future<void> _connect(BuildContext context) async {
    state.selectProfile(profile.id);
    if (state.vpnStatus == VpnUiStatus.connecting) return;
    if (state.vpnStatus == VpnUiStatus.connected) return;
    if (!state.canConnectProfile(profile)) return;
    await state.toggleConnection();
    if (state.lastError == state.t.mtprotoOpenedTelegram && context.mounted) {
      showAppSnack(context, state.lastError!);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = state.t;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final ping = state.displayPing(profile.id);
    final pending = state.pingPendingIds.contains(profile.id);
    final pingText = ping != null
        ? t.ms(ping)
        : pending
            ? '…'
            : state.isPingStale(profile.id)
                ? (t.isRu ? 'Устар.' : 'Stale')
                : t.timeout;
    final speed = state.showServerSpeedColumn ? state.speeds[profile.id] : null;
    final speedText = !state.showServerSpeedColumn
        ? null
        : speed == null
        ? (pending ? '…' : '—')
        : '${formatMbps(speed)} ${t.speedUnit}';
    final hide = state.hidePersonalInfo;
    final title = DisplayLabels.node(profile, unnamed: t.unnamedServer);
    final blurTitle =
        hide && DisplayLabels.isAddressLabel(title, server: profile.server);
    final muted = scheme.onSurfaceVariant;
    final rule = _tableRule(scheme);
    final bg = selected
        ? scheme.primary.withValues(alpha: 0.16)
        : odd
        ? scheme.surfaceContainerLow
        : scheme.surface;

    return RepaintBoundary(
      child: Material(
        color: bg,
        child: InkWell(
          hoverColor: scheme.onSurface.withValues(alpha: 0.06),
          onTap: () => state.selectProfile(profile.id),
          onDoubleTap: () => _connect(context),
          onSecondaryTap: () =>
              showNodeActions(context, state: state, profile: profile),
          child: DecoratedBox(
            decoration: BoxDecoration(
              border: Border(
                left: BorderSide(
                  width: 2,
                  color: selected ? scheme.primary : Colors.transparent,
                ),
                bottom: BorderSide(color: rule),
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < ids.length; i++) ...[
                  _TableCell(
                    width: widths[ids[i]],
                    last: i == ids.length - 1,
                    alignment: switch (ids[i]) {
                      'index' ||
                      'port' ||
                      'ping' ||
                      'speed' => Alignment.centerRight,
                      _ => Alignment.centerLeft,
                    },
                    child: _cell(
                      ids[i],
                      theme: theme,
                      scheme: scheme,
                      muted: muted,
                      hide: hide,
                      blurTitle: blurTitle,
                      title: title,
                      pingText: pingText,
                      ping: ping,
                      speedText: speedText,
                      speed: speed,
                    ),
                  ),
                  if (i < ids.length - 1) const _TableVLine(),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _cell(
    String id, {
    required ThemeData theme,
    required ColorScheme scheme,
    required Color muted,
    required bool hide,
    required bool blurTitle,
    required String title,
    required String pingText,
    required int? ping,
    required String? speedText,
    required double? speed,
  }) {
    switch (id) {
      case 'index':
        return Text(
          '$index',
          maxLines: 1,
          style: AppType.mono(size: 10, color: muted),
        );
      case 'name':
        return Row(
          children: [
            CountryFlagIcon(iso: profile.countryCode, size: 14, radius: 3),
            const SizedBox(width: 6),
            Expanded(
              child: SensitiveBlur(
                enabled: blurTitle,
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: blocked ? scheme.statusMuted : null,
                  ),
                ),
              ),
            ),
          ],
        );
      case 'type':
        // One mono line: two stacked pills doubled the row height and turned
        // the table into a colour chart.
        final transport = DisplayLabels.tableTransport(profile);
        final tls = DisplayLabels.tableTls(profile);
        final tail = [transport, ?tls].join('·');
        return Row(
          children: [
            Text(
              profile.protocol.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppType.mono(
                size: 10.5,
                weight: FontWeight.w600,
                color: blocked ? scheme.statusMuted : scheme.onSurface,
              ),
            ),
            if (tail.isNotEmpty) ...[
              const SizedBox(width: 5),
              Flexible(
                child: Text(
                  tail,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppType.mono(size: 10, color: muted),
                ),
              ),
            ],
          ],
        );
      case 'address':
        return SensitiveBlur(
          enabled: hide,
          child: Text(
            profile.server,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppType.mono(
              size: 11,
              color: muted.withValues(alpha: 0.9),
            ),
          ),
        );
      case 'port':
        return SensitiveBlur(
          enabled: hide,
          child: Text(
            '${profile.serverPort}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppType.mono(size: 11, color: muted),
          ),
        );
      case 'ping':
        if (state.pingPendingIds.contains(profile.id)) {
          return const PingPendingMark();
        }
        return Text(
          pingText,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppType.mono(
            size: 11,
            weight: FontWeight.w600,
            color: scheme.pingColor(ping),
          ),
        );
      case 'speed':
        return Text(
          speedText ?? '—',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppType.mono(
            size: 11,
            color: speed != null ? scheme.statusConnected : scheme.statusMuted,
          ),
        );
      default:
        return const SizedBox.shrink();
    }
  }
}

Color _tableRule(ColorScheme scheme) {
  final dark = scheme.brightness == Brightness.dark;
  return scheme.onSurface.withValues(alpha: dark ? 0.07 : 0.06);
}

Color _tableFrame(ColorScheme scheme) {
  final dark = scheme.brightness == Brightness.dark;
  return scheme.onSurface.withValues(alpha: dark ? 0.12 : 0.10);
}

