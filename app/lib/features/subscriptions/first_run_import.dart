import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:vpn_mastery/features/subscriptions/local_subscription_page.dart';
import 'package:vpn_mastery/features/subscriptions/qr_scan_page.dart';
import 'package:vpn_mastery/platform/host.dart';
import 'package:vpn_mastery/services/app_state.dart';
import 'package:vpn_mastery/theme/status_colors.dart';
import 'package:vpn_mastery/widgets/app_page_route.dart';
import 'package:vpn_mastery/widgets/desktop_narrow.dart';
import 'package:vpn_mastery/widgets/desktop_scroll.dart';
import 'package:vpn_mastery/widgets/ui_feedback.dart';

/// Empty-home import: URL, QR, or a local list — no extra navigation.
class FirstRunImport extends StatefulWidget {
  const FirstRunImport({super.key});

  @override
  State<FirstRunImport> createState() => _FirstRunImportState();
}

class _FirstRunImportState extends State<FirstRunImport> {
  final _url = TextEditingController();

  @override
  void dispose() {
    _url.dispose();
    super.dispose();
  }

  String _afterImport(AppState state) =>
      isDesktopHost ? state.t.afterImportHintDesktop : state.t.afterImportHint;

  Future<void> _add(AppState state) async {
    try {
      await state.addSubscription(_url.text);
      _url.clear();
      if (!mounted) return;
      showAppSnack(context, _afterImport(state));
    } catch (e) {
      if (!mounted) return;
      showAppSnack(context, errorMessage(e, state.t));
    }
  }

  Future<void> _scanQr(AppState state) async {
    final raw = await openAppPage<String>(context, const QrScanPage());
    if (raw == null || raw.trim().isEmpty) return;
    try {
      await state.importShareLinks(raw);
      if (!mounted) return;
      showAppSnack(context, _afterImport(state));
    } catch (e) {
      if (!mounted) return;
      showAppSnack(context, errorMessage(e, state.t));
    }
  }

  Future<void> _createLocal(AppState state) async {
    await state.createLocalSubscription();
    if (!mounted) return;
    final id = state.activeSubscriptionId;
    if (id != null) {
      await openAppPage(context, LocalSubscriptionPage(subscriptionId: id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final t = state.t;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final note = !isDesktopHost
        ? t.firstRunVpnNote
        : (isLinuxHost ? t.firstRunVpnNoteLinux : t.firstRunVpnNoteDesktop);

    final form = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          Icons.cloud_download_outlined,
          size: isDesktopHost ? 40 : 48,
          color: scheme.statusMuted,
        ),
        const SizedBox(height: 16),
        Text(
          t.firstRunTitle,
          textAlign: TextAlign.center,
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          t.firstRunBody,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: scheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 24),
        TextField(
          controller: _url,
          decoration: InputDecoration(
            labelText: t.subscriptionUrl,
            hintText: t.pasteUrlHint,
            suffixIcon: IconButton(
              tooltip: t.importLink,
              icon: const Icon(Icons.content_paste_rounded),
              onPressed: () async {
                final data = await Clipboard.getData(Clipboard.kTextPlain);
                if (data?.text != null) _url.text = data!.text!.trim();
              },
            ),
          ),
          keyboardType: TextInputType.url,
          minLines: 1,
          maxLines: 3,
          textInputAction: TextInputAction.done,
          onSubmitted: state.busy ? null : (_) => _add(state),
        ),
        const SizedBox(height: 16),
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: state.busy ? null : () => _add(state),
            icon: state.busy
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.add_rounded),
            label: Text(t.addSubscription),
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          alignment: WrapAlignment.center,
          children: [
            if (supportsQrScan)
              OutlinedButton.icon(
                onPressed: state.busy ? null : () => _scanQr(state),
                icon: const Icon(Icons.qr_code_scanner_rounded),
                label: Text(t.importQr),
              ),
            OutlinedButton.icon(
              onPressed: state.busy ? null : () => _createLocal(state),
              icon: const Icon(Icons.folder_special_rounded),
              label: Text(t.createLocalSubscription),
            ),
          ],
        ),
        const SizedBox(height: 20),
        Text(
          note,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall?.copyWith(
            color: scheme.onSurfaceVariant,
          ),
        ),
      ],
    );

    if (isDesktopHost) {
      return Center(
        child: AppSingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: kDesktopFormWidth),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(28, 28, 28, 24),
                child: form,
              ),
            ),
          ),
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        return AppListView(
          padding: const EdgeInsets.fromLTRB(28, 24, 28, 32),
          children: [
            SizedBox(height: (constraints.maxHeight * 0.12).clamp(24.0, 88.0)),
            form,
          ],
        );
      },
    );
  }
}
