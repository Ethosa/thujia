/// Recoverable native `error:` payloads — keep trying while the user wants a tunnel.
bool isRecoverableTunnelError(String message) {
  final m = message.trim().toLowerCase();
  if (m.isEmpty) return true;
  const fatal = [
    'missing config',
    'vpn not prepared',
    'not bundled',
    'permission denied',
    'engine missing',
    'desktopenginemissing',
    '.so missing',
    'missing in',
  ];
  for (final key in fatal) {
    if (m.contains(key)) return false;
  }
  return true;
}

/// Delay before reconnect attempt [attemptsSoFar] (0 = first drop).
/// 1s, then 8s / 16s / 32s cap.
Duration reconnectBackoff(int attemptsSoFar) {
  if (attemptsSoFar <= 0) return const Duration(seconds: 1);
  final shift = (attemptsSoFar - 1).clamp(0, 2);
  return Duration(seconds: 8 << shift);
}
