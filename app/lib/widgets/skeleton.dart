import 'package:flutter/material.dart';

/// A calm pulse shared by every skeleton placeholder on screen.
class SkeletonPulse extends StatefulWidget {
  const SkeletonPulse({super.key, required this.child});

  final Widget child;

  @override
  State<SkeletonPulse> createState() => _SkeletonPulseState();
}

class _SkeletonPulseState extends State<SkeletonPulse>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c;

  @override
  void initState() {
    super.initState();
    _c = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return widget.child;
    return AnimatedBuilder(
      animation: _c,
      child: widget.child,
      builder: (context, child) {
        return Opacity(opacity: 0.45 + _c.value * 0.35, child: child);
      },
    );
  }
}

class SkeletonBox extends StatelessWidget {
  const SkeletonBox({super.key, this.width, this.height = 12, this.radius = 6});

  final double? width;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(radius),
      ),
    );
  }
}

/// Phone home placeholder: header, hero card, search row and node rows.
class HomeSkeleton extends StatelessWidget {
  const HomeSkeleton({super.key, this.compact = false});

  final bool compact;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final pad = compact ? 8.0 : 16.0;
    return SkeletonPulse(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(pad, compact ? 6 : 12, pad, 0),
            child: Row(
              children: [
                const SkeletonBox(width: 104, height: 22, radius: 7),
                const Spacer(),
                for (var i = 0; i < 3; i++) ...[
                  const SkeletonBox(width: 34, height: 34, radius: 17),
                  const SizedBox(width: 8),
                ],
              ],
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(pad, 14, pad, 0),
            child: Container(
              height: compact ? 118 : 150,
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(14),
              ),
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SkeletonBox(width: 150, height: 16),
                  const SizedBox(height: 10),
                  const SkeletonBox(width: 210, height: 11),
                  const Spacer(),
                  Row(
                    children: [
                      const SkeletonBox(width: 40, height: 28, radius: 14),
                      const Spacer(),
                      const SkeletonBox(width: 48, height: 30, radius: 15),
                    ],
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(pad, 12, pad, 8),
            child: Row(
              children: [
                const SkeletonBox(width: 92, height: 26, radius: 13),
                const SizedBox(width: 8),
                const SkeletonBox(width: 74, height: 26, radius: 13),
                const Spacer(),
                const SkeletonBox(width: 74, height: 20, radius: 6),
              ],
            ),
          ),
          Expanded(
            child: ListView.separated(
              physics: const NeverScrollableScrollPhysics(),
              padding: EdgeInsets.fromLTRB(pad, 0, pad, 16),
              itemCount: 9,
              separatorBuilder: (_, _) => const SizedBox(height: 6),
              itemBuilder: (_, _) => Container(
                height: 52,
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(9),
                ),
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  children: [
                    const SkeletonBox(width: 22, height: 22, radius: 6),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SkeletonBox(width: 160, height: 11),
                          SizedBox(height: 6),
                          SkeletonBox(width: 96, height: 8),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    const SkeletonBox(width: 34, height: 10),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
