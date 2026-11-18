import 'package:flutter/material.dart';
import 'package:vpn_mastery/l10n/app_strings.dart';

class ExpandableErrorText extends StatefulWidget {
  const ExpandableErrorText({
    super.key,
    required this.text,
    required this.t,
    this.color,
  });

  final String text;
  final AppStrings t;
  final Color? color;

  @override
  State<ExpandableErrorText> createState() => _ExpandableErrorTextState();
}

class _ExpandableErrorTextState extends State<ExpandableErrorText> {
  var _expanded = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = widget.color ?? theme.colorScheme.error;
    final long = widget.text.length > 90 || widget.text.contains('\n');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          widget.text,
          maxLines: _expanded ? 12 : 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: color, fontSize: 12, height: 1.35),
        ),
        if (long)
          TextButton(
            onPressed: () => setState(() => _expanded = !_expanded),
            style: TextButton.styleFrom(
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: 0),
              minimumSize: const Size(0, 28),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: Text(
              _expanded ? widget.t.errorShowLess : widget.t.errorShowMore,
            ),
          ),
      ],
    );
  }
}
