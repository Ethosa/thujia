import 'package:flutter/material.dart';
import 'package:vpn_mastery/platform/host.dart';

const _kDesktopTransition = Duration(milliseconds: 170);

/// Uses the theme's page transitions so Android predictive back can peek
/// at the previous route while the gesture is in progress.
class AppPageRoute<T> extends MaterialPageRoute<T> {
  AppPageRoute({required super.builder});

  @override
  Duration get transitionDuration =>
      isDesktopHost ? _kDesktopTransition : super.transitionDuration;

  @override
  Duration get reverseTransitionDuration =>
      isDesktopHost ? _kDesktopTransition : super.reverseTransitionDuration;

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (!isDesktopHost) {
      return super.buildTransitions(
        context,
        animation,
        secondaryAnimation,
        child,
      );
    }
    final fade = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    return FadeTransition(
      opacity: fade,
      child: SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0.028, 0),
          end: Offset.zero,
        ).animate(fade),
        child: child,
      ),
    );
  }
}

Future<T?> openAppPage<T>(BuildContext context, Widget page) {
  return Navigator.of(context).push<T>(AppPageRoute(builder: (_) => page));
}
