# -*- coding: utf-8 -*-
from pathlib import Path
import re

root = Path(__file__).resolve().parent
state_path = root / 'lib/services/app_state.dart'
st = state_path.read_text(encoding='utf-8')

if 'createLocalSubscription' not in st:
    st = st.replace(
        '    if (sub == null) return;\n    busy = true;\n    notifyListeners();\n    try {\n      final body = await _fetcher.fetch(sub.url);',
        '    if (sub == null) return;\n    if (sub.isLocal) return;\n    busy = true;\n    notifyListeners();\n    try {\n      final body = await _fetcher.fetch(sub.url);',
        1,
    )

    old_add = (
        '  Future<void> addSubscription(String url, {String? name}) async {\n'
        '    final trimmed = url.trim();\n'
        '    if (trimmed.isEmpty) throw Exception(t.pasteUrlHint);\n'
        '    busy = true;\n'
        '    lastError = null;\n'
        '    notifyListeners();\n'
        '    try {\n'
        '      final body = await _fetcher.fetch(trimmed);\n'
        '      final parsed = SubscriptionParser.parse(body);\n'
        '      if (parsed.isEmpty) throw Exception(t.noNodes);'
    )
    new_add = (
        '  Future<void> addSubscription(String url, {String? name}) async {\n'
        '    final trimmed = url.trim();\n'
        '    if (trimmed.isEmpty) throw Exception(t.pasteUrlHint);\n'
        '    if (!_looksLikeRemoteUrl(trimmed)) {\n'
        '      await importShareLinks(trimmed, name: name);\n'
        '      return;\n'
        '    }\n'
        '    busy = true;\n'
        '    lastError = null;\n'
        '    notifyListeners();\n'
        '    try {\n'
        '      final body = await _fetcher.fetch(trimmed);\n'
        '      final parsed = SubscriptionParser.parse(body);\n'
        '      if (parsed.isEmpty) throw Exception(t.noNodes);'
    )
    if old_add not in st:
        raise SystemExit('addSubscription not found')
    st = st.replace(old_add, new_add, 1)

    methods = r'''
  bool _looksLikeRemoteUrl(String text) {
    final lower = text.trim().toLowerCase();
    return lower.startsWith('http://') || lower.startsWith('https://');
  }

  Future<void> createLocalSubscription({String? name}) async {
    final sub = Subscription(
      id: _uuid.v4(),
      name: (name != null && name.trim().isNotEmpty)
          ? name.trim()
          : (locale == AppLocale.ru ? 'Моя подписка' : 'My subscription'),
      url: 'local:${_uuid.v4()}',
      profiles: const [],
      updatedAt: DateTime.now(),
      isLocal: true,
    );
    subscriptions = [...subscriptions, sub];
    activeSubscriptionId = sub.id;
    pings.clear();
    countryFilter = null;
    _fixSelection();
    await _save();
    notifyListeners();
  }

  Future<int> importShareLinks(String raw, {String? name, String? intoId}) async {
    final parsed = SubscriptionParser.parse(raw);
    if (parsed.isEmpty) throw Exception(t.noNodes);
    busy = true;
    notifyListeners();
    try {
      Subscription? target;
      if (intoId != null) {
        target = subscriptions.where((s) => s.id == intoId).firstOrNull;
      }
      if (target == null) {
        target = Subscription(
          id: _uuid.v4(),
          name: (name != null && name.trim().isNotEmpty)
              ? name.trim()
              : (locale == AppLocale.ru ? 'Импорт' : 'Import'),
          url: 'local:${_uuid.v4()}',
          profiles: parsed,
          updatedAt: DateTime.now(),
          isLocal: true,
        );
        subscriptions = [...subscriptions, target];
      } else {
        final existing = <String>{
          for (final p in target.profiles) (p.rawUri ?? p.id),
        };
        final merged = [...target.profiles];
        for (final p in parsed) {
          final key = p.rawUri ?? p.id;
          if (!existing.contains(key)) {
            merged.add(p);
            existing.add(key);
          }
        }
        target.profiles = merged;
        target.updatedAt = DateTime.now();
        target.isLocal = true;
      }
      activeSubscriptionId = target.id;
      pings.clear();
      countryFilter = null;
      _fixSelection();
      await _save();
      if (autoPing) unawaited(pingServers());
      return parsed.length;
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<void> removeProfileFromSubscription(String subId, String profileId) async {
    final sub = subscriptions.where((s) => s.id == subId).firstOrNull;
    if (sub == null) return;
    sub.profiles = sub.profiles.where((p) => p.id != profileId).toList();
    sub.updatedAt = DateTime.now();
    if (selectedProfileId == profileId) {
      selectedProfileId = sub.profiles.isEmpty ? null : sub.profiles.first.id;
    }
    await _save();
    notifyListeners();
  }

'''
    if 'Future<void> switchSubscription(String id) async {' not in st:
        raise SystemExit('switchSubscription missing')
    st = st.replace(
        '  Future<void> switchSubscription(String id) async {',
        methods + '  Future<void> switchSubscription(String id) async {',
        1,
    )

    old_c = (
        '  Future<void> connect() async {\n'
        '    final profile = selectedProfile;\n'
        '    if (profile == null) throw Exception(t.noNodeSelected);\n'
        '    lastError = null;\n'
        '    vpnStatus = VpnUiStatus.connecting;'
    )
    new_c = (
        '  Future<void> connect() async {\n'
        '    final profile = selectedProfile;\n'
        '    if (profile == null) throw Exception(t.noNodeSelected);\n'
        '    if (profile.protocol == ProxyProtocol.unknown) {\n'
        '      throw Exception(t.unsupportedProtocol);\n'
        '    }\n'
        '    lastError = null;\n'
        '    vpnStatus = VpnUiStatus.connecting;'
    )
    if old_c not in st:
        raise SystemExit('connect block missing')
    st = st.replace(old_c, new_c, 1)
    state_path.write_text(st, encoding='utf-8')
    print('app_state ok')
else:
    print('app_state skip')

# home
home = root / 'lib/features/home/home_page.dart'
ht = home.read_text(encoding='utf-8')
if 'CountryCode.flagEmoji' not in ht:
    if 'country_code.dart' not in ht:
        ht = ht.replace(
            "import 'package:vpn_mastery/services/app_state.dart';",
            "import 'package:vpn_mastery/services/app_state.dart';\n"
            "import 'package:vpn_mastery/utils/country_code.dart';",
            1,
        )
    m = re.search(r't\.(nodes\w+)\(visible\.length\)', ht)
    if not m:
        raise SystemExit('nodes fn missing')
    nodes_fn = m.group(1)

    pattern = re.compile(
        r'            if \(hasFilters\)\n'
        r'              compact\n'
        r'                  \? Padding\([\s\S]*?'
        r'                  : _FilterChipRows\(state: state, t: t\),\n'
        r'            Padding\(\n'
        r'              padding: EdgeInsets\.fromLTRB\(16, compact \? 6 : 8, 16, 6\),\n'
        r'              child: Align\(\n'
        r'                alignment: Alignment\.centerLeft,\n'
        r'                child: Text\(\n'
        r'                  t\.' + nodes_fn + r'\(visible\.length\),\n'
        r'                  style: theme\.textTheme\.titleMedium,\n'
        r'                \),\n'
        r'              \),\n'
        r'            \),',
    )
    replacement = f'''            if (hasFilters && !compact) _FilterChipRows(state: state, t: t),
            Padding(
              padding: EdgeInsets.fromLTRB(16, compact ? 4 : 8, 16, compact ? 4 : 6),
              child: compact
                  ? Row(
                      children: [
                        if (hasFilters)
                          OutlinedButton.icon(
                            onPressed: () => _openFiltersSheet(context, state),
                            icon: const Icon(Icons.tune_rounded, size: 18),
                            label: Text(_filtersButtonLabel(state, t)),
                            style: OutlinedButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 10),
                            ),
                          ),
                        if (hasFilters) const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            t.{nodes_fn}(visible.length),
                            style: theme.textTheme.titleMedium,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    )
                  : Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        t.{nodes_fn}(visible.length),
                        style: theme.textTheme.titleMedium,
                      ),
                    ),
            ),'''
    ht2, n = pattern.subn(replacement, ht, count=1)
    if n != 1:
        raise SystemExit(f'filters replace n={n}')
    ht = ht2

    old_row = (
        '              Icon(\n'
        '                selected\n'
        '                    ? Icons.radio_button_checked\n'
        '                    : Icons.radio_button_off,\n'
        '                color:\n'
        '                    selected ? theme.colorScheme.primary : Colors.white38,\n'
        '                size: 22,\n'
        '              ),\n'
        '              const SizedBox(width: 10),\n'
        '              Expanded(\n'
        '                child: compact\n'
        '                    ? Text(\n'
        '                        profile.name,'
    )
    new_row = (
        '              Icon(\n'
        '                selected\n'
        '                    ? Icons.radio_button_checked\n'
        '                    : Icons.radio_button_off,\n'
        '                color:\n'
        '                    selected ? theme.colorScheme.primary : Colors.white38,\n'
        '                size: 22,\n'
        '              ),\n'
        '              const SizedBox(width: 8),\n'
        '              Text(\n'
        "                profile.countryCode == null\n"
        "                    ? '🌐'\n"
        '                    : CountryCode.flagEmoji(profile.countryCode!),\n'
        '                style: const TextStyle(fontSize: 18),\n'
        '              ),\n'
        '              const SizedBox(width: 8),\n'
        '              Expanded(\n'
        '                child: compact\n'
        '                    ? Text(\n'
        '                        profile.name,'
    )
    if old_row not in ht:
        raise SystemExit('row not found')
    ht = ht.replace(old_row, new_row, 1)

    hero_pat = re.compile(
        r'          SizedBox\(height: compact \? 6 : 8\),\n'
        r'          Text\(\n'
        r'            profile\?\.name \?\? t\.(\w+),\n'
        r'            maxLines: 1,\n'
        r'            overflow: TextOverflow\.ellipsis,\n'
        r'            style: \(compact\n'
        r'                    \? theme\.textTheme\.titleLarge\n'
        r'                    : theme\.textTheme\.headlineSmall\)\n'
        r'                \?\.copyWith\(fontWeight: FontWeight\.w700\),\n'
        r'          \),',
    )

    def hero_repl(m):
        key = m.group(1)
        return (
            '          SizedBox(height: compact ? 6 : 8),\n'
            '          Row(\n'
            '            children: [\n'
            '              if (profile?.countryCode != null) ...[\n'
            '                Text(\n'
            '                  CountryCode.flagEmoji(profile!.countryCode!),\n'
            '                  style: const TextStyle(fontSize: 22),\n'
            '                ),\n'
            '                const SizedBox(width: 8),\n'
            '              ],\n'
            '              Expanded(\n'
            '                child: Text(\n'
            f'                  profile?.name ?? t.{key},\n'
            '                  maxLines: 1,\n'
            '                  overflow: TextOverflow.ellipsis,\n'
            '                  style: (compact\n'
            '                          ? theme.textTheme.titleLarge\n'
            '                          : theme.textTheme.headlineSmall)\n'
            '                      ?.copyWith(fontWeight: FontWeight.w700),\n'
            '                ),\n'
            '              ),\n'
            '            ],\n'
            '          ),'
        )

    ht2, n = hero_pat.subn(hero_repl, ht, count=1)
    print('hero patched', n)
    ht = ht2
    home.write_text(ht, encoding='utf-8')
    print('home ok')
else:
    print('home skip')

print('done')
