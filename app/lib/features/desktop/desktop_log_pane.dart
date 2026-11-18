import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:vpn_mastery/services/app_state.dart';
import 'package:vpn_mastery/theme/status_colors.dart';
import 'package:vpn_mastery/widgets/desktop_metrics.dart';
import 'package:vpn_mastery/widgets/desktop_scroll.dart';
import 'package:vpn_mastery/widgets/log_view.dart';
import 'package:vpn_mastery/widgets/ui_feedback.dart';

const _kLogPoll = Duration(seconds: 2);
const _kVisibleLines = 300;
const _kMinLogHeight = 96.0;
const _kMaxLogHeight = 480.0;

class DesktopLogPane extends StatefulWidget {
  const DesktopLogPane({super.key});

  @override
  State<DesktopLogPane> createState() => _DesktopLogPaneState();
}

class _DesktopLogPaneState extends State<DesktopLogPane> {
  final _scroll = ScrollController();
  Timer? _timer;
  var _raw = '';
  List<ParsedLogLine> _lines = const [];
  var _errors = 0;
  var _warns = 0;
  var _auto = true;
  var _stickToEnd = true;
  var _open = false;
  var _wrap = true;
  var _dragging = false;
  var _height = 200.0;
  var _heightReady = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_heightReady) return;
    _heightReady = true;
    _height = AppStateScope.read(context).desktopLogHeight.toDouble();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _reload();
    });
    _timer = Timer.periodic(_kLogPoll, (_) {
      if (_auto && _open && mounted) _reload();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    final state = AppStateScope.read(context);
    try {
      final text = await state.bridge.getDiagLogTail(_kVisibleLines);
      if (!mounted || text == _raw) return;
      final rows = text.split('\n');
      var errors = 0;
      var warns = 0;
      final parsed = <ParsedLogLine>[];
      for (final row in rows) {
        if (row.trim().isEmpty) continue;
        final line = parseLogLine(row);
        parsed.add(line);
        if (line.isError) errors++;
        if (line.isWarn) warns++;
      }
      setState(() {
        _raw = text;
        _lines = parsed;
        _errors = errors;
        _warns = warns;
      });
      if (_stickToEnd) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!_scroll.hasClients) return;
          _scroll.jumpTo(_scroll.position.maxScrollExtent);
        });
      }
    } catch (_) {}
  }

  Future<void> _clear() async {
    await AppStateScope.read(context).bridge.clearDiagLogs();
    await _reload();
  }

  Future<void> _copy() async {
    final text = _lines.map((e) => e.raw).join('\n');
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    showAppSnack(context, AppStateScope.read(context).t.diagCopied);
  }

  void _onResize(DragUpdateDetails d) {
    setState(() {
      _height = (_height - d.delta.dy).clamp(_kMinLogHeight, _kMaxLogHeight);
    });
  }

  void _onResizeEnd(DragEndDetails _) {
    unawaited(AppStateScope.read(context).setDesktopLogHeight(_height.round()));
    setState(() => _dragging = false);
  }

  @override
  Widget build(BuildContext context) {
    final t = AppStateScope.read(context).t;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final icon = desktopIconSize(context, 18);
    final errors = _errors;
    final warns = _warns;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_open)
          _ResizeHandle(
            tooltip: t.logResize,
            dragging: _dragging,
            onStart: () => setState(() => _dragging = true),
            onUpdate: _onResize,
            onEnd: _onResizeEnd,
          )
        else
          Divider(height: 1, color: scheme.outline.withValues(alpha: 0.12)),
        Material(
          color: scheme.surfaceContainerLow,
          child: SizedBox(
            height: 36,
            child: Row(
              children: [
                Expanded(
                  child: InkWell(
                    onTap: () {
                      setState(() => _open = !_open);
                      if (_open) _reload();
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Row(
                        children: [
                          Icon(
                            _open
                                ? Icons.expand_more_rounded
                                : Icons.chevron_right_rounded,
                            size: icon,
                            color: scheme.onSurfaceVariant,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            t.navLogs,
                            style: theme.textTheme.labelLarge?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          if (errors > 0) ...[
                            const SizedBox(width: 8),
                            _CountChip(label: '$errors', color: scheme.error),
                          ],
                          if (warns > 0) ...[
                            const SizedBox(width: 6),
                            _CountChip(
                              label: '$warns',
                              color: scheme.statusWarn,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
                if (_open) ...[
                  IconButton(
                    tooltip: t.logAutoRefresh,
                    visualDensity: VisualDensity.compact,
                    isSelected: _auto,
                    onPressed: () => setState(() => _auto = !_auto),
                    icon: Icon(Icons.sync_disabled_rounded, size: icon),
                    selectedIcon: Icon(
                      Icons.sync_rounded,
                      size: icon,
                      color: scheme.primary,
                    ),
                  ),
                  IconButton(
                    tooltip: t.logWrap,
                    visualDensity: VisualDensity.compact,
                    isSelected: _wrap,
                    onPressed: () => setState(() => _wrap = !_wrap),
                    icon: Icon(Icons.wrap_text_rounded, size: icon),
                    selectedIcon: Icon(
                      Icons.wrap_text_rounded,
                      size: icon,
                      color: scheme.primary,
                    ),
                  ),
                  IconButton(
                    tooltip: t.diagCopy,
                    visualDensity: VisualDensity.compact,
                    onPressed: _lines.isEmpty ? null : _copy,
                    icon: Icon(Icons.copy_rounded, size: icon),
                  ),
                  IconButton(
                    tooltip: t.diagRefresh,
                    visualDensity: VisualDensity.compact,
                    onPressed: _reload,
                    icon: Icon(Icons.refresh_rounded, size: icon),
                  ),
                  IconButton(
                    tooltip: t.diagClear,
                    visualDensity: VisualDensity.compact,
                    onPressed: _clear,
                    icon: Icon(Icons.delete_outline_rounded, size: icon),
                  ),
                ],
              ],
            ),
          ),
        ),
        AnimatedSize(
          duration: _dragging
              ? Duration.zero
              : const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: _open
              ? SizedBox(
                  height: _height,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerLowest,
                      border: Border(
                        top: BorderSide(
                          color: scheme.outline.withValues(alpha: 0.08),
                        ),
                      ),
                    ),
                    child: _raw.trim().isEmpty
                        ? Center(
                            child: Text(
                              t.diagEmpty,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: scheme.statusMuted,
                              ),
                            ),
                          )
                        : SelectionArea(
                            child: NotificationListener<ScrollNotification>(
                              onNotification: (n) {
                                if (n is ScrollUpdateNotification &&
                                    _scroll.hasClients) {
                                  final pos = _scroll.position;
                                  _stickToEnd =
                                      pos.pixels >= pos.maxScrollExtent - 32;
                                }
                                return false;
                              },
                              child: AppListViewBuilder(
                                controller: _scroll,
                                padding: const EdgeInsets.fromLTRB(
                                  12,
                                  8,
                                  12,
                                  10,
                                ),
                                itemCount: _lines.length,
                                addAutomaticKeepAlives: false,
                                itemBuilder: (_, i) =>
                                    LogLineView(line: _lines[i], wrap: _wrap),
                              ),
                            ),
                          ),
                  ),
                )
              : const SizedBox(width: double.infinity),
        ),
      ],
    );
  }
}

class _CountChip extends StatelessWidget {
  const _CountChip({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: color,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _ResizeHandle extends StatelessWidget {
  const _ResizeHandle({
    required this.tooltip,
    required this.dragging,
    required this.onStart,
    required this.onUpdate,
    required this.onEnd,
  });

  final String tooltip;
  final bool dragging;
  final VoidCallback onStart;
  final GestureDragUpdateCallback onUpdate;
  final GestureDragEndCallback onEnd;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = dragging ? scheme.primary : scheme.outline;
    return Tooltip(
      message: tooltip,
      waitDuration: const Duration(milliseconds: 600),
      child: MouseRegion(
        cursor: SystemMouseCursors.resizeRow,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onVerticalDragStart: (_) => onStart(),
          onVerticalDragUpdate: onUpdate,
          onVerticalDragEnd: onEnd,
          child: SizedBox(
            height: 10,
            width: double.infinity,
            child: Center(
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 120),
                width: dragging ? 48 : 36,
                height: 3,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: dragging ? 0.9 : 0.5),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
