import 'package:flutter/material.dart';
import 'package:vpn_mastery/features/settings/license_text_page.dart';
import 'package:vpn_mastery/features/vpn/core_router.dart';
import 'package:vpn_mastery/platform/host.dart';
import 'package:vpn_mastery/platform/libbox_bridge.dart';
import 'package:vpn_mastery/services/app_state.dart';
import 'package:vpn_mastery/services/update_service.dart';
import 'package:vpn_mastery/widgets/app_page_route.dart';
import 'package:vpn_mastery/widgets/desktop_narrow.dart';
import 'package:vpn_mastery/widgets/settings_group.dart';
import 'package:vpn_mastery/widgets/update_sheet.dart';

class AboutPage extends StatefulWidget {
  const AboutPage({super.key});

  @override
  State<AboutPage> createState() => _AboutPageState();
}

class _AboutPageState extends State<AboutPage> {
  final _updates = UpdateService();
  AboutInfo? _info;
  UpdateCheck? _update;
  var _updateChecking = false;
  String? _updateError;
  var _started = false;

  @override
  void dispose() {
    _updates.dispose();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load();
    });
  }

  Future<void> _load() async {
    try {
      final info = await AppStateScope.read(context).bridge.aboutInfo();
      if (!mounted) return;
      setState(() => _info = info);
    } catch (_) {
      if (!mounted) return;
      setState(() => _info = AboutInfo.unknown());
    }
    if (mounted) _checkUpdates(silent: true);
  }

  Future<void> _checkUpdates({bool silent = false}) async {
    if (_updateChecking) return;
    setState(() {
      _updateChecking = true;
      _updateError = null;
    });
    try {
      final check = await _updates.check();
      if (!mounted) return;
      setState(() {
        _update = check;
        _updateChecking = false;
      });
      if (!silent && !check.hasUpdate) {
        _snack(AppStateScope.read(context).t.updateUpToDate);
      }
    } catch (e) {
      if (!mounted) return;
      final message = e.toString();
      setState(() {
        _updateChecking = false;
        _updateError = message;
      });
      if (!silent) {
        _snack(AppStateScope.read(context).t.updateFailed(message));
      }
    }
  }

  Future<void> _openUpdate() async {
    final check = _update;
    if (check == null) return;
    final state = AppStateScope.read(context);
    await showUpdateSheet(
      context,
      check: check,
      service: _updates,
      t: state.t,
      onOpenUrl: state.bridge.openUri,
    );
  }

  void _snack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(text)),
    );
  }

  Widget _logo(double size) {
    final px = (size * MediaQuery.devicePixelRatioOf(context)).round().clamp(
      64,
      192,
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(size > 60 ? 18 : 16),
      child: Image.asset(
        'assets/icon/thujia.png',
        width: size,
        height: size,
        cacheWidth: px,
        cacheHeight: px,
        filterQuality: FilterQuality.low,
        fit: BoxFit.cover,
        gaplessPlayback: true,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.read(context);
    final t = state.t;
    final theme = Theme.of(context);
    final info = _info ?? AboutInfo.unknown();
    final coreLabel = switch (state.corePreference) {
      VpnCorePreference.auto => t.vpnCoreAuto,
      VpnCorePreference.singbox => t.vpnCoreSingbox,
      VpnCorePreference.xray => t.vpnCoreXray,
      VpnCorePreference.mihomo => t.vpnCoreMihomo,
    };
    final singboxLine =
        info.singboxVersion.trim().isEmpty || info.singboxVersion == '—'
        ? info.libboxVersion
        : info.singboxVersion;

    return Scaffold(
      appBar: chromeAppBar(context, title: t.settingsAbout),
      body: DesktopSettingsView(
        smoothScroll: false,
        header: isDesktopHost
            ? Row(
                children: [
                  _logo(56),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          info.appName,
                          style: theme.textTheme.headlineSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          t.aboutTaglineDesktop,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              )
            : Column(
                children: [
                  _logo(72),
                  const SizedBox(height: 12),
                  Text(
                    info.appName,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    t.aboutTagline,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
        cards: [
          SettingsGroup(
            title: t.aboutSectionUpdates,
            icon: Icons.system_update_rounded,
            children: [
              ListTile(
                leading: const Icon(Icons.system_update_rounded, size: 20),
                title: Text(
                  _update?.hasUpdate == true
                      ? t.updateAvailable(_update!.latestVersion)
                      : t.updateCheck,
                ),
                subtitle: Text(
                  _updateChecking
                      ? t.updateChecking
                      : _updateError != null
                      ? t.updateCheckFailed
                      : _update?.hasUpdate == true
                      ? t.updateTapForNotes
                      : t.updateUpToDate,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: _updateChecking
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Icon(
                        _update?.hasUpdate == true
                            ? Icons.chevron_right_rounded
                            : Icons.refresh_rounded,
                      ),
                onTap: _updateChecking
                    ? null
                    : () {
                        if (_update?.hasUpdate == true) {
                          _openUpdate();
                        } else {
                          _checkUpdates();
                        }
                      },
              ),
              if (_update?.hasUpdate == true)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
                  child: FilledButton.tonalIcon(
                    onPressed: _updateChecking ? null : _openUpdate,
                    icon: const Icon(Icons.notes_rounded, size: 18),
                    label: Text(t.updateWhatNew),
                  ),
                ),
            ],
          ),
          SettingsGroup(
            title: t.aboutSectionApp,
            icon: Icons.apps_rounded,
            children: [
              _row(t.aboutVersion, '${info.versionName} (${info.versionCode})'),
              _row(t.aboutProtocols, info.protocols),
              _row(t.aboutCorePref, coreLabel),
            ],
          ),
          SettingsGroup(
            title: t.aboutSectionEngines,
            icon: Icons.memory_rounded,
            children: [
              _row(t.aboutCores, info.cores),
              _row(t.aboutSingbox, singboxLine),
              _row(t.aboutXray, info.xrayVersion),
              _row(t.aboutMihomo, info.mihomoVersion),
              _row(t.aboutAwg, info.awgVersion),
              _row(t.aboutTrusttunnel, info.trusttunnelVersion),
              _row(t.aboutOlcrtc, info.olcrtcVersion),
            ],
          ),
          SettingsGroup(
            title: t.aboutSectionDevice,
            icon: isDesktopHost
                ? Icons.computer_rounded
                : Icons.phone_android_rounded,
            children: [
              if (!isDesktopHost)
                _row(
                  t.aboutAndroid,
                  '${info.androidRelease} · API ${info.androidSdk}',
                ),
              _row(t.aboutDevice, info.device),
              _row(t.aboutAbi, info.abi),
            ],
          ),
          SettingsGroup(
            title: t.aboutLicenses,
            icon: Icons.gavel_rounded,
            children: [
              ListTile(
                title: Text(t.aboutLicenseMieru),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => openAppPage(
                  context,
                  const LicenseTextPage(
                    title: 'Mieru',
                    asset: 'assets/licenses/mieru-GPL-3.0.txt',
                  ),
                ),
              ),
              ListTile(
                title: Text(t.aboutLicenseQwdtt),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => openAppPage(
                  context,
                  const LicenseTextPage(
                    title: 'qWDTT',
                    asset: 'assets/licenses/qwdtt-GPL-3.0.txt',
                  ),
                ),
              ),
              ListTile(
                title: Text(t.aboutLicenseOpenflux),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => openAppPage(
                  context,
                  const LicenseTextPage(
                    title: 'OpenFlux',
                    asset: 'assets/licenses/openflux-GPL-3.0.txt',
                  ),
                ),
              ),
              ListTile(
                title: Text(t.aboutLicenseCsqtt),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => openAppPage(
                  context,
                  const LicenseTextPage(
                    title: 'CSQTT',
                    asset:
                        'assets/licenses/csqtt-PolyForm-Noncommercial-1.0.0.txt',
                  ),
                ),
              ),
              ListTile(
                title: Text(t.aboutLicenseMihomo),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => openAppPage(
                  context,
                  const LicenseTextPage(
                    title: 'Mihomo',
                    asset: 'assets/licenses/mihomo-GPL-3.0.txt',
                  ),
                ),
              ),
            ],
          ),
        ],
        footer: Text(
          t.aboutMadeBy,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }

  Widget _row(String label, String value) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
