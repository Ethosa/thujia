import 'dart:ui';

import 'package:flutter/material.dart';

const _kBlurIn = Duration(milliseconds: 340);
const _kBlurOut = Duration(milliseconds: 280);

/// Keeps layout; eases a Gaussian blur in and out when [enabled] changes.
class SensitiveBlur extends StatefulWidget {
  const SensitiveBlur({
    super.key,
    required this.enabled,
    required this.child,
    this.sigma = 8.5,
  });

  final bool enabled;
  final Widget child;
  final double sigma;

  @override
  State<SensitiveBlur> createState() => _SensitiveBlurState();
}

class _SensitiveBlurState extends State<SensitiveBlur>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c;

  @override
  void initState() {
    super.initState();
    _c = AnimationController(
      vsync: this,
      duration: _kBlurIn,
      reverseDuration: _kBlurOut,
      value: widget.enabled ? 1 : 0,
    );
  }

  @override
  void didUpdateWidget(SensitiveBlur oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.enabled == widget.enabled) return;
    _c.duration = _kBlurIn;
    _c.reverseDuration = _kBlurOut;
    if (widget.enabled) {
      _c.forward();
    } else {
      _c.reverse();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      child: widget.child,
      builder: (context, child) {
        final t = Curves.easeInOutCubic.transform(_c.value);
        if (t <= 0.001) return child!;
        // Steady state keeps rebuilding on every parent notification: reuse the
        // native filter instead of allocating a new one per build.
        final settled = t >= 0.999;
        final filter = settled
            ? _settledFilters.putIfAbsent(
                widget.sigma,
                () => ImageFilter.blur(
                  sigmaX: widget.sigma,
                  sigmaY: widget.sigma,
                  tileMode: TileMode.clamp,
                ),
              )
            : ImageFilter.blur(
                sigmaX: widget.sigma * t,
                sigmaY: widget.sigma * t,
                tileMode: TileMode.clamp,
              );
        return IgnorePointer(
          ignoring: widget.enabled || t > 0.08,
          child: ClipRect(
            child: ImageFiltered(imageFilter: filter, child: child),
          ),
        );
      },
    );
  }
}

/// Steady-state blur filters, keyed by sigma (one or two distinct values).
final _settledFilters = <double, ImageFilter>{};
