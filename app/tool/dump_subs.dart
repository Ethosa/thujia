import 'dart:convert';
import 'dart:io';

String redact(String u) {
  u = u.replaceAllMapped(
    RegExp(r'(://)[^@/]+(@)'),
    (m) => '${m[1]}***${m[2]}',
  );
  u = u.replaceAllMapped(
    RegExp(r'(pbk=)[^&]+', caseSensitive: false),
    (m) => '${m[1]}***',
  );
  u = u.replaceAllMapped(
    RegExp(r'(sid=)[^&]+', caseSensitive: false),
    (m) => '${m[1]}***',
  );
  if (u.toLowerCase().startsWith('vmess://')) {
    try {
      var b = u.substring(8);
      b = b.replaceAll('-', '+').replaceAll('_', '/');
      final pad = b.length % 4;
      if (pad != 0) b = b.padRight(b.length + (4 - pad), '=');
      var j = utf8.decode(base64.decode(b));
      j = j.replaceAllMapped(
        RegExp(r'"(id|uuid)"\s*:\s*"[^"]+"', caseSensitive: false),
        (m) => '"${m[1]}":"***"',
      );
      return 'vmessJSON $j';
    } catch (e) {
      return 'vmess fail $e';
    }
  }
  return u.length > 420 ? u.substring(0, 420) : u;
}

void main() {
  var text = File('e:/vpn_mastery/app_logs/subs/sub_main.txt').readAsStringSync().trim();
  try {
    var b = text.replaceAll('-', '+').replaceAll('_', '/');
    final pad = b.length % 4;
    if (pad != 0) b = b.padRight(b.length + (4 - pad), '=');
    final dec = utf8.decode(base64.decode(b));
    if (dec.contains('://')) {
      text = dec;
      print('decoded whole base64');
    }
  } catch (_) {}
  final lines = text.split('\n').map((e) => e.trim()).where((e) => e.isNotEmpty);
  print('lines=${lines.length}');
  for (final line in lines) {
    final scheme = line.split(':').first;
    var name = '';
    if (line.contains('#')) {
      name = Uri.decodeComponent(line.split('#').last);
    }
    print('--- $scheme $name');
    print(redact(line));
  }
  print('--- awg_raw ---');
  print(File('e:/vpn_mastery/app_logs/subs/awg_raw.txt').readAsStringSync().substring(0, 400));
  print('--- awg_vpn ---');
  final av = File('e:/vpn_mastery/app_logs/subs/awg_vpn.txt').readAsStringSync();
  print(av.substring(0, av.length > 80 ? 80 : av.length));
}
