/// Last [maxLines] non-empty-trimmed lines without joining a huge buffer first
/// when [lines] is already a list.
String joinLogTail(List<String> lines, {int maxLines = 300}) {
  if (lines.isEmpty || maxLines <= 0) return '';
  final start = lines.length > maxLines ? lines.length - maxLines : 0;
  return lines.sublist(start).join('\n');
}

/// Split [text] and keep the last [maxLines] rows.
String tailLogText(String text, {int maxLines = 300}) {
  if (text.isEmpty || maxLines <= 0) return '';
  final all = text.split('\n');
  return joinLogTail(all, maxLines: maxLines);
}
