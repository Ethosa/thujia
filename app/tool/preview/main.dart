// Design preview harness — renders the real screens with seeded data so the
// look can be reviewed (and screenshotted) without a phone or a subscription.
//
//   flutter build windows --debug -t tool/preview/main.dart
//   build/windows/x64/runner/Debug/thujia.exe
//
// Environment:
//   PREVIEW_SCREEN  home | dashboard | settings | subscriptions | display
//   PREVIEW_THEME   dark | light
//   PREVIEW_SHELL   mobile (default, forces Android) | desktop (real shell)
//   PREVIEW_PALETTE indigo (default) | forest | ocean | ember | slate | sand
//   PREVIEW_OPEN_PALETTE  1 opens the desktop command palette after start

import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:vpn_mastery/features/dashboard/dashboard_page.dart';
import 'package:vpn_mastery/features/desktop/desktop_nav.dart';
import 'package:vpn_mastery/features/desktop/desktop_shell.dart';
import 'package:vpn_mastery/features/home/home_page.dart';
import 'package:vpn_mastery/platform/desktop_tun_engine.dart';
import 'package:vpn_mastery/platform/libbox_bridge.dart';
import 'package:vpn_mastery/features/settings/connection_settings_page.dart';
import 'package:vpn_mastery/features/settings/core_inventory_page.dart';
import 'package:vpn_mastery/features/settings/diagnostics_page.dart';
import 'package:vpn_mastery/features/settings/display_settings_page.dart';
import 'package:vpn_mastery/features/settings/settings_page.dart';
import 'package:vpn_mastery/features/subscriptions/subscriptions_page.dart';
import 'package:vpn_mastery/features/subscription/subscription_userinfo.dart';
import 'package:vpn_mastery/features/vpn/core_router.dart';
import 'package:vpn_mastery/models/profile.dart';
import 'package:vpn_mastery/models/session_record.dart';
import 'package:vpn_mastery/models/subscription.dart';
import 'package:vpn_mastery/models/traffic_tick.dart';
import 'package:vpn_mastery/services/app_state.dart';
import 'package:vpn_mastery/services/core_info.dart';
import 'package:vpn_mastery/theme/app_theme.dart';
import 'package:vpn_mastery/theme/app_palette.dart';

/// Marker colour around the phone frame so the capture script can crop it.
const previewPhoneMarker = Color(0xFFFF00FF);

/// Logical size of the phone viewport used for mobile screenshots.
const previewPhoneSize = Size(390, 844);


void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final shell = Platform.environment['PREVIEW_SHELL'] ?? 'mobile';
  if (shell != 'desktop') {
    // Phone layout on the desktop preview.
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
  }
  final screen = Platform.environment['PREVIEW_SCREEN'] ?? 'home';
  final dark = (Platform.environment['PREVIEW_THEME'] ?? 'dark') != 'light';
  final palette = AppPalette.values.firstWhere(
    (p) => p.name == (Platform.environment['PREVIEW_PALETTE'] ?? 'indigo'),
    orElse: () => AppPalette.indigo,
  );
  if (Platform.environment['PREVIEW_OPEN_PALETTE'] == '1') {
    Timer(const Duration(milliseconds: 1200), DesktopNavDispatch.openPalette);
  }
  runApp(
    PreviewApp(
      state: seedState(),
      screen: screen,
      dark: dark,
      desktop: shell == 'desktop',
      palette: palette,
    ),
  );
}

Profile _profile(
  String name,
  ProxyProtocol protocol,
  int ping,
  String transport,
) {
  return Profile(
    id: name,
    name: name,
    protocol: protocol,
    server: 'edge.example.net',
    serverPort: 443,
    outbound: {
      'type': protocol.name,
      'server': 'edge.example.net',
      'server_port': 443,
      if (transport != 'tcp')
        'transport': {'type': transport},
    },
  );
}

/// Samples for PREVIEW_SCREEN=cores: one healthy, one drifted, one missing.
const previewCores = <CoreInfo>[
  CoreInfo(
    id: 'singbox',
    label: 'sing-box',
    lib: 'libbox.so',
    present: true,
    declared: 'sing-box v1.14.4 (Thujia XHTTP)',
    bundled: 'v1.14.4',
  ),
  CoreInfo(
    id: 'xray',
    label: 'Xray',
    lib: 'libgojni.so',
    present: true,
    declared: 'v26.11.9',
    bundled: 'v26.11.9',
  ),
  CoreInfo(
    id: 'mihomo',
    label: 'Mihomo',
    lib: 'libmihomo.so',
    present: true,
    declared: 'v1.19.34',
    bundled: 'v1.19.31',
  ),
  CoreInfo(
    id: 'mieru',
    label: 'Mieru',
    lib: 'libmieru.so',
    present: true,
    declared: 'v3.39.0',
    bundled: 'v3.36.1',
  ),
  CoreInfo(
    id: 'openflux',
    label: 'OpenFlux',
    lib: 'openflux.exe',
    present: false,
    declared: 'v0.17.1 (f492a1a3)',
    bundled: '',
  ),
];

AppState seedState() {
  final profiles = <Profile>[
    _profile('🇳🇱 NL · Amsterdam-01', ProxyProtocol.vless, 42, 'grpc'),
    _profile('🇩🇪 DE · Frankfurt-02', ProxyProtocol.hysteria2, 58, 'quic'),
    _profile('🇫🇮 FI · Helsinki-01', ProxyProtocol.trojan, 71, 'tcp'),
    _profile('🇸🇪 SE · Stockholm-03', ProxyProtocol.vless, 96, 'ws'),
    _profile('🇬🇧 GB · London-01', ProxyProtocol.anytls, 118, 'tcp'),
    _profile('🇺🇸 US · Ashburn-04', ProxyProtocol.vmess, 164, 'ws'),
    _profile('🇯🇵 JP · Tokyo-02', ProxyProtocol.shadowsocks, 212, 'tcp'),
    _profile('🇸🇬 SG · Singapore-01', ProxyProtocol.tuic, 246, 'quic'),
    _profile('🇹🇷 TR · Istanbul-01', ProxyProtocol.wireguard, 0, 'tcp'),
    _profile('🇫🇷 FR · Paris-02', ProxyProtocol.vless, 0, 'tcp'),
  ];

  final sub = Subscription(
    id: 'preview',
    name: 'Aurora Panel · 10 nodes',
    url: 'https://panel.example.net/sub/preview',
    profiles: profiles,
    updatedAt: DateTime.now().subtract(const Duration(minutes: 12)),
    userinfo: SubscriptionUserinfo(
      upload: 734003200,
      download: 2894069760,
      total: 107374182400,
      expire: DateTime(2027, 1, 1),
    ),
  );

  // The harness fakes an Android target so the phone shell renders; that also
  // makes createVpnEngine() pick the method-channel engine, which has no
  // host here. Pin the desktop engine so bridge-backed panels still load.
  final state = AppState(bridge: LibboxBridge(engine: DesktopTunEngine()));
  state.ready = true;
  state.subscriptions = [sub];
  state.activeSubscriptionId = sub.id;
  state.selectedProfileId = profiles.first.id;
  state.vpnStatus = VpnUiStatus.connected;
  state.activeCore = VpnCoreId.singbox;
  state.favoriteIds = {profiles[1].id, profiles[2].id};
  state.autoPing = false;
  state.simpleServerList = false;
  state.gridServerList = false;
  for (var i = 0; i < profiles.length; i++) {
    final ms = [42, 58, 71, 96, 118, 164, 212, 246][i < 8 ? i : 0];
    state.pings[profiles[i].id] = i < 8 ? ms : null;
    state.pingMeasuredAt[profiles[i].id] = DateTime.now();
  }
  state.traffic.value = TrafficTick(
    rxBps: 4_823_552,
    txBps: 812_646,
    rxTotal: 289_406_976,
    txTotal: 43_918_540,
    samples: [
      for (var i = 0; i < 60; i++)
        TrafficSample(
          atMs: i * 1000,
          rxBps: 3_000_000 + (i % 12) * 240_000,
          txBps: 500_000 + (i % 7) * 60_000,
        ),
    ],
  );
  final now = DateTime.now().millisecondsSinceEpoch;
  state.sessionHistory = [
    SessionRecord(
      id: 'a',
      startMs: now - 3_600_000 * 5,
      endMs: now - 3_600_000 * 2,
      nodeName: 'Amsterdam-01',
      protocol: 'VLESS',
      countryCode: 'NL',
      rxBytes: 734_003_200,
      txBytes: 96_468_992,
      pingMs: 42,
    ),
    SessionRecord(
      id: 'b',
      startMs: now - 86_400_000,
      endMs: now - 82_800_000,
      nodeName: 'Helsinki-01',
      protocol: 'Trojan',
      countryCode: 'FI',
      rxBytes: 210_763_776,
      txBytes: 31_457_280,
      pingMs: 71,
    ),
  ];
  return state;
}

class PreviewApp extends StatelessWidget {
  const PreviewApp({
    super.key,
    required this.state,
    this.screen = 'home',
    this.dark = true,
    this.desktop = false,
    this.palette = AppPalette.indigo,
  });

  final AppState state;
  final String screen;
  final bool dark;
  final bool desktop;
  final AppPalette palette;

  @override
  Widget build(BuildContext context) {
    final theme = dark
        ? AppTheme.dark(palette, dense: true)
        : AppTheme.light(palette, dense: true);
    if (desktop) {
      return AppStateScope(
        notifier: state,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: theme,
          darkTheme: theme,
          themeMode: ThemeMode.dark,
          home: const DesktopShell(),
        ),
      );
    }
    final widget = switch (screen) {
      'dashboard' => const DashboardPage(),
      'settings' => const SettingsPage(),
      'display' => const DisplaySettingsPage(),
      'connection' => const ConnectionSettingsPage(),
      'diag' => const DiagnosticsPage(),
      'cores' => const CoreInventoryPage(cores: previewCores),
      'subscriptions' => const SubscriptionsPage(),
      _ => const HomePage(),
    };
    return AppStateScope(
      notifier: state,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: theme,
        darkTheme: theme,
        themeMode: ThemeMode.dark,
        // A real phone viewport inside the desktop window; the magenta ring
        // lets the capture script crop the frame out automatically.
        home: ColoredBox(
          color: previewPhoneMarker,
          child: Center(
            child: SizedBox.fromSize(
              size: previewPhoneSize,
              child: MediaQuery(
                data: const MediaQueryData(
                  size: previewPhoneSize,
                  devicePixelRatio: 1,
                  padding: EdgeInsets.only(top: 24, bottom: 8),
                  textScaler: TextScaler.noScaling,
                ),
                child: ClipRect(child: widget),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
