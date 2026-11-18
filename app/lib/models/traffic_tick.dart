/// One 1 Hz sample of TUN rates for the live chart.
class TrafficSample {
  const TrafficSample({
    required this.atMs,
    required this.rxBps,
    required this.txBps,
  });

  final int atMs;
  final int rxBps;
  final int txBps;
}

/// Snapshot published on [AppState.traffic] — does not trigger [AppState] rebuilds.
class TrafficTick {
  const TrafficTick({
    this.rxBps = 0,
    this.txBps = 0,
    this.rxTotal = 0,
    this.txTotal = 0,
    this.samples = const [],
  });

  final int rxBps;
  final int txBps;
  final int rxTotal;
  final int txTotal;
  final List<TrafficSample> samples;

  static const empty = TrafficTick();

  bool get isZero =>
      rxBps == 0 && txBps == 0 && rxTotal == 0 && txTotal == 0;

  TrafficTick copyWith({
    int? rxBps,
    int? txBps,
    int? rxTotal,
    int? txTotal,
    List<TrafficSample>? samples,
  }) {
    return TrafficTick(
      rxBps: rxBps ?? this.rxBps,
      txBps: txBps ?? this.txBps,
      rxTotal: rxTotal ?? this.rxTotal,
      txTotal: txTotal ?? this.txTotal,
      samples: samples ?? this.samples,
    );
  }
}

const kTrafficSampleCap = 600;

/// Keep the last [kTrafficSampleCap] points (≈10 min at 1 Hz).
List<TrafficSample> appendTrafficSample(
  List<TrafficSample> prev,
  TrafficSample next, {
  int cap = kTrafficSampleCap,
}) {
  if (cap <= 0) return const [];
  if (prev.isEmpty) return [next];
  if (prev.length < cap) return [...prev, next];
  return [...prev.sublist(prev.length - cap + 1), next];
}
