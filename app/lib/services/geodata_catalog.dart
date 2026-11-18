import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

/// One installed geo routing file on disk.
class GeodataFileInfo {
  const GeodataFileInfo({
    required this.name,
    required this.bytes,
    this.sha256,
    this.fromImport = false,
  });

  final String name;
  final int bytes;
  final String? sha256;
  final bool fromImport;
}

/// Snapshot of geo files available for Xray / sing-box routing.
class GeodataInstallInfo {
  const GeodataInstallInfo({
    required this.dir,
    required this.files,
    this.lastImportAt,
  });

  final String dir;
  final List<GeodataFileInfo> files;
  final DateTime? lastImportAt;

  bool get hasXrayDat =>
      files.any((f) => f.name == 'geoip.dat' && f.bytes > 0) &&
      files.any((f) => f.name == 'geosite.dat' && f.bytes > 0);

  bool get hasSingboxSrs =>
      files.any((f) => f.name == 'geoip-ru.srs' && f.bytes > 0) ||
      files.any(
        (f) => f.name == 'geosite-ru-available-only-inside.srs' && f.bytes > 0,
      );

  /// Files the current core actually needs — not "any file > 0".
  bool readyFor({String? coreId, String geoId = ''}) {
    final xray = coreId == 'xray';
    final singboxRu = (coreId == null || coreId == 'singbox') && geoId == 'russia';
    if (xray) return hasXrayDat;
    if (singboxRu) return hasSingboxSrs || hasXrayDat;
    if (geoId == 'iran' || geoId == 'china') return hasXrayDat;
    return hasXrayDat || hasSingboxSrs;
  }

  bool get isReady => hasXrayDat || hasSingboxSrs;
}

enum GeodataTarget {
  geoip('geoip.dat'),
  geosite('geosite.dat'),
  geoipRuSrs('geoip-ru.srs'),
  geositeRuInsideSrs('geosite-ru-available-only-inside.srs');

  const GeodataTarget(this.fileName);
  final String fileName;
}

/// Bundled / imported Russia geo files for Xray and sing-box.
class GeodataCatalog {
  GeodataCatalog._();

  static const assetDir = 'assets/geodata';

  /// Shipped in the APK / Flutter asset bundle (a few hundred KB).
  static const assetFiles = <String>[
    'manifest.json',
    'geoip-ru.srs',
    'geosite-ru-available-only-inside.srs',
  ];

  /// On-disk set: asset `.srs` plus optional Xray `.dat` (desktop sidecar
  /// or a later download). Never pack the `.dat` files into the Android APK.
  static const bundledFiles = <String>[
    'geoip.dat',
    'geosite.dat',
    'geoip-ru.srs',
    'geosite-ru-available-only-inside.srs',
  ];

  static const xrayDatFiles = <String>['geoip.dat', 'geosite.dat'];

  /// Reject garbage downloads and accidental HTML error pages.
  static const minDatBytes = 4096;
  static const maxDatBytes = 120 * 1024 * 1024;

  static String? _dir;
  static bool _ready = false;
  static bool _xrayDatReady = false;
  static bool _srsReady = false;
  static bool _installTried = false;
  static DateTime? _lastImportAt;
  static final Set<String> _importedNames = {};

  /// Test-only extra dirs to copy `geoip.dat` / `geosite.dat` from.
  @visibleForTesting
  static List<String> sidecarDirsOverride = const [];

  static String? get datDir => _dir;
  static bool get isAvailable => _ready;
  /// `geoip.dat` + `geosite.dat` on disk — required for Xray `geosite:` tags.
  static bool get xrayDatReady => _xrayDatReady;
  /// sing-box `.srs` rule-sets (Russia). Not enough for Xray.
  static bool get srsReady => _srsReady;
  static DateTime? get lastImportAt => _lastImportAt;

  static Future<void> ensureInstalled({String? baseDir, bool force = false}) async {
    if (!force && _installTried && _ready) return;
    final root = baseDir ?? await _defaultBaseDir();
    if (root == null) {
      _installTried = false;
      return;
    }
    _installTried = true;
    final target = Directory(_join(root, 'geodata'));
    if (!target.existsSync()) {
      await target.create(recursive: true);
    }
    var copied = 0;
    for (final name in bundledFiles) {
      final out = File(_join(target.path, name));
      if (!force && out.existsSync() && out.lengthSync() > 0) {
        copied++;
        continue;
      }
      if (await _copyFromAssetOrSidecar(name, out)) {
        copied++;
      }
    }
    _dir = target.path;
    _recomputeReady(copiedFiles: copied);
  }

  static Future<bool> _copyFromAssetOrSidecar(String name, File out) async {
    try {
      final data = await rootBundle.load('$assetDir/$name');
      await out.writeAsBytes(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
        flush: true,
      );
      return true;
    } catch (_) {}
    for (final dir in _sidecarSearchDirs()) {
      final src = File(_join(dir, name));
      if (!src.existsSync() || src.lengthSync() <= 0) continue;
      try {
        await src.copy(out.path);
        return true;
      } catch (_) {}
    }
    return false;
  }

  static List<String> _sidecarSearchDirs() {
    if (sidecarDirsOverride.isNotEmpty) return List<String>.from(sidecarDirsOverride);
    if (kIsWeb) return const [];
    final out = <String>[];
    void add(String path) {
      if (path.isEmpty || out.contains(path)) return;
      out.add(path);
    }

    try {
      if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
        add(_join(File(Platform.resolvedExecutable).parent.path, 'geodata'));
        // `flutter run` from app/ — skip in `flutter test` so we do not copy
        // ~90 MB geoip/geosite into every temp catalog.
        if (!Platform.environment.containsKey('FLUTTER_TEST')) {
          add(_join(_join(Directory.current.path, 'assets'), 'geodata'));
        }
      }
    } catch (_) {}
    return out;
  }

  static GeodataInstallInfo? installInfo() {
    final dir = _dir;
    if (dir == null || dir.isEmpty) return null;
    final files = <GeodataFileInfo>[];
    for (final name in bundledFiles) {
      final f = File(_join(dir, name));
      if (!f.existsSync()) continue;
      final len = f.lengthSync();
      if (len <= 0) continue;
      files.add(
        GeodataFileInfo(
          name: name,
          bytes: len,
          fromImport: _importedNames.contains(name),
        ),
      );
    }
    return GeodataInstallInfo(
      dir: dir,
      files: files,
      lastImportAt: _lastImportAt,
    );
  }

  /// Copy a local `.dat` / `.srs` picked by the user.
  static Future<GeodataTarget> importFromPath(String path, {String? hint}) async {
    final file = File(path);
    if (!file.existsSync()) {
      throw GeodataImportException('file not found');
    }
    final len = await file.length();
    _validateSize(len, hint ?? file.uri.pathSegments.last);
    final kind = resolveTarget(hint ?? path, len: len);
    final dir = await _ensureDir();
    final dest = File(_join(dir, kind.fileName));
    await file.copy(dest.path);
    return _finishImport(kind, dest);
  }

  /// Import raw bytes (file picker withData fallback).
  static Future<GeodataTarget> importBytes(
    String hint,
    List<int> bytes,
  ) async {
    _validateSize(bytes.length, hint);
    final kind = resolveTarget(hint, len: bytes.length);
    final dir = await _ensureDir();
    final dest = File(_join(dir, kind.fileName));
    await dest.writeAsBytes(bytes, flush: true);
    return _finishImport(kind, dest);
  }

  /// Download geoip.dat / geosite.dat (or .srs) from HTTPS URL.
  ///
  /// Prefer updating geodata on Wi‑Fi before connect — large files fail under
  /// strict mobile DPI or captive portals.
  static Future<GeodataTarget> importFromUrl(String urlText) async {
    final uri = _parseUrl(urlText);
    final client = http.Client();
    IOSink? sink;
    File? part;
    try {
      final req = http.Request('GET', uri);
      final resp = await client.send(req).timeout(const Duration(minutes: 10));
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        throw GeodataImportException('HTTP ${resp.statusCode}');
      }
      final hinted = resp.contentLength;
      if (hinted != null && hinted > 0) _validateSize(hinted, uri.path);
      final dir = await _ensureDir();
      part = File(_join(dir, 'download.part'));
      if (part.existsSync()) await part.delete();
      sink = part.openWrite();
      var written = 0;
      await for (final chunk in resp.stream) {
        written += chunk.length;
        if (written > maxDatBytes) {
          throw GeodataImportException('file too large');
        }
        sink.add(chunk);
      }
      await sink.flush();
      await sink.close();
      sink = null;
      if (written == 0) {
        throw GeodataImportException('empty response');
      }
      _validateSize(written, uri.path);
      final kind = resolveTarget(uri.path, len: written);
      final dest = File(_join(dir, kind.fileName));
      if (dest.existsSync()) await dest.delete();
      await part.rename(dest.path);
      part = null;
      return _finishImport(kind, dest);
    } catch (e) {
      if (sink != null) {
        try {
          await sink.close();
        } catch (_) {}
      }
      if (part != null && part.existsSync()) {
        try {
          await part.delete();
        } catch (_) {}
      }
      rethrow;
    } finally {
      client.close();
    }
  }

  /// Fetch `geoip.dat` + `geosite.dat` from [manifest.json] URLs if missing.
  static Future<List<GeodataTarget>> installMissingXrayDat() async {
    await ensureInstalled();
    final manifest = await readManifest();
    final files = manifest?['files'];
    if (files is! Map) {
      throw GeodataImportException('manifest missing');
    }
    final done = <GeodataTarget>[];
    for (final name in xrayDatFiles) {
      if (hasFile(name)) continue;
      final entry = files[name];
      if (entry is! Map) {
        throw GeodataImportException('manifest: $name');
      }
      final url = '${entry['url'] ?? ''}'.trim();
      if (url.isEmpty) {
        throw GeodataImportException('manifest URL: $name');
      }
      done.add(await importFromUrl(url));
    }
    return done;
  }

  static GeodataTarget resolveTarget(String hint, {required int len}) {
    final name = hint.split(RegExp(r'[/\\]')).last.toLowerCase();
    GeodataTarget? kind;
    if (name.endsWith('.srs')) {
      if (name.contains('geosite')) {
        kind = GeodataTarget.geositeRuInsideSrs;
      } else if (name.contains('geoip')) {
        kind = GeodataTarget.geoipRuSrs;
      }
    } else {
      if (name.contains('geosite')) kind = GeodataTarget.geosite;
      if (name.contains('geoip')) kind = GeodataTarget.geoip;
    }
    kind ??= len > 32 * 1024 * 1024
        ? GeodataTarget.geosite
        : GeodataTarget.geoip;
    return kind;
  }

  static Uri _parseUrl(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) throw GeodataImportException('empty URL');
    final uri = Uri.tryParse(trimmed);
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
      throw GeodataImportException('invalid URL');
    }
    if (uri.scheme != 'https') {
      throw GeodataImportException('HTTPS required');
    }
    return uri;
  }

  static void _validateSize(int len, String hint) {
    final lower = hint.toLowerCase();
    final min = lower.endsWith('.srs') ? 64 : minDatBytes;
    if (len < min) throw GeodataImportException('file too small');
    if (len > maxDatBytes) throw GeodataImportException('file too large');
  }

  static Future<String> _ensureDir() async {
    await ensureInstalled(force: true);
    final dir = _dir;
    if (dir == null || dir.isEmpty) {
      throw GeodataImportException('storage unavailable');
    }
    return dir;
  }

  static Future<GeodataTarget> _finishImport(
    GeodataTarget kind,
    File dest,
  ) async {
    _importedNames.add(kind.fileName);
    _lastImportAt = DateTime.now();
    _recomputeReady();
    return kind;
  }

  static void _recomputeReady({int copiedFiles = 0}) {
    final dir = _dir;
    if (dir == null) {
      _ready = false;
      _xrayDatReady = false;
      _srsReady = false;
      return;
    }
    bool present(String name) {
      final f = File(_join(dir, name));
      return f.existsSync() && f.lengthSync() > 0;
    }

    _xrayDatReady = present('geosite.dat') && present('geoip.dat');
    _srsReady = present('geosite-ru-available-only-inside.srs') ||
        present('geoip-ru.srs');
    _ready = _xrayDatReady || _srsReady;
  }

  static Future<String?> _defaultBaseDir() async {
    if (kIsWeb) return null;
    try {
      if (Platform.isAndroid || Platform.isIOS) {
        return (await getApplicationSupportDirectory()).path;
      }
      if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
        return (await getApplicationSupportDirectory()).path;
      }
    } catch (_) {}
    if (Platform.environment.containsKey('THUJIA_GEODATA_DIR')) {
      return Platform.environment['THUJIA_GEODATA_DIR'];
    }
    return null;
  }

  static Future<Map<String, dynamic>?> readManifest() async {
    try {
      final raw = await rootBundle.loadString('$assetDir/manifest.json');
      return jsonDecode(raw) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  @visibleForTesting
  static void resetForTest({
    String? dir,
    bool ready = false,
    bool? xrayDatReady,
    bool? srsReady,
  }) {
    _dir = dir;
    _xrayDatReady = xrayDatReady ?? ready;
    _srsReady = srsReady ?? ready;
    _ready = _xrayDatReady || _srsReady;
    _installTried = false;
    _lastImportAt = null;
    _importedNames.clear();
    sidecarDirsOverride = const [];
  }

  static String pathFor(String fileName) {
    if (!bundledFiles.contains(fileName)) {
      throw ArgumentError.value(fileName, 'fileName', 'unknown geodata file');
    }
    final base = _dir;
    if (base == null || base.isEmpty) return fileName;
    return _join(base, fileName);
  }

  static String _join(String a, String b) {
    if (a.endsWith('/') || a.endsWith('\\')) return '$a$b';
    if (Platform.isWindows) return '$a\\$b';
    return '$a/$b';
  }

  static bool hasFile(String fileName) {
    if (!bundledFiles.contains(fileName)) return false;
    final path = pathFor(fileName);
    final f = File(path);
    return f.existsSync() && f.lengthSync() > 0;
  }
}

class GeodataImportException implements Exception {
  GeodataImportException(this.message);
  final String message;
  @override
  String toString() => message;
}