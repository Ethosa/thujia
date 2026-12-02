import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:vpn_mastery/models/traffic_tick.dart';
import 'package:vpn_mastery/theme/status_colors.dart';

/// Align [from] onto [to.length] and lerp each value.
List<double> lerpBpsSeries(List<double> from, List<double> to, double t) {
  final k = t.clamp(0.0, 1.0);
  if (to.isEmpty) {
    return [for (final v in from) v * (1 - k)];
  }
  if (from.isEmpty) {
    return [for (final v in to) v * k];
  }
  final src = resampleSeries(from, to.length);
  return [for (var i = 0; i < to.length; i++) src[i] + (to[i] - src[i]) * k];
}

List<double> resampleSeries(List<double> src, int n) {
  if (n <= 0) return const [];
  if (src.isEmpty) return List<double>.filled(n, 0);
  if (src.length == n) return src;
  if (n == 1) return [src.last];
  return [
    for (var i = 0; i < n; i++) _sampleAt(src, i * (src.length - 1) / (n - 1)),
  ];
}

double _sampleAt(List<double> src, double x) {
  if (src.length == 1) return src.first;
  final lo = x.floor().clamp(0, src.length - 1);
  final hi = math.min(lo + 1, src.length - 1);
  final f = x - lo;
  return src[lo] + (src[hi] - src[lo]) * f;
}

Path smoothLine(List<Offset> pts) {
  final path = Path();
  if (pts.isEmpty) return path;
  if (pts.length == 1) {
    path.moveTo(pts.first.dx, pts.first.dy);
    return path;
  }
  path.moveTo(pts.first.dx, pts.first.dy);
  for (var i = 0; i < pts.length - 1; i++) {
    final p0 = pts[i == 0 ? 0 : i - 1];
    final p1 = pts[i];
    final p2 = pts[i + 1];
    final p3 = pts[i + 2 < pts.length ? i + 2 : i + 1];
    final c1 = Offset(p1.dx + (p2.dx - p0.dx) / 6, p1.dy + (p2.dy - p0.dy) / 6);
    final c2 = Offset(p2.dx - (p3.dx - p1.dx) / 6, p2.dy - (p3.dy - p1.dy) / 6);
    path.cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, p2.dx, p2.dy);
  }
  return path;
}

class TrafficChart extends StatefulWidget {
  const TrafficChart({
    super.key,
    required this.samples,
    this.height = 132,
    this.live = false,
  });

  final List<TrafficSample> samples;
  final double height;
  final bool live;

  @override
  State<TrafficChart> createState() => _TrafficChartState();
}

class _TrafficChartState extends State<TrafficChart>
    with TickerProviderStateMixin {
  late final AnimationController _morph;
  late final AnimationController _pulse;
  List<double> _fromRx = const [];
  List<double> _fromTx = const [];
  List<double> _toRx = const [];
  List<double> _toTx = const [];
  double _fromMax = 1;
  double _toMax = 1;

  @override
  void initState() {
    super.initState();
    _morph = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 480),
    );
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    );
    _capture(widget.samples, instant: true);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncPulse();
  }

  @override
  void didUpdateWidget(covariant TrafficChart old) {
    super.didUpdateWidget(old);
    if (!identical(old.samples, widget.samples)) {
      // A 1 Hz zero-traffic sample changes only the list identity. Animating
      // 600 points into 600 identical points every second kept a phone GPU
      // busy for most of each frame; snap flat windows instead.
      final oldLast = old.samples.isEmpty ? null : old.samples.last;
      final newLast = widget.samples.isEmpty ? null : widget.samples.last;
      final flat =
          oldLast != null &&
          newLast != null &&
          oldLast.rxBps == newLast.rxBps &&
          oldLast.txBps == newLast.txBps;
      _capture(
        widget.samples,
        instant: flat || MediaQuery.disableAnimationsOf(context),
      );
      _syncPulse();
    }
    if (old.live != widget.live) _syncPulse();
  }

  void _syncPulse() {
    final reduce = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    // The idle "breathing" wave used to repeat forever even with no data at
    // all: constant 60 fps repaints on a dashboard nobody was watching.
    final flowing =
        widget.live && widget.samples.any((s) => s.rxBps > 0 || s.txBps > 0);
    if (!reduce && flowing) {
      if (!_pulse.isAnimating) _pulse.repeat();
    } else {
      _pulse
        ..stop()
        ..value = 0;
    }
  }

  void _capture(List<TrafficSample> samples, {required bool instant}) {
    _fromRx = _displayRx();
    _fromTx = _displayTx();
    _fromMax = math.max(_displayMax(), 1);
    _toRx = [for (final s in samples) s.rxBps.toDouble()];
    _toTx = [for (final s in samples) s.txBps.toDouble()];
    var peak = 1.0;
    for (final s in samples) {
      peak = math.max(peak, math.max(s.rxBps, s.txBps).toDouble());
    }
    _toMax = peak;
    if (instant) {
      _fromRx = _toRx;
      _fromTx = _toTx;
      _fromMax = _toMax;
      _morph.value = 1;
    } else {
      _morph.forward(from: 0);
    }
  }

  List<double> _displayRx() => lerpBpsSeries(_fromRx, _toRx, _morph.value);

  List<double> _displayTx() => lerpBpsSeries(_fromTx, _toTx, _morph.value);

  double _displayMax() =>
      _fromMax +
      (_toMax - _fromMax) * Curves.easeOutCubic.transform(_morph.value);

  @override
  void dispose() {
    _morph.dispose();
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return RepaintBoundary(
      child: SizedBox(
        height: widget.height,
        width: double.infinity,
        child: AnimatedBuilder(
          animation: Listenable.merge([_morph, _pulse]),
          builder: (context, _) {
            final rx = _displayRx();
            final tx = _displayTx();
            if (rx.length < 2) {
              return _IdleWave(
                pulse: _pulse.value,
                color: scheme.outline.withValues(alpha: 0.45),
                fill: scheme.primary.withValues(alpha: 0.07),
              );
            }
            return CustomPaint(
              painter: _TrafficPainter(
                rx: rx,
                tx: tx,
                maxBps: math.max(_displayMax(), 1),
                pulse: _pulse.value,
                live: widget.live,
                down: scheme.statusConnected,
                up: scheme.primary,
                grid: scheme.outline.withValues(alpha: 0.14),
                fillDown: scheme.statusConnected,
                fillUp: scheme.primary,
              ),
            );
          },
        ),
      ),
    );
  }
}

class _IdleWave extends StatelessWidget {
  const _IdleWave({
    required this.pulse,
    required this.color,
    required this.fill,
  });

  final double pulse;
  final Color color;
  final Color fill;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: _IdlePainter(phase: pulse, color: color, fill: fill),
    );
  }
}

class _IdlePainter extends CustomPainter {
  _IdlePainter({required this.phase, required this.color, required this.fill});

  final double phase;
  final Color color;
  final Color fill;

  @override
  void paint(Canvas canvas, Size size) {
    final pts = <Offset>[];
    const n = 36;
    for (var i = 0; i < n; i++) {
      final x = size.width * i / (n - 1);
      final y =
          size.height * 0.55 +
          math.sin(i * 0.38 + phase * math.pi * 2) * size.height * 0.12;
      pts.add(Offset(x, y));
    }
    final line = smoothLine(pts);
    final area = Path.from(line)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(area, Paint()..color = fill);
    canvas.drawPath(
      line,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(covariant _IdlePainter old) =>
      old.phase != phase || old.color != color;
}

class _TrafficPainter extends CustomPainter {
  _TrafficPainter({
    required this.rx,
    required this.tx,
    required this.maxBps,
    required this.pulse,
    required this.live,
    required this.down,
    required this.up,
    required this.grid,
    required this.fillDown,
    required this.fillUp,
  });

  final List<double> rx;
  final List<double> tx;
  final double maxBps;
  final double pulse;
  final bool live;
  final Color down;
  final Color up;
  final Color grid;
  final Color fillDown;
  final Color fillUp;

  @override
  void paint(Canvas canvas, Size size) {
    final gridPaint = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (var i = 1; i < 4; i++) {
      final y = size.height * i / 4;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    List<Offset> pts(List<double> series) {
      final last = series.length - 1;
      return [
        for (var i = 0; i < series.length; i++)
          Offset(
            size.width * i / last,
            size.height * (1 - (series[i] / maxBps).clamp(0.0, 1.0)),
          ),
      ];
    }

    void series(List<double> values, Color stroke, Color wash) {
      if (values.length < 2) return;
      final offsets = pts(values);
      final line = smoothLine(offsets);
      final area = Path.from(line)
        ..lineTo(size.width, size.height)
        ..lineTo(0, size.height)
        ..close();
      canvas.drawPath(
        area,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              wash.withValues(alpha: 0.28),
              wash.withValues(alpha: 0.02),
            ],
          ).createShader(Offset.zero & size),
      );
      canvas.drawPath(
        line,
        Paint()
          ..color = stroke
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..strokeJoin = StrokeJoin.round
          ..strokeCap = StrokeCap.round,
      );
      if (live) {
        final head = offsets.last;
        final glow = 0.28 + 0.22 * (0.5 + 0.5 * math.sin(pulse * math.pi * 2));
        canvas.drawCircle(
          head,
          9,
          Paint()
            ..color = stroke.withValues(alpha: glow)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7),
        );
        canvas.drawCircle(head, 3.4, Paint()..color = stroke);
      }
    }

    series(rx, down, fillDown);
    series(tx, up, fillUp);
  }

  @override
  bool shouldRepaint(covariant _TrafficPainter old) =>
      old.rx != rx ||
      old.tx != tx ||
      old.maxBps != maxBps ||
      old.pulse != pulse ||
      old.live != live ||
      old.down != down ||
      old.up != up;
}
