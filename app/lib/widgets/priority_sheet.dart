import 'package:flutter/material.dart';
import 'package:vpn_mastery/l10n/app_strings.dart';
import 'package:vpn_mastery/models/profile.dart';
import 'package:vpn_mastery/services/app_state.dart';
import 'package:vpn_mastery/services/smart_connect/priority.dart';
import 'package:vpn_mastery/theme/status_colors.dart';
import 'package:vpn_mastery/utils/country_code.dart';
import 'package:vpn_mastery/utils/display_labels.dart';
import 'package:vpn_mastery/widgets/country_flag_icon.dart';

/// Explains the priority score of one node and lets the user improve it
/// without leaving the sheet.
Future<void> showPrioritySheet(
  BuildContext context, {
  required AppState state,
  required Profile profile,
}) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (_) => _PrioritySheet(state: state, profile: profile),
  );
}

class _PrioritySheet extends StatelessWidget {
  const _PrioritySheet({required this.state, required this.profile});

  final AppState state;
  final Profile profile;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: state,
      builder: (context, _) {
        final t = state.t;
        final theme = Theme.of(context);
        final scheme = theme.colorScheme;
        final priority = state.smartPriorityOf(profile, forDisplay: true);
        final history = state.smartHistoryOf(profile.id);
        final ping = state.displayPing(profile.id);
        final eligible = state.smartEligible(profile);
        final russian = t.isRu;

        return SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(
                  20,
                  0,
                  20,
                  MediaQuery.paddingOf(context).bottom + 16,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _header(t, priority, theme: theme, scheme: scheme),
                    if (priority == null) ...[
                      const SizedBox(height: 14),
                      Text(
                        russian
                            ? 'Баллы появятся, когда настроены страны Smart Connect.'
                            : 'Points appear after Smart Connect country rules are set.',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ] else ...[
                      const SizedBox(height: 12),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(999),
                        child: LinearProgressIndicator(
                          minHeight: 6,
                          value: (priority.total / SmartPriority.maxTotal)
                              .clamp(0.0, 1.0),
                          color: _tone(priority.total, scheme),
                          backgroundColor: scheme.surfaceContainerHighest,
                        ),
                      ),
                      if (!eligible) ...[
                        const SizedBox(height: 10),
                        Container(
                          padding: const EdgeInsets.fromLTRB(12, 9, 12, 9),
                          decoration: BoxDecoration(
                            color: scheme.surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(
                                Icons.info_outline_rounded,
                                size: 16,
                                color: scheme.onSurfaceVariant,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  state.isSmartBlocked(profile)
                                      ? (russian
                                            ? 'Сервер вручную исключён из '
                                                  'автовыбора. Баллы всё равно '
                                                  'показывают его качество.'
                                            : 'Manually excluded from auto '
                                                  'selection. Points still '
                                                  'describe its quality.')
                                      : (russian
                                            ? 'Правило стран Smart Connect '
                                                  'не допускает эту страну. '
                                                  'Баллы всё равно показывают '
                                                  'качество сервера.'
                                            : 'The Smart Connect country rule '
                                                  'excludes this country. '
                                                  'Points still describe the '
                                                  'server.'),
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                    height: 1.3,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: 14),
                      _rows(t, priority, history, ping, scheme: scheme),
                      const SizedBox(height: 12),
                      Text(
                        russian
                            ? '1 балл ≈ 35 мс форы при автовыборе. '
                                  'История: успех +2, сбой −4; старые '
                                  'результаты слабеют на 50% за 14 дней.'
                            : '1 point ≈ 35 ms of head start when picking. '
                                  'History: +2 per success, −4 per failure; '
                                  'old results fade by 50% every 14 days.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                          height: 1.35,
                        ),
                      ),
                      const SizedBox(height: 14),
                      _actions(context, t),
                    ],
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _header(
    AppStrings t,
    SmartPriority? priority, {
    required ThemeData theme,
    required ColorScheme scheme,
  }) {
    final name = DisplayLabels.node(profile, unnamed: t.unnamedServer);
    final tone = priority == null
        ? scheme.onSurfaceVariant
        : _tone(priority.total, scheme);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: CountryFlagIcon(iso: profile.countryCode, size: 26, radius: 7),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                '${profile.protocol.label} · '
                '${DisplayLabels.transportBadge(profile)}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              t.isRu ? 'БАЛЛЫ' : 'POINTS',
              style: theme.textTheme.labelSmall?.copyWith(
                color: scheme.onSurfaceVariant,
                letterSpacing: 0.7,
                fontWeight: FontWeight.w700,
              ),
            ),
            Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: '${priority?.total ?? 0}',
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: tone,
                      height: 1.05,
                    ),
                  ),
                  TextSpan(
                    text: '/${SmartPriority.maxTotal}',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _rows(
    AppStrings t,
    SmartPriority priority,
    ({int successes, int failures}) history,
    int? ping, {
    required ColorScheme scheme,
  }) {
    final russian = t.isRu;
    final ms = russian ? 'мс' : 'ms';
    final country = profile.countryCode == null
        ? (russian ? 'Страна не определена' : 'Country unknown')
        : CountryCode.localizedName(profile.countryCode!, russian: russian);

    final protocolBits = <String>[
      if (priority.modern > 0) '${t.pointsModern} +${priority.modern}',
      if (priority.preferredProtocol > 0)
        '${t.pointsFavorite} +${priority.preferredProtocol}',
    ];
    final countryBits = <String>[
      if (priority.allowedCountry > 0)
        '${t.pointsSelected} +${priority.allowedCountry}',
      if (priority.favoriteCountry > 0)
        '${t.pointsFavoriteF} +${priority.favoriteCountry}',
    ];

    final rows = <Widget>[
      _ScoreRow(
        icon: Icons.speed_rounded,
        title: t.pointsPing,
        subtitle: ping == null
            ? (russian ? 'Нет свежего пинга' : 'No fresh ping')
            : '$ping $ms'
                  '${state.isTcpDisplayPing(profile.id) ? ' · TCP' : ''}',
        points: priority.latency,
        scheme: scheme,
      ),
      _ScoreRow(
        icon: Icons.lan_rounded,
        title: t.pointsProtocol,
        subtitle: protocolBits.isEmpty
            ? (russian ? 'Без бонусов' : 'No bonus')
            : protocolBits.join(' · '),
        points: priority.protocolPoints,
        scheme: scheme,
      ),
      _ScoreRow(
        icon: Icons.public_rounded,
        title: t.pointsCountry,
        subtitle: countryBits.isEmpty
            ? country
            : '$country · ${countryBits.join(' · ')}',
        points: priority.countryPoints,
        scheme: scheme,
      ),
      _ScoreRow(
        icon: Icons.history_rounded,
        title: t.pointsHistory,
        subtitle: russian
            ? 'Успешно: ${history.successes} · Сбоев: ${history.failures}'
            : 'Successes: ${history.successes} · Failures: '
                  '${history.failures}',
        points: priority.reliability,
        scheme: scheme,
      ),
    ];

    return Container(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(14),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0)
              Divider(
                height: 1,
                indent: 44,
                endIndent: 14,
                color: scheme.outline.withValues(alpha: 0.12),
              ),
            rows[i],
          ],
        ],
      ),
    );
  }

  Widget _actions(BuildContext context, AppStrings t) {
    final russian = t.isRu;
    final pending = state.pingPendingIds.contains(profile.id);
    final favorite = state.isFavorite(profile.id);
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        TextButton.icon(
          onPressed: pending
              ? null
              : () =>
                    state.pingServers(candidates: [profile], interactive: true),
          icon: pending
              ? const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.speed_rounded, size: 18),
          label: Text(russian ? 'Пинг' : 'Ping'),
        ),
        TextButton.icon(
          onPressed: () => state.toggleFavorite(profile.id),
          icon: Icon(
            favorite ? Icons.star_rounded : Icons.star_outline_rounded,
            size: 18,
          ),
          label: Text(
            favorite ? (russian ? 'Из избранного' : 'Unfavorite') : t.favorite,
          ),
        ),
        const SizedBox(width: 4),
        FilledButton.tonal(
          onPressed: () => Navigator.pop(context),
          child: Text(russian ? 'Готово' : 'Done'),
        ),
      ],
    );
  }

  Color _tone(int total, ColorScheme scheme) {
    if (total >= 16) return scheme.statusConnected;
    if (total >= 10) return scheme.tertiary;
    return scheme.onSurfaceVariant;
  }
}

class _ScoreRow extends StatelessWidget {
  const _ScoreRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.points,
    required this.scheme,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final int points;
  final ColorScheme scheme;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tone = points > 0
        ? scheme.statusConnected
        : points < 0
        ? scheme.error
        : scheme.onSurfaceVariant;
    final label = points > 0 ? '+$points' : '$points';
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      child: Row(
        children: [
          Icon(icon, size: 18, color: scheme.onSurfaceVariant),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  subtitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Text(
            label,
            style: theme.textTheme.titleSmall?.copyWith(
              color: tone,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}
