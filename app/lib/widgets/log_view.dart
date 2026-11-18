import 'package:flutter/material.dart';
import 'package:vpn_mastery/theme/status_colors.dart';

final _stampRe = RegExp(
  r'^(\d{2}:\d{2}:\d{2}(?:\.\d+)?)\s+([IWEDitwe])\/(\S+)\s*(.*)$',
);
final _androidRe = RegExp(r'^([IWEDitwe])\/(\S+)\s+(.*)$');
final _errorWord = RegExp(
  r'\b(ERROR|FATAL|ERR)\b|\[ERROR\]',
  caseSensitive: false,
);
final _warnWord = RegExp(r'\bWARN(?:ING)?\b|\[WARN', caseSensitive: false);
final _debugWord = RegExp(r'\b(DEBUG|TRACE)\b|\[DEBUG\]', caseSensitive: false);

class ParsedLogLine {
  const ParsedLogLine({
    required this.raw,
    this.time,
    this.level,
    this.tag,
    required this.message,
  });

  final String raw;
  final String? time;
  final String? level;
  final String? tag;
  final String message;

  bool get isError => level == 'E';
  bool get isWarn => level == 'W';
}

ParsedLogLine parseLogLine(String raw) {
  final stamp = _stampRe.firstMatch(raw);
  if (stamp != null) {
    return ParsedLogLine(
      raw: raw,
      time: stamp[1],
      level: stamp[2]!.toUpperCase(),
      tag: stamp[3],
      message: stamp[4] ?? '',
    );
  }
  final android = _androidRe.firstMatch(raw);
  if (android != null) {
    return ParsedLogLine(
      raw: raw,
      level: android[1]!.toUpperCase(),
      tag: android[2],
      message: android[3] ?? '',
    );
  }
  final level = _errorWord.hasMatch(raw)
      ? 'E'
      : _warnWord.hasMatch(raw)
      ? 'W'
      : _debugWord.hasMatch(raw)
      ? 'D'
      : 'I';
  return ParsedLogLine(raw: raw, message: raw, level: level);
}

Color logLevelColor(ColorScheme scheme, String? level) {
  return switch (level) {
    'E' => scheme.error,
    'W' => scheme.statusWarn,
    'D' => scheme.tertiary,
    _ => scheme.onSurface,
  };
}

class LogLineView extends StatelessWidget {
  const LogLineView({
    super.key,
    required this.line,
    this.wrap = true,
    this.style,
  });

  final ParsedLogLine line;
  final bool wrap;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final base = (style ?? theme.textTheme.bodySmall)?.copyWith(
      fontFamily: 'Consolas',
      fontSize: style?.fontSize ?? 12,
      height: 1.4,
    );
    final muted = base?.copyWith(
      color: scheme.onSurfaceVariant.withValues(alpha: 0.72),
      fontWeight: FontWeight.w400,
    );
    final levelColor = logLevelColor(scheme, line.level);
    final levelStyle = base?.copyWith(
      color: levelColor,
      fontWeight: FontWeight.w700,
    );
    final tagStyle = base?.copyWith(
      color: scheme.primary,
      fontWeight: FontWeight.w600,
    );
    final msgStyle = base?.copyWith(
      color: line.isError || line.isWarn ? levelColor : scheme.onSurface,
    );

    final spans = <InlineSpan>[
      if (line.time != null) ...[
        TextSpan(text: line.time, style: muted),
        TextSpan(text: '  ', style: base),
      ],
      if (line.level != null) ...[
        TextSpan(text: line.level, style: levelStyle),
        if (line.tag != null) TextSpan(text: '/${line.tag}  ', style: tagStyle),
        if (line.tag == null) TextSpan(text: '  ', style: base),
      ],
      TextSpan(text: line.message, style: msgStyle),
    ];

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 4, right: 8),
            child: Container(
              width: 3,
              height: 11,
              decoration: BoxDecoration(
                color: levelColor.withValues(
                  alpha: line.level == 'I' ? 0.35 : 1,
                ),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          Expanded(
            child: Text.rich(
              TextSpan(style: base, children: spans),
              softWrap: wrap,
              overflow: wrap ? TextOverflow.visible : TextOverflow.ellipsis,
              maxLines: wrap ? null : 1,
            ),
          ),
        ],
      ),
    );
  }
}
