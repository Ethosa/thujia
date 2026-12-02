import 'package:flutter/material.dart';
import 'package:vpn_mastery/models/profile.dart';
import 'package:vpn_mastery/services/app_state.dart';
import 'package:vpn_mastery/widgets/country_flag_icon.dart';

/// Shows what a subscription refresh will add/remove and applies it only after
/// the user confirms. The caller must have staged the plan first.
Future<void> showSubscriptionRefreshSheet(
  BuildContext context,
  AppState state,
  SubscriptionRefreshPlan plan,
) async {
  final t = state.t;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (sheetContext) {
      final theme = Theme.of(sheetContext);
      final scheme = theme.colorScheme;
      final added = plan.added;
      final removed = plan.removed;
      final unchanged = plan.unchanged.clamp(0, plan.incoming.length);
      final maxHeight = MediaQuery.sizeOf(sheetContext).height * 0.78;
      return ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(
                t.subscriptionRefreshTitle(plan.subscriptionName),
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  _CountChip(
                    label: t.subscriptionRefreshAdded,
                    value: '+${added.length}',
                    color: const Color(0xFF2E7D32),
                  ),
                  _CountChip(
                    label: t.subscriptionRefreshRemoved,
                    value: '-${removed.length}',
                    color: scheme.error,
                  ),
                  _CountChip(
                    label: t.subscriptionRefreshUnchanged,
                    value: '$unchanged',
                    color: scheme.onSurfaceVariant,
                  ),
                ],
              ),
            ),
            if (added.isEmpty && removed.isEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
                child: Text(
                  t.subscriptionRefreshNoChanges,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            if (removed.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: scheme.errorContainer.withValues(alpha: 0.5),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(10),
                    child: Text(
                      t.subscriptionRefreshRemovedWarning,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onErrorContainer,
                      ),
                    ),
                  ),
                ),
              ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                children: [
                  if (added.isNotEmpty)
                    _ProfileSection(
                      title: t.subscriptionRefreshAdded,
                      profiles: added,
                      color: const Color(0xFF2E7D32),
                      moreLabel: t.subscriptionRefreshMore,
                      unnamed: t.unnamedServer,
                    ),
                  if (removed.isNotEmpty)
                    _ProfileSection(
                      title: t.subscriptionRefreshRemoved,
                      profiles: removed,
                      color: scheme.error,
                      moreLabel: t.subscriptionRefreshMore,
                      unnamed: t.unnamedServer,
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(sheetContext),
                    child: Text(t.subscriptionRefreshCancel),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: () async {
                      await state.applySubscriptionRefresh(plan);
                      if (sheetContext.mounted) Navigator.pop(sheetContext);
                    },
                    child: Text(t.subscriptionRefreshApply),
                  ),
                ],
              ),
            ),
          ],
          ),
        ),
      );
    },
  );
}

class _CountChip extends StatelessWidget {
  const _CountChip({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              value,
              style: theme.textTheme.labelLarge?.copyWith(
                color: color,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(width: 5),
            Text(
              label,
              style: theme.textTheme.labelMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ProfileSection extends StatelessWidget {
  const _ProfileSection({
    required this.title,
    required this.profiles,
    required this.color,
    required this.moreLabel,
    required this.unnamed,
  });

  final String title;
  final List<Profile> profiles;
  final Color color;
  final String Function(int) moreLabel;
  final String unnamed;

  static const _shown = 6;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final visible = profiles.take(_shown).toList();
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$title · ${profiles.length}',
            style: theme.textTheme.labelLarge?.copyWith(
              color: color,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          for (final profile in visible)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                children: [
                  CountryFlagIcon(
                    iso: profile.countryCode,
                    size: 16,
                    radius: 4,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      profile.name.trim().isEmpty ? unnamed : profile.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                ],
              ),
            ),
          if (profiles.length > _shown)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                moreLabel(profiles.length - _shown),
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
