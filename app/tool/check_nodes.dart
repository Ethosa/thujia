import "dart:convert";
import "dart:io";
import "package:vpn_mastery/features/subscription/awg_subscription_parser.dart";
import "package:vpn_mastery/features/subscription/subscription_parser.dart";
import "package:vpn_mastery/features/vpn/core_router.dart";
import "package:vpn_mastery/models/profile.dart";

void main() {
  final text = File("e:/vpn_mastery/app_logs/subs/sub_main.txt").readAsStringSync();
  final profiles = SubscriptionParser.parse(text);
  for (final p in profiles) {
    if (!p.name.contains("gRPC") && !p.name.contains("VLESS") && p.protocol != ProxyProtocol.awg) continue;
    final ob = p.outbound;
    print("NAME=${p.name}");
    print(" proto=${p.protocol.name}");
    print(" transport=${ob["transport"]}");
    print(" tls=${ob["tls"]}");
    print(" keys=${ob.keys.toList()}");
    if (ob["awg_conf"] != null) print(" awg_conf_len=${"${ob["awg_conf"]}".length}");
    print(" core=${CoreRouter.resolve(p).core?.name} err=${CoreRouter.resolve(p).errorKey}");
    print("---");
  }

  print("AWG RAW via AwgSubscriptionParser:");
  final awgRaw = File("e:/vpn_mastery/app_logs/subs/awg_raw.txt").readAsStringSync();
  final a1 = AwgSubscriptionParser.parse(awgRaw);
  print(" count=${a1.length}");
  for (final p in a1) {
    print(" ${p.name} proto=${p.protocol.name} conf=${("${p.outbound["awg_conf"] ?? ""}").contains("[Interface]")} core=${CoreRouter.resolve(p).core?.name} err=${CoreRouter.resolve(p).errorKey}");
  }

  print("AWG VPN via AwgSubscriptionParser:");
  final awgVpn = File("e:/vpn_mastery/app_logs/subs/awg_vpn.txt").readAsStringSync();
  final a2 = AwgSubscriptionParser.parse(awgVpn);
  print(" count=${a2.length}");
  for (final p in a2) {
    final conf = "${p.outbound["awg_conf"] ?? ""}";
    print(" ${p.name} proto=${p.protocol.name} conf_ok=${conf.contains("[Interface]")} conf_len=${conf.length} core=${CoreRouter.resolve(p).core?.name} err=${CoreRouter.resolve(p).errorKey}");
  }

  print("SUB via parseSubscription awg url:");
  final a3 = SubscriptionParser.parseSubscription(awgRaw, subscriptionUrl: "https://x/awg/ethosa");
  print(" count=${a3.length} first=${a3.isEmpty ? null : a3.first.protocol.name}");
}
