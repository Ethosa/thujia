import 'dart:async';

import 'package:flutter/material.dart';
import 'package:local_auth/local_auth.dart';
import 'package:vpn_mastery/l10n/app_strings.dart';
import 'package:vpn_mastery/platform/host.dart';
import 'package:vpn_mastery/platform/windows_host.dart';
import 'package:vpn_mastery/services/app_state.dart';
import 'package:vpn_mastery/theme/app_palette.dart';
import 'package:vpn_mastery/theme/theme_reveal.dart';
import 'package:vpn_mastery/utils/country_code.dart';
import 'package:vpn_mastery/widgets/country_flag_icon.dart';
import 'package:vpn_mastery/widgets/desktop_metrics.dart';
import 'package:vpn_mastery/widgets/desktop_narrow.dart';
import 'package:vpn_mastery/widgets/settings_group.dart';
import 'package:vpn_mastery/widgets/ui_feedback.dart';

class DisplaySettingsPage extends StatelessWidget {
  const DisplaySettingsPage({super.key});

  String _paletteLabel(AppStrings t, AppPalette p) => switch (p) {
    AppPalette.system =>
      isDesktopHost ? t.paletteSystemDesktop : t.paletteSystem,
    AppPalette.forest => t.paletteForest,
    AppPalette.ocean => t.paletteOcean,
    AppPalette.indigo => t.paletteIndigo,
    AppPalette.ember => t.paletteEmber,
    AppPalette.slate => t.paletteSlate,
    AppPalette.sand => t.paletteSand,
  };

  Widget _countryExample(
    BuildContext context,
    CountryLabelMode mode, {
    required bool russian,
  }) {
    const iso = 'US';
    final extra = switch (mode) {
      CountryLabelMode.flag => null,
      CountryLabelMode.code => iso,
      CountryLabelMode.name => CountryCode.localizedName(iso, russian: russian),
    };
    return Row(
      children: [
        const CountryFlagIcon(iso: iso, size: 22, radius: 6),
        if (extra != null) ...[
          const SizedBox(width: 10),
          Text(
            extra,
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final t = state.t;
    final russian = t.isRu;

    return Scaffold(
      appBar: chromeAppBar(context, title: t.settingsDisplay),
      body: DesktopSettingsView(
        cards: [
          SettingsGroup(
            title: t.appearance,
            icon: Icons.palette_rounded,
            children: [
              ListTile(
                leading: const SettingsLeadingIcon(Icons.brightness_6_rounded),
                title: Text(t.themeMode),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
                child: _ThemeModeControl(
                  selected: state.appThemeMode,
                  systemLabel: t.themeSystem,
                  lightLabel: t.themeLight,
                  darkLabel: t.themeDark,
                  onChanged: (mode) => state.setAppThemeMode(mode),
                ),
              ),
              ListTile(
                leading: const SettingsLeadingIcon(Icons.palette_rounded),
                title: Text(t.colorScheme),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
                child: Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    for (final p in AppPalette.values)
                      if (p != AppPalette.system || !isDesktopHost)
                        _PaletteDot(
                          palette: p,
                          selected: state.appPalette == p,
                          label: _paletteLabel(t, p),
                          onTap: () => state.setAppPalette(p),
                        ),
                  ],
                ),
              ),
              SwitchListTile(
                secondary: const SettingsLeadingIcon(Icons.view_stream_rounded),
                title: Text(t.denseUi),
                subtitle: Text(t.denseUiHint),
                value: state.denseUi,
                onChanged: state.setDenseUi,
              ),
              SwitchListTile(
                secondary: const SettingsLeadingIcon(
                  Icons.rounded_corner_rounded,
                ),
                title: Text(t.cardOutlines),
                subtitle: Text(t.cardOutlinesHint),
                value: state.showOutlines,
                onChanged: state.setShowOutlines,
              ),
              if (isDesktopHost)
                SwitchListTile(
                  secondary: const SettingsLeadingIcon(Icons.blur_on_rounded),
                  title: Text(t.hideAddresses),
                  subtitle: Text(t.hideAddressesHint),
                  value: state.hidePersonalInfo,
                  onChanged: state.setHidePersonalInfo,
                ),
              if (!isDesktopHost)
                SwitchListTile(
                  secondary: const SettingsLeadingIcon(Icons.lock_rounded),
                  title: Text(t.appLock),
                  subtitle: Text(t.appLockHint),
                  value: state.appLockEnabled,
                  onChanged: (v) => _setAppLock(context, state, v),
                ),
            ],
          ),
          if (isDesktopHost && !isWindowsHost)
            SettingsGroup(
              title: t.desktopUiScale,
              icon: Icons.format_size_rounded,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
                  child: SegmentedButton<int>(
                    showSelectedIcon: false,
                    segments: [
                      for (final p in kDesktopUiScalePercents)
                        ButtonSegment(value: p, label: Text('$p%')),
                    ],
                    selected: {state.desktopUiScalePercent},
                    onSelectionChanged: (s) {
                      if (s.isNotEmpty) {
                        state.setDesktopUiScalePercent(s.first);
                      }
                    },
                  ),
                ),
                SwitchListTile(
                  secondary: const SettingsLeadingIcon(
                    Icons.swipe_vertical_rounded,
                  ),
                  title: Text(t.smoothScrolling),
                  subtitle: Text(t.smoothScrollingHint),
                  value: state.smoothScrolling,
                  onChanged: state.setSmoothScrolling,
                ),
              ],
            ),
          if (isWindowsHost)
            SettingsGroup(
              title: t.windowsSection,
              icon: Icons.desktop_windows_rounded,
              children: [
                ListTile(
                  leading: const SettingsLeadingIcon(Icons.format_size_rounded),
                  title: Text(t.desktopUiScale),
                  subtitle: Text(t.desktopUiScaleHint),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
                  child: SegmentedButton<int>(
                    showSelectedIcon: false,
                    segments: [
                      for (final p in kDesktopUiScalePercents)
                        ButtonSegment(value: p, label: Text('$p%')),
                    ],
                    selected: {state.desktopUiScalePercent},
                    onSelectionChanged: (s) {
                      if (s.isNotEmpty) {
                        state.setDesktopUiScalePercent(s.first);
                      }
                    },
                  ),
                ),
                SwitchListTile(
                  secondary: const SettingsLeadingIcon(
                    Icons.visibility_off_rounded,
                  ),
                  title: Text(t.closeToTray),
                  subtitle: Text(t.closeToTrayHint),
                  value: state.closeToTray,
                  onChanged: (v) {
                    unawaited(state.setCloseToTray(v));
                    unawaited(WindowsHost.setCloseToTray(v));
                  },
                ),
                SwitchListTile(
                  secondary: const SettingsLeadingIcon(Icons.login_rounded),
                  title: Text(t.windowsAutostart),
                  subtitle: Text(t.windowsAutostartHint),
                  value: state.windowsAutostart,
                  onChanged: (v) => _setAutostart(context, state, v),
                ),
                SwitchListTile(
                  secondary: const SettingsLeadingIcon(Icons.keyboard_rounded),
                  title: Text(t.windowsHotkeys),
                  subtitle: Text(t.windowsHotkeysHint),
                  value: state.windowsHotkeys,
                  onChanged: (v) => _setHotkeys(context, state, v),
                ),
                SwitchListTile(
                  secondary: const SettingsLeadingIcon(Icons.link_rounded),
                  title: Text(t.windowsProtocols),
                  subtitle: Text(t.windowsProtocolsHint),
                  value: state.windowsProtocolHandlers,
                  onChanged: (v) {
                    unawaited(state.setWindowsProtocolHandlers(v));
                    unawaited(WindowsHost.setProtocolHandlers(v));
                  },
                ),
                SwitchListTile(
                  secondary: const SettingsLeadingIcon(
                    Icons.swipe_vertical_rounded,
                  ),
                  title: Text(t.smoothScrolling),
                  subtitle: Text(t.smoothScrollingHint),
                  value: state.smoothScrolling,
                  onChanged: state.setSmoothScrolling,
                ),
              ],
            ),
        ],
        sideCards: [
          SettingsGroup(
            children: [
              SwitchListTile(
                secondary: const SettingsLeadingIcon(Icons.tune_rounded),
                title: Text(t.settingsSimple),
                subtitle: Text(t.settingsSimpleHint),
                value: state.simpleSettings,
                onChanged: state.setSimpleSettings,
              ),
              SwitchListTile(
                secondary: const SettingsLeadingIcon(
                  Icons.view_compact_rounded,
                ),
                title: Text(t.compactMode),
                subtitle: Text(t.compactModeHint),
                value: state.compactMode,
                onChanged: state.setCompactMode,
              ),
              SwitchListTile(
                secondary: const SettingsLeadingIcon(
                  Icons.format_list_bulleted_rounded,
                ),
                title: Text(t.simpleServerList),
                subtitle: Text(t.simpleServerListHint),
                value: state.simpleServerList,
                onChanged: state.setSimpleServerList,
              ),
              if (!isDesktopHost)
                SwitchListTile(
                  secondary: const SettingsLeadingIcon(Icons.grid_view_rounded),
                  title: Text(t.gridServerList),
                  subtitle: Text(t.gridServerListHint),
                  value: state.gridServerList,
                  onChanged: state.setGridServerList,
                ),
              SwitchListTile(
                secondary: const SettingsLeadingIcon(
                  Icons.account_tree_rounded,
                ),
                title: Text(t.connectStepsShow),
                subtitle: Text(t.connectStepsShowHint),
                value: state.showConnectSteps,
                onChanged: state.setShowConnectSteps,
              ),
              SwitchListTile(
                secondary: const SettingsLeadingIcon(Icons.swipe_rounded),
                title: Text(t.swipeSubscriptions),
                subtitle: Text(t.swipeSubscriptionsHint),
                value: state.swipeSubscriptions,
                onChanged: state.setSwipeSubscriptions,
              ),
            ],
          ),
          SettingsGroup(
            children: [
              ListTile(
                leading: const SettingsLeadingIcon(Icons.flag_rounded),
                title: Text(t.countryLabelMode),
              ),
              for (final mode in CountryLabelMode.values)
                ListTile(
                  title: _countryExample(context, mode, russian: russian),
                  trailing: state.countryLabelMode == mode
                      ? Icon(
                          Icons.check_rounded,
                          color: Theme.of(context).colorScheme.primary,
                        )
                      : const SizedBox(width: 24),
                  selected: state.countryLabelMode == mode,
                  onTap: () => state.setCountryLabelMode(mode),
                ),
            ],
          ),
          SettingsGroup(
            children: [
              ListTile(
                leading: const SettingsLeadingIcon(Icons.language_rounded),
                title: Text(t.language),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
                child: SegmentedButton<AppLocale>(
                  showSelectedIcon: false,
                  segments: [
                    ButtonSegment(
                      value: AppLocale.ru,
                      icon: const Icon(Icons.translate_rounded, size: 18),
                      label: Text(t.languageRu),
                    ),
                    ButtonSegment(
                      value: AppLocale.en,
                      icon: const Icon(Icons.public_rounded, size: 18),
                      label: Text(t.languageEn),
                    ),
                  ],
                  selected: {state.locale},
                  onSelectionChanged: (s) {
                    if (s.isNotEmpty) state.setLocale(s.first);
                  },
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

Future<void> _setAutostart(
  BuildContext context,
  AppState state,
  bool enable,
) async {
  await state.setWindowsAutostart(enable);
  final error = await WindowsHost.setAutostart(enable);
  if (error != null) {
    await state.setWindowsAutostart(!enable);
    if (context.mounted) {
      showAppSnack(context, state.t.windowsSettingFailed);
    }
  }
}

Future<void> _setHotkeys(
  BuildContext context,
  AppState state,
  bool enable,
) async {
  await state.setWindowsHotkeys(enable);
  final ok = await WindowsHost.setHotkeys(enable);
  if (enable && !ok) {
    await state.setWindowsHotkeys(false);
    if (context.mounted) {
      showAppSnack(context, state.t.windowsHotkeyBusy);
    }
  }
}

Future<void> _setAppLock(
  BuildContext context,
  AppState state,
  bool enable,
) async {
  if (!enable) {
    await state.setAppLockEnabled(false);
    return;
  }
  final auth = LocalAuthentication();
  try {
    final supported = await auth.isDeviceSupported();
    if (!supported) {
      if (context.mounted) {
        showAppSnack(context, state.t.appLockUnavailable);
      }
      return;
    }
    final ok = await auth.authenticate(
      localizedReason: state.t.appLockUnlock,
      options: const AuthenticationOptions(
        biometricOnly: false,
        stickyAuth: true,
      ),
    );
    if (ok) await state.setAppLockEnabled(true);
  } catch (e) {
    if (context.mounted) {
      showAppSnack(context, errorMessage(e, state.t));
    }
  }
}

class _ThemeModeControl extends StatelessWidget {
  const _ThemeModeControl({
    required this.selected,
    required this.systemLabel,
    required this.lightLabel,
    required this.darkLabel,
    required this.onChanged,
  });

  final AppThemeMode selected;
  final String systemLabel;
  final String lightLabel;
  final String darkLabel;
  final ValueChanged<AppThemeMode> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: _ThemeModeCard(
            mode: AppThemeMode.system,
            icon: Icons.brightness_auto_rounded,
            label: systemLabel,
            selected: selected == AppThemeMode.system,
            onChanged: onChanged,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _ThemeModeCard(
            mode: AppThemeMode.light,
            icon: Icons.light_mode_rounded,
            label: lightLabel,
            selected: selected == AppThemeMode.light,
            onChanged: onChanged,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _ThemeModeCard(
            mode: AppThemeMode.dark,
            icon: Icons.dark_mode_rounded,
            label: darkLabel,
            selected: selected == AppThemeMode.dark,
            onChanged: onChanged,
          ),
        ),
      ],
    );
  }
}

class _ThemeModeCard extends StatelessWidget {
  const _ThemeModeCard({
    required this.mode,
    required this.icon,
    required this.label,
    required this.selected,
    required this.onChanged,
  });

  final AppThemeMode mode;
  final IconData icon;
  final String label;
  final bool selected;
  final ValueChanged<AppThemeMode> onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    var origin = Offset.zero;
    return Material(
      color: selected
          ? scheme.primaryContainer.withValues(alpha: 0.7)
          : scheme.surfaceContainerHighest,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: selected ? scheme.primary : scheme.outline,
          width: selected ? 1.8 : 1,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTapDown: selected ? null : (d) => origin = d.globalPosition,
        onTap: selected
            ? null
            : () => ThemeReveal.play(
                context,
                globalOrigin: origin,
                startRadius: 24,
                apply: () => onChanged(mode),
              ),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
          child: Column(
            children: [
              Icon(
                icon,
                size: 22,
                color: selected ? scheme.primary : scheme.onSurfaceVariant,
              ),
              const SizedBox(height: 6),
              Text(
                label,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected ? scheme.primary : scheme.onSurface,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PaletteDot extends StatelessWidget {
  const _PaletteDot({
    required this.palette,
    required this.selected,
    required this.label,
    required this.onTap,
  });

  final AppPalette palette;
  final bool selected;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    var origin = Offset.zero;
    return Tooltip(
      message: label,
      child: InkWell(
        customBorder: const CircleBorder(),
        onTapDown: selected ? null : (d) => origin = d.globalPosition,
        onTap: selected
            ? null
            : () => ThemeReveal.play(
                context,
                globalOrigin: origin,
                startRadius: 18,
                wash: palette.seed,
                apply: onTap,
              ),
        child: AnimatedScale(
          scale: selected ? 1.08 : 1,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: palette == AppPalette.system
                  ? scheme.primary
                  : palette.seed,
              shape: BoxShape.circle,
              border: Border.all(
                color: selected ? scheme.onSurface : scheme.outline,
                width: selected ? 2.5 : 1.5,
              ),
            ),
            child: selected
                ? Icon(
                    Icons.check_rounded,
                    size: 18,
                    color: scheme.onPrimary,
                  )
                : palette == AppPalette.system
                ? Icon(
                    Icons.wallpaper_rounded,
                    size: 18,
                    color: scheme.onPrimary,
                  )
                : null,
          ),
        ),
      ),
    );
  }
}
