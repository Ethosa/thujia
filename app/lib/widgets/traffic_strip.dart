import 'package:flutter/material.dart';
import 'package:vpn_mastery/models/traffic_tick.dart';
import 'package:vpn_mastery/services/app_state.dart';
import 'package:vpn_mastery/theme/status_colors.dart';
import 'package:vpn_mastery/utils/traffic_format.dart';

/// Live ↓/↑ rates and session total with Material icons (not text arrows).
class TrafficStrip extends StatelessWidget {
  const TrafficStrip({
    super.key,
    required this.rxBps,
    required this.txBps,
    this.rxTotal,
    this.txTotal,
    this.compact = false,
    this.alignment = Alignment.centerLeft,
  });

  final int rxBps;
  final int txBps;
  final int? rxTotal;
  final int? txTotal;
  final bool compact;
  final Alignment alignment;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final down = TrafficFormat.bytesPerSec(rxBps);
    final up = TrafficFormat.bytesPerSec(txBps);
    final total = TrafficFormat.sessionTotal(rxTotal: rxTotal, txTotal: txTotal);
    final iconSize = compact ? 13.0 : 14.0;
    final style = Theme.of(context).textTheme.labelSmall?.copyWith(
      color: scheme.onSurfaceVariant,
      fontFeatures: const [FontFeature.tabularFigures()],
      height: 1,
      leadingDistribution: TextLeadingDistribution.even,
    );

    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: alignment,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _Stat(
            icon: Icons.download_rounded,
            iconColor: scheme.statusConnected,
            label: down,
            style: style,
            iconSize: iconSize,
          ),
          SizedBox(width: compact ? 8 : 12),
          _Stat(
            icon: Icons.upload_rounded,
            iconColor: scheme.primary,
            label: up,
            style: style,
            iconSize: iconSize,
          ),
          if (total != null) ...[
            SizedBox(width: compact ? 8 : 12),
            _Stat(
              icon: Icons.data_usage_rounded,
              iconColor: scheme.onSurfaceVariant,
              label: total,
              style: style,
              iconSize: iconSize,
            ),
          ],
        ],
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({
    required this.icon,
    required this.iconColor,
    required this.label,
    required this.style,
    required this.iconSize,
  });

  final IconData icon;
  final Color iconColor;
  final String label;
  final TextStyle? style;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: iconSize, color: iconColor),
        const SizedBox(width: 3),
        Text(label, style: style),
      ],
    );
  }
}

/// Reads [AppState.traffic] so 1 Hz updates do not rebuild the home tree.
class LiveTrafficStrip extends StatelessWidget {
  const LiveTrafficStrip({
    super.key,
    this.compact = false,
    this.alignment = Alignment.centerLeft,
  });

  final bool compact;
  final Alignment alignment;

  @override
  Widget build(BuildContext context) {
    final listenable = AppStateScope.read(context).traffic;
    return ValueListenableBuilder<TrafficTick>(
      valueListenable: listenable,
      builder: (context, tick, _) {
        return TrafficStrip(
          rxBps: tick.rxBps,
          txBps: tick.txBps,
          rxTotal: tick.rxTotal,
          txTotal: tick.txTotal,
          compact: compact,
          alignment: alignment,
        );
      },
    );
  }
}
