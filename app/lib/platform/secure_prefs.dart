import 'dart:io';

import 'package:flutter/services.dart';

/// Android Keystore-backed string storage for the subscription blob.
///
/// SharedPreferences is sandboxed, but the blob contains every node
/// password/UUID. This keeps it encrypted at rest. Desktop falls back to
/// normal prefs by returning null/false.
class SecurePrefs {
  const SecurePrefs._();

  static const _methods = MethodChannel('com.vpnmastery.vpn_mastery/vpn');

  static Future<String?> get(String key) async {
    if (!Platform.isAndroid) return null;
    try {
      return await _methods.invokeMethod<String>('getSecurePref', {'key': key});
    } catch (_) {
      return null;
    }
  }

  static Future<bool> set(String key, String? value) async {
    if (!Platform.isAndroid) return false;
    try {
      final ok = await _methods.invokeMethod<bool>('setSecurePref', {
        'key': key,
        'value': value,
      });
      return ok == true;
    } catch (_) {
      return false;
    }
  }
}
