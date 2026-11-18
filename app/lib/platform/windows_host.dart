import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:vpn_mastery/l10n/app_strings.dart';
import 'package:vpn_mastery/platform/host.dart';
import 'package:vpn_mastery/services/app_state.dart';

class WindowsHost {
  WindowsHost._();

  static const _methods = MethodChannel('com.vpnmastery.vpn_mastery/windows');
  static const _pending = EventChannel(
    'com.vpnmastery.vpn_mastery/windows_pending',
  );

  static final maximized = ValueNotifier<bool>(false);
  static var _windowHandlerArmed = false;

  static bool get _windows =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;

  static void attachWindowStateListener() {
    if (!_windows || _windowHandlerArmed) return;
    _windowHandlerArmed = true;
    _methods.setMethodCallHandler((call) async {
      if (call.method == 'onWindowState') {
        final args = call.arguments;
        if (args is Map) {
          maximized.value = args['maximized'] == true;
        }
      }
    });
    _methods
        .invokeMethod<bool>('isMaximized')
        .then((v) {
          if (v != null) maximized.value = v;
        })
        .catchError((_) {});
  }

  static Future<Map<String, String?>?> takePendingAction() async {
    if (!_windows) return null;
    try {
      final raw = await _methods.invokeMethod<dynamic>('takePendingAction');
      final mapped = _asAction(raw);
      final action = mapped['action'];
      if (action == null || action.isEmpty) return null;
      return mapped;
    } catch (_) {
      return null;
    }
  }

  static Stream<Map<String, String?>> pendingStream() {
    if (!_windows) return const Stream.empty();
    return _pending
        .receiveBroadcastStream()
        .map(_asAction)
        .handleError((_, _) {});
  }

  static Map<String, String?> _asAction(dynamic raw) {
    if (raw is Map) {
      return {
        'action': raw['action']?.toString(),
        'text': raw['text']?.toString(),
      };
    }
    return <String, String?>{};
  }

  static Future<void> setCloseToTray(bool value) async {
    if (!_windows) return;
    try {
      await _methods.invokeMethod<void>('setCloseToTray', value);
    } catch (_) {}
  }

  static Future<void> setTrayStatus(String status) async {
    if (!_windows) return;
    try {
      await _methods.invokeMethod<void>('setTrayStatus', status);
    } catch (_) {}
  }

  static Future<void> setLabels(AppStrings t) async {
    if (!_windows) return;
    try {
      await _methods.invokeMethod<void>('setLabels', {
        'show': t.windowsTrayShow,
        'connect': t.connect,
        'disconnect': t.disconnect,
        'exit': t.windowsTrayExit,
        'tooltipConnected': t.windowsTrayConnected,
        'tooltipDisconnected': t.windowsTrayDisconnected,
        'tooltipConnecting': t.windowsTrayConnecting,
        'tooltipError': t.windowsTrayError,
      });
    } catch (_) {}
  }

  static Future<String?> setAutostart(bool value) async {
    if (!_windows) return null;
    try {
      await _methods.invokeMethod<void>('setAutostart', value);
      return null;
    } on PlatformException catch (e) {
      return e.message;
    } catch (_) {
      return null;
    }
  }

  static Future<bool> setHotkeys(bool value) async {
    if (!_windows) return true;
    try {
      final ok = await _methods.invokeMethod<bool>('setHotkeys', value);
      return ok ?? false;
    } catch (_) {
      return !value;
    }
  }

  static Future<void> setProtocolHandlers(bool value) async {
    if (!_windows) return;
    try {
      await _methods.invokeMethod<void>('setProtocolHandlers', value);
    } catch (_) {}
  }

  static Future<void> setWindowDark(bool dark) async {
    if (!_windows) return;
    try {
      await _methods.invokeMethod<void>('setWindowDark', dark);
    } catch (_) {}
  }

  static Future<void> showWindow() async {
    if (!_windows) return;
    try {
      await _methods.invokeMethod<void>('showWindow');
    } catch (_) {}
  }

  static Future<void> hideWindow() async {
    if (!_windows) return;
    try {
      await _methods.invokeMethod<void>('hideWindow');
    } catch (_) {}
  }

  static Future<void> showTrayToast({
    required String title,
    required String text,
  }) async {
    if (!_windows) return;
    try {
      await _methods.invokeMethod<void>('showTrayToast', {
        'title': title,
        'text': text,
      });
    } catch (_) {}
  }

  static Future<void> startDrag() async {
    if (!_windows) return;
    try {
      await _methods.invokeMethod<void>('startDrag');
    } catch (_) {}
  }

  static Future<void> minimize() async {
    if (!_windows) return;
    try {
      await _methods.invokeMethod<void>('minimize');
    } catch (_) {}
  }

  static Future<void> toggleMaximize() async {
    if (!_windows) return;
    try {
      await _methods.invokeMethod<void>('toggleMaximize');
    } catch (_) {}
  }

  static Future<void> closeWindow() async {
    if (!_windows) return;
    try {
      await _methods.invokeMethod<void>('closeWindow');
    } catch (_) {}
  }

  static Future<void> confirmQuit() async {
    if (!_windows) return;
    try {
      await _methods.invokeMethod<void>('confirmQuit');
    } catch (_) {}
  }

  static Future<bool> isFromStartup() async {
    if (!_windows) return false;
    try {
      final v = await _methods.invokeMethod<bool>('isFromStartup');
      return v ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> openFolder(String path) async {
    if (!_windows || path.isEmpty) return;
    try {
      await _methods.invokeMethod<void>('openFolder', path);
    } catch (_) {}
  }

  static Future<void> openUri(String uri) async {
    if (!_windows) return;
    await _methods.invokeMethod<void>('openUri', uri);
  }

  static Future<void> revealFile(String path) async {
    if (!_windows || path.isEmpty) return;
    try {
      await _methods.invokeMethod<void>('revealFile', path);
    } catch (_) {
      await openFolder(_parentDir(path));
    }
  }

  /// Puts a child process into the app's kill-on-close job object, so it
  /// cannot outlive the app (crash, Task Manager kill, logoff).
  static Future<bool> adoptProcess(int pid) async {
    if (!_windows) return false;
    try {
      final v = await _methods.invokeMethod<bool>('adoptProcess', pid);
      return v ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> isElevated() async {
    if (!_windows) return false;
    try {
      final v = await _methods.invokeMethod<bool>('isElevated');
      return v ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Shows the UAC prompt and, if accepted, quits this process so the
  /// elevated instance can take over. Returns false if the user cancelled
  /// or the process is already elevated.
  static Future<bool> restartAsAdmin({bool connect = true}) async {
    if (!_windows) return false;
    try {
      final v = await _methods.invokeMethod<bool>('restartAsAdmin', {
        'connect': connect,
      });
      return v ?? false;
    } catch (_) {
      return false;
    }
  }

  static String _parentDir(String path) {
    final slash = path.lastIndexOf('\\');
    final fwd = path.lastIndexOf('/');
    final i = slash > fwd ? slash : fwd;
    if (i <= 0) return path;
    return path.substring(0, i);
  }
}

/// Applies Windows shell prefs and keeps tray / caption in sync.
class WindowsShellBinder extends StatefulWidget {
  const WindowsShellBinder({super.key, required this.child});

  final Widget child;

  @override
  State<WindowsShellBinder> createState() => _WindowsShellBinderState();
}

class _WindowsShellBinderState extends State<WindowsShellBinder> {
  AppState? _state;
  VpnUiStatus? _status;
  AppLocale? _locale;
  bool? _dark;
  var _booted = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!isWindowsHost) return;
    final state = AppStateScope.of(context);
    if (_state != state) {
      _state?.removeListener(_onState);
      _state = state;
      _state!.addListener(_onState);
    }
    final dark = Theme.of(context).brightness == Brightness.dark;
    if (_dark != dark) {
      _dark = dark;
      WindowsHost.setWindowDark(dark);
    }
    if (!_booted) {
      _booted = true;
      WindowsHost.attachWindowStateListener();
      WidgetsBinding.instance.addPostFrameCallback((_) => _boot());
    }
  }

  @override
  void dispose() {
    _state?.removeListener(_onState);
    super.dispose();
  }

  Future<void> _boot() async {
    if (!mounted || _state == null || !isWindowsHost) return;
    final state = _state!;
    await WindowsHost.setCloseToTray(state.closeToTray);
    await WindowsHost.setLabels(state.t);
    await WindowsHost.setHotkeys(state.windowsHotkeys);
    await WindowsHost.setProtocolHandlers(state.windowsProtocolHandlers);
    if (state.windowsAutostart) {
      await WindowsHost.setAutostart(true);
    }
    if (await WindowsHost.isFromStartup()) {
      if (state.closeToTray) {
        await WindowsHost.hideWindow();
      } else {
        await WindowsHost.showWindow();
      }
    }
    _syncTray(state);
    unawaited(state.bridge.aboutInfo());
  }

  void _onState() {
    final state = _state;
    if (state == null) return;
    if (_status != state.vpnStatus) {
      _status = state.vpnStatus;
      WindowsHost.setTrayStatus(state.vpnStatus.name);
    }
    if (_locale != state.locale) {
      _locale = state.locale;
      WindowsHost.setLabels(state.t);
    }
  }

  void _syncTray(AppState state) {
    _status = state.vpnStatus;
    _locale = state.locale;
    WindowsHost.setTrayStatus(state.vpnStatus.name);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
