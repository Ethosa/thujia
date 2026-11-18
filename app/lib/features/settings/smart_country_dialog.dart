import 'package:flutter/material.dart';
import 'package:vpn_mastery/services/app_state.dart';
import 'package:vpn_mastery/services/smart_connect/preferences.dart';
import 'package:vpn_mastery/utils/country_code.dart';

Future<bool> showSmartCountryDialog(
  BuildContext context,
  AppState state,
) async {
  var mode = state.smartCountryMode ?? SmartCountryMode.exclude;
  final selected = {...state.smartCountries};
  final countries = <String>{
    for (final p in state.profiles)
      if (p.countryCode != null) p.countryCode!,
  }.toList()..sort();
  final unknown = state.profiles.where((p) => p.countryCode == null).length;
  final saved = await showDialog<bool>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setDialogState) => AlertDialog(
        title: Text(
          state.t.isRu
              ? 'Страны умного подключения'
              : 'Smart connection countries',
        ),
        content: SizedBox(
          width: 430,
          height: 420,
          child: Column(
            children: [
              DropdownButtonFormField<SmartCountryMode>(
                initialValue: mode,
                decoration: InputDecoration(
                  labelText: state.t.isRu ? 'Правило выбора' : 'Selection rule',
                ),
                items: [
                  DropdownMenuItem(
                    value: SmartCountryMode.prefer,
                    child: Text(
                      state.t.isRu
                          ? 'Предпочитать выбранные'
                          : 'Prefer selected',
                    ),
                  ),
                  DropdownMenuItem(
                    value: SmartCountryMode.only,
                    child: Text(
                      state.t.isRu ? 'Только выбранные' : 'Only selected',
                    ),
                  ),
                  DropdownMenuItem(
                    value: SmartCountryMode.exclude,
                    child: Text(
                      state.t.isRu ? 'Исключить выбранные' : 'Exclude selected',
                    ),
                  ),
                ],
                onChanged: (value) {
                  if (value != null) setDialogState(() => mode = value);
                },
              ),
              const SizedBox(height: 8),
              Text(
                state.t.isRu
                    ? 'Серверов без определённой страны: $unknown. В режиме «Только выбранные» они не используются.'
                    : '$unknown servers have unknown country. Only selected excludes them.',
              ),
              Expanded(
                child: ListView(
                  children: [
                    for (final code in countries)
                      CheckboxListTile(
                        dense: true,
                        title: Text(
                          '${CountryCode.flagEmoji(code)} ${CountryCode.localizedName(code, russian: state.t.isRu)}',
                        ),
                        value: selected.contains(code),
                        onChanged: (value) => setDialogState(() {
                          if (value == true) {
                            selected.add(code);
                          } else {
                            selected.remove(code);
                          }
                        }),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(state.t.isRu ? 'Отмена' : 'Cancel'),
          ),
          FilledButton(
            onPressed: mode == SmartCountryMode.only && selected.isEmpty
                ? null
                : () => Navigator.pop(context, true),
            child: Text(state.t.isRu ? 'Сохранить' : 'Save'),
          ),
        ],
      ),
    ),
  );
  if (saved != true) return false;
  await state.setSmartCountryPolicy(mode, selected);
  return true;
}
