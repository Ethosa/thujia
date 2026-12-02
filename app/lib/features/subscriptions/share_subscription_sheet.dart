import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:vpn_mastery/l10n/app_strings.dart';
import 'package:vpn_mastery/models/subscription.dart';
import 'package:vpn_mastery/platform/host.dart';
import 'package:vpn_mastery/platform/sensitive_clipboard.dart';
import 'package:vpn_mastery/services/app_state.dart';
import 'package:vpn_mastery/widgets/secure_screen.dart';
import 'package:vpn_mastery/widgets/ui_feedback.dart';

Future<void> showShareSubscriptionSheet(
  BuildContext context,
  Subscription subscription,
) async {
  final state = AppStateScope.of(context);
  final t = state.t;
  final payload = subscription.friendShareText().trim();
  if (payload.isEmpty) {
    showAppSnack(context, t.noShareLinks);
    return;
  }

  final body = SecureScreen(
    child: _ShareSubscriptionBody(
      name: subscription.name,
      payload: payload,
      t: t,
      hostContext: context,
    ),
  );

  if (isDesktopHost) {
    await showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: body,
        ),
      ),
    );
    return;
  }

  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) => body,
  );
}

class _ShareSubscriptionBody extends StatelessWidget {
  const _ShareSubscriptionBody({
    required this.name,
    required this.payload,
    required this.t,
    required this.hostContext,
  });

  final String name;
  final String payload;
  final AppStrings t;
  final BuildContext hostContext;

  Future<void> _copy(BuildContext sheetContext) async {
    await SensitiveClipboard.setText(payload);
    if (sheetContext.mounted) Navigator.of(sheetContext).pop();
    if (hostContext.mounted) {
      showAppSnack(hostContext, t.copiedShare);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return SingleChildScrollView(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          24,
          isDesktopHost ? 24 : 8,
          24,
          24 + MediaQuery.paddingOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              t.shareSubscription,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              t.shareSubscriptionHint,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 20),
            ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: ColoredBox(
                color: Colors.white,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: QrImageView(
                    data: payload,
                    size: 220,
                    backgroundColor: Colors.white,
                    eyeStyle: const QrEyeStyle(
                      eyeShape: QrEyeShape.square,
                      color: Color(0xFF111111),
                    ),
                    dataModuleStyle: const QrDataModuleStyle(
                      dataModuleShape: QrDataModuleShape.square,
                      color: Color(0xFF111111),
                    ),
                    errorStateBuilder: (_, _) => SizedBox(
                      width: 220,
                      height: 220,
                      child: Center(
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Text(
                            t.shareQrTooLong,
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: Color(0xFF111111)),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 16),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 72),
              child: SingleChildScrollView(
                child: SelectableText(
                  payload,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: () => _copy(context),
                icon: const Icon(Icons.copy_rounded),
                label: Text(t.copyLink),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
