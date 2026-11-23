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
  ///
  /// Plain scan instead of `RegExp` per dictionary entry: `fromName` used to
  /// compile ~60 fresh patterns on every call, and it runs once per visible row
  /// on every rebuild (`Profile.countryCode`).
  static bool _containsWord(String haystack, String needle) {
    if (needle.isEmpty) return false;
    var from = 0;
    while (true) {
      final i = haystack.indexOf(needle, from);
      if (i < 0) return false;
      final before = i == 0 ? -1 : haystack.codeUnitAt(i - 1);
      final afterIdx = i + needle.length;
      final after = afterIdx >= haystack.length
          ? -1
          : haystack.codeUnitAt(afterIdx);
      if (!_isWordUnit(before) && !_isWordUnit(after)) return true;
      from = i + 1;
    }
  }

  /// Lowercase a–z / 0–9 (the haystack is already lowercased).
  static bool _isWordUnit(int c) =>
      (c >= 0x30 && c <= 0x39) || (c >= 0x61 && c <= 0x7a);

  static final _bracketIso = RegExp(r'[\[(]([A-Za-z]{2})[\])]');
  static final _leadingIso = RegExp(r'^([A-Za-z]{2})(?:[\s\-_/|]|$)');
  static final _gluedIso = RegExp(r'^([A-Za-z]{2})(?=[A-Za-z\d])');
  static final _digitStart = RegExp(r'^\d');
  static final _lowerStart = RegExp(r'[a-z]');

  /// Memoised so repeated builds do not re-walk the name dictionaries.
  static final _fromNameCache = <String, String?>{};

  static String? fromName(String name) {
    final key = name.trim();
    if (key.isEmpty) return null;
    if (_fromNameCache.containsKey(key)) return _fromNameCache[key];
    final iso = _resolveName(key);
    if (_fromNameCache.length >= 4096) _fromNameCache.clear();
    _fromNameCache[key] = iso;
    return iso;
  }

  static String? _resolveName(String text) {

    final fromFlag = isoFromFlagEmoji(text);
    if (fromFlag != null) return fromFlag;

    for (final e in _emojiToIso.entries) {
      if (text.contains(e.key)) return e.value;
    }

    final bracket = _bracketIso.firstMatch(text);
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
    final leading = _leadingIso.firstMatch(text);
    if (leading != null) {
      final code = leading.group(1)!.toUpperCase();
      if (_validIso.contains(code)) return code;
    }

    // Glued titles: "NLNaive", "US01". Reject "BESTUS01" (no lowercase → not camel).
    final glued = _gluedIso.firstMatch(text);
    if (glued != null) {
      final code = glued.group(1)!.toUpperCase();
      if (_validIso.contains(code)) {
        final rest = text.substring(2);
        if (_digitStart.hasMatch(rest) || _lowerStart.hasMatch(rest)) {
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
  static final _flagPairRe = RegExp(
    r'[\u{1F1E6}-\u{1F1FF}]{2}',
    unicode: true,
  );
  static final _leadingJunkRe = RegExp(r'^[\s\-_/|·•]+');
  // `·` and `•` matter: panels write "🇳🇱 NL · Amsterdam", and leaving
  // the dot behind showed a dangling "· Amsterdam" once the flag and the
  // ISO code were stripped.
  static const _isoSeparators = r' \t\n\r\f\v-_/|·•';

  /// `DisplayLabels.node` runs this for every visible row on every rebuild;
  /// memoise it instead of re-scanning ~50 emoji entries each time.
  static final _displayTitleCache = <String, String>{};

  static String displayTitle(String name) {
    final hit = _displayTitleCache[name];
    if (hit != null) return hit;
    final out = _displayTitleUncached(name);
    if (_displayTitleCache.length >= 4096) _displayTitleCache.clear();
    _displayTitleCache[name] = out;
    return out;
  }

  static String _displayTitleUncached(String name) {
    var t = name.trim();
    // All bundled emoji keys are regional-indicator pairs, so one pass covers
    // them; the per-key loop only guards against an exotic single key.
    if (_flagPairRe.hasMatch(t)) {
      for (final e in _emojiToIso.keys) {
        if (t.contains(e)) t = t.replaceAll(e, '');
      }
      t = t.replaceAll(_flagPairRe, '');
    }
    t = t.replaceFirst(_leadingJunkRe, '');
    // Leading "NL ", "FI|" etc. when we already render a flag column.
    final iso = fromName(name);
    if (iso != null && t.length >= 2 && t.substring(0, 2).toUpperCase() == iso) {
      if (t.length == 2) {
        t = '';
      } else if (_isoSeparators.contains(t[2])) {
        var i = 2;
        while (i < t.length && _isoSeparators.contains(t[i])) {
          i++;
        }
        t = t.substring(i);
      }
    }
    t = t.trim();
    return t.isEmpty ? name.trim() : t;
  }

  static String localizedName(String iso, {required bool russian}) {
    final code = iso.toUpperCase();
    return (russian ? namesRu : namesEn)[code] ?? code;
  }

  static final _sortedRu = namesRu.keys.toList()..sort();
  static final _sortedEn = namesEn.keys.toList()..sort();

  /// Cached, sorted ISO list for country pickers. Callers used to copy and sort
  /// the whole table inside `build()`, i.e. on every notification.
  static List<String> sortedCodes({required bool russian}) =>
      russian ? _sortedRu : _sortedEn;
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
