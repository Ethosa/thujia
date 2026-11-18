import 'package:flutter/material.dart';
import 'package:vpn_mastery/services/app_state.dart';
import 'package:vpn_mastery/services/tun_tech_options.dart';
import 'package:vpn_mastery/widgets/desktop_narrow.dart';
import 'package:vpn_mastery/widgets/settings_group.dart';

class TechVpnSettingsPage extends StatelessWidget {
  const TechVpnSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final t = state.t;
    final tech = state.tunTech;

    return Scaffold(
      appBar: chromeAppBar(context, title: t.settingsTechVpn),
      body: DesktopSettingsView(
        cards: [
          SettingsGroup(
            title: t.techSectionTun,
            icon: Icons.lan_rounded,
            children: [
              ListTile(
                leading: const SettingsLeadingIcon(Icons.straighten_rounded),
                title: Text(t.techMtu),
                subtitle: Text(t.techMtuHint),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final m in TunTechOptions.mtuChoices)
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: ChoiceChip(
                            label: Text('$m'),
                            visualDensity: VisualDensity.compact,
                            selected: tech.mtu == m,
                            onSelected: (_) =>
                                state.setTunTech(tech.copyWith(mtu: m)),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              ListTile(
                leading: const SettingsLeadingIcon(Icons.layers_rounded),
                title: Text(t.techStack),
                subtitle: Text(t.techStackHint),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final e in TunStackPreference.values)
                      ChoiceChip(
                        label: Text(switch (e) {
                          TunStackPreference.gvisor => t.techStackGvisor,
                          TunStackPreference.system => t.techStackSystem,
                          TunStackPreference.mixed => t.techStackMixed,
                        }),
                        selected: tech.stack == e,
                        onSelected: (_) =>
                            state.setTunTech(tech.copyWith(stack: e)),
                      ),
                  ],
                ),
              ),
              SwitchListTile(
                secondary: const SettingsLeadingIcon(Icons.alt_route_rounded),
                title: Text(t.techStrictRoute),
                subtitle: Text(t.techStrictRouteHint),
                value: tech.strictRoute,
                onChanged: (v) =>
                    state.setTunTech(tech.copyWith(strictRoute: v)),
              ),
              SwitchListTile(
                secondary: const SettingsLeadingIcon(Icons.call_split_rounded),
                title: Text(t.techUseFragment),
                subtitle: Text(t.techUseFragmentHint),
                value: tech.useFragment,
                onChanged: (v) =>
                    state.setTunTech(tech.copyWith(useFragment: v)),
              ),
              SwitchListTile(
                secondary: const SettingsLeadingIcon(Icons.hub_rounded),
                title: Text(t.techUseMux),
                subtitle: Text(t.techUseMuxHint),
                value: tech.useMux,
                onChanged: (v) => state.setTunTech(tech.copyWith(useMux: v)),
              ),
              SwitchListTile(
                secondary: const SettingsLeadingIcon(Icons.filter_1_rounded),
                title: Text(t.techIpv6),
                subtitle: Text(t.techIpv6Hint),
                value: tech.enableIpv6,
                onChanged: (v) =>
                    state.setTunTech(tech.copyWith(enableIpv6: v)),
              ),
              SwitchListTile(
                secondary: const SettingsLeadingIcon(Icons.home_rounded),
                title: Text(t.techAllowLan),
                subtitle: Text(t.techAllowLanHint),
                value: tech.allowLan,
                onChanged: (v) =>
                    state.setTunTech(tech.copyWith(allowLan: v)),
              ),
            ],
          ),
          SettingsGroup(
            title: t.techSectionDns,
            subtitle: t.techDnsRemoteProtocolHint,
            icon: Icons.dns_rounded,
            children: [
              ListTile(
                title: Text(t.techDnsRemoteProtocol),
                subtitle: Text(t.techDnsRemoteProtocolHint),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final e in DnsRemoteProtocol.values)
                      ChoiceChip(
                        label: Text(switch (e) {
                          DnsRemoteProtocol.udp => t.techDnsProtoUdp,
                          DnsRemoteProtocol.tls => t.techDnsProtoTls,
                          DnsRemoteProtocol.https => t.techDnsProtoHttps,
                        }),
                        selected: tech.dnsRemoteProtocol == e,
                        onSelected: (_) => state.setTunTech(
                          tech.copyWith(dnsRemoteProtocol: e),
                        ),
                      ),
                  ],
                ),
              ),
              ListTile(
                title: Text(t.techDnsRemote),
                subtitle: Text(tech.dnsRemote),
                trailing: const Icon(Icons.edit_outlined),
                onTap: () => _editDns(
                  context,
                  title: t.techDnsRemote,
                  initial: tech.dnsRemote,
                  onSave: (v) => state.setTunTech(tech.copyWith(dnsRemote: v)),
                ),
              ),
              ListTile(
                title: Text(t.techDnsLocal),
                subtitle: Text(tech.dnsLocal),
                trailing: const Icon(Icons.edit_outlined),
                onTap: () => _editDns(
                  context,
                  title: t.techDnsLocal,
                  initial: tech.dnsLocal,
                  onSave: (v) => state.setTunTech(tech.copyWith(dnsLocal: v)),
                ),
              ),
              ListTile(
                title: Text(t.techDnsStrategy),
                subtitle: Text(t.techDnsStrategyHint),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final e in DnsStrategyPreference.values)
                      ChoiceChip(
                        label: Text(switch (e) {
                          DnsStrategyPreference.ipv4Only => t.techDnsIpv4Only,
                          DnsStrategyPreference.preferIpv4 =>
                            t.techDnsPreferIpv4,
                          DnsStrategyPreference.preferIpv6 =>
                            t.techDnsPreferIpv6,
                          DnsStrategyPreference.ipv6Only => t.techDnsIpv6Only,
                        }),
                        selected: tech.dnsStrategy == e,
                        onSelected: (_) =>
                            state.setTunTech(tech.copyWith(dnsStrategy: e)),
                      ),
                  ],
                ),
              ),
            ],
          ),
          SettingsGroup(
            title: t.techSectionAdvanced,
            icon: Icons.tune_rounded,
            children: [
              ListTile(
                title: Text(t.techSniffTimeout),
                subtitle: Text(t.techSniffTimeoutHint),
              ),
              Slider(
                value: tech.sniffTimeoutMs.toDouble().clamp(50, 2000),
                min: 50,
                max: 2000,
                divisions: 39,
                label: '${tech.sniffTimeoutMs} ms',
                onChanged: (v) =>
                    state.setTunTech(tech.copyWith(sniffTimeoutMs: v.round())),
              ),
              ListTile(
                title: Text(t.techLogLevel),
                subtitle: Text(t.techLogLevelHint),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final e in VpnLogLevel.values)
                      ChoiceChip(
                        label: Text(switch (e) {
                          VpnLogLevel.warn => t.techLogWarn,
                          VpnLogLevel.info => t.techLogInfo,
                          VpnLogLevel.debug => t.techLogDebug,
                          VpnLogLevel.trace => t.techLogTrace,
                        }),
                        selected: tech.logLevel == e,
                        onSelected: (_) =>
                            state.setTunTech(tech.copyWith(logLevel: e)),
                      ),
                  ],
                ),
              ),
              SwitchListTile(
                secondary: const SettingsLeadingIcon(Icons.route_rounded),
                title: Text(t.techTrafficTrace),
                subtitle: Text(t.techTrafficTraceHint),
                value: tech.trafficTrace,
                onChanged: (v) =>
                    state.setTunTech(tech.copyWith(trafficTrace: v)),
              ),
            ],
          ),
          SettingsGroup(
            children: [
              ListTile(
                leading: const SettingsLeadingIcon(Icons.restart_alt_rounded),
                title: Text(t.techResetDefaults),
                onTap: () => state.setTunTech(const TunTechOptions()),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _editDns(
    BuildContext context, {
    required String title,
    required String initial,
    required Future<void> Function(String) onSave,
  }) async {
    final controller = TextEditingController(text: initial);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(hintText: '8.8.8.8'),
          keyboardType: TextInputType.url,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(MaterialLocalizations.of(ctx).cancelButtonLabel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(MaterialLocalizations.of(ctx).okButtonLabel),
          ),
        ],
      ),
    );
    if (ok == true) {
      final v = controller.text.trim();
      if (v.isNotEmpty) await onSave(v);
    }
    controller.dispose();
  }
}
