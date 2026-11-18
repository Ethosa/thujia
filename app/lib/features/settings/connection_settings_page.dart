import 'package:flutter/material.dart';
import 'package:vpn_mastery/features/vpn/core_router.dart';
import 'package:vpn_mastery/platform/android_intents.dart';
import 'package:vpn_mastery/platform/host.dart';
import 'package:vpn_mastery/platform/network_identity.dart';
import 'package:vpn_mastery/services/app_state.dart';
import 'package:vpn_mastery/services/connect_policy.dart';
import 'package:vpn_mastery/features/settings/smart_country_dialog.dart';
import 'package:vpn_mastery/models/profile.dart';
import 'package:vpn_mastery/utils/country_code.dart';
import 'package:vpn_mastery/widgets/desktop_narrow.dart';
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
                title: Text(t.isRu ? 'Как считаются баллы' : 'How points work'),
                subtitle: Text(
                  t.isRu
                      ? 'Современный протокол +2 · пинг до 100 мс +5, до 200 мс +3, до 350 мс +1 · выбранная страна +1 · любимая страна +3 · любимый протокол +4. История работы: от −12 до +6. Баллы не заменяют проверку туннеля.'
                      : 'Modern protocol +2 · ping up to 100 ms +5, 200 ms +3, 350 ms +1 · selected country +1 · favorite country +3 · preferred protocol +4. Reliability: −12 to +6. Tunnel verification is still required.',
                ),
              ),
              SwitchListTile(
                title: Text(
                  t.isRu
                      ? 'Показывать баллы приоритета'
                      : 'Show priority points',
                ),
                subtitle: Text(
                  t.isRu
                      ? 'Скрыто по умолчанию; сортировка по баллам выбирается отдельно'
                      : 'Hidden by default; priority sorting is selected separately',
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
              RadioListTile<LaunchConnectPolicy>(
                title: Text(t.launchConnectNever),
                subtitle: Text(t.launchConnectNeverHint),
                value: LaunchConnectPolicy.never,
                groupValue: state.launchConnectPolicy,
                onChanged: state.smartConnect
                    ? (v) {
                        if (v != null) state.setLaunchConnectPolicy(v);
                      }
                    : null,
              ),
              RadioListTile<LaunchConnectPolicy>(
                title: Text(t.launchConnectAlways),
                subtitle: Text(t.launchConnectAlwaysHint),
                value: LaunchConnectPolicy.always,
                groupValue: state.launchConnectPolicy,
                onChanged: state.smartConnect
                    ? (v) {
                        if (v != null) state.setLaunchConnectPolicy(v);
                      }
                    : null,
              ),
              RadioListTile<LaunchConnectPolicy>(
                title: Text(t.launchConnectAway),
                subtitle: Text(t.launchConnectAwayHint),
                value: LaunchConnectPolicy.awayFromHome,
                groupValue: state.launchConnectPolicy,
                onChanged: state.smartConnect
                    ? (v) {
                        if (v != null) state.setLaunchConnectPolicy(v);
                      }
                    : null,
              ),
              const _HomeWifiTile(),
              if (!isDesktopHost) const _AlwaysOnVpnTile(),
              if (!isDesktopHost) const _BatteryExemptTile(),
            ],
          ),
          SettingsGroup(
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
                  groupValue: state.subRefreshInterval,
                  onChanged: (v) {
                    if (v != null) state.setSubRefreshInterval(v);
                  },
                ),
            ],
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
          SettingsGroup(
            title: t.vpnCore,
            subtitle: isDesktopHost ? t.vpnCoreHintDesktop : t.vpnCoreHint,
            icon: Icons.memory_rounded,
            children: [
              RadioListTile<VpnCorePreference>(
                title: Text(t.vpnCoreAuto),
                subtitle: Text(t.vpnCoreAutoHint),
                value: VpnCorePreference.auto,
                groupValue: state.corePreference,
                onChanged: (v) {
                  if (v != null) state.setCorePreference(v);
                },
              ),
              RadioListTile<VpnCorePreference>(
                title: Text(t.vpnCoreXray),
                subtitle: Text(t.vpnCoreXrayHint),
                value: VpnCorePreference.xray,
                groupValue: state.corePreference,
                onChanged: (v) {
                  if (v != null) state.setCorePreference(v);
                },
              ),
              RadioListTile<VpnCorePreference>(
                title: Text(t.vpnCoreSingbox),
                value: VpnCorePreference.singbox,
                groupValue: state.corePreference,
                onChanged: (v) {
                  if (v != null) state.setCorePreference(v);
                },
              ),
              RadioListTile<VpnCorePreference>(
                title: Text(t.vpnCoreMihomo),
                subtitle: Text(t.vpnCoreMihomoHint),
                value: VpnCorePreference.mihomo,
                groupValue: state.corePreference,
                onChanged: (v) {
                  if (v != null) state.setCorePreference(v);
                },
              ),
            ],
          ),
          SettingsGroup(
            title: t.isRu ? 'Перед удалением приложения' : 'Before uninstalling',
            icon: Icons.delete_outline_rounded,
            children: [
              ListTile(
                title: Text(t.isRu
                    ? 'Экспортировать данные и убрать VPN-конфигурации'
                    : 'Export data and remove VPN configurations'),
                subtitle: Text(t.isRu
                    ? 'Сохраните файл резервной копии, затем удалите приложение средствами системы.'
                    : 'Save the backup file, then uninstall the app using the system.'),
                onTap: () async {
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
