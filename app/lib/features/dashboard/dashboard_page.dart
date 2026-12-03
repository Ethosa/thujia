import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:vpn_mastery/features/dashboard/dashboard_motion.dart';
import 'package:vpn_mastery/features/dashboard/ping_histogram.dart';
import 'package:vpn_mastery/features/dashboard/traffic_chart.dart';
import 'package:vpn_mastery/l10n/app_strings.dart';
import 'package:vpn_mastery/models/profile.dart';
import 'package:vpn_mastery/models/session_record.dart';
import 'package:vpn_mastery/models/traffic_tick.dart';
import 'package:vpn_mastery/platform/host.dart';
import 'package:vpn_mastery/theme/app_theme.dart';
import 'package:vpn_mastery/services/app_state.dart';
import 'package:vpn_mastery/services/ping_service.dart';
import 'package:vpn_mastery/theme/status_colors.dart';
import 'package:vpn_mastery/utils/display_labels.dart';
import 'package:vpn_mastery/utils/ping_histogram.dart';
import 'package:vpn_mastery/utils/traffic_format.dart';
import 'package:vpn_mastery/widgets/country_flag_icon.dart';
import 'package:vpn_mastery/widgets/desktop_scroll.dart';
import 'package:vpn_mastery/widgets/ping_progress_banner.dart';
import 'package:vpn_mastery/widgets/status_pulse.dart';

class DashboardPage extends StatelessWidget {
  const DashboardPage({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final t = state.t;
    final body = _DashboardBody(state: state);
    if (isDesktopHost) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              t.navDashboard,
              style: Theme.of(
                context,
              ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 12),
            Expanded(child: body),
          ],
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(title: Text(t.navDashboard)),
      body: body,
    );
  }
}

class _DashboardBody extends StatefulWidget {
  const _DashboardBody({required this.state});

  final AppState state;

  @override
  State<_DashboardBody> createState() => _DashboardBodyState();
}

class _DashboardBodyState extends State<_DashboardBody>
    with TickerProviderStateMixin {
  Timer? _clock;
  late final AnimationController _enter;

  @override
  void initState() {
    super.initState();
    _enter = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 240),
    );
    _clock = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      if (widget.state.vpnStatus == VpnUiStatus.connected ||
          widget.state.pinging) {
        setState(() {});
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduce = MediaQuery.disableAnimationsOf(context);
    if (reduce) {
      _enter.value = 1;
    } else if (_enter.isDismissed) {
      _enter.forward();
    }
  }

  @override
  void dispose() {
    _clock?.cancel();
    _enter.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final t = state.t;
    final wide = isDesktopHost && MediaQuery.sizeOf(context).width >= 900;
    final hero = _SessionHero(state: state, t: t);
    final traffic = _TrafficCard(state: state, t: t);
    final ping = _PingCard(state: state, t: t);
    final history = _HistoryCard(state: state, t: t);

    Widget enter(int i, Widget child) =>
        DashEnter(animation: _enter, index: i, child: child);

    final column = wide
        ? [
            enter(0, hero),
            const SizedBox(height: 12),
            enter(1, traffic),
            const SizedBox(height: 12),
            enter(
              2,
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: ping),
                  const SizedBox(width: 12),
                  Expanded(child: history),
                ],
              ),
            ),
          ]
        : [
            enter(0, hero),
            const SizedBox(height: 12),
            enter(1, ping),
            const SizedBox(height: 12),
            enter(2, traffic),
            const SizedBox(height: 12),
            enter(3, history),
          ];

    if (isDesktopHost) {
      return AppListView(padding: EdgeInsets.zero, children: column);
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: column,
    );
  }
}

class _SessionHero extends StatelessWidget {
  const _SessionHero({required this.state, required this.t});

  final AppState state;
  final AppStrings t;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final profile = state.selectedProfile;
    final status = state.vpnStatus;
    final connected = status == VpnUiStatus.connected;
    final connecting = status == VpnUiStatus.connecting;
    final (label, color) = switch (status) {
      VpnUiStatus.connected => (t.vpnOn, scheme.statusConnected),
      VpnUiStatus.connecting => (
        state.reconnecting ? t.reconnecting : t.connecting,
        scheme.statusConnecting,
      ),
      VpnUiStatus.error => (t.error, scheme.error),
      VpnUiStatus.disconnected => (t.vpnOff, scheme.statusDisconnected),
    };
    final ping = profile == null ? null : state.displayPing(profile.id);
    final uptime = state.connectedAt == null || !connected
        ? '—'
        : TrafficFormat.clock(DateTime.now().difference(state.connectedAt!));
    final node = profile == null
        ? '—'
        : DisplayLabels.node(profile, unnamed: t.unnamedServer);
    final note = connected
        ? state.exitIpChecking
              ? t.exitIpChecking
              : (state.exitIp == null || state.exitIp!.isEmpty)
              ? t.tunnelVerified
              : '${t.exitIp} ${state.exitIp}'
        : null;

    return Container(
      decoration: BoxDecoration(
        color: connected
            ? color.withValues(alpha: 0.05)
            : scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(AppTheme.radius),
        border: Border.all(
          color: connected || connecting
              ? color.withValues(alpha: 0.30)
              : scheme.outlineVariant,
        ),
      ),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              StatusPulse(
                color: color,
                connecting: connecting,
                connected: connected,
                compact: true,
              ),
              const SizedBox(width: 6),
              Expanded(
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
              Text(
                '${t.dashUptime.toUpperCase()} ',
                style: AppType.mono(
                  size: 9.5,
                  weight: FontWeight.w700,
                  color: scheme.onSurfaceVariant,
                  letterSpacing: 0.8,
                ),
              ),
              Text(
                uptime,
                style: AppType.mono(
                  size: 11,
                  weight: FontWeight.w600,
                  color: scheme.onSurface,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              CountryFlagIcon(iso: profile?.countryCode, size: 15, radius: 4),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  node,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w500,
                    fontSize: 12.5,
                  ),
                ),
              ),
              if (note != null) ...[
                const SizedBox(width: 6),
                if (connected &&
                    !state.exitIpChecking &&
                    (state.exitIp?.isNotEmpty ?? false) &&
                    (state.exitCountryCode?.isNotEmpty ?? false)) ...[
                  CountryFlagIcon(
                    iso: state.exitCountryCode,
                    size: 12,
                    radius: 3,
                  ),
                  const SizedBox(width: 4),
                ],
                Flexible(
                  child: Text(
                    '\u00b7 $note',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppType.mono(
                      size: 10,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ],
          ),
          if (connected && ping != null && ping >= 1000) ...[
            const SizedBox(height: 4),
            Text(
              t.dashSlowTunnel,
              style: AppType.mono(size: 10, color: scheme.statusWarn),
            ),
          ],
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 10),
            child: Divider(height: 1),
          ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: ValueListenableBuilder<TrafficTick>(
                  valueListenable: state.traffic,
                  builder: (context, tick, _) => _RateStat(
                    caption: t.dashDownload,
                    color: scheme.statusConnected,
                    bps: tick.rxBps,
                    peak: _peakBps(tick.samples),
                    icon: Icons.download_rounded,
                  ),
                ),
              ),
              const _StatDivider(),
              Expanded(
                child: ValueListenableBuilder<TrafficTick>(
                  valueListenable: state.traffic,
                  builder: (context, tick, _) => _RateStat(
                    caption: t.dashUpload,
                    color: scheme.primary,
                    bps: tick.txBps,
                    peak: _peakBps(tick.samples),
                    icon: Icons.upload_rounded,
                  ),
                ),
              ),
              const _StatDivider(),
              Expanded(
                child: _MetricStat(
                  caption: t.dashNodePing,
                  value: ping == null ? '\u2014' : t.ms(ping),
                  color: scheme.pingColor(ping),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _StatDivider extends StatelessWidget {
  const _StatDivider();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 1,
      height: 30,
      margin: const EdgeInsets.symmetric(horizontal: 10),
      color: Theme.of(context).colorScheme.outlineVariant,
    );
  }
}

/// Label above, tabular mono number below, and a 2 px meter underneath.
class _RateStat extends StatelessWidget {
  const _RateStat({
    required this.caption,
    required this.color,
    required this.bps,
    required this.peak,
    required this.icon,
  });

  final String caption;
  final Color color;
  final int bps;
  final int peak;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fill = peak <= 0 ? 0.0 : (bps / peak).clamp(0.0, 1.0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Icon(icon, size: 11, color: color),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                caption.toUpperCase(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppType.mono(
                  size: 9.5,
                  weight: FontWeight.w700,
                  color: scheme.onSurfaceVariant,
                  letterSpacing: 0.8,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 3),
        LiveRateLabel(
          bps: bps,
          style: AppType.mono(
            size: 16,
            weight: FontWeight.w700,
            color: color,
            height: 1.1,
            letterSpacing: -0.4,
          ),
        ),
        const SizedBox(height: 5),
        _ThinMeter(fill: fill, color: color),
      ],
    );
  }
}

class _MetricStat extends StatelessWidget {
  const _MetricStat({
    required this.caption,
    required this.value,
    required this.color,
  });

  final String caption;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          caption.toUpperCase(),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppType.mono(
            size: 9.5,
            weight: FontWeight.w700,
            color: scheme.onSurfaceVariant,
            letterSpacing: 0.8,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppType.mono(
            size: 16,
            weight: FontWeight.w700,
            color: color,
            height: 1.1,
            letterSpacing: -0.4,
          ),
        ),
      ],
    );
  }
}

/// 2 px hairline meter: reads as a sparkline, not as a Material progress bar.
class _ThinMeter extends StatelessWidget {
  const _ThinMeter({required this.fill, required this.color});

  final double fill;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.disableAnimationsOf(context);
    final track = Theme.of(context).colorScheme.outlineVariant;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: fill.clamp(0.0, 1.0)),
      duration: reduce ? Duration.zero : const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
      builder: (context, value, _) {
        // Container + alignment gives the fill loose constraints, so the
        // FractionallySizedBox can size itself; a bare Stack collapsed the
        // fill to zero height and the meter vanished.
        return Container(
          height: 2,
          color: track,
          alignment: Alignment.centerLeft,
          child: FractionallySizedBox(
            widthFactor: value <= 0 ? 0.0 : value,
            heightFactor: 1,
            child: ColoredBox(color: color),
          ),
        );
      },
    );
  }
}

int _peakBps(List<TrafficSample> samples) {
  var peak = 0;
  for (final s in samples) {
    peak = math.max(peak, math.max(s.rxBps, s.txBps));
  }
  return peak;
}

class _TrafficCard extends StatelessWidget {
  const _TrafficCard({required this.state, required this.t});

  final AppState state;
  final AppStrings t;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final live = state.vpnStatus == VpnUiStatus.connected;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    t.dashTraffic,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Icon(
                  Icons.download_rounded,
                  size: 14,
                  color: scheme.statusConnected,
                ),
                const SizedBox(width: 4),
                Icon(Icons.upload_rounded, size: 14, color: scheme.primary),
              ],
            ),
            const SizedBox(height: 10),
            ValueListenableBuilder<TrafficTick>(
              valueListenable: state.traffic,
              builder: (context, tick, _) {
                final empty = tick.samples.length < 2;
                return Stack(
                  alignment: Alignment.center,
                  children: [
                    TrafficChart(samples: tick.samples, live: live && !empty),
                    if (empty)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 24),
                        child: Text(
                          t.dashTrafficEmpty,
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _PingCard extends StatelessWidget {
  const _PingCard({required this.state, required this.t});

  final AppState state;
  final AppStrings t;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final pending = state.pingPendingIds;
    final measured = <int?>[];
    final fastest = <(Profile, int)>[];
    for (final p in state.profiles) {
      final inFlight = state.pinging && pending.contains(p.id);
      if (inFlight && !state.pings.containsKey(p.id)) continue;
      if (!state.pings.containsKey(p.id)) continue;
      final ms = state.displayPing(p.id);
      measured.add(ms);
      if (ms != null) fastest.add((p, ms));
    }
    fastest.sort((a, b) => a.$2.compareTo(b.$2));
    final hist = PingHistogram.fromPings(measured);
    final labels = t.isRu ? PingHistogram.labelsRu : PingHistogram.labelsEn;
    final done = state.pinging
        ? state.pingDoneCount
        : state.profiles.length - pending.length;
    final through = state.pingMethod == PingMethod.through;
    final anyTcp = state.profiles.any((p) => state.isTcpDisplayPing(p.id));
    final batchTcp = state.pinging ? state.pingViaTcp : anyTcp;
    final subtitle = state.pinging
        ? () {
            final total = state.pingTargetCount > 0
                ? state.pingTargetCount
                : state.profiles.length;
            final bits = <String>[
              t.dashPingProgress(done.clamp(0, total), total),
              t.pingProgressAlive(state.pingAliveCount),
              PingProgressBanner.formatDuration(state.pingElapsed),
            ];
            final eta = state.pingEta;
            if (eta != null) {
              bits.add(
                t.pingProgressEta(PingProgressBanner.formatDuration(eta)),
              );
            }
            final phase = t.pingProgressPhase(state.pingPhase);
            if (phase.isNotEmpty) bits.add(phase);
            return bits.join(' · ');
          }()
        : hist.isEmpty
        ? null
        : t.dashPingAlive(fastest.length, measured.length);
    final methodHint = batchTcp
        ? t.pingMethodTcp
        : through
        ? t.pingMethodThrough
        : t.dashPingDirect;
    final showSlowHint =
        !state.pinging &&
        fastest.isNotEmpty &&
        fastest.first.$2 >= 1000 &&
        state.vpnStatus == VpnUiStatus.connected &&
        through &&
        !batchTcp;
    final limit = isDesktopHost ? 6 : 4;
    final top = fastest.take(limit).toList();

    return Card(
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    t.dashPingChart,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: state.canPingNow
                      ? () => state.pingServers(interactive: true)
                      : null,
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 150),
                    child: state.pinging
                        ? SizedBox(
                            key: const ValueKey('busy'),
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Theme.of(context).colorScheme.primary,
                            ),
                          )
                        : Text(t.pingNow, key: const ValueKey('idle')),
                  ),
                ),
              ],
            ),
            if (subtitle != null || state.profiles.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  [
                    ?subtitle,
                    if (state.profiles.isNotEmpty) methodHint,
                  ].join(' · '),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            if (showSlowHint)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  t.dashSlowTunnel,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.statusWarn,
                  ),
                ),
              ),
            if (through && state.vpnStatus == VpnUiStatus.connected)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.info_outline_rounded,
                      size: 14,
                      color: scheme.statusWarn,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        t.pingConnectedTcpNote,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            AnimatedSize(
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOutCubic,
              child: hist.isEmpty && !state.pinging
                  ? SizedBox(
                      height: 96,
                      child: Center(
                        child: Text(
                          t.dashPingEmptyHint,
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (hist.total > 0)
                          PingHistogramChart(histogram: hist, labels: labels),
                        if (state.pinging && hist.isEmpty)
                          PingProgressBanner(
                            state: state,
                            dense: true,
                            margin: const EdgeInsets.symmetric(vertical: 8),
                          ),
                        if (top.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          Text(
                            t.dashBestServers,
                            style: theme.textTheme.labelMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 4),
                          for (final row in top)
                            _PingLeaderTile(
                              profile: row.$1,
                              ms: row.$2,
                              t: t,
                              selected: row.$1.id == state.selectedProfileId,
                              tcp: state.isTcpDisplayPing(row.$1.id),
                            ),
                        ],
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PingLeaderTile extends StatelessWidget {
  const _PingLeaderTile({
    required this.profile,
    required this.ms,
    required this.t,
    required this.selected,
    this.tcp = false,
  });

  final Profile profile;
  final int ms;
  final AppStrings t;
  final bool selected;
  final bool tcp;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          CountryFlagIcon(iso: profile.countryCode, size: 22, radius: 5),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              DisplayLabels.node(profile, unnamed: t.unnamedServer),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ),
          const SizedBox(width: 8),
          if (tcp) ...[
            Text(
              'TCP',
              style: theme.textTheme.labelSmall?.copyWith(
                color: scheme.onSurfaceVariant,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.3,
              ),
            ),
            const SizedBox(width: 4),
          ],
          Text(
            t.ms(ms),
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w700,
              color: scheme.pingColor(ms),
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

class _HistoryCard extends StatelessWidget {
  const _HistoryCard({required this.state, required this.t});

  final AppState state;
  final AppStrings t;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final rows = state.sessionHistory.take(20).toList();
    var maxBytes = 1;
    for (final r in rows) {
      maxBytes = math.max(maxBytes, r.totalBytes);
    }
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 8, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      t.dashHistory,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (rows.isNotEmpty)
                    TextButton(
                      onPressed: state.clearSessionHistory,
                      child: Text(t.dashClearHistory),
                    ),
                ],
              ),
            ),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 160),
              child: rows.isEmpty
                  ? Padding(
                      key: const ValueKey('empty'),
                      padding: const EdgeInsets.fromLTRB(0, 24, 6, 28),
                      child: Text(
                        t.dashHistoryEmpty,
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    )
                  : Column(
                      key: ValueKey(rows.length),
                      children: [
                        for (var i = 0; i < rows.length; i++)
                          _HistoryTile(
                            record: rows[i],
                            t: t,
                            share: rows[i].totalBytes / maxBytes,
                          ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HistoryTile extends StatelessWidget {
  const _HistoryTile({
    required this.record,
    required this.t,
    required this.share,
  });

  final SessionRecord record;
  final AppStrings t;
  final double share;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final when = DateTime.fromMillisecondsSinceEpoch(record.startMs);
    final stamp =
        '${when.year}-${when.month.toString().padLeft(2, '0')}-${when.day.toString().padLeft(2, '0')} '
        '${when.hour.toString().padLeft(2, '0')}:${when.minute.toString().padLeft(2, '0')}';
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 4, 8, 8),
      child: Row(
        children: [
          CountryFlagIcon(iso: record.countryCode, size: 28, radius: 6),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  record.nodeName.isEmpty ? t.unnamedServer : record.nodeName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${TrafficFormat.clock(record.duration)} · ${TrafficFormat.bytes(record.totalBytes)}'
                  '${record.protocol.isEmpty ? '' : ' · ${record.protocol}'}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 6),
                DashMeter(
                  fill: share.clamp(0.04, 1),
                  color: scheme.primary.withValues(alpha: 0.7),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Text(
            stamp,
            style: theme.textTheme.labelMedium?.copyWith(
              color: scheme.onSurfaceVariant,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}
