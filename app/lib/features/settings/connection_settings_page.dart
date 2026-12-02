import 'package:flutter/material.dart';
import 'package:vpn_mastery/l10n/app_strings.dart';
import 'package:vpn_mastery/features/vpn/core_router.dart';
import 'package:vpn_mastery/platform/android_intents.dart';
import 'package:vpn_mastery/platform/host.dart';
import 'package:vpn_mastery/platform/network_identity.dart';
import 'package:vpn_mastery/services/app_state.dart';
import 'package:vpn_mastery/services/connect_policy.dart';
import 'package:vpn_mastery/features/settings/smart_country_dialog.dart';
import 'package:vpn_mastery/models/profile.dart';
import 'package:vpn_mastery/utils/country_code.dart';
import 'package:vpn_mastery/widgets/backup_warning.dart';
import 'package:vpn_mastery/widgets/desktop_narrow.dart';
import 'package:vpn_mastery/widgets/leak_test_sheet.dart';
import 'package:vpn_mastery/widgets/settings_group.dart';

class ConnectionSettingsPage extends StatelessWidget {
  const ConnectionSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final t = state.t;
    final countries = <String>{
      if (state.smartFavoriteCountry != null) state.smartFavoriteCountry!,
      for (final p in state.profiles)
        if (p.countryCode != null) p.countryCode!,
    }.toList()..sort();
    final protocols = <ProxyProtocol>{
      if (state.smartPreferredProtocol != null) state.smartPreferredProtocol!,
      for (final p in state.profiles) p.protocol,
    }.toList()..sort((a, b) => a.label.compareTo(b.label));

    return Scaffold(
      appBar: chromeAppBar(context, title: t.settingsConnection),
      body: DesktopSettingsView(
        cards: [
          SettingsGroup(
            children: [
              SwitchListTile(
                secondary: const SettingsLeadingIcon(
                  Icons.auto_awesome_rounded,
                ),
                title: Text(t.smartConnect),
                subtitle: Text(t.smartConnectHint),
                value: state.smartConnect,
                onChanged: (value) async {
                  if (value && state.smartCountryMode == null) {
                    final configured = await showSmartCountryDialog(
                      context,
                      state,
                    );
                    if (!configured) return;
                  }
                  await state.setSmartConnect(value);
                },
              ),
              ListTile(
                leading: const SettingsLeadingIcon(Icons.public_rounded),
                title: Text(
                  t.isRu
                      ? 'Страны умного подключения'
                      : 'Smart connection countries',
                ),
                subtitle: Text(
                  state.smartCountryMode == null
                      ? (t.isRu
                            ? 'Нужно выбрать перед первым подключением'
                            : 'Choose before first connection')
                      : '${state.smartCountryMode!.name}: ${state.smartCountries.join(', ')}',
                ),
                onTap: () => showSmartCountryDialog(context, state),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                child: DropdownButtonFormField<String?>(
                  initialValue: state.smartFavoriteCountry,
                  decoration: InputDecoration(
                    labelText: t.isRu
                        ? 'Любимая страна · +3'
                        : 'Favorite country · +3',
                  ),
                  items: [
                    DropdownMenuItem<String?>(
                      value: null,
                      child: Text(t.isRu ? 'Нет' : 'None'),
                    ),
                    for (final code in countries)
                      DropdownMenuItem<String?>(
                        value: code,
                        child: Text(
                          '${CountryCode.flagEmoji(code)} ${CountryCode.localizedName(code, russian: t.isRu)}',
                        ),
                      ),
                  ],
                  onChanged: state.setSmartFavoriteCountry,
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                child: DropdownButtonFormField<ProxyProtocol?>(
                  initialValue: state.smartPreferredProtocol,
                  decoration: InputDecoration(
                    labelText: t.isRu
                        ? 'Любимый протокол · +4'
                        : 'Preferred protocol · +4',
                  ),
                  items: [
                    DropdownMenuItem<ProxyProtocol?>(
                      value: null,
                      child: Text(t.isRu ? 'Нет' : 'None'),
                    ),
                    for (final protocol in protocols)
                      DropdownMenuItem<ProxyProtocol?>(
                        value: protocol,
                        child: Text(protocol.label),
                      ),
                  ],
                  onChanged: state.setSmartPreferredProtocol,
                ),
              ),
              ListTile(
                leading: const SettingsLeadingIcon(Icons.calculate_rounded),
                title: Text(t.pointsTitle),
                subtitle: Text(
                  t.pointsSummary,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => _showPointsHelp(context, t),
              ),
              SwitchListTile(
                title: Text(
                  t.isRu ? 'Показывать баллы серверов' : 'Show server points',
                ),
                subtitle: Text(
                  t.isRu
                      ? 'До 21 балла с расшифровкой по каждому узлу'
                      : 'Up to 21 points with a per-node breakdown',
                ),
                value: state.smartShowPriority,
                onChanged: state.setSmartShowPriority,
              ),
              SwitchListTile(
                title: Text(t.isRu ? 'Анализ приложений' : 'Analyze apps'),
                subtitle: Text(
                  t.isRu
                      ? 'Локальные агрегированные данные, если доступны'
                      : 'Local aggregate data where available',
                ),
                value: state.smartAnalyzeApps,
                onChanged: state.setSmartAnalyzeApps,
              ),
              SwitchListTile(
                title: Text(
                  t.isRu
                      ? 'Менять сервер под активность'
                      : 'Switch for activity',
                ),
                subtitle: Text(
                  t.isRu
                      ? 'По умолчанию смена только при проблемах'
                      : 'Default: switch only on failure',
                ),
                value: state.smartSwitchForActivity,
                onChanged: state.setSmartSwitchForActivity,
              ),
              ListTile(
                title: Text(
                  t.isRu
                      ? 'Удалить данные адаптации'
                      : 'Delete adaptation data',
                ),
                subtitle: Text(
                  t.isRu
                      ? 'Очистить оценки и сохранённые успешные серверы'
                      : 'Clear scores and remembered winners',
                ),
                onTap: state.clearSmartLearning,
              ),
              RadioGroup<LaunchConnectPolicy>(
                groupValue: state.launchConnectPolicy,
                // Smart connect must be on first; the tiles stay disabled
                // until then, exactly as with the old per-tile callback.
                onChanged: (v) {
                  if (v == null || !state.smartConnect) return;
                  state.setLaunchConnectPolicy(v);
                },
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    RadioListTile<LaunchConnectPolicy>(
                      title: Text(t.launchConnectNever),
                      subtitle: Text(t.launchConnectNeverHint),
                      value: LaunchConnectPolicy.never,
                      enabled: state.smartConnect,
                    ),
                    RadioListTile<LaunchConnectPolicy>(
                      title: Text(t.launchConnectAlways),
                      subtitle: Text(t.launchConnectAlwaysHint),
                      value: LaunchConnectPolicy.always,
                      enabled: state.smartConnect,
                    ),
                    RadioListTile<LaunchConnectPolicy>(
                      title: Text(t.launchConnectAway),
                      subtitle: Text(t.launchConnectAwayHint),
                      value: LaunchConnectPolicy.awayFromHome,
                      enabled: state.smartConnect,
                    ),
                  ],
                ),
              ),
              const _HomeWifiTile(),
              if (!isDesktopHost)
                ListTile(
                  leading: const SettingsLeadingIcon(
                    Icons.verified_user_rounded,
                  ),
                  title: Text(t.checkConnection),
                  subtitle: Text(t.leakNote, maxLines: 2),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => showLeakTestSheet(context, state),
                ),
              if (!isDesktopHost) const _KillSwitchTile(),
              if (!isDesktopHost) const _AlwaysOnVpnTile(),
              if (!isDesktopHost) const _BatteryExemptTile(),
            ],
          ),
          RadioGroup<SubRefreshInterval>(
            groupValue: state.subRefreshInterval,
            onChanged: (v) {
              if (v != null) state.setSubRefreshInterval(v);
            },
            child: SettingsGroup(
              title: t.subAutoRefresh,
              icon: Icons.sync_rounded,
              children: [
                for (final e in SubRefreshInterval.values)
                  RadioListTile<SubRefreshInterval>(
                    title: Text(switch (e) {
                      SubRefreshInterval.off => t.subAutoRefreshOff,
                      SubRefreshInterval.every1h => t.subAutoRefresh1h,
                      SubRefreshInterval.every6h => t.subAutoRefresh6h,
                      SubRefreshInterval.every12h => t.subAutoRefresh12h,
                      SubRefreshInterval.every24h => t.subAutoRefresh24h,
                    }),
                    value: e,
                  ),
                const Divider(height: 1),
                SwitchListTile(
                  title: Text(t.subscriptionRefreshAutoConfirm),
                  subtitle: Text(t.subscriptionRefreshAutoConfirmHint),
                  value: state.subRefreshAutoConfirm,
                  onChanged: (v) => state.setSubRefreshAutoConfirm(v),
                ),
              ],
            ),
          ),
          if (!state.simpleSettings)
            SettingsGroup(
              title: t.techSectionAdvanced,
              subtitle: t.smartConnectAdvancedHint,
              icon: Icons.tune_rounded,
              children: [
                SwitchListTile(
                  title: Text(t.smartVerifyTunnel),
                  subtitle: Text(t.smartVerifyTunnelHint),
                  value: state.smartVerifyTunnel,
                  onChanged: null,
                ),
                SwitchListTile(
                  title: Text(t.smartThoroughProbe),
                  subtitle: Text(t.smartThoroughProbeHint),
                  value: state.smartThoroughProbe,
                  onChanged: state.smartConnect
                      ? state.setSmartThoroughProbe
                      : null,
                ),
                SwitchListTile(
                  title: Text(t.smartPreferWinner),
                  subtitle: Text(t.smartPreferWinnerHint),
                  value: state.smartPreferWinner,
                  onChanged: state.smartConnect
                      ? state.setSmartPreferWinner
                      : null,
                ),
                SwitchListTile(
                  title: Text(t.smartStrictVerify),
                  subtitle: Text(t.smartStrictVerifyHint),
                  value: state.smartStrictVerify,
                  onChanged: state.smartConnect
                      ? state.setSmartStrictVerify
                      : null,
                ),
                ListTile(
                  title: Text(t.smartMaxStarts),
                  subtitle: Text(t.smartMaxStartsHint(state.smartMaxStarts)),
                ),
                Slider(
                  value: state.smartMaxStarts.toDouble(),
                  min: 1,
                  max: 10,
                  divisions: 9,
                  label: '${state.smartMaxStarts}',
                  onChanged: state.smartConnect
                      ? (v) => state.setSmartMaxStarts(v.round())
                      : null,
                ),
                ListTile(
                  title: Text(t.smartShortlist),
                  subtitle: Text(t.smartShortlistHint(state.smartShortlist)),
                ),
                Slider(
                  value: state.smartShortlist.toDouble(),
                  min: 4,
                  max: 24,
                  divisions: 20,
                  label: '${state.smartShortlist}',
                  onChanged: state.smartConnect
                      ? (v) => state.setSmartShortlist(v.round())
                      : null,
                ),
              ],
            ),
          RadioGroup<VpnCorePreference>(
            groupValue: state.corePreference,
            onChanged: (v) {
              if (v != null) state.setCorePreference(v);
            },
            child: SettingsGroup(
              title: t.vpnCore,
              subtitle: isDesktopHost ? t.vpnCoreHintDesktop : t.vpnCoreHint,
              icon: Icons.memory_rounded,
              children: [
                RadioListTile<VpnCorePreference>(
                  title: Text(t.vpnCoreAuto),
                  subtitle: Text(t.vpnCoreAutoHint),
                  value: VpnCorePreference.auto,
                ),
                RadioListTile<VpnCorePreference>(
                  title: Text(t.vpnCoreXray),
                  subtitle: Text(t.vpnCoreXrayHint),
                  value: VpnCorePreference.xray,
                ),
                RadioListTile<VpnCorePreference>(
                  title: Text(t.vpnCoreSingbox),
                  value: VpnCorePreference.singbox,
                ),
                RadioListTile<VpnCorePreference>(
                  title: Text(t.vpnCoreMihomo),
                  subtitle: Text(t.vpnCoreMihomoHint),
                  value: VpnCorePreference.mihomo,
                ),
              ],
            ),
          ),
          SettingsGroup(
            title: t.isRu
                ? 'Перед удалением приложения'
                : 'Before uninstalling',
            icon: Icons.delete_outline_rounded,
            children: [
              ListTile(
                title: Text(
                  t.isRu
                      ? 'Экспортировать данные и убрать VPN-конфигурации'
                      : 'Export data and remove VPN configurations',
                ),
                subtitle: Text(
                  t.isRu
                      ? 'Сохраните файл резервной копии, затем удалите приложение средствами системы.'
                      : 'Save the backup file, then uninstall the app using the system.',
                ),
                onTap: () async {
                  if (!await confirmPlaintextBackup(context, t)) return;
                  if (!context.mounted) return;
                  await state.exportBackup();
                  await state.prepareForRemoval();
                },
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _BatteryExemptTile extends StatefulWidget {
  const _BatteryExemptTile();

  @override
  State<_BatteryExemptTile> createState() => _BatteryExemptTileState();
}

class _BatteryExemptTileState extends State<_BatteryExemptTile>
    with WidgetsBindingObserver {
  var _unrestricted = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  Future<void> _refresh() async {
    final on = await AndroidIntents.isIgnoringBatteryOptimizations();
    if (mounted) setState(() => _unrestricted = on);
  }

  @override
  Widget build(BuildContext context) {
    final t = AppStateScope.of(context).t;
    return ListTile(
      leading: const SettingsLeadingIcon(Icons.battery_charging_full_rounded),
      title: Text(t.batteryUnrestricted),
      subtitle: Text(
        _unrestricted ? t.batteryUnrestrictedOn : t.batteryUnrestrictedOff,
      ),
      trailing: const Icon(Icons.chevron_right_rounded),
      onTap: () async {
        await AndroidIntents.openBatteryOptimizationSettings();
        await _refresh();
      },
    );
  }
}

class _KillSwitchTile extends StatelessWidget {
  const _KillSwitchTile();

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final t = state.t;
    final selected = state.selectedProfile;
    final limited =
        state.activeCore == VpnCoreId.amneziaWg ||
        state.activeCore == VpnCoreId.trusttunnel ||
        selected?.protocol == ProxyProtocol.awg ||
        selected?.protocol == ProxyProtocol.trusttunnel;
    return SwitchListTile(
      secondary: const SettingsLeadingIcon(Icons.gpp_maybe_rounded),
      title: Text(t.killSwitch),
      subtitle: Text(
        limited
            ? '${t.killSwitchHint}\n${t.killSwitchLimited}'
            : t.killSwitchHint,
      ),
      value: state.killSwitch,
      onChanged: state.setKillSwitch,
    );
  }
}

class _AlwaysOnVpnTile extends StatelessWidget {
  const _AlwaysOnVpnTile();

  @override
  Widget build(BuildContext context) {
    final t = AppStateScope.of(context).t;
    return ListTile(
      leading: const SettingsLeadingIcon(Icons.vpn_lock_rounded),
      title: Text(t.alwaysOnVpn),
      subtitle: Text(t.alwaysOnVpnHint),
      trailing: const Icon(Icons.chevron_right_rounded),
      onTap: AndroidIntents.openVpnSettings,
    );
  }
}

class _HomeWifiTile extends StatefulWidget {
  const _HomeWifiTile();

  @override
  State<_HomeWifiTile> createState() => _HomeWifiTileState();
}

class _HomeWifiTileState extends State<_HomeWifiTile>
    with WidgetsBindingObserver {
  WifiSnapshot _net = const WifiSnapshot(onWifi: false);
  final _ssidCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ssidCtrl.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  Future<void> _refresh() async {
    final snap = await NetworkIdentity.snapshot();
    if (mounted) setState(() => _net = snap);
  }

  Future<void> _addTyped() async {
    final v = _ssidCtrl.text;
    _ssidCtrl.clear();
    await AppStateScope.read(context).addHomeWifiSsid(v);
  }

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final t = state.t;
    final current = _net.ssid;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(t.homeWifiTitle, style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 4),
          Text(
            t.homeWifiHint,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            !_net.onWifi
                ? t.homeWifiNotWifi
                : (current == null || current.isEmpty)
                ? t.homeWifiUnknown
                : t.homeWifiCurrent(current),
            style: Theme.of(context).textTheme.bodySmall,
          ),
          if (_net.onWifi && current != null && current.isNotEmpty)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => state.addHomeWifiSsid(current),
                icon: const Icon(Icons.home_rounded, size: 18),
                label: Text(t.homeWifiMarkCurrent),
              ),
            ),
          if (state.homeWifiSsids.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                t.homeWifiEmpty,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          for (final ssid in state.homeWifiSsids)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text(ssid),
              trailing: IconButton(
                icon: const Icon(Icons.close_rounded),
                onPressed: () => state.removeHomeWifiSsid(ssid),
              ),
            ),
          TextField(
            controller: _ssidCtrl,
            decoration: InputDecoration(
              labelText: t.homeWifiAdd,
              suffixIcon: IconButton(
                icon: const Icon(Icons.add_rounded),
                onPressed: _addTyped,
              ),
            ),
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _addTyped(),
          ),
        ],
      ),
    );
  }
}

Future<void> _showPointsHelp(BuildContext context, AppStrings t) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (_) => _PointsHelpSheet(t: t),
  );
}

class _PointsHelpSheet extends StatelessWidget {
  const _PointsHelpSheet({required this.t});

  final AppStrings t;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final ms = t.isRu ? 'мс' : 'ms';
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                t.pointsTitle,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                t.pointsFootnote,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Icon(
                    Icons.military_tech_rounded,
                    size: 18,
                    color: scheme.tertiary,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    t.isRu ? 'Максимум 21 балл' : 'Maximum 21 points',
                    style: theme.textTheme.labelLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    t.isRu ? 'выше — лучше' : 'higher is better',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              _PointsSection(
                title: t.pointsPing,
                rows: [
                  _PointRowData('≤100 $ms', '+5'),
                  _PointRowData('≤200 $ms', '+3'),
                  _PointRowData('≤350 $ms', '+1'),
                  _PointRowData('≤600 $ms', '0'),
                  _PointRowData('>600 $ms', '−2…−6'),
                ],
              ),
              _PointsSection(
                title: t.pointsProtocol,
                rows: [
                  _PointRowData(t.pointsModern, '+2'),
                  _PointRowData(t.pointsFavorite, '+4'),
                ],
              ),
              _PointsSection(
                title: t.pointsCountry,
                rows: [
                  _PointRowData(t.pointsSelected, '+1'),
                  _PointRowData(t.pointsFavoriteF, '+3'),
                ],
              ),
              _PointsSection(
                title: t.pointsHistory,
                rows: [
                  _PointRowData(t.isRu ? 'Успех' : 'Success', '+2'),
                  _PointRowData(t.isRu ? 'Сбой' : 'Failure', '−4'),
                ],
                hint: t.pointsHistoryHint,
              ),
              const SizedBox(height: 4),
              Text(
                t.pointsHigher,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PointRowData {
  const _PointRowData(this.label, this.value);

  final String label;
  final String value;
}

class _PointsSection extends StatelessWidget {
  const _PointsSection({required this.title, required this.rows, this.hint});

  final String title;
  final List<_PointRowData> rows;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: theme.textTheme.labelMedium?.copyWith(
              color: scheme.onSurfaceVariant,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: Text(rows[i].label, style: theme.textTheme.bodyMedium),
                ),
                _PointBadge(value: rows[i].value),
              ],
            ),
          ],
          if (hint != null) ...[
            const SizedBox(height: 8),
            Text(
              hint!,
              style: theme.textTheme.labelSmall?.copyWith(
                color: scheme.onSurfaceVariant,
                height: 1.3,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _PointBadge extends StatelessWidget {
  const _PointBadge({required this.value});

  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(
        color: scheme.primary.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        value,
        style: theme.textTheme.labelMedium?.copyWith(
          color: scheme.primary,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}
