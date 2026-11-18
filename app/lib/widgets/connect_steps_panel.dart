import 'package:flutter/material.dart';
import 'package:vpn_mastery/l10n/app_strings.dart';
import 'package:vpn_mastery/services/connect_trace.dart';
import 'package:vpn_mastery/theme/status_colors.dart';

/// Fixed-height stepper + capped log. Dots/connectors/lines animate in place.
class ConnectStepsPanel extends StatelessWidget {
  const ConnectStepsPanel({
    super.key,
    required this.t,
    required this.trace,
    required this.compact,
    required this.onToggle,
    this.failedHint,
    this.showHide = true,
    this.showLogs = true,
  });

  final AppStrings t;
  final ConnectTrace trace;
  final bool compact;
  final VoidCallback onToggle;
  final String? failedHint;
  final bool showHide;
  final bool showLogs;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final reduce = MediaQuery.disableAnimationsOf(context);
    final headline = _headline();
    final column = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: AnimatedSwitcher(
                duration: reduce
                    ? Duration.zero
                    : const Duration(milliseconds: 240),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeInCubic,
                transitionBuilder: (child, anim) {
                  return FadeTransition(
                    opacity: anim,
                    child: SlideTransition(
                      position: Tween<Offset>(
                        begin: const Offset(0, 0.2),
                        end: Offset.zero,
                      ).animate(anim),
                      child: child,
                    ),
                  );
                },
                child: Text(
                  headline,
                  key: ValueKey(headline),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: trace.failedId != null
                        ? scheme.error
                        : scheme.onSurface,
                  ),
                ),
              ),
            ),
            if (showHide)
              IconButton(
                tooltip: t.connectStepsHide,
                visualDensity: VisualDensity.compact,
                iconSize: 20,
                onPressed: onToggle,
                icon: const Icon(Icons.expand_less_rounded),
              ),
          ],
        ),
        SizedBox(
          height: compact ? 52 : 58,
          child: _Stepper(t: t, trace: trace, compact: compact),
        ),
        if (showLogs && trace.lines.isNotEmpty) ...[
          const SizedBox(height: 6),
          for (var i = 0; i < trace.lines.length; i++)
            _LogRow(
              key: ValueKey('${trace.lines[i].tag}|${trace.lines[i].text}'),
              index: i + 1,
              line: trace.lines[i],
            ),
        ],
        if (failedHint != null &&
            failedHint!.isNotEmpty &&
            (trace.lines.isEmpty || trace.lines.last.text != failedHint))
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              failedHint!,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelSmall?.copyWith(color: scheme.error),
            ),
          ),
      ],
    );
    if (reduce) return column;
    return TweenAnimationBuilder<double>(
      key: ValueKey('panel-${trace.coreLabel}-${trace.host}'),
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
      builder: (context, t, child) {
        return Opacity(
          opacity: t,
          child: Transform.translate(
            offset: Offset(0, 10 * (1 - t)),
            child: child,
          ),
        );
      },
      child: column,
    );
  }

  String _headline() {
    if (trace.failedId != null) {
      return t.connectHeadlineFailed(_label(trace.failedId!));
    }
    if (trace.allDone) return t.connectHeadlineReady;
    final id =
        trace.activeId ??
        (trace.isSmart ? ConnectStepId.probe : ConnectStepId.start);
    return switch (id) {
      ConnectStepId.probe => t.connectHeadlineProbe,
      ConnectStepId.pick => t.connectHeadlinePick,
      ConnectStepId.start => t.connectHeadlineStart(trace.coreLabel),
      ConnectStepId.handshake => t.connectHeadlineWait(
        trace.coreLabel,
        t.connectStepLink,
      ),
      ConnectStepId.ready =>
        trace.isSmart ? t.connectHeadlineVerify : t.connectHeadlineReady,
    };
  }

  String _label(ConnectStepId id) => switch (id) {
    ConnectStepId.probe => t.connectStepProbe,
    ConnectStepId.pick => t.connectStepPick,
    ConnectStepId.start => trace.coreLabel,
    ConnectStepId.handshake => t.connectStepLink,
    ConnectStepId.ready =>
      trace.isSmart ? t.connectStepVerify : t.connectStepReady,
  };
}

class _LogRow extends StatelessWidget {
  const _LogRow({super.key, required this.index, required this.line});

  final int index;
  final ConnectLogLine line;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final reduce = MediaQuery.disableAnimationsOf(context);
    final color = switch (line.kind) {
      ConnectLogKind.ok => scheme.statusConnected,
      ConnectLogKind.wait => scheme.primary,
      ConnectLogKind.error => scheme.error,
      ConnectLogKind.info => scheme.onSurface,
    };
    final row = Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 18,
            height: 18,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: scheme.primary.withValues(alpha: 0.18),
              shape: BoxShape.circle,
            ),
            child: Text(
              '$index',
              style: TextStyle(
                color: scheme.primary,
                fontSize: 10,
                fontWeight: FontWeight.w700,
                height: 1,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: '[${line.tag}] ',
                    style: TextStyle(
                      color: scheme.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  TextSpan(text: line.text),
                ],
              ),
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                color: color,
                height: 1.3,
              ),
            ),
          ),
        ],
      ),
    );
    if (reduce) return row;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 340),
      curve: Curves.easeOutCubic,
      builder: (context, t, child) {
        return Opacity(
          opacity: t,
          child: Transform.translate(
            offset: Offset(12 * (1 - t), 6 * (1 - t)),
            child: child,
          ),
        );
      },
      child: row,
    );
  }
}

class _Stepper extends StatelessWidget {
  const _Stepper({required this.t, required this.trace, required this.compact});

  final AppStrings t;
  final ConnectTrace trace;
  final bool compact;

  static const _dot = 22.0;
  static const _bar = 2.0;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ids = [for (final s in trace.steps) s.id];
    final n = ids.length;
    return LayoutBuilder(
      builder: (context, constraints) {
        final col = constraints.maxWidth / n;
        return Stack(
          clipBehavior: Clip.none,
          children: [
            for (var i = 0; i < n - 1; i++)
              Positioned(
                left: col * i + col / 2 + _dot / 2,
                width: (col - _dot).clamp(0.0, double.infinity),
                top: (_dot - _bar) / 2,
                height: _bar,
                child: _Connector(phase: trace.step(ids[i]).phase),
              ),
            Row(
              children: [
                for (var i = 0; i < n; i++)
                  Expanded(
                    child: Column(
                      children: [
                        SizedBox(
                          height: _dot,
                          child: Center(
                            child: _Dot(phase: trace.step(ids[i]).phase),
                          ),
                        ),
                        const SizedBox(height: 4),
                        AnimatedDefaultTextStyle(
                          duration: const Duration(milliseconds: 240),
                          curve: Curves.easeOutCubic,
                          style: TextStyle(
                            fontSize: compact ? 9 : 10,
                            fontWeight: FontWeight.w700,
                            color: _labelColor(scheme, ids[i]),
                          ),
                          child: Text(
                            _short(ids[i]),
                            textAlign: TextAlign.center,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ],
        );
      },
    );
  }

  String _short(ConnectStepId id) => switch (id) {
    ConnectStepId.probe => t.connectStepProbe,
    ConnectStepId.pick => t.connectStepPick,
    ConnectStepId.start => trace.coreLabel,
    ConnectStepId.handshake => t.connectStepLink,
    ConnectStepId.ready =>
      trace.isSmart ? t.connectStepVerify : t.connectStepReady,
  };

  Color _labelColor(ColorScheme scheme, ConnectStepId id) {
    final phase = trace.step(id).phase;
    return switch (phase) {
      ConnectStepPhase.done => scheme.statusConnected,
      ConnectStepPhase.active => scheme.primary,
      ConnectStepPhase.failed => scheme.error,
      ConnectStepPhase.pending => scheme.statusMuted,
    };
  }
}

class _Connector extends StatelessWidget {
  const _Connector({required this.phase});

  final ConnectStepPhase phase;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final reduce = MediaQuery.disableAnimationsOf(context);
    final fill = switch (phase) {
      ConnectStepPhase.done => scheme.statusConnected.withValues(alpha: 0.9),
      ConnectStepPhase.active => scheme.primary.withValues(alpha: 0.85),
      ConnectStepPhase.failed => scheme.error.withValues(alpha: 0.8),
      ConnectStepPhase.pending => Colors.transparent,
    };
    final target = switch (phase) {
      ConnectStepPhase.done ||
      ConnectStepPhase.failed ||
      ConnectStepPhase.active => 1.0,
      ConnectStepPhase.pending => 0.0,
    };
    Widget bar(double factor) {
      return Stack(
        fit: StackFit.expand,
        children: [
          ColoredBox(color: scheme.outline.withValues(alpha: 0.28)),
          Align(
            alignment: Alignment.centerLeft,
            child: FractionallySizedBox(
              widthFactor: factor,
              heightFactor: 1,
              child: ColoredBox(color: fill),
            ),
          ),
        ],
      );
    }

    if (reduce) return bar(target);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: target),
      duration: const Duration(milliseconds: 420),
      curve: Curves.easeOutCubic,
      builder: (context, v, _) => bar(v),
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot({required this.phase});

  final ConnectStepPhase phase;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final reduce = MediaQuery.disableAnimationsOf(context);
    final (bg, fg, icon) = switch (phase) {
      ConnectStepPhase.done => (
        scheme.statusConnected,
        scheme.onPrimary,
        Icons.check_rounded,
      ),
      ConnectStepPhase.active => (scheme.primary, scheme.onPrimary, null),
      ConnectStepPhase.failed => (
        scheme.error,
        scheme.onError,
        Icons.close_rounded,
      ),
      ConnectStepPhase.pending => (
        scheme.surfaceContainerHighest,
        scheme.statusMuted,
        null,
      ),
    };
    final inner = AnimatedContainer(
      duration: reduce ? Duration.zero : const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
      width: 22,
      height: 22,
      decoration: BoxDecoration(
        color: bg,
        shape: BoxShape.circle,
        border: phase == ConnectStepPhase.pending
            ? Border.all(color: scheme.outline.withValues(alpha: 0.45))
            : null,
      ),
      alignment: Alignment.center,
      child: AnimatedSwitcher(
        duration: reduce ? Duration.zero : const Duration(milliseconds: 220),
        switchInCurve: Curves.easeOutBack,
        transitionBuilder: (child, anim) {
          return ScaleTransition(
            scale: anim,
            child: FadeTransition(opacity: anim, child: child),
          );
        },
        child: icon != null
            ? Icon(icon, key: ValueKey(icon), size: 14, color: fg)
            : phase == ConnectStepPhase.active
            ? Container(
                key: const ValueKey('pulse-core'),
                width: 8,
                height: 8,
                decoration: BoxDecoration(color: fg, shape: BoxShape.circle),
              )
            : const SizedBox(key: ValueKey('empty'), width: 8, height: 8),
      ),
    );
    if (phase == ConnectStepPhase.active && !reduce) {
      return _ActivePulse(color: scheme.primary, child: inner);
    }
    return inner;
  }
}

class _ActivePulse extends StatefulWidget {
  const _ActivePulse({required this.color, required this.child});

  final Color color;
  final Widget child;

  @override
  State<_ActivePulse> createState() => _ActivePulseState();
}

class _ActivePulseState extends State<_ActivePulse>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: SizedBox(
        width: 22,
        height: 22,
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, child) {
            final t = _controller.value;
            final scale = 1 + (t * 0.55);
            final opacity = (1 - t).clamp(0.0, 1.0);
            return Stack(
              alignment: Alignment.center,
              clipBehavior: Clip.none,
              children: [
                Transform.scale(
                  scale: scale,
                  child: Opacity(
                    opacity: opacity * 0.45,
                    child: Container(
                      width: 22,
                      height: 22,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: widget.color, width: 1.5),
                      ),
                    ),
                  ),
                ),
                child!,
              ],
            );
          },
          child: widget.child,
        ),
      ),
    );
  }
}
