import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:flutter/services.dart';
import 'package:vpn_mastery/features/dashboard/dashboard_page.dart';
import 'package:vpn_mastery/features/settings/settings_page.dart';
import 'package:vpn_mastery/features/subscriptions/first_run_import.dart';
import 'package:vpn_mastery/features/subscriptions/share_subscription_sheet.dart';
import 'package:vpn_mastery/features/subscriptions/subscriptions_page.dart';
import 'package:vpn_mastery/l10n/app_strings.dart';
import 'package:vpn_mastery/models/profile.dart';
import 'package:vpn_mastery/models/subscription.dart';
import 'package:vpn_mastery/platform/host.dart';
import 'package:vpn_mastery/services/app_state.dart';
import 'package:vpn_mastery/services/connect_trace.dart';
import 'package:vpn_mastery/services/protocol_filter.dart';
import 'package:vpn_mastery/services/speed_probe.dart';
import 'package:vpn_mastery/theme/app_theme.dart';
import 'package:vpn_mastery/theme/status_colors.dart';
import 'package:vpn_mastery/utils/display_labels.dart';
import 'package:vpn_mastery/models/traffic_tick.dart';
import 'package:vpn_mastery/utils/traffic_format.dart';
import 'package:vpn_mastery/features/settings/smart_country_dialog.dart';
import 'package:vpn_mastery/widgets/app_page_route.dart';
import 'package:vpn_mastery/widgets/connect_steps_panel.dart';
import 'package:vpn_mastery/widgets/country_flag_icon.dart';
import 'package:vpn_mastery/widgets/empty_state.dart';
import 'package:vpn_mastery/widgets/expandable_error.dart';
import 'package:vpn_mastery/widgets/node_actions.dart';
import 'package:vpn_mastery/widgets/ping_progress_banner.dart';
import 'package:vpn_mastery/widgets/smart_connect_board.dart';
import 'package:vpn_mastery/widgets/status_pulse.dart';
import 'package:vpn_mastery/widgets/traffic_strip.dart';
import 'package:vpn_mastery/widgets/ui_feedback.dart';
import 'package:vpn_mastery/widgets/vpn_permission_dialog.dart';

class HomePage extends StatelessWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final t = state.t;
    final theme = Theme.of(context);
    final compact = state.compactMode;
    final onboarding = state.subscriptions.isEmpty;

    final swipePages =
        !onboarding &&
        state.swipeSubscriptions &&
        state.subscriptions.length >= 2;
    final activeSub = state.activeSubscription;

    return Scaffold(
      body: SafeArea(
        child: !state.ready
            ? const Center(child: CircularProgressIndicator())
            : Column(
                children: [
                  Padding(
                    padding: EdgeInsets.fromLTRB(16, compact ? 4 : 8, 16, 0),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            t.appName,
                            style: theme.textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        if (!onboarding &&
                            (!state.smartConnect || state.smartConnectShowList))
                          TextButton.icon(
                            style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                              ),
                            ),
                            onPressed: state.canPingNow
                                ? () => state.pingServers(interactive: true)
                                : null,
                            icon: state.pinging
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(Icons.speed_rounded, size: 20),
                            label: Text(
                              state.pinging && state.pingTargetCount > 0
                                  ? '${state.pingDoneCount}/${state.pingTargetCount}'
                                  : t.pingNow,
                            ),
                          ),
                        IconButton(
                          tooltip: t.navDashboard,
                          onPressed: () =>
                              _open(context, const DashboardPage()),
                          icon: const Icon(Icons.insights_rounded),
                        ),
                        IconButton(
                          tooltip: t.settings,
                          onPressed: () => _open(context, const SettingsPage()),
                          icon: const Icon(Icons.settings_rounded),
                        ),
                      ],
                    ),
                  ),
                  PingProgressBanner(state: state, dense: compact),
                  Expanded(
                    child: onboarding
                        ? const FirstRunImport()
                        : swipePages
                        ? _SubscriptionPager(
                            state: state,
                            compact: compact,
                            onOpen: (page) => _open(context, page),
                            onSnack: (msg) {
                              if (context.mounted) _snack(context, msg);
                            },
                            onOpenFilters: () =>
                                _openFiltersSheet(context, state),
                          )
                        : _HomePane(
                            state: state,
                            subscription:
                                activeSub ?? state.subscriptions.first,
                            compact: compact,
                            onOpen: (page) => _open(context, page),
                            onSnack: (msg) {
                              if (context.mounted) _snack(context, msg);
                            },
                            onOpenFilters: () =>
                                _openFiltersSheet(context, state),
                          ),
                  ),
                  if (!onboarding)
                    _StatusStrip(
                      state: state,
                      compact: compact,
                      visible:
                          !state.smartConnect || state.smartConnectShowList,
                    ),
                ],
              ),
      ),
    );
  }

  void _openFiltersSheet(BuildContext context, AppState state) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) {
        return ListenableBuilder(
          listenable: state,
          builder: (ctx, _) {
            return Padding(
              padding: EdgeInsets.only(
                left: 16,
                right: 16,
                bottom: MediaQuery.paddingOf(ctx).bottom + 16,
              ),
              child: _FiltersSheetBody(state: state),
            );
          },
        );
      },
    );
  }

  void _open(BuildContext context, Widget page) {
    openAppPage(context, page);
  }

  void _snack(BuildContext context, String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }
}

String _filtersButtonLabel(AppState state, AppStrings t) {
  final active = <String>[];
  if (state.countryFilter != null) {
    active.add(state.countryLabel(state.countryFilter!));
  }
  if (state.protocolFilterMode != ProtocolFilterMode.any) {
    active.add(state.protocolFilterSummary(t));
  }
  if (state.latencyFilter != LatencyFilter.all) {
    active.add(switch (state.latencyFilter) {
      LatencyFilter.lt100 => t.latencyLt100,
      LatencyFilter.lt200 => t.latencyLt200,
      LatencyFilter.lt300 => t.latencyLt300,
      LatencyFilter.alive => t.latencyAlive,
      LatencyFilter.dead => t.latencyDead,
      LatencyFilter.all => t.latencyAll,
    });
  }
  if (active.isEmpty) return t.filters;
  return '${t.filters} · ${active.join(', ')}';
}

String? _userinfoLine(Subscription sub, AppStrings t) {
  final info = sub.userinfo;
  if (info == null) return null;
  final bits = <String>[];
  if (info.hasExpire) {
    bits.add(
      info.isExpired
          ? t.subExpired
          // "До · ещё 38 дн." read like a broken date; the count alone says it.
          : t.subDaysLeft(info.daysLeft ?? 0),
    );
  }
  if (info.hasQuota) {
    bits.add(
      '${t.subQuota} ${TrafficFormat.bytes(info.used)} / ${TrafficFormat.bytes(info.total!)}',
    );
  }
  if (bits.isEmpty) return null;
  return bits.join(' · ');
}

String? _homeHeroHint(
  AppState state,
  Profile? profile,
  bool canConnect,
  bool connected,
  bool connecting,
) {
  if (state.vpnStatus == VpnUiStatus.error) return state.lastError;
  if (!canConnect) return state.connectBlockMessage(profile);
  if (profile == null) return state.lastError;
  if (!connected && !connecting) {
    if (profile.protocol == ProxyProtocol.mtproto) {
      return state.t.mtprotoTelegramOnly;
    }
    if (profile.protocol.isExperimental) {
      return isDesktopHost
          ? state.t.experimentalHintDesktop
          : state.t.experimentalHint;
    }
  }
  return state.lastError;
}

class _SubscriptionPager extends StatefulWidget {
  const _SubscriptionPager({
    required this.state,
    required this.compact,
    required this.onOpen,
    required this.onSnack,
    required this.onOpenFilters,
  });

  final AppState state;
  final bool compact;
  final void Function(Widget page) onOpen;
  final void Function(String msg) onSnack;
  final VoidCallback onOpenFilters;

  @override
  State<_SubscriptionPager> createState() => _SubscriptionPagerState();
}

class _SubscriptionPagerState extends State<_SubscriptionPager> {
  late final PageController _controller;
  var _syncing = false;

  int _index(AppState state) {
    final n = state.subscriptions.length;
    if (n == 0) return 0;
    return state.activeSubscriptionIndex.clamp(0, n - 1);
  }

  @override
  void initState() {
    super.initState();
    _controller = PageController(initialPage: _index(widget.state));
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant _SubscriptionPager oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncToState();
  }

  void _syncToState() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_controller.hasClients) return;
      final i = _index(widget.state);
      final now = _controller.page?.round() ?? _controller.initialPage;
      if (now == i) return;
      _syncing = true;
      _controller.jumpToPage(i);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _syncing = false;
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final subs = state.subscriptions;
    return PageView.builder(
      controller: _controller,
      itemCount: subs.length,
      onPageChanged: (i) {
        if (_syncing) return;
        if (i < 0 || i >= subs.length) return;
        final id = subs[i].id;
        if (id == state.activeSubscriptionId) return;
        HapticFeedback.selectionClick();
        state.switchSubscription(id);
      },
      itemBuilder: (context, i) {
        return _HomePane(
          state: state,
          subscription: subs[i],
          compact: widget.compact,
          onOpen: widget.onOpen,
          onSnack: widget.onSnack,
          onOpenFilters: widget.onOpenFilters,
        );
      },
    );
  }
}

class _HomePane extends StatefulWidget {
  const _HomePane({
    required this.state,
    required this.subscription,
    required this.compact,
    required this.onOpen,
    required this.onSnack,
    required this.onOpenFilters,
  });

  final AppState state;
  final Subscription subscription;
  final bool compact;
  final void Function(Widget page) onOpen;
  final void Function(String msg) onSnack;
  final VoidCallback onOpenFilters;

  @override
  State<_HomePane> createState() => _HomePaneState();
}

class _HomePaneState extends State<_HomePane> {
  final _search = TextEditingController();
  final _searchFocus = FocusNode();
  var _searchOpen = false;

  @override
  void dispose() {
    _search.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _openSearch() {
    setState(() => _searchOpen = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _searchFocus.requestFocus();
    });
  }

  void _closeSearch() {
    _search.clear();
    _searchFocus.unfocus();
    setState(() => _searchOpen = false);
  }

  List<Profile> _filter(List<Profile> rows) {
    final q = _search.text.trim().toLowerCase();
    if (q.isEmpty) return rows;
    final unnamed = widget.state.t.unnamedServer;
    return rows.where((p) {
      final name = DisplayLabels.node(p, unnamed: unnamed);
      return name.toLowerCase().contains(q) ||
          p.server.toLowerCase().contains(q) ||
          '${p.serverPort}'.contains(q) ||
          p.protocol.label.toLowerCase().contains(q);
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final subscription = widget.subscription;
    final compact = widget.compact;
    final onOpen = widget.onOpen;
    final onSnack = widget.onSnack;
    final onOpenFilters = widget.onOpenFilters;
    final t = state.t;
    final theme = Theme.of(context);
    final interactive = subscription.id == state.activeSubscriptionId;
    final smart = state.smartConnect;
    final visible = state.paneProfiles(subscription);
    final source = interactive ? state.profiles : subscription.profiles;
    final listRows = _filter(visible);
    final showList =
        !smart || (state.smartConnectShowList && state.profiles.isNotEmpty);
    final showFilters =
        state.profiles.isNotEmpty || state.availableCountries.isNotEmpty;
    final profile = interactive
        ? state.selectedProfile
        : (subscription.profiles.isEmpty ? null : subscription.profiles.first);
    final connected = interactive && state.vpnStatus == VpnUiStatus.connected;
    final connecting = interactive && state.vpnStatus == VpnUiStatus.connecting;
    final canConnect = state.canConnectProfile(profile);
    final status = interactive ? state.vpnStatus : VpnUiStatus.disconnected;
    final Future<void> Function()? onToggle = !interactive
        ? null
        : () async {
            if (!connected && !connecting) {
              if (smart && state.smartCountryMode == null) {
                final configured = await showSmartCountryDialog(context, state);
                if (!configured || !context.mounted) return;
              }
              final ok = await confirmVpnPermission(context, state);
              if (!ok || !context.mounted) return;
            }
            await state.toggleConnection();
            if (state.lastError == t.mtprotoOpenedTelegram) {
              onSnack(state.lastError!);
            }
          };

    return Column(
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(16, compact ? 6 : 10, 16, 0),
          child: _SubBar(
            caption: t.subscriptionCaption,
            title: DisplayLabels.subscription(subscription.name, t),
            detail: _userinfoLine(subscription, t),
            compact: compact,
            refreshTooltip: t.update,
            shareTooltip: t.shareSubscription,
            onOpen: () => onOpen(const SubscriptionsPage()),
            onShare: () => showShareSubscriptionSheet(context, subscription),
            onRefresh: !interactive || state.busy
                ? null
                : () async {
                    try {
                      await state.refreshActiveSubscription();
                      onSnack(t.serversCount(state.profiles.length));
                    } catch (e) {
                      onSnack(errorMessage(e, t));
                    }
                  },
          ),
        ),
        if (smart && (state.profiles.isEmpty || !state.smartConnectShowList))
          Expanded(
            child: SmartConnectBoard(
              interactive: interactive,
              compact: compact,
              onToggle: onToggle,
              onOpenSubscriptions: () => onOpen(const SubscriptionsPage()),
            ),
          )
        else if (smart)
          SmartConnectBoard(
            interactive: interactive,
            compact: compact,
            fill: false,
            onToggle: onToggle,
            onOpenSubscriptions: () => onOpen(const SubscriptionsPage()),
          ),
        if (!smart) ...[
          Padding(
            padding: EdgeInsets.fromLTRB(
              16,
              compact ? 6 : 8,
              16,
              compact ? 4 : 6,
            ),
            child: _Hero(
              t: t,
              status: status,
              profile: profile,
              error: _homeHeroHint(
                state,
                profile,
                canConnect,
                connected,
                connecting,
              ),
              ping: profile == null ? null : state.displayPing(profile.id),
              showPing: profile != null && state.displayPing(profile.id) != null,
              reconnecting: state.reconnecting,
              busy: connecting,
              connected: connected,
              canConnect: canConnect,
              compact: compact,
              trace: interactive ? state.connectTrace : null,
              stepsExpanded: interactive && state.connectStepsExpanded,
              onToggleSteps: !interactive || state.connectTrace == null
                  ? null
                  : state.toggleConnectSteps,
              onToggle: !interactive || profile == null
                  ? null
                  : () async {
                      if (!connected && !connecting) {
                        final ok = await confirmVpnPermission(context, state);
                        if (!ok || !context.mounted) return;
                      }
                      await state.toggleConnection();
                      if (state.lastError == t.mtprotoOpenedTelegram) {
                        onSnack(state.lastError!);
                      }
                    },
            ),
          ),
          if (showFilters && !compact)
            IgnorePointer(
              ignoring: !interactive,
              child: _FilterChipRows(state: state, t: t),
            ),
        ],
        if (showList)
          Padding(
            padding: EdgeInsets.fromLTRB(16, compact ? 4 : 8, 16, 8),
            child: AnimatedSize(
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOutCubic,
              alignment: Alignment.centerLeft,
              child: _searchOpen
                  ? TextField(
                      controller: _search,
                      focusNode: _searchFocus,
                      onChanged: (_) => setState(() {}),
                      textInputAction: TextInputAction.search,
                      decoration: InputDecoration(
                        isDense: true,
                        hintText: t.searchServers,
                        prefixIcon: const Icon(Icons.search_rounded, size: 20),
                        suffixIcon: IconButton(
                          tooltip: t.cancel,
                          icon: const Icon(Icons.close_rounded, size: 20),
                          onPressed: _closeSearch,
                        ),
                      ),
                    )
                  : Row(
                      children: [
                        if (!smart && showFilters && compact) ...[
                          FilledButton.tonalIcon(
                            onPressed: interactive ? onOpenFilters : null,
                            icon: const Icon(Icons.tune_rounded, size: 18),
                            label: Text(_filtersButtonLabel(state, t)),
                            style: FilledButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                        ],
                        if (!smart) ...[
                          Icon(
                            Icons.dns_rounded,
                            size: 15,
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              t.nodesHeader(listRows.length).toUpperCase(),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppType.mono(
                                size: 10.5,
                                weight: FontWeight.w700,
                                color: theme.colorScheme.onSurfaceVariant,
                                letterSpacing: 0.9,
                              ),
                            ),
                          ),
                        ] else
                          const Spacer(),
                        IconButton(
                          tooltip: state.gridServerList
                              ? t.gridServerListOn
                              : t.gridServerListOff,
                          visualDensity: VisualDensity.compact,
                          onPressed: () =>
                              state.setGridServerList(!state.gridServerList),
                          icon: Icon(
                            state.gridServerList
                                ? Icons.view_list_rounded
                                : Icons.grid_view_rounded,
                          ),
                        ),
                        IconButton(
                          tooltip: t.searchServers,
                          visualDensity: VisualDensity.compact,
                          onPressed: _openSearch,
                          icon: const Icon(Icons.search_rounded),
                        ),
                      ],
                    ),
            ),
          ),
        if (showList)
          Expanded(
            child: source.isEmpty
                ? AppEmptyState(
                    icon: Icons.cloud_download_outlined,
                    message: t.noNodesEmpty,
                    action: FilledButton.icon(
                      onPressed: () => onOpen(const SubscriptionsPage()),
                      icon: const Icon(Icons.add_rounded),
                      label: Text(t.addSubscription),
                    ),
                  )
                : listRows.isEmpty
                ? AppEmptyState(
                    icon: Icons.filter_alt_off_rounded,
                    message: t.noMatchingServers,
                    action: state.hasActiveFilters
                        ? FilledButton.tonal(
                            onPressed: state.clearFilters,
                            child: Text(t.clearFilters),
                          )
                        : null,
                  )
                : Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    child: state.gridServerList
                        ? _NodeGrid(
                            rows: listRows,
                            state: state,
                            interactive: interactive,
                            compact: compact,
                            t: t,
                          )
                        : ClipRRect(
                            borderRadius: BorderRadius.circular(AppTheme.radius),
                            child: ColoredBox(
                              color: theme.colorScheme.surfaceContainerHigh,
                              child: ListView.separated(
                                padding: EdgeInsets.zero,
                                addAutomaticKeepAlives: false,
                                scrollCacheExtent:
                                    const ScrollCacheExtent.pixels(280),
                                itemCount: listRows.length,
                                separatorBuilder: (_, _) => Divider(
                                  height: 1,
                                  indent: 16,
                                  endIndent: 16,
                                  color: theme.colorScheme.outline.withValues(
                                    alpha: 0.12,
                                  ),
                                ),
                                itemBuilder: (_, i) {
                                  final p = listRows[i];
                                  return _NodeRow(
                                    key: ValueKey(p.id),
                                    profile: p,
                                    selected:
                                        interactive &&
                                        p.id == state.selectedProfileId,
                                    ping: state.displayPing(p.id),
                                    pingStale: state.isPingStale(p.id),
                                    priorityScore: state.smartShowPriority
                                        ? state.smartPriorityOf(p)?.total
                                        : null,
                                    pingIsTcp: false,
                                    speedMbps: state.showServerSpeedColumn
                                        ? state.speeds[p.id]
                                        : null,
                                    showSpeed: state.showServerSpeedColumn,
                                    pingPending: state.pingPendingIds.contains(
                                      p.id,
                                    ),
                                    speedPending:
                                        state.showServerSpeedColumn &&
                                        state.pingPendingIds.contains(p.id),
                                    timeout: t.timeout,
                                    speedUnit: t.speedUnit,
                                    compact: compact,
                                    simple: state.simpleServerList,
                                    russian: t.isRu,
                                    unnamedServer: t.unnamedServer,
                                    blocked: !state.canConnectProfile(p),
                                    favorite: state.isFavorite(p.id),
                                    statusLabel: state.nodeStatusLabel(p),
                                    statusTooltip: state.nodeStatusTooltip(p),
                                    onTap: !interactive
                                        ? null
                                        : () {
                                            HapticFeedback.selectionClick();
                                            state.selectProfile(p.id);
                                          },
                                    onLongPress: !interactive
                                        ? null
                                        : () => showNodeActions(
                                            context,
                                            state: state,
                                            profile: p,
                                          ),
                                  );
                                },
                              ),
                            ),
                          ),
                  ),
          ),
      ],
    );
  }
}

/// IDE-style bottom status bar: one mono line that is always there, so the
/// connection state and the live rate never depend on scrolling back up.
class _StatusStrip extends StatelessWidget {
  const _StatusStrip({
    required this.state,
    required this.compact,
    required this.visible,
  });

  final AppState state;
  final bool compact;
  final bool visible;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final status = state.vpnStatus;
    final (dot, label) = switch (status) {
      VpnUiStatus.connected => (scheme.statusConnected, 'ON'),
      VpnUiStatus.connecting => (scheme.statusConnecting, '···'),
      VpnUiStatus.error => (scheme.error, 'ERR'),
      VpnUiStatus.disconnected => (scheme.statusMuted, 'OFF'),
    };
    final bold = AppType.mono(size: 10, weight: FontWeight.w700, color: dot);
    final plain = AppType.mono(
      size: 10,
      color: scheme.onSurfaceVariant,
      letterSpacing: 0.2,
    );
    final sep = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Text('·', style: plain),
    );

    return Container(
      height: compact ? 22 : 24,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: scheme.outlineVariant)),
        color: scheme.surfaceContainerLowest.withValues(alpha: 0.6),
      ),
      child: Row(
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Text(label, style: bold),
          sep,
          Text(state.t.serversCount(state.profiles.length), style: plain),
          if (visible && state.pinging) ...[
            sep,
            Text(
              '${state.pingDoneCount}/${state.pingTargetCount}',
              style: plain,
            ),
          ],
          const Spacer(),
          ValueListenableBuilder<TrafficTick>(
            valueListenable: state.traffic,
            builder: (context, tick, _) {
              final live = status == VpnUiStatus.connected;
              return Text(
                live
                    ? '↓ ${TrafficFormat.bytesPerSec(tick.rxBps)}  ↑ ${TrafficFormat.bytesPerSec(tick.txBps)}'
                    : '—',
                style: plain,
              );
            },
          ),
        ],
      ),
    );
  }
}

class _FilterChipRows extends StatelessWidget {
  const _FilterChipRows({required this.state, required this.t});

  final AppState state;
  final AppStrings t;

  @override
  Widget build(BuildContext context) {
    final countries = state.availableCountries;
    return Column(
      children: [
        if (countries.isNotEmpty)
          SizedBox(
            height: 40,
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              itemCount: countries.length + 1,
              itemBuilder: (context, i) {
                if (i == 0) {
                  return Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: FilterChip(
                      visualDensity: VisualDensity.compact,
                      labelPadding: const EdgeInsets.symmetric(horizontal: 6),
                      label: Text(t.allCountries),
                      selected: state.countryFilter == null,
                      onSelected: (_) => state.setCountryFilter(null),
                    ),
                  );
                }
                final code = countries[i - 1];
                return Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: FilterChip(
                    visualDensity: VisualDensity.compact,
                    labelPadding: const EdgeInsets.symmetric(horizontal: 6),
                    label: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: _CountryFilterLabel(iso: code, state: state),
                    ),
                    selected: state.countryFilter == code,
                    onSelected: (_) => state.setCountryFilter(
                      state.countryFilter == code ? null : code,
                    ),
                  ),
                );
              },
            ),
          ),
        if (state.profiles.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: SizedBox(
              height: 40,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                children: [
                  ..._protocolFilterChips(state, compact: true),
                  const SizedBox(width: 8),
                  ...LatencyFilter.values.map((f) {
                    final label = switch (f) {
                      LatencyFilter.all => t.latencyAll,
                      LatencyFilter.lt100 => t.latencyLt100,
                      LatencyFilter.lt200 => t.latencyLt200,
                      LatencyFilter.lt300 => t.latencyLt300,
                      LatencyFilter.alive => t.latencyAlive,
                      LatencyFilter.dead => t.latencyDead,
                    };
                    return Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: FilterChip(
                        visualDensity: VisualDensity.compact,
                        labelPadding: const EdgeInsets.symmetric(horizontal: 6),
                        label: Text(label),
                        selected: state.latencyFilter == f,
                        onSelected: (_) => state.setLatencyFilter(f),
                      ),
                    );
                  }),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _FiltersSheetBody extends StatelessWidget {
  const _FiltersSheetBody({required this.state});

  final AppState state;

  @override
  Widget build(BuildContext context) {
    final t = state.t;
    final countries = state.availableCountries;

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(t.filters, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 12),
          if (countries.isNotEmpty) ...[
            Text(
              t.filterCountry,
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilterChip(
                  label: Text(t.allCountries),
                  selected: state.countryFilter == null,
                  onSelected: (_) => state.setCountryFilter(null),
                ),
                ...countries.map(
                  (code) => FilterChip(
                    label: _CountryFilterLabel(iso: code, state: state),
                    selected: state.countryFilter == code,
                    onSelected: (_) => state.setCountryFilter(
                      state.countryFilter == code ? null : code,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
          ],
          if (state.availableProtocols.isNotEmpty) ...[
            Text(t.protocol, style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: _protocolFilterChips(state, compact: false),
            ),
            const SizedBox(height: 16),
          ],
          Text(t.latency, style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: LatencyFilter.values.map((f) {
              final label = switch (f) {
                LatencyFilter.all => t.latencyAll,
                LatencyFilter.lt100 => t.latencyLt100,
                LatencyFilter.lt200 => t.latencyLt200,
                LatencyFilter.lt300 => t.latencyLt300,
                LatencyFilter.alive => t.latencyAlive,
                LatencyFilter.dead => t.latencyDead,
              };
              return FilterChip(
                label: Text(label),
                selected: state.latencyFilter == f,
                onSelected: (_) => state.setLatencyFilter(f),
              );
            }).toList(),
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              TextButton(
                onPressed: () => state.clearFilters(),
                child: Text(t.clearFilters),
              ),
              const Spacer(),
              FilledButton(
                onPressed: () => Navigator.pop(context),
                child: Text(t.applyFilters),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SubBar extends StatelessWidget {
  const _SubBar({
    required this.caption,
    required this.title,
    required this.onOpen,
    required this.onRefresh,
    required this.onShare,
    this.refreshTooltip,
    this.shareTooltip,
    this.compact = false,
    this.detail,
  });

  final String caption;
  final String title;
  final String? detail;
  final VoidCallback onOpen;
  final Future<void> Function()? onRefresh;
  final VoidCallback onShare;
  final String? refreshTooltip;
  final String? shareTooltip;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(AppTheme.radius),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onOpen,
        borderRadius: BorderRadius.circular(AppTheme.radius),
        child: Padding(
          padding: EdgeInsets.fromLTRB(14, compact ? 6 : 8, 4, compact ? 6 : 8),
          child: Row(
            children: [
              Icon(
                Icons.rss_feed_rounded,
                size: 18,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      caption,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    if (detail != null && detail!.isNotEmpty)
                      Text(
                        detail!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
              IconButton(
                tooltip: shareTooltip,
                visualDensity: compact ? VisualDensity.compact : null,
                onPressed: onShare,
                icon: const Icon(Icons.qr_code_2_rounded, size: 20),
              ),
              IconButton(
                tooltip: refreshTooltip,
                visualDensity: compact ? VisualDensity.compact : null,
                onPressed: onRefresh == null ? null : () => onRefresh!(),
                icon: const Icon(Icons.refresh_rounded, size: 20),
              ),
              Icon(
                Icons.chevron_right_rounded,
                color: theme.colorScheme.statusMuted,
              ),
              const SizedBox(width: 4),
            ],
          ),
        ),
      ),
    );
  }
}

class _Hero extends StatelessWidget {
  const _Hero({
    required this.t,
    required this.status,
    required this.profile,
    required this.error,
    required this.ping,
    required this.showPing,
    required this.busy,
    required this.connected,
    required this.canConnect,
    required this.onToggle,
    this.reconnecting = false,
    this.compact = false,
    this.trace,
    this.stepsExpanded = false,
    this.onToggleSteps,
  });

  final AppStrings t;
  final VpnUiStatus status;
  final Profile? profile;
  final String? error;
  final int? ping;
  final bool showPing;
  final bool reconnecting;
  final bool busy;
  final bool connected;
  final bool canConnect;
  final VoidCallback? onToggle;
  final bool compact;
  final ConnectTrace? trace;
  final bool stepsExpanded;
  final VoidCallback? onToggleSteps;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final (label, color) = switch (status) {
      VpnUiStatus.connected => (t.vpnOn, scheme.statusConnected),
      VpnUiStatus.connecting => (
        reconnecting ? t.reconnecting : t.connecting,
        scheme.statusConnecting,
      ),
      VpnUiStatus.error => (t.error, scheme.error),
      VpnUiStatus.disconnected => (t.vpnOff, scheme.statusDisconnected),
    };

    // Linear-style chrome: the state lives in one dot and one label, not in a
    // saturated banner.
    final borderColor = switch (status) {
      VpnUiStatus.connected => color.withValues(alpha: 0.38),
      VpnUiStatus.connecting => color.withValues(alpha: 0.34),
      VpnUiStatus.error => scheme.error.withValues(alpha: 0.45),
      VpnUiStatus.disconnected => scheme.outline.withValues(alpha: 0.36),
    };
    final fill = switch (status) {
      VpnUiStatus.connected => color.withValues(alpha: 0.055),
      VpnUiStatus.connecting => color.withValues(alpha: 0.05),
      VpnUiStatus.error => scheme.error.withValues(alpha: 0.06),
      VpnUiStatus.disconnected =>
        scheme.surfaceContainerHigh.withValues(alpha: 0.6),
    };
    final border = switch (status) {
      VpnUiStatus.disconnected => theme.chrome.boxBorder(borderColor, width: 1),
      _ => Border.all(color: borderColor, width: 1),
    };
    final outlinedDisconnect = connected || busy;
    final enabled = onToggle != null && (canConnect || connected || busy);
    final nodeTitle = profile == null
        ? t.pickServerBelow
        : DisplayLabels.node(profile!, unnamed: t.unnamedServer);
    final buttonTooltip = outlinedDisconnect ? t.disconnect : t.connect;
    final toggleSize = compact ? 36.0 : 40.0;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
      width: double.infinity,
      padding: EdgeInsets.fromLTRB(
        compact ? 10 : 12,
        compact ? 8 : 10,
        compact ? 10 : 12,
        compact ? 8 : 10,
      ),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppTheme.radius),
        color: fill,
        border: border,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Stack(
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    StatusPulse(
                      color: color,
                      connecting: status == VpnUiStatus.connecting,
                      connected: connected,
                      compact: true,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: AnimatedSwitcher(
                                  duration: const Duration(milliseconds: 220),
                                  // Full-width child keeps the label on the
                                  // left edge; AnimatedSwitcher would centre it.
                                  child: SizedBox(
                                    key: ValueKey(label),
                                    width: double.infinity,
                                    child: Text(
                                      label.toUpperCase(),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: AppType.mono(
                                        size: 10,
                                        weight: FontWeight.w700,
                                        color: color,
                                        letterSpacing: 0.9,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              if (showPing && ping != null)
                                Text(
                                  t.ms(ping!),
                                  style: AppType.mono(
                                    size: 11.5,
                                    weight: FontWeight.w600,
                                    color: scheme.pingColor(ping),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 1),
                          if (profile != null)
                            Row(
                              children: [
                                CountryFlagIcon(
                                  iso: profile!.countryCode,
                                  size: 16,
                                  radius: 4,
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    nodeTitle,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.bodyMedium?.copyWith(
                                      fontWeight: FontWeight.w500,
                                      fontSize: 13,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                _MonoTag(
                                  label: profile!.protocol.label,
                                  muted: false,
                                  size: 11,
                                ),
                              ],
                            )
                          else
                            Text(
                              nodeTitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (trace != null &&
                        !stepsExpanded &&
                        onToggleSteps != null)
                      IconButton(
                        tooltip: t.connectStepsExpand,
                        visualDensity: VisualDensity.compact,
                        onPressed: onToggleSteps,
                        icon: const Icon(Icons.expand_more_rounded),
                      ),
                    const SizedBox(width: 6),
                    Semantics(
                      button: true,
                      enabled: enabled,
                      label: buttonTooltip,
                      child: Tooltip(
                        message: buttonTooltip,
                        child: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 220),
                          child: outlinedDisconnect
                              ? IconButton.filledTonal(
                                  key: const ValueKey('disconnect'),
                                  onPressed: enabled ? onToggle : null,
                                  iconSize: compact ? 22 : 24,
                                  style: IconButton.styleFrom(
                                    minimumSize: Size.square(toggleSize),
                                    maximumSize: Size.square(toggleSize),
                                    padding: EdgeInsets.zero,
                                  ),
                                  icon: const Icon(
                                    Icons.power_settings_new_rounded,
                                  ),
                                )
                              : IconButton.filled(
                                  key: const ValueKey('connect'),
                                  onPressed: enabled ? onToggle : null,
                                  iconSize: compact ? 22 : 24,
                                  style: IconButton.styleFrom(
                                    minimumSize: Size.square(toggleSize),
                                    maximumSize: Size.square(toggleSize),
                                    padding: EdgeInsets.zero,
                                  ),
                                  icon: const Icon(
                                    Icons.power_settings_new_rounded,
                                  ),
                                ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (busy)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      minHeight: 3,
                      color: color,
                      backgroundColor: color.withValues(alpha: 0.18),
                    ),
                  ),
                ),
            ],
          ),
          if (connected) ...[
            const SizedBox(height: 6),
            LiveTrafficStrip(compact: compact),
            Builder(
              builder: (context) {
                final app = AppStateScope.of(context);
                final ip = app.exitIp;
                final checking = app.exitIpChecking;
                if (!checking && (ip == null || ip.isEmpty)) {
                  return const SizedBox.shrink();
                }
                return Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    checking ? t.exitIpChecking : '${t.exitIp} $ip',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                );
              },
            ),
          ],
          AnimatedSize(
            duration: const Duration(milliseconds: 280),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: stepsExpanded && trace != null && onToggleSteps != null
                ? Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: ConnectStepsPanel(
                      t: t,
                      trace: trace!,
                      compact: compact,
                      onToggle: onToggleSteps!,
                      failedHint: status == VpnUiStatus.error ? error : null,
                    ),
                  )
                : const SizedBox(width: double.infinity),
          ),
          if (error != null &&
              error!.isNotEmpty &&
              (status == VpnUiStatus.error || !canConnect) &&
              !(stepsExpanded && status == VpnUiStatus.error)) ...[
            const SizedBox(height: 6),
            ExpandableErrorText(
              text: error!,
              t: t,
              color: canConnect && status != VpnUiStatus.error
                  ? theme.colorScheme.tertiary
                  : theme.colorScheme.error,
            ),
          ],
        ],
      ),
    );
  }
}

class _NodeRow extends StatelessWidget {
  const _NodeRow({
    super.key,
    required this.profile,
    required this.selected,
    required this.ping,
    this.priorityScore,
    required this.timeout,
    this.pingIsTcp = false,
    this.onTap,
    this.onLongPress,
    this.speedMbps,
    this.showSpeed = false,
    this.pingPending = false,
    this.pingStale = false,
    this.speedPending = false,
    this.speedUnit = 'Mbit/s',
    this.compact = false,
    this.simple = false,
    this.russian = true,
    this.unnamedServer,
    this.blocked = false,
    this.favorite = false,
    this.statusLabel,
    this.statusTooltip,
  });

  final Profile profile;
  final bool selected;
  final int? ping;
  final int? priorityScore;
  final bool pingIsTcp;
  final double? speedMbps;
  final bool showSpeed;
  final bool pingPending;
  final bool pingStale;
  final bool speedPending;
  final String speedUnit;
  final String timeout;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final bool compact;
  final bool simple;
  final bool russian;
  final String? unnamedServer;
  final bool blocked;
  final bool favorite;
  final String? statusLabel;
  final String? statusTooltip;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final color = scheme.pingColor(ping);
    final title = DisplayLabels.node(
      profile,
      unnamed: unnamedServer ?? (russian ? 'Сервер' : 'Server'),
    );
    final transport = DisplayLabels.transportBadge(profile);
    final pingText = ping != null
        ? '$ping ${russian ? 'мс' : 'ms'}'
        : pingStale
            ? (russian ? 'Устар.' : 'Stale')
            : timeout;
    // One dense row, table-like: the badge column carries what used to be two
    // stacked chip rows, so a phone screen fits ~40% more nodes.
    final badge = simple ? null : '${profile.protocol.label}·$transport';
    final speed = showSpeed ? _speedLabel() : null;

    return RepaintBoundary(
      child: Material(
        color: selected
            ? scheme.primary.withValues(alpha: 0.10)
            : Colors.transparent,
        child: InkWell(
          onTap: onTap,
          onLongPress: onLongPress,
          child: Container(
            // Accent bar spans the whole row without an IntrinsicHeight.
            decoration: BoxDecoration(
              border: Border(
                left: BorderSide(
                  width: 2,
                  color: selected ? scheme.primary : Colors.transparent,
                ),
              ),
            ),
            constraints: BoxConstraints(minHeight: compact ? 34 : 38),
            padding: EdgeInsets.fromLTRB(
              compact ? 8 : 10,
              compact ? 4 : 6,
              compact ? 10 : 12,
              compact ? 4 : 6,
            ),
            child: Row(
              children: [
                CountryFlagIcon(
                  iso: profile.countryCode,
                  size: compact ? 16 : 18,
                  radius: 4,
                ),
                if (favorite) ...[
                  const SizedBox(width: 4),
                  Icon(Icons.star_rounded, size: 12, color: scheme.tertiary),
                ],
                const SizedBox(width: 8),
                Expanded(
                  child: Row(
                    children: [
                      Flexible(
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontWeight: FontWeight.w500,
                            fontSize: 13,
                            letterSpacing: -0.1,
                          ),
                        ),
                      ),
                      if (badge != null || statusLabel != null)
                        const SizedBox(width: 6),
                      if (badge != null)
                        _MonoTag(label: badge, muted: blocked),
                      if (statusLabel != null) ...[
                        const SizedBox(width: 4),
                        Tooltip(
                          message: statusTooltip ?? statusLabel!,
                          child: _MonoTag(label: statusLabel!, warn: true),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                if (priorityScore != null)
                  SizedBox(
                    width: 30,
                    child: Text(
                      'P$priorityScore',
                      textAlign: TextAlign.right,
                      style: AppType.mono(
                        size: 10,
                        weight: FontWeight.w700,
                        color: scheme.tertiary,
                      ),
                    ),
                  ),
                if (speed != null) ...[
                  Text(
                    speed,
                    style: AppType.mono(
                      size: 10,
                      color: speedMbps != null
                          ? scheme.statusConnected
                          : scheme.statusMuted,
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                // Fixed width keeps the latency column aligned like a table.
                SizedBox(
                  width: 62,
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: Tooltip(
                      message: pingIsTcp
                          ? (russian
                                ? 'TCP до порта — не проверка VPN'
                                : 'TCP to the port — not a VPN check')
                          : '',
                      child: pingPending
                          ? const PingPendingMark()
                          : Text(
                              pingText,
                              maxLines: 1,
                              overflow: TextOverflow.clip,
                              style: AppType.mono(
                                size: 11.5,
                                weight: FontWeight.w600,
                                color: color,
                              ),
                            ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _speedLabel() {
    if (ping == null) return '—';
    if (speedPending && speedMbps == null) return '…';
    if (speedMbps == null) return '—';
    return '${formatMbps(speedMbps!)} $speedUnit';
  }
}

class _NodeGrid extends StatelessWidget {
  const _NodeGrid({
    required this.rows,
    required this.state,
    required this.interactive,
    required this.compact,
    required this.t,
  });

  final List<Profile> rows;
  final AppState state;
  final bool interactive;
  final bool compact;
  final AppStrings t;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final cols = width >= 720 ? 4 : 3;
    return GridView.builder(
      padding: EdgeInsets.zero,
      addAutomaticKeepAlives: false,
      scrollCacheExtent: const ScrollCacheExtent.pixels(400),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: cols,
        mainAxisSpacing: compact ? 6 : 8,
        crossAxisSpacing: compact ? 6 : 8,
        childAspectRatio: 1.62,
      ),
      itemCount: rows.length,
      itemBuilder: (_, i) {
        final p = rows[i];
        // One clock read per card: `displayPing` used to run three times here.
        final ping = state.displayPing(p.id);
        return _NodeGridCard(
          key: ValueKey(p.id),
          profile: p,
          selected: interactive && p.id == state.selectedProfileId,
          ping: ping,
          priorityScore: state.smartShowPriority
              ? state.smartPriorityOf(p)?.total
              : null,
          pingPending: state.pingPendingIds.contains(p.id),
          pingLabel: ping != null
              ? t.ms(ping)
              : state.isPingStale(p.id)
                  ? (t.isRu ? 'Устар.' : 'Stale')
                  : t.timeout,
          unnamedServer: t.unnamedServer,
          blocked: !state.canConnectProfile(p),
          favorite: state.isFavorite(p.id),
          outlined: state.showOutlines,
          onTap: !interactive
              ? null
              : () {
                  HapticFeedback.selectionClick();
                  state.selectProfile(p.id);
                },
          onLongPress: !interactive
              ? null
              : () => showNodeActions(context, state: state, profile: p),
        );
      },
    );
  }
}

class _NodeGridCard extends StatelessWidget {
  const _NodeGridCard({
    super.key,
    required this.profile,
    required this.selected,
    required this.ping,
    this.priorityScore,
    required this.pingLabel,
    this.pingPending = false,
    required this.unnamedServer,
    this.blocked = false,
    this.favorite = false,
    this.outlined = false,
    this.onTap,
    this.onLongPress,
  });

  final Profile profile;
  final bool selected;
  final int? ping;
  final int? priorityScore;
  final String pingLabel;
  final bool pingPending;
  final String unnamedServer;
  final bool blocked;
  final bool favorite;
  final bool outlined;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final pingTint = scheme.pingColor(ping);
    final title = DisplayLabels.node(profile, unnamed: unnamedServer);
    final radius = BorderRadius.circular(AppTheme.radius);
    final borderColor = selected
        ? scheme.primary
        : outlined
        ? scheme.outline.withValues(alpha: 0.35)
        : Colors.transparent;

    return RepaintBoundary(
      child: Material(
        color: selected
            ? scheme.primary.withValues(alpha: 0.10)
            : scheme.surfaceContainerHigh,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(color: borderColor, width: selected ? 1.6 : 1),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          onLongPress: onLongPress,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 7),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    CountryFlagIcon(
                      iso: profile.countryCode,
                      size: 16,
                      radius: 4,
                    ),
                    if (favorite) ...[
                      const SizedBox(width: 3),
                      Icon(
                        Icons.star_rounded,
                        size: 12,
                        color: scheme.tertiary,
                      ),
                    ],
                    const SizedBox(width: 5),
                    Expanded(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 12,
                          height: 1.15,
                          color: selected
                              ? scheme.primary
                              : blocked
                              ? scheme.statusMuted
                              : null,
                        ),
                      ),
                    ),
                    if (selected)
                      Icon(
                        Icons.check_circle_rounded,
                        size: 14,
                        color: scheme.primary,
                      ),
                    if (priorityScore != null)
                      Text(
                        'P $priorityScore',
                        style: TextStyle(
                          color: scheme.tertiary,
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                  ],
                ),
                const Spacer(),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        profile.protocol.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    if (pingPending)
                      const PingPendingMark(size: 12)
                    else
                      Text(
                        pingLabel,
                        style: TextStyle(
                          color: pingTint,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

List<Widget> _protocolFilterChips(AppState state, {required bool compact}) {
  final t = state.t;
  final density = compact ? VisualDensity.compact : null;
  final pad = compact ? const EdgeInsets.only(right: 6) : EdgeInsets.zero;
  final labelPad = compact ? const EdgeInsets.symmetric(horizontal: 6) : null;

  Widget chip({
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    final child = FilterChip(
      visualDensity: density,
      labelPadding: labelPad,
      label: Text(label),
      selected: selected,
      onSelected: (_) => onTap(),
    );
    if (!compact) return child;
    return Padding(padding: pad, child: child);
  }

  String protoLabel(ProxyProtocol p) {
    return p.isExperimental ? '${p.label} · ${t.experimentalBadge}' : p.label;
  }

  return [
    chip(
      label: t.protocolFilterAny,
      selected: state.protocolFilterMode == ProtocolFilterMode.any,
      onTap: () => state.setProtocolFilterMode(ProtocolFilterMode.any),
    ),
    chip(
      label: t.protocolFilterOnly,
      selected: state.protocolFilterMode == ProtocolFilterMode.only,
      onTap: () => state.setProtocolFilterMode(ProtocolFilterMode.only),
    ),
    chip(
      label: t.protocolFilterExcept,
      selected: state.protocolFilterMode == ProtocolFilterMode.except,
      onTap: () => state.setProtocolFilterMode(ProtocolFilterMode.except),
    ),
    for (final p in state.availableProtocols)
      chip(
        label: protoLabel(p),
        selected:
            state.protocolFilterMode != ProtocolFilterMode.any &&
            state.protocolSelection.contains(p),
        onTap: () => state.toggleProtocolInFilter(p),
      ),
  ];
}

class _CountryFilterLabel extends StatelessWidget {
  const _CountryFilterLabel({required this.iso, required this.state});

  final String iso;
  final AppState state;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        CountryFlagIcon(iso: iso, size: 16, radius: 4),
        const SizedBox(width: 6),
        Text(state.countryLabel(iso)),
      ],
    );
  }
}

/// Inline monospace token: the IDE-style badge that replaced the chip rows.
class _MonoTag extends StatelessWidget {
  const _MonoTag({
    required this.label,
    this.muted = true,
    this.warn = false,
    this.size = 9.5,
  });

  final String label;
  final bool muted;
  final bool warn;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fg = warn
        ? scheme.error
        : muted
            ? scheme.onSurfaceVariant
            : scheme.primary;
    return Container(
      constraints: const BoxConstraints(maxWidth: 132),
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
      decoration: BoxDecoration(
        color: fg.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(3),
        border: Border.all(color: fg.withValues(alpha: 0.22)),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: AppType.mono(
          size: size,
          weight: FontWeight.w600,
          color: fg,
          letterSpacing: 0.2,
        ),
      ),
    );
  }
}

