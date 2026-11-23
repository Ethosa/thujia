import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:vpn_mastery/theme/app_theme.dart';

/// One entry of the command palette.
class AppCommand {
  AppCommand({
    required this.label,
    required this.run,
    this.section,
    this.hint,
    this.icon,
    this.keywords = const [],
  });

  final String label;

  /// Group caption, e.g. "Навигация". Rendered as an upper-case mono header.
  final String? section;
  final String? hint;
  final IconData? icon;

  /// Extra words the fuzzy matcher should see (shortcuts, synonyms).
  final List<String> keywords;
  final VoidCallback run;
}

/// Desktop command palette: Ctrl/⌘ + K, type to filter, Enter to run.
Future<void> showCommandPalette(
  BuildContext context, {
  required List<AppCommand> commands,
  required String hint,
  required String emptyLabel,
}) {
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.45),
    builder: (_) => _CommandPaletteDialog(
      commands: commands,
      hint: hint,
      emptyLabel: emptyLabel,
    ),
  );
}

class _CommandPaletteDialog extends StatefulWidget {
  const _CommandPaletteDialog({
    required this.commands,
    required this.hint,
    required this.emptyLabel,
  });

  final List<AppCommand> commands;
  final String hint;
  final String emptyLabel;

  @override
  State<_CommandPaletteDialog> createState() => _CommandPaletteDialogState();
}

class _CommandPaletteDialogState extends State<_CommandPaletteDialog> {
  final _controller = TextEditingController();
  var _query = '';
  var _index = 0;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  List<AppCommand> get _matches => _filter(widget.commands, _query);

  static List<AppCommand> _filter(List<AppCommand> all, String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return all;
    final hits = <(int, AppCommand)>[];
    for (final c in all) {
      final haystack = [
        c.label,
        c.section ?? '',
        c.hint ?? '',
        ...c.keywords,
      ].join(' ').toLowerCase();
      if (!haystack.contains(q)) continue;
      // Prefix hits first, then substring hits, keeping the source order.
      hits.add((c.label.toLowerCase().startsWith(q) ? 0 : 1, c));
    }
    hits.sort((a, b) => a.$1.compareTo(b.$1));
    return [for (final h in hits) h.$2];
  }

  void _move(int delta) {
    final n = _matches.length;
    if (n == 0) return;
    setState(() => _index = (_index + delta) % n);
  }

  void _runSelected() {
    final matches = _matches;
    if (matches.isEmpty) return;
    final command = matches[_index.clamp(0, matches.length - 1)];
    Navigator.of(context).pop();
    command.run();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final matches = _matches;
    final sectionStyle = AppType.mono(
      size: 9.5,
      weight: FontWeight.w700,
      color: scheme.onSurfaceVariant,
      letterSpacing: 0.9,
    );
    final selectedIndex = matches.isEmpty
        ? -1
        : _index.clamp(0, matches.length - 1);

    return Dialog(
      alignment: Alignment.topCenter,
      insetPadding: const EdgeInsets.fromLTRB(24, 96, 24, 24),
      backgroundColor: scheme.surfaceContainer,
      surfaceTintColor: Colors.transparent,
      elevation: 12,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTheme.radius),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560, maxHeight: 420),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
              child: CallbackShortcuts(
                // Nearest shortcuts scope wins over the field's own bindings,
                // so the arrow keys move the selection, not the caret.
                bindings: {
                  const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
                      _move(1),
                  const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
                      _move(-1),
                },
                child: TextField(
                  controller: _controller,
                  autofocus: true,
                  onChanged: (v) => setState(() {
                    _query = v;
                    _index = 0;
                  }),
                  textInputAction: TextInputAction.go,
                  onSubmitted: (_) => _runSelected(),
                  style: const TextStyle(fontSize: 13),
                  decoration: InputDecoration(
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    filled: false,
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(vertical: 8),
                    hintText: widget.hint,
                    prefixIcon: Icon(
                      Icons.terminal_rounded,
                      size: 16,
                      color: scheme.onSurfaceVariant,
                    ),
                    prefixIconConstraints: const BoxConstraints(
                      minWidth: 28,
                      minHeight: 28,
                    ),
                  ),
                ),
              ),
            ),
            Divider(height: 1, color: scheme.outlineVariant),
            Flexible(
              child: matches.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 20,
                      ),
                      child: Text(
                        widget.emptyLabel,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      itemCount: matches.length,
                      itemBuilder: (context, i) {
                        final c = matches[i];
                        final showHeader =
                            i == 0 || matches[i - 1].section != c.section;
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (showHeader && c.section != null)
                              Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  14,
                                  8,
                                  14,
                                  4,
                                ),
                                child: Text(
                                  c.section!.toUpperCase(),
                                  style: sectionStyle,
                                ),
                              ),
                            _Row(
                              command: c,
                              selected: i == selectedIndex,
                              onHover: () => setState(() => _index = i),
                              onTap: () {
                                Navigator.of(context).pop();
                                c.run();
                              },
                            ),
                          ],
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({
    required this.command,
    required this.selected,
    required this.onHover,
    required this.onTap,
  });

  final AppCommand command;
  final bool selected;
  final VoidCallback onHover;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fg = selected ? scheme.primary : scheme.onSurface;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      child: MouseRegion(
        onEnter: (_) => onHover(),
        child: Material(
          color: selected
              ? scheme.primary.withValues(alpha: 0.12)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(AppTheme.buttonRadius),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(AppTheme.buttonRadius),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
              child: Row(
                children: [
                  if (command.icon != null) ...[
                    Icon(command.icon, size: 14, color: fg),
                    const SizedBox(width: 8),
                  ],
                  Expanded(
                    child: Text(
                      command.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                        color: fg,
                      ),
                    ),
                  ),
                  if (command.hint != null)
                    Text(
                      command.hint!,
                      style: AppType.mono(
                        size: 9.5,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
