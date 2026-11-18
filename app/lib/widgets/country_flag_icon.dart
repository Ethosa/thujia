import 'package:flag/flag.dart';
import 'package:flutter/material.dart';

/// Square country flag (same 1×1 set as Iconify `flag`, via lipis/flag-icons).
class CountryFlagIcon extends StatelessWidget {
  const CountryFlagIcon({
    super.key,
    required this.iso,
    this.size = 40,
    this.radius = 10,
  });

  final String? iso;
  final double size;
  final double radius;

  static String? _mapped(String? iso) {
    final code = iso?.trim().toUpperCase();
    if (code == null || code.length != 2) return null;
    return switch (code) {
      'UK' || 'EN' => 'GB',
      _ => code,
    };
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final code = _mapped(iso);
    final r = radius.clamp(0, size / 2).toDouble();
    return RepaintBoundary(
      child: SizedBox(
        width: size,
        height: size,
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(r),
            border: Border.all(
              color: scheme.outline.withValues(alpha: 0.28),
            ),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(r > 0.5 ? r - 0.5 : 0),
            child: code == null
                ? _placeholder(scheme)
                : Flag.fromString(
                    code,
                    height: size,
                    width: size,
                    fit: BoxFit.cover,
                    flagSize: FlagSize.size_1x1,
                    replacement: _placeholder(scheme),
                  ),
          ),
        ),
      ),
    );
  }

  Widget _placeholder(ColorScheme scheme) {
    return ColoredBox(
      color: scheme.surfaceContainerHighest,
      child: Icon(
        Icons.public_rounded,
        size: size * 0.72,
        color: scheme.onSurfaceVariant,
      ),
    );
  }
}
