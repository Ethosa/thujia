import 'dart:async';

import 'package:flutter/material.dart';
import 'package:vpn_mastery/l10n/app_strings.dart';
import 'package:vpn_mastery/services/app_state.dart';
import 'package:vpn_mastery/services/leak_test.dart';
import 'package:vpn_mastery/theme/status_colors.dart';
import 'package:vpn_mastery/utils/country_code.dart';
import 'package:vpn_mastery/widgets/country_flag_icon.dart';

Future<void> showLeakTestSheet(BuildContext context, AppState state) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _LeakTestSheet(state: state),
  );
}

class _LeakTestSheet extends StatefulWidget {
  const _LeakTestSheet({required this.state});

  final AppState state;

  @override
  State<_LeakTestSheet> createState() => _LeakTestSheetState();
}

class _LeakTestSheetState extends State<_LeakTestSheet> {
  late Future<LeakCheckResult> _future;
  Timer? _ticks;
  var _elapsed = 0;

  @override
  void initState() {
    super.initState();
    _future = _start();
  }

  @override
  void dispose() {
    _ticks?.cancel();
    super.dispose();
  }

  Future<LeakCheckResult> _start() {
    _elapsed = 0;
    _ticks?.cancel();
    _ticks = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) {
        _ticks?.cancel();
        return;
      }
      setState(() => _elapsed++);
    });
    // Belt and braces: AppState has its own cap, the sheet has a slightly
    // longer one in case the bridge stalls before it returns.
    return widget.state
        .runConnectionLeakCheck()
        .timeout(
          const Duration(seconds: 16),
          onTimeout: () => const LeakCheckResult(
            verdict: LeakVerdict.unavailable,
            error: 'timeout',
          ),
        )
        .whenComplete(() {
          _ticks?.cancel();
          _ticks = null;
        });
  }

  void _retry() {
    setState(() {
      _future = _start();
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.state.t;
    final theme = Theme.of(context);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: FutureBuilder<LeakCheckResult>(
          future: _future,
          builder: (context, snap) {
            final result = snap.data;
            final waiting = snap.connectionState == ConnectionState.waiting;
            final verdict = result?.verdict ?? LeakVerdict.unavailable;
            final color = _verdictColor(theme, verdict);
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(_verdictIcon(verdict), color: color, size: 22),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        t.leakTitle,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                if (waiting) ...[
                  const LinearProgressIndicator(),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(child: Text(t.leakChecking)),
                      const SizedBox(width: 8),
                      Text(
                        '$_elapsed ${t.isRu ? 'с' : 's'}',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: Text(t.cancel),
                    ),
                  ),
                ] else ...[
                  Text(
                    _verdictTitle(t, verdict),
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: color,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (result?.error == 'timeout') ...[
                    const SizedBox(height: 6),
                    Text(
                      t.leakTimedOut,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ] else if (result?.error == 'socks-unavailable' ||
                      result?.error == 'vpn-ip-unavailable') ...[
                    const SizedBox(height: 6),
                    Text(
                      t.leakNoTunnelData,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  _row(
                    context,
                    icon: Icons.public_rounded,
                    label: t.leakVpnIp,
                    value: result?.vpnIp ?? t.leakUnavailableValue,
                    mono: true,
                  ),
                  if (result?.canCompareRealIp == true)
                    _row(
                      context,
                      icon: Icons.person_rounded,
                      label: t.leakRealIp,
                      value: result!.realIp!,
                      mono: true,
                    ),
                  _row(
                    context,
                    icon: Icons.flag_rounded,
                    label: t.leakCountry,
                    value: result?.exitCountry ?? t.leakUnavailableValue,
                    valueWidget: result?.exitCountry == null
                        ? null
                        : _countryValue(context, result!.exitCountry!, t),
                  ),
                  _row(
                    context,
                    icon: Icons.dns_rounded,
                    label: t.leakDns,
                    value: result?.dnsResolver ?? t.leakUnavailableValue,
                    mono: true,
                  ),
                  if (result?.realDnsResolver != null)
                    _row(
                      context,
                      icon: Icons.dns_outlined,
                      label: t.leakDnsDirect,
                      value: result!.realDnsResolver!,
                      mono: true,
                    ),
                  _row(
                    context,
                    icon: Icons.lan_rounded,
                    label: t.leakIpv6,
                    value: result?.ipv6 ?? t.leakIpv6None,
                    mono: result?.ipv6 != null,
                  ),
                  if (result?.warnings.isNotEmpty == true) ...[
                    const SizedBox(height: 8),
                    for (final warning in result!.warnings)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              Icons.info_outline_rounded,
                              size: 16,
                              color: color,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                _warningText(t, warning),
                                style: theme.textTheme.bodySmall,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                  if (result?.error == 'not-connected')
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(t.leakNeedVpn),
                    ),
                  if (result?.directIsTunnel == true)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        t.leakTunOnly,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  const SizedBox(height: 12),
                  Text(
                    t.leakNote,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    onPressed: _retry,
                    icon: const Icon(Icons.refresh_rounded),
                    label: Text(t.leakRetry),
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _row(
    BuildContext context, {
    required IconData icon,
    required String label,
    required String? value,
    Widget? valueWidget,
    bool mono = false,
  }) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Icon(icon, size: 18, color: theme.colorScheme.onSurfaceVariant),
          const SizedBox(width: 10),
          Expanded(child: Text(label)),
          const SizedBox(width: 12),
          Flexible(
            child: valueWidget ??
                Text(
                  value ?? '',
                  textAlign: TextAlign.right,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontFamily: mono ? 'monospace' : null,
                    fontWeight: FontWeight.w600,
                  ),
                ),
          ),
        ],
      ),
    );
  }

  Widget _countryValue(BuildContext context, String iso, AppStrings t) {
    final theme = Theme.of(context);
    final code = iso.trim().toUpperCase();
    final name = CountryCode.localizedName(code, russian: t.isRu);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        CountryFlagIcon(iso: code, size: 18, radius: 4),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            name,
            textAlign: TextAlign.right,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }

  String _verdictTitle(AppStrings t, LeakVerdict v) => switch (v) {
    LeakVerdict.ok => t.leakOk,
    LeakVerdict.warning => t.leakWarning,
    LeakVerdict.risk => t.leakRisk,
    LeakVerdict.unavailable => t.leakUnavailable,
  };

  String _warningText(AppStrings t, String warning) => switch (warning) {
    'same-ip' => t.leakSameIp,
    'country-mismatch' => t.leakCountryMismatch,
    'ipv6-reachable' => t.leakIpv6Reachable,
    'dns-same' => t.leakDnsSame,
    _ => warning,
  };

  IconData _verdictIcon(LeakVerdict v) => switch (v) {
    LeakVerdict.ok => Icons.verified_user_rounded,
    LeakVerdict.warning => Icons.info_rounded,
    LeakVerdict.risk => Icons.gpp_bad_rounded,
    LeakVerdict.unavailable => Icons.help_outline_rounded,
  };

  Color _verdictColor(ThemeData theme, LeakVerdict v) => switch (v) {
    LeakVerdict.ok => theme.colorScheme.statusConnected,
    LeakVerdict.warning => theme.colorScheme.tertiary,
    LeakVerdict.risk => theme.colorScheme.error,
    LeakVerdict.unavailable => theme.colorScheme.onSurfaceVariant,
  };
}
