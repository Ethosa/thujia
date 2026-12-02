import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Blocks screenshots and screen recording while a sensitive sheet/page is
/// visible (Android FLAG_SECURE). Nested instances are reference-counted by
/// the native side, so a dialog above diagnostics does not clear the flag
/// when it closes.
class SecureScreen extends StatefulWidget {
  const SecureScreen({super.key, required this.child});

  final Widget child;

  @override
  State<SecureScreen> createState() => _SecureScreenState();
}

class _SecureScreenState extends State<SecureScreen> {
  static const _methods = MethodChannel('com.vpnmastery.vpn_mastery/vpn');

  @override
  void initState() {
    super.initState();
    if (Platform.isAndroid) _set(true);
  }

  @override
  void dispose() {
    if (Platform.isAndroid) _set(false);
    super.dispose();
  }

  void _set(bool secure) {
    _methods
        .invokeMethod<void>('setSecureScreen', {'secure': secure})
        .catchError((_) {});
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
