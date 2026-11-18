import 'package:flutter/material.dart';
import 'package:silky_scroll/silky_scroll.dart';
import 'package:vpn_mastery/platform/host.dart';
import 'package:vpn_mastery/services/app_state.dart';

const kDesktopSilky = SilkyScrollConfig(
  silkyScrollDuration: Duration(milliseconds: 300),
  scrollSpeed: 1.3,
  animationCurve: Curves.easeOutCubic,
  enableStretchEffect: false,
  physics: ClampingScrollPhysics(),
);

bool desktopSmoothScroll(BuildContext context) {
  return isDesktopHost &&
      (AppStateScope.maybeOf(context)?.smoothScrolling ?? true);
}

/// [ListView] with silky_scroll on desktop when the setting is on.
class AppListView extends StatelessWidget {
  const AppListView({
    super.key,
    this.padding,
    this.controller,
    this.shrinkWrap = false,
    this.primary,
    this.physics,
    required this.children,
  });

  final EdgeInsetsGeometry? padding;
  final ScrollController? controller;
  final bool shrinkWrap;
  final bool? primary;
  final ScrollPhysics? physics;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    if (!desktopSmoothScroll(context)) {
      return ListView(
        padding: padding,
        controller: controller,
        shrinkWrap: shrinkWrap,
        primary: primary,
        physics: physics,
        children: children,
      );
    }
    return SilkyListView(
      silkyConfig: kDesktopSilky,
      padding: padding,
      controller: controller,
      shrinkWrap: shrinkWrap,
      children: children,
    );
  }
}

/// [ListView.builder] with silky_scroll on desktop when the setting is on.
class AppListViewBuilder extends StatelessWidget {
  const AppListViewBuilder({
    super.key,
    this.padding,
    this.controller,
    this.itemExtent,
    this.addAutomaticKeepAlives = true,
    required this.itemCount,
    required this.itemBuilder,
  });

  final EdgeInsetsGeometry? padding;
  final ScrollController? controller;
  final double? itemExtent;
  final bool addAutomaticKeepAlives;
  final int itemCount;
  final NullableIndexedWidgetBuilder itemBuilder;

  @override
  Widget build(BuildContext context) {
    if (!desktopSmoothScroll(context)) {
      return ListView.builder(
        padding: padding,
        controller: controller,
        itemExtent: itemExtent,
        addAutomaticKeepAlives: addAutomaticKeepAlives,
        itemCount: itemCount,
        itemBuilder: itemBuilder,
      );
    }
    return SilkyListView.builder(
      silkyConfig: kDesktopSilky,
      padding: padding,
      controller: controller,
      itemExtent: itemExtent,
      addAutomaticKeepAlives: addAutomaticKeepAlives,
      itemCount: itemCount,
      itemBuilder: itemBuilder,
    );
  }
}

/// [SingleChildScrollView] with silky_scroll on desktop when the setting is on.
class AppSingleChildScrollView extends StatelessWidget {
  const AppSingleChildScrollView({
    super.key,
    this.padding,
    this.controller,
    required this.child,
  });

  final EdgeInsetsGeometry? padding;
  final ScrollController? controller;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!desktopSmoothScroll(context)) {
      return SingleChildScrollView(
        padding: padding,
        controller: controller,
        child: child,
      );
    }
    return SilkySingleChildScrollView(
      silkyConfig: kDesktopSilky,
      padding: padding,
      controller: controller,
      child: child,
    );
  }
}
