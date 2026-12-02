import 'package:flutter/material.dart';
import 'dart:async';
import 'package:vpn_mastery/l10n/app_strings.dart';
import 'package:vpn_mastery/platform/host.dart';
import 'package:vpn_mastery/platform/sensitive_clipboard.dart';
import 'package:vpn_mastery/platform/windows_host.dart';
import 'package:vpn_mastery/services/app_state.dart';
import 'package:vpn_mastery/services/core_info.dart';
import 'package:vpn_mastery/widgets/desktop_narrow.dart';
import 'package:vpn_mastery/widgets/desktop_scroll.dart';
import 'package:vpn_mastery/widgets/log_view.dart';
import 'package:vpn_mastery/widgets/secure_screen.dart';
import 'package:vpn_mastery/widgets/settings_group.dart';
import 'package:vpn_mastery/features/settings/core_inventory_page.dart';
import 'package:vpn_mastery/features/settings/tech_vpn_settings_page.dart';
import 'package:vpn_mastery/widgets/ui_feedback.dart';

class DiagnosticsPage extends StatefulWidget {
  const DiagnosticsPage({super.key});

  @override
  State<DiagnosticsPage> createState() => _DiagnosticsPageState();
}

class _DiagnosticsPageState extends State<DiagnosticsPage> {
  static const _maxVisibleLines = 2500;

  String _log = '';
  List<String> _lines = const [];
  var _hiddenLines = 0;
  var _loading = true;
  List<CoreInfo> _cores = const [];

  @override
  void initState() {
    super.initState();
    // Both lookups need a mounted element: doing them from initState tripped
    // "dependOnInheritedWidgetOfExactType called before initState completed"
    // on debug builds and left the page spinning.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(_loadCores());
      unawaited(_reload());
    });
  }

  /// "10 движков · 2 не совпадают" — the caption for the inventory tile.
  String _coresSummary(AppStrings t) {
    final missing = _cores.where((c) => !c.present).length;
    final drifted = _cores.where((c) => c.versionDrift).length;
    final parts = <String>[t.diagCoresCount(_cores.length)];
    if (missing > 0) parts.add(t.diagCoresMissing(missing));
    if (drifted > 0) parts.add(t.diagCoresDrifted(drifted));
    return parts.join(' · ');
  }

  Future<void> _loadCores() async {
    final bridge = AppStateScope.read(context).bridge;
    final cores = await bridge.coresInfo().timeout(
      _bridgeTimeout,
      onTimeout: () => const <CoreInfo>[],
    );
    if (!mounted || cores.isEmpty) return;
    setState(() => _cores = cores);
  }

  void _applyLog(String text) {
    final raw = text.split('\n');
    if (raw.length > _maxVisibleLines) {
      _hiddenLines = raw.length - _maxVisibleLines;
      _lines = raw.sublist(raw.length - _maxVisibleLines);
    } else {
      _hiddenLines = 0;
      _lines = raw;
    }
    _log = text;
  }

  /// A stalled bridge (busy core process, a wedged worker) must not leave
  /// the page on a spinner with every button disabled.
  static const _bridgeTimeout = Duration(seconds: 8);

  Future<void> _reload() async {
    if (!mounted) return;
    // read(), not of(): the page drives its own rebuilds through setState.
    final state = AppStateScope.read(context);
    final t = state.t;
    setState(() {
      _loading = true;
    });
    try {
      await state
          .dumpDiagSnapshot(reason: 'diagnostics_refresh')
          .timeout(_bridgeTimeout, onTimeout: () {});
      final text = await state.bridge.getDiagLogs().timeout(
        _bridgeTimeout,
        onTimeout: () => _log,
      );
      if (!mounted) return;
      setState(() {
        _applyLog(text);
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _log = '';
        _lines = const [];
        _hiddenLines = 0;
        _loading = false;
      });
      showAppSnack(context, errorMessage(e, t));
    }
  }

  Future<void> _clear() async {
    await AppStateScope.of(context).bridge.clearDiagLogs();
    await _reload();
  }

  Future<void> _copy(AppStrings t) async {
    final state = AppStateScope.read(context);
    await state
        .dumpDiagSnapshot(reason: 'diagnostics_copy')
        .timeout(_bridgeTimeout, onTimeout: () {});
    final text = await state.bridge.getDiagLogs().timeout(
      _bridgeTimeout,
      onTimeout: () => _log,
    );
    await SensitiveClipboard.setText(text);
    if (!mounted) return;
    setState(() => _applyLog(text));
    showAppSnack(context, t.diagCopied);
  }

  Future<void> _share(AppStrings t) async {
    try {
      final state = AppStateScope.of(context);
      await state.dumpDiagSnapshot(reason: 'diagnostics_share');
      final path = await state.bridge.shareDiagLogs();
      if (isWindowsHost && path.isNotEmpty) {
        await WindowsHost.revealFile(path);
      }
      if (!mounted) return;
      showAppSnack(context, t.diagShared);
      await _reload();
    } catch (e) {
      if (!mounted) return;
      showAppSnack(context, errorMessage(e, t));
    }
  }

  Future<void> _openFolder(AppStrings t) async {
    try {
      final state = AppStateScope.of(context);
      await state.dumpDiagSnapshot(reason: 'diagnostics_open_folder');
      final path = await state.bridge.exportDiagLogs();
      final slash = path.lastIndexOf('\\');
      final fwd = path.lastIndexOf('/');
      final cut = slash > fwd ? slash : fwd;
      final dir = cut > 0 ? path.substring(0, cut) : path;
      await WindowsHost.openFolder(dir);
      if (!mounted) return;
      await _reload();
    } catch (e) {
      if (!mounted) return;
      showAppSnack(context, errorMessage(e, t));
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final t = state.t;
    final theme = Theme.of(context);

    return SecureScreen(
      child: Scaffold(
        appBar: chromeAppBar(
          context,
          title: t.settingsDiagnostics,
          actions: [
            IconButton(
              tooltip: t.diagRefresh,
              onPressed: _loading ? null : _reload,
              icon: const Icon(Icons.refresh_rounded),
            ),
          ],
        ),
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (state.smartReserveEntries.isNotEmpty)
              ExpansionTile(
                title: Text(
                  t.isRu ? 'Резерв Smart Connect' : 'Smart Connect reserve',
                ),
                subtitle: Text(
                  '${state.smartReserve.length} / ${state.smartReserveEntries.length}',
                ),
                children: [
                  for (final node in state.smartReserveEntries)
                    ListTile(
                      title: Text(
                        state.profiles
                                .where((p) => p.id == node.profileId)
                                .firstOrNull
                                ?.name ??
                            node.profileId,
                      ),
                      subtitle: Text(
                        '${node.latencyMs ?? '—'} ms · ${node.verifiedAt.toLocal()}${node.failure == null ? '' : ' · ${node.failure}'}',
                      ),
                      trailing: IconButton(
                        tooltip: t.delete,
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () =>
                            state.removeSmartReserve(node.profileId),
                      ),
                    ),
                  TextButton.icon(
                    onPressed: () async {
                      await state.recheckSmartReserve();
                      if (context.mounted) await _reload();
                    },
                    icon: const Icon(Icons.refresh_rounded),
                    label: Text(
                      t.isRu ? 'Проверить резерв' : 'Recheck reserve',
                    ),
                  ),
                ],
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
              child: SettingsGroup(
                title: t.logging,
                icon: Icons.tune_rounded,
                children: [
                  SwitchListTile(
                    dense: true,
                    title: Text(t.diagJournal),
                    subtitle: Text(t.diagJournalHint),
                    value: state.diagLogEnabled,
                    onChanged: (v) => state.setDiagLogEnabled(v),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 2, 16, 6),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: SegmentedButton<DiagLogLevel>(
                        showSelectedIcon: false,
                        style: const ButtonStyle(
                          visualDensity: VisualDensity.compact,
                        ),
                        segments: [
                          ButtonSegment(
                            value: DiagLogLevel.errors,
                            label: Text(t.diagLevelErrors),
                          ),
                          ButtonSegment(
                            value: DiagLogLevel.normal,
                            label: Text(t.diagLevelNormal),
                          ),
                          ButtonSegment(
                            value: DiagLogLevel.verbose,
                            label: Text(t.diagLevelVerbose),
                          ),
                        ],
                        selected: {state.diagLogLevel},
                        onSelectionChanged: state.diagLogEnabled
                            ? (sel) => state.setDiagLogLevel(sel.first)
                            : null,
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                    child: Text(
                      t.diagLevelHint,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  ListTile(
                    dense: true,
                    title: Text(t.diagCoreLogs),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const TechVpnSettingsPage(),
                      ),
                    ),
                  ),
                  if (_cores.isNotEmpty)
                    ListTile(
                      dense: true,
                      title: Text(t.diagCores),
                      subtitle: Text(_coresSummary(t)),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => CoreInventoryPage(cores: _cores),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  FilledButton.icon(
                    onPressed: _loading ? null : () => _share(t),
                    icon: const Icon(Icons.share_rounded, size: 18),
                    label: Text(t.diagShare),
                  ),
                  if (isWindowsHost) ...[
                    const SizedBox(height: 8),
                    FilledButton.tonalIcon(
                      onPressed: _loading ? null : () => _openFolder(t),
                      icon: const Icon(Icons.folder_open_rounded, size: 18),
                      label: Text(t.diagOpenFolder),
                    ),
                  ],
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.tonalIcon(
                          onPressed: _loading ? null : () => _copy(t),
                          icon: const Icon(Icons.copy_rounded, size: 18),
                          label: Text(t.diagCopy),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: FilledButton.tonalIcon(
                          onPressed: _loading ? null : _clear,
                          icon: const Icon(
                            Icons.delete_outline_rounded,
                            size: 18,
                          ),
                          label: Text(t.diagClear),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
              child: Text(
                t.diagHint,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _log.trim().isEmpty
                  ? Center(child: Text(t.diagEmpty))
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (_hiddenLines > 0)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                            child: Text(
                              t.diagTruncated(
                                _lines.length,
                                _lines.length + _hiddenLines,
                              ),
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        Expanded(
                          child: SelectionArea(
                            child: AppListViewBuilder(
                              padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
                              itemCount: _lines.length,
                              addAutomaticKeepAlives: false,
                              itemBuilder: (_, i) =>
                                  LogLineView(line: parseLogLine(_lines[i])),
                            ),
                          ),
                        ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
