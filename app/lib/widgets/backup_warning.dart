import 'package:flutter/material.dart';
import 'package:vpn_mastery/l10n/app_strings.dart';

/// A backup is a plaintext bundle of every node credential. Make the user
/// acknowledge that before the system share sheet takes it out of the app.
Future<bool> confirmPlaintextBackup(BuildContext context, AppStrings t) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(t.backupPlaintextTitle),
      content: Text(t.backupPlaintextBody),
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
  return ok == true;
}
