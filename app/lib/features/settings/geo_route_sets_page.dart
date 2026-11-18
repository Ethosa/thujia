import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';
import 'package:vpn_mastery/l10n/app_strings.dart';
import 'package:vpn_mastery/services/app_state.dart';
import 'package:vpn_mastery/services/geo_route.dart';
import 'package:vpn_mastery/utils/country_code.dart';
import 'package:vpn_mastery/widgets/country_flag_icon.dart';
import 'package:vpn_mastery/widgets/desktop_narrow.dart';
import 'package:vpn_mastery/widgets/settings_group.dart';

class GeoRouteSetsPage extends StatelessWidget {
  const GeoRouteSetsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final t = state.t;
    final ru = t.isRu;

    return Scaffold(
      appBar: chromeAppBar(
        context,
        title: t.geoRouteManage,
        actions: [
          IconButton(
            tooltip: t.geoRouteAdd,
            onPressed: () => _editSet(context, state, t, null),
            icon: const Icon(Icons.add_rounded),
          ),
        ],
      ),
      body: DesktopSettingsView(
        cards: [
          SettingsGroup(
            title: t.geoRoute,
            subtitle: t.geoRouteManageHint,
            icon: Icons.public_rounded,
            children: [
              for (final set in state.geoRouteSets)
                ListTile(
                  leading: CountryFlagIcon(iso: set.iso, size: 28, radius: 6),
                  title: Text(set.label(russian: ru)),
                  subtitle: Text(
                    set.domains.isEmpty
                        ? t.geoRouteEmpty
                        : t.domainsCount(set.domains.length),
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => _editSet(context, state, t, set),
                ),
            ],
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _editSet(context, state, t, null),
        icon: const Icon(Icons.add_rounded),
        label: Text(t.geoRouteAdd),
      ),
    );
  }

  Future<void> _editSet(
    BuildContext context,
    AppState state,
    AppStrings t,
    GeoRouteSet? existing,
  ) async {
    final ru = t.isRu;
    final isNew = existing == null;
    final nameCtrl = TextEditingController(
      text: existing?.label(russian: ru) ?? '',
    );
    final domainsCtrl = TextEditingController(
      text: (existing?.domains ?? const []).join('\n'),
    );
    var iso = existing?.iso;
    final builtin = existing?.builtin ?? false;

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setLocal) {
            return AlertDialog(
              title: Text(isNew ? t.geoRouteAdd : t.geoRouteEdit),
              content: SizedBox(
                width: 440,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TextField(
                        controller: nameCtrl,
                        decoration: InputDecoration(labelText: t.geoRouteName),
                        textCapitalization: TextCapitalization.sentences,
                      ),
                      const SizedBox(height: 12),
                      InputDecorator(
                        decoration: InputDecoration(
                          labelText: t.geoRouteCountry,
                          border: const OutlineInputBorder(),
                        ),
                        child: DropdownButtonHideUnderline(
                          child: DropdownButton<String?>(
                            isExpanded: true,
                            value: iso,
                            hint: Text(t.geoRouteOff),
                            items: [
                              DropdownMenuItem<String?>(
                                value: null,
                                child: Text(t.geoRouteOff),
                              ),
                              for (final code
                                  in CountryCode.namesRu.keys.toList()..sort())
                                DropdownMenuItem<String?>(
                                  value: code,
                                  child: Row(
                                    children: [
                                      CountryFlagIcon(
                                        iso: code,
                                        size: 20,
                                        radius: 4,
                                      ),
                                      const SizedBox(width: 10),
                                      Text(
                                        CountryCode.localizedName(
                                          code,
                                          russian: ru,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                            ],
                            onChanged: (v) => setLocal(() => iso = v),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: domainsCtrl,
                        minLines: 8,
                        maxLines: 16,
                        decoration: InputDecoration(
                          labelText: t.geoRouteDomains,
                          hintText: t.geoRouteDomainsHint,
                          alignLabelWithHint: true,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              actions: [
                if (!isNew && builtin)
                  TextButton(
                    onPressed: () async {
                      await state.resetGeoRouteSet(existing.id);
                      if (ctx.mounted) Navigator.pop(ctx, false);
                    },
                    child: Text(t.geoRouteReset),
                  ),
                if (!isNew && !builtin)
                  TextButton(
                    onPressed: () async {
                      await state.deleteGeoRouteSet(existing.id);
                      if (ctx.mounted) Navigator.pop(ctx, false);
                    },
                    child: Text(t.geoRouteDelete),
                  ),
                TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: Text(MaterialLocalizations.of(ctx).cancelButtonLabel),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: Text(t.save),
                ),
              ],
            );
          },
        );
      },
    );

    if (saved == true) {
      final name = nameCtrl.text.trim();
      if (name.isNotEmpty) {
        final domains = BypassHostLists.normalizeDomainLines(
          domainsCtrl.text.split(RegExp(r'[\r\n]+')),
        );
        final id = existing?.id ??
            'custom-${const Uuid().v4().replaceAll('-', '').substring(0, 10)}';
        final set = GeoRouteSet(
          id: id,
          iso: iso,
          nameRu: existing?.builtin == true
              ? (ru ? name : existing!.nameRu)
              : name,
          nameEn: existing?.builtin == true
              ? (ru ? existing!.nameEn : name)
              : name,
          domains: domains,
          builtin: existing?.builtin ?? false,
        );
        await state.upsertGeoRouteSet(set);
      }
    }
    nameCtrl.dispose();
    domainsCtrl.dispose();
  }
}
