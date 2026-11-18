import 'package:flutter/material.dart';
import 'package:vpn_mastery/platform/host.dart';
import 'package:vpn_mastery/platform/libbox_bridge.dart';
import 'package:vpn_mastery/platform/vpn_types.dart';
import 'package:vpn_mastery/services/app_state.dart';
import 'package:vpn_mastery/widgets/app_package_icon.dart';
import 'package:vpn_mastery/widgets/desktop_narrow.dart';
import 'package:vpn_mastery/widgets/ui_feedback.dart';

class AppPickerPage extends StatefulWidget {
  const AppPickerPage({super.key});

  @override
  State<AppPickerPage> createState() => _AppPickerPageState();
}

class _AppPickerPageState extends State<AppPickerPage> {
  final _bridge = LibboxBridge();
  final _search = TextEditingController();
  final _selected = <String>{};

  List<InstalledAppInfo> _apps = const [];
  var _loading = true;
  var _seeded = false;
  String? _error;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_seeded) return;
    _seeded = true;
    _selected.addAll(AppStateScope.of(context).bypassPackages);
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final apps = await _bridge.listInstalledApps();
      if (!mounted) return;
      setState(() {
        _apps = _withSelected(apps);
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = errorMessage(e, AppStateScope.of(context).t);
        _loading = false;
      });
    }
  }

  List<InstalledAppInfo> get _filtered {
    final q = _search.text.trim().toLowerCase();
    if (q.isEmpty) return _apps;
    return _apps
        .where(
          (a) =>
              a.label.toLowerCase().contains(q) ||
              a.packageName.toLowerCase().contains(q),
        )
        .toList();
  }

  List<InstalledAppInfo> _withSelected(List<InstalledAppInfo> apps) {
    final have = {for (final a in apps) a.packageName.toLowerCase()};
    final extra = <InstalledAppInfo>[
      for (final name in _selected)
        if (!have.contains(name.toLowerCase()))
          InstalledAppInfo(packageName: name, label: name),
    ];
    if (extra.isEmpty) return apps;
    return [...extra, ...apps];
  }

  Future<void> _addCustom() async {
    final t = AppStateScope.of(context).t;
    final controller = TextEditingController();
    final raw = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(t.appBypassAddProcess),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: InputDecoration(hintText: t.appBypassAddProcessHint),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(MaterialLocalizations.of(ctx).cancelButtonLabel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, controller.text),
            child: Text(t.save),
          ),
        ],
      ),
    );
    controller.dispose();
    var name = (raw ?? '').trim();
    if (name.isEmpty) return;
    if (isWindowsHost && !name.toLowerCase().endsWith('.exe')) {
      name = '$name.exe';
    }
    setState(() {
      _selected.add(name);
      _apps = _withSelected(_apps);
    });
  }

  Future<void> _save() async {
    final state = AppStateScope.of(context);
    await state.setBypassPackages(_selected.toList());
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final t = state.t;
    final filtered = _filtered;

    return Scaffold(
      appBar: chromeAppBar(
        context,
        title: isWindowsHost ? t.appBypassPickWindows : t.appBypassPick,
        actions: [
          if (isWindowsHost)
            IconButton(
              tooltip: t.appBypassAddProcess,
              onPressed: _addCustom,
              icon: const Icon(Icons.add_rounded),
            ),
          Tooltip(
            message: t.saveTooltip,
            child: TextButton(
              onPressed: _loading ? null : _save,
              child: Text(t.save),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: TextField(
              controller: _search,
              decoration: InputDecoration(
                hintText: t.searchApps,
                prefixIcon: const Icon(Icons.search_rounded),
                border: const OutlineInputBorder(),
                isDense: true,
                suffixIcon: _search.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: t.clearFilters,
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () {
                          _search.clear();
                          setState(() {});
                        },
                      ),
              ),
              onChanged: (_) => setState(() {}),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                _loading ? '' : t.appsListed(_apps.length),
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
          if (!_loading && _error == null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                t.appBypassSearchHint,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    t.appsSelected(_selected.length),
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: _selected.isEmpty
                      ? null
                      : () => setState(_selected.clear),
                  child: Text(t.clearSelection),
                ),
              ],
            ),
          ),
          const SizedBox(height: 4),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(_error!, textAlign: TextAlign.center),
                          const SizedBox(height: 12),
                          FilledButton(onPressed: _load, child: Text(t.update)),
                        ],
                      ),
                    ),
                  )
                : filtered.isEmpty
                ? Center(child: Text(t.noApps))
                : ListView.builder(
                    itemCount: filtered.length,
                    itemBuilder: (_, i) {
                      final app = filtered[i];
                      final checked = _selected.contains(app.packageName);
                      return CheckboxListTile(
                        value: checked,
                        secondary: AppPackageIcon(packageName: app.packageName),
                        title: Text(app.label),
                        subtitle: Text(
                          app.packageName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            color: Theme.of(
                              context,
                            ).colorScheme.onSurfaceVariant,
                          ),
                        ),
                        onChanged: (v) {
                          setState(() {
                            if (v == true) {
                              _selected.add(app.packageName);
                            } else {
                              _selected.remove(app.packageName);
                            }
                          });
                        },
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
