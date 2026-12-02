import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:vpn_mastery/features/subscriptions/local_subscription_page.dart';
import 'package:vpn_mastery/features/subscriptions/qr_scan_page.dart';
import 'package:vpn_mastery/features/subscriptions/share_subscription_sheet.dart';
import 'package:vpn_mastery/features/subscriptions/subscription_refresh_sheet.dart';
import 'package:vpn_mastery/l10n/app_strings.dart';
import 'package:vpn_mastery/models/subscription.dart';
import 'package:vpn_mastery/platform/host.dart';
import 'package:vpn_mastery/services/app_state.dart';
import 'package:vpn_mastery/theme/status_colors.dart';
import 'package:vpn_mastery/utils/display_labels.dart';
import 'package:vpn_mastery/utils/traffic_format.dart';
import 'package:vpn_mastery/widgets/app_page_route.dart';
import 'package:vpn_mastery/widgets/confirm_delete.dart';
import 'package:vpn_mastery/widgets/desktop_scroll.dart';
import 'package:vpn_mastery/widgets/backup_warning.dart';
import 'package:vpn_mastery/widgets/empty_state.dart';
import 'package:vpn_mastery/widgets/sensitive_blur.dart';
import 'package:vpn_mastery/widgets/settings_group.dart';
import 'package:vpn_mastery/widgets/ui_feedback.dart';

class SubscriptionsPage extends StatefulWidget {
  const SubscriptionsPage({super.key});

  @override
  State<SubscriptionsPage> createState() => _SubscriptionsPageState();
}

class _SubscriptionsPageState extends State<SubscriptionsPage> {
  final _url = TextEditingController();
  final _name = TextEditingController();

  @override
  void dispose() {
    _url.dispose();
    _name.dispose();
    super.dispose();
  }

  /// "Update all" used to fail silently; now the count is reported once.
  Future<void> _updateAll(AppStrings t) async {
    final state = AppStateScope.read(context);
    final failed = await state.refreshAllSubscriptions();
    if (!mounted || failed == 0) return;
    showAppSnack(context, t.subsUpdateFailed(failed));
  }

  Future<void> _add(AppState state) async {
    try {
      await state.addSubscription(
        _url.text,
        name: _name.text.trim().isEmpty ? null : _name.text,
      );
      _url.clear();
      _name.clear();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(state.t.serversCount(state.profiles.length))),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(errorMessage(e, state.t))));
      }
    }
  }

  Future<void> _createLocal(AppState state) async {
    final name = _name.text.trim().isEmpty ? null : _name.text.trim();
    await state.createLocalSubscription(name: name);
    _name.clear();
    if (!mounted) return;
    final id = state.activeSubscriptionId;
    if (id != null) {
      await openAppPage(context, LocalSubscriptionPage(subscriptionId: id));
    }
  }

  Future<void> _scanQr(AppState state) async {
    final raw = await openAppPage<String>(context, const QrScanPage());
    if (raw == null || raw.trim().isEmpty) return;
    try {
      await state.importShareLinks(
        raw,
        name: _name.text.trim().isEmpty ? null : _name.text.trim(),
      );
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(state.t.linksImported)));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(errorMessage(e, state.t))));
      }
    }
  }

  Future<void> _shareSub(AppState state, String id) async {
    final sub = state.subscriptions.where((s) => s.id == id).firstOrNull;
    if (sub == null) return;
    await showShareSubscriptionSheet(context, sub);
  }

  Future<void> _rename(AppState state, String id, String current) async {
    final ctrl = TextEditingController(text: current);
    final value = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(state.t.rename),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: InputDecoration(labelText: state.t.nameHint),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(state.t.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text),
            child: Text(state.t.save),
          ),
        ],
      ),
    );
    if (value != null) await state.renameSubscription(id, value);
  }

  Future<void> _editSources(AppState state, Subscription sub) async {
    final mirrors = TextEditingController(text: sub.mirrors.join('\n'));
    final quota = TextEditingController(text: '${sub.smartQuota}');
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          state.t.isRu ? 'Зеркала и доля поиска' : 'Mirrors and search share',
        ),
        content: SizedBox(
          width: 440,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: mirrors,
                minLines: 3,
                maxLines: 8,
                decoration: InputDecoration(
                  labelText: state.t.isRu
                      ? 'Зеркала: по одному URL на строку'
                      : 'Mirrors: one URL per line',
                ),
              ),
              TextField(
                controller: quota,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: state.t.isRu
                      ? 'Доля Smart Connect (0–100)'
                      : 'Smart Connect share (0–100)',
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(state.t.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(state.t.save),
          ),
        ],
      ),
    );
    if (saved == true) {
      try {
        final value = int.tryParse(quota.text.trim());
        if (value == null || value < 0 || value > 100) {
          throw const FormatException('Share must be between 0 and 100');
        }
        await state.setSubscriptionSources(
          sub.id,
          mirrors.text
              .split(RegExp(r'[\r\n]+'))
              .where((e) => e.trim().isNotEmpty)
              .toList(),
          value,
        );
      } catch (e) {
        if (mounted) showAppSnack(context, errorMessage(e, state.t));
      }
    }
    mirrors.dispose();
    quota.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final t = state.t;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Scaffold(
      appBar: isDesktopHost
          ? null
          : AppBar(
              title: Text(t.subscriptions),
              actions: [
                IconButton(
                  tooltip: t.backupExport,
                  onPressed: state.busy
                      ? null
                      : () async {
                          if (!await confirmPlaintextBackup(context, t)) return;
                          if (!context.mounted) return;
                          try {
                            await state.exportBackup();
                            if (context.mounted) {
                              showAppSnack(context, t.backupExported);
                            }
                          } catch (e) {
                            if (context.mounted) {
                              showAppSnack(context, errorMessage(e, t));
                            }
                          }
                        },
                  icon: const Icon(Icons.save_alt_rounded),
                ),
                IconButton(
                  tooltip: t.backupImport,
                  onPressed: state.busy
                      ? null
                      : () async {
                          try {
                            await state.importBackup();
                            if (context.mounted) {
                              showAppSnack(context, t.backupImported);
                            }
                          } catch (e) {
                            if (context.mounted) {
                              showAppSnack(context, errorMessage(e, t));
                            }
                          }
                        },
                  icon: const Icon(Icons.file_open_rounded),
                ),
                if (state.subscriptions.isNotEmpty)
                  IconButton(
                    tooltip: t.updateAll,
                    onPressed: state.subscriptionsRefreshing
                        ? null
                        : () => _updateAll(t),
                    icon: state.subscriptionsRefreshing
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.sync_rounded),
                  ),
              ],
            ),
      body: AppListView(
        padding: isDesktopHost
            ? const EdgeInsets.fromLTRB(24, 16, 24, 28)
            : kSettingsListPadding,
        children: [
          if (isDesktopHost)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 8, 4, 12),
              child: Row(
                children: [
                  Text(
                    t.subscriptions,
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    tooltip: t.backupExport,
                    onPressed: state.busy
                        ? null
                        : () async {
                            if (!await confirmPlaintextBackup(context, t)) {
                              return;
                            }
                            if (!context.mounted) return;
                            try {
                              await state.exportBackup();
                              if (context.mounted) {
                                showAppSnack(context, t.backupExported);
                              }
                            } catch (e) {
                              if (context.mounted) {
                                showAppSnack(context, errorMessage(e, t));
                              }
                            }
                          },
                    icon: const Icon(Icons.save_alt_rounded),
                  ),
                  IconButton(
                    tooltip: t.backupImport,
                    onPressed: state.busy
                        ? null
                        : () async {
                            try {
                              await state.importBackup();
                              if (context.mounted) {
                                showAppSnack(context, t.backupImported);
                              }
                            } catch (e) {
                              if (context.mounted) {
                                showAppSnack(context, errorMessage(e, t));
                              }
                            }
                          },
                    icon: const Icon(Icons.file_open_rounded),
                  ),
                  if (state.subscriptions.isNotEmpty)
                    IconButton(
                      tooltip: t.updateAll,
                      onPressed: state.busy ? null : () => _updateAll(t),
                      icon: const Icon(Icons.sync_rounded),
                    ),
                ],
              ),
            ),
          SettingsGroup(
            title: t.addSubscription,
            icon: Icons.add_link_rounded,
            // No rules between the URL field, the name field and the buttons.
            divider: false,
            children: [
              if (isDesktopHost)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Expanded(
                            flex: 5,
                            child: SizedBox(
                              height: 36,
                              child: TextField(
                                controller: _url,
                                style: theme.textTheme.bodySmall,
                                decoration: InputDecoration(
                                  isDense: true,
                                  hintText: t.subscriptionUrl,
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 8,
                                  ),
                                  suffixIcon: IconButton(
                                    icon: const Icon(
                                      Icons.content_paste_rounded,
                                      size: 18,
                                    ),
                                    onPressed: () async {
                                      final data = await Clipboard.getData(
                                        Clipboard.kTextPlain,
                                      );
                                      if (data?.text != null) {
                                        _url.text = data!.text!.trim();
                                      }
                                    },
                                  ),
                                  suffixIconConstraints: const BoxConstraints(
                                    minWidth: 36,
                                    minHeight: 36,
                                  ),
                                ),
                                keyboardType: TextInputType.url,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            flex: 2,
                            child: SizedBox(
                              height: 36,
                              child: TextField(
                                controller: _name,
                                style: theme.textTheme.bodySmall,
                                decoration: InputDecoration(
                                  isDense: true,
                                  hintText: t.nameHint,
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 8,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          SizedBox(
                            height: 36,
                            child: FilledButton.icon(
                              onPressed: state.busy ? null : () => _add(state),
                              icon: state.busy
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Icon(Icons.add_rounded, size: 18),
                              label: Text(t.add),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          OutlinedButton.icon(
                            onPressed: state.busy
                                ? null
                                : () => _createLocal(state),
                            icon: const Icon(Icons.folder_special_rounded),
                            label: Text(t.createLocalSubscription),
                          ),
                          if (supportsQrScan) ...[
                            const SizedBox(width: 8),
                            OutlinedButton.icon(
                              onPressed: state.busy
                                  ? null
                                  : () => _scanQr(state),
                              icon: const Icon(Icons.qr_code_scanner_rounded),
                              label: Text(t.importQr),
                            ),
                          ],
                          const SizedBox(width: 16),
                          Expanded(
                            child: Text(
                              t.createLocalHint,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                )
              else ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  child: TextField(
                    controller: _url,
                    decoration: InputDecoration(
                      labelText: t.subscriptionUrl,
                      hintText: t.pasteUrlHint,
                      suffixIcon: IconButton(
                        icon: const Icon(Icons.content_paste_rounded),
                        onPressed: () async {
                          final data = await Clipboard.getData(
                            Clipboard.kTextPlain,
                          );
                          if (data?.text != null) {
                            _url.text = data!.text!.trim();
                          }
                        },
                      ),
                    ),
                    keyboardType: TextInputType.url,
                    minLines: 1,
                    maxLines: 3,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: TextField(
                    controller: _name,
                    decoration: InputDecoration(labelText: t.nameHint),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                  // Hug the content: a 900 px wide primary bar on desktop read
                  // as a banner, not as a button.
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 280),
                      child: FilledButton.icon(
                        onPressed: state.busy ? null : () => _add(state),
                        icon: state.busy
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.add_rounded, size: 18),
                        label: Text(t.add),
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        onPressed: state.busy
                            ? null
                            : () => _createLocal(state),
                        icon: const Icon(Icons.folder_special_rounded),
                        label: Text(t.createLocalSubscription),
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
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  child: Text(
                    t.createLocalHint,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 16),
          if (state.subscriptions.isEmpty)
            AppEmptyState(
              icon: Icons.cloud_download_outlined,
              message: t.emptySubs,
              action: FilledButton.tonalIcon(
                onPressed: state.busy ? null : () => _add(state),
                icon: const Icon(Icons.add_rounded),
                label: Text(t.addSubscription),
              ),
            )
          else
            SettingsGroup(
              children: [
                for (final s in state.subscriptions)
                  _SubscriptionTile(
                    subscription: s,
                    selected: s.id == state.activeSubscriptionId,
                    state: state,
                    onUse: () async {
                      await state.switchSubscription(s.id);
                      if (context.mounted && !isDesktopHost) {
                        Navigator.pop(context);
                      }
                    },
                    onEdit: () => openAppPage(
                      context,
                      LocalSubscriptionPage(subscriptionId: s.id),
                    ),
                    onShare: () => _shareSub(state, s.id),
                    onRefresh: () async {
                      try {
                        final plan = await state.refreshSubscription(s.id);
                        if (plan != null && context.mounted) {
                          await showSubscriptionRefreshSheet(
                            context,
                            state,
                            plan,
                          );
                        }
                      } catch (e) {
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text(errorMessage(e, t))),
                          );
                        }
                      }
                    },
                    onRename: () => _rename(state, s.id, s.name),
                    onSources: () => _editSources(state, s),
                    onDelete: () async {
                      final ok = await confirmDelete(
                        context,
                        title: t.confirmDeleteTitle,
                        message: t.confirmDeleteSubscription,
                        confirmLabel: t.delete,
                        cancelLabel: t.cancel,
                      );
                      if (ok) await state.removeSubscription(s.id);
                    },
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

class _SubscriptionTile extends StatelessWidget {
  const _SubscriptionTile({
    required this.subscription,
    required this.selected,
    required this.state,
    required this.onUse,
    required this.onEdit,
    required this.onShare,
    required this.onRefresh,
    required this.onRename,
    required this.onSources,
    required this.onDelete,
  });

  final Subscription subscription;
  final bool selected;
  final AppState state;
  final VoidCallback onUse;
  final VoidCallback onEdit;
  final VoidCallback onShare;
  final VoidCallback onRefresh;
  final VoidCallback onRename;
  final VoidCallback onSources;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final t = state.t;
    final scheme = Theme.of(context).colorScheme;
    final s = subscription;
    final label = DisplayLabels.subscription(s.name, t);
    final host = DisplayLabels.subscriptionDetail(s.name);
    final info = s.userinfo;
    final extra = <String>[];
    if (info != null && info.hasExpire) {
      extra.add(
        info.isExpired ? t.subExpired : t.subDaysLeft(info.daysLeft ?? 0),
      );
    }
    if (info != null && info.hasQuota) {
      extra.add(
        '${TrafficFormat.bytes(info.used)} / ${TrafficFormat.bytes(info.total!)}',
      );
    }
    final count =
        '${t.serversCount(s.nodeCount)}${selected ? ' · ${t.current}' : ''}'
        '${extra.isEmpty ? '' : ' · ${extra.join(' · ')}'}';

    PopupMenuItem<String> item(String value, IconData icon, String label) {
      return PopupMenuItem(
        value: value,
        child: ListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          leading: Icon(icon),
          title: Text(label),
        ),
      );
    }

    return ListTile(
      selected: selected,
      leading: Icon(
        selected
            ? Icons.check_circle_rounded
            : (s.isLocal
                  ? Icons.folder_special_rounded
                  : Icons.rss_feed_rounded),
        color: selected ? scheme.primary : scheme.onSurfaceVariant,
      ),
      title: Text(
        s.isLocal ? '$label · ${t.localBadge}' : label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: host == null
          ? Text(count, maxLines: 1, overflow: TextOverflow.ellipsis)
          : Row(
              children: [
                Flexible(
                  child: Text(
                    count,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const Text(' · '),
                Expanded(
                  child: SensitiveBlur(
                    enabled: state.hidePersonalInfo,
                    child: Text(
                      host,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ],
            ),
      trailing: state.isRefreshingSubscription(subscription.id)
          ? const Padding(
              padding: EdgeInsets.all(12),
              child: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          : PopupMenuButton<String>(
        onSelected: (v) {
          switch (v) {
            case 'use':
              onUse();
            case 'edit':
              onEdit();
            case 'share':
              onShare();
            case 'refresh':
              onRefresh();
            case 'rename':
              onRename();
            case 'sources':
              onSources();
            case 'delete':
              onDelete();
          }
        },
        itemBuilder: (_) => [
          item('use', Icons.check_rounded, t.chooseSubscription),
          if (s.isLocal) item('edit', Icons.edit_rounded, t.editLocal),
          item('share', Icons.qr_code_2_rounded, t.shareSubscription),
          if (!s.isLocal) item('refresh', Icons.refresh_rounded, t.update),
          if (!s.isLocal)
            item(
              'sources',
              Icons.alt_route_rounded,
              t.isRu ? 'Зеркала и доля поиска' : 'Mirrors and search share',
            ),
          item('rename', Icons.drive_file_rename_outline_rounded, t.rename),
          item('delete', Icons.delete_outline_rounded, t.delete),
        ],
      ),
      onTap: () {
        if (s.isLocal) {
          onEdit();
          return;
        }
        onUse();
      },
    );
  }
}
