/// Latency buckets for the dashboard chart.
/// Slow (≥300 ms) is kept separate from a missing reply so a through-ping
/// of 3 s does not look like “no data”.
enum PingBin { lt100, lt300, slow, none }

class PingHistogram {
  const PingHistogram({required this.counts, required this.total});

  final List<int> counts;
  final int total;

  int get maxCount {
    var m = 0;
    for (final n in counts) {
      if (n > m) m = n;
    }
    return m;
  }

  bool get isEmpty => total == 0;

  static const labelsEn = ['<100', '100–300', '>300', 'no reply'];
  static const labelsRu = ['<100', '100–300', '>300', 'нет ответа'];

  static PingHistogram fromPings(Iterable<int?> values) {
    final counts = List<int>.filled(PingBin.values.length, 0);
    var total = 0;
    for (final ms in values) {
      total++;
      counts[_bin(ms).index]++;
    }
    return PingHistogram(counts: counts, total: total);
  }

  static PingBin _bin(int? ms) {
    if (ms == null) return PingBin.none;
    if (ms < 100) return PingBin.lt100;
    if (ms < 300) return PingBin.lt300;
    return PingBin.slow;
  }
}
