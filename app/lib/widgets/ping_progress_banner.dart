import 'package:flutter/material.dart';
import 'package:vpn_mastery/services/app_state.dart';
import 'package:vpn_mastery/services/ping_service.dart';

/// Compact banner: bar + done/total + elapsed + ETA + phase.
class PingProgressBanner extends StatelessWidget {
  const PingProgressBanner({
    super.key,
    required this.state,
    this.dense = false,
    this.margin = const EdgeInsets.fromLTRB(16, 8, 16, 0),
  });

  final AppState state;
  final bool dense;
  final EdgeInsetsGeometry margin;

  static String formatDuration(Duration d) {
    final s = d.inSeconds.clamp(0, 359999);
    final m = s ~/ 60;
    final r = s % 60;
    if (m >= 60) {
      final h = m ~/ 60;
      final mm = m % 60;
      return '$h:${mm.toString().padLeft(2, '0')}:${r.toString().padLeft(2, '0')}';
    }
    return '$m:${r.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    if (!state.pinging || state.pingTargetCount <= 0) {
      return const SizedBox.shrink();
    }
    final t = state.t;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final done = state.pingDoneCount;
    final total = state.pingTargetCount;
    final alive = state.pingAliveCount;
    final frac = state.pingProgressFraction.clamp(0.0, 1.0);
    final aliveFrac = total > 0 ? (alive / total).clamp(0.0, 1.0) : 0.0;
    final aliveColor = theme.brightness == Brightness.dark
        ? const Color(0xFF54D98C)
        : const Color(0xFF1B873B);
    final elapsed = formatDuration(state.pingElapsed);
    final eta = state.pingEta;
    final etaText = eta == null ? null : t.pingProgressEta(formatDuration(eta));
    final method = state.pingMethod == PingMethod.through && !state.pingViaTcp
        ? t.pingMethodThrough
        : t.pingMethodTcp;
    final phase = t.pingProgressPhase(state.pingPhase);
    final parts = <String>[
      t.dashPingProgress(done, total),
      t.pingProgressAlive(alive),
      elapsed,
      ?etaText,
      method,
      if (phase.isNotEmpty) phase,
    ];

    return Padding(
      padding: margin,
      child: Material(
        color: scheme.secondaryContainer.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(10),
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            dense ? 10 : 12,
            dense ? 8 : 10,
            dense ? 10 : 12,
            dense ? 8 : 10,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: SizedBox(
                  height: dense ? 4 : 5,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      ColoredBox(color: scheme.surfaceContainerHighest),
                      FractionallySizedBox(
                        alignment: Alignment.centerLeft,
                        widthFactor: frac,
                        child: ColoredBox(
                          color: scheme.primary.withValues(alpha: 0.55),
                        ),
                      ),
                      FractionallySizedBox(
                        alignment: Alignment.centerLeft,
                        widthFactor: aliveFrac,
                        child: ColoredBox(color: aliveColor),
                      ),
                    ],
                  ),
                ),
              ),
              SizedBox(height: dense ? 6 : 8),
              Text(
                parts.join(' · '),
                maxLines: dense ? 1 : 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: scheme.onSecondaryContainer,
                  fontWeight: FontWeight.w600,
                  height: 1.25,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Spinner on one server row while that server is still in the ping batch.
class PingPendingMark extends StatelessWidget {
  const PingPendingMark({super.key, this.size = 14});

  final double size;

  @override
  Widget build(BuildContext context) {
    // Every pending row shows one: keep each spinner repainting its own 14 px
    // box instead of dirtying the whole row boundary 60 times a second.
    return RepaintBoundary(
      child: SizedBox(
        width: size,
        height: size,
        child: CircularProgressIndicator(
          strokeWidth: 2,
          color: Theme.of(context).colorScheme.primary,
        ),
      ),
    );
  }
}
