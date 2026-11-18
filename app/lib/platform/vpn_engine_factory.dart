import 'package:flutter/foundation.dart';
import 'package:vpn_mastery/platform/android_vpn_engine.dart';
import 'package:vpn_mastery/platform/apple_vpn_engine.dart';
import 'package:vpn_mastery/platform/desktop_tun_engine.dart';
import 'package:vpn_mastery/platform/vpn_engine.dart';

VpnEngine createVpnEngine() {
  if (defaultTargetPlatform == TargetPlatform.windows ||
      defaultTargetPlatform == TargetPlatform.linux) {
    return DesktopTunEngine();
  }
  if (defaultTargetPlatform == TargetPlatform.iOS ||
      defaultTargetPlatform == TargetPlatform.macOS) {
    return AppleVpnEngine();
  }
  return AndroidVpnEngine();
}
