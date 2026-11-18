import 'package:vpn_mastery/platform/vpn_types.dart';

/// Parse OS TUN counters. The shipped Windows sing-box has no Clash API.
class TunTrafficParse {
  TunTrafficParse._();

  static const tunMtuValues = {1280, 1400, 1420, 1450};

  static bool tunMtuHint(int mtu) => tunMtuValues.contains(mtu);

  static bool isTunName(String name) {
    final n = name.trim().toLowerCase();
    if (n.contains('sing-box') || n.contains('wintun') || n.contains('thujia')) {
      return true;
    }
    if (n == 'wgtunnel' || n.startsWith('wgtunnel')) return true;
    if (RegExp(r'^vpn\d*$').hasMatch(n)) return true;
    return RegExp(r'^tun\d*$').hasMatch(n);
  }

  static TrafficSnapshot fromProcNetDev(String text) {
    var rx = 0;
    var tx = 0;
    for (final raw in text.split('\n')) {
      final line = raw.trim();
      final colon = line.indexOf(':');
      if (colon <= 0) continue;
      final name = line.substring(0, colon).trim();
      if (!isTunName(name)) continue;
      final cols = line.substring(colon + 1).trim().split(RegExp(r'\s+'));
      if (cols.length < 10) continue;
      rx += int.tryParse(cols[0]) ?? 0;
      tx += int.tryParse(cols[8]) ?? 0;
    }
    return TrafficSnapshot(rxBytes: rx, txBytes: tx);
  }

  /// `netsh interface ipv4 show subinterfaces`
  static TrafficSnapshot fromNetshSubinterfaces(String text) {
    var rx = 0;
    var tx = 0;
    for (final raw in text.split('\n')) {
      final line = raw.trim();
      if (line.isEmpty || line.startsWith('-') || line.startsWith('MTU')) {
        continue;
      }
      final parts = line.split(RegExp(r'\s+'));
      if (parts.length < 5) continue;
      final mtu = int.tryParse(parts[0]);
      final bytesIn = int.tryParse(parts[2]);
      final bytesOut = int.tryParse(parts[3]);
      if (mtu == null || bytesIn == null || bytesOut == null) continue;
      final name = parts.sublist(4).join(' ');
      if (!isTunName(name) && !tunMtuHint(mtu)) continue;
      rx += bytesIn;
      tx += bytesOut;
    }
    return TrafficSnapshot(rxBytes: rx, txBytes: tx);
  }
}
