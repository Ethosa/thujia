/// Last [maxLines] non-empty-trimmed lines without joining a huge buffer first
/// when [lines] is already a list.
String joinLogTail(Iterable<String> lines, {int maxLines = 300}) {
  if (maxLines <= 0) return '';
  final list = lines is List<String> ? lines : lines.toList(growable: false);
  if (list.isEmpty) return '';
  final start = list.length > maxLines ? list.length - maxLines : 0;
  return list.sublist(start).join('\n');
}

/// Split [text] and keep the last [maxLines] rows.
String tailLogText(String text, {int maxLines = 300}) {
  if (text.isEmpty || maxLines <= 0) return '';
  final all = text.split('\n');
  return joinLogTail(all, maxLines: maxLines);
}
