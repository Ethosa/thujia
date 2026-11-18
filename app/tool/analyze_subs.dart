import "dart:io";
import "package:vpn_mastery/features/subscription/subscription_parser.dart";
import "package:vpn_mastery/features/vpn/core_router.dart";
import "package:vpn_mastery/features/vpn/singbox_config.dart";
import "package:vpn_mastery/features/vpn/xray_config.dart";
import "package:vpn_mastery/models/profile.dart";

void summarize(Profile p) {
  final ob = p.outbound;
  final transport = ob["transport"];
  final tType = transport is Map ? "${transport["type"]}" : "-";
  final tls = ob["tls"];
  String tlsInfo = "no-tls";
  if (tls is Map) {
    final reality = tls["reality"];
    final isReality = reality is Map && reality["enabled"] == true;
    final alpn = tls["alpn"];
    tlsInfo = isReality ? "reality" : (tls["enabled"] == true ? "tls" : "tls?");
    if (alpn != null) tlsInfo += " alpn=$alpn";
    final sni = tls["server_name"];
    if (sni != null) tlsInfo += " sni=$sni";
  }
  final core = CoreRouter.resolve(p);
  print("• ${p.name}");
  print("  proto=${p.protocol.name} server=${p.server}:${p.serverPort}");
  print("  transport=$tType tls=$tlsInfo");
  print("  autoCore=${core.core?.name ?? "FAIL:${core.errorKey}"}");
  try {
    if (core.core == VpnCoreId.xray) {
      final j = XrayConfigBuilder.build(p);
      final net = RegExp(r'"network"\s*:\s*"([^"]+)"').firstMatch(j)?.group(1);
      final sec = RegExp(r'"security"\s*:\s*"([^"]+)"').firstMatch(j)?.group(1);
      print("  xray stream network=$net security=$sec socks=${j.contains('"protocol":"socks"')}");
    } else if (core.core == VpnCoreId.singbox) {
      final j = SingboxConfigBuilder.build(p);
      final hasGrpc = j.contains('"type":"grpc"');
      final hasAlpn = j.contains('"alpn":["h2"]');
      print("  singbox grpc=$hasGrpc alpn_h2=$hasAlpn");
    } else if (core.core == VpnCoreId.amneziaWg) {
      print("  awg conf_len=${"${ob["awg_conf"] ?? ""}".length}");
    } else if (core.core == VpnCoreId.trusttunnel) {
      print(
        "  tt host=${ob["hostname"]} addrs=${ob["addresses"]} proto=${ob["upstream_protocol"]}",
      );
    } else if (core.core == VpnCoreId.olcrtc) {
      print(
        "  olcrtc provider=${ob["provider"]} transport=${ob["transport"]} room=${ob["room"]}",
      );
    } else if (core.core == VpnCoreId.mieru) {
      print("  mieru user=${ob["username"]} transport=${ob["transport"]}");
    } else if (core.core == VpnCoreId.qwdtt) {
      print("  qwdtt peer=${ob["peer"]} workers=${ob["workers"]}");
    } else if (core.core == VpnCoreId.csqtt) {
      print("  csqtt peer=${ob["peer"]} workers=${ob["workers"]}");
    } else if (core.core == VpnCoreId.mihomo) {
      print("  mihomo proto=${p.protocol.name}");
    } else if (core.core == VpnCoreId.telegram) {
      print("  mtproto server=${ob["server"]} (opens Telegram)");
    }
  } catch (e) {
    print("  BUILD ERR: $e");
  }
}

void main() {
  for (final f in [
    "e:/vpn_mastery/app_logs/subs/sub_main.txt",
    "e:/vpn_mastery/app_logs/subs/awg_raw.txt",
    "e:/vpn_mastery/app_logs/subs/awg_vpn.txt",
  ]) {
    final raw = File(f).readAsStringSync();
    print("\n==== ${f.split("/").last} bytes=${raw.length} ====");
    final head = raw.trimLeft();
    if (head.startsWith("proxies:") || head.contains("\nproxies:")) {
      print("format=clash");
    } else if (head.startsWith("{") || head.startsWith("[")) {
      print("format=json");
    } else if (head.contains("[Interface]") || head.startsWith("vpn://") || head.contains("awg://")) {
      print("format=awg/conf");
    } else {
      print("format=uri-list/base64?");
    }
    final profiles = SubscriptionParser.parse(raw);
    print("parsed=${profiles.length}");
    final byProto = <String, int>{};
    final byTransport = <String, int>{};
    for (final p in profiles) {
      byProto[p.protocol.name] = (byProto[p.protocol.name] ?? 0) + 1;
      final tr = p.outbound["transport"];
      final tt = tr is Map ? "${tr["type"]}" : "tcp/none";
      byTransport["${p.protocol.name}:$tt"] = (byTransport["${p.protocol.name}:$tt"] ?? 0) + 1;
    }
    print("byProto=$byProto");
    print("byTransport=$byTransport");
    final seen = <String>{};
    for (final p in profiles) {
      final tr = p.outbound["transport"];
      final tt = tr is Map ? "${tr["type"]}" : "-";
      final key = "${p.protocol.name}|$tt|${p.name}";
      if (!seen.add(key)) continue;
      // print all unique protocol+transport+name
      summarize(p);
    }
  }
}
