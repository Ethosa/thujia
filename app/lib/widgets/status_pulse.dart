import 'package:flutter/material.dart';

/// Status dot. Rings only while connecting; idle/connected stay static.
class StatusPulse extends StatelessWidget {
  const StatusPulse({
    super.key,
    required this.color,
    required this.connecting,
    required this.connected,
    this.compact = false,
    this.busy = false,
  });

  final Color color;
  final bool connecting;
  final bool connected;
  final bool compact;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.disableAnimationsOf(context);
    final size = (compact ? 10.0 : 12.0) + (connected ? 1.0 : 0.0);
    final box = compact ? 28.0 : 36.0;

    if (busy) {
      return SizedBox(
        width: box,
        height: box,
        child: Center(
          child: SizedBox(
            width: compact ? 16 : 18,
            height: compact ? 16 : 18,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: color,
            ),
          ),
        ),
      );
    }

    final dot = DecoratedBox(
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
      ),
      child: SizedBox(width: size, height: size),
    );

    if (connecting && !reduce) {
      return RepaintBoundary(
        child: SizedBox(
          width: box,
          height: box,
          child: _ConnectingRings(color: color, size: size, child: dot),
        ),
      );
    }

    return SizedBox(
      width: box,
      height: box,
      child: Center(child: dot),
    );
  }
}

class _ConnectingRings extends StatefulWidget {
  const _ConnectingRings({
    required this.color,
    required this.size,
    required this.child,
  });

  final Color color;
  final double size;
  final Widget child;

  @override
  State<_ConnectingRings> createState() => _ConnectingRingsState();
}

class _ConnectingRingsState extends State<_ConnectingRings>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        return Stack(
          alignment: Alignment.center,
          children: [
            for (var i = 0; i < 2; i++)
              _ring(i),
            child!,
          ],
        );
      },
      child: widget.child,
    );
  }

  Widget _ring(int i) {
    final t = (_controller.value + i * 0.5) % 1.0;
    final scale = 1 + t * 1.4;
    final opacity = (1 - t).clamp(0.0, 1.0);
    return Transform.scale(
      scale: scale,
      child: Opacity(
        opacity: opacity * 0.5,
        child: Container(
          width: widget.size,
          height: widget.size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: widget.color, width: 1.4),
          ),
        ),
      ),
    );
  }
}
