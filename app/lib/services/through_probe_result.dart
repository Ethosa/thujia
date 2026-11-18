/// Latency (+ optional download) measured through a node outbound.
class ThroughProbeResult {
  const ThroughProbeResult({this.latencyMs, this.mbps});

  final int? latencyMs;
  final double? mbps;

  bool get alive => latencyMs != null;
}
