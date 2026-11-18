import 'package:flutter/material.dart';
import 'package:vpn_mastery/utils/traffic_format.dart';

/// Staggered fade + rise for dashboard sections.
class DashEnter extends StatelessWidget {
  const DashEnter({
    super.key,
    required this.animation,
    required this.index,
    required this.child,
  });

  final Animation<double> animation;
  final int index;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    final start = (index * 0.09).clamp(0.0, 0.55);
    final curved = CurvedAnimation(
      parent: animation,
      curve: Interval(
        start,
        (start + 0.5).clamp(0.0, 1.0),
        curve: Curves.easeOutCubic,
      ),
    );
    return FadeTransition(
      opacity: curved,
      child: SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0, 0.07),
          end: Offset.zero,
        ).animate(curved),
        child: child,
      ),
    );
  }
}

/// Horizontal throughput bar that eases toward [fill] (0–1).
class DashMeter extends StatelessWidget {
  const DashMeter({
    super.key,
    required this.fill,
    required this.color,
  });

  final double fill;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.disableAnimationsOf(context);
    final track = Theme.of(context).colorScheme.surfaceContainerHighest;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: fill.clamp(0.0, 1.0)),
      duration: reduce
          ? Duration.zero
          : const Duration(milliseconds: 520),
      curve: Curves.easeOutCubic,
      builder: (context, value, _) {
        return ClipRRect(
          borderRadius: BorderRadius.circular(99),
          child: SizedBox(
            height: 5,
            child: ColoredBox(
              color: track,
              child: Align(
                alignment: Alignment.centerLeft,
                child: FractionallySizedBox(
                  widthFactor: value < 0.03 ? 0.03 : value,
                  child: ColoredBox(color: color),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Cross-fades rate labels when the formatted string changes.
class LiveRateLabel extends StatelessWidget {
  const LiveRateLabel({
    super.key,
    required this.bps,
    required this.style,
  });

  final int bps;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.disableAnimationsOf(context);
    final text = TrafficFormat.bytesPerSec(bps);
    if (reduce) {
      return Text(text, style: style);
    }
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 280),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (child, anim) {
        return FadeTransition(
          opacity: anim,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, 0.35),
              end: Offset.zero,
            ).animate(anim),
            child: child,
          ),
        );
      },
      child: Text(text, key: ValueKey(text), style: style),
    );
  }
}
