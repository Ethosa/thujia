import 'package:flutter/material.dart';
import 'package:vpn_mastery/platform/host.dart';
import 'package:vpn_mastery/theme/app_theme.dart';
import 'package:vpn_mastery/widgets/desktop_metrics.dart';

class SettingsGroup extends StatelessWidget {
  const SettingsGroup({
    super.key,
    required this.children,
    this.title,
    this.subtitle,
    this.icon,
    this.divider = true,
  });

  final String? title;
  final String? subtitle;
  final IconData? icon;

  /// Hairlines between children. A form (fields, buttons) reads better
  /// without rules running under every input.
  final bool divider;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final heading = title != null || subtitle != null || icon != null;
    final desktop = isDesktopHost;

    return Padding(
      padding: EdgeInsets.only(bottom: desktop ? 0 : 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (heading)
            Padding(
              padding: EdgeInsets.fromLTRB(desktop ? 16 : 2, 4, 16, 6),
              child: Row(
                crossAxisAlignment: subtitle != null
                    ? CrossAxisAlignment.start
                    : CrossAxisAlignment.center,
                children: [
                  if (icon != null) ...[
                    Icon(
                      icon,
                      size: desktop ? 16 : 12,
                      color: scheme.onSurfaceVariant,
                    ),
                    SizedBox(width: desktop ? 8 : 6),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (title != null)
                          Padding(
                            padding: EdgeInsets.only(
                              top: !desktop &&
                                      icon != null &&
                                      subtitle != null
                                  ? 6
                                  : desktop && subtitle != null
                                  ? 1
                                  : 0,
                            ),
                            child: Text(
                              title!.toUpperCase(),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppType.mono(
                                size: 9.5,
                                weight: FontWeight.w700,
                                color: scheme.onSurfaceVariant,
                                letterSpacing: 1.0,
                              ),
                            ),
                          ),
                        if (subtitle != null) ...[
                          if (title != null) const SizedBox(height: 4),
                          Text(
                            subtitle!,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                              fontSize: 11.5,
                              height: 1.35,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          // Material (not DecoratedBox): list tiles paint ink on it.
          Material(
            color: scheme.surfaceContainerLow,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppTheme.radius),
              side: BorderSide(color: scheme.outlineVariant),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < children.length; i++) ...[
                  if (i > 0 && divider)
                    Divider(
                      height: 1,
                      indent: 12,
                      endIndent: 12,
                      color: scheme.outlineVariant,
                    ),
                  children[i],
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class SettingsLeadingIcon extends StatelessWidget {
  const SettingsLeadingIcon(this.icon, {super.key});

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final desktop = isDesktopHost;
    final scale = desktop ? desktopUiScaleOf(context) : 1.0;
    final box = (desktop ? 26.0 : 22.0) * scale;
    final glyph = (desktop ? 15.0 : 13.0) * scale;
    return Container(
      width: box,
      height: box,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: scheme.onSurface.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(5),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Icon(icon, color: scheme.onSurfaceVariant, size: glyph),
    );
  }
}

class SettingsChoiceTile extends StatelessWidget {
  const SettingsChoiceTile({
    super.key,
    required this.title,
    required this.selected,
    required this.onTap,
    this.subtitle,
    this.icon,
    this.leading,
    this.enabled = true,
  });

  final String title;
  final String? subtitle;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;
  final Widget? leading;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListTile(
      leading: leading ?? (icon == null ? null : SettingsLeadingIcon(icon!)),
      title: Text(title),
      subtitle: subtitle == null ? null : Text(subtitle!),
      trailing: selected
          ? Icon(Icons.check_rounded, color: scheme.primary)
          : const SizedBox(width: 24),
      selected: selected,
      enabled: enabled,
      onTap: enabled ? onTap : null,
    );
  }
}

class SettingsNavCard extends StatelessWidget {
  const SettingsNavCard({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Material(
      color: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTheme.radius),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        hoverColor: scheme.onSurface.withValues(alpha: 0.05),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 9, 10, 9),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              SettingsLeadingIcon(icon),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                        fontSize: 11.5,
                        height: 1.3,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Icon(
                Icons.chevron_right_rounded,
                size: desktopIconSize(context, 18),
                color: scheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
