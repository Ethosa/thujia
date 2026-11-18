/// Compact byte / rate labels for the live TUN counter.
class TrafficFormat {
  TrafficFormat._();

  static String bytes(int n) {
    if (n < 0) n = 0;
    if (n < 1000) return '${n}B';
    if (n < 1000 * 1000) return '${(n / 1000).toStringAsFixed(n < 10 * 1000 ? 1 : 0)}KB';
    if (n < 1000 * 1000 * 1000) {
      return '${(n / (1000 * 1000)).toStringAsFixed(n < 10 * 1000 * 1000 ? 1 : 0)}MB';
    }
    return '${(n / (1000 * 1000 * 1000)).toStringAsFixed(1)}GB';
  }

  static String bytesPerSec(int bps) => '${bytes(bps)}/s';

  static String? sessionTotal({int? rxTotal, int? txTotal}) {
    final total = (rxTotal ?? 0) + (txTotal ?? 0);
    if (total <= 0) return null;
    return bytes(total);
  }

  static String line({
    required int rxBps,
    required int txBps,
    int? rxTotal,
    int? txTotal,
  }) {
    final rates = '↓${bytesPerSec(rxBps)}  ↑${bytesPerSec(txBps)}';
    if (rxTotal == null && txTotal == null) return rates;
    final total = (rxTotal ?? 0) + (txTotal ?? 0);
    if (total <= 0) return rates;
    return '$rates  ·  ${bytes(total)}';
  }

  static String clock(Duration d) {
    final h = d.inHours;
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    if (h > 0) return '$h:$m:$s';
    return '$m:$s';
  }
}
