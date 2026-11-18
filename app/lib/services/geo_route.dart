import 'dart:convert';
import 'dart:io';

import 'package:vpn_mastery/services/adblock_catalog.dart';
import 'package:vpn_mastery/services/app_bypass.dart';
import 'package:vpn_mastery/services/geodata_catalog.dart';

/// One GeoData bypass profile (builtin or user-defined).
class GeoRouteSet {
  const GeoRouteSet({
    required this.id,
    required this.nameRu,
    required this.nameEn,
    required this.domains,
    this.iso,
    this.builtin = false,
  });

  final String id;
  final String? iso;
  final String nameRu;
  final String nameEn;
  final List<String> domains;
  final bool builtin;

  static const offId = 'off';

  String label({required bool russian}) => russian ? nameRu : nameEn;

  GeoRouteSet copyWith({
    String? id,
    String? iso,
    String? nameRu,
    String? nameEn,
    List<String>? domains,
    bool? builtin,
    bool clearIso = false,
  }) {
    return GeoRouteSet(
      id: id ?? this.id,
      iso: clearIso ? null : (iso ?? this.iso),
      nameRu: nameRu ?? this.nameRu,
      nameEn: nameEn ?? this.nameEn,
      domains: domains ?? this.domains,
      builtin: builtin ?? this.builtin,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    if (iso != null && iso!.isNotEmpty) 'iso': iso,
    'nameRu': nameRu,
    'nameEn': nameEn,
    'domains': domains,
    'builtin': builtin,
  };

  factory GeoRouteSet.fromJson(Map<dynamic, dynamic> json) {
    return GeoRouteSet(
      id: '${json['id'] ?? ''}'.trim(),
      iso: (() {
        final raw = '${json['iso'] ?? ''}'.trim().toUpperCase();
        return raw.length == 2 ? raw : null;
      })(),
      nameRu: '${json['nameRu'] ?? json['name'] ?? ''}'.trim(),
      nameEn: '${json['nameEn'] ?? json['name'] ?? ''}'.trim(),
      domains: _stringList(json['domains']),
      builtin: json['builtin'] == true,
    );
  }
}

/// Built-in + saved overrides / custom sets.
class GeoRouteCatalog {
  GeoRouteCatalog._();

  static const off = GeoRouteSet(
    id: GeoRouteSet.offId,
    nameRu: 'Нет',
    nameEn: 'Off',
    domains: [],
    builtin: true,
  );

  static List<GeoRouteSet> get builtins => [
    GeoRouteSet(
      id: 'russia',
      iso: 'RU',
      nameRu: 'Россия',
      nameEn: 'Russia',
      domains: List<String>.from(_kRussiaSuffixes),
      builtin: true,
    ),
    GeoRouteSet(
      id: 'iran',
      iso: 'IR',
      nameRu: 'Иран',
      nameEn: 'Iran',
      domains: List<String>.from(_kIranSuffixes),
      builtin: true,
    ),
    GeoRouteSet(
      id: 'china',
      iso: 'CN',
      nameRu: 'Китай',
      nameEn: 'China',
      domains: List<String>.from(_kChinaSuffixes),
      builtin: true,
    ),
  ];

  /// Merge persisted rows onto builtins (override domains/names) and append customs.
  static List<GeoRouteSet> merge(List<GeoRouteSet> saved) {
    final byId = {
      for (final s in saved)
        if (s.id.isNotEmpty) s.id: s,
    };
    final out = <GeoRouteSet>[];
    for (final b in builtins) {
      final o = byId.remove(b.id);
      if (o == null) {
        out.add(b);
        continue;
      }
      out.add(
        b.copyWith(
          iso: o.iso ?? b.iso,
          nameRu: o.nameRu.isNotEmpty ? o.nameRu : b.nameRu,
          nameEn: o.nameEn.isNotEmpty ? o.nameEn : b.nameEn,
          domains: o.domains,
        ),
      );
    }
    for (final s in byId.values) {
      if (s.id == GeoRouteSet.offId || s.builtin) continue;
      out.add(s.copyWith(builtin: false));
    }
    out.sort((a, b) {
      if (a.builtin != b.builtin) return a.builtin ? -1 : 1;
      return a.nameEn.toLowerCase().compareTo(b.nameEn.toLowerCase());
    });
    return out;
  }

  static List<GeoRouteSet> decodePrefs(String? raw) {
    if (raw == null || raw.isEmpty) return merge(const []);
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return merge(const []);
      final saved = <GeoRouteSet>[
        for (final e in decoded)
          if (e is Map) GeoRouteSet.fromJson(e),
      ].where((e) => e.id.isNotEmpty).toList();
      return merge(saved);
    } catch (_) {
      return merge(const []);
    }
  }

  /// Only overrides + customs (skip untouched builtins).
  static String encodePrefs(List<GeoRouteSet> sets) {
    final defaults = {for (final b in builtins) b.id: b};
    final rows = <Map<String, dynamic>>[];
    for (final s in sets) {
      if (s.id == GeoRouteSet.offId) continue;
      final d = defaults[s.id];
      if (d != null) {
        final sameDomains = _listEq(s.domains, d.domains);
        final sameNames = s.nameRu == d.nameRu && s.nameEn == d.nameEn;
        final sameIso = (s.iso ?? '') == (d.iso ?? '');
        if (sameDomains && sameNames && sameIso) continue;
        rows.add(s.copyWith(builtin: true).toJson());
      } else {
        rows.add(s.copyWith(builtin: false).toJson());
      }
    }
    return jsonEncode(rows);
  }

  static GeoRouteSet? find(List<GeoRouteSet> sets, String id) {
    if (id == GeoRouteSet.offId) return off;
    for (final s in sets) {
      if (s.id == id) return s;
    }
    return null;
  }

  static bool _listEq(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

/// Legacy enum ids still accepted from prefs / meta.
@Deprecated('Use GeoRouteSet.id')
enum GeoRoutePreset { off, russia, iran, china }

class BypassHostLists {
  const BypassHostLists({
    this.domains = const [],
    this.domainSuffixes = const [],
    this.ipCidrs = const [],
  });

  final List<String> domains;
  final List<String> domainSuffixes;
  final List<String> ipCidrs;

  bool get isEmpty =>
      domains.isEmpty && domainSuffixes.isEmpty && ipCidrs.isEmpty;

  /// One entry per line: domain, `*.suffix`, IPv4/IPv6, or CIDR.
  static BypassHostLists parse(Iterable<String> raw) {
    final domains = <String>{};
    final suffixes = <String>{};
    final cidrs = <String>{};
    for (final line in raw) {
      var s = line.trim();
      if (s.isEmpty || s.startsWith('#')) continue;
      final hash = s.indexOf('#');
      if (hash > 0) s = s.substring(0, hash).trim();
      if (s.isEmpty) continue;
      if (_looksLikeIpOrCidr(s)) {
        cidrs.add(s);
        continue;
      }
      s = s.toLowerCase();
      if (s.startsWith('full:')) {
        final d = s.substring(5).trim();
        if (d.isNotEmpty) domains.add(d);
        continue;
      }
      if (s.startsWith('*.')) s = s.substring(2);
      if (s.startsWith('.')) s = s.substring(1);
      if (s.endsWith('.')) s = s.substring(0, s.length - 1);
      if (s.isEmpty || s.contains(' ')) continue;
      suffixes.add(s);
    }
    return BypassHostLists(
      domains: domains.toList()..sort(),
      domainSuffixes: suffixes.toList()..sort(),
      ipCidrs: cidrs.toList()..sort(),
    );
  }

  /// Normalize free-form lines into domain suffixes (for geo set editors).
  static List<String> normalizeDomainLines(Iterable<String> raw) {
    final parsed = parse(raw);
    final out = <String>{...parsed.domains, ...parsed.domainSuffixes};
    return out.toList()..sort();
  }
}

bool _looksLikeIpOrCidr(String s) {
  final slash = s.indexOf('/');
  final addr = slash < 0 ? s : s.substring(0, slash);
  if (InternetAddress.tryParse(addr) != null) return true;
  return slash > 0 && RegExp(r'^\d{1,3}(\.\d{1,3}){3}/\d{1,2}$').hasMatch(s);
}

List<String> _stringList(Object? raw) {
  if (raw is! List) return const [];
  return [
    for (final e in raw)
      if ('$e'.trim().isNotEmpty) '$e'.trim(),
  ];
}

List<String> _domainsForLegacyGeo(String id) {
  return switch (id) {
    'russia' => List<String>.from(_kRussiaSuffixes),
    'iran' => List<String>.from(_kIranSuffixes),
    'china' => List<String>.from(_kChinaSuffixes),
    _ => const [],
  };
}

/// How geo split rules are applied.
enum GeoRoutingMode {
  /// Hardcoded suffix lists in this file (legacy / offline fallback).
  inline,

  /// Bundled geoip.dat / geosite.dat (Xray) + .srs rule_set (sing-box).
  geodata,
}

/// Split-tunnel policy applied by sing-box / Xray (and Windows TUN wrap).
class RoutePolicy {
  const RoutePolicy({
    this.geoId = GeoRouteSet.offId,
    this.geoDomains = const [],
    this.bypassMode = AppBypassMode.off,
    this.packages = const [],
    this.hosts = const [],
    this.adblockEnabled = true,
    this.adblockDomains = const [],
    this.geoRoutingMode = GeoRoutingMode.inline,
    this.geodataDir,
    this.forceSkipXrayGeodataTags,
  });

  final String geoId;
  final List<String> geoDomains;
  final AppBypassMode bypassMode;
  final List<String> packages;
  final List<String> hosts;
  final bool adblockEnabled;
  final List<String> adblockDomains;
  final GeoRoutingMode geoRoutingMode;
  final String? geodataDir;

  /// When true, Xray JSON never emits `geosite:` / `geoip:` tags.
  /// LibXray v1 on Android ignores `datDir` and stats `/system/bin/geosite.dat`.
  /// Tests set this explicitly; at runtime [skipXrayGeodataTags] uses Android.
  final bool? forceSkipXrayGeodataTags;

  static bool get _platformIsAndroid {
    try {
      return Platform.isAndroid;
    } catch (_) {
      return false;
    }
  }

  /// Honor / Android Xray: suffix list only. Desktop Xray can load `.dat`.
  bool get skipXrayGeodataTags =>
      forceSkipXrayGeodataTags ?? _platformIsAndroid;

  /// Last policy from [AppState.connect] — Windows sidecar TUN wrap reads it.
  static RoutePolicy current = const RoutePolicy();

  List<String> get _cleanPackages =>
      packages.map((e) => e.trim()).where((e) => e.isNotEmpty).toList();

  List<String> get _cleanGeoDomains => geoDomains
      .map((e) => e.trim().toLowerCase())
      .where((e) => e.isNotEmpty)
      .toList();

  List<String> get _cleanAdblockDomains => adblockDomains
      .map((e) => e.trim().toLowerCase())
      .where((e) => e.isNotEmpty)
      .toList();

  BypassHostLists get parsedHosts => BypassHostLists.parse(hosts);

  bool get hasGeo => _cleanGeoDomains.isNotEmpty || _usesGeodata;

  bool get _usesGeodata =>
      geoRoutingMode == GeoRoutingMode.geodata &&
      geoId != GeoRouteSet.offId &&
      geodataDir != null &&
      geodataDir!.isNotEmpty &&
      GeodataCatalog.isAvailable;

  bool get usesGeodataRussia => _usesGeodata && geoId == 'russia';

  /// Xray/mihomo geoip:/geosite: tags for RU / IR / CN.
  /// Needs real `geoip.dat` + `geosite.dat` — `.srs` alone is sing-box only.
  bool get usesGeodataIpTags =>
      _usesGeodata &&
      GeodataCatalog.xrayDatReady &&
      (geoId == 'russia' || geoId == 'iran' || geoId == 'china');

  bool get hasAdblock => adblockEnabled && _cleanAdblockDomains.isNotEmpty;

  bool get hasHostRules => !parsedHosts.isEmpty;

  bool get hasProcessSelection =>
      bypassMode != AppBypassMode.off && _cleanPackages.isNotEmpty;

  /// Include mode with route-based selection: default outbound is direct.
  /// Android app include uses TUN `include_package` and must keep final=proxy.
  bool splitsInclude({required bool processRules}) =>
      bypassMode == AppBypassMode.include &&
      (hasHostRules || (processRules && hasProcessSelection));

  String finalOutbound(String proxyTag, {required bool processRules}) =>
      splitsInclude(processRules: processRules) ? 'direct' : proxyTag;

  Map<String, dynamic> toMeta() => {
    'geo': geoId,
    'domains': List<String>.from(_cleanGeoDomains),
    'mode': bypassMode.name,
    'packages': List<String>.from(_cleanPackages),
    'hosts': List<String>.from(hosts),
    'adblock': adblockEnabled,
    if (geoRoutingMode == GeoRoutingMode.geodata) 'geo_mode': 'geodata',
    // Never dump the full list into core JSON — tens of k domains OOM phones.
    if (hasAdblock) 'adblock_count': _cleanAdblockDomains.length,
  };

  static RoutePolicy fromMeta(Map<dynamic, dynamic>? raw) {
    if (raw == null) return const RoutePolicy();
    final geoId = '${raw['geo'] ?? GeoRouteSet.offId}'.trim();
    var domains = _stringList(raw['domains']);
    if (domains.isEmpty && geoId != GeoRouteSet.offId) {
      domains = _domainsForLegacyGeo(geoId);
    }
    final adblock = raw['adblock'] != false;
    // Domains come from AdblockCatalog at connect time; meta only stores a count.
    var adDomains = _stringList(raw['adblock_domains']);
    if (adblock && adDomains.isEmpty) {
      adDomains = List<String>.from(AdblockCatalog.domains);
    }
    final geoModeRaw = '${raw['geo_mode'] ?? ''}'.trim();
    final geoMode = geoModeRaw == 'geodata'
        ? GeoRoutingMode.geodata
        : GeoRoutingMode.inline;
    return RoutePolicy(
      geoId: geoId.isEmpty ? GeoRouteSet.offId : geoId,
      geoDomains: domains,
      bypassMode: AppBypassModeX.fromPrefs('${raw['mode'] ?? ''}'),
      packages: _stringList(raw['packages']),
      hosts: _stringList(raw['hosts']),
      adblockEnabled: adblock,
      adblockDomains: adDomains,
      geoRoutingMode: geoMode,
      geodataDir: GeodataCatalog.datDir,
    );
  }

  static RoutePolicy fromConfigJson(String configJson) {
    try {
      final decoded = jsonDecode(configJson);
      if (decoded is Map && decoded['_thujia_route'] is Map) {
        return fromMeta(
          Map<dynamic, dynamic>.from(decoded['_thujia_route'] as Map),
        );
      }
    } catch (_) {}
    return current;
  }

  /// Windows: match `chrome.exe` style names.
  List<String> processNames() {
    final out = <String>{};
    for (final raw in _cleanPackages) {
      var n = raw.trim();
      if (n.isEmpty) continue;
      n = n.replaceAll('/', '\\');
      final slash = n.lastIndexOf('\\');
      if (slash >= 0) n = n.substring(slash + 1);
      if (!n.toLowerCase().endsWith('.exe')) n = '$n.exe';
      out.add(n);
    }
    return out.toList()..sort();
  }

  /// Inline GeoData + custom hosts + process names. Android packages stay on TUN.
  void applySingbox({
    required List<Map<String, dynamic>> routeRules,
    required List<Map<String, dynamic>> dnsRules,
    required String proxyTag,
    required bool processRules,
    Map<String, dynamic>? routeMap,
  }) {
    final ads = _cleanAdblockDomains;
    if (adblockEnabled && ads.isNotEmpty) {
      // Chunk so sing-box / Xray configs stay manageable with large lists.
      const chunk = 1500;
      for (var i = 0; i < ads.length; i += chunk) {
        final slice = ads.sublist(
          i,
          i + chunk > ads.length ? ads.length : i + chunk,
        );
        dnsRules.add({
          'domain_suffix': slice,
          'server': AdblockNetwork.fakeIpDnsTag,
        });
        routeRules.add({'domain_suffix': slice, 'action': 'reject'});
      }
      // Chrome/Edge DoH + HTTP/3 skip TUN :53; dest is an IP and ECH/QUIC
      // hide SNI. Force UDP DNS + TCP TLS so domain_suffix reject can match.
      // Not all-UDP — that FATAL'd 1.0.18.
      routeRules.add({'protocol': 'quic', 'action': 'reject'});
      // DoH (dns.google, Cloudflare, …) must go through the tunnel, not
      // reject. Chromium apps (Cursor, Chrome, Edge) use DoH; blocking it
      // looks like «no internet». QUIC reject above still forces TCP so
      // adblock can match HTTPS SNI.
    }

    if (usesGeodataRussia) {
      _applySingboxGeodata(routeRules: routeRules, routeMap: routeMap);
    } else {
      final geo = _cleanGeoDomains;
      if (geo.isNotEmpty) {
        dnsRules.add({'domain_suffix': geo, 'server': 'local'});
        routeRules.add({'domain_suffix': geo, 'outbound': 'direct'});
      }
    }

    final hostOutbound = bypassMode == AppBypassMode.include
        ? proxyTag
        : 'direct';
    final parsed = parsedHosts;
    if (!parsed.isEmpty) {
      routeRules.add({
        if (parsed.domains.isNotEmpty) 'domain': parsed.domains,
        if (parsed.domainSuffixes.isNotEmpty)
          'domain_suffix': parsed.domainSuffixes,
        if (parsed.ipCidrs.isNotEmpty) 'ip_cidr': parsed.ipCidrs,
        'outbound': hostOutbound,
      });
    }

    if (processRules && hasProcessSelection) {
      final names = processNames();
      if (names.isEmpty) return;
      if (bypassMode == AppBypassMode.exclude) {
        routeRules.add({'process_name': names, 'outbound': 'direct'});
      } else if (bypassMode == AppBypassMode.include) {
        routeRules.add({'process_name': names, 'outbound': proxyTag});
      }
    }
  }

  void applyXray({
    required List<Map<String, dynamic>> routingRules,
    required String proxyTag,
    String blockTag = 'block',
  }) {
    final ads = _cleanAdblockDomains;
    if (adblockEnabled && ads.isNotEmpty) {
      const chunk = 1500;
      for (var i = 0; i < ads.length; i += chunk) {
        final slice = ads.sublist(
          i,
          i + chunk > ads.length ? ads.length : i + chunk,
        );
        routingRules.add({
          'type': 'field',
          'domain': [for (final d in slice) 'domain:$d'],
          'outboundTag': blockTag,
        });
      }
      routingRules.add({
        'type': 'field',
        'protocol': const ['quic'],
        'outboundTag': blockTag,
      });
    }

    if (usesGeodataIpTags && !skipXrayGeodataTags) {
      _applyXrayGeodata(routingRules);
    } else {
      final geo = _cleanGeoDomains;
      if (geo.isNotEmpty) {
        routingRules.add({
          'type': 'field',
          'domain': [for (final d in geo) 'domain:$d'],
          'outboundTag': 'direct',
        });
      }
    }

    final parsed = parsedHosts;
    final hostOutbound = bypassMode == AppBypassMode.include
        ? proxyTag
        : 'direct';
    if (parsed.domains.isNotEmpty || parsed.domainSuffixes.isNotEmpty) {
      routingRules.add({
        'type': 'field',
        'domain': [
          for (final d in parsed.domains) 'full:$d',
          for (final d in parsed.domainSuffixes) 'domain:$d',
        ],
        'outboundTag': hostOutbound,
      });
    }
    if (parsed.ipCidrs.isNotEmpty) {
      routingRules.add({
        'type': 'field',
        'ip': parsed.ipCidrs,
        'outboundTag': hostOutbound,
      });
    }
  }

  /// Clash Meta rules inserted before MATCH.
  void applyMihomo(List<String> rules) {
    final ads = _cleanAdblockDomains;
    if (adblockEnabled && ads.isNotEmpty) {
      for (final d in ads) {
        rules.add('DOMAIN-SUFFIX,$d,REJECT');
      }
    }
    if (usesGeodataIpTags) {
      switch (geoId) {
        case 'russia':
          rules
            ..add('GEOSITE,ru-available-only-inside,DIRECT')
            ..add('GEOIP,RU,DIRECT');
        case 'iran':
          rules
            ..add('GEOSITE,ir,DIRECT')
            ..add('GEOIP,IR,DIRECT');
        case 'china':
          rules
            ..add('GEOSITE,cn,DIRECT')
            ..add('GEOIP,CN,DIRECT');
      }
    } else {
      for (final d in _cleanGeoDomains) {
        rules.add('DOMAIN-SUFFIX,$d,DIRECT');
      }
    }
    final parsed = parsedHosts;
    final hostOut = bypassMode == AppBypassMode.include ? groupProxy : 'DIRECT';
    for (final d in parsed.domains) {
      rules.add('DOMAIN,$d,$hostOut');
    }
    for (final d in parsed.domainSuffixes) {
      rules.add('DOMAIN-SUFFIX,$d,$hostOut');
    }
    for (final cidr in parsed.ipCidrs) {
      rules.add('IP-CIDR,$cidr,$hostOut,no-resolve');
    }
  }

  static const groupProxy = 'PROXY';

  void _applyXrayGeodata(List<Map<String, dynamic>> routingRules) {
    final site = switch (geoId) {
      'russia' => 'geosite:ru-available-only-inside',
      'iran' => 'geosite:ir',
      'china' => 'geosite:cn',
      _ => '',
    };
    final ip = switch (geoId) {
      'russia' => 'geoip:ru',
      'iran' => 'geoip:ir',
      'china' => 'geoip:cn',
      _ => '',
    };
    if (site.isNotEmpty) {
      routingRules.add({
        'type': 'field',
        'domain': [site],
        'outboundTag': 'direct',
      });
    }
    if (ip.isNotEmpty) {
      routingRules.add({
        'type': 'field',
        'ip': [ip],
        'outboundTag': 'direct',
      });
    }
    // geosite.dat is often unreadable on Android LibXray v1 (looks in
    // /system/bin). Keep suffix fallback for every preset, including russia.
    final geo = _cleanGeoDomains;
    if (geo.isNotEmpty) {
      routingRules.add({
        'type': 'field',
        'domain': [for (final d in geo) 'domain:$d'],
        'outboundTag': 'direct',
      });
    }
  }

  void _applySingboxGeodata({
    required List<Map<String, dynamic>> routeRules,
    Map<String, dynamic>? routeMap,
  }) {
    if (routeMap == null || geodataDir == null) {
      final geo = _cleanGeoDomains;
      if (geo.isNotEmpty) {
        routeRules.add({'domain_suffix': geo, 'outbound': 'direct'});
      }
      return;
    }
    final ruleSets = <Map<String, dynamic>>[
      for (final e in (routeMap['rule_set'] as List? ?? const []))
        if (e is Map) Map<String, dynamic>.from(e),
    ];
    final geositePath = GeodataCatalog.pathFor(
      'geosite-ru-available-only-inside.srs',
    );
    final geoipPath = GeodataCatalog.pathFor('geoip-ru.srs');
    if (GeodataCatalog.hasFile('geosite-ru-available-only-inside.srs')) {
      ruleSets.add({
        'type': 'local',
        'tag': 'geosite-ru-inside',
        'format': 'binary',
        'path': geositePath,
      });
      routeRules.add({
        'rule_set': 'geosite-ru-inside',
        'outbound': 'direct',
      });
    }
    if (GeodataCatalog.hasFile('geoip-ru.srs')) {
      ruleSets.add({
        'type': 'local',
        'tag': 'geoip-ru',
        'format': 'binary',
        'path': geoipPath,
      });
      routeRules.add({
        'rule_set': 'geoip-ru',
        'outbound': 'direct',
      });
    }
    if (ruleSets.isNotEmpty) {
      routeMap['rule_set'] = ruleSets;
    } else {
      final geo = _cleanGeoDomains;
      if (geo.isNotEmpty) {
        routeRules.add({'domain_suffix': geo, 'outbound': 'direct'});
      }
    }
  }
}

// Popular domestic services. Domain sniff is enough for "RU/IR/CN sites"
// without downloading GeoIP .srs at connect time (that fails under DPI).
const _kRussiaSuffixes = <String>[
  'yandex.ru',
  'yandex.net',
  'yandex.com',
  'yandex.by',
  'yandex.kz',
  'ya.ru',
  'ya.cc',
  'yastatic.net',
  'vk.com',
  'vk.ru',
  'vk.me',
  'userapi.com',
  'vkuservideo.net',
  'mail.ru',
  'imgsmail.ru',
  'list.ru',
  'bk.ru',
  'inbox.ru',
  'ok.ru',
  'odnoklassniki.ru',
  'sberbank.ru',
  'sber.ru',
  'gosuslugi.ru',
  'mos.ru',
  'nalog.ru',
  'cbr.ru',
  'wildberries.ru',
  'wb.ru',
  'ozon.ru',
  'ozonusercontent.com',
  'avito.ru',
  'hh.ru',
  '2gis.ru',
  '2gis.com',
  'dzen.ru',
  'kinopoisk.ru',
  'rutube.ru',
  'ivi.ru',
  'okko.tv',
  'mts.ru',
  'megafon.ru',
  'beeline.ru',
  'tele2.ru',
  'rostelecom.ru',
  'rt.ru',
  'tinkoff.ru',
  'tbank.ru',
  'alfabank.ru',
  'vtb.ru',
  'rbc.ru',
  'ria.ru',
  'lenta.ru',
  'kommersant.ru',
  'dns-shop.ru',
  'mvideo.ru',
  'citilink.ru',
  'lamoda.ru',
  'yookassa.ru',
  'qiwi.com',
  'gismeteo.ru',
  'auto.ru',
];

const _kIranSuffixes = <String>[
  'ir',
  'digikala.com',
  'aparat.com',
  'zarinpal.com',
  'shaparak.ir',
  'irancell.ir',
  'mci.ir',
  'rightel.ir',
  'divar.ir',
  'sheypoor.com',
  'snapp.ir',
  'tapsi.ir',
  'caffebazaar.ir',
  'myket.ir',
  'filimo.com',
  'namava.ir',
  'varzesh3.com',
  'hamrahcard.ir',
  'bankmellat.ir',
  'bmi.ir',
];

const _kChinaSuffixes = <String>[
  'qq.com',
  'weixin.qq.com',
  'qpic.cn',
  'gtimg.com',
  'tenpay.com',
  'baidu.com',
  'baidu.cn',
  'bdstatic.com',
  'taobao.com',
  'tmall.com',
  'alipay.com',
  'aliyun.com',
  'alicdn.com',
  'alibaba.com',
  '163.com',
  '126.com',
  '127.net',
  'bilibili.com',
  'bilivideo.com',
  'hdslb.com',
  'bytedance.com',
  'douyin.com',
  'weibo.com',
  'sina.com.cn',
  'sinaimg.cn',
  'jd.com',
  '360buyimg.com',
  'meituan.com',
  'dianping.com',
  'zhihu.com',
  'zhimg.com',
  'iqiyi.com',
  'youku.com',
  'huawei.com',
  'mi.com',
  'xiaomi.com',
  'vivo.com.cn',
  'oppo.com',
  'cn',
];
