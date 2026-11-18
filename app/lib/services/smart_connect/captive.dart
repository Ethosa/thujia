/// Captive-portal classification from a raw HTTP probe (no sockets).
enum CaptiveVerdict { open, captive, unknown }

CaptiveVerdict interpretCaptiveResponse({
  required int status,
  required String body,
  required String url,
}) {
  final lower = body.toLowerCase();
  final path = url.toLowerCase();
  if (status == 204) return CaptiveVerdict.open;
  if (status == 200 && body.trim().isEmpty) return CaptiveVerdict.open;
  if (path.contains('hotspot-detect') && lower.contains('success')) {
    return CaptiveVerdict.open;
  }
  if (status == 200 ||
      status == 301 ||
      status == 302 ||
      status == 303 ||
      status == 307 ||
      status == 308) {
    if (_looksLikeCaptiveHtml(lower)) return CaptiveVerdict.captive;
  }
  if (status >= 200 && status < 400) return CaptiveVerdict.open;
  return CaptiveVerdict.unknown;
}

bool isCaptiveHtml(int status, String body) {
  return interpretCaptiveResponse(status: status, body: body, url: '') ==
      CaptiveVerdict.captive;
}

bool _looksLikeCaptiveHtml(String lower) {
  if (lower.contains('<html') ||
      lower.contains('<form') ||
      lower.contains('hotspot') ||
      lower.contains('captive') ||
      lower.contains('login') ||
      lower.contains('wifilogin') ||
      lower.contains('network authentication')) {
    return true;
  }
  return false;
}
