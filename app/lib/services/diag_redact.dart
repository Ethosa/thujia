/// Redact sensitive parts of a URI before writing it to diag logs.
///
/// Credentials in share links sit in the *userinfo*, not only in the query:
/// `vless://<uuid>@host:443?...#name`, `hysteria2://<password>@host`,
/// `ss://<base64>@host`. Both places are blanked.
String redactUriForLog(String uri) {
  const secretKey = r'secret|password|passwd|token|uuid|key|auth|user|username|obfs|psk|short_id|private_key';
  var out = uri.replaceAllMapped(
    RegExp(r'^([a-zA-Z0-9+.-]+://)[^/@?#]*@'),
    (m) => '${m.group(1)}***@',
  );
  try {
    final parsed = Uri.parse(out);
    if (parsed.queryParameters.isEmpty) return out;
    final q = Map<String, String>.from(parsed.queryParameters);
    for (final key in q.keys.toList()) {
      if (RegExp(secretKey, caseSensitive: false).hasMatch(key)) {
        q[key] = '***';
      }
    }
    if (parsed.userInfo.isNotEmpty) {
      // `Uri.replace` cannot drop userinfo, so rebuild the string form.
      out = parsed.replace(queryParameters: q).toString().replaceAllMapped(
        RegExp(r'^([a-zA-Z0-9+.-]+://)[^/@?#]*@'),
        (m) => '${m.group(1)}***@',
      );
      return out;
    }
    return parsed.replace(queryParameters: q).toString();
  } catch (_) {
    return out.replaceAll(
      RegExp('([?&]($secretKey)=)[^&]*', caseSensitive: false),
      r'$1***',
    );
  }
}
