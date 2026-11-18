/// Redact sensitive query parameters before writing to diag logs.
String redactUriForLog(String uri) {
  try {
    final parsed = Uri.parse(uri);
    if (parsed.queryParameters.isEmpty) return uri;
    final q = Map<String, String>.from(parsed.queryParameters);
    for (final key in q.keys.toList()) {
      if (RegExp(r'secret|password|token|uuid|key', caseSensitive: false)
          .hasMatch(key)) {
        q[key] = '***';
      }
    }
    return parsed.replace(queryParameters: q).toString();
  } catch (_) {
    return uri.replaceAll(
      RegExp(r'([?&](secret|password|token|uuid|key)=)[^&]*', caseSensitive: false),
      r'$1***',
    );
  }
}
