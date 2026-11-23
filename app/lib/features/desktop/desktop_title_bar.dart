import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:vpn_mastery/platform/host.dart';
import 'package:vpn_mastery/platform/windows_host.dart';
import 'package:vpn_mastery/services/app_state.dart';
import 'package:vpn_mastery/theme/app_theme.dart';
import 'package:vpn_mastery/features/desktop/desktop_nav.dart';
import 'package:vpn_mastery/widgets/desktop_narrow.dart';

class DesktopTitleBar extends StatelessWidget {
  const DesktopTitleBar({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final theme = Theme.of(context);
    final t = AppStateScope.of(context).t;
    return Material(
      color: scheme.surfaceContainerLow,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(color: scheme.outline.withValues(alpha: 0.16)),
          ),
        ),
        child: SizedBox(
          height: kDesktopTitleBarHeight,
          child: Row(
            children: [
              Expanded(
                child: _CaptionDragArea(
                  child: Padding(
                    padding: const EdgeInsets.only(left: 16),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Row(
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(6),
                            child: Image.asset(
                              'assets/icon/thujia.png',
                              width: 18,
                              height: 18,
                              fit: BoxFit.cover,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            t.appName,
                            style: theme.textTheme.labelLarge?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              // Command palette affordance: clickable, with the shortcut hint.
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: _PaletteButton(tooltip: t.commandPaletteOpen),
              ),
              if (isWindowsHost)
                ValueListenableBuilder<bool>(
                  valueListenable: WindowsHost.maximized,
                  builder: (context, maxed, _) {
                    return Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _CaptionButton(
                          tooltip: t.windowMinimize,
                          icon: Icons.remove_rounded,
                          onPressed: WindowsHost.minimize,
                        ),
                        _CaptionButton(
                          tooltip: maxed ? t.windowRestore : t.windowMaximize,
                          icon: maxed
                              ? Icons.filter_none_rounded
                              : Icons.crop_square_rounded,
                          onPressed: WindowsHost.toggleMaximize,
                        ),
                        _CaptionButton(
                          tooltip: t.windowClose,
                          icon: Icons.close_rounded,
                          hover: scheme.error,
                          hoverFg: scheme.onError,
                          onPressed: WindowsHost.closeWindow,
                        ),
                      ],
                    );
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PaletteButton extends StatefulWidget {
  const _PaletteButton({required this.tooltip});

  final String tooltip;

  @override
  State<_PaletteButton> createState() => _PaletteButtonState();
}

class _PaletteButtonState extends State<_PaletteButton> {
  var _over = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final mac = defaultTargetPlatform == TargetPlatform.macOS;
    return MouseRegion(
      onEnter: (_) => setState(() => _over = true),
      onExit: (_) => setState(() => _over = false),
      child: Tooltip(
        message: widget.tooltip,
        waitDuration: const Duration(milliseconds: 400),
        child: GestureDetector(
          onTap: DesktopNavDispatch.openPalette,
          child: Container(
            height: 22,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            decoration: BoxDecoration(
              color: _over
                  ? scheme.onSurface.withValues(alpha: 0.07)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(5),
              border: Border.all(color: scheme.outlineVariant),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.search_rounded,
                  size: 12,
                  color: scheme.onSurfaceVariant,
                ),
                const SizedBox(width: 5),
                Text(
                  mac ? '⌘K' : 'Ctrl K',
                  style: AppType.mono(
                    size: 9.5,
                    weight: FontWeight.w600,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CaptionDragArea extends StatefulWidget {
  const _CaptionDragArea({required this.child});

  final Widget child;

  @override
  State<_CaptionDragArea> createState() => _CaptionDragAreaState();
}

class _CaptionDragAreaState extends State<_CaptionDragArea> {
  DateTime? _lastDown;

  void _onDown(PointerDownEvent e) {
    if (e.kind != PointerDeviceKind.mouse) return;
    if (e.buttons & kPrimaryMouseButton == 0) return;
    final now = DateTime.now();
    final prev = _lastDown;
    _lastDown = now;
    if (!isWindowsHost) return;
    if (prev != null &&
        now.difference(prev) < const Duration(milliseconds: 400)) {
      _lastDown = null;
      unawaited(WindowsHost.toggleMaximize());
      return;
    }
    unawaited(WindowsHost.startDrag());
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: _onDown,
      child: widget.child,
    );
  }
}

class _CaptionButton extends StatefulWidget {
  const _CaptionButton({
    required this.icon,
    required this.onPressed,
    required this.tooltip,
    this.hover,
    this.hoverFg,
  });

  final IconData icon;
  final VoidCallback onPressed;
  final String tooltip;
  final Color? hover;
  final Color? hoverFg;

  @override
  State<_CaptionButton> createState() => _CaptionButtonState();
}

class _CaptionButtonState extends State<_CaptionButton> {
  var _over = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final bg = _over
        ? (widget.hover ?? scheme.onSurface.withValues(alpha: 0.08))
        : Colors.transparent;
    final fg = _over && widget.hoverFg != null
        ? widget.hoverFg!
        : scheme.onSurfaceVariant;
    return MouseRegion(
      onEnter: (_) => setState(() => _over = true),
      onExit: (_) => setState(() => _over = false),
      child: Tooltip(
        message: widget.tooltip,
        waitDuration: const Duration(milliseconds: 500),
        child: GestureDetector(
          onTap: widget.onPressed,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            width: kDesktopCaptionButtonsWidth / 3,
            height: kDesktopTitleBarHeight,
            color: bg,
            child: Icon(widget.icon, size: 16, color: fg),
          ),
        ),
      ),
    );
  }
}
