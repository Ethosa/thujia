import 'package:flutter/material.dart';
import 'package:vpn_mastery/l10n/app_strings.dart';
import 'package:vpn_mastery/features/settings/smart_country_dialog.dart';
import 'package:vpn_mastery/models/profile.dart';
import 'package:vpn_mastery/services/app_state.dart';
import 'package:vpn_mastery/theme/status_colors.dart';
import 'package:vpn_mastery/utils/display_labels.dart';
import 'package:vpn_mastery/widgets/connect_steps_panel.dart';
import 'package:vpn_mastery/widgets/country_flag_icon.dart';
import 'package:vpn_mastery/widgets/empty_state.dart';
import 'package:vpn_mastery/widgets/expandable_error.dart';
import 'package:vpn_mastery/widgets/priority_sheet.dart';
import 'package:vpn_mastery/widgets/sensitive_blur.dart';
import 'package:vpn_mastery/widgets/status_pulse.dart';
import 'package:vpn_mastery/widgets/traffic_strip.dart';

/// Smart Connect 2.0 home: status card and optional server list.
class SmartConnectBoard extends StatelessWidget {
  const SmartConnectBoard({
    super.key,
    required this.onToggle,
    this.onOpenSubscriptions,
    this.interactive = true,
    this.compact = false,
    this.desktop = false,
    this.fill = true,
  });

  final Future<void> Function()? onToggle;
  final VoidCallback? onOpenSubscriptions;
  final bool interactive;
  final bool compact;
  final bool desktop;
  final bool fill;

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final t = state.t;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final profile = state.selectedProfile;
    final connected = state.vpnStatus == VpnUiStatus.connected;
    final connecting = state.vpnStatus == VpnUiStatus.connecting;
    final canConnect = profile == null
        ? state.profiles.isNotEmpty
        : state.canConnectProfile(profile);
    final enabled =
        interactive &&
        onToggle != null &&
        (canConnect || connected || connecting);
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
    final surface = scheme.surfaceContainerHigh;
    final accent = color.withValues(
      alpha: connected ? 0.18 : (connecting ? 0.13 : 0.06),
    );
    final borderColor = switch (state.vpnStatus) {
      VpnUiStatus.connected => color.withValues(alpha: 0.55),
      VpnUiStatus.connecting => color.withValues(alpha: 0.40),
      VpnUiStatus.error => scheme.error.withValues(alpha: 0.55),
      VpnUiStatus.disconnected => scheme.outline.withValues(alpha: 0.22),
    };
    final showNode =
        profile != null &&
        (connected || connecting || state.vpnStatus == VpnUiStatus.error);
    final error = state.vpnStatus == VpnUiStatus.error ? state.lastError : null;
    final trace = interactive ? state.connectTrace : null;
    final showSteps =
        trace != null && (connecting || state.vpnStatus == VpnUiStatus.error);
    final tight = compact || !fill;
    final reduce = MediaQuery.disableAnimationsOf(context);
    final motion = reduce ? Duration.zero : const Duration(milliseconds: 240);

    if (state.profiles.isEmpty) {
      return AppEmptyState(
        icon: Icons.cloud_download_outlined,
        message: t.noNodesEmpty,
        action: onOpenSubscriptions == null
            ? null
            : FilledButton.icon(
                onPressed: interactive ? onOpenSubscriptions : null,
                icon: const Icon(Icons.add_rounded),
                label: Text(t.addSubscription),
              ),
      );
    }

    final card = AnimatedContainer(
      duration: motion,
      curve: Curves.easeOutCubic,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color.alphaBlend(accent, surface), surface],
        ),
        border: Border.all(color: borderColor),
        boxShadow: connected || connecting
            ? [
                BoxShadow(
                  color: color.withValues(alpha: 0.12),
                  blurRadius: 28,
                  spreadRadius: -8,
                  offset: const Offset(0, 12),
                ),
              ]
            : null,
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          tight ? 16 : 22,
          tight ? 14 : 20,
          tight ? 16 : 22,
          tight ? 6 : 10,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _Badge(text: t.smartConnect, color: color),
            if (state.smartCountryMode == null) ...[
              const SizedBox(height: 8),
              Text(
                t.isRu
                    ? 'Выберите правило стран перед подключением'
                    : 'Choose a country rule before connecting',
              ),
              TextButton(
                onPressed: interactive
                    ? () => showSmartCountryDialog(context, state)
                    : null,
                child: Text(t.isRu ? 'Настроить страны' : 'Set countries'),
              ),
            ],
            SizedBox(height: tight ? 12 : 18),
            _PowerButton(
              color: color,
              connected: connected,
              connecting: connecting,
              enabled: enabled,
              compact: tight || desktop,
              onPressed: enabled ? () => onToggle?.call() : null,
            ),
            if (connected && interactive)
              TextButton.icon(
                onPressed: state.switchSmartServer,
                icon: const Icon(Icons.swap_horiz_rounded),
                label: Text(t.isRu ? 'Сменить сервер' : 'Switch server'),
              ),
            SizedBox(height: tight ? 10 : 14),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                StatusPulse(
                  color: color,
                  connecting: connecting,
                  connected: connected,
                  compact: true,
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: AnimatedSwitcher(
                    duration: motion,
                    child: Text(
                      label,
                      key: ValueKey(label),
                      textAlign: TextAlign.center,
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                        height: 1.1,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            if (!connecting && !connected && !state.smartConnectShowList) ...[
              const SizedBox(height: 6),
              Text(
                t.smartConnectIdleBody(verifyTunnel: state.smartVerifyTunnel),
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                  height: 1.35,
                ),
              ),
            ],
            if (showNode) ...[
              const SizedBox(height: 12),
              _NodePlaque(
                t: t,
                profile: profile,
                ping: ping,
                pingIsTcp: state.isTcpDisplayPing(profile.id),
                core: state.heroCoreLabel(profile),
                hideAddress: state.hidePersonalInfo,
              ),
            ],
            if (state.smartShowPriority &&
                profile != null &&
                state.smartPriorityOf(profile, forDisplay: true) != null) ...[
              const SizedBox(height: 6),
              InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: interactive
                    ? () => showPrioritySheet(
                        context,
                        state: state,
                        profile: profile,
                      )
                    : null,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          state
                              .smartPriorityOf(profile, forDisplay: true)!
                              .explain(russian: t.isRu),
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                      const SizedBox(width: 2),
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 16,
                        color: scheme.onSurfaceVariant,
                      ),
                    ],
                  ),
                ),
              ),
            ],
            if (connecting &&
                state.smartDecision != null &&
                state.smartDecision!.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                state.smartDecision!,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
            if (connected) ...[
              const SizedBox(height: 8),
              LiveTrafficStrip(compact: compact, alignment: Alignment.center),
              if (state.exitIpChecking ||
                  (state.exitIp != null && state.exitIp!.isNotEmpty))
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    state.exitIpChecking
                        ? t.exitIpChecking
                        : '${t.exitIp} ${state.exitIp}',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
            ],
            if (error != null && error.isNotEmpty) ...[
              const SizedBox(height: 8),
              ExpandableErrorText(text: error, t: t),
            ],
            if (showSteps) ...[
              const SizedBox(height: 10),
              ConnectStepsPanel(
                t: t,
                trace: trace,
                compact: true,
                showHide: false,
                showLogs: false,
                onToggle: () {},
              ),
            ],
            _ListToggle(
              showing: state.smartConnectShowList,
              label: state.smartConnectShowList
                  ? t.smartConnectHideList(state.profiles.length)
                  : t.smartConnectShowList(state.profiles.length),
              onPressed: interactive
                  ? () => state.setSmartConnectShowList(
                      !state.smartConnectShowList,
                    )
                  : null,
            ),
          ],
        ),
      ),
    );

    final body = Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: desktop ? 480 : 420),
        child: card,
      ),
    );

    final padding = EdgeInsets.fromLTRB(
      desktop ? 24 : 16,
      compact ? 8 : 12,
      desktop ? 24 : 16,
      fill ? (desktop ? 16 : 20) : 8,
    );

    if (!fill) {
      return Padding(padding: padding, child: body);
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final minH = (constraints.maxHeight - padding.vertical).clamp(
          0.0,
          double.infinity,
        );
        return SingleChildScrollView(
          padding: padding,
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: minH),
            child: Center(child: body),
          ),
        );
      },
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.text, required this.color});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.auto_awesome_rounded, size: 16, color: color),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                text,
                maxLines: 2,
                softWrap: true,
                textAlign: TextAlign.center,
                style: theme.textTheme.labelLarge?.copyWith(
                  color: color,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ListToggle extends StatelessWidget {
  const _ListToggle({
    required this.showing,
    required this.label,
    required this.onPressed,
  });

  final bool showing;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return TextButton.icon(
      onPressed: onPressed,
      icon: Icon(
        showing ? Icons.expand_less_rounded : Icons.expand_more_rounded,
        size: 18,
      ),
      label: Text(label),
      style: TextButton.styleFrom(
        visualDensity: VisualDensity.compact,
        foregroundColor: scheme.onSurfaceVariant,
      ),
    );
  }
}

class _PowerButton extends StatelessWidget {
  const _PowerButton({
    required this.color,
    required this.connected,
    required this.connecting,
    required this.enabled,
    required this.compact,
    required this.onPressed,
  });

  final Color color;
  final bool connected;
  final bool connecting;
  final bool enabled;
  final bool compact;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final reduce = MediaQuery.disableAnimationsOf(context);
    final size = compact ? 88.0 : 108.0;
    final live = connected || connecting;
    final t = AppStateScope.of(context).t;
    return Tooltip(
      message: connected || connecting ? t.disconnect : t.connect,
      child: Semantics(
        button: true,
        enabled: enabled,
        label: connected || connecting ? t.disconnect : t.connect,
        child: AnimatedContainer(
          duration: reduce ? Duration.zero : const Duration(milliseconds: 240),
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: live ? color : scheme.surface,
            border: Border.all(
              color: live ? color : scheme.primary.withValues(alpha: 0.8),
              width: live ? 0 : 2,
            ),
            boxShadow: live
                ? [
                    BoxShadow(
                      color: color.withValues(alpha: connecting ? 0.18 : 0.22),
                      blurRadius: 18,
                    ),
                  ]
                : null,
          ),
          child: Material(
            color: Colors.transparent,
            shape: const CircleBorder(),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: onPressed,
              child: Center(
                child: connecting
                    ? SizedBox(
                        width: size * 0.32,
                        height: size * 0.32,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.6,
                          color: scheme.onPrimary,
                        ),
                      )
                    : Icon(
                        Icons.power_settings_new_rounded,
                        size: size * 0.36,
                        color: enabled
                            ? (live ? scheme.onPrimary : scheme.primary)
                            : scheme.primary.withValues(alpha: 0.38),
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _NodePlaque extends StatelessWidget {
  const _NodePlaque({
    required this.t,
    required this.profile,
    required this.ping,
    this.pingIsTcp = false,
    required this.core,
    required this.hideAddress,
  });

  final AppStrings t;
  final Profile profile;
  final int? ping;
  final bool pingIsTcp;
  final String? core;
  final bool hideAddress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final name = DisplayLabels.node(profile, unnamed: t.unnamedServer);
    final transport = DisplayLabels.transportBadge(profile);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surface.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        child: Column(
          children: [
            Row(
              children: [
                CountryFlagIcon(iso: profile.countryCode, size: 20, radius: 5),
                const SizedBox(width: 8),
                Expanded(
                  child: SensitiveBlur(
                    enabled:
                        hideAddress &&
                        DisplayLabels.isAddressLabel(
                          name,
                          server: profile.server,
                        ),
                    child: Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
                if (ping != null)
                  Text(
                    '${t.ms(ping!)}${pingIsTcp ? ' · TCP' : ''}',
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: scheme.pingColor(ping),
                      fontWeight: FontWeight.w700,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              alignment: WrapAlignment.center,
              children: [
                _FactChip(label: profile.protocol.label),
                _FactChip(label: transport),
                if (profile.securityLabel.isNotEmpty &&
                    profile.securityLabel != 'none')
                  _FactChip(label: profile.securityLabel),
                if (core != null && core!.isNotEmpty) _FactChip(label: core!),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _FactChip extends StatelessWidget {
  const _FactChip({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Text(
          label,
          style: theme.textTheme.labelMedium?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}
