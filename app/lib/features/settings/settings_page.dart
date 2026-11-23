import 'dart:async';

import 'package:flutter/material.dart';
import 'package:vpn_mastery/features/dashboard/dashboard_page.dart';
import 'package:vpn_mastery/features/settings/about_page.dart';
import 'package:vpn_mastery/features/settings/bypass_settings_page.dart';
import 'package:vpn_mastery/features/settings/connection_settings_page.dart';
import 'package:vpn_mastery/features/settings/diagnostics_page.dart';
import 'package:vpn_mastery/features/settings/display_settings_page.dart';
import 'package:vpn_mastery/features/settings/ping_settings_page.dart';
import 'package:vpn_mastery/features/settings/tech_vpn_settings_page.dart';
import 'package:vpn_mastery/features/vpn/core_router.dart';
import 'package:vpn_mastery/l10n/app_strings.dart';
import 'package:vpn_mastery/platform/host.dart';
import 'package:vpn_mastery/services/app_bypass.dart';
import 'package:vpn_mastery/services/app_state.dart';
import 'package:vpn_mastery/services/connect_policy.dart';
import 'package:vpn_mastery/services/ping_service.dart';
import 'package:vpn_mastery/services/tun_tech_options.dart';
import 'package:vpn_mastery/theme/app_palette.dart';
import 'package:vpn_mastery/utils/country_code.dart';
import 'package:vpn_mastery/widgets/app_page_route.dart';
import 'package:vpn_mastery/widgets/desktop_narrow.dart';
import 'package:vpn_mastery/widgets/desktop_scroll.dart';
import 'package:vpn_mastery/widgets/settings_group.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final t = state.t;
    unawaited(state.bridge.aboutInfo());
    if (!isDesktopHost) {
      unawaited(state.refreshNotificationPermission());
    }

    String pingSubtitle() {
      final method = switch (state.pingMethod) {
        PingMethod.tcp => t.pingMethodTcp,
        PingMethod.through => t.pingMethodThrough,
      };
      final sort = switch (state.sortMode) {
        ServerSortMode.subscription => t.sortAsSubscription,
        ServerSortMode.country => t.sortByCountry,
        ServerSortMode.ping => t.sortByPing,
        ServerSortMode.priority => t.isRu ? 'По приоритету' : 'By priority',
      };
      final bits = <String>[
        if (state.autoPing) t.autoPingEvery(state.autoPingInterval.seconds),
        if (state.measureServerSpeed) t.measureServerSpeed,
        sort,
        method,
      ];
      return bits.join(' · ');
    }

    String bypassSubtitle() {
      final mode = switch (state.bypassMode) {
        AppBypassMode.off => t.appBypassOff,
        AppBypassMode.exclude => t.appBypassExclude,
        AppBypassMode.include => t.appBypassInclude,
      };
      final bits = <String>[
        mode,
        if (state.bypassMode != AppBypassMode.off)
          t.appsSelected(state.bypassPackages.length),
        if (state.bypassHosts.isNotEmpty)
          t.hostsSelected(state.bypassHosts.length),
      ];
      return bits.join(' · ');
    }

    String connectionSubtitle() {
      final bits = <String>[
        if (state.smartConnect) t.smartConnect,
        if (state.smartConnect &&
            state.launchConnectPolicy == LaunchConnectPolicy.always)
          t.launchConnectAlways,
        if (state.smartConnect &&
            state.launchConnectPolicy == LaunchConnectPolicy.awayFromHome)
          t.launchConnectAway,
        switch (state.corePreference) {
          VpnCorePreference.auto => t.vpnCoreAuto,
          VpnCorePreference.singbox => t.vpnCoreSingbox,
          VpnCorePreference.xray => t.vpnCoreXray,
          VpnCorePreference.mihomo => t.vpnCoreMihomo,
        },
      ];
      return bits.join(' · ');
    }

    String techSubtitle() {
      final tech = state.tunTech;
      final stack = switch (tech.stack) {
        TunStackPreference.gvisor => t.techStackGvisor,
        TunStackPreference.system => t.techStackSystem,
        TunStackPreference.mixed => t.techStackMixed,
      };
      final dns = switch (tech.dnsStrategy) {
        DnsStrategyPreference.ipv4Only => t.techDnsIpv4Only,
        DnsStrategyPreference.preferIpv4 => t.techDnsPreferIpv4,
        DnsStrategyPreference.preferIpv6 => t.techDnsPreferIpv6,
        DnsStrategyPreference.ipv6Only => t.techDnsIpv6Only,
      };
      return 'MTU ${tech.mtu} · $stack · $dns';
    }

    String displaySubtitle() {
      final themeLabel = switch (state.appThemeMode) {
        AppThemeMode.system => t.themeSystem,
        AppThemeMode.light => t.themeLight,
        AppThemeMode.dark => t.themeDark,
      };
      final label = switch (state.countryLabelMode) {
        CountryLabelMode.flag => t.countryLabelFlag,
        CountryLabelMode.code => t.countryLabelCode,
        CountryLabelMode.name => t.countryLabelName,
      };
      final lang = state.locale == AppLocale.ru ? t.languageRu : t.languageEn;
      if (isDesktopHost) {
        return '$themeLabel · $label · $lang · ${state.desktopUiScalePercent}%';
      }
      return '$themeLabel · $label · $lang';
    }

    final groups = <Widget>[
      if (!isDesktopHost)
        SettingsGroup(
          title: t.navDashboard,
          icon: Icons.insights_rounded,
          children: [
            ListTile(
              leading: const SettingsLeadingIcon(Icons.insights_rounded),
              title: Text(t.navDashboard),
              subtitle: Text(t.dashTraffic),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => openAppPage(context, const DashboardPage()),
            ),
          ],
        ),
      SettingsGroup(
        title: t.settingsSectionConnection,
        icon: Icons.vpn_lock_rounded,
        children: [
          ListTile(
            leading: const SettingsLeadingIcon(Icons.bolt_rounded),
            title: Text(t.settingsConnection),
            subtitle: Text(connectionSubtitle(), maxLines: 2),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => openAppPage(context, const ConnectionSettingsPage()),
          ),
          if (!state.simpleSettings)
            ListTile(
              leading: const SettingsLeadingIcon(Icons.tune_rounded),
              title: Text(t.settingsTechVpn),
              subtitle: Text(techSubtitle(), maxLines: 2),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => openAppPage(context, const TechVpnSettingsPage()),
            ),
          ListTile(
            leading: const SettingsLeadingIcon(Icons.speed_rounded),
            title: Text(t.settingsPing),
            subtitle: Text(pingSubtitle(), maxLines: 2),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => openAppPage(context, const PingSettingsPage()),
          ),
          ListTile(
            leading: const SettingsLeadingIcon(Icons.alt_route_rounded),
            title: Text(t.settingsBypass),
            subtitle: Text(bypassSubtitle(), maxLines: 2),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => openAppPage(context, const BypassSettingsPage()),
          ),
          if (!isDesktopHost)
            ListTile(
              leading: const SettingsLeadingIcon(Icons.notifications_outlined),
              title: Text(t.settingsNotifications),
              subtitle: Text(
                state.androidNotificationsEnabled
                    ? t.settingsNotificationsOn
                    : t.settingsNotificationsOff,
                maxLines: 2,
              ),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => unawaited(state.openNotificationSettings()),
            ),
        ],
      ),
      SettingsGroup(
        title: t.settingsSectionDisplay,
        icon: Icons.display_settings_rounded,
        children: [
          ListTile(
            leading: const SettingsLeadingIcon(Icons.display_settings_rounded),
            title: Text(t.settingsDisplay),
            subtitle: Text(displaySubtitle(), maxLines: 2),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => openAppPage(context, const DisplaySettingsPage()),
          ),
        ],
      ),
      SettingsGroup(
        title: t.settingsSectionHelp,
        icon: Icons.help_outline_rounded,
        children: [
          ListTile(
            leading: const SettingsLeadingIcon(Icons.bug_report_rounded),
            title: Text(t.settingsDiagnostics),
            // Surfacing the journal state here is the only way to see it
            // from the phone settings without opening Diagnostics.
            subtitle: Text(
              '${t.settingsDiagnosticsHint} · ${_journalLabel(state, t)}',
              maxLines: 2,
            ),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => openAppPage(context, const DiagnosticsPage()),
          ),
          ListTile(
            leading: const SettingsLeadingIcon(Icons.info_outline_rounded),
            title: Text(t.settingsAbout),
            subtitle: Text(t.settingsAboutHint, maxLines: 2),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => openAppPage(context, const AboutPage()),
          ),
        ],
      ),
    ];

    if (!isDesktopHost) {
      return Scaffold(
        appBar: AppBar(title: Text(t.settings)),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: groups,
        ),
      );
    }

    return Scaffold(
      body: DesktopSettingsFrame(
        child: AppListView(
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
          children: [
            Text(
              t.settings,
              style: Theme.of(
                context,
              ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 16),
            LayoutBuilder(
              builder: (context, constraints) {
                final wide = constraints.maxWidth >= 720;
                if (!wide) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      groups[0],
                      const SizedBox(height: 20),
                      groups[1],
                      const SizedBox(height: 20),
                      groups[2],
                    ],
                  );
                }
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 5, child: groups[0]),
                    const SizedBox(width: 20),
                    Expanded(
                      flex: 4,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          groups[1],
                          const SizedBox(height: 20),
                          groups[2],
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
String _journalLabel(AppState state, AppStrings t) {
  if (!state.diagLogEnabled) return t.diagLogStateOff;
  final level = switch (state.diagLogLevel) {
    DiagLogLevel.errors => t.diagLevelErrors,
    DiagLogLevel.normal => t.diagLevelNormal,
    DiagLogLevel.verbose => t.diagLevelVerbose,
  };
  return t.diagLogStateOn(level);
}
