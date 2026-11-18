import 'package:flutter/services.dart' show rootBundle;

/// Built-in ad / tracker domain suffixes for [RoutePolicy] reject rules.
///
/// Asset list: [assets/adblock_domains.txt] — compact extract from EasyList +
/// AdGuard Base. Full unfiltered lists (~60k) OOM Xray/sing-box on phones.
/// Regenerate: `py -3 scripts/build-adblock-domains.py`.
class AdblockCatalog {
  AdblockCatalog._();

  /// Hard ceiling for inlined routing rules (memory + match cost on mobile).
  static const int maxDomains = 2500;

  static List<String> _domains = List<String>.unmodifiable(_kBuiltin);
  static bool _assetTried = false;
  static List<String>? _merged;

  /// Active list: YouTube ad hosts + seed, then the asset (or builtin).
  ///
  /// `s.youtube.com` is kept even when EasyList drops `youtube.com`.
  /// In-stream ads are stripped by desktop MITM (`thujia-adblock`), not DNS.
  static List<String> get domains => _merged ??= _merge();

  static List<String> _merge() {
    final seen = <String>{};
    final out = <String>[];
    void add(String raw) {
      final d = raw.trim().toLowerCase();
      if (d.isEmpty || !seen.add(d)) return;
      out.add(d);
    }

    for (final d in AdblockNetwork.youtubeAdSuffixes) {
      add(d);
    }
    for (final d in _kBuiltin) {
      add(d);
    }
    for (final d in _domains) {
      add(d);
    }
    return List<String>.unmodifiable(out);
  }

  static Future<void> loadAsset() async {
    if (_assetTried) return;
    _assetTried = true;
    try {
      final raw = await rootBundle.loadString('assets/adblock_domains.txt');
      final parsed = parseLines(raw.split('\n'));
      if (parsed.isNotEmpty) {
        _domains = List<String>.unmodifiable(parsed);
        _merged = null;
      }
    } catch (_) {
      // Keep builtin — asset missing in unit tests / older installs.
    }
  }

  /// Parse hosts-style lines: trim, drop blanks/#comments, lowercase.
  /// Prefers shorter suffixes, then caps at [maxDomains].
  static List<String> parseLines(Iterable<String> lines) {
    final out = <String>{};
    for (final raw in lines) {
      var line = raw.trim().toLowerCase();
      if (line.isEmpty || line.startsWith('#')) continue;
      if (line.startsWith('*.')) line = line.substring(2);
      if (line.startsWith('.')) line = line.substring(1);
      if (line.isEmpty || line.contains(' ') || line.contains('/')) continue;
      out.add(line);
    }
    final ranked = out.toList()
      ..sort((a, b) {
        final c = a.split('.').length.compareTo(b.split('.').length);
        if (c != 0) return c;
        final l = a.length.compareTo(b.length);
        if (l != 0) return l;
        return a.compareTo(b);
      });
    if (ranked.length <= maxDomains) {
      return ranked..sort();
    }
    return ranked.sublist(0, maxDomains)..sort();
  }

  /// Reset to builtin (tests).
  static void resetForTest({List<String>? domains}) {
    _assetTried = false;
    _merged = null;
    _domains = List<String>.unmodifiable(domains ?? _kBuiltin);
  }
}

/// Encrypted DNS and HTTP/3 skip TUN `:53`, so domain reject never sees a name.
/// When adblock is on we reject these so clients fall back to hijacked UDP 53
/// and TCP+TLS (SNI sniff). Do not reject all UDP — that killed 1.0.18.
class AdblockNetwork {
  AdblockNetwork._();

  /// Ad-only FakeIP. Not `198.18.0.0/15` — TrustTunnel used `198.18.53.53`.
  static const fakeIpDnsTag = 'ads-fakeip';
  static const fakeIp4 = '198.19.0.0/16';
  static const fakeIp6 = 'fd00:adbf::/48';
  static const fakeIpCidrs = <String>[fakeIp4, fakeIp6];

  /// TLS MITM (desktop sidecar `thujia-adblock`): strip first-party ads.
  static const mitmListenPort = 18443;
  static const mitmUpstreamPort = 18444;
  static const mitmOutboundTag = 'adblock-mitm';
  static const mitmInboundTag = 'adblock-up';

  /// Sites where ads share the page origin — DNS alone is not enough.
  static const mitmHostSuffixes = <String>[
    'youtube.com',
    'youtu.be',
    'youtube-nocookie.com',
    'youtubei.googleapis.com',
    'youtube.googleapis.com',
    'youtubekids.com',
    'twitch.tv',
    'rutube.ru',
    'vk.com',
    'vk.ru',
    'vkvideo.ru',
    'dzen.ru',
    'yandex.ru',
    'ya.ru',
    'mail.ru',
    'ok.ru',
    'kinopoisk.ru',
    'ivi.ru',
    'premier.one',
    'buzzfeed.com',
    'cnn.com',
    'bbc.com',
    'bbc.co.uk',
    'forbes.com',
    'nytimes.com',
    'washingtonpost.com',
    'reddit.com',
    'imgur.com',
    'weather.com',
    'accuweather.com',
  ];

  /// Alias kept for older call sites.
  static const youtubeMitmSuffixes = mitmHostSuffixes;

  /// Safe extra hosts for DNS reject. Do not add `googlevideo.com`.
  static const youtubeAdSuffixes = <String>[
    's.youtube.com',
    'ads.youtube.com',
    'video-ad-stats.googlesyndication.com',
  ];

  /// Chromium DoH hosts. Must **not** be rejected — Cursor/Chrome/Edge
  /// look offline if Secure DNS is blocked. Traffic goes through the tunnel.
  static const dohSuffixes = <String>[
    'dns.google',
    'dns.google.com',
    'dns64.dns.google',
    'cloudflare-dns.com',
    'one.one.one.one',
    '1dot1dot1dot1.cloudflare-dns.com',
    'chrome.cloudflare-dns.com',
    'security.cloudflare-dns.com',
    'family.cloudflare-dns.com',
    'mozilla.cloudflare-dns.com',
    'cloudflare-ech.com',
    'dns.quad9.net',
    'dns10.quad9.net',
    'dns.adguard-dns.com',
    'dns.adguard.com',
    'unfiltered.adguard-dns.com',
    'doh.opendns.com',
    'doh.dns.apple.com',
    'mask.icloud.com',
    'mask-h2.icloud.com',
    'dns.nextdns.io',
    'firefox.dns.nextdns.io',
    'dns.alidns.com',
    'doh.pub',
    'dns.sb',
    'dns.yandex.ru',
    'doh.yandex.ru',
    'common.dot.dns.yandex.net',
  ];

  /// Public recursive DNS IPs. Do not reject :443 — that blocked Chromium DoH.
  static const publicDnsIps = <String>[
    '8.8.8.8',
    '8.8.4.4',
    '1.1.1.1',
    '1.0.0.1',
    '9.9.9.9',
    '149.112.112.112',
    '208.67.222.222',
    '208.67.220.220',
    '94.140.14.14',
    '94.140.15.15',
    '77.88.8.8',
    '77.88.8.1',
    '176.103.130.130',
    '176.103.130.131',
  ];
}

/// Small always-on fallback if the asset fails to load.
const _kBuiltin = <String>[
  'doubleclick.net',
  'googleadservices.com',
  'googlesyndication.com',
  'googletagservices.com',
  'google-analytics.com',
  'googletagmanager.com',
  'adservice.google.com',
  '2mdn.net',
  'adnxs.com',
  'adsrvr.org',
  'criteo.com',
  'criteo.net',
  'amazon-adsystem.com',
  'taboola.com',
  'outbrain.com',
  'scorecardresearch.com',
  'moatads.com',
  'rubiconproject.com',
  'pubmatic.com',
  'casalemedia.com',
  'yandexadexchange.net',
  'an.yandex.ru',
  'mc.yandex.ru',
  'yabs.yandex.ru',
  'bs.yandex.ru',
  'match.yandex.ru',
  'adfox.ru',
  'ads.adfox.ru',
  'adriver.ru',
  'ads.vk.com',
  'ads.vk.ru',
  'tns-counter.ru',
  'hotjar.com',
  'mixpanel.com',
  'appsflyer.com',
  'adjust.com',
  'branch.io',
  'clarity.ms',
  'bat.bing.com',
];
