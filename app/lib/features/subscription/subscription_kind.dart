/// Detect subscription URL flavor before parsing the HTTP body.
class SubscriptionKind {
  const SubscriptionKind._();

  /// Panel paths like `/awg/user` or `?format=vpn` for AmneziaWG configs.
  static bool isAwgUrl(String? url) {
    if (url == null || url.isEmpty) return false;
    final uri = Uri.tryParse(url.trim());
    if (uri == null) return false;
    final path = uri.path.toLowerCase();
    if (path.contains('/awg')) return true;
    final fmt = uri.queryParameters['format']?.toLowerCase();
    return fmt == 'vpn' || fmt == 'awg' || fmt == 'amnezia';
  }
}
