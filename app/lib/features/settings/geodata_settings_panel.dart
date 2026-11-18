import 'package:flutter/material.dart';
import 'package:vpn_mastery/platform/host.dart';
import 'package:vpn_mastery/services/app_state.dart';
import 'package:vpn_mastery/services/geodata_catalog.dart';

/// Compact GeoData status + import actions for bypass settings.
class GeodataSettingsPanel extends StatelessWidget {
  const GeodataSettingsPanel({
    super.key,
    required this.state,
    required this.onImportFile,
    required this.onImportUrl,
    required this.onDownloadXray,
  });

  final AppState state;
  final VoidCallback onImportFile;
  final VoidCallback onImportUrl;
  final VoidCallback onDownloadXray;

  static const _knownFiles = <(String label, String descRu, String descEn)>[
    ('geoip.dat', 'Xray IP', 'Xray IP'),
    ('geosite.dat', 'Xray домены', 'Xray domains'),
    ('geoip-ru.srs', 'sing-box IP', 'sing-box IP'),
    (
      'geosite-ru-available-only-inside.srs',
      'sing-box RU',
      'sing-box RU',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final t = state.t;
    final scheme = Theme.of(context).colorScheme;
    final theme = Theme.of(context);
    final info = state.geodataInstall;
    final ready = info?.readyFor(
          coreId: state.activeCore?.name,
          geoId: state.geoRouteId,
        ) ??
        false;
    final byName = {
      for (final f in info?.files ?? const <GeodataFileInfo>[]) f.name: f,
    };
    final busy = state.geodataImporting;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  t.geodataHintShort,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                    height: 1.35,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              _StatusChip(
                ready: ready,
                busy: busy,
                label: busy
                    ? (t.isRu ? 'Загрузка…' : 'Loading…')
                    : ready
                    ? (t.isRu ? 'Установлено' : 'Ready')
                    : (t.isRu ? 'Нет файлов' : 'Missing'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          DecoratedBox(
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHighest.withValues(alpha: 0.35),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: scheme.outlineVariant.withValues(alpha: 0.45),
              ),
            ),
            child: Column(
              children: [
                for (var i = 0; i < _knownFiles.length; i++) ...[
                  if (i > 0)
                    Divider(
                      height: 1,
                      thickness: 1,
                      color: scheme.outlineVariant.withValues(alpha: 0.35),
                    ),
                  _FileRow(
                    name: _knownFiles[i].$1,
                    role: t.isRu ? _knownFiles[i].$2 : _knownFiles[i].$3,
                    info: byName[_knownFiles[i].$1],
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
          if (isDesktopHost)
            FilledButton.icon(
              onPressed: busy || GeodataCatalog.xrayDatReady
                  ? null
                  : onDownloadXray,
              icon: const Icon(Icons.download_rounded, size: 18),
              label: Text(t.geodataDownloadXray),
            ),
          if (isDesktopHost) const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: busy ? null : onImportFile,
                  icon: const Icon(Icons.folder_open_rounded, size: 18),
                  label: Text(t.geodataImportFile),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.tonalIcon(
                  onPressed: busy ? null : onImportUrl,
                  icon: const Icon(Icons.link_rounded, size: 18),
                  label: Text(t.geodataImportUrl),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({
    required this.ready,
    required this.busy,
    required this.label,
  });

  final bool ready;
  final bool busy;
  final String label;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = busy
        ? scheme.tertiary
        : ready
        ? scheme.primary
        : scheme.outline;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (busy)
            SizedBox(
              width: 12,
              height: 12,
              child: CircularProgressIndicator(strokeWidth: 2, color: color),
            )
          else
            Icon(
              ready ? Icons.check_circle_rounded : Icons.info_outline_rounded,
              size: 14,
              color: color,
            ),
          const SizedBox(width: 6),
          Text(
            label,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: color,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _FileRow extends StatelessWidget {
  const _FileRow({
    required this.name,
    required this.role,
    this.info,
  });

  final String name;
  final String role;
  final GeodataFileInfo? info;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final theme = Theme.of(context);
    final present = info != null && info!.bytes > 0;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Row(
        children: [
          Icon(
            present ? Icons.check_rounded : Icons.remove_rounded,
            size: 18,
            color: present ? scheme.primary : scheme.outline,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                Text(
                  role,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          if (present) ...[
            Text(
              _formatBytes(info!.bytes),
              style: theme.textTheme.labelMedium?.copyWith(
                color: scheme.onSurfaceVariant,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            if (info!.fromImport) ...[
              const SizedBox(width: 6),
              Icon(Icons.upload_rounded, size: 14, color: scheme.tertiary),
            ],
          ] else
            Text(
              '—',
              style: theme.textTheme.labelMedium?.copyWith(
                color: scheme.outline,
              ),
            ),
        ],
      ),
    );
  }

  static String _formatBytes(int bytes) {
    if (bytes >= 1024 * 1024) {
      final mb = bytes / (1024 * 1024);
      return mb >= 10 ? '${mb.toStringAsFixed(0)} MB' : '${mb.toStringAsFixed(1)} MB';
    }
    if (bytes >= 1024) {
      return '${(bytes / 1024).toStringAsFixed(0)} KB';
    }
    return '$bytes B';
  }
}
