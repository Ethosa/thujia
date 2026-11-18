import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:vpn_mastery/app.dart';
import 'package:vpn_mastery/services/app_state.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  final state = AppState();
  state.ready = false;
  runApp(VpnMasteryApp(state: state));
  unawaited(state.load());
}
