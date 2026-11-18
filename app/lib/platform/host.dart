import 'package:flutter/foundation.dart';

/// Desktop Flutter targets. Uses [defaultTargetPlatform] so `flutter test`
/// (Android override) keeps the mobile core/UI paths.
bool get isDesktopHost =>
    defaultTargetPlatform == TargetPlatform.windows ||
    defaultTargetPlatform == TargetPlatform.linux ||
    defaultTargetPlatform == TargetPlatform.macOS;

bool get isWindowsHost => defaultTargetPlatform == TargetPlatform.windows;

bool get isLinuxHost => defaultTargetPlatform == TargetPlatform.linux;

/// Camera QR is a mobile plugin; desktop uses paste / URL import.
bool get supportsQrScan => !isDesktopHost;

/// Per-app split tunnel UI. Android = VpnService packages; Windows = process names.
bool get supportsAppBypass => true;

/// `exclude_package` / `include_package` on the TUN inbound (Android VpnService).
bool get usesVpnServicePackages =>
    defaultTargetPlatform == TargetPlatform.android;
