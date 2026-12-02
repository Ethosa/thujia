import 'dart:io';

import 'package:flutter/material.dart';
import 'package:vpn_mastery/l10n/app_strings.dart';
import 'package:vpn_mastery/services/update_service.dart';

Future<void> showUpdateSheet(
  BuildContext context, {
  required UpdateCheck check,
  required UpdateService service,
  required AppStrings t,
  required Future<void> Function(String url) onOpenUrl,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => UpdateSheet(
      check: check,
      service: service,
      t: t,
      onOpenUrl: onOpenUrl,
    ),
  );
}

class UpdateSheet extends StatefulWidget {
  const UpdateSheet({
    super.key,
    required this.check,
    required this.service,
    required this.t,
    required this.onOpenUrl,
  });

  final UpdateCheck check;
  final UpdateService service;
  final AppStrings t;
  final Future<void> Function(String url) onOpenUrl;

  @override
  State<UpdateSheet> createState() => _UpdateSheetState();
}

class _UpdateSheetState extends State<UpdateSheet> {
  File? _file;
  UpdateStage? _stage;
  UpdateInstallResult? _done;
  String? _error;
  var _busy = false;
  var _received = 0;
  var _total = 0;

  Future<void> _install() async {
    if (widget.check.asset == null) {
      setState(() => _error = widget.t.updateNoAsset);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _done = null;
      _stage = UpdateStage.downloading;
      _received = 0;
      _total = widget.check.asset!.size;
    });
    try {
      final file =
          _file ??
          await widget.service.download(
            widget.check,
            onProgress: (received, total) {
              if (!mounted) return;
              setState(() {
                _received = received;
                _total = total;
              });
            },
            onStage: (stage) {
              if (!mounted) return;
              setState(() => _stage = stage);
            },
          );
      if (!mounted) return;
      _file = file;
      setState(() => _stage = UpdateStage.installing);
      final done = await widget.service.install(file);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _stage = null;
        _done = done;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _stage = null;
        _error = e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final check = widget.check;
    final asset = check.asset;
    final progress = _total <= 0 ? null : (_received / _total).clamp(0.0, 1.0);

    return PopScope(
      canPop: !_busy,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.9,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.system_update_rounded,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.t.updateAvailable(check.latestVersion),
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          widget.t.updateCurrentVersion(check.currentVersion),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (!_busy)
                    IconButton(
                      tooltip: MaterialLocalizations.of(
                        context,
                      ).closeButtonTooltip,
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close_rounded),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              if (asset != null)
                Text(
                  '${asset.name} · ${formatUpdateSize(asset.size)}',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    fontFamily: 'monospace',
                  ),
                ),
              const SizedBox(height: 10),
              const Divider(height: 1),
              const SizedBox(height: 10),
              Expanded(
                child: SingleChildScrollView(
                  child: check.release.body.trim().isEmpty
                      ? Text(
                          widget.t.updateNoNotes,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        )
                      : ReleaseNotesView(
                          body: check.release.body,
                          t: widget.t,
                        ),
                ),
              ),
              if (_busy) ...[
                const SizedBox(height: 10),
                LinearProgressIndicator(
                  value: _stage == UpdateStage.downloading ? progress : null,
                ),
                const SizedBox(height: 6),
                Text(
                  _stage == UpdateStage.verifying
                      ? widget.t.updateVerifying
                      : _stage == UpdateStage.installing
                      ? widget.t.updateInstalling
                      : widget.t.updateDownloading(
                          ((progress ?? 0) * 100).round(),
                        ),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(
                  widget.t.updateFailed(_error!),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.error,
                  ),
                ),
              ],
              if (_done != null) ...[
                const SizedBox(height: 8),
                Text(
                  switch (_done!) {
                    UpdateInstallResult.permissionRequired =>
                      widget.t.updatePermissionRequired,
                    UpdateInstallResult.restartRequired =>
                      widget.t.updateRestartRequired,
                    UpdateInstallResult.started => widget.t.updateInstallStarted,
                    UpdateInstallResult.opened => widget.t.updateOpened,
                  },
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.primary,
                  ),
                ),
              ],
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextButton(
                      onPressed: _busy
                          ? null
                          : () => Navigator.of(context).pop(),
                      child: Text(widget.t.updateLater),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _busy || asset == null ? null : _install,
                      icon: const Icon(Icons.download_rounded),
                      label: Text(widget.t.updateInstall),
                    ),
                  ),
                ],
              ),
              if (check.release.htmlUrl.isNotEmpty && !_busy)
                TextButton.icon(
                  onPressed: () =>
                      widget.onOpenUrl(check.release.htmlUrl),
                  icon: const Icon(Icons.open_in_new_rounded, size: 18),
                  label: Text(widget.t.updateOpenRelease),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Lightweight Markdown renderer for GitHub release bodies. The updater only
/// needs headings, bullets, bold and inline code; pulling a full Markdown
/// package for one sheet would add more weight than the notes themselves.
class ReleaseNotesView extends StatelessWidget {
  const ReleaseNotesView({super.key, required this.body, required this.t});

  final String body;
  final AppStrings t;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final base = theme.textTheme.bodyMedium ?? const TextStyle();
    final muted = base.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final children = <Widget>[];
    for (final raw in body.split(RegExp(r'\r?\n'))) {
      final line = raw.trimRight();
      final trimmed = line.trim();
      if (trimmed.isEmpty) {
        children.add(const SizedBox(height: 7));
        continue;
      }
      if (trimmed.startsWith('### ')) {
        children.add(
          Padding(
            padding: const EdgeInsets.only(top: 6, bottom: 3),
            child: Text(
              trimmed.substring(4),
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        );
        continue;
      }
      if (trimmed.startsWith('## ')) {
        children.add(
          Padding(
            padding: const EdgeInsets.only(top: 8, bottom: 4),
            child: Text(
              trimmed.substring(3),
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        );
        continue;
      }
      if (trimmed.startsWith('# ')) {
        children.add(
          Padding(
            padding: const EdgeInsets.only(top: 8, bottom: 4),
            child: Text(
              trimmed.substring(2),
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        );
        continue;
      }
      final bullet = trimmed.startsWith('- ') || trimmed.startsWith('* ');
      final numbered = RegExp(r'^\d+\.\s').hasMatch(trimmed);
      final text = bullet
          ? trimmed.substring(2).trim()
          : numbered
          ? trimmed.replaceFirst(RegExp(r'^\d+\.\s'), '')
          : trimmed;
      children.add(
        Padding(
          padding: EdgeInsets.only(left: bullet || numbered ? 4 : 0, bottom: 2),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (bullet)
                Padding(
                  padding: const EdgeInsets.only(top: 1, right: 7),
                  child: Text(
                    '•',
                    style: base.copyWith(color: theme.colorScheme.primary),
                  ),
                ),
              if (numbered)
                Padding(
                  padding: const EdgeInsets.only(top: 1, right: 7),
                  child: Text(
                    '${trimmed.split('.').first}.',
                    style: muted,
                  ),
                ),
              Expanded(
                child: Text.rich(
                  TextSpan(children: _inline(text, base, theme)),
                  style: base,
                ),
              ),
            ],
          ),
        ),
      );
    }
    return SelectionArea(child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: children,
    ));
  }

  List<InlineSpan> _inline(String text, TextStyle base, ThemeData theme) {
    final spans = <InlineSpan>[];
    final pattern = RegExp(r'(\*\*[^*]+\*\*|`[^`]+`)');
    var last = 0;
    for (final match in pattern.allMatches(text)) {
      if (match.start > last) {
        spans.add(TextSpan(text: text.substring(last, match.start)));
      }
      final token = match.group(0)!;
      if (token.startsWith('**')) {
        spans.add(
          TextSpan(
            text: token.substring(2, token.length - 2),
            style: base.copyWith(fontWeight: FontWeight.w700),
          ),
        );
      } else {
        spans.add(
          TextSpan(
            text: token.substring(1, token.length - 1),
            style: base.copyWith(
              fontFamily: 'monospace',
              backgroundColor: theme.colorScheme.surfaceContainerHighest,
            ),
          ),
        );
      }
      last = match.end;
    }
    if (last < text.length) {
      spans.add(TextSpan(text: text.substring(last)));
    }
    return spans;
  }
}

String formatUpdateSize(int bytes) {
  if (bytes <= 0) return '—';
  if (bytes >= 1024 * 1024 * 1024) {
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}
