import 'dart:convert';
import 'dart:io';

import 'package:vpn_mastery/features/subscription/subscription_parser.dart';
import 'package:vpn_mastery/features/vpn/core_router.dart';
import 'package:vpn_mastery/features/vpn/singbox_config.dart';

void main() {
  final text =
      File('e:/vpn_mastery/app_logs/subs/sub_main.txt').readAsStringSync();
  final profiles = SubscriptionParser.parse(text);
  for (final p in profiles) {
    final r = CoreRouter.resolve(p);
    if (!r.isOk || r.core!.name != 'singbox') continue;
    final cfg = SingboxConfigBuilder.build(p);
    final ob = (jsonDecode(cfg) as Map)['outbounds'][0];
    print('=== ${p.name} (${p.protocol.name}) ===');
    print(const JsonEncoder.withIndent('  ').convert(ob));
    final rules = (jsonDecode(cfg) as Map)['route']['rules'];
    print('rules: $rules');
    print('');
  }
}
