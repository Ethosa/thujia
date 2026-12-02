import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:vpn_mastery/features/subscriptions/qr_scan_page.dart';
import 'package:vpn_mastery/features/subscriptions/share_subscription_sheet.dart';
import 'package:vpn_mastery/models/subscription.dart';
import 'package:vpn_mastery/platform/host.dart';
import 'package:vpn_mastery/platform/sensitive_clipboard.dart';
import 'package:vpn_mastery/services/app_state.dart';
import 'package:vpn_mastery/widgets/app_page_route.dart';
import 'package:vpn_mastery/widgets/confirm_delete.dart';
import 'package:vpn_mastery/widgets/desktop_narrow.dart';
import 'package:vpn_mastery/widgets/desktop_scroll.dart';
import 'package:vpn_mastery/widgets/empty_state.dart';
import 'package:vpn_mastery/widgets/secure_screen.dart';
import 'package:vpn_mastery/widgets/settings_group.dart';
import 'package:vpn_mastery/widgets/ui_feedback.dart';
import 'package:vpn_mastery/theme/status_colors.dart';

class LocalSubscriptionPage extends StatefulWidget {
  const LocalSubscriptionPage({super.key, required this.subscriptionId});

  final String subscriptionId;

  @override
  State<LocalSubscriptionPage> createState() => _LocalSubscriptionPageState();
}

class _LocalSubscriptionPageState extends State<LocalSubscriptionPage> {
  final _link = TextEditingController();

  @override
  void dispose() {
    _link.dispose();
    super.dispose();
  }

  Subscription? _sub(AppState state) {
    for (final s in state.subscriptions) {
      if (s.id == widget.subscriptionId) return s;
    }
    return null;
  }

  Future<void> _addLinks(AppState state) async {
    final raw = _link.text.trim();
    if (raw.isEmpty) return;
    try {
      await state.importShareLinks(raw, intoId: widget.subscriptionId);
      _link.clear();
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(state.t.linksImported)));
      }
    } catch (e) {
      if (mounted) {
        showAppSnack(context, errorMessage(e, state.t));
      }
    }
  }

  Future<void> _scanQr(AppState state) async {
    final raw = await openAppPage<String>(context, const QrScanPage());
    if (raw == null || raw.trim().isEmpty) return;
    _link.text = raw.trim();
    await _addLinks(state);
  }

  Future<void> _share(Subscription sub) async {
    await showShareSubscriptionSheet(context, sub);
  }

  Future<void> _copy(AppState state, Subscription sub) async {
    final body = sub.exportShareLinks();
    if (body.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(state.t.noShareLinks)));
      }
      return;
    }
    await SensitiveClipboard.setText(body);
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(state.t.copiedShare)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final t = state.t;
    final theme = Theme.of(context);
    final sub = _sub(state);

    if (sub == null) {
      return SecureScreen(
        child: Scaffold(
          appBar: chromeAppBar(context, title: t.editLocal),
          body: Center(child: Text(t.emptySubs)),
        ),
      );
    }

    return SecureScreen(
      child: Scaffold(
        appBar: chromeAppBar(
          context,
          title: sub.name,
          actions: [
            IconButton(
              tooltip: t.shareSubscription,
              onPressed: () => _share(sub),
              icon: const Icon(Icons.qr_code_2_rounded),
            ),
            IconButton(
              tooltip: t.copiedShare,
              onPressed: () => _copy(state, sub),
              icon: const Icon(Icons.copy_rounded),
            ),
          ],
        ),
        body: DesktopNarrowBody(
          child: AppListView(
            padding: kSettingsListPadding,
            children: [
              SettingsGroup(
                title: t.addServerLink,
                icon: Icons.add_rounded,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                    child: TextField(
                      controller: _link,
                      minLines: 2,
                      maxLines: 6,
                      decoration: InputDecoration(
                        hintText: t.importLinkHint,
                        suffixIcon: IconButton(
                          icon: const Icon(Icons.content_paste_rounded),
                          onPressed: () async {
                            final data = await Clipboard.getData(
                              Clipboard.kTextPlain,
                            );
                            if (data?.text != null) {
                              _link.text = data!.text!.trim();
                            }
                          },
                        ),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        FilledButton.icon(
                          onPressed: state.busy ? null : () => _addLinks(state),
                          icon: const Icon(Icons.add_rounded),
                          label: Text(t.add),
                        ),
                        if (supportsQrScan)
                          OutlinedButton.icon(
                            onPressed: state.busy ? null : () => _scanQr(state),
                            icon: const Icon(Icons.qr_code_scanner_rounded),
                            label: Text(t.importQr),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Text(
                t.nodesHeader(sub.profiles.length),
                style: theme.textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              if (sub.profiles.isEmpty)
                AppEmptyState(icon: Icons.dns_outlined, message: t.noNodes)
              else
                ...sub.profiles.map((p) {
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Card(
                      child: ListTile(
                        title: Text(
                          p.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          p.detailLine,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: IconButton(
                          tooltip: t.removeServer,
                          icon: const Icon(Icons.delete_outline_rounded),
                          onPressed: () async {
                            final ok = await confirmDelete(
                              context,
                              title: t.confirmDeleteTitle,
                              message: t.confirmDeleteServer,
                              confirmLabel: t.delete,
                              cancelLabel: t.cancel,
                            );
                            if (ok) {
                              await state.removeProfileFromSubscription(
                                sub.id,
                                p.id,
                              );
                            }
                          },
                        ),
                      ),
                    ),
                  );
                }),
            ],
          ),
        ),
      ),
    );
  }
}
