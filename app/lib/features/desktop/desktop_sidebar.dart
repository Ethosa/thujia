import 'package:flutter/material.dart';
import 'package:vpn_mastery/widgets/desktop_metrics.dart';
import 'package:vpn_mastery/widgets/desktop_narrow.dart';

class DesktopSidebar extends StatelessWidget {
  const DesktopSidebar({
    super.key,
    required this.index,
    required this.onSelect,
    required this.servers,
    required this.dashboard,
    required this.subscriptions,
    required this.settings,
  });

  final int index;
  final ValueChanged<int> onSelect;
  final String servers;
  final String dashboard;
  final String subscriptions;
  final String settings;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final scale = desktopUiScaleOf(context);
    return Material(
      color: scheme.surfaceContainerLow,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(
            right: BorderSide(color: scheme.outline.withValues(alpha: 0.12)),
          ),
        ),
        child: SizedBox(
          width: kDesktopSidebarWidth * scale,
          child: Column(
            children: [
              const SizedBox(height: 8),
              _Item(
                selected: index == 0,
                icon: Icons.dns_outlined,
                selectedIcon: Icons.dns_rounded,
                label: servers,
                onTap: () => onSelect(0),
              ),
              _Item(
                selected: index == 1,
                icon: Icons.insights_outlined,
                selectedIcon: Icons.insights_rounded,
                label: dashboard,
                onTap: () => onSelect(1),
              ),
              _Item(
                selected: index == 2,
                icon: Icons.rss_feed_outlined,
                selectedIcon: Icons.rss_feed_rounded,
                label: subscriptions,
                onTap: () => onSelect(2),
              ),
              _Item(
                selected: index == 3,
                icon: Icons.settings_outlined,
                selectedIcon: Icons.settings_rounded,
                label: settings,
                onTap: () => onSelect(3),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Item extends StatefulWidget {
  const _Item({
    required this.selected,
    required this.icon,
    required this.selectedIcon,
    required this.label,
    required this.onTap,
  });

  final bool selected;
  final IconData icon;
  final IconData selectedIcon;
  final String label;
  final VoidCallback onTap;

  @override
  State<_Item> createState() => _ItemState();
}

class _ItemState extends State<_Item> {
  var _over = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final selected = widget.selected;
    final bg = selected
        ? scheme.primary.withValues(alpha: 0.16)
        : _over
        ? scheme.onSurface.withValues(alpha: 0.06)
        : Colors.transparent;
    final fg = selected ? scheme.primary : scheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      child: Tooltip(
        message: widget.label,
        waitDuration: const Duration(milliseconds: 400),
        child: Semantics(
          button: true,
          selected: selected,
          label: widget.label,
          child: MouseRegion(
            onEnter: (_) => setState(() => _over = true),
            onExit: (_) => setState(() => _over = false),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              curve: Curves.easeOutCubic,
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: widget.onTap,
                  borderRadius: BorderRadius.circular(10),
                  child: SizedBox(
                    height: 44,
                    child: Center(
                      child: Icon(
                        selected ? widget.selectedIcon : widget.icon,
                        size: desktopIconSize(context, 24),
                        color: fg,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
