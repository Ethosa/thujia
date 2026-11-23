import 'package:flutter/material.dart';
import 'package:vpn_mastery/l10n/app_strings.dart';
import 'package:vpn_mastery/services/app_state.dart';
import 'package:vpn_mastery/services/core_info.dart';
import 'package:vpn_mastery/theme/app_theme.dart';
import 'package:vpn_mastery/theme/status_colors.dart';
import 'package:vpn_mastery/widgets/desktop_scroll.dart';
import 'package:vpn_mastery/widgets/settings_group.dart';

/// Every bundled engine with the version marker found next to its binary and
/// the version the build declares. A missing file or a drifted version is why
/// a protocol "stops working" after an update, so both are shown side by side.
class CoreInventoryPage extends StatelessWidget {
  const CoreInventoryPage({super.key, required this.cores});

  final List<CoreInfo> cores;

  @override
  Widget build(BuildContext context) {
    final t = AppStateScope.of(context).t;
    final missing = cores.where((c) => !c.present).length;
    final drifted = cores.where((c) => c.versionDrift).length;

    return Scaffold(
      appBar: AppBar(title: Text(t.diagCores)),
      body: AppListView(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
        children: [
          SettingsGroup(
            title: t.diagCores,
            icon: Icons.memory_rounded,
            children: [
              for (final core in cores) _CoreRow(core: core, t: t),
            ],
          ),
          if (missing > 0 || drifted > 0)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
              child: Text(
                [
                  if (missing > 0) t.diagCoresMissing(missing),
                  if (drifted > 0) t.diagCoresDrifted(drifted),
                ].join('\n'),
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.statusWarn,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _CoreRow extends StatelessWidget {
  const _CoreRow({required this.core, required this.t});

  final CoreInfo core;
  final AppStrings t;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final missing = !core.present;
    final drift = core.versionDrift;
    final color = missing
        ? scheme.error
        : drift
        ? scheme.statusWarn
        : scheme.onSurfaceVariant;
    final version = core.hasBundled ? core.bundled : core.declared;
    return ListTile(
      dense: true,
      visualDensity: VisualDensity.compact,
      title: Row(
        children: [
          Expanded(
            child: Text(
              core.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (drift)
            Padding(
              padding: const EdgeInsets.only(left: 6),
              child: Text(
                t.diagCoreMismatch,
                style: AppType.mono(
                  size: 9,
                  weight: FontWeight.w700,
                  color: scheme.statusWarn,
                  letterSpacing: 0.6,
                ),
              ),
            ),
        ],
      ),
      subtitle: Text(
        [
          if (version.isNotEmpty) version else t.diagCoreNoVersion,
          if (drift) t.diagCoreDeclared(core.declared),
          if (missing) t.diagCoreMissing(core.lib),
        ].join(' · '),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: AppType.mono(size: 10.5, color: color),
      ),
      trailing: Icon(
        missing ? Icons.error_outline_rounded : Icons.check_circle_outline,
        size: 16,
        color: color,
      ),
    );
  }
}
