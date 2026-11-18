import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:vpn_mastery/l10n/app_strings.dart';
import 'package:vpn_mastery/models/profile.dart';
import 'package:vpn_mastery/platform/host.dart';
import 'package:vpn_mastery/services/app_state.dart';
import 'package:vpn_mastery/utils/display_labels.dart';
import 'package:vpn_mastery/widgets/ui_feedback.dart';

Future<void> showNodeActions(
  BuildContext context, {
  required AppState state,
  required Profile profile,
}) async {
  final t = state.t;
  if (isDesktopHost) {
    await showDialog<void>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(
          DisplayLabels.node(profile, unnamed: t.unnamedServer),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        children: [
          for (final item in _items(context, state, profile, t))
            SimpleDialogOption(
              onPressed: () {
                Navigator.pop(ctx);
                item.onTap();
              },
              child: Row(
                children: [
                  Icon(item.icon, size: 20),
                  const SizedBox(width: 12),
                  Expanded(child: Text(item.label)),
                ],
              ),
            ),
        ],
      ),
    );
    return;
  }

  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (ctx) {
      return SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final item in _items(context, state, profile, t))
              ListTile(
                leading: Icon(item.icon),
                title: Text(item.label),
                onTap: () {
                  Navigator.pop(ctx);
                  item.onTap();
                },
              ),
          ],
        ),
      );
    },
  );
}

class _Item {
  const _Item({required this.icon, required this.label, required this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback onTap;
}

List<_Item> _items(
  BuildContext host,
  AppState state,
  Profile profile,
  AppStrings t,
) {
  final fav = state.isFavorite(profile.id);
  return [
    _Item(
      icon: fav ? Icons.star_rounded : Icons.star_outline_rounded,
      label: fav ? t.unfavorite : t.favorite,
      onTap: () => state.toggleFavorite(profile.id),
    ),
    _Item(
      icon: Icons.content_copy_rounded,
      label: t.copyNodeLink,
      onTap: () => _copyLink(host, state, profile),
    ),
    _Item(
      icon: Icons.qr_code_rounded,
      label: t.shareNodeQr,
      onTap: () => _showQr(host, state, profile),
    ),
    _Item(
      icon: Icons.speed_rounded,
      label: t.pingThisNode,
      onTap: () => state.pingServers(candidates: [profile], interactive: true),
    ),
    _Item(
      icon: Icons.network_ping_rounded,
      label: t.isRu ? 'Проверить TCP до сервера' : 'Check server TCP',
      onTap: () => state.pingProfile(profile),
    ),
    _Item(
      icon: state.isSmartBlocked(profile)
          ? Icons.check_circle_outline_rounded
          : Icons.block_rounded,
      label: state.isSmartBlocked(profile)
          ? (t.isRu ? 'Разрешить автовыбор' : 'Allow auto selection')
          : (t.isRu ? 'Исключить из автовыбора' : 'Exclude from auto selection'),
      onTap: () => state.setSmartBlocked(
        profile, !state.isSmartBlocked(profile)),
    ),
  ];
}

Future<void> _copyLink(
  BuildContext host,
  AppState state,
  Profile profile,
) async {
  final raw = profile.rawUri?.trim() ?? '';
  if (raw.isEmpty) {
    if (host.mounted) showAppSnack(host, state.t.noNodeLink);
    return;
  }
  await Clipboard.setData(ClipboardData(text: raw));
  if (host.mounted) showAppSnack(host, state.t.nodeCopied);
}

Future<void> _showQr(BuildContext host, AppState state, Profile profile) async {
  final raw = profile.rawUri?.trim() ?? '';
  if (raw.isEmpty) {
    if (host.mounted) showAppSnack(host, state.t.noNodeLink);
    return;
  }
  if (raw.length > 1200) {
    await Clipboard.setData(ClipboardData(text: raw));
    if (host.mounted) showAppSnack(host, state.t.shareQrTooLong);
    return;
  }
  if (!host.mounted) return;
  await showDialog<void>(
    context: host,
    builder: (c) => AlertDialog(
      title: Text(state.t.shareNodeQr),
      content: SizedBox(
        width: 240,
        height: 240,
        child: QrImageView(data: raw, backgroundColor: Colors.white),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(c),
          child: Text(state.t.cancel),
        ),
      ],
    ),
  );
}
