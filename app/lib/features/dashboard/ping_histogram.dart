import 'package:flutter/material.dart';
import 'package:vpn_mastery/theme/status_colors.dart';
import 'package:vpn_mastery/utils/ping_histogram.dart';

class PingHistogramChart extends StatelessWidget {
  const PingHistogramChart({
    super.key,
    required this.histogram,
    required this.labels,
    this.height = 96,
  });

  final PingHistogram histogram;
  final List<String> labels;
  final double height;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final theme = Theme.of(context);
    final maxCount = histogram.maxCount < 1 ? 1 : histogram.maxCount;
    final colors = [
      scheme.statusConnected,
      scheme.statusConnected.withValues(alpha: 0.78),
      scheme.statusConnecting,
      scheme.statusWarn,
      scheme.statusMuted,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: height,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < histogram.counts.length; i++) ...[
                if (i > 0) const SizedBox(width: 8),
                Expanded(
                  child: _PingBar(
                    count: histogram.counts[i],
                    maxCount: maxCount,
                    color: colors[i % colors.length],
                    track: scheme.surfaceContainerHighest,
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            for (var i = 0; i < labels.length; i++)
              Expanded(
                child: Column(
                  children: [
                    Text(
                      '${histogram.counts[i]}',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        fontFeatures: const [FontFeature.tabularFigures()],
                        color: scheme.onSurface,
                      ),
                    ),
                    Text(
                      labels[i],
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _PingBar extends StatelessWidget {
  const _PingBar({
    required this.count,
    required this.maxCount,
    required this.color,
    required this.track,
  });

  final int count;
  final int maxCount;
  final Color color;
  final Color track;

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.disableAnimationsOf(context);
    final factor = (count / maxCount).clamp(0.0, 1.0);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: factor),
      duration: reduce
          ? Duration.zero
          : const Duration(milliseconds: 560),
      curve: Curves.easeOutCubic,
      builder: (context, value, _) {
        return DecoratedBox(
          decoration: BoxDecoration(
            color: track,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Align(
            alignment: Alignment.bottomCenter,
            child: FractionallySizedBox(
              heightFactor: value < 0.02 && count > 0 ? 0.02 : value,
              widthFactor: 1,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  color: color,
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
