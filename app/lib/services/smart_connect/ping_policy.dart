import 'dart:math';

/// A ping is useful for selection only while it describes the current path.
const smartPingMaxAge = Duration(seconds: 45);
const displayedPingMaxAge = Duration(minutes: 5);

bool pingIsFresh(DateTime? measuredAt, DateTime now, Duration maxAge) =>
    measuredAt != null &&
    !measuredAt.isAfter(now) &&
    now.difference(measuredAt) <= maxAge;

int? medianPing(Iterable<int> samples) {
  final values = samples.where((value) => value > 0).toList()..sort();
  if (values.length < 3) return null;
  final middle = values.length ~/ 2;
  return values.length.isOdd
      ? values[middle]
      : ((values[middle - 1] + values[middle]) / 2).round();
}

bool shouldSwitchToBetterServer({
  required Iterable<int> currentSamples,
  required Iterable<int> alternativeSamples,
  required Duration sinceLastSwitch,
  required int bytesPerSecond,
}) {
  if (sinceLastSwitch < const Duration(minutes: 10) ||
      bytesPerSecond >= 256 * 1024) {
    return false;
  }
  final current = medianPing(currentSamples);
  final alternative = medianPing(alternativeSamples);
  return current != null &&
      alternative != null &&
      alternative <= max(1, (current * 0.70).floor());
}
