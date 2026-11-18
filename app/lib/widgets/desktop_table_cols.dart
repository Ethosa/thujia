/// Resizable desktop server-table columns.
const kDesktopColHandle = 10.0;
const kDesktopColPad = 0.0;

const kDesktopColMin = <String, double>{
  'index': 40,
  'name': 128,
  'type': 110,
  'address': 88,
  'port': 56,
  'ping': 64,
  'speed': 64,
};

const kDesktopColDefault = <String, double>{
  'index': 48,
  'name': 200,
  'type': 136,
  'address': 200,
  'port': 72,
  'ping': 88,
  'speed': 80,
};

List<String> desktopColIds({required bool simple, required bool showSpeed}) {
  return [
    'index',
    'name',
    if (!simple) 'type',
    if (!simple) 'address',
    if (!simple) 'port',
    'ping',
    if (showSpeed) 'speed',
  ];
}

double desktopColsAvailable(double tableWidth, int colCount) {
  if (colCount <= 0) return 0;
  final handles = (colCount - 1) * kDesktopColHandle;
  return (tableWidth - kDesktopColPad - handles).clamp(
    160.0,
    20000.0,
  );
}

Map<String, double> desktopColsInit(
  List<String> ids,
  Map<String, int> saved,
  double available,
) {
  final w = <String, double>{
    for (final id in ids)
      id: (saved[id]?.toDouble() ?? kDesktopColDefault[id] ?? 100).clamp(
        kDesktopColMin[id] ?? 64,
        4000,
      ),
  };
  return desktopColsFit(ids, w, available);
}

Map<String, double> desktopColsFit(
  List<String> ids,
  Map<String, double> widths,
  double available,
) {
  if (ids.isEmpty || available <= 0) return Map<String, double>.from(widths);
  var sum = 0.0;
  for (final id in ids) {
    sum += widths[id] ?? kDesktopColDefault[id] ?? 100;
  }
  if (sum <= 0) return Map<String, double>.from(widths);
  final scale = available / sum;
  final out = <String, double>{
    for (final id in ids)
      id: ((widths[id] ?? 0) * scale).clamp(
        kDesktopColMin[id] ?? 64,
        available,
      ),
  };
  var used = 0.0;
  for (var i = 0; i < ids.length - 1; i++) {
    used += out[ids[i]]!;
  }
  final last = ids.last;
  out[last] = (available - used).clamp(kDesktopColMin[last] ?? 64, available);
  return out;
}

/// Refit in place. Copies current widths first so a `clear()` cannot
/// fall back to [kDesktopColDefault] during a window resize.
void desktopColsApplyFit(
  Map<String, double> widths,
  List<String> ids,
  double available,
) {
  final next = desktopColsFit(ids, Map<String, double>.from(widths), available);
  widths
    ..clear()
    ..addAll(next);
}

/// Grow [left] by [dx], taking space from [right]. Sum stays the same.
void desktopColsResize(
  Map<String, double> widths,
  String left,
  String right,
  double dx,
) {
  final minL = kDesktopColMin[left] ?? 64;
  final minR = kDesktopColMin[right] ?? 64;
  final l = widths[left] ?? minL;
  final r = widths[right] ?? minR;
  final nextL = (l + dx).clamp(minL, l + r - minR);
  widths[left] = nextL.toDouble();
  widths[right] = l + r - nextL;
}
