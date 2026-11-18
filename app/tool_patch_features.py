# -*- coding: utf-8 -*-
from pathlib import Path

root = Path(__file__).resolve().parent

# ---------- uri_parsers: generic fallback ----------
uri_path = root / 'lib/features/subscription/uri_parsers.dart'
t = uri_path.read_text(encoding='utf-8')
if '_generic(' not in t:
    needle = "      default:\n        return null;\n    }\n  }\n\n  static String _name(Uri uri, String fallback) {"
    insert = """      default:
        return _generic(uri, id: id, raw: text);
    }
  }

  /// Store unsupported share links (olcrtc://, etc.) in local collections.
  static Profile? _generic(Uri uri, {required String id, required String raw}) {
    final scheme = uri.scheme.toLowerCase();
    if (scheme == 'http' || scheme == 'https' || scheme == 'file') return null;
    String host = uri.host;
    if (host.isEmpty) {
      for (final part in uri.path.split('/')) {
        if (part.isNotEmpty) {
          host = part;
          break;
        }
      }
      if (host.isEmpty) host = scheme;
    }
    final port = uri.hasPort ? uri.port : 0;
    return Profile(
      id: id,
      name: _name(uri, '${scheme.toUpperCase()} $host'),
      protocol: ProxyProtocol.unknown,
      server: host,
      serverPort: port,
      outbound: {'type': 'direct', 'tag': 'unsupported-$scheme'},
      rawUri: raw,
    );
  }

  static String _name(Uri uri, String fallback) {"""
    if needle not in t:
        # try CRLF
        needle = needle.replace('\n', '\r\n')
        insert = insert.replace('\n', '\r\n')
    if needle not in t:
        raise SystemExit('uri needle not found')
    uri_path.write_text(t.replace(needle, insert, 1), encoding='utf-8')
    print('uri_parsers patched')
else:
    print('uri_parsers already patched')

# ---------- app_strings: new labels ----------
strings = root / 'lib/l10n/app_strings.dart'
st = strings.read_text(encoding='utf-8')
if 'createLocalSubscription' not in st:
    marker = "  String nodesHeader(int n) => isRu ? 'РЎРµСЂРІРµСЂС‹ ($n)' : 'Servers ($n)';"
    if marker not in st:
        # find nodesHeader line loosely
        import re
        m = re.search(r"  String nodesHeader\(int n\).*", st)
        if not m:
            raise SystemExit('nodesHeader not found')
        marker = m.group(0)
    block = """
  String get createLocalSubscription =>
      isRu ? 'РЎРѕР·РґР°С‚СЊ СЃРІРѕСЋ РїРѕРґРїРёСЃРєСѓ' : 'Create my subscription';
  String get createLocalHint => isRu
      ? 'РЎРІРѕР№ СЃРїРёСЃРѕРє СЃСЃС‹Р»РѕРє вЂ” РјРѕР¶РЅРѕ С€РµСЂРёС‚СЊ РґСЂСѓР·СЊСЏРј'
      : 'Your own link list вЂ” share with friends';
  String get importLink => isRu ? 'РРјРїРѕСЂС‚ СЃСЃС‹Р»РєРё' : 'Import link';
  String get importLinkHint => isRu
      ? 'vless://, naive://, olcrtc:// РёР»Рё РЅРµСЃРєРѕР»СЊРєРѕ СЃС‚СЂРѕРє'
      : 'vless://, naive://, olcrtc:// or multiple lines';
  String get importQr => isRu ? 'РЎРєР°РЅРёСЂРѕРІР°С‚СЊ QR' : 'Scan QR';
  String get editLocal => isRu ? 'Р РµРґР°РєС‚РёСЂРѕРІР°С‚СЊ' : 'Edit';
  String get shareSubscription => isRu ? 'РџРѕРґРµР»РёС‚СЊСЃСЏ' : 'Share';
  String get addServerLink => isRu ? 'Р”РѕР±Р°РІРёС‚СЊ СЃРµСЂРІРµСЂ' : 'Add server';
  String get removeServer => isRu ? 'РЈРґР°Р»РёС‚СЊ СЃРµСЂРІРµСЂ' : 'Remove server';
  String get localBadge => isRu ? 'РЎРІРѕСЏ' : 'Local';
  String get linksImported => isRu ? 'РЎСЃС‹Р»РєРё РґРѕР±Р°РІР»РµРЅС‹' : 'Links imported';
  String get copiedShare => isRu ? 'РЎСЃС‹Р»РєРё СЃРєРѕРїРёСЂРѕРІР°РЅС‹' : 'Links copied';
  String get noShareLinks => isRu
      ? 'РќРµС‚ СЃСЃС‹Р»РѕРє РґР»СЏ С€РµСЂРёРЅРіР° (РЅСѓР¶РµРЅ raw URI)'
      : 'No shareable links (raw URI required)';
  String get qrPermission => isRu
      ? 'РќСѓР¶РµРЅ РґРѕСЃС‚СѓРї Рє РєР°РјРµСЂРµ'
      : 'Camera permission required';
  String get unsupportedProtocol => isRu
      ? 'РџСЂРѕС‚РѕРєРѕР» РїРѕРєР° РЅРµ РїРѕРґРґРµСЂР¶РёРІР°РµС‚СЃСЏ РґР»СЏ РїРѕРґРєР»СЋС‡РµРЅРёСЏ'
      : 'Protocol not supported for connect yet';

""" + marker
    st = st.replace(marker, block, 1)
    strings.write_text(st, encoding='utf-8')
    print('app_strings patched')
else:
    print('app_strings already')

print('done phase1')

