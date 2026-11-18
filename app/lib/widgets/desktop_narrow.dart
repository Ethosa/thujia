import 'package:flutter/material.dart';
import 'package:vpn_mastery/platform/host.dart';
import 'package:vpn_mastery/theme/status_colors.dart';
import 'package:vpn_mastery/widgets/desktop_metrics.dart';
import 'package:vpn_mastery/widgets/desktop_scroll.dart';

const kDesktopFormWidth = 760.0;
const kDesktopSettingsMaxWidth = 1080.0;
const kDesktopTitleBarHeight = 40.0;
const kDesktopCaptionButtonsWidth = 138.0;
const kDesktopSidebarWidth = 64.0;

/// Left-aligned form column on desktop so import fields don't span 1400px.
class DesktopNarrowBody extends StatelessWidget {
  const DesktopNarrowBody({super.key, required this.child, this.maxWidth});

  final Widget child;
  final double? maxWidth;

  @override
  Widget build(BuildContext context) {
    if (!isDesktopHost) return child;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
      child: Align(
        alignment: Alignment.topLeft,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth ?? kDesktopFormWidth),
          child: child,
        ),
      ),
    );
  }
}

/// Flex columns that follow **window width**, not the host OS.
/// Narrow / phone → one column (source order). Wide → 2–3 flex columns.
class DesktopFlexColumns extends StatelessWidget {
  const DesktopFlexColumns({
    super.key,
    required this.children,
    this.minWidth = 360,
    this.maxColumns = 2,
    this.spacing = 16,
    this.twoColumnMin = 780,
  });

  final List<Widget> children;
  final double minWidth;
  final int maxColumns;
  final double spacing;

  /// Content width below which we stack like mobile.
  final double twoColumnMin;

  @override
  Widget build(BuildContext context) {
    if (children.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, constraints) {
        var width = constraints.maxWidth;
        if (!width.isFinite || width <= 0) {
          width = MediaQuery.sizeOf(context).width;
        }
        final cols = adaptiveFlexColumnCount(
          width,
          maxColumns: maxColumns,
          twoColumnMin: twoColumnMin > 0 ? twoColumnMin : minWidth * 2,
        );
        if (cols <= 1) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < children.length; i++) ...[
                if (i > 0) SizedBox(height: spacing),
                children[i],
              ],
            ],
          );
        }
        // Contiguous chunks (not round-robin) so related cards stay stacked.
        final buckets = List.generate(cols, (_) => <Widget>[]);
        final n = children.length;
        final base = n ~/ cols;
        final rem = n % cols;
        var i = 0;
        for (var c = 0; c < cols; c++) {
          final size = base + (c < rem ? 1 : 0);
          for (var k = 0; k < size; k++) {
            buckets[c].add(children[i++]);
          }
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var c = 0; c < cols; c++) ...[
              if (c > 0) SizedBox(width: spacing),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var j = 0; j < buckets[c].length; j++) ...[
                      if (j > 0) SizedBox(height: spacing),
                      buckets[c][j],
                    ],
                  ],
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

/// Alias kept for older call sites — same flex-column packing.
class DesktopCardGrid extends StatelessWidget {
  const DesktopCardGrid({
    super.key,
    required this.children,
    this.minWidth = 360,
    this.maxColumns = 3,
    this.spacing = 16,
    this.minHeight,
  });

  final List<Widget> children;
  final double minWidth;
  final int maxColumns;
  final double spacing;
  final double? minHeight;

  @override
  Widget build(BuildContext context) {
    return DesktopFlexColumns(
      minWidth: minWidth,
      maxColumns: maxColumns,
      spacing: spacing,
      twoColumnMin: minWidth * 2,
      children: children,
    );
  }
}

/// Centers a settings sheet and gives it a definite width so [Align] cannot
/// leave a 1080px column stuck to the left of a wide window.
class DesktopSettingsFrame extends StatelessWidget {
  const DesktopSettingsFrame({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!isDesktopHost) return child;
    return LayoutBuilder(
      builder: (context, constraints) {
        final maxW = constraints.maxWidth;
        final width = !maxW.isFinite
            ? kDesktopSettingsMaxWidth
            : maxW.clamp(0.0, kDesktopSettingsMaxWidth).toDouble();
        return Align(
          alignment: Alignment.topCenter,
          child: SizedBox(width: width, child: child),
        );
      },
    );
  }
}

Widget _desktopSettingsStack(List<Widget> items) {
  if (items.isEmpty) return const SizedBox.shrink();
  if (items.length == 1) return items.first;
  return Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (var i = 0; i < items.length; i++) ...[
        if (i > 0) const SizedBox(height: 20),
        items[i],
      ],
    ],
  );
}

/// Padded settings page — one column of section cards, same as the phone.
class DesktopSettingsView extends StatelessWidget {
  const DesktopSettingsView({
    super.key,
    required this.cards,
    this.sideCards,
    this.header,
    this.footer,
    this.smoothScroll = true,
  });

  final List<Widget> cards;

  /// Wide desktop: [cards] on the left, [sideCards] on the right.
  /// Avoids a tall left column and two tiny cards floating on the right.
  final List<Widget>? sideCards;
  final Widget? header;
  final Widget? footer;
  final bool smoothScroll;

  @override
  Widget build(BuildContext context) {
    final trailing = sideCards;
    final children = <Widget>[
      if (header != null) ...[header!, const SizedBox(height: 16)],
      if (isDesktopHost)
        DesktopFlexColumns(
          maxColumns: 2,
          twoColumnMin: 840,
          spacing: 20,
          children: trailing == null
              ? cards
              : [
                  _desktopSettingsStack(cards),
                  _desktopSettingsStack(trailing),
                ],
        )
      else ...[
        ...cards,
        ...?trailing,
      ],
      if (footer != null) ...[const SizedBox(height: 20), footer!],
    ];
    Widget list = smoothScroll
        ? AppListView(
            padding: isDesktopHost
                ? const EdgeInsets.fromLTRB(24, 16, 24, 24)
                : kSettingsListPadding,
            children: children,
          )
        : ListView(
            padding: isDesktopHost
                ? const EdgeInsets.fromLTRB(24, 16, 24, 24)
                : kSettingsListPadding,
            children: children,
          );
    if (!isDesktopHost) return list;
    return DesktopSettingsFrame(child: list);
  }
}

/// Slim back+title strip on desktop; regular AppBar on mobile.
PreferredSizeWidget chromeAppBar(
  BuildContext context, {
  required String title,
  List<Widget>? actions,
}) {
  if (!isDesktopHost) {
    return AppBar(title: Text(title), actions: actions);
  }
  final theme = Theme.of(context);
  final canPop = Navigator.of(context).canPop();
  final scale = desktopUiScaleOf(context);
  return PreferredSize(
    preferredSize: Size.fromHeight(52 * scale),
    child: Material(
      color: theme.colorScheme.surface,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: theme.colorScheme.outline.withValues(alpha: 0.12),
            ),
          ),
        ),
        child: SizedBox(
          height: 52 * scale,
          child: Row(
            children: [
              if (canPop)
                IconButton(
                  tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                  icon: Icon(
                    Icons.arrow_back_rounded,
                    size: desktopIconSize(context, 22),
                  ),
                  onPressed: () => Navigator.maybePop(context),
                )
              else
                SizedBox(width: 20 * scale),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              ...?actions,
              const SizedBox(width: 8),
            ],
          ),
        ),
      ),
    ),
  );
}
