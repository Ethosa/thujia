import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:vpn_mastery/features/settings/app_picker_page.dart';
import 'package:vpn_mastery/features/settings/geodata_settings_panel.dart';
import 'package:vpn_mastery/l10n/app_strings.dart';
import 'package:vpn_mastery/platform/host.dart';
import 'package:vpn_mastery/services/app_bypass.dart';
import 'package:vpn_mastery/services/app_state.dart';
import 'package:vpn_mastery/services/geodata_catalog.dart';
import 'package:vpn_mastery/services/russian_service_routes.dart';
import 'package:vpn_mastery/widgets/app_page_route.dart';
import 'package:vpn_mastery/widgets/desktop_narrow.dart';
import 'package:vpn_mastery/widgets/settings_group.dart';
import 'package:vpn_mastery/widgets/ui_feedback.dart';

class BypassSettingsPage extends StatelessWidget {
  const BypassSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final t = state.t;

    return Scaffold(
      appBar: chromeAppBar(context, title: t.settingsBypass),
      body: DesktopSettingsView(
        cards: [
          SettingsGroup(
            title: t.protection,
            icon: Icons.shield_rounded,
            children: [
              SwitchListTile(
                title: Text(t.adblock),
                subtitle: Text(
                  state.domainRoutingSupported
                      ? t.adblockHint
                      : t.adblockHintNativeTun,
                ),
                value: state.adblockEnabled,
                onChanged: state.domainRoutingSupported
                    ? state.setAdblockEnabled
                    : null,
              ),
            ],
          ),
          SettingsGroup(
            title: t.geodataTitle,
            subtitle: t.geodataHintShort,
            icon: Icons.map_rounded,
            children: [
              GeodataSettingsPanel(
                state: state,
                onImportFile: () => _importGeodataFile(context, state, t),
                onImportUrl: () => _importGeodataUrl(context, state, t),
                onDownloadXray: () => _downloadXrayGeodata(context, state, t),
              ),
            ],
          ),
          SettingsGroup(
            title: t.appBypassHint,
            icon: Icons.alt_route_rounded,
            children: [
              RadioListTile<AppBypassMode>(
                title: Text(t.appBypassOff),
                value: AppBypassMode.off,
                groupValue: state.bypassMode,
                onChanged: (v) {
                  if (v != null) state.setBypassMode(v);
                },
              ),
              RadioListTile<AppBypassMode>(
                title: Text(t.appBypassExclude),
                value: AppBypassMode.exclude,
                groupValue: state.bypassMode,
                onChanged: (v) {
                  if (v != null) state.setBypassMode(v);
                },
              ),
              RadioListTile<AppBypassMode>(
                title: Text(t.appBypassInclude),
                value: AppBypassMode.include,
                groupValue: state.bypassMode,
                onChanged: (v) {
                  if (v != null) state.setBypassMode(v);
                },
              ),
              ListTile(
                leading: const SettingsLeadingIcon(Icons.apps_rounded),
                title: Text(
                  isWindowsHost ? t.appBypassPickWindows : t.appBypassPick,
                ),
                subtitle: Text(t.appsSelected(state.bypassPackages.length)),
                trailing: const Icon(Icons.chevron_right_rounded),
                enabled: state.bypassMode != AppBypassMode.off,
                onTap: state.bypassMode == AppBypassMode.off
                    ? null
                    : () {
                        openAppPage(context, const AppPickerPage());
                      },
              ),
              ListTile(
                leading: const SettingsLeadingIcon(Icons.dns_rounded),
                title: Text(t.bypassHosts),
                subtitle: Text(
                  state.bypassHosts.isEmpty
                      ? t.bypassHostsHint
                      : t.hostsSelected(state.bypassHosts.length),
                  maxLines: 2,
                ),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => _editHosts(context, state, t),
              ),
              SwitchListTile(
                title: Text(t.isRu ? 'Банки и госуслуги напрямую' : 'Banks and public services direct'),
                subtitle: Text(t.isRu
                    ? 'По выбору. ${russianServiceDomains.length} доменов. ${state.domainRoutingSupported ? 'Нажмите для просмотра.' : 'Текущее ядро не поддерживает маршрутизацию доменов.'}'
                    : 'Optional. ${russianServiceDomains.length} domains. ${state.domainRoutingSupported ? 'Tap to review.' : 'Current core does not support domain routing.'}'),
                value: state.russianServicesDirect,
                onChanged: (value) async {
                        if (value) {
                          final accepted = await showDialog<bool>(
                            context: context,
                            builder: (ctx) => AlertDialog(
                              title: Text(t.isRu ? 'Прямые домены' : 'Direct domains'),
                              content: SingleChildScrollView(child: SelectableText(russianServiceDomains.join('\n'))),
                              actions: [
                                TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(t.cancel)),
                                FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(t.save)),
                              ],
                            ),
                          );
                          if (accepted != true) return;
                        }
                        await state.setRussianServicesDirect(value);
                      },
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _editHosts(
    BuildContext context,
    AppState state,
    AppStrings t,
  ) async {
    final controller = TextEditingController(
      text: state.bypassHosts.join('\n'),
    );
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(t.bypassHosts),
        content: SizedBox(
          width: 420,
          child: TextField(
            controller: controller,
            autofocus: true,
            minLines: 8,
            maxLines: 16,
            decoration: InputDecoration(
              hintText: t.bypassHostsPlaceholder,
              helperText: t.bypassHostsHint,
              helperMaxLines: 4,
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(MaterialLocalizations.of(ctx).cancelButtonLabel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(t.save),
          ),
        ],
      ),
    );
    if (ok == true) {
      await state.setBypassHosts(controller.text.split(RegExp(r'[\r\n]+')));
    }
    controller.dispose();
  }

  Future<void> _downloadXrayGeodata(
    BuildContext context,
    AppState state,
    AppStrings t,
  ) async {
    try {
      final kinds = await state.downloadBundledXrayDat();
      if (!context.mounted) return;
      showAppSnack(
        context,
        t.geodataDownloadOk(kinds.map((k) => k.fileName).toList()),
      );
    } on GeodataImportException catch (e) {
      if (!context.mounted) return;
      showAppSnack(context, t.geodataImportFailed(e.message));
    } catch (e) {
      if (!context.mounted) return;
      showAppSnack(context, t.geodataImportFailed(errorMessage(e, t)));
    }
  }

  Future<void> _importGeodataFile(
    BuildContext context,
    AppState state,
    AppStrings t,
  ) async {
    try {
      final kind = await state.importGeodataFromPicker();
      if (!context.mounted) return;
      showAppSnack(context, t.geodataImportOk(state.geodataImportLabel(kind)));
    } on GeodataImportException catch (e) {
      if (e.message == 'cancelled') return;
      if (!context.mounted) return;
      showAppSnack(context, t.geodataImportFailed(e.message));
    } catch (e) {
      if (!context.mounted) return;
      showAppSnack(context, t.geodataImportFailed(errorMessage(e, t)));
    }
  }

  Future<void> _importGeodataUrl(
    BuildContext context,
    AppState state,
    AppStrings t,
  ) async {
    final controller = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(t.geodataImportUrl),
        content: SizedBox(
          width: 420,
          child: TextField(
            controller: controller,
            autofocus: true,
            minLines: 1,
            maxLines: 3,
            decoration: InputDecoration(
              labelText: t.subscriptionUrl,
              hintText: t.geodataImportUrlHint,
              suffixIcon: IconButton(
                tooltip: t.importLink,
                icon: const Icon(Icons.content_paste_rounded),
                onPressed: () async {
                  final data = await Clipboard.getData(Clipboard.kTextPlain);
                  if (data?.text != null) {
                    controller.text = data!.text!.trim();
                  }
                },
              ),
            ),
            keyboardType: TextInputType.url,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(MaterialLocalizations.of(ctx).cancelButtonLabel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(t.geodataImportUrl),
          ),
        ],
      ),
    );
    if (ok != true) {
      controller.dispose();
      return;
    }
    final url = controller.text.trim();
    controller.dispose();
    if (url.isEmpty) return;
    try {
      final kind = await state.importGeodataFromUrl(url);
      if (!context.mounted) return;
      showAppSnack(context, t.geodataImportOk(state.geodataImportLabel(kind)));
    } on GeodataImportException catch (e) {
      if (!context.mounted) return;
      showAppSnack(context, t.geodataImportFailed(e.message));
    } catch (e) {
      if (!context.mounted) return;
      showAppSnack(context, t.geodataImportFailed(errorMessage(e, t)));
    }
  }
}
