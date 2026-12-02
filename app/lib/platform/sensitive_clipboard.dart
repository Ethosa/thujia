import 'dart:io';

import 'package:flutter/services.dart';

/// Copies secrets without exposing them in Android's clipboard preview or
/// clipboard history (API 33+). Desktop and older Android use the normal
/// platform clipboard.
class SensitiveClipboard {
  const SensitiveClipboard._();

  static const _methods = MethodChannel('com.vpnmastery.vpn_mastery/vpn');

  static Future<void> setText(String text) async {
    if (text.isEmpty) return;
    if (Platform.isAndroid) {
      try {
        await _methods.invokeMethod<void>('copySensitive', {'text': text});
        return;
      } catch (_) {
        // Fall through to the regular clipboard.
      }
    }
    await Clipboard.setData(ClipboardData(text: text));
  }
}
