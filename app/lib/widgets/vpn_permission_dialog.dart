import 'package:flutter/material.dart';
import 'package:vpn_mastery/platform/host.dart';
import 'package:vpn_mastery/services/app_state.dart';

/// Explains the Android VPN consent sheet once, then [AppState.connect]
/// calls [VpnService.prepare]. Desktop TUN has no system consent sheet.
Future<bool> confirmVpnPermission(BuildContext context, AppState state) async {
  if (isDesktopHost || state.vpnPermissionExplained) return true;
  final t = state.t;
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(t.vpnPermissionTitle),
      content: Text(t.vpnPermissionBody),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: Text(t.cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(t.vpnPermissionContinue),
        ),
      ],
    ),
  );
  if (ok == true) {
    await state.markVpnPermissionExplained();
    return true;
  }
  return false;
}
