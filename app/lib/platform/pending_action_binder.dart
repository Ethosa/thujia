import 'dart:async';

import 'package:flutter/material.dart';
import 'package:vpn_mastery/platform/android_intents.dart';
import 'package:vpn_mastery/platform/host.dart';
import 'package:vpn_mastery/platform/windows_host.dart';
import 'package:vpn_mastery/services/app_state.dart';
import 'package:vpn_mastery/widgets/ui_feedback.dart';

class PendingActionBinder extends StatefulWidget {
  const PendingActionBinder({super.key, required this.child});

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
    _sub = (isWindowsHost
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
      final message = await state.handleExternalAction(
        action,
        payload['text'],
      );
      if (!mounted || message == null || message.isEmpty) return;
      showAppSnack(context, message);
    } catch (e) {
      if (!mounted) return;
      showAppSnack(context, errorMessage(e, state.t));
    }
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
