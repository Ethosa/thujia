import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:vpn_mastery/platform/vpn_types.dart';
import 'package:vpn_mastery/utils/tun_traffic_parse.dart';

/// Offsets into 64-bit `MIB_IF_ROW2` (Windows 10+ x64 / Go `golang.org/x/sys`).
const kMibIfRow2Size = 1352;
const kMibIfTable2Header = 8;
const kMibIfRow2Alias = 28;
const kMibIfRow2AliasChars = 257;
const kMibIfRow2Mtu = 1124;
const kMibIfRow2InOctets = 1208;
const kMibIfRow2OutOctets = 1280;
const kMibIfRow2Index = 8;

const _noError = 0;

/// TUN byte counters via `iphlpapi` — no `netsh` spawn.
class WindowsTunTraffic {
  WindowsTunTraffic();

  int? _cachedIndex;
  DynamicLibrary? _dll;

  DynamicLibrary? _iphlpapi() {
    if (!Platform.isWindows) return null;
    try {
      return _dll ??= DynamicLibrary.open('iphlpapi.dll');
    } catch (_) {
      return null;
    }
  }

  void reset() => _cachedIndex = null;

  /// `null` if iphlpapi is missing or [GetIfTable2] failed — caller may use netsh.
  TrafficSnapshot? snapshot() {
    final dll = _iphlpapi();
    if (dll == null) return null;
    final idx = _cachedIndex;
    if (idx != null) {
      final row = _entry2(dll, idx);
      if (row != null) return row;
      _cachedIndex = null;
    }
    return _scanTable(dll);
  }

  TrafficSnapshot? _scanTable(DynamicLibrary dll) {
    late final int Function(Pointer<Pointer<Uint8>>) getIfTable2;
    late final void Function(Pointer<Void>) freeMibTable;
    try {
      getIfTable2 = dll.lookupFunction<
          Uint32 Function(Pointer<Pointer<Uint8>>),
          int Function(Pointer<Pointer<Uint8>>)>('GetIfTable2');
      freeMibTable = dll.lookupFunction<
          Void Function(Pointer<Void>),
          void Function(Pointer<Void>)>('FreeMibTable');
    } catch (_) {
      return null;
    }

    final out = calloc<Pointer<Uint8>>();
    try {
      final err = getIfTable2(out);
      if (err != _noError || out.value == nullptr) {
        return null;
      }
      final table = out.value;
      try {
        final parsed = parseMibIfTable2(table);
        if (parsed.index != null) _cachedIndex = parsed.index;
        return parsed.snapshot;
      } finally {
        freeMibTable(table.cast());
      }
    } finally {
      calloc.free(out);
    }
  }

  TrafficSnapshot? _entry2(DynamicLibrary dll, int index) {
    late final int Function(Pointer<Uint8>) getIfEntry2;
    try {
      getIfEntry2 = dll.lookupFunction<
          Uint32 Function(Pointer<Uint8>),
          int Function(Pointer<Uint8>)>('GetIfEntry2');
    } catch (_) {
      return null;
    }
    final row = calloc<Uint8>(kMibIfRow2Size);
    try {
      row.asTypedList(kMibIfRow2Size).fillRange(0, kMibIfRow2Size, 0);
      (row + kMibIfRow2Index).cast<Uint32>().value = index;
      final err = getIfEntry2(row);
      if (err != _noError) return null;
      final inOct = _u64(row, kMibIfRow2InOctets);
      final outOct = _u64(row, kMibIfRow2OutOctets);
      return TrafficSnapshot(rxBytes: inOct, txBytes: outOct);
    } finally {
      calloc.free(row);
    }
  }
}

class MibIfTableParse {
  const MibIfTableParse({
    required this.snapshot,
    this.index,
  });

  final TrafficSnapshot snapshot;
  final int? index;
}

/// Walk a `MIB_IF_TABLE2*` (or a copied buffer) and sum matching TUN rows.
MibIfTableParse parseMibIfTable2(Pointer<Uint8> table) {
  final n = table.cast<Uint32>().value;
  var rx = 0;
  var tx = 0;
  int? index;
  if (n <= 0 || n > 512) {
    return const MibIfTableParse(snapshot: TrafficSnapshot());
  }
  for (var i = 0; i < n; i++) {
    final row = table + (kMibIfTable2Header + i * kMibIfRow2Size);
    final name = _alias(row);
    final mtu = (row + kMibIfRow2Mtu).cast<Uint32>().value;
    final match = TunTrafficParse.isTunName(name) ||
        TunTrafficParse.tunMtuHint(mtu);
    if (!match) continue;
    rx += _u64(row, kMibIfRow2InOctets);
    tx += _u64(row, kMibIfRow2OutOctets);
    index ??= (row + kMibIfRow2Index).cast<Uint32>().value;
  }
  return MibIfTableParse(
    snapshot: TrafficSnapshot(rxBytes: rx, txBytes: tx),
    index: index,
  );
}

/// Same as [parseMibIfTable2] for unit tests (no live DLL).
MibIfTableParse parseMibIfTable2Bytes(Uint8List bytes) {
  if (bytes.length < kMibIfTable2Header + kMibIfRow2Size) {
    return const MibIfTableParse(snapshot: TrafficSnapshot());
  }
  final alloc = calloc<Uint8>(bytes.length);
  try {
    alloc.asTypedList(bytes.length).setAll(0, bytes);
    return parseMibIfTable2(alloc);
  } finally {
    calloc.free(alloc);
  }
}

int _u64(Pointer<Uint8> row, int offset) {
  return (row + offset).cast<Uint64>().value;
}

String _alias(Pointer<Uint8> row) {
  final p = (row + kMibIfRow2Alias).cast<Uint16>();
  final units = <int>[];
  for (var i = 0; i < kMibIfRow2AliasChars; i++) {
    final c = p[i];
    if (c == 0) break;
    units.add(c);
  }
  return String.fromCharCodes(units);
}
