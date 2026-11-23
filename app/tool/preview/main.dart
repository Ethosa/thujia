// Design preview harness — renders the real screens with seeded data so the
// look can be reviewed (and screenshotted) without a phone or a subscription.
//
//   flutter build windows --debug -t tool/preview/main.dart
//   build/windows/x64/runner/Debug/thujia.exe
//
// It forces the Android target platform so the mobile layouts are used.
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:vpn_mastery/features/dashboard/dashboard_page.dart';
import 'package:vpn_mastery/features/home/home_page.dart';
import 'package:vpn_mastery/features/settings/settings_page.dart';
import 'package:vpn_mastery/features/subscriptions/subscriptions_page.dart';
import 'package:vpn_mastery/features/subscription/subscription_userinfo.dart';
import 'package:vpn_mastery/features/vpn/core_router.dart';
import 'package:vpn_mastery/models/profile.dart';
import 'package:vpn_mastery/models/session_record.dart';
import 'package:vpn_mastery/models/subscription.dart';
import 'package:vpn_mastery/models/traffic_tick.dart';
import 'package:vpn_mastery/services/app_state.dart';
import 'package:vpn_mastery/theme/app_theme.dart';
import 'package:vpn_mastery/theme/app_palette.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // Phone layout on the desktop preview.
  debugDefaultTargetPlatformOverride = TargetPlatform.android;
  runApp(PreviewApp(state: seedState()));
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

  final state = AppState();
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
  const PreviewApp({super.key, required this.state});

  final AppState state;

  @override
  Widget build(BuildContext context) {
    final theme = AppTheme.dark(AppPalette.indigo, dense: true);
    return AppStateScope(
      notifier: state,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: theme,
        darkTheme: theme,
        themeMode: ThemeMode.dark,
        home: const _Sheet(),
      ),
    );
  }
}

/// Design sheet: the four main screens at phone size, side by side.
class _Sheet extends StatelessWidget {
  const _Sheet();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: const Color(0xFF05060A),
      body: Center(
        child: FittedBox(
          fit: BoxFit.contain,
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _Frame(label: 'Node list · dense', child: const HomePage()),
                const SizedBox(width: 18),
                _Frame(label: 'Dashboard', child: const DashboardPage()),
                const SizedBox(width: 18),
                _Frame(label: 'Settings', child: const SettingsPage()),
                const SizedBox(width: 18),
                _Frame(
                  label: 'Subscriptions',
                  child: const SubscriptionsPage(),
                ),
              ],
            ),
          ),
        ),
      ),
      bottomNavigationBar: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Text(
          'THUJIA · Linear / IDE / Compact design pass',
          textAlign: TextAlign.center,
          style: AppType.mono(
            size: 11,
            color: scheme.onSurfaceVariant,
            letterSpacing: 1.4,
          ),
        ),
      ),
    );
  }
}

class _Frame extends StatelessWidget {
  const _Frame({required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 8, left: 2),
          child: Text(
            label.toUpperCase(),
            style: AppType.mono(
              size: 10,
              color: scheme.onSurfaceVariant,
              letterSpacing: 1.2,
            ),
          ),
        ),
        Container(
          width: 390,
          height: 844,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(26),
            border: Border.all(color: const Color(0xFF262A31), width: 1.5),
            boxShadow: const [
              BoxShadow(
                color: Color(0x66000000),
                blurRadius: 30,
                offset: Offset(0, 12),
              ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: MediaQuery(
            data: const MediaQueryData(
              size: Size(390, 844),
              devicePixelRatio: 3,
              padding: EdgeInsets.only(top: 28, bottom: 12),
              textScaler: TextScaler.noScaling,
            ),
            child: child,
          ),
        ),
      ],
    );
  }
}

/// Silences the unused-import lint for `ui` (kept for future image export).
// ignore: unused_element
ui.Image? _unused;
