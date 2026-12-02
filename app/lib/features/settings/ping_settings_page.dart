import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:vpn_mastery/l10n/app_strings.dart';
import 'package:vpn_mastery/services/app_state.dart';
import 'package:vpn_mastery/services/ping_service.dart';
import 'package:vpn_mastery/widgets/desktop_narrow.dart';
import 'package:vpn_mastery/widgets/settings_group.dart';

class PingSettingsPage extends StatelessWidget {
  const PingSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final t = state.t;
    final through = state.pingMethod == PingMethod.through;

    return Scaffold(
      appBar: chromeAppBar(context, title: t.settingsPing),
      body: DesktopSettingsView(
        cards: [
          SettingsGroup(
            children: [
              SwitchListTile(
                secondary: const SettingsLeadingIcon(Icons.speed_rounded),
                title: Text(t.autoPing),
                subtitle: Text(t.autoPingHint),
                value: state.autoPing,
                onChanged: state.setAutoPing,
              ),
            ],
          ),
          SettingsGroup(
            title: t.autoPingInterval,
            subtitle: t.autoPingIntervalHint,
            icon: Icons.schedule_rounded,
            children: [
              for (final interval in AutoPingInterval.values)
                SettingsChoiceTile(
                  icon: Icons.timer_outlined,
                  title: t.autoPingEvery(interval.seconds),
                  selected: state.autoPingInterval == interval,
                  enabled: state.autoPing,
                  onTap: () => state.setAutoPingInterval(interval),
                ),
            ],
          ),
          SettingsGroup(
            title: t.pingMethod,
            subtitle: t.pingMethodHint,
            icon: Icons.network_ping_rounded,
            children: [
              ListTile(
                leading: const SettingsLeadingIcon(Icons.dns_rounded),
                title: Text(t.pingMethodTcp),
                subtitle: Text(
                  state.selectedProfile == null
                      ? t.pingMethodTcpHint
                      : '${t.pingMethodTcpHint} · ${state.tcpPings[state.selectedProfile!.id] ?? '—'} ms',
                ),
                onTap: state.selectedProfile == null
                    ? null
                    : () => state.pingProfile(state.selectedProfile!),
              ),
              SettingsChoiceTile(
                icon: Icons.vpn_lock_rounded,
                title: t.pingMethodThrough,
                subtitle: t.pingMethodThroughHint,
                selected: through,
                onTap: () => state.setPingMethod(PingMethod.through),
              ),
              if (through) ...[
                ListTile(
                  leading: const SettingsLeadingIcon(Icons.link_rounded),
                  title: Text(t.pingTestUrl),
                  subtitle: Text(t.pingTestUrlHint),
                ),
                for (final url in kPingTestUrlPresets)
                  _UrlTile(
                    url: url,
                    selected: state.pingTestUrl == url,
                    onTap: () => state.setPingTestUrl(url),
                  ),
                if (state.pingTestUrlCustom.isNotEmpty) ...[
                  for (final url in state.pingTestUrlCustom)
                    _UrlTile(
                      url: url,
                      selected: state.pingTestUrl == url,
                      onTap: () => state.setPingTestUrl(url),
                      onDelete: () => state.removePingTestUrl(url),
                      deleteTooltip: t.delete,
                    ),
                ],
                ListTile(
                  leading: const SettingsLeadingIcon(Icons.add_rounded),
                  title: Text(t.pingTestUrlAdd),
                  subtitle: Text(t.pingTestUrlAddHint),
                  onTap: () => _addLink(context, state, t),
                ),
              ],
            ],
          ),
          SettingsGroup(
            children: [
              SwitchListTile(
                secondary: const SettingsLeadingIcon(
                  Icons.network_check_rounded,
                ),
                title: Text(t.measureServerSpeed),
                subtitle: Text(t.measureServerSpeedHint),
                value: state.measureServerSpeed,
                onChanged: state.setMeasureServerSpeed,
              ),
            ],
          ),
          SettingsGroup(
            title: t.sortMode,
            icon: Icons.sort_rounded,
            children: [
              SettingsChoiceTile(
                icon: Icons.list_alt_rounded,
                title: t.sortAsSubscription,
                selected: state.sortMode == ServerSortMode.subscription,
                onTap: () => state.setSortMode(ServerSortMode.subscription),
              ),
              SettingsChoiceTile(
                icon: Icons.public_rounded,
                title: t.sortByCountry,
                selected: state.sortMode == ServerSortMode.country,
                onTap: () => state.setSortMode(ServerSortMode.country),
              ),
              SettingsChoiceTile(
                icon: Icons.timer_outlined,
                title: t.sortByPing,
                selected: state.sortMode == ServerSortMode.ping,
                onTap: () => state.setSortMode(ServerSortMode.ping),
              ),
              SettingsChoiceTile(
                icon: Icons.auto_awesome_rounded,
                title: t.isRu ? 'По баллам' : 'By points',
                selected: state.sortMode == ServerSortMode.priority,
                onTap: () => state.setSortMode(ServerSortMode.priority),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _addLink(
    BuildContext context,
    AppState state,
    AppStrings t,
  ) async {
    final ctrl = TextEditingController();
    final added = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(t.pingTestUrlAdd),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          keyboardType: TextInputType.url,
          textInputAction: TextInputAction.done,
          decoration: InputDecoration(
            prefixIcon: const Icon(Icons.link_rounded),
            hintText: t.pingTestUrlAddHint,
          ),
          onSubmitted: (v) => Navigator.pop(ctx, v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(t.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text),
            child: Text(t.add),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (added == null || added.trim().isEmpty) return;
    HapticFeedback.selectionClick();
    await state.addPingTestUrl(added);
  }
}

class _UrlTile extends StatelessWidget {
  const _UrlTile({
    required this.url,
    required this.selected,
    required this.onTap,
    this.onDelete,
    this.deleteTooltip,
  });

  final String url;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback? onDelete;
  final String? deleteTooltip;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListTile(
      leading: SettingsLeadingIcon(_presetIcon(url)),
      title: Text(_presetLabel(url)),
      subtitle: Text(_presetHost(url)),
      selected: selected,
      onTap: onTap,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (onDelete != null)
            IconButton(
              tooltip: deleteTooltip,
              icon: const Icon(Icons.close_rounded),
              onPressed: onDelete,
            ),
          if (selected)
            Icon(Icons.check_rounded, color: scheme.primary)
          else
            SizedBox(width: onDelete == null ? 24 : 0),
        ],
      ),
    );
  }
}

IconData _presetIcon(String url) {
  final host = _presetHost(url).toLowerCase();
  if (host.contains('gstatic')) return Icons.cloud_rounded;
  if (host.contains('cloudflare')) return Icons.flare_rounded;
  if (host.contains('instagram')) return Icons.camera_alt_rounded;
  if (host.contains('t.me') || host.contains('telegram')) {
    return Icons.send_rounded;
  }
  if (host.contains('x.com') || host.contains('twitter')) {
    return Icons.tag_rounded;
  }
  if (host.contains('youtube')) return Icons.play_circle_rounded;
  if (host.contains('google')) return Icons.search_rounded;
  if (host.contains('ya.ru') || host.contains('yandex')) {
    return Icons.travel_explore_rounded;
  }
  return Icons.public_rounded;
}

String _presetLabel(String url) {
  try {
    final host = Uri.parse(url).host.toLowerCase();
    if (host.contains('gstatic')) return 'gstatic';
    if (host.contains('cloudflare')) return 'Cloudflare';
    if (host.contains('instagram')) return 'Instagram';
    if (host.contains('t.me') || host.contains('telegram')) return 'Telegram';
    if (host.contains('x.com') || host.contains('twitter')) return 'X';
    if (host.contains('youtube')) return 'YouTube';
    if (host.contains('google')) return 'Google';
    if (host.contains('ya.ru') || host.contains('yandex')) return 'Яндекс';
    return Uri.parse(url).host;
  } catch (_) {
    return url;
  }
}

String _presetHost(String url) {
  try {
    final uri = Uri.parse(url);
    final path = uri.path;
    if (path.isEmpty || path == '/') return uri.host;
    return '${uri.host}$path';
  } catch (_) {
    return url;
  }
}
