/// Best-effort country code + localized names from node titles.
class CountryCode {
  CountryCode._();

  static const _emojiToIso = <String, String>{
    '🇺🇸': 'US', '🇬🇧': 'GB', '🇩🇪': 'DE', '🇫🇷': 'FR', '🇳🇱': 'NL',
    '🇫🇮': 'FI', '🇸🇪': 'SE', '🇳🇴': 'NO', '🇵🇱': 'PL', '🇮🇹': 'IT',
    '🇪🇸': 'ES', '🇵🇹': 'PT', '🇹🇷': 'TR', '🇯🇵': 'JP', '🇰🇷': 'KR',
    '🇸🇬': 'SG', '🇭🇰': 'HK', '🇹🇼': 'TW', '🇨🇳': 'CN', '🇮🇳': 'IN',
    '🇦🇺': 'AU', '🇨🇦': 'CA', '🇧🇷': 'BR', '🇦🇷': 'AR', '🇲🇽': 'MX',
    '🇦🇪': 'AE', '🇮🇱': 'IL', '🇷🇺': 'RU', '🇮🇷': 'IR', '🇺🇦': 'UA', '🇰🇿': 'KZ',
    '🇨🇭': 'CH', '🇦🇹': 'AT', '🇧🇪': 'BE', '🇨🇿': 'CZ', '🇷🇴': 'RO',
    '🇭🇺': 'HU', '🇧🇬': 'BG', '🇱🇻': 'LV', '🇱🇹': 'LT', '🇪🇪': 'EE',
    '🇲🇩': 'MD', '🇷🇸': 'RS', '🇻🇳': 'VN', '🇹🇭': 'TH', '🇲🇾': 'MY',
    '🇮🇩': 'ID', '🇵🇭': 'PH', '🇿🇦': 'ZA',
  };

  static const _ruNameToIso = <String, String>{
    'нидерланды': 'NL', 'голландия': 'NL',
    'финляндия': 'FI', 'германия': 'DE', 'франция': 'FR',
    'швеция': 'SE', 'норвегия': 'NO', 'польша': 'PL',
    'италия': 'IT', 'испания': 'ES', 'португалия': 'PT',
    'турция': 'TR', 'япония': 'JP', 'корея': 'KR',
    'сингапур': 'SG', 'гонконг': 'HK', 'тайвань': 'TW',
    'иран': 'IR',
    'китай': 'CN', 'индия': 'IN', 'австралия': 'AU',
    'канада': 'CA', 'бразилия': 'BR', 'россия': 'RU',
    'украина': 'UA', 'казахстан': 'KZ', 'сша': 'US',
    'великобритания': 'GB', 'англия': 'GB',
  };

  static const _nameToIso = <String, String>{
    'usa': 'US', 'united states': 'US', 'america': 'US',
    'uk': 'GB', 'britain': 'GB', 'england': 'GB',
    'germany': 'DE', 'deutschland': 'DE', 'france': 'FR',
    'netherlands': 'NL', 'holland': 'NL', 'finland': 'FI',
    'sweden': 'SE', 'norway': 'NO', 'poland': 'PL',
    'italy': 'IT', 'spain': 'ES', 'portugal': 'PT',
    'turkey': 'TR', 'türkiye': 'TR', 'japan': 'JP',
    'korea': 'KR', 'singapore': 'SG', 'hong kong': 'HK',
    'hongkong': 'HK', 'taiwan': 'TW', 'iran': 'IR', 'china': 'CN',
    'india': 'IN', 'australia': 'AU', 'canada': 'CA',
    'brazil': 'BR', 'argentina': 'AR', 'mexico': 'MX',
    'emirates': 'AE', 'uae': 'AE', 'israel': 'IL',
    'russia': 'RU', 'ukraine': 'UA', 'kazakhstan': 'KZ',
    'switzerland': 'CH', 'austria': 'AT', 'belgium': 'BE',
    'czech': 'CZ', 'romania': 'RO', 'hungary': 'HU',
    'bulgaria': 'BG', 'latvia': 'LV', 'lithuania': 'LT',
    'estonia': 'EE', 'moldova': 'MD', 'serbia': 'RS',
    'vietnam': 'VN', 'thailand': 'TH', 'malaysia': 'MY',
    'indonesia': 'ID', 'philippines': 'PH', 'south africa': 'ZA',
  };

  static const namesRu = <String, String>{
    'US': 'США', 'GB': 'Великобритания', 'DE': 'Германия', 'FR': 'Франция',
    'NL': 'Нидерланды', 'FI': 'Финляндия', 'SE': 'Швеция', 'NO': 'Норвегия',
    'PL': 'Польша', 'IT': 'Италия', 'ES': 'Испания', 'PT': 'Португалия',
    'TR': 'Турция', 'JP': 'Япония', 'KR': 'Корея', 'SG': 'Сингапур',
    'HK': 'Гонконг', 'TW': 'Тайвань', 'CN': 'Китай', 'IN': 'Индия',
    'AU': 'Австралия', 'CA': 'Канада', 'BR': 'Бразилия', 'AR': 'Аргентина',
    'MX': 'Мексика', 'AE': 'ОАЭ', 'IL': 'Израиль', 'RU': 'Россия',
    'IR': 'Иран',
    'UA': 'Украина', 'KZ': 'Казахстан', 'CH': 'Швейцария', 'AT': 'Австрия',
    'BE': 'Бельгия', 'CZ': 'Чехия', 'RO': 'Румыния', 'HU': 'Венгрия',
    'BG': 'Болгария', 'LV': 'Латвия', 'LT': 'Литва', 'EE': 'Эстония',
    'MD': 'Молдова', 'RS': 'Сербия', 'VN': 'Вьетнам', 'TH': 'Таиланд',
    'MY': 'Малайзия', 'ID': 'Индонезия', 'PH': 'Филиппины', 'ZA': 'ЮАР',
  };

  static const namesEn = <String, String>{
    'US': 'United States', 'GB': 'United Kingdom', 'DE': 'Germany',
    'FR': 'France', 'NL': 'Netherlands', 'FI': 'Finland', 'SE': 'Sweden',
    'NO': 'Norway', 'PL': 'Poland', 'IT': 'Italy', 'ES': 'Spain',
    'PT': 'Portugal', 'TR': 'Turkey', 'JP': 'Japan', 'KR': 'Korea',
    'SG': 'Singapore', 'HK': 'Hong Kong', 'TW': 'Taiwan', 'CN': 'China',
    'IN': 'India', 'AU': 'Australia', 'CA': 'Canada', 'BR': 'Brazil',
    'AR': 'Argentina', 'MX': 'Mexico', 'AE': 'UAE', 'IL': 'Israel',
    'RU': 'Russia', 'IR': 'Iran', 'UA': 'Ukraine', 'KZ': 'Kazakhstan',
    'CH': 'Switzerland',
    'AT': 'Austria', 'BE': 'Belgium', 'CZ': 'Czechia', 'RO': 'Romania',
    'HU': 'Hungary', 'BG': 'Bulgaria', 'LV': 'Latvia', 'LT': 'Lithuania',
    'EE': 'Estonia', 'MD': 'Moldova', 'RS': 'Serbia', 'VN': 'Vietnam',
    'TH': 'Thailand', 'MY': 'Malaysia', 'ID': 'Indonesia',
    'PH': 'Philippines', 'ZA': 'South Africa',
  };

  static const _validIso = {
    'US', 'GB', 'DE', 'FR', 'NL', 'FI', 'SE', 'NO', 'PL', 'IT', 'ES', 'PT',
    'TR', 'JP', 'KR', 'SG', 'HK', 'TW', 'CN', 'IN', 'AU', 'CA', 'BR', 'AR',
    'MX', 'AE', 'IL', 'RU', 'IR', 'UA', 'KZ', 'CH', 'AT', 'BE', 'CZ', 'RO', 'HU',
    'BG', 'LV', 'LT', 'EE', 'MD', 'RS', 'VN', 'TH', 'MY', 'ID', 'PH', 'ZA',
  };

  static final _regionalFlag = RegExp(
    r'[\u{1F1E6}-\u{1F1FF}]{2}',
    unicode: true,
  );

  /// Name keys longest-first so `ukraine` wins over substring `uk`.
  static final List<MapEntry<String, String>> _nameToIsoLongestFirst = () {
    final entries = _nameToIso.entries.toList()
      ..sort((a, b) => b.key.length.compareTo(a.key.length));
    return entries;
  }();

  static final List<MapEntry<String, String>> _ruNameToIsoLongestFirst = () {
    final entries = _ruNameToIso.entries.toList()
      ..sort((a, b) => b.key.length.compareTo(a.key.length));
    return entries;
  }();

  /// Any regional-indicator pair (🇳🇱 → NL), not only the bundled name map.
  static String? isoFromFlagEmoji(String text) {
    final m = _regionalFlag.firstMatch(text);
    if (m == null) return null;
    final runes = m.group(0)!.runes.toList();
    if (runes.length < 2) return null;
    final a = runes[0] - 0x1F1E6;
    final b = runes[1] - 0x1F1E6;
    if (a < 0 || a > 25 || b < 0 || b > 25) return null;
    return String.fromCharCodes([65 + a, 65 + b]);
  }

  /// True when [needle] appears in [haystack] as a whole word (not a substring).
  static bool _containsWord(String haystack, String needle) {
    if (needle.isEmpty) return false;
    final escaped = RegExp.escape(needle);
    return RegExp(
      '(^|[^a-z0-9])$escaped([^a-z0-9]|\$)',
      caseSensitive: false,
    ).hasMatch(haystack);
  }

  static String? fromName(String name) {
    final text = name.trim();
    if (text.isEmpty) return null;

    final fromFlag = isoFromFlagEmoji(text);
    if (fromFlag != null) return fromFlag;

    for (final e in _emojiToIso.entries) {
      if (text.contains(e.key)) return e.value;
    }

    final bracket = RegExp(r'[\[(]([A-Za-z]{2})[\])]').firstMatch(text);
    if (bracket != null) {
      final code = bracket.group(1)!.toUpperCase();
      if (_validIso.contains(code)) return code;
    }

    // Full country names before 2-letter ISO heuristics (Ukraine vs UK, etc.).
    final lower = text.toLowerCase();
    for (final e in _nameToIsoLongestFirst) {
      if (_containsWord(lower, e.key)) return e.value;
    }
    for (final e in _ruNameToIsoLongestFirst) {
      if (lower.contains(e.key) || text.contains(e.key)) return e.value;
    }

    // Leading token only: "NL Naive", "FI|foo" — not trailing "Singapore IN".
    final leading = RegExp(
      r'^([A-Za-z]{2})(?:[\s\-_/|]|$)',
    ).firstMatch(text);
    if (leading != null) {
      final code = leading.group(1)!.toUpperCase();
      if (_validIso.contains(code)) return code;
    }

    // Glued titles: "NLNaive", "US01". Reject "BESTUS01" (no lowercase → not camel).
    final glued = RegExp(r'^([A-Za-z]{2})(?=[A-Za-z\d])').firstMatch(text);
    if (glued != null) {
      final code = glued.group(1)!.toUpperCase();
      if (_validIso.contains(code)) {
        final rest = text.substring(2);
        if (RegExp(r'^\d').hasMatch(rest) || RegExp(r'[a-z]').hasMatch(rest)) {
          return code;
        }
      }
    }

    return null;
  }

  static String flagEmoji(String iso) {
    final code = iso.toUpperCase();
    if (code.length != 2) return '🌐';
    final a = code.codeUnitAt(0);
    final b = code.codeUnitAt(1);
    if (a < 65 || a > 90 || b < 65 || b > 90) return '🌐';
    return String.fromCharCodes([
      0x1F1E6 + (a - 65),
      0x1F1E6 + (b - 65),
    ]);
  }

  /// True if [text] already embeds a regional-indicator flag emoji.
  static bool containsFlagEmoji(String text) {
    for (final e in _emojiToIso.keys) {
      if (text.contains(e)) return true;
    }
    return RegExp(r'[\u{1F1E6}-\u{1F1FF}]{2}', unicode: true).hasMatch(text);
  }

  /// Title without embedded flag / leading ISO so UI can show one flag only.
  static String displayTitle(String name) {
    var t = name.trim();
    for (final e in _emojiToIso.keys) {
      t = t.replaceAll(e, '');
    }
    t = t.replaceAll(RegExp(r'[\u{1F1E6}-\u{1F1FF}]{2}', unicode: true), '');
    t = t.replaceFirst(RegExp(r'^[\s\-_/|]+'), '');
    // Leading "NL ", "FI|" etc. when we already render a flag column.
    final iso = fromName(name);
    if (iso != null) {
      t = t.replaceFirst(
        RegExp('^${RegExp.escape(iso)}(?:[\\s\\-_/|]+|\$)', caseSensitive: false),
        '',
      );
    }
    t = t.trim();
    return t.isEmpty ? name.trim() : t;
  }

  static String localizedName(String iso, {required bool russian}) {
    final code = iso.toUpperCase();
    return (russian ? namesRu : namesEn)[code] ?? code;
  }
}

enum CountryLabelMode {
  /// Flag only
  flag,

  /// Flag + ISO (FI)
  code,

  /// Flag + full name (Финляндия)
  name,
}

extension CountryLabelModeX on CountryLabelMode {
  String get prefsValue => name;

  static CountryLabelMode fromPrefs(String? raw) =>
      CountryLabelMode.values.firstWhere(
        (e) => e.name == raw,
        orElse: () => CountryLabelMode.name,
      );
}
