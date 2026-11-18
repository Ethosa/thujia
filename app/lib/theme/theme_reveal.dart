import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:vpn_mastery/platform/host.dart';

/// Circular reveal when switching theme / palette (Telegram-style).
class ThemeReveal extends StatefulWidget {
  const ThemeReveal({super.key, required this.child});

  final Widget child;

  static Future<void> play(
    BuildContext context, {
    required Offset globalOrigin,
    required VoidCallback apply,
    double startRadius = 18,
    Color? wash,
  }) {
    final state = context.findAncestorStateOfType<_ThemeRevealState>();
    if (state == null) {
      apply();
      return Future.value();
    }
    return state.play(
      globalOrigin: globalOrigin,
      apply: apply,
      startRadius: startRadius,
      wash: wash,
    );
  }

  @override
  State<ThemeReveal> createState() => _ThemeRevealState();
}

class _ThemeRevealState extends State<ThemeReveal>
    with SingleTickerProviderStateMixin {
  final _boundaryKey = GlobalKey();
  late final AnimationController _controller;

  ui.Image? _shot;
  Offset _origin = Offset.zero;
  double _startRadius = 18;
  Color? _wash;
  var _busy = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 620),
    )..addStatusListener((status) {
        if (status == AnimationStatus.completed) {
          _shot?.dispose();
          _shot = null;
          if (mounted) setState(() {});
        }
      });
  }

  @override
  void dispose() {
    _shot?.dispose();
    _controller.dispose();
    super.dispose();
  }

  Future<void> play({
    required Offset globalOrigin,
    required VoidCallback apply,
    required double startRadius,
    Color? wash,
  }) async {
    if (_busy) return;
    if (!mounted || MediaQuery.disableAnimationsOf(context)) {
      apply();
      return;
    }

    final box = _boundaryKey.currentContext?.findRenderObject() as RenderBox?;
    final boundary = _boundaryKey.currentContext?.findRenderObject()
        as RenderRepaintBoundary?;
    if (box == null || boundary == null || !box.hasSize) {
      apply();
      return;
    }

    _busy = true;
    var applied = false;
    try {
      // Desktop windows are larger — keep the snapshot lighter.
      final maxRatio = isDesktopHost ? 1.75 : 2.5;
      final ratio = MediaQuery.devicePixelRatioOf(context)
          .clamp(1.0, maxRatio)
          .toDouble();
      final shot = await boundary.toImage(pixelRatio: ratio);
      if (!mounted) {
        shot.dispose();
        apply();
        return;
      }
      _shot?.dispose();
      _shot = shot;
      _origin = box.globalToLocal(globalOrigin);
      _startRadius = startRadius;
      _wash = wash;
      _controller.duration = wash != null
          ? Duration(milliseconds: isDesktopHost ? 860 : 780)
          : Duration(milliseconds: isDesktopHost ? 640 : 560);
      _controller.value = 0;
      setState(() {});
      await WidgetsBinding.instance.endOfFrame;
      apply();
      applied = true;
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      await _controller.forward(from: 0);
    } catch (_) {
      if (!applied) apply();
    } finally {
      _busy = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        RepaintBoundary(
          key: _boundaryKey,
          child: widget.child,
        ),
        if (_shot != null)
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedBuilder(
                animation: _controller,
                builder: (context, _) {
                  final size = MediaQuery.sizeOf(context);
                  final maxR = _maxReach(_origin, size);
                  final t = Curves.easeOutCubic.transform(_controller.value);
                  // Cover fully until the animation starts, then punch from the tap.
                  final radius = !_controller.isAnimating &&
                          _controller.value == 0
                      ? 0.0
                      : ui.lerpDouble(_startRadius, maxR, t)!;
                  return CustomPaint(
                    painter: _RevealPainter(
                      image: _shot!,
                      origin: _origin,
                      radius: radius,
                      progress: t,
                      wash: _wash,
                    ),
                  );
                },
              ),
            ),
          ),
      ],
    );
  }

  double _maxReach(Offset origin, Size size) {
    final corners = <Offset>[
      Offset.zero,
      Offset(size.width, 0),
      Offset(0, size.height),
      Offset(size.width, size.height),
    ];
    var max = 0.0;
    for (final c in corners) {
      max = math.max(max, (c - origin).distance);
    }
    return max + 8;
  }
}

class _RevealPainter extends CustomPainter {
  const _RevealPainter({
    required this.image,
    required this.origin,
    required this.radius,
    required this.progress,
    this.wash,
  });

  final ui.Image image;
  final Offset origin;
  final double radius;
  final double progress;
  final Color? wash;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.saveLayer(rect, Paint());
    paintImage(
      canvas: canvas,
      rect: rect,
      image: image,
      fit: BoxFit.fill,
      filterQuality: FilterQuality.medium,
    );
    canvas.drawCircle(
      origin,
      radius,
      Paint()
        ..isAntiAlias = true
        ..blendMode = BlendMode.dstOut,
    );
    canvas.restore();

    final color = wash;
    if (color == null || radius <= 0) return;
    // Hold the new color in the hole, then dissolve so the theme shows through.
    final fade = ((progress - 0.42) / 0.58).clamp(0.0, 1.0);
    final fillAlpha = 0.82 * (1.0 - Curves.easeIn.transform(fade));
    if (fillAlpha > 0.02) {
      canvas.drawCircle(
        origin,
        radius,
        Paint()
          ..isAntiAlias = true
          ..color = color.withValues(alpha: fillAlpha),
      );
    }
    final ringAlpha = 0.95 * (1.0 - progress);
    if (ringAlpha > 0.04) {
      canvas.drawCircle(
        origin,
        radius,
        Paint()
          ..isAntiAlias = true
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3.5
          ..color = color.withValues(alpha: ringAlpha),
      );
    }
  }

  @override
  bool shouldRepaint(_RevealPainter old) =>
      old.image != image ||
      old.origin != origin ||
      old.radius != radius ||
      old.progress != progress ||
      old.wash != wash;
}
