import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:vpn_mastery/features/desktop/desktop_nav.dart';
import 'package:vpn_mastery/features/settings/diagnostics_page.dart';
import 'package:vpn_mastery/models/profile.dart';
import 'package:vpn_mastery/services/app_state.dart';
import 'package:vpn_mastery/theme/app_theme.dart';
import 'package:vpn_mastery/theme/status_colors.dart';
import 'package:vpn_mastery/utils/display_labels.dart';
import 'package:vpn_mastery/widgets/country_flag_icon.dart';
import 'package:vpn_mastery/widgets/desktop_metrics.dart';
import 'package:vpn_mastery/widgets/sensitive_blur.dart';
import 'package:vpn_mastery/widgets/status_pulse.dart';
import 'package:vpn_mastery/widgets/traffic_strip.dart';
import 'package:vpn_mastery/widgets/ui_feedback.dart';

class DesktopStatusBar extends StatelessWidget {
  const DesktopStatusBar({super.key});

  Future<void> _copyAddress(BuildContext context, AppState state) async {
    final profile = state.selectedProfile;
    if (profile == null) return;
    await Clipboard.setData(
      ClipboardData(text: '${profile.server}:${profile.serverPort}'),
    );
    if (!context.mounted) return;
    showAppSnack(context, state.t.diagCopied);
  }

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final t = state.t;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final profile = state.selectedProfile;
    final profileName = profile == null
        ? null
        : DisplayLabels.node(profile, unnamed: t.unnamedServer);
    final connected = state.vpnStatus == VpnUiStatus.connected;
    final connecting = state.vpnStatus == VpnUiStatus.connecting;
    final canConnect = state.canConnectProfile(profile);
    final ping = profile == null ? null : state.displayPing(profile.id);
    final (label, color) = switch (state.vpnStatus) {
      VpnUiStatus.connected => (t.vpnOn, scheme.statusConnected),
      VpnUiStatus.connecting => (
        state.reconnecting ? t.reconnecting : t.connecting,
        scheme.statusConnecting,
      ),
      VpnUiStatus.error => (t.error, scheme.error),
      VpnUiStatus.disconnected => (t.vpnOff, scheme.statusDisconnected),
    };
    final enabled = state.smartConnect
        ? (connected || connecting || state.profiles.isNotEmpty)
        : (canConnect || connected || connecting);
    final showSelectedNode =
        profile != null &&
        (!state.smartConnect ||
            connected ||
            connecting ||
            state.vpnStatus == VpnUiStatus.error);
    final iconSize = desktopIconSize(context, 15);

    return Material(
      color: scheme.surfaceContainerLow,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(
            top: BorderSide(color: scheme.outline.withValues(alpha: 0.12)),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 2, 8, 2),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    StatusPulse(
                      color: color,
                      connecting: connecting,
                      connected: connected,
                      compact: true,
                    ),
                    const SizedBox(width: 8),
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 150),
                      child: Text(
                        label.toUpperCase(),
                        key: ValueKey(label),
                        style: AppType.mono(
                          size: 10,
                          weight: FontWeight.w700,
                          color: color,
                          letterSpacing: 0.9,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    if (showSelectedNode) ...[
                      CountryFlagIcon(
                        iso: profile.countryCode,
                        size: desktopIconSize(context, 16),
                        radius: 4,
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: SensitiveBlur(
                          enabled:
                              state.hidePersonalInfo &&
                              DisplayLabels.isAddressLabel(
                                profileName ?? '',
                                server: profile.server,
                              ),
                          child: Text(
                            profileName ?? t.unnamedServer,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              height: 1,
                              leadingDistribution: TextLeadingDistribution.even,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        profile.protocol.label,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      if (ping != null) ...[
                        const SizedBox(width: 8),
                        Text(
                          t.ms(ping),
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: scheme.pingColor(ping),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                      if (connected) ...[
                        const SizedBox(width: 8),
                        Flexible(
                          child: LiveTrafficStrip(compact: true),
                        ),
                      ],
                    ] else
                      Flexible(
                        child: Text(
                          state.smartConnect
                              ? t.smartConnectAutoNode
                              : t.pickServer,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    if (state.lastError != null &&
                        state.lastError!.isNotEmpty &&
                        state.vpnStatus == VpnUiStatus.error) ...[
                      const SizedBox(width: 12),
                      Flexible(
                        child: Text(
                          state.lastError!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.error,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              _BarIcon(
                tooltip: t.copyAddress,
                icon: Icons.content_copy_rounded,
                size: iconSize,
                onPressed: !showSelectedNode
                    ? null
                    : () => _copyAddress(context, state),
              ),
              _BarIcon(
                tooltip: state.hidePersonalInfo
                    ? t.showAddresses
                    : t.hideAddresses,
                icon: Icons.blur_off_rounded,
                selectedIcon: Icons.blur_on_rounded,
                size: iconSize,
                selected: state.hidePersonalInfo,
                onPressed: () =>
                    state.setHidePersonalInfo(!state.hidePersonalInfo),
              ),
              _BarIcon(
                tooltip: t.updateAll,
                icon: Icons.sync_rounded,
                size: iconSize,
                onPressed: state.busy || state.subscriptions.isEmpty
                    ? null
                    : () => state.refreshAllSubscriptions(),
              ),
              _BarIcon(
                tooltip: t.settingsDiagnostics,
                icon: Icons.bug_report_outlined,
                size: iconSize,
                onPressed: () =>
                    DesktopNavScope.openPage(context, const DiagnosticsPage()),
              ),
              if (!state.smartConnect) ...[
                const SizedBox(width: 8),
                FilledButton.tonalIcon(
                  style: _barButtonStyle,
                  onPressed: state.canPingNow
                      ? () => state.pingServers(interactive: true)
                      : null,
                  icon: state.pinging
                      ? SizedBox(
                          width: iconSize,
                          height: iconSize,
                          child: const CircularProgressIndicator(
                            strokeWidth: 2,
                          ),
                        )
                      : Icon(Icons.speed_rounded, size: iconSize),
                  label: Text(
                    state.pinging && state.pingTargetCount > 0
                        ? '${state.pingDoneCount}/${state.pingTargetCount}'
                        : t.pingNow,
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton.icon(
                  style: _barButtonStyle,
                  onPressed: !enabled || profile == null
                      ? null
                      : () async {
                          await state.toggleConnection();
                          if (state.lastError == t.mtprotoOpenedTelegram &&
                              context.mounted) {
                            showAppSnack(context, state.lastError!);
                          }
                        },
                  icon: Icon(Icons.power_settings_new_rounded, size: iconSize),
                  label: Text(
                    connected || connecting ? t.disconnect : t.connect,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Status-bar buttons are shorter than a normal desktop button: this strip is
/// 32 px tall, not 40.
final ButtonStyle _barButtonStyle = ButtonStyle(
  visualDensity: VisualDensity.compact,
  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
  minimumSize: const WidgetStatePropertyAll(Size(0, 24)),
  padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 10)),
  textStyle: const WidgetStatePropertyAll(TextStyle(fontSize: 11.5)),
  iconSize: const WidgetStatePropertyAll(14),
);

class _BarIcon extends StatelessWidget {
  const _BarIcon({
    required this.tooltip,
    required this.icon,
    required this.size,
    required this.onPressed,
    this.selected = false,
    this.selectedIcon,
  });

  final String tooltip;
  final IconData icon;
  final IconData? selectedIcon;
  final double size;
  final VoidCallback? onPressed;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tooltip,
      visualDensity: VisualDensity.compact,
      style: const ButtonStyle(
        minimumSize: WidgetStatePropertyAll(Size(24, 24)),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      isSelected: selected,
      onPressed: onPressed,
      icon: Icon(icon, size: size),
      selectedIcon: selectedIcon == null
          ? null
          : Icon(selectedIcon, size: size),
    );
  }
}
