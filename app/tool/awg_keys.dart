import "dart:convert";
import "dart:io";

void main() {
  var text = File("e:/vpn_mastery/app_logs/subs/sub_main.txt").readAsStringSync().trim();
  var b = text.replaceAll("-", "+").replaceAll("_", "/");
  final pad = b.length % 4;
  if (pad != 0) b = b.padRight(b.length + (4 - pad), "=");
  text = utf8.decode(base64.decode(b));
  final line = text.split("\n").firstWhere((l) => l.startsWith("amneziawg://"));
  final uri = Uri.parse(line.trim());
  print("host=${uri.host} port=${uri.port}");
  print("userInfoLen=${uri.userInfo.length}");
  print("queryKeys=${uri.queryParameters.keys.toList()..sort()}");
  for (final k in (uri.queryParameters.keys.toList()..sort())) {
    final v = uri.queryParameters[k]!;
    final show = (k.toLowerCase().contains("key") || k.toLowerCase()=="i1" || k.toLowerCase()=="i2" || k.toLowerCase()=="i3" || k.toLowerCase()=="i4" || k.toLowerCase()=="i5")
      ? "(len=${v.length})"
      : v;
    print("  $k=$show");
  }
}
