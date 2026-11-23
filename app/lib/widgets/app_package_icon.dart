import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:vpn_mastery/platform/libbox_bridge.dart';

/// Loads a launcher icon once per package and caches it for the session.
class AppPackageIcon extends StatefulWidget {
  const AppPackageIcon({
    super.key,
    required this.packageName,
    this.size = 40,
  });

  final String packageName;
  final double size;

  static final _cache = <String, Uint8List?>{};
  static final _inflight = <String, Future<Uint8List?>>{};
  static final _bridge = LibboxBridge();

  /// Bounded: a long browse through the installed-app picker used to keep every
  /// icon alive for the rest of the session.
  static void _remember(String packageName, Uint8List? bytes) {
    if (_cache.length >= 240) _cache.clear();
    _cache[packageName] = bytes;
  }

  static Future<Uint8List?> _bytesFor(String packageName) {
    if (_cache.containsKey(packageName)) {
      return Future<Uint8List?>.value(_cache[packageName]);
    }
    return _inflight.putIfAbsent(packageName, () async {
      try {
        final bytes = await _bridge.getAppIcon(packageName);
        _remember(packageName, bytes);
        return bytes;
      } catch (_) {
        _remember(packageName, null);
        return null;
      } finally {
        _inflight.remove(packageName);
      }
    });
  }

  @override
  State<AppPackageIcon> createState() => _AppPackageIconState();
}

class _AppPackageIconState extends State<AppPackageIcon> {
  Uint8List? _bytes;
  var _tried = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant AppPackageIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.packageName != widget.packageName) {
      _tried = false;
      _bytes = null;
      _load();
    }
  }

  Future<void> _load() async {
    final pkg = widget.packageName;
    if (pkg.isEmpty) return;
    final cached = AppPackageIcon._cache[pkg];
    if (cached != null) {
      setState(() {
        _bytes = cached;
        _tried = true;
      });
      return;
    }
    final bytes = await AppPackageIcon._bytesFor(pkg);
    if (!mounted || widget.packageName != pkg) return;
    setState(() {
      _bytes = bytes;
      _tried = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final size = widget.size;
    final bytes = _bytes;
    if (bytes != null && bytes.isNotEmpty) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: Image.memory(
          bytes,
          width: size,
          height: size,
          fit: BoxFit.cover,
          gaplessPlayback: true,
          filterQuality: FilterQuality.low,
          errorBuilder: (_, _, _) => _fallback(size),
        ),
      );
    }
    if (!_tried) {
      return SizedBox(
        width: size,
        height: size,
        child: const Padding(
          padding: EdgeInsets.all(10),
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      );
    }
    return _fallback(size);
  }

  Widget _fallback(double size) {
    return SizedBox(
      width: size,
      height: size,
      child: Icon(Icons.apps_rounded, size: size * 0.7),
    );
  }
}
