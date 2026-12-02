import 'dart:async';

import 'package:flutter/material.dart';
import 'package:vpn_mastery/platform/android_intents.dart';
import 'package:vpn_mastery/platform/host.dart';
import 'package:vpn_mastery/platform/windows_host.dart';
import 'package:vpn_mastery/services/app_state.dart';
import 'package:vpn_mastery/widgets/secure_screen.dart';
import 'package:vpn_mastery/widgets/ui_feedback.dart';

class PendingActionBinder extends StatefulWidget {
  const PendingActionBinder({
    super.key,
    required this.navigatorKey,
    required this.child,
  });

  /// The binder sits above the Navigator (MaterialApp.builder), so dialogs
  /// go through the app's navigator.
  final GlobalKey<NavigatorState> navigatorKey;
  final Widget child;

  @override
  State<PendingActionBinder> createState() => _PendingActionBinderState();
}

class _PendingActionBinderState extends State<PendingActionBinder> {
  StreamSubscription<Map<String, String?>>? _sub;
  var _ready = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _arm());
  }

  Future<void> _arm() async {
    if (!mounted) return;
    if (isDesktopHost && !isWindowsHost) return;
    _ready = true;
    final first = isWindowsHost
        ? await WindowsHost.takePendingAction()
        : await AndroidIntents.takePendingAction();
    if (first != null) await _run(first);
    _sub =
        (isWindowsHost
                ? WindowsHost.pendingStream()
                : AndroidIntents.pendingStream())
            .listen(_run, onError: (_) {});
  }

  Future<void> _run(Map<String, String?> payload) async {
    if (!_ready || !mounted) return;
    final action = payload['action'];
    if (action == null || action.isEmpty) return;
    final state = AppStateScope.of(context);
    try {
      if (action == 'quit') {
        await state.handleExternalAction('disconnect', null);
        await WindowsHost.confirmQuit();
        return;
      }
      // Links arrive from other apps (protocol handler, share sheet): never
      // add them silently.
      if (action == 'import' && !await _confirmImport(payload['text'] ?? '')) {
        return;
      }
      if (!mounted) return;
      final message = await state.handleExternalAction(action, payload['text']);
      if (!mounted || message == null || message.isEmpty) return;
      showAppSnack(context, message);
    } catch (e) {
      if (!mounted) return;
      showAppSnack(context, errorMessage(e, state.t));
    }
  }

  Future<bool> _confirmImport(String text) async {
    final raw = text.trim();
    if (raw.isEmpty) return false;
    final ctx = widget.navigatorKey.currentContext;
    if (ctx == null) return false;
    final t = AppStateScope.of(context).t;
    final preview = raw.length > 160 ? '${raw.substring(0, 160)}…' : raw;
    final ok = await showDialog<bool>(
      context: ctx,
      builder: (dialogContext) => SecureScreen(
        child: AlertDialog(
          title: Text(t.externalImportTitle),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(t.externalImportBody),
              const SizedBox(height: 12),
              SelectableText(
                preview,
                maxLines: 4,
                style: Theme.of(dialogContext).textTheme.bodySmall,
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(t.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(t.add),
            ),
          ],
        ),
      ),
    );
    return ok == true;
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
