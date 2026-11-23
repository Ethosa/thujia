import 'package:flutter/material.dart';
import 'package:vpn_mastery/utils/ping_histogram.dart';
import 'package:vpn_mastery/theme/app_theme.dart';
import 'package:vpn_mastery/theme/status_colors.dart';

/// Latency distribution as IDE-style meter rows: label, thin meter, count.
/// Replaces the tall blocky bar chart, which ate 120 px to say four numbers.
class PingHistogramChart extends StatelessWidget {
  const PingHistogramChart({
    super.key,
    required this.histogram,
    required this.labels,
  });

  final PingHistogram histogram;
  final List<String> labels;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final maxCount = histogram.maxCount < 1 ? 1 : histogram.maxCount;
    final colors = [
      scheme.statusConnected,
      scheme.statusConnected.withValues(alpha: 0.72),
      scheme.statusConnecting,
      scheme.statusWarn,
      scheme.statusMuted,
    ];
    final reduce = MediaQuery.disableAnimationsOf(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < histogram.counts.length && i < labels.length; i++)
          Padding(
            padding: EdgeInsets.only(top: i == 0 ? 0 : 5),
            child: Row(
              children: [
                SizedBox(
                  width: 50,
                  child: Text(
                    labels[i],
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppType.mono(
                      size: 9.5,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
                // A capped meter keeps the distribution readable on a wide
                // window instead of stretching a 4 px line across the card.
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 280),
                      child: _Meter(
                        factor: (histogram.counts[i] / maxCount).clamp(0.0, 1.0),
                        color: colors[i % colors.length],
                        track: scheme.outlineVariant,
                        reduce: reduce,
                      ),
                    ),
                  ),
                ),
                SizedBox(
                  width: 26,
                  child: Text(
                    '${histogram.counts[i]}',
                    textAlign: TextAlign.right,
                    style: AppType.mono(
                      size: 10,
                      weight: FontWeight.w700,
                      color: histogram.counts[i] == 0
                          ? scheme.onSurfaceVariant
                          : colors[i % colors.length],
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _Meter extends StatelessWidget {
  const _Meter({
    required this.factor,
    required this.color,
    required this.track,
    required this.reduce,
  });

  final double factor;
  final Color color;
  final Color track;
  final bool reduce;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: factor),
      duration: reduce ? Duration.zero : const Duration(milliseconds: 480),
      curve: Curves.easeOutCubic,
      builder: (context, value, _) {
        // Container + alignment gives the fill loose constraints, so the
        // FractionallySizedBox can size itself; a bare Stack collapsed the
        // fill to zero height and the coloured part vanished.
        return Container(
          height: 5,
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
