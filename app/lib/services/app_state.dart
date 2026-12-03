import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:vpn_mastery/features/subscription/subscription_fetcher.dart';
import 'package:vpn_mastery/features/subscription/mirror_fetch.dart';
import 'package:vpn_mastery/features/subscription/subscription_parser.dart';
import 'package:vpn_mastery/features/subscription/uri_parsers.dart';
import 'package:vpn_mastery/features/vpn/awg_config.dart';
import 'package:vpn_mastery/features/vpn/core_router.dart';
import 'package:vpn_mastery/features/vpn/singbox_config.dart';
import 'package:vpn_mastery/features/vpn/mihomo_config.dart';
import 'package:vpn_mastery/features/vpn/mieru_config.dart';
import 'package:vpn_mastery/features/vpn/olcrtc_config.dart';
import 'package:vpn_mastery/features/vpn/csqtt_config.dart';
import 'package:vpn_mastery/features/vpn/openflux_config.dart';
import 'package:vpn_mastery/features/vpn/qwdtt_config.dart';
import 'package:vpn_mastery/features/vpn/trusttunnel_config.dart';
import 'package:vpn_mastery/features/vpn/xray_config.dart';
import 'package:vpn_mastery/l10n/app_strings.dart';
import 'package:vpn_mastery/models/profile.dart';
import 'package:vpn_mastery/models/proxy_group.dart';
import 'package:vpn_mastery/models/session_record.dart';
import 'package:vpn_mastery/models/subscription.dart';
import 'package:vpn_mastery/models/traffic_tick.dart';
import 'package:vpn_mastery/platform/host.dart';
import 'package:vpn_mastery/platform/android_intents.dart';
import 'package:vpn_mastery/platform/libbox_bridge.dart';
import 'package:vpn_mastery/platform/network_identity.dart';
import 'package:vpn_mastery/platform/secure_prefs.dart';
import 'package:vpn_mastery/platform/windows_host.dart';
import 'package:vpn_mastery/services/adblock_catalog.dart';
import 'package:vpn_mastery/services/app_bypass.dart';
import 'package:vpn_mastery/services/connect_policy.dart';
import 'package:vpn_mastery/services/geo_route.dart';
import 'package:vpn_mastery/services/leak_test.dart';
import 'package:vpn_mastery/services/geodata_catalog.dart';
import 'package:vpn_mastery/services/connect_narration.dart';
import 'package:vpn_mastery/services/connect_trace.dart';
import 'package:vpn_mastery/services/ping_service.dart';
import 'package:vpn_mastery/services/protocol_filter.dart';
import 'package:vpn_mastery/services/proxy_groups.dart';
import 'package:vpn_mastery/services/reconnect_policy.dart';
import 'package:vpn_mastery/services/russian_service_routes.dart';
import 'package:vpn_mastery/services/smart_connect/smart_connect.dart';
import 'package:vpn_mastery/services/smart_connect/ping_policy.dart';
import 'package:vpn_mastery/services/smart_connect/source_quota.dart';
import 'package:vpn_mastery/services/smart_connect/reserve.dart';
import 'package:vpn_mastery/services/through_http_probe.dart';
import 'package:vpn_mastery/services/tun_tech_options.dart';
import 'package:vpn_mastery/theme/app_palette.dart';
import 'package:vpn_mastery/utils/country_code.dart';
import 'package:vpn_mastery/utils/display_labels.dart';
import 'package:vpn_mastery/services/local_proxy_auth.dart';
import 'package:vpn_mastery/utils/traffic_format.dart';
import 'package:vpn_mastery/widgets/desktop_metrics.dart';
import 'package:vpn_mastery/widgets/ui_feedback.dart';

enum VpnUiStatus { disconnected, connecting, connected, error }

/// Virtual server rows above the list.
enum ConnectionGroupMode { single, lowest, balance }

/// How much the app writes to the shared diagnostics journal.
enum DiagLogLevel {
  errors,
  normal,
  verbose;

  String get prefsValue => name;

  static DiagLogLevel fromPrefs(String? raw) {
    for (final e in DiagLogLevel.values) {
      if (e.name == raw) return e;
    }
    return DiagLogLevel.normal;
  }
}

enum SubRefreshInterval { off, every1h, every6h, every12h, every24h }

/// Prepared subscription refresh: staged until the user confirms it in the
/// bottom sheet (or auto-confirm is enabled).
class SubscriptionRefreshPlan {
  const SubscriptionRefreshPlan({
    required this.subscriptionId,
    required this.subscriptionName,
    required this.incoming,
    required this.groups,
    required this.fetched,
    required this.added,
    required this.removed,
    required this.live,
  });

  final String subscriptionId;
  final String subscriptionName;
  final List<Profile> incoming;
  final List<ProxyGroup> groups;
  final SubscriptionFetchResult fetched;
  final List<Profile> added;
  final List<Profile> removed;
  final Profile? live;

  int get unchanged => incoming.length - added.length;
  bool get hasRemovals => removed.isNotEmpty;
}

extension SubRefreshIntervalX on SubRefreshInterval {
  String get prefsValue => name;

  Duration get duration => switch (this) {
    SubRefreshInterval.off => Duration.zero,
    SubRefreshInterval.every1h => const Duration(hours: 1),
    SubRefreshInterval.every6h => const Duration(hours: 6),
    SubRefreshInterval.every12h => const Duration(hours: 12),
    SubRefreshInterval.every24h => const Duration(hours: 24),
  };

  static SubRefreshInterval fromPrefs(String? raw) => SubRefreshInterval.values
      .firstWhere((e) => e.name == raw, orElse: () => SubRefreshInterval.off);
}

/// How old a subscription may get before auto-refresh: the user's setting
/// wins; with it off, the panel's `Profile-Update-Interval`; else never.
Duration? subscriptionRefreshAge({
  required Duration userSetting,
  required int? panelHours,
}) {
  if (userSetting > Duration.zero) return userSetting;
  if (panelHours != null && panelHours > 0) return Duration(hours: panelHours);
  return null;
}

enum LatencyFilter { all, lt100, lt200, lt300, alive, dead }

extension LatencyFilterX on LatencyFilter {
  String get prefsValue => name;

  static LatencyFilter fromPrefs(String? raw) => LatencyFilter.values
      .firstWhere((e) => e.name == raw, orElse: () => LatencyFilter.all);
}

enum ServerSortMode {
  /// Keep subscription order.
  subscription,

  /// Group / sort by country code, then name.
  country,

  /// Lowest ping first.
  ping,

  /// Highest Smart priority score first.
  priority,
}

extension ServerSortModeX on ServerSortMode {
  String get prefsValue => name;

  static ServerSortMode fromPrefs(String? raw, {bool? legacySortByPing}) {
    if (raw != null) {
      for (final e in ServerSortMode.values) {
        if (e.name == raw) return e;
      }
    }
    if (legacySortByPing == false) return ServerSortMode.subscription;
    return ServerSortMode.ping;
  }
}

enum _ProbeChunkOutcome { applied, stale, aborted }

class AppState extends ChangeNotifier {
  AppState({
    LibboxBridge? bridge,
    SubscriptionFetcher? fetcher,
    PingService? ping,
  }) : _bridge = bridge ?? LibboxBridge(),
       _fetcher = fetcher ?? SubscriptionFetcher(),
       _ping = ping ?? PingService();

  final LibboxBridge _bridge;

  LibboxBridge get bridge => _bridge;
  final SubscriptionFetcher _fetcher;
  final PingService _ping;
  final _uuid = const Uuid();

  List<Subscription> subscriptions = [];
  String? activeSubscriptionId;
  String? selectedProfileId;
  ConnectionGroupMode connectionGroup = ConnectionGroupMode.single;
  var _balanceCursor = 0;
  var _groupSelectGen = 0;

  /// Real panel group selected on the home list. Takes precedence over the
  /// virtual Lowest/Balance rows while set.
  String? activeGroupSubId;
  String? activeGroupName;
  final Map<String, int> _groupCursors = {};

  /// Nodes that passed ping but just failed a real connect/verify. Groups
  /// skip them briefly instead of retrying the same broken path.
  final Map<String, DateTime> _connectFailedAt = {};
  VpnUiStatus vpnStatus = VpnUiStatus.disconnected;
  String? lastError;
  bool busy = false;
  bool pinging = false;

  /// Profile ids still waiting for a ping result in the current batch.
  /// Mutable on purpose: every ping result used to copy the whole set to drop
  /// one id, which is O(n) allocations per result. Readers only ever look at it.
  final Set<String> pingPendingIds = <String>{};

  /// Targets in the current ping run (0 when idle).
  int pingTargetCount = 0;

  /// Ids of the current ping run (for alive/done accounting).
  Set<String> pingTargetIds = const {};

  /// When the current ping run started (for elapsed / ETA).
  DateTime? pingStartedAt;

  /// Coarse stage for the progress banner.
  PingProgressPhase pingPhase = PingProgressPhase.idle;

  Timer? _pingTickTimer;

  /// Auto-pick server/transport and verify the tunnel (Settings → Connection).
  bool smartConnect = false;
  SmartCountryMode? smartCountryMode;
  Set<String> smartCountries = {};

  /// Profile IDs are retained across subscription refreshes.
  Set<String> smartBlockedProfileIds = {};
  String? smartFavoriteCountry;
  ProxyProtocol? smartPreferredProtocol;
  bool smartAnalyzeApps = false;
  bool smartSwitchForActivity = true;
  bool smartShowPriority = false;
  DateTime? _lastSmartActivitySwitch;
  DateTime? _lastSmartComparisonProbe;
  final Map<String, List<int>> _recentThroughPings = {};
  String? _activityAvoidProfileId;
  String? smartDecision;
  Map<String, Map<String, num>> _smartStats = {};
  SmartCooldowns _smartCooldowns = SmartCooldowns();
  final Map<String, int> _smartConsecutiveFailures = {};
  Map<String, Map<String, num>> _smartAppStats = {};
  String? _lastSmartApp;

  /// Run Smart Connect when the app starts (migrated from old autoConnect).
  LaunchConnectPolicy launchConnectPolicy = LaunchConnectPolicy.never;

  /// Normalized home SSIDs; used when [launchConnectPolicy] is awayFromHome.
  List<String> homeWifiSsids = const [];

  bool get smartConnectOnLaunch =>
      launchConnectPolicy != LaunchConnectPolicy.never;

  /// Show the server list under the Smart Connect plaque.
  bool smartConnectShowList = false;
  int smartMaxStarts = 6;
  int smartShortlist = 12;
  bool smartVerifyTunnel = true;
  bool smartThoroughProbe = true;
  bool smartPreferWinner = true;
  bool smartStrictVerify = true;
  bool autoPing = false;
  AutoPingInterval autoPingInterval = AutoPingInterval.every30s;

  /// After a successful ping, also measure CDN download speed on the
  /// same outbound (through-ping). Off by default — latency-only is faster.
  bool measureServerSpeed = false;

  /// Speed column: filled only when [measureServerSpeed] is on.
  bool get showServerSpeedColumn => !simpleServerList && measureServerSpeed;
  bool compactMode = false;

  /// Dense (IDE-like) spacing everywhere. Off = comfortable, roomier.
  bool denseUi = true;

  /// Home list: flag, name, ping — no protocol chips or speed.
  bool simpleServerList = false;

  /// Home list as a 3-column card grid (phone).
  bool gridServerList = false;
  AppThemeMode appThemeMode = AppThemeMode.dark;
  AppPalette appPalette = AppPalette.forest;

  /// Hairline borders around cards / chips. Off by default — fill only.
  bool showOutlines = false;

  /// Diagnostics journal: master switch plus verbosity. Every core also has
  /// its own log level under "Технические настройки VPN".
  bool diagLogEnabled = true;
  DiagLogLevel diagLogLevel = DiagLogLevel.normal;
  bool appLockEnabled = false;
  bool closeToTray = true;
  bool windowsAutostart = false;
  bool windowsHotkeys = true;
  bool windowsProtocolHandlers = true;

  /// Smooth mouse-wheel scrolling on desktop.
  bool smoothScrolling = true;

  /// Desktop interface size: 100, 125, or 150.
  int desktopUiScalePercent = kDefaultDesktopUiScalePercent;

  double get desktopUiScale => desktopUiScalePercent / 100.0;

  final uiScaleListenable = ValueNotifier<int>(kDefaultDesktopUiScalePercent);

  /// Height of the desktop log pane in logical pixels.
  int desktopLogHeight = 200;

  /// Pixel widths of desktop server-table columns.
  Map<String, int> desktopTableCols = {};

  /// Hide TUN / fragment / mux in Settings.
  bool simpleSettings = true;

  SubRefreshInterval subRefreshInterval = SubRefreshInterval.off;

  /// Apply a subscription refresh without the diff confirmation sheet.
  bool subRefreshAutoConfirm = false;

  /// Pinned node ids (always first in the list).
  Set<String> favoriteIds = {};

  String? exitIp;
  String? exitCountryCode;
  var exitIpChecking = false;

  /// Hide IPs / domains in server and subscription lists.
  bool hidePersonalInfo = false;

  /// Horizontal swipe on home switches the active subscription.
  bool swipeSubscriptions = false;

  /// Expand the home card with connect steps while connecting.
  bool showConnectSteps = true;

  /// User has seen the in-app VPN permission explainer.
  bool vpnPermissionExplained = false;
  VpnCorePreference corePreference = VpnCorePreference.auto;
  TunTechOptions tunTech = const TunTechOptions();
  ServerSortMode sortMode = ServerSortMode.ping;
  AppLocale locale = AppLocale.ru;
  PingMethod pingMethod = PingMethod.through;
  String pingTestUrl = kDefaultPingTestUrl;
  List<String> pingTestUrlCustom = [];
  VpnCoreId? activeCore;
  var _selectGen = 0;
  var _pingGen = 0;

  /// Guards [disconnect] against re-entry from the status stream.
  var _disconnecting = false;

  /// Bumped on every tunnel route change. In-flight probes from an older
  /// epoch are discarded instead of stored as timeouts.
  var _pingRouteEpoch = 0;

  /// Retry waves allowed for one ping run. Every retry loop below is driven by
  /// "the result was stale, try again"; on a flapping tunnel the route epoch
  /// changes on every pass, so an uncapped loop retried the same nodes forever
  /// and left `pinging == true` — Ping button disabled, banner ticking until
  /// the app was restarted.
  static const _kMaxPingRetryWaves = 3;

  /// Non-zero while connect/disconnect is moving routes. Matches [_pingRouteEpoch].
  var _pingRoutePausedEpoch = 0;
  Timer? _selectDebounce;
  Timer? _routeReloadDebounce;
  Timer? _connectWatchdog;
  Timer? _trafficProofTimer;
  Timer? _pingUiTimer;
  Timer? _autoPingTimer;
  Timer? _subRefreshTimer;
  Timer? _subCatchUpTimer;
  Timer? _trafficTimer;
  Timer? _reconnectTimer;
  Timer? _reconnectStableTimer;
  Timer? _tunnelHealthTimer;
  Timer? _netCheckTimer;
  Timer? _netWatchTimer;
  String? _netFingerprint;
  var _healthFails = 0;
  var _healthProbeBusy = false;

  /// True after [load] finishes. Tests leave this true; [main] clears it.
  var ready = true;

  /// False when prefs could not be read. Saving then would write defaults over
  /// the user's real settings, so persistence stays off until a good load.
  var _prefsLoaded = true;

  /// Live TUN totals / rates (updated ~1 Hz while connected).
  /// Listen here — do not wait for [notifyListeners].
  final traffic = ValueNotifier<TrafficTick>(TrafficTick.empty);

  int get rxBps => traffic.value.rxBps;
  int get txBps => traffic.value.txBps;
  int get rxTotal => traffic.value.rxTotal;
  int get txTotal => traffic.value.txTotal;
  int _trafficRxPrev = 0;
  int _trafficTxPrev = 0;
  DateTime? _trafficStamp;
  var _trafficPollBusy = false;

  List<SessionRecord> sessionHistory = const [];

  DateTime? get connectedAt => _connectedAt;

  var androidNotificationsEnabled = true;
  var _vpnAlertPosted = false;

  /// User asked for a live tunnel — unexpected drops should reconnect.
  var _wantTunnel = false;
  var _reconnectAttempts = 0;
  DateTime _lastReconnectAt = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime? _connectedAt;
  static const _networkSettle = Duration(seconds: 5);
  static const _reconnectStableAfter = Duration(seconds: 30);
  static const _healthInterval = Duration(seconds: 18);
  static const _healthFailLimit = 3;
  static const _netWatchInterval = Duration(seconds: 4);

  /// Wait for airplane/Wi‑Fi to come back before VpnService.establish().
  static const _networkReadyWait = Duration(seconds: 12);
  static const _networkReadyPoll = Duration(milliseconds: 400);
  var _tunnelGen = 0;

  /// Set when the user stops the tunnel; a `connected` that arrives shortly
  /// after (native start raced the stop) is torn down again.
  DateTime? _userStopAt;

  bool get reconnecting =>
      vpnStatus == VpnUiStatus.connecting &&
      (_reconnectAttempts > 0 || _reconnectTimer != null);

  bool get canPingNow =>
      profiles.isNotEmpty && !pinging && vpnStatus != VpnUiStatus.connecting;

  /// Finished servers in the current ping run.
  int get pingDoneCount {
    if (!pinging || pingTargetCount <= 0) return 0;
    final left = pingPendingIds.length;
    return (pingTargetCount - left).clamp(0, pingTargetCount);
  }

  /// 0..1 progress of the current ping run.
  double get pingProgressFraction {
    if (!pinging || pingTargetCount <= 0) return 0;
    return pingDoneCount / pingTargetCount;
  }

  Duration get pingElapsed {
    final start = pingStartedAt;
    if (start == null) return Duration.zero;
    return DateTime.now().difference(start);
  }

  /// Rough ETA from current throughput; null until a few results land.
  Duration? get pingEta {
    final done = pingDoneCount;
    if (!pinging || done < 2) return null;
    final left = pingTargetCount - done;
    if (left <= 0) return Duration.zero;
    final elapsedMs = pingElapsed.inMilliseconds;
    if (elapsedMs < 500) return null;
    final msPer = elapsedMs / done;
    return Duration(milliseconds: (msPer * left).round());
  }

  int get pingAliveCount {
    if (pingTargetIds.isEmpty) return 0;
    final source = pingViaTcp ? tcpPings : pings;
    var n = 0;
    for (final id in pingTargetIds) {
      if (pingPendingIds.contains(id)) continue;
      if (source[id] != null) n++;
    }
    return n;
  }

  void _setPingPhase(PingProgressPhase phase) {
    if (pingPhase == phase) return;
    pingPhase = phase;
    notifyListeners();
  }

  void _armPingTick() {
    _pingTickTimer?.cancel();
    _pingTickTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!pinging) {
        _pingTickTimer?.cancel();
        _pingTickTimer = null;
        return;
      }
      notifyListeners();
    });
  }

  void _clearPingProgress() {
    _pingTickTimer?.cancel();
    _pingTickTimer = null;
    pingTargetCount = 0;
    pingTargetIds = const {};
    pingStartedAt = null;
    pingPhase = PingProgressPhase.idle;
    pingViaTcp = false;
  }

  String get trafficLine => TrafficFormat.line(
    rxBps: rxBps,
    txBps: txBps,
    rxTotal: rxTotal,
    txTotal: txTotal,
  );

  /// Ignore native `disconnected` while switching servers mid-session.
  var _suppressDisconnectStatus = false;

  /// One Auto fallback Xray ↔ sing-box per connect attempt (no loop).
  var _didXrayFallback = false;

  /// Session-only override used by the Auto core fallback path.
  VpnCorePreference? _sessionCoreOverride;

  /// Native STOP/error from the failed first core must not abort the retry.
  var _autoCoreFallbackBusy = false;
  var _suppressStaleCoreError = false;

  /// User tapped a node: Smart Connect stays on that host (+ sibling transports).
  var _holdAutoSelect = false;
  String _proofMarker = '';
  ConnectTrace? connectTrace;
  var _stepsHiddenThisAttempt = false;
  var _stepsPinnedOpen = false;
  var _smartGen = 0;
  var _smartTraceActive = false;
  var _smartVerifyPending = false;
  var _smartRetrying = false;
  var _sessionUseFragment = false;
  Completer<bool>? _tunUpCompleter;
  Map<String, SmartConnectWinner> _smartWinners = {};
  Map<String, List<ReserveNode>> _smartReserve = {};
  List<ReserveNode> get smartReserveEntries =>
      reserveEntries(_smartReserve[_activeSmartNetworkKey] ?? const [], [
        for (final sub in subscriptions)
          for (final profile in sub.profiles)
            if (_eligibleForAutoVpn(profile) &&
                smartCandidateAllowed(
                  profile,
                  smartCountryMode,
                  smartCountries,
                  smartBlockedProfileIds,
                ))
              profile,
      ], DateTime.now());
  List<ReserveNode> get smartReserve =>
      smartReserveEntries.where((node) => node.failure == null).toList();

  Future<void> removeSmartReserve(String profileId) async {
    _smartReserve[_activeSmartNetworkKey]?.removeWhere(
      (n) => n.profileId == profileId,
    );
    notifyListeners();
    _saveSoon();
  }

  void switchSmartServer() {
    if (!smartConnect || vpnStatus != VpnUiStatus.connected) return;
    _activityAvoidProfileId = selectedProfileId;
    _scheduleUnexpectedReconnect(reason: 'user switch');
  }

  Future<void> recheckSmartReserve() async {
    for (final node in List<ReserveNode>.from(smartReserveEntries)) {
      final profile = [
        for (final sub in subscriptions) ...sub.profiles,
      ].where((p) => p.id == node.profileId).firstOrNull;
      if (profile == null) continue;
      final result = await _measureSmartPaths([profile]);
      final sample = result[profile.id];
      final list = _smartReserve[_activeSmartNetworkKey];
      if (list == null) continue;
      final index = list.indexWhere((n) => n.profileId == profile.id);
      if (index < 0) continue;
      list[index] = ReserveNode(
        profileId: node.profileId,
        fingerprint: node.fingerprint,
        verifiedAt: node.verifiedAt,
        latencyMs: sample?.throughMs ?? sample?.meanMs ?? node.latencyMs,
        failure: sample?.alive == true ? node.failure : 'Probe failed',
      );
    }
    notifyListeners();
    _saveSoon();
  }

  String _activeSmartNetworkKey = smartNetworkKey();
  final _networkProbe = NetworkProbe();
  AppBypassMode bypassMode = AppBypassMode.off;
  List<String> bypassPackages = [];
  List<String> bypassHosts = [];
  bool russianServicesDirect = false;

  Future<void> setRussianServicesDirect(bool enabled) async {
    russianServicesDirect = enabled;
    notifyListeners();
    _saveSoon();
  }

  String geoRouteId = GeoRouteSet.offId;
  List<GeoRouteSet> geoRouteSets = GeoRouteCatalog.merge(const []);
  bool geodataImporting = false;

  /// Domain adblock (default on).
  bool adblockEnabled = true;

  /// Ask the native TUN builder to block traffic if the tunnel drops.
  /// Android always-on + "Block connections without VPN" remains the
  /// system-level lockdown; this flag covers the in-app reconnect window.
  bool killSwitch = false;
  String? countryFilter;
  ProtocolFilterMode protocolFilterMode = ProtocolFilterMode.any;
  Set<ProxyProtocol> protocolSelection = {};
  LatencyFilter latencyFilter = LatencyFilter.all;
  CountryLabelMode countryLabelMode = CountryLabelMode.name;

  bool get hasActiveFilters =>
      countryFilter != null ||
      protocolFilterMode != ProtocolFilterMode.any ||
      latencyFilter != LatencyFilter.all;

  bool protocolAllowed(ProxyProtocol protocol) =>
      protocolFilterMode.allows(protocol, protocolSelection);

  List<String> get _protocolSelectionNames {
    final list = protocolSelection.map((e) => e.name).toList()..sort();
    return list;
  }

  String protocolFilterSummary(AppStrings t) {
    if (protocolFilterMode == ProtocolFilterMode.any) {
      return t.protocolFilterAny;
    }
    final names = protocolSelection.map((e) => e.label).toList()..sort();
    final joined = names.join(', ');
    if (protocolFilterMode == ProtocolFilterMode.only) {
      if (joined.isEmpty) return t.protocolFilterOnly;
      return joined;
    }
    if (joined.isEmpty) return t.protocolFilterExcept;
    return t.protocolFilterExceptList(joined);
  }

  final Map<String, int?> pings = {};
  final Map<String, DateTime> pingMeasuredAt = {};
  final Map<String, int?> tcpPings = {};
  final Map<String, DateTime> tcpPingMeasuredAt = {};

  /// True while the current batch pings TCP ports directly, not through the
  /// tunnel. Auto-ping uses this while the VPN is already connected.
  bool pingViaTcp = false;

  /// Mbit/s from through-probe download (same inbound as ping).
  final Map<String, double?> speeds = {};
  bool measuringSpeed = false;
  bool _selectedPingBusy = false;

  /// True only when the current batch actually measures download speed.
  /// Auto-ping never does: 100+ nodes × 1 MB every 30 s is 100+ MB per run.
  var _batchMeasuresSpeed = false;

  StreamSubscription<String>? _statusSub;
  Timer? _connectivityTimer;
  var _booted = false;

  AppStrings get t => AppStrings(locale);

  List<Profile>? _visibleCache;
  List<String>? _countriesCache;
  List<ProxyProtocol>? _protocolsCache;

  var _notifyScheduled = false;
  var _disposed = false;

  /// Coalesce listener bursts into one rebuild.
  ///
  /// Setters and status transitions routinely notify two or three times in a
  /// row (set field → `notifyListeners` → `_saveSoon` → `notifyListeners`), and
  /// every one of them rebuilt the whole screen through [AppStateScope]. One
  /// microtask per burst keeps the same semantics with a fraction of the work.
  @override
  void notifyListeners() {
    if (_disposed || _notifyScheduled) return;
    _notifyScheduled = true;
    scheduleMicrotask(() {
      _notifyScheduled = false;
      // `hasListeners` asserts "not disposed" in debug builds, so use our flag.
      if (_disposed) return;
      super.notifyListeners();
    });
  }

  void _invalidateProfileViews() {
    _visibleCache = null;
    _countriesCache = null;
    _protocolsCache = null;
  }

  /// Ping-only changes reorder the list but never change the country or
  /// protocol sets, so they must not throw those caches away on every tick.
  void _invalidatePingViews() {
    _visibleCache = null;
  }

  /// Test hook: force the next [visibleProfiles] read to rebuild, so a
  /// benchmark can measure one ping tick without a live ping run.
  @visibleForTesting
  void invalidateViewsForTest() => _invalidatePingViews();

  Subscription? get activeSubscription {
    for (final s in subscriptions) {
      if (s.id == activeSubscriptionId) return s;
    }
    return null;
  }

  List<Profile> get profiles => activeSubscription?.profiles ?? const [];

  Profile? get selectedProfile {
    for (final p in profiles) {
      if (p.id == selectedProfileId) return p;
    }
    return null;
  }

  List<String> get availableCountries {
    final hit = _countriesCache;
    if (hit != null) return hit;
    final set = <String>{};
    for (final p in profiles) {
      final c = p.countryCode;
      if (c != null) set.add(c);
    }
    final list = set.toList()..sort();
    return _countriesCache = list;
  }

  List<ProxyProtocol> get availableProtocols {
    final hit = _protocolsCache;
    if (hit != null) return hit;
    final set = <ProxyProtocol>{};
    for (final p in profiles) {
      if (p.protocol != ProxyProtocol.unknown) set.add(p.protocol);
    }
    final list = set.toList()..sort((a, b) => a.label.compareTo(b.label));
    return _protocolsCache = list;
  }

  int get activeSubscriptionIndex {
    if (subscriptions.isEmpty) return 0;
    final i = subscriptions.indexWhere((s) => s.id == activeSubscriptionId);
    return i < 0 ? 0 : i;
  }

  List<Profile> get visibleProfiles {
    final hit = _visibleCache;
    if (hit != null) return hit;
    // One clock read for the whole pass: `displayPing` otherwise called
    // `DateTime.now()` twice per sort comparison.
    final now = DateTime.now();
    int? ping(String id) => displayPing(id, now: now);
    var list = List<Profile>.from(profiles);
    final filter = countryFilter;
    if (filter != null && filter.isNotEmpty) {
      list = list.where((p) => p.countryCode == filter).toList();
    }
    if (protocolFilterMode != ProtocolFilterMode.any) {
      list = list.where((p) => protocolAllowed(p.protocol)).toList();
    }
    switch (latencyFilter) {
      case LatencyFilter.all:
        break;
      case LatencyFilter.lt100:
        list = list.where((p) {
          final ms = ping(p.id);
          return ms != null && ms < 100;
        }).toList();
      case LatencyFilter.lt200:
        list = list.where((p) {
          final ms = ping(p.id);
          return ms != null && ms < 200;
        }).toList();
      case LatencyFilter.lt300:
        list = list.where((p) {
          final ms = ping(p.id);
          return ms != null && ms < 300;
        }).toList();
      case LatencyFilter.alive:
        list = list.where((p) => ping(p.id) != null).toList();
      case LatencyFilter.dead:
        list = list.where((p) => ping(p.id) == null).toList();
    }
    return _visibleCache = _sortProfiles(list, now: now);
  }

  /// Nodes for a home pager page. Filters apply only to the active subscription.
  List<Profile> paneProfiles(Subscription sub) {
    if (sub.id == activeSubscriptionId) return visibleProfiles;
    return _sortProfiles(List<Profile>.from(sub.profiles));
  }

  List<Profile> _sortProfiles(List<Profile> list, {DateTime? now}) {
    switch (sortMode) {
      case ServerSortMode.subscription:
        break;
      case ServerSortMode.country:
        list.sort((a, b) {
          final ca = a.countryCode ?? 'ZZ';
          final cb = b.countryCode ?? 'ZZ';
          final byCountry = ca.compareTo(cb);
          if (byCountry != 0) return byCountry;
          return a.name.compareTo(b.name);
        });
      case ServerSortMode.ping:
        // Snapshot pings before sorting: a comparator must not re-read state.
        final stamp = now ?? DateTime.now();
        final ms = <String, int?>{
          for (final p in list) p.id: displayPing(p.id, now: stamp),
        };
        list.sort((a, b) {
          final pa = ms[a.id];
          final pb = ms[b.id];
          if (pa == null && pb == null) return a.name.compareTo(b.name);
          if (pa == null) return 1;
          if (pb == null) return -1;
          return pa.compareTo(pb);
        });
      case ServerSortMode.priority:
        final stamp = now ?? DateTime.now();
        final points = <String, int?>{
          for (final p in list) p.id: smartPriorityOf(p)?.total,
        };
        final ms = <String, int?>{
          for (final p in list) p.id: displayPing(p.id, now: stamp),
        };
        list.sort((a, b) {
          final pa = points[a.id];
          final pb = points[b.id];
          if (pa == null && pb == null) return a.name.compareTo(b.name);
          if (pa == null) return 1;
          if (pb == null) return -1;
          final byScore = pb.compareTo(pa);
          if (byScore != 0) return byScore;
          final pingA = ms[a.id] ?? 999999;
          final pingB = ms[b.id] ?? 999999;
          return pingA.compareTo(pingB);
        });
    }
    if (favoriteIds.isEmpty || sortMode == ServerSortMode.priority) return list;
    final pinned = <Profile>[];
    final rest = <Profile>[];
    for (final p in list) {
      if (favoriteIds.contains(p.id)) {
        pinned.add(p);
      } else {
        rest.add(p);
      }
    }
    return [...pinned, ...rest];
  }

  /// Reads prefs and the native status. Never leaves [ready] false: a throw
  /// here used to leave `HomePage` on a spinner forever (the whole app looked
  /// frozen), because `main()` fires this without awaiting it.
  Future<void> load() async {
    try {
      await _loadPrefs();
    } catch (e, st) {
      debugPrint('AppState.load failed: $e\n$st');
      // Do not let the first autosave replace the stored settings with defaults.
      _prefsLoaded = false;
      unawaited(
        _bridge.appendDiagLog(
          tag: 'state',
          level: 'E',
          message: 'load failed: $e',
        ),
      );
    } finally {
      try {
        _finishLoad();
      } catch (e) {
        debugPrint('AppState.load cleanup failed: $e');
      }
      ready = true;
      notifyListeners();
    }
  }

  /// Timers + first-run work, split out so [load] can always reach [ready].
  void _finishLoad() {
    _syncAutoPingTimer();
    _syncSubRefreshTimer();
    // Catch up on stale subscriptions once launch auto-connect has settled.
    _subCatchUpTimer?.cancel();
    _subCatchUpTimer = Timer(const Duration(seconds: 30), () {
      unawaited(_maybeRefreshSubscriptions());
    });

    if (!_booted) {
      _booted = true;
      unawaited(_afterBoot());
    }
  }

  Future<void> _loadPrefs() async {
    await LocalProxyAuth.load();
    final prefs = await SharedPreferences.getInstance();
    smartConnect = prefs.getBool('smartConnect') ?? false;
    final countryModeRaw = prefs.getString('smartCountryMode');
    smartCountryMode = SmartCountryMode.values
        .where((e) => e.name == countryModeRaw)
        .firstOrNull;
    smartCountries = {...?prefs.getStringList('smartCountries')};
    smartBlockedProfileIds = {
      ...?prefs.getStringList('smartBlockedProfileIds'),
    };
    smartFavoriteCountry = prefs.getString('smartFavoriteCountry');
    final preferredProtocolName = prefs.getString('smartPreferredProtocol');
    smartPreferredProtocol = ProxyProtocol.values
        .where((p) => p.name == preferredProtocolName)
        .firstOrNull;
    smartAnalyzeApps = prefs.getBool('smartAnalyzeApps') ?? false;
    unawaited(AndroidIntents.setAppAnalysisEnabled(smartAnalyzeApps));
    smartSwitchForActivity = prefs.getBool('smartSwitchForActivity') ?? true;
    smartShowPriority = prefs.getBool('smartShowPriority') ?? false;
    try {
      final raw = jsonDecode(prefs.getString('smartStats') ?? '{}') as Map;
      _smartStats = raw.map(
        (key, value) => MapEntry('$key', Map<String, num>.from(value as Map)),
      );
    } catch (_) {
      _smartStats = {};
    }
    try {
      final raw = jsonDecode(prefs.getString('smartAppStats') ?? '{}') as Map;
      _smartAppStats = raw.map(
        (key, value) => MapEntry('$key', Map<String, num>.from(value as Map)),
      );
      _lastSmartApp = prefs.getString('lastSmartApp');
    } catch (_) {
      _smartAppStats = {};
    }
    final legacyOnLaunch = prefs.getBool('smartConnectOnLaunch') ?? false;
    if (prefs.containsKey('autoConnect') &&
        !prefs.containsKey('smartConnectOnLaunch') &&
        !prefs.containsKey('launchConnectPolicy')) {
      final legacyAuto = prefs.getBool('autoConnect') ?? false;
      if (legacyAuto) {
        smartConnect = true;
      }
      launchConnectPolicy = LaunchConnectPolicyX.fromPrefs(
        null,
        legacyOnLaunch: legacyAuto,
      );
    } else {
      launchConnectPolicy = LaunchConnectPolicyX.fromPrefs(
        prefs.getString('launchConnectPolicy'),
        legacyOnLaunch: legacyOnLaunch,
      );
    }
    homeWifiSsids = [
      for (final s in prefs.getStringList('homeWifiSsids') ?? const <String>[])
        normalizeWifiSsid(s),
    ]..removeWhere((e) => e.isEmpty);
    smartConnectShowList = prefs.getBool('smartConnectShowList') ?? false;
    smartMaxStarts = _clampSmartMaxStarts(prefs.getInt('smartMaxStarts'));
    smartShortlist = _clampSmartShortlist(prefs.getInt('smartShortlist'));
    smartVerifyTunnel = true;
    smartThoroughProbe = prefs.getBool('smartThoroughProbe') ?? true;
    smartPreferWinner = prefs.getBool('smartPreferWinner') ?? true;
    simpleSettings = prefs.getBool('simpleSettings') ?? true;
    subRefreshInterval = SubRefreshIntervalX.fromPrefs(
      prefs.getString('subRefreshInterval'),
    );
    subRefreshAutoConfirm = prefs.getBool('subRefreshAutoConfirm') ?? false;
    favoriteIds = {...?prefs.getStringList('favoriteIds')};
    smartStrictVerify = prefs.getBool('smartStrictVerify') ?? true;
    _smartWinners = decodeSmartWinners(
      prefs.getString('smartConnectWinnerJson'),
    );
    _smartReserve = decodeReserve(prefs.getString('smartReserveJson'));
    _smartCooldowns = SmartCooldowns.decode(prefs.getString('smartCooldowns'));
    autoPing = prefs.getBool('autoPing') ?? false;
    if (!(prefs.getBool('autoPingManualV1') ?? false)) {
      autoPing = false;
      await prefs.setBool('autoPingManualV1', true);
      await prefs.setBool('autoPing', false);
    }
    autoPingInterval = AutoPingIntervalX.fromPrefs(
      prefs.getString('autoPingInterval'),
    );
    measureServerSpeed = prefs.getBool('measureServerSpeed') ?? false;
    compactMode = prefs.getBool('compactMode') ?? false;
    denseUi = prefs.getBool('uiDense') ?? true;
    simpleServerList = prefs.getBool('simpleServerList') ?? false;
    gridServerList = prefs.getBool('gridServerList') ?? false;
    appThemeMode = AppThemeMode.fromPrefs(prefs.getString('appThemeMode'));
    appPalette = AppPalette.fromPrefs(prefs.getString('appPalette'));
    showOutlines = prefs.getBool('showOutlines') ?? false;
    diagLogEnabled = prefs.getBool('diagLogEnabled') ?? true;
    diagLogLevel = DiagLogLevel.fromPrefs(prefs.getString('diagLogLevel'));
    appLockEnabled = prefs.getBool('appLockEnabled') ?? false;
    closeToTray = prefs.getBool('closeToTray') ?? true;
    windowsAutostart = prefs.getBool('windowsAutostart') ?? false;
    windowsHotkeys = prefs.getBool('windowsHotkeys') ?? true;
    windowsProtocolHandlers = prefs.getBool('windowsProtocolHandlers') ?? true;
    smoothScrolling = prefs.getBool('smoothScrolling') ?? true;
    desktopUiScalePercent = _clampUiScale(
      prefs.getInt('desktopUiScalePercent'),
    );
    uiScaleListenable.value = desktopUiScalePercent;
    desktopLogHeight = (prefs.getInt('desktopLogHeight') ?? 200).clamp(96, 480);
    desktopTableCols = _readTableCols(prefs.getString('desktopTableCols'));
    hidePersonalInfo = prefs.getBool('hidePersonalInfo') ?? false;
    swipeSubscriptions = prefs.getBool('swipeSubscriptions') ?? false;
    showConnectSteps = prefs.getBool('showConnectSteps') ?? true;
    corePreference = VpnCorePreferenceX.fromPrefs(
      prefs.getString('corePreference'),
    );
    tunTech = TunTechOptions(
      mtu: prefs.getInt('tunMtu') ?? 1420,
      stack: TunStackPreferenceX.fromPrefs(prefs.getString('tunStack')),
      strictRoute: prefs.getBool('tunStrictRoute') ?? false,
      enableIpv6: prefs.getBool('tunEnableIpv6') ?? false,
      useFragment: prefs.getBool('tunUseFragment') ?? false,
      useMux: prefs.getBool('tunUseMux') ?? false,
      // Old stub toggle was never wired and saved as false; new key defaults on.
      allowLan: prefs.getBool('tunLanDirect') ?? true,
      dnsRemote: prefs.getString('tunDnsRemote') ?? '8.8.8.8',
      dnsLocal: prefs.getString('tunDnsLocal') ?? '1.1.1.1',
      dnsRemoteProtocol: DnsRemoteProtocolX.fromPrefs(
        prefs.getString('tunDnsRemoteType'),
      ),
      dnsStrategy: DnsStrategyPreferenceX.fromPrefs(
        prefs.getString('tunDnsStrategy'),
      ),
      sniffTimeoutMs: prefs.getInt('tunSniffTimeoutMs') ?? 100,
      logLevel: VpnLogLevelX.fromPrefs(prefs.getString('tunLogLevel')),
      trafficTrace: prefs.getBool('tunTrafficTrace') ?? false,
    );
    sortMode = ServerSortModeX.fromPrefs(
      prefs.getString('sortMode'),
      legacySortByPing: prefs.getBool('sortByPing'),
    );
    locale = prefs.getString('locale') == 'en' ? AppLocale.en : AppLocale.ru;
    // Old default was TCP (port open ≠ VPN). Migrate once to through.
    if (!(prefs.getBool('pingThroughDefaultV1') ?? false)) {
      pingMethod = PingMethod.through;
      await prefs.setBool('pingThroughDefaultV1', true);
      await prefs.setString('pingMethod', PingMethod.through.prefsValue);
    } else {
      // Earlier TCP mode produced a false green light for blocked proxies.
      pingMethod = PingMethod.through;
    }
    pingTestUrl = normalizePingTestUrl(
      prefs.getString('pingTestUrl') ?? kDefaultPingTestUrl,
    );
    pingTestUrlCustom = sanitizePingTestUrlCustom(
      prefs.getStringList('pingTestUrlCustom') ?? const [],
    );
    if (!kPingTestUrlPresets.contains(pingTestUrl) &&
        !pingTestUrlCustom.contains(pingTestUrl)) {
      pingTestUrlCustom = [...pingTestUrlCustom, pingTestUrl];
    }
    bypassMode = AppBypassModeX.fromPrefs(prefs.getString('bypassMode'));
    bypassPackages = prefs.getStringList('bypassPackages') ?? [];
    bypassHosts = prefs.getStringList('bypassHosts') ?? [];
    russianServicesDirect = prefs.getBool('russianServicesDirect') ?? false;
    geoRouteSets = GeoRouteCatalog.decodePrefs(
      prefs.getString('geoRouteSetsJson'),
    );
    final savedGeo = prefs.getString('geoRoutePreset') ?? GeoRouteSet.offId;
    geoRouteId =
        GeoRouteCatalog.find(geoRouteSets, savedGeo)?.id ?? GeoRouteSet.offId;
    adblockEnabled = prefs.getBool('adblockEnabled') ?? true;
    killSwitch = prefs.getBool('killSwitch') ?? false;
    final cf = prefs.getString('countryFilter');
    countryFilter = (cf == null || cf.isEmpty) ? null : cf;
    final protoSnap = ProtocolFilterPrefs.load(
      modeRaw: prefs.getString('protocolFilterMode'),
      names: prefs.getStringList('protocolSelection'),
      legacySingle: prefs.getString('protocolFilter'),
    );
    protocolFilterMode = protoSnap.mode;
    protocolSelection = protoSnap.selected;
    latencyFilter = LatencyFilterX.fromPrefs(prefs.getString('latencyFilter'));
    countryLabelMode = CountryLabelModeX.fromPrefs(
      prefs.getString('countryLabelMode'),
    );
    vpnPermissionExplained = prefs.getBool('vpnPermissionExplained') ?? false;
    activeSubscriptionId = prefs.getString('activeSubscriptionId');
    selectedProfileId = prefs.getString('selectedProfileId');
    activeGroupSubId = prefs.getString('activeGroupSubId');
    activeGroupName = prefs.getString('activeGroupName');
    sessionHistory = decodeSessionHistoryJson(
      prefs.getString('sessionHistoryJson'),
    );

    final plainSubs = prefs.getString('subscriptionsJson');
    final secureSubs = await SecurePrefs.get('subscriptions');
    Future<bool> tryParseSubscriptions(String? value) async {
      if (value == null || value.isEmpty) return false;
      try {
        subscriptions = value.length > 32 * 1024
            ? await compute(decodeSubscriptionsJson, value)
            : decodeSubscriptionsJson(value);
        return true;
      } catch (_) {
        subscriptions = [];
        return false;
      }
    }

    final parsedSecure = await tryParseSubscriptions(secureSubs);
    var parsedSubs = parsedSecure;
    // A corrupt/unavailable Keystore entry must not hide a valid legacy blob.
    if (!parsedSubs) parsedSubs = await tryParseSubscriptions(plainSubs);
    if (parsedSubs) {
      final encoded = parsedSecure ? secureSubs : plainSubs;
      if (plainSubs != null && plainSubs.isNotEmpty) {
        final migrated = await SecurePrefs.set('subscriptions', encoded);
        if (migrated) await prefs.remove('subscriptionsJson');
      }
    }
    _invalidateProfileViews();
    pings
      ..clear()
      ..addAll(decodePingMsCache(prefs.getString('pingMsJson')));
    pingMeasuredAt.clear(); // Legacy cache has no proof of freshness.
    try {
      final raw = jsonDecode(prefs.getString('pingMeasuredAtJson') ?? '{}');
      if (raw is Map) {
        for (final entry in raw.entries) {
          final at = DateTime.tryParse('${entry.value}');
          if (at != null) pingMeasuredAt['${entry.key}'] = at;
        }
      }
    } catch (_) {}
    speeds
      ..clear()
      ..addAll(decodePingMbpsCache(prefs.getString('pingMbpsJson')));
    _prunePingCache();
    // Builds before the strict 204 verification could persist TCP-only
    // latencies that looked alive. Drop that cache once so every green ping
    // after this upgrade is backed by a real through-probe.
    if (!(prefs.getBool('pingVerifiedV2') ?? false)) {
      pings.clear();
      pingMeasuredAt.clear();
      speeds.clear();
      tcpPings.clear();
      tcpPingMeasuredAt.clear();
      await prefs.setBool('pingVerifiedV2', true);
      await prefs.remove('pingMsJson');
      await prefs.remove('pingMeasuredAtJson');
      await prefs.remove('pingMbpsJson');
    }

    await _migrateLegacy(prefs);

    unawaited(AdblockCatalog.loadAsset());
    unawaited(GeodataCatalog.ensureInstalled());

    if (activeSubscriptionId == null && subscriptions.isNotEmpty) {
      activeSubscriptionId = subscriptions.first.id;
    }
    _fixSelection();
    _validateActiveGroup();
    _capturePrefSnap();

    // Idempotent: a second load() must not stack a second status listener.
    await _statusSub?.cancel();
    unawaited(_pushDiagSettings());
    _statusSub = _bridge.statusStream.listen(_onStatus);
    _onStatus(await _bridge.status());
  }

  Future<void> _migrateLegacy(SharedPreferences prefs) async {
    if (subscriptions.isNotEmpty) return;
    final url = prefs.getString('subscriptionUrl') ?? '';
    final raw = prefs.getString('profilesJson');
    if (url.isEmpty || raw == null) return;
    try {
      final list = (jsonDecode(raw) as List)
          .map((e) => Profile.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
      if (list.isEmpty) return;
      final sub = Subscription(
        id: _uuid.v4(),
        name: _host(url),
        url: url,
        profiles: list,
        updatedAt: DateTime.now(),
      );
      subscriptions = [sub];
      activeSubscriptionId = sub.id;
      _markSubsDirty();
      await _save();
    } catch (_) {}
  }

  Future<void> _afterBoot() async {
    if (vpnStatus != VpnUiStatus.disconnected) return;
    try {
      final net = await NetworkIdentity.snapshot();
      if (shouldAutoConnectOnLaunch(
        policy: launchConnectPolicy,
        smartConnect: smartConnect,
        vpnDisconnected: true,
        onWifi: net.onWifi,
        wifiSsid: net.ssid,
        homeSsids: homeWifiSsids,
      )) {
        await _runSmartConnect();
      }
    } catch (_) {}
  }

  /// Snapshot of the connected node before a subscription replace.
  /// Refresh must not drop the tunnel or orphan the selected id.
  Profile? _liveProfileIfHeld(String subscriptionId) {
    if (!_tunnelHeld) return null;
    if (activeSubscriptionId != subscriptionId) return null;
    return selectedProfile;
  }

  void _keepLiveProfile(Subscription sub, Profile? live) {
    if (live == null) return;
    if (sub.profiles.any((p) => p.id == live.id)) return;
    sub.profiles = [live, ...sub.profiles];
  }

  void _fixSelection({bool retainIfMissing = false}) {
    if (profiles.isEmpty) {
      if (!retainIfMissing) selectedProfileId = null;
      return;
    }
    if (selectedProfileId != null &&
        profiles.any((p) => p.id == selectedProfileId)) {
      return;
    }
    if (retainIfMissing && selectedProfileId != null) return;
    selectedProfileId = profiles.first.id;
  }

  bool get _tunnelHeld =>
      vpnStatus == VpnUiStatus.connected ||
      vpnStatus == VpnUiStatus.connecting ||
      _wantTunnel;

  var _subsDirty = false;
  Timer? _saveDebounce;
  final Map<String, Object?> _prefSnap = {};

  /// One writer at a time. `_save()` walks ~90 platform-channel calls; two
  /// overlapping runs (debounce + a direct `await _save()`) doubled that
  /// traffic and made the UI stutter right after every toggle.
  var _saving = false;
  var _saveAgain = false;

  void _prunePingCache() {
    final ids = <String>{
      for (final s in subscriptions)
        for (final p in s.profiles) p.id,
    };
    pings.removeWhere((k, _) => !ids.contains(k));
    pingMeasuredAt.removeWhere((k, _) => !ids.contains(k));
    tcpPings.removeWhere((k, _) => !ids.contains(k));
    tcpPingMeasuredAt.removeWhere((k, _) => !ids.contains(k));
    _recentThroughPings.removeWhere((k, _) => !ids.contains(k));
    speeds.removeWhere((k, _) => !ids.contains(k));
  }

  void _markSubsDirty() {
    _subsDirty = true;
    _invalidateProfileViews();
  }

  void _saveSoon() {
    _saveDebounce?.cancel();
    _saveDebounce = Timer(const Duration(milliseconds: 160), () {
      unawaited(_save());
    });
  }

  /// Persist right now. Android freezes the process in the background, and a
  /// pending debounce timer never fires there — so a setting changed just
  /// before the user leaves the app used to be lost.
  Future<void> flushSaves() async {
    _saveDebounce?.cancel();
    _saveDebounce = null;
    _savePingsDebounce?.cancel();
    _savePingsDebounce = null;
    await _save();
  }

  Timer? _savePingsDebounce;

  /// Ping results arrive by the hundred during a burst. SharedPreferences
  /// rewrites its whole file per `setString`, so a 160 ms debounce meant ~6
  /// full preference rewrites per second. The ping cache is only a nicety
  /// after restart: persist it at a calmer rate and at the end of the batch.
  void _savePingsSoon() {
    _savePingsDebounce?.cancel();
    _savePingsDebounce = Timer(const Duration(milliseconds: 1500), () {
      unawaited(_save());
    });
  }

  void _capturePrefSnap() {
    _prefSnap
      ..clear()
      ..addAll({
        'smartConnect': smartConnect,
        'smartCountryMode': smartCountryMode?.name,
        'smartCountries': smartCountries.toList(),
        'smartBlockedProfileIds': smartBlockedProfileIds.toList(),
        'smartFavoriteCountry': smartFavoriteCountry,
        'smartPreferredProtocol': smartPreferredProtocol?.name,
        'smartAnalyzeApps': smartAnalyzeApps,
        'smartSwitchForActivity': smartSwitchForActivity,
        'smartShowPriority': smartShowPriority,
        'smartStats': jsonEncode(_smartStats),
        'smartAppStats': jsonEncode(_smartAppStats),
        'lastSmartApp': _lastSmartApp,
        'smartConnectOnLaunch': smartConnectOnLaunch,
        'launchConnectPolicy': launchConnectPolicy.prefsValue,
        'homeWifiSsids': List<String>.from(homeWifiSsids),
        'smartConnectShowList': smartConnectShowList,
        'smartMaxStarts': smartMaxStarts,
        'smartShortlist': smartShortlist,
        'smartVerifyTunnel': smartVerifyTunnel,
        'smartThoroughProbe': smartThoroughProbe,
        'smartPreferWinner': smartPreferWinner,
        'simpleSettings': simpleSettings,
        'subRefreshInterval': subRefreshInterval.prefsValue,
        'subRefreshAutoConfirm': subRefreshAutoConfirm,
        'favoriteIds': List<String>.from(favoriteIds),
        'smartStrictVerify': smartStrictVerify,
        'smartConnectWinnerJson': encodeSmartWinners(_smartWinners),
        'smartReserveJson': encodeReserve(_smartReserve),
        'smartCooldowns': _smartCooldowns.encode(),
        'autoPing': autoPing,
        'autoPingInterval': autoPingInterval.prefsValue,
        'measureServerSpeed': measureServerSpeed,
        'compactMode': compactMode,
        'uiDense': denseUi,
        'simpleServerList': simpleServerList,
        'gridServerList': gridServerList,
        'appThemeMode': appThemeMode.prefsValue,
        'appPalette': appPalette.prefsValue,
        'showOutlines': showOutlines,
        'diagLogEnabled': diagLogEnabled,
        'diagLogLevel': diagLogLevel.prefsValue,
        'appLockEnabled': appLockEnabled,
        'closeToTray': closeToTray,
        'windowsAutostart': windowsAutostart,
        'windowsHotkeys': windowsHotkeys,
        'windowsProtocolHandlers': windowsProtocolHandlers,
        'smoothScrolling': smoothScrolling,
        'desktopUiScalePercent': desktopUiScalePercent,
        'desktopLogHeight': desktopLogHeight,
        'desktopTableCols': jsonEncode(desktopTableCols),
        'hidePersonalInfo': hidePersonalInfo,
        'swipeSubscriptions': swipeSubscriptions,
        'showConnectSteps': showConnectSteps,
        'corePreference': corePreference.prefsValue,
        'tunMtu': tunTech.mtu,
        'tunStack': tunTech.stack.prefsValue,
        'tunStrictRoute': tunTech.strictRoute,
        'tunEnableIpv6': tunTech.enableIpv6,
        'tunUseFragment': tunTech.useFragment,
        'tunUseMux': tunTech.useMux,
        'tunLanDirect': tunTech.allowLan,
        'vpnPermissionExplained': vpnPermissionExplained,
        'tunDnsRemote': tunTech.dnsRemote,
        'tunDnsLocal': tunTech.dnsLocal,
        'tunDnsRemoteType': tunTech.dnsRemoteProtocol.prefsValue,
        'tunDnsStrategy': tunTech.dnsStrategy.prefsValue,
        'tunSniffTimeoutMs': tunTech.sniffTimeoutMs,
        'tunLogLevel': tunTech.logLevel.prefsValue,
        'tunTrafficTrace': tunTech.trafficTrace,
        'sortMode': sortMode.prefsValue,
        'locale': locale == AppLocale.en ? 'en' : 'ru',
        'pingMethod': pingMethod.prefsValue,
        'pingTestUrl': pingTestUrl,
        'pingTestUrlCustom': List<String>.from(pingTestUrlCustom),
        'pingMsJson': encodePingMsCache(pings),
        'pingMeasuredAtJson': jsonEncode({
          for (final e in pingMeasuredAt.entries)
            e.key: e.value.toIso8601String(),
        }),
        'pingMbpsJson': encodePingMbpsCache(speeds),
        'bypassMode': bypassMode.prefsValue,
        'bypassPackages': List<String>.from(bypassPackages),
        'bypassHosts': List<String>.from(bypassHosts),
        'russianServicesDirect': russianServicesDirect,
        'geoRoutePreset': geoRouteId,
        'geoRouteSetsJson': GeoRouteCatalog.encodePrefs(geoRouteSets),
        'adblockEnabled': adblockEnabled,
        'killSwitch': killSwitch,
        'countryFilter': countryFilter,
        'protocolFilterMode': protocolFilterMode.prefsValue,
        'protocolSelection': _protocolSelectionNames,
        'latencyFilter': latencyFilter.prefsValue,
        'countryLabelMode': countryLabelMode.prefsValue,
        'activeSubscriptionId': activeSubscriptionId,
        'selectedProfileId': selectedProfileId,
        'activeGroupSubId': activeGroupSubId,
        'activeGroupName': activeGroupName,
        'sessionHistoryJson': encodeSessionHistoryJson(sessionHistory),
      });
    _subsDirty = false;
  }

  bool _samePref(Object? a, Object? b) {
    if (identical(a, b)) return true;
    if (a is List && b is List) {
      if (a.length != b.length) return false;
      for (var i = 0; i < a.length; i++) {
        if (a[i] != b[i]) return false;
      }
      return true;
    }
    return a == b;
  }

  Future<void> _putPref(
    SharedPreferences prefs,
    String key,
    Object? value,
  ) async {
    if (_samePref(_prefSnap[key], value)) return;
    switch (value) {
      case null:
        await prefs.remove(key);
      case bool b:
        await prefs.setBool(key, b);
      case int i:
        await prefs.setInt(key, i);
      case String s:
        await prefs.setString(key, s);
      case List<String> l:
        await prefs.setStringList(key, l);
    }
    // Remember only what actually reached the disk: a failed write must be
    // retried on the next save instead of being treated as already stored.
    _prefSnap[key] = value is List<String> ? List<String>.from(value) : value;
  }

  Future<void> _save() async {
    if (!_prefsLoaded) return;
    if (_saving) {
      _saveAgain = true;
      return;
    }
    _saving = true;
    try {
      await _writePrefs();
    } catch (e, st) {
      debugPrint('AppState._save failed: $e\n$st');
    } finally {
      _saving = false;
      if (_saveAgain) {
        _saveAgain = false;
        _saveSoon();
      }
    }
  }

  Future<void> _writePrefs() async {
    final prefs = await SharedPreferences.getInstance();
    await _putPref(prefs, 'smartConnect', smartConnect);
    if (smartCountryMode != null) {
      await _putPref(prefs, 'smartCountryMode', smartCountryMode!.name);
    }
    // Everything below used to bypass `_putPref`, so every save (each ping
    // result, each toggle) rewrote ~90 keys, including re-encoding smart stats
    // to JSON. Only changed values are written now.
    await _putPref(prefs, 'smartCountries', smartCountries.toList());
    await _putPref(
      prefs,
      'smartBlockedProfileIds',
      smartBlockedProfileIds.toList(),
    );
    await _putPref(prefs, 'smartFavoriteCountry', smartFavoriteCountry);
    await _putPref(
      prefs,
      'smartPreferredProtocol',
      smartPreferredProtocol?.name,
    );
    await _putPref(prefs, 'smartAnalyzeApps', smartAnalyzeApps);
    await _putPref(prefs, 'smartSwitchForActivity', smartSwitchForActivity);
    await _putPref(prefs, 'smartShowPriority', smartShowPriority);
    await _putPref(prefs, 'smartStats', jsonEncode(_smartStats));
    await _putPref(prefs, 'smartAppStats', jsonEncode(_smartAppStats));
    await _putPref(prefs, 'lastSmartApp', _lastSmartApp);
    await _putPref(prefs, 'smartConnectOnLaunch', smartConnectOnLaunch);
    await _putPref(
      prefs,
      'launchConnectPolicy',
      launchConnectPolicy.prefsValue,
    );
    await _putPref(prefs, 'homeWifiSsids', List<String>.from(homeWifiSsids));
    await _putPref(prefs, 'smartConnectShowList', smartConnectShowList);
    await _putPref(prefs, 'smartMaxStarts', smartMaxStarts);
    await _putPref(prefs, 'smartShortlist', smartShortlist);
    await _putPref(prefs, 'smartVerifyTunnel', smartVerifyTunnel);
    await _putPref(prefs, 'smartThoroughProbe', smartThoroughProbe);
    await _putPref(prefs, 'smartPreferWinner', smartPreferWinner);
    await _putPref(prefs, 'simpleSettings', simpleSettings);
    await _putPref(prefs, 'subRefreshInterval', subRefreshInterval.prefsValue);
    await _putPref(prefs, 'subRefreshAutoConfirm', subRefreshAutoConfirm);
    await _putPref(prefs, 'favoriteIds', favoriteIds.toList()..sort());
    await _putPref(prefs, 'smartStrictVerify', smartStrictVerify);
    await _putPref(
      prefs,
      'smartConnectWinnerJson',
      encodeSmartWinners(_smartWinners),
    );
    await _putPref(prefs, 'smartReserveJson', encodeReserve(_smartReserve));
    await _putPref(prefs, 'smartCooldowns', _smartCooldowns.encode());
    await _putPref(prefs, 'autoPing', autoPing);
    await _putPref(prefs, 'autoPingInterval', autoPingInterval.prefsValue);
    await _putPref(prefs, 'measureServerSpeed', measureServerSpeed);
    await _putPref(prefs, 'compactMode', compactMode);
    await _putPref(prefs, 'uiDense', denseUi);
    await _putPref(prefs, 'simpleServerList', simpleServerList);
    await _putPref(prefs, 'gridServerList', gridServerList);
    await _putPref(prefs, 'appThemeMode', appThemeMode.prefsValue);
    await _putPref(prefs, 'appPalette', appPalette.prefsValue);
    await _putPref(prefs, 'showOutlines', showOutlines);
    await _putPref(prefs, 'diagLogEnabled', diagLogEnabled);
    await _putPref(prefs, 'diagLogLevel', diagLogLevel.prefsValue);
    await _putPref(prefs, 'appLockEnabled', appLockEnabled);
    await _putPref(prefs, 'closeToTray', closeToTray);
    await _putPref(prefs, 'windowsAutostart', windowsAutostart);
    await _putPref(prefs, 'windowsHotkeys', windowsHotkeys);
    await _putPref(prefs, 'windowsProtocolHandlers', windowsProtocolHandlers);
    await _putPref(prefs, 'smoothScrolling', smoothScrolling);
    await _putPref(prefs, 'desktopUiScalePercent', desktopUiScalePercent);
    await _putPref(prefs, 'desktopLogHeight', desktopLogHeight);
    await _putPref(prefs, 'desktopTableCols', jsonEncode(desktopTableCols));
    await _putPref(prefs, 'hidePersonalInfo', hidePersonalInfo);
    await _putPref(prefs, 'swipeSubscriptions', swipeSubscriptions);
    await _putPref(prefs, 'showConnectSteps', showConnectSteps);
    await _putPref(prefs, 'corePreference', corePreference.prefsValue);
    await _putPref(prefs, 'tunMtu', tunTech.mtu);
    await _putPref(prefs, 'tunStack', tunTech.stack.prefsValue);
    await _putPref(prefs, 'tunStrictRoute', tunTech.strictRoute);
    await _putPref(prefs, 'tunEnableIpv6', tunTech.enableIpv6);
    await _putPref(prefs, 'tunUseFragment', tunTech.useFragment);
    await _putPref(prefs, 'tunUseMux', tunTech.useMux);
    await _putPref(prefs, 'tunLanDirect', tunTech.allowLan);
    await _putPref(prefs, 'vpnPermissionExplained', vpnPermissionExplained);
    await _putPref(prefs, 'tunDnsRemote', tunTech.dnsRemote);
    await _putPref(prefs, 'tunDnsLocal', tunTech.dnsLocal);
    await _putPref(
      prefs,
      'tunDnsRemoteType',
      tunTech.dnsRemoteProtocol.prefsValue,
    );
    await _putPref(prefs, 'tunDnsStrategy', tunTech.dnsStrategy.prefsValue);
    await _putPref(prefs, 'tunSniffTimeoutMs', tunTech.sniffTimeoutMs);
    await _putPref(prefs, 'tunLogLevel', tunTech.logLevel.prefsValue);
    await _putPref(prefs, 'tunTrafficTrace', tunTech.trafficTrace);
    await _putPref(prefs, 'sortMode', sortMode.prefsValue);
    await _putPref(prefs, 'locale', locale == AppLocale.en ? 'en' : 'ru');
    await _putPref(prefs, 'pingMethod', pingMethod.prefsValue);
    await _putPref(prefs, 'pingTestUrl', pingTestUrl);
    await _putPref(prefs, 'pingTestUrlCustom', pingTestUrlCustom);
    await _putPref(prefs, 'pingMsJson', encodePingMsCache(pings));
    await _putPref(
      prefs,
      'pingMeasuredAtJson',
      jsonEncode({
        for (final e in pingMeasuredAt.entries)
          e.key: e.value.toIso8601String(),
      }),
    );
    await _putPref(prefs, 'pingMbpsJson', encodePingMbpsCache(speeds));
    await _putPref(prefs, 'bypassMode', bypassMode.prefsValue);
    await _putPref(prefs, 'bypassPackages', bypassPackages);
    await _putPref(prefs, 'bypassHosts', bypassHosts);
    await _putPref(prefs, 'russianServicesDirect', russianServicesDirect);
    await _putPref(prefs, 'geoRoutePreset', geoRouteId);
    await _putPref(
      prefs,
      'geoRouteSetsJson',
      GeoRouteCatalog.encodePrefs(geoRouteSets),
    );
    await _putPref(prefs, 'adblockEnabled', adblockEnabled);
    await _putPref(prefs, 'killSwitch', killSwitch);
    await _putPref(prefs, 'countryFilter', countryFilter);
    await _putPref(prefs, 'protocolFilterMode', protocolFilterMode.prefsValue);
    await _putPref(prefs, 'protocolSelection', _protocolSelectionNames);
    if (prefs.containsKey('protocolFilter')) {
      await prefs.remove('protocolFilter');
    }
    if (prefs.containsKey('smartIncludeExperimental')) {
      await prefs.remove('smartIncludeExperimental');
    }
    await _putPref(prefs, 'latencyFilter', latencyFilter.prefsValue);
    await _putPref(prefs, 'countryLabelMode', countryLabelMode.prefsValue);
    if (_subsDirty) {
      final encoded = jsonEncode(subscriptions.map((e) => e.toJson()).toList());
      // Keep node passwords/UUIDs encrypted at rest on Android. Desktop
      // keeps the old prefs path because the Keystore channel is Android-only.
      final secure = await SecurePrefs.set('subscriptions', encoded);
      if (secure) {
        if (prefs.containsKey('subscriptionsJson')) {
          await prefs.remove('subscriptionsJson');
        }
        _prefSnap.remove('subscriptionsJson');
      } else {
        // Drop a stale encrypted copy. Otherwise the next launch would
        // prefer it over this newer plaintext after a Keystore failure.
        await SecurePrefs.set('subscriptions', null);
        await prefs.setString('subscriptionsJson', encoded);
        _prefSnap['subscriptionsJson'] = encoded;
      }
      _subsDirty = false;
    }
    await _putPref(prefs, 'activeSubscriptionId', activeSubscriptionId);
    await _putPref(prefs, 'selectedProfileId', selectedProfileId);
    await _putPref(prefs, 'activeGroupSubId', activeGroupSubId);
    await _putPref(prefs, 'activeGroupName', activeGroupName);
    await _putPref(
      prefs,
      'sessionHistoryJson',
      encodeSessionHistoryJson(sessionHistory),
    );
  }

  void _onStatus(String status) {
    if (status.startsWith('stopped:')) {
      // Stop from the notification/tile, or another VPN revoked ours: the
      // session is over. Without this the following `disconnected` looked
      // like a crash and the tunnel was brought straight back up.
      if (_wantTunnel || vpnStatus != VpnUiStatus.disconnected) {
        unawaited(
          _bridge.appendDiagLog(tag: 'connect', message: 'native $status'),
        );
        unawaited(disconnect());
      }
      return;
    }
    if (status == 'disconnected' &&
        (_suppressDisconnectStatus || _autoCoreFallbackBusy)) {
      // Stale STOP after a server switch — keep UI on "connecting".
      return;
    }
    if (status == 'disconnected' && vpnStatus == VpnUiStatus.error) {
      // Stop after a failed proof must not hide the error.
      return;
    }
    if (status == 'network-changed') {
      _onNetworkChanged();
      return;
    }
    if (status.startsWith('error:')) {
      if (_autoCoreFallbackBusy || _suppressStaleCoreError) {
        return;
      }
      _clearTrafficProof();
      _connectivityTimer?.cancel();
      final raw = status.substring(6);
      final msg = _soft(raw);
      if (_canAutoCoreFallback()) {
        lastError = t.fallbackToXray;
        vpnStatus = VpnUiStatus.connecting;
        connectTrace = connectTrace?.failActive(line: lastError);
        notifyListeners();
        unawaited(_tryAutoCoreFallback());
        return;
      }
      if (_smartRetrying) {
        _completeTunUp(false);
        notifyListeners();
        return;
      }
      _clearConnectWatchdog();
      _suppressDisconnectStatus = false;
      _stopTrafficPoll();
      lastError = msg;
      connectTrace = connectTrace?.failActive(line: lastError);
      final failedId = selectedProfileId;
      if (_wantTunnel && failedId != null) {
        _connectFailedAt[failedId] = DateTime.now();
      }
      if (_wantTunnel && isRecoverableTunnelError(raw)) {
        vpnStatus = VpnUiStatus.connecting;
        _stopTunnelHealth();
        unawaited(_pausePingForRoute());
        _scheduleUnexpectedReconnect(reason: 'error:$msg');
      } else {
        vpnStatus = VpnUiStatus.error;
        _stopTunnelHealth();
        _wantTunnel = false;
        _stopDesktopNetWatch();
        unawaited(_resumePingAfterRoute());
      }
    } else {
      switch (status) {
        case 'connected':
          final stoppedAt = _userStopAt;
          if (!_wantTunnel &&
              stoppedAt != null &&
              DateTime.now().difference(stoppedAt) <
                  const Duration(seconds: 10)) {
            // Native start finished after the user pressed stop.
            unawaited(_bridge.stop());
            break;
          }
          if (_smartVerifyPending) {
            _suppressDisconnectStatus = false;
            _connectivityTimer?.cancel();
            _clearTrafficProof();
            final story = _connectNarration();
            connectTrace = connectTrace
                ?.complete(ConnectStepId.handshake, log: story?.started())
                .activate(ConnectStepId.ready, log: story?.verifying());
            _completeTunUp(true);
            break;
          }
          if (_smartRetrying) {
            break;
          }
          // v2rayNG/Happ: TUN up is connected. 1.0.23 waited 8s for a
          // traffic-proof that often missed :xray access lines (file lock),
          // then killed working tunnels. User switched every ~10s.
          _suppressDisconnectStatus = false;
          _connectivityTimer?.cancel();
          _clearConnectWatchdog();
          _clearTrafficProof();
          _didXrayFallback = false;
          _sessionCoreOverride = null;
          _suppressStaleCoreError = false;
          vpnStatus = VpnUiStatus.connected;
          lastError = null;
          final connectedId = selectedProfileId;
          if (connectedId != null) _connectFailedAt.remove(connectedId);
          _connectedAt = DateTime.now();
          _armReconnectStableReset();
          _startTrafficPoll();
          _startTunnelHealth();
          _syncDesktopNetWatch();
          final live = connectTrace;
          connectTrace = live?.finishSuccess(
            log: ConnectLogLine(
              tag: t.connectLogTagNet,
              text: t.connectLogUp(live.coreLabel),
              kind: ConnectLogKind.ok,
            ),
          );
          _stepsPinnedOpen = false;
          _stepsHiddenThisAttempt = false;
          _clearVpnAlert();
          _syncNotification();
          unawaited(_resumePingAfterRoute());
          unawaited(_pingSelectedNode());
          unawaited(_refreshExitIp());
        case 'connecting':
          _connectivityTimer?.cancel();
          vpnStatus = VpnUiStatus.connecting;
          connectTrace = connectTrace?.ensureHandshakeWaiting(
            log: _connectNarration()?.waiting(),
          );
        case 'disconnected':
          if (_smartRetrying || _smartVerifyPending) {
            _completeTunUp(false);
          }
          if (_suppressDisconnectStatus || _autoCoreFallbackBusy) {
            break;
          }
          _clearConnectWatchdog();
          _clearTrafficProof();
          _connectivityTimer?.cancel();
          _stopTrafficPoll();
          _stopTunnelHealth();
          final wasLive = vpnStatus == VpnUiStatus.connected;
          if (_wantTunnel &&
              (wasLive || _reconnectTimer != null || _reconnectAttempts > 0)) {
            if (wasLive) {
              vpnStatus = VpnUiStatus.connecting;
              unawaited(_pausePingForRoute());
              _scheduleUnexpectedReconnect(reason: 'tun down');
            }
            break;
          }
          vpnStatus = VpnUiStatus.disconnected;
          unawaited(_resumePingAfterRoute());
          _stepsPinnedOpen = false;
      }
    }
    notifyListeners();
  }

  void _armConnectWatchdog({Duration timeout = const Duration(seconds: 40)}) {
    _connectWatchdog?.cancel();
    _connectWatchdog = Timer(timeout, () async {
      if (vpnStatus != VpnUiStatus.connecting) return;
      if (await _tryAutoCoreFallback()) return;
      if (_smartRetrying || _smartVerifyPending) {
        await _bridge.appendDiagLog(
          tag: 'connect',
          level: 'W',
          message: 'watchdog: smart attempt >${timeout.inSeconds}s — skip node',
        );
        _completeTunUp(false);
        return;
      }
      if (_wantTunnel && _reconnectAttempts > 0) {
        _scheduleUnexpectedReconnect(reason: 'watchdog');
        return;
      }
      await _bridge.appendDiagLog(
        tag: 'connect',
        level: 'E',
        message:
            'watchdog: stuck connecting >${timeout.inSeconds}s — forcing stop',
      );
      _suppressDisconnectStatus = false;
      lastError = t.connectTimeout;
      vpnStatus = VpnUiStatus.error;
      connectTrace = connectTrace?.failActive(line: lastError);
      notifyListeners();
      await disconnect(keepError: true);
    });
  }

  void _clearConnectWatchdog() {
    _connectWatchdog?.cancel();
    _connectWatchdog = null;
  }

  void _clearTrafficProof() {
    _trafficProofTimer?.cancel();
    _trafficProofTimer = null;
  }

  void _startTrafficPoll() {
    _trafficTimer?.cancel();
    _trafficRxPrev = 0;
    _trafficTxPrev = 0;
    _trafficStamp = null;
    traffic.value = TrafficTick.empty;
    _trafficTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      unawaited(_pollTraffic());
    });
    unawaited(_pollTraffic());
  }

  void _stopTrafficPoll() {
    _trafficTimer?.cancel();
    _trafficTimer = null;
    _maybeRecordSession();
    traffic.value = TrafficTick.empty;
    _trafficRxPrev = 0;
    _trafficTxPrev = 0;
    _trafficStamp = null;
  }

  void _maybeRecordSession() {
    if (_wantTunnel) return;
    final start = _connectedAt;
    if (start == null) return;
    _connectedAt = null;
    final end = DateTime.now();
    if (end.difference(start) < const Duration(seconds: 2)) return;
    final profile = selectedProfile;
    final name = profile == null
        ? t.unnamedServer
        : DisplayLabels.node(profile, unnamed: t.unnamedServer);
    final rec = SessionRecord(
      id: _uuid.v4(),
      startMs: start.millisecondsSinceEpoch,
      endMs: end.millisecondsSinceEpoch,
      nodeName: name,
      protocol: profile?.protocol.label ?? '',
      countryCode: profile?.countryCode,
      rxBytes: rxTotal,
      txBytes: txTotal,
      pingMs: profile == null ? null : displayPing(profile.id),
    );
    sessionHistory = pushSessionRecord(sessionHistory, rec);
    unawaited(_recordSmartApps(profile));
    if (smartConnect && profile != null) {
      final row = _smartStats.putIfAbsent(profile.id, () => {});
      row['seconds'] = ((row['seconds'] ?? 0) + end.difference(start).inSeconds)
          .clamp(0, 10000000);
      row['bytes'] = ((row['bytes'] ?? 0) + rxTotal + txTotal).clamp(
        0,
        1000000000000,
      );
    }
    _saveSoon();
  }

  Future<void> _recordSmartApps(Profile? profile) async {
    final counts = await AndroidIntents.takeAppConnectionCounts();
    if (!smartAnalyzeApps || profile == null || counts.isEmpty) return;
    final dominant = counts.entries.reduce(
      (a, b) => a.value >= b.value ? a : b,
    );
    _lastSmartApp = dominant.key;
    for (final entry in counts.entries) {
      final row = _smartAppStats.putIfAbsent(
        '${entry.key}|${profile.id}',
        () => {},
      );
      row['connections'] = ((row['connections'] ?? 0) + entry.value).clamp(
        0,
        100000,
      );
    }
    while (_smartAppStats.length > 300) {
      _smartAppStats.remove(_smartAppStats.keys.first);
    }
    _saveSoon();
  }

  Future<void> _pollTraffic() async {
    if (_trafficPollBusy || vpnStatus != VpnUiStatus.connected) return;
    // A slow/hung platform channel must not add one more pending call every
    // second: that used to grow the Dart heap until the process died.
    _trafficPollBusy = true;
    try {
      final snap = await _bridge.trafficSnapshot().timeout(
        const Duration(seconds: 3),
      );
      // Disconnect may have completed while the platform channel was busy.
      if (vpnStatus != VpnUiStatus.connected || !_wantTunnel) return;
      final now = DateTime.now();
      final prev = _trafficStamp;
      final dt = prev == null
          ? 0.0
          : now.difference(prev).inMilliseconds / 1000.0;
      var nextRx = traffic.value.rxBps;
      var nextTx = traffic.value.txBps;
      if (dt > 0.2) {
        final drx = snap.rxBytes - _trafficRxPrev;
        final dtx = snap.txBytes - _trafficTxPrev;
        nextRx = drx <= 0 ? 0 : (drx / dt).round();
        nextTx = dtx <= 0 ? 0 : (dtx / dt).round();
      }
      _trafficRxPrev = snap.rxBytes;
      _trafficTxPrev = snap.txBytes;
      _trafficStamp = now;
      final samples = appendTrafficSample(
        traffic.value.samples,
        TrafficSample(
          atMs: now.millisecondsSinceEpoch,
          rxBps: nextRx,
          txBps: nextTx,
        ),
      );
      traffic.value = TrafficTick(
        rxBps: nextRx,
        txBps: nextTx,
        rxTotal: snap.rxBytes,
        txTotal: snap.txBytes,
        samples: samples,
      );
      _maybeSwitchForActivity(now, nextRx + nextTx);
      _sampleSmartAlternatives(now, nextRx + nextTx);
      _syncNotification();
    } catch (e) {
      // Never let a poll throw into the timer, but leave a trace: a silently
      // dead traffic poll looks exactly like a frozen dashboard.
      unawaited(
        _bridge.appendDiagLog(
          tag: 'traffic',
          level: 'W',
          message: 'poll failed: $e',
        ),
      );
    } finally {
      _trafficPollBusy = false;
    }
  }

  void _sampleSmartAlternatives(DateTime now, int bytesPerSecond) {
    if (!smartConnect ||
        !smartSwitchForActivity ||
        smartCountryMode == null ||
        !_wantTunnel ||
        _smartRetrying ||
        pinging ||
        measuringSpeed ||
        bytesPerSecond >= 256 * 1024) {
      return;
    }
    final last = _lastSmartComparisonProbe;
    if (last != null && now.difference(last) < const Duration(seconds: 30)) {
      return;
    }
    final current = selectedProfile;
    if (current == null) return;
    final alternatives = profiles
        .where(
          (p) =>
              p.id != current.id &&
              _eligibleForAutoVpn(p) &&
              smartCandidateAllowed(
                p,
                smartCountryMode,
                smartCountries,
                smartBlockedProfileIds,
              ),
        )
        .take(5)
        .toList();
    if (alternatives.isEmpty) return;
    _lastSmartComparisonProbe = now;
    unawaited(
      pingServers(candidates: [current, ...alternatives], forSmart: true),
    );
  }

  void _maybeSwitchForActivity(DateTime now, int bytesPerSecond) {
    if (!smartConnect ||
        !smartSwitchForActivity ||
        smartCountryMode == null ||
        vpnStatus != VpnUiStatus.connected ||
        !_wantTunnel ||
        _smartRetrying) {
      return;
    }
    if (bytesPerSecond >= 256 * 1024) return;
    final current = selectedProfile;
    if (current == null) return;
    final candidates = profiles
        .where(
          (p) =>
              p.id != current.id &&
              _eligibleForAutoVpn(p) &&
              smartCandidateAllowed(
                p,
                smartCountryMode,
                smartCountries,
                smartBlockedProfileIds,
              ),
        )
        .toList();
    if (_freshSmartPing(current.id, now) == null) return;
    final better = candidates.where((p) {
      return _freshSmartPing(p.id, now) != null &&
          shouldSwitchToBetterServer(
            currentSamples: _recentThroughPings[current.id] ?? const [],
            alternativeSamples: _recentThroughPings[p.id] ?? const [],
            sinceLastSwitch: _lastSmartActivitySwitch == null
                ? const Duration(days: 1)
                : now.difference(_lastSmartActivitySwitch!),
            bytesPerSecond: bytesPerSecond,
          );
    }).isNotEmpty;
    if (!better) return;
    _lastSmartActivitySwitch = now;
    _activityAvoidProfileId = current.id;
    smartDecision = t.isRu
        ? 'Другой сервер стабильно быстрее; переключаемся.'
        : 'Another server is consistently faster; switching.';
    notifyListeners();
    _scheduleUnexpectedReconnect(reason: 'activity change');
  }

  void _onNetworkChanged() {
    if (!_wantTunnel) return;
    // A new link can make a previously failed node usable again.
    _connectFailedAt.clear();
    // A live Smart Connect run is pinned to the old path. Cancel that
    // generation and restart on the new link instead of ignoring the switch.
    if (_smartRetrying) {
      _smartGen++;
      _smartRetrying = false;
      _smartVerifyPending = false;
      _autoCoreFallbackBusy = false;
      _reconnectAttempts = 0;
      _scheduleUnexpectedReconnect(reason: 'network changed during smart');
      return;
    }
    if (_smartVerifyPending || _autoCoreFallbackBusy) return;
    // TUN bring-up on Android fires network-changed — must not reconnect.
    if (vpnStatus == VpnUiStatus.connecting) {
      // Airplane mode / dead zone left a pending "wait for link" retry.
      // New link is up: do not wait out the old backoff.
      if (_reconnectTimer != null || lastError == t.smartConnectOffline) {
        _reconnectTimer?.cancel();
        _reconnectTimer = null;
        _reconnectAttempts = 0;
        _scheduleUnexpectedReconnect(reason: 'network restored');
      }
      return;
    }
    // After establish() null / mid-flap error, retry once the link is back.
    if (vpnStatus == VpnUiStatus.error) {
      // Fresh chance after the link returns (don't stay on exhausted counter).
      _reconnectAttempts = 0;
      unawaited(
        _bridge.appendDiagLog(
          tag: 'reconnect',
          message: 'network-changed while error — retry',
        ),
      );
      _scheduleUnexpectedReconnect(reason: 'network restored after error');
      return;
    }
    final up = _connectedAt;
    if (up == null) return;
    final elapsed = DateTime.now().difference(up);
    if (vpnStatus == VpnUiStatus.connected) {
      if (elapsed < _networkSettle) return;
    } else {
      return;
    }
    unawaited(
      _bridge.appendDiagLog(
        tag: 'reconnect',
        message:
            'network-changed status=$vpnStatus elapsed=${elapsed.inSeconds}s '
            '— checking tunnel',
      ),
    );
    _scheduleNetworkCheck();
  }

  /// The cores follow the new default network on their own. A full
  /// stop/start is the last resort: it usually runs from the background
  /// (the user is on a call), where Android 12+ may refuse to start the
  /// foreground service again and the phone is left with no tunnel.
  void _scheduleNetworkCheck() {
    _netCheckTimer?.cancel();
    _netCheckTimer = Timer(const Duration(seconds: 4), () async {
      _netCheckTimer = null;
      final gen = _tunnelGen;
      for (var i = 0; i < 3; i++) {
        if (!_wantTunnel ||
            gen != _tunnelGen ||
            vpnStatus != VpnUiStatus.connected) {
          return;
        }
        final ok = await _probeLiveTunnel();
        if (ok == true) {
          unawaited(
            _bridge.appendDiagLog(
              tag: 'reconnect',
              message: 'network-changed: tunnel alive, no restart',
            ),
          );
          _healthFails = 0;
          return;
        }
        if (ok == null) break;
        await Future<void>.delayed(const Duration(seconds: 5));
      }
      if (!_wantTunnel ||
          gen != _tunnelGen ||
          vpnStatus != VpnUiStatus.connected) {
        return;
      }
      _scheduleUnexpectedReconnect(reason: 'network changed');
    });
  }

  Future<bool> _waitForNetworkReady({
    Duration timeout = _networkReadyWait,
  }) async {
    final sw = Stopwatch()..start();
    while (sw.elapsed < timeout) {
      // Android DNS still traverses the old VPN until it is stopped. During a
      // Wi-Fi → cellular handoff it can fail forever even when LTE is ready.
      final underlying = await NetworkIdentity.hasUnderlyingNetwork();
      if (underlying != null) {
        if (underlying) return true;
        await Future<void>.delayed(_networkReadyPoll);
        continue;
      }
      try {
        final list = await InternetAddress.lookup(
          'one.one.one.one',
        ).timeout(const Duration(seconds: 2));
        if (list.isNotEmpty) return true;
      } catch (_) {}
      await Future<void>.delayed(_networkReadyPoll);
    }
    return false;
  }

  void _scheduleUnexpectedReconnect({required String reason}) {
    if (!_wantTunnel) return;
    if (_smartRetrying || _smartVerifyPending || _autoCoreFallbackBusy) {
      return;
    }
    if (_reconnectTimer != null) return;
    _stopTunnelHealth();
    _postVpnAlert(t.reconnecting);
    final wait = reconnectBackoff(_reconnectAttempts);
    final since = DateTime.now().difference(_lastReconnectAt);
    final delay = _reconnectAttempts == 0
        ? wait
        : (since >= wait ? const Duration(milliseconds: 200) : wait - since);
    unawaited(
      _bridge.appendDiagLog(
        tag: 'reconnect',
        message:
            '$reason in ${delay.inMilliseconds}ms attempt=$_reconnectAttempts',
      ),
    );
    _reconnectTimer = Timer(delay, () {
      _reconnectTimer = null;
      unawaited(_runUnexpectedReconnect(reason));
    });
  }

  /// Reasons where the native tunnel is still up and may heal by itself.
  static const _softReasons = {
    'health check',
    'network changed',
    'network not ready',
  };

  Future<void> _runUnexpectedReconnect(String reason) async {
    if (!_wantTunnel) return;
    if (_smartRetrying || _autoCoreFallbackBusy) return;
    final gen = _tunnelGen;
    _reconnectAttempts++;
    _lastReconnectAt = DateTime.now();
    _stopTrafficPoll();
    _stopTunnelHealth();
    vpnStatus = VpnUiStatus.connecting;
    notifyListeners();
    await _bridge.appendDiagLog(
      tag: 'reconnect',
      message: '$reason attempt=$_reconnectAttempts',
    );
    final ready = await _waitForNetworkReady();
    if (!_wantTunnel || gen != _tunnelGen) return;
    if (!ready) {
      await _bridge.appendDiagLog(
        tag: 'reconnect',
        message: 'network not ready — wait for link',
      );
      lastError = t.smartConnectOffline;
      vpnStatus = VpnUiStatus.connecting;
      notifyListeners();
      _scheduleUnexpectedReconnect(reason: 'network not ready');
      return;
    }
    // Data came back after a call or a dead zone: the core usually recovers
    // on its own. Restart only if the tunnel is still dead.
    if (_softReasons.contains(reason) && activeCore != null) {
      final alive = await _probeLiveTunnel();
      if (!_wantTunnel || gen != _tunnelGen) return;
      if (alive == true) {
        await _bridge.appendDiagLog(
          tag: 'reconnect',
          message: '$reason: tunnel alive again, restart skipped',
        );
        _reconnectAttempts = 0;
        lastError = null;
        vpnStatus = VpnUiStatus.connected;
        _startTunnelHealth();
        notifyListeners();
        return;
      }
    }
    await _pausePingForRoute();
    var handoff = false;
    try {
      try {
        await _bridge.stop();
      } catch (_) {}
      if (!_wantTunnel || gen != _tunnelGen) return;
      // Brief settle so VpnService.establish() is not raced mid-flap.
      await Future<void>.delayed(const Duration(milliseconds: 600));
      if (!_wantTunnel || gen != _tunnelGen) return;
      handoff = true;
      try {
        if (smartConnect && smartCountryMode != null) {
          final failed = selectedProfile;
          if (failed != null &&
              reason != 'network changed' &&
              reason != 'network not ready' &&
              reason != 'network restored after error') {
            _recordSmartResult(failed, success: false);
          }
          _holdAutoSelect = false;
          await _runSmartConnect();
        } else {
          _advanceGroupForRetry();
          await connect(keepConnectingUi: true);
        }
      } catch (_) {
        if (_wantTunnel && gen == _tunnelGen) {
          _scheduleUnexpectedReconnect(reason: 'reconnect failed');
        }
      }
    } finally {
      if (!handoff) unawaited(_resumePingAfterRoute());
    }
  }

  void _armReconnectStableReset() {
    _reconnectStableTimer?.cancel();
    _reconnectStableTimer = Timer(_reconnectStableAfter, () {
      if (!_wantTunnel || vpnStatus != VpnUiStatus.connected) return;
      _reconnectAttempts = 0;
    });
  }

  void _startTunnelHealth() {
    _stopTunnelHealth();
    _healthFails = 0;
    _tunnelHealthTimer = Timer.periodic(_healthInterval, (_) {
      unawaited(_probeTunnelHealth());
    });
  }

  void _stopTunnelHealth() {
    _tunnelHealthTimer?.cancel();
    _tunnelHealthTimer = null;
    _healthFails = 0;
    _healthProbeBusy = false;
  }

  Future<void> _probeTunnelHealth() async {
    if (_healthProbeBusy) return;
    if (!_wantTunnel || vpnStatus != VpnUiStatus.connected) return;
    if (_smartRetrying || _smartVerifyPending || _autoCoreFallbackBusy) {
      return;
    }
    if (pinging || measuringSpeed) return;
    final profile = selectedProfile;
    final core = activeCore;
    if (profile == null || core == null) return;
    _healthProbeBusy = true;
    bool? ok;
    try {
      ok = await _probeLiveTunnel();
    } finally {
      _healthProbeBusy = false;
    }
    if (ok == null) return;
    if (!_wantTunnel || vpnStatus != VpnUiStatus.connected) return;
    if (ok) {
      _healthFails = 0;
      return;
    }
    _healthFails++;
    unawaited(
      _bridge.appendDiagLog(
        tag: 'health',
        level: 'W',
        message: 'live probe fail $_healthFails/$_healthFailLimit',
      ),
    );
    if (_healthFails < _healthFailLimit) return;
    _healthFails = 0;
    _stopTunnelHealth();
    vpnStatus = VpnUiStatus.connecting;
    notifyListeners();
    _scheduleUnexpectedReconnect(reason: 'health check');
  }

  /// One request through the live tunnel: true/false, or null when this
  /// core has no local port to probe.
  Future<bool?> _probeLiveTunnel() async {
    final profile = selectedProfile;
    final core = activeCore;
    if (profile == null || core == null) return null;
    var ok = false;
    try {
      if (isTunOnlyLiveCore(core)) {
        final result = await probeThroughDirectHttp(
          url: kSmartVerifyUrl,
          measureLatency: true,
          measureSpeed: false,
          timeout: const Duration(seconds: 4),
        );
        ok = result.latencyMs != null;
      } else {
        final socks = liveSocksPort(core, profile);
        if (socks != null) {
          final result = await verifyTunnelThroughSocks(
            proxyHost: '127.0.0.1',
            proxyPort: socks,
            url: kSmartVerifyUrl,
            timeout: const Duration(seconds: 4),
            attempts: 1,
            requireBothUrls: false,
            acceptSocksWithoutHttp: false,
          );
          ok = result.ok && !result.isSoftPass;
        } else {
          final http = liveHttpPort(core, profile);
          if (http == null) return null;
          final result = await probeThroughLocalHttp(
            url: kSmartVerifyUrl,
            listenPort: http,
            measureLatency: true,
            measureSpeed: false,
            timeout: const Duration(seconds: 4),
          );
          ok = result.latencyMs != null;
        }
      }
    } catch (_) {
      ok = false;
    }
    return ok;
  }

  void _syncDesktopNetWatch() {
    if (!isDesktopHost || !_wantTunnel) {
      _stopDesktopNetWatch();
      return;
    }
    if (_netWatchTimer != null) return;
    _netFingerprint = null;
    _netWatchTimer = Timer.periodic(_netWatchInterval, (_) {
      unawaited(_pollDesktopNetWatch());
    });
    unawaited(_pollDesktopNetWatch());
  }

  void _stopDesktopNetWatch() {
    _netWatchTimer?.cancel();
    _netWatchTimer = null;
    _netFingerprint = null;
  }

  Future<void> _pollDesktopNetWatch() async {
    if (!isDesktopHost || !_wantTunnel) return;
    final next = await _physicalNetFingerprint();
    if (next == null) return;
    final prev = _netFingerprint;
    _netFingerprint = next;
    if (prev == null || prev == next) return;
    unawaited(
      _bridge.appendDiagLog(tag: 'reconnect', message: 'desktop link changed'),
    );
    _onNetworkChanged();
  }

  Future<String?> _physicalNetFingerprint() async {
    try {
      final wifi = await NetworkIdentity.snapshot();
      final ifaces = await NetworkInterface.list(
        includeLinkLocal: false,
        type: InternetAddressType.IPv4,
      );
      final parts = <String>[];
      for (final iface in ifaces) {
        if (_isVpnInterfaceName(iface.name)) continue;
        final addrs = iface.addresses.map((a) => a.address).toList()..sort();
        if (addrs.isEmpty) continue;
        parts.add('${iface.name}=${addrs.join(',')}');
      }
      parts.sort();
      return 'wifi=${wifi.onWifi}:${wifi.normalizedSsid}|${parts.join(';')}';
    } catch (_) {
      return null;
    }
  }

  static bool _isVpnInterfaceName(String name) {
    final n = name.toLowerCase();
    return n.contains('tun') ||
        n.contains('wintun') ||
        n.contains('tap') ||
        n.contains('utun') ||
        n.contains('wg') ||
        n.contains('thujia') ||
        n.contains('sing') ||
        n.contains('meta');
  }

  /// Minimum spacing between traffic-only notification refreshes. The
  /// traffic poll runs every second and each updateNotification is a
  /// startService() round-trip, which showed up as main-thread jank.
  static const _kNotificationMinInterval = Duration(seconds: 5);

  String? _notifStateSig;
  DateTime _notifPushedAt = DateTime.fromMillisecondsSinceEpoch(0);

  void _syncNotification({bool force = false}) {
    if (isDesktopHost) return;
    if (vpnStatus != VpnUiStatus.connected &&
        vpnStatus != VpnUiStatus.connecting) {
      _notifStateSig = null;
      return;
    }
    final profile = selectedProfile;
    if (profile == null) return;
    final title = DisplayLabels.node(profile, unnamed: t.unnamedServer);
    final core = activeCore;
    final livePing = vpnStatus == VpnUiStatus.connected
        ? displayPing(profile.id)
        : null;
    // A direct TCP probe is not a tunnel check; do not advertise it as the
    // connected tunnel's latency. The list and points card mark it as TCP.
    final pingMs = livePing != null && !isTcpDisplayPing(profile.id)
        ? livePing
        : null;
    final connectedAtMs = vpnStatus == VpnUiStatus.connected
        ? _connectedAt?.millisecondsSinceEpoch
        : 0;
    final String status;
    if (vpnStatus == VpnUiStatus.connecting) {
      status = reconnecting ? t.reconnecting : t.connecting;
    } else {
      status = pingMs != null ? t.connectedWithPing(pingMs) : t.connected;
    }
    // Everything except the byte counter: when this is unchanged the update
    // is a pure traffic refresh and can wait for the throttle window.
    final sig = '$title|$status|${core?.wireName}|$pingMs|$connectedAtMs';
    final now = DateTime.now();
    if (!force &&
        sig == _notifStateSig &&
        now.difference(_notifPushedAt) < _kNotificationMinInterval) {
      return;
    }
    _notifStateSig = sig;
    _notifPushedAt = now;
    final line = trafficLine;
    final text = line.isEmpty ? status : '$status\n$line';
    unawaited(
      _bridge.updateNotification(
        title: title,
        text: text,
        subtext: core?.label,
        pingMs: pingMs,
        coreId: core?.wireName,
        connectedAtMs: connectedAtMs,
      ),
    );
  }

  void _postVpnAlert(String text, {bool force = false}) {
    if (!force && _smartRetrying) return;
    _vpnAlertPosted = true;
    if (isWindowsHost) {
      unawaited(WindowsHost.showTrayToast(title: t.appName, text: text));
      return;
    }
    if (isDesktopHost) return;
    unawaited(_bridge.showVpnAlert(title: t.appName, text: text));
  }

  void _clearVpnAlert() {
    if (!_vpnAlertPosted) return;
    _vpnAlertPosted = false;
    if (isWindowsHost || isDesktopHost) return;
    unawaited(_bridge.cancelVpnAlert());
  }

  Future<void> refreshNotificationPermission() async {
    if (isDesktopHost) return;
    try {
      final enabled = await _bridge.areNotificationsEnabled();
      if (enabled == androidNotificationsEnabled) return;
      androidNotificationsEnabled = enabled;
    } catch (_) {
      if (!androidNotificationsEnabled) return;
      androidNotificationsEnabled = false;
    }
    notifyListeners();
  }

  Future<void> openNotificationSettings() => _bridge.openNotificationSettings();

  bool _needsAdminElevation(Object error) {
    if (!isWindowsHost) return false;
    final l = '$error'.toLowerCase();
    return l.contains('needsadministrator') || l.contains('access is denied');
  }

  /// UAC like v2rayN: prompt immediately, then the elevated process reconnects.
  /// Returns true if this process is quitting.
  Future<bool> _requestAdminRestart() async {
    lastError = t.desktopElevating;
    vpnStatus = VpnUiStatus.connecting;
    connectTrace = connectTrace?.activate(
      ConnectStepId.start,
      log: ConnectLogLine(
        tag: t.connectLogTagNet,
        text: t.desktopElevating,
        kind: ConnectLogKind.info,
      ),
    );
    notifyListeners();
    final launched = await WindowsHost.restartAsAdmin();
    if (launched) return true;
    lastError = t.desktopNeedsAdmin;
    vpnStatus = VpnUiStatus.error;
    connectTrace = connectTrace?.failActive(line: lastError);
    notifyListeners();
    return false;
  }

  String _soft(String raw) => mapEngineError(raw, t);

  String _host(String url) {
    try {
      final h = Uri.parse(url).host;
      if (h.isNotEmpty) return h;
    } catch (_) {}
    return 'Subscription';
  }

  Future<void> setLocale(AppLocale v) async {
    locale = v;
    notifyListeners();
    _saveSoon();
    _syncNotification();
  }

  Future<void> setSmartConnect(bool v) async {
    smartConnect = v;
    notifyListeners();
    _saveSoon();
  }

  Future<void> setSmartCountryPolicy(
    SmartCountryMode mode,
    Set<String> countries,
  ) async {
    smartCountryMode = mode;
    smartCountries = {...countries};
    _holdAutoSelect = false;
    _invalidateProfileViews();
    notifyListeners();
    _saveSoon();
    final active = selectedProfile;
    if (smartConnect &&
        vpnStatus == VpnUiStatus.connected &&
        active != null &&
        !smartCandidateAllowed(
          active,
          smartCountryMode,
          smartCountries,
          smartBlockedProfileIds,
        )) {
      _scheduleUnexpectedReconnect(reason: 'smart policy changed');
    }
  }

  bool isSmartBlocked(Profile profile) =>
      smartBlockedProfileIds.contains(profile.id);

  Future<void> setSmartBlocked(Profile profile, bool blocked) async {
    smartBlockedProfileIds = {...smartBlockedProfileIds};
    if (blocked) {
      smartBlockedProfileIds.add(profile.id);
    } else {
      smartBlockedProfileIds.remove(profile.id);
    }
    _smartWinners.removeWhere((_, winner) => winner.profileId == profile.id);
    for (final reserve in _smartReserve.values) {
      reserve.removeWhere((node) => node.profileId == profile.id);
    }
    _invalidateProfileViews();
    notifyListeners();
    _saveSoon();
    if (blocked &&
        smartConnect &&
        vpnStatus == VpnUiStatus.connected &&
        selectedProfileId == profile.id) {
      _scheduleUnexpectedReconnect(reason: 'smart policy changed');
    }
  }

  Future<void> setSmartFavoriteCountry(String? country) async {
    smartFavoriteCountry = country;
    _invalidateProfileViews();
    notifyListeners();
    _saveSoon();
  }

  Future<void> setSmartPreferredProtocol(ProxyProtocol? protocol) async {
    smartPreferredProtocol = protocol;
    _invalidateProfileViews();
    notifyListeners();
    _saveSoon();
  }

  Future<void> setSmartAnalyzeApps(bool value) async {
    smartAnalyzeApps = value;
    await AndroidIntents.setAppAnalysisEnabled(value);
    notifyListeners();
    _saveSoon();
  }

  Future<void> setSmartSwitchForActivity(bool value) async {
    smartSwitchForActivity = value;
    notifyListeners();
    _saveSoon();
  }

  /// Whether Smart Connect may pick this node automatically.
  bool smartEligible(Profile profile) {
    final mode = smartCountryMode;
    if (mode == null) return false;
    return !isSmartBlocked(profile) &&
        smartCandidateAllowed(
          profile,
          mode,
          smartCountries,
          smartBlockedProfileIds,
        );
  }

  /// Priority score for the row/sheet. [forDisplay] also scores nodes that
  /// are excluded from auto selection, so their points do not silently
  /// disappear when a country rule or a manual block hides them.
  SmartPriority? smartPriorityOf(Profile profile, {bool forDisplay = false}) {
    if (smartCountryMode == null) return null;
    if (!forDisplay && !smartEligible(profile)) return null;
    final ping = displayPing(profile.id);
    final history = smartHistoryOf(profile.id);
    return smartPriorityFor(
      profile: profile,
      sample: ping != null && ping > 0
          ? PathSample(meanMs: ping, loss: 0)
          : const PathSample(),
      countryMode: smartCountryMode!,
      selectedCountries: smartCountries,
      favoriteCountry: smartFavoriteCountry,
      preferredProtocol: smartPreferredProtocol,
      successes: history.successes,
      failures: history.failures,
    );
  }

  /// Decayed success/failure counters for the points sheet.
  ({int successes, int failures}) smartHistoryOf(String id, {DateTime? now}) {
    final row = _smartStats[id];
    if (row == null) return (successes: 0, failures: 0);
    final stamp = row['ts']?.toInt();
    return decaySmartHistory(
      successes: row['success'] ?? 0,
      failures: row['failure'] ?? 0,
      updatedAt: stamp == null || stamp <= 0
          ? null
          : DateTime.fromMillisecondsSinceEpoch(stamp),
      now: now,
    );
  }

  Future<void> setSmartShowPriority(bool value) async {
    smartShowPriority = value;
    notifyListeners();
    _saveSoon();
  }

  Future<void> clearSmartLearning() async {
    _smartStats.clear();
    _smartAppStats.clear();
    _lastSmartApp = null;
    _invalidateProfileViews();
    await AndroidIntents.takeAppConnectionCounts();
    _smartWinners.clear();
    _smartReserve.clear();
    _smartCooldowns.clear();
    _smartConsecutiveFailures.clear();
    smartDecision = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('smartStats');
    await prefs.remove('smartAppStats');
    await prefs.remove('lastSmartApp');
    await prefs.remove('smartConnectWinnerJson');
    await prefs.remove('smartReserveJson');
    await prefs.remove('smartCooldowns');
    notifyListeners();
  }

  void _recordSmartResult(Profile profile, {required bool success}) {
    final now = DateTime.now();
    final history = smartHistoryOf(profile.id, now: now);
    final row = _smartStats.putIfAbsent(profile.id, () => {});
    // Persist the decayed counters, not lifetime totals: otherwise old
    // results would revive on the next connect after months of silence.
    row['success'] = success
        ? (history.successes + 1).clamp(0, 100)
        : history.successes;
    row['failure'] = success
        ? history.failures
        : (history.failures + 1).clamp(0, 100);
    row['ts'] = now.millisecondsSinceEpoch;
    final network = _activeSmartNetworkKey;
    final failureKey = '$network|${profile.id}';
    if (success) {
      _smartConsecutiveFailures.remove(failureKey);
      _smartCooldowns.success(network, profile.id);
    } else {
      final failures = (_smartConsecutiveFailures[failureKey] ?? 0) + 1;
      _smartConsecutiveFailures[failureKey] = failures;
      _smartCooldowns.fail(network, profile.id, failures, DateTime.now());
    }
    _invalidateProfileViews();
    while (_smartStats.length > 500) {
      _smartStats.remove(_smartStats.keys.first);
    }
    _saveSoon();
  }

  Future<void> setSmartConnectOnLaunch(bool v) async {
    await setLaunchConnectPolicy(
      v ? LaunchConnectPolicy.always : LaunchConnectPolicy.never,
    );
  }

  Future<void> setLaunchConnectPolicy(LaunchConnectPolicy v) async {
    launchConnectPolicy = v;
    if (v != LaunchConnectPolicy.never) smartConnect = true;
    notifyListeners();
    _saveSoon();
  }

  Future<void> setHomeWifiSsids(List<String> raw) async {
    final next = [for (final s in raw) normalizeWifiSsid(s)]
      ..removeWhere((e) => e.isEmpty);
    final seen = <String>{};
    homeWifiSsids = [
      for (final s in next)
        if (seen.add(s)) s,
    ];
    notifyListeners();
    _saveSoon();
  }

  Future<void> addHomeWifiSsid(String raw) async {
    final s = normalizeWifiSsid(raw);
    if (s.isEmpty || homeWifiSsids.contains(s)) return;
    await setHomeWifiSsids([...homeWifiSsids, s]);
  }

  Future<void> removeHomeWifiSsid(String raw) async {
    final s = normalizeWifiSsid(raw);
    await setHomeWifiSsids([
      for (final e in homeWifiSsids)
        if (e != s) e,
    ]);
  }

  Future<void> setSmartConnectShowList(bool v) async {
    smartConnectShowList = v;
    notifyListeners();
    _saveSoon();
  }

  Future<void> setSmartMaxStarts(int v) async {
    smartMaxStarts = _clampSmartMaxStarts(v);
    notifyListeners();
    _saveSoon();
  }

  Future<void> setSmartShortlist(int v) async {
    smartShortlist = _clampSmartShortlist(v);
    notifyListeners();
    _saveSoon();
  }

  Future<void> setSmartVerifyTunnel(bool v) async {
    smartVerifyTunnel = true;
    notifyListeners();
    _saveSoon();
  }

  Future<void> setSmartThoroughProbe(bool v) async {
    smartThoroughProbe = v;
    notifyListeners();
    _saveSoon();
  }

  Future<void> setSmartPreferWinner(bool v) async {
    smartPreferWinner = v;
    notifyListeners();
    _saveSoon();
  }

  Future<void> setSimpleSettings(bool v) async {
    simpleSettings = v;
    notifyListeners();
    _saveSoon();
  }

  Future<void> setSubRefreshInterval(SubRefreshInterval v) async {
    if (subRefreshInterval == v) return;
    subRefreshInterval = v;
    _syncSubRefreshTimer();
    notifyListeners();
    _saveSoon();
    if (v != SubRefreshInterval.off) unawaited(_maybeRefreshSubscriptions());
  }

  Future<void> setSubRefreshAutoConfirm(bool v) async {
    if (subRefreshAutoConfirm == v) return;
    subRefreshAutoConfirm = v;
    notifyListeners();
    await _save();
  }

  void _syncSubRefreshTimer() {
    _subRefreshTimer?.cancel();
    // Always ticking: with the setting off, subscriptions still follow the
    // interval their panel asks for (Profile-Update-Interval).
    _subRefreshTimer = Timer.periodic(const Duration(minutes: 15), (_) {
      unawaited(_maybeRefreshSubscriptions());
    });
  }

  Future<void> _maybeRefreshSubscriptions() async {
    if (busy || vpnStatus == VpnUiStatus.connecting) return;
    for (final s in List.of(subscriptions)) {
      if (s.isLocal) continue;
      final maxAge = subscriptionRefreshAge(
        userSetting: subRefreshInterval.duration,
        panelHours: s.updateIntervalHours,
      );
      if (maxAge == null) continue;
      final updated = s.updatedAt;
      if (updated != null && DateTime.now().difference(updated) < maxAge) {
        continue;
      }
      try {
        await refreshSubscription(s.id, confirm: false);
      } catch (e) {
        unawaited(
          _bridge.appendDiagLog(
            tag: 'subs',
            level: 'W',
            message: 'auto refresh failed: $e',
          ),
        );
      }
    }
  }

  bool isFavorite(String id) => favoriteIds.contains(id);

  Future<void> toggleFavorite(String id) async {
    if (favoriteIds.contains(id)) {
      favoriteIds = {...favoriteIds}..remove(id);
    } else {
      favoriteIds = {...favoriteIds, id};
    }
    _invalidateProfileViews();
    notifyListeners();
    _saveSoon();
  }

  Future<void> _refreshExitIp() async {
    if (vpnStatus != VpnUiStatus.connected) return;
    final profileId = selectedProfileId;
    exitIpChecking = true;
    // Drop the previous exit before the first request. A slow/failed probe on
    // a freshly switched node used to leave the old country + IP on screen.
    exitIp = null;
    exitCountryCode = null;
    notifyListeners();
    String? ip;
    String? country;
    try {
      // The first TLS handshake after a switch can lose DNS/DHCP settling;
      // two quick retries beat a blank card until the next reconnect.
      for (var attempt = 0; attempt < 3; attempt++) {
        if (vpnStatus != VpnUiStatus.connected ||
            selectedProfileId != profileId) {
          return;
        }
        final info = await fetchExitInfo(socksPort: _appBypassSocksPort());
        if (info != null) {
          if (info.ip.isNotEmpty) ip = info.ip;
          if (info.countryCode?.isNotEmpty == true) {
            country = info.countryCode;
          }
        }
        // The trace endpoint can fail while the plain-IP fallback succeeds;
        // retry so the card still gets its flag/name.
        if (ip != null &&
            ip.isNotEmpty &&
            country != null &&
            country.isNotEmpty) {
          break;
        }
        if (attempt < 2) {
          await Future<void>.delayed(const Duration(seconds: 2));
        }
      }
      if (vpnStatus != VpnUiStatus.connected ||
          selectedProfileId != profileId) {
        return;
      }
      exitIp = ip;
      exitCountryCode = country;
    } finally {
      exitIpChecking = false;
      notifyListeners();
    }
  }

  String _encodeBackup() {
    return jsonEncode({
      'thujiaBackup': 1,
      'exportedAt': DateTime.now().toIso8601String(),
      'subscriptions': [for (final s in subscriptions) s.toJson()],
      'sessionHistory': [for (final record in sessionHistory) record.toJson()],
      'settings': {
        'locale': locale == AppLocale.en ? 'en' : 'ru',
        'appThemeMode': appThemeMode.prefsValue,
        'appPalette': appPalette.prefsValue,
        'simpleSettings': simpleSettings,
        'smartConnect': smartConnect,
        'smartCountryMode': smartCountryMode?.name,
        'smartCountries': smartCountries.toList(),
        'smartBlockedProfileIds': smartBlockedProfileIds.toList(),
        'smartSwitchForActivity': smartSwitchForActivity,
        'pingTestUrl': pingTestUrl,
        'corePreference': corePreference.prefsValue,
        'favoriteIds': favoriteIds.toList(),
        'subRefreshInterval': subRefreshInterval.prefsValue,
        'subRefreshAutoConfirm': subRefreshAutoConfirm,
        'russianServicesDirect': russianServicesDirect,
      },
    });
  }

  Future<void> exportBackup() async {
    final json = _encodeBackup();
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/thujia-backup.json');
    await file.writeAsString(json);
    await SharePlus.instance.share(ShareParams(files: [XFile(file.path)]));
  }

  /// Called explicitly before removing the mobile/Apple app. Package managers
  /// have no portable callback into a running Flutter process on uninstall.
  Future<void> prepareForRemoval() async {
    await disconnect();
    if (Platform.isIOS || Platform.isMacOS) {
      const channel = MethodChannel('com.vpnmastery.vpn_mastery/vpn');
      await channel.invokeMethod<void>('removeVpnConfigurations');
    }
  }

  Future<void> importBackup() async {
    final picked = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: const ['json'],
    );
    if (picked == null) return;
    final raw = picked.path != null && picked.path!.isNotEmpty
        ? await File(picked.path!).readAsString()
        : utf8.decode(await picked.readAsBytes());
    await applyBackupJson(raw);
  }

  Future<void> applyBackupJson(String raw) async {
    final decoded = jsonDecode(raw);
    if (decoded is! Map) throw Exception(t.backupInvalid);
    if (decoded['thujiaBackup'] != 1 && decoded['subscriptions'] is! List) {
      throw Exception(t.backupInvalid);
    }
    final list = decoded['subscriptions'];
    if (list is! List) throw Exception(t.backupInvalid);
    final next = <Subscription>[];
    for (final e in list) {
      if (e is Map) {
        next.add(Subscription.fromJson(Map<String, dynamic>.from(e)));
      }
    }
    if (next.isEmpty) throw Exception(t.backupInvalid);
    subscriptions = next;
    final history = decoded['sessionHistory'];
    if (history is List) {
      sessionHistory = [
        for (final item in history)
          if (item is Map)
            SessionRecord.fromJson(Map<String, dynamic>.from(item)),
      ];
    }
    activeSubscriptionId = subscriptions.first.id;
    final settings = decoded['settings'];
    if (settings is Map) {
      final map = Map<String, dynamic>.from(settings);
      if (map['locale'] == 'en') locale = AppLocale.en;
      if (map['locale'] == 'ru') locale = AppLocale.ru;
      if (map['simpleSettings'] is bool) {
        simpleSettings = map['simpleSettings'] as bool;
      }
      if (map['smartConnect'] is bool) {
        smartConnect = map['smartConnect'] as bool;
      }
      smartCountryMode = SmartCountryMode.values
          .where((mode) => mode.name == map['smartCountryMode'])
          .firstOrNull;
      if (map['smartCountries'] is List) {
        smartCountries = {
          for (final value in map['smartCountries'] as List) '$value',
        };
      }
      if (map['smartBlockedProfileIds'] is List) {
        smartBlockedProfileIds = {
          for (final value in map['smartBlockedProfileIds'] as List) '$value',
        };
      }
      if (map['smartSwitchForActivity'] is bool) {
        smartSwitchForActivity = map['smartSwitchForActivity'] as bool;
      }
      if (map['pingTestUrl'] is String) {
        pingTestUrl = normalizePingTestUrl(map['pingTestUrl'] as String);
      }
      if (map['russianServicesDirect'] is bool) {
        russianServicesDirect = map['russianServicesDirect'] as bool;
      }
      if (map['corePreference'] is String) {
        corePreference = VpnCorePreferenceX.fromPrefs(
          map['corePreference'] as String,
        );
      }
      if (map['favoriteIds'] is List) {
        favoriteIds = {for (final e in map['favoriteIds'] as List) '$e'};
      }
      if (map['appThemeMode'] is String) {
        appThemeMode = AppThemeMode.fromPrefs(map['appThemeMode'] as String);
      }
      if (map['appPalette'] is String) {
        appPalette = AppPalette.fromPrefs(map['appPalette'] as String);
      }
      if (map['subRefreshInterval'] is String) {
        subRefreshInterval = SubRefreshIntervalX.fromPrefs(
          map['subRefreshInterval'] as String,
        );
        _syncSubRefreshTimer();
      }
      if (map['subRefreshAutoConfirm'] is bool) {
        subRefreshAutoConfirm = map['subRefreshAutoConfirm'] as bool;
      }
    }
    pings.clear();
    speeds.clear();
    _fixSelection();
    _markSubsDirty();
    await _save();
    notifyListeners();
  }

  Future<void> setSmartStrictVerify(bool v) async {
    smartStrictVerify = v;
    notifyListeners();
    _saveSoon();
  }

  static int _clampSmartMaxStarts(int? v) => (v ?? 6).clamp(1, 10);

  static int _clampSmartShortlist(int? v) => (v ?? 12).clamp(4, 32);

  Future<void> setCorePreference(VpnCorePreference v) async {
    corePreference = v;
    notifyListeners();
    _saveSoon();
  }

  Future<void> setTunTech(TunTechOptions v) async {
    tunTech = v;
    notifyListeners();
    _saveSoon();
    _reloadRouteIfConnected();
  }

  Future<void> setAutoPing(bool v) async {
    autoPing = v;
    _syncAutoPingTimer();
    notifyListeners();
    _saveSoon();
    if (v) {
      if (vpnStatus == VpnUiStatus.connected &&
          pingMethod == PingMethod.through) {
        _pingStaleBatchTcp();
      } else {
        _pingStaleBatch();
      }
    }
  }

  /// Background auto-ping is a rolling refresh, not a full-list burst. A
  /// 133-node run took minutes and starved the UI; 24 high-value rows per
  /// tick keep the list useful without turning the phone into a heater.
  static const _kAutoPingBatch = 24;

  List<Profile> _staleProfiles({required bool considerTcp}) {
    final now = DateTime.now();
    final stale = <Profile>[];
    for (final p in profiles) {
      if (pingIsFresh(pingMeasuredAt[p.id], now, displayedPingMaxAge)) {
        continue;
      }
      if (considerTcp &&
          pingIsFresh(tcpPingMeasuredAt[p.id], now, displayedPingMaxAge)) {
        continue;
      }
      stale.add(p);
    }
    int rank(Profile p) {
      var score = 0;
      if (p.id == selectedProfileId) score -= 100;
      if (favoriteIds.contains(p.id)) score -= 50;
      if (pings[p.id] != null || tcpPings[p.id] != null) score -= 20;
      return score;
    }

    stale.sort((a, b) {
      final byRank = rank(a).compareTo(rank(b));
      return byRank != 0 ? byRank : a.name.compareTo(b.name);
    });
    return stale;
  }

  void _pingStaleBatch() {
    if (profiles.isEmpty || pinging || measuringSpeed) return;
    final stale = _staleProfiles(considerTcp: false);
    if (stale.isEmpty) return;
    unawaited(
      pingServers(
        candidates: stale.take(_kAutoPingBatch).toList(growable: false),
      ),
    );
  }

  /// Through-probing needs to stop the live route, so while connected use a
  /// direct TCP probe instead. It is labelled as TCP in the list; it never
  /// replaces a through result, so Smart Connect cannot mistake it for one.
  void _pingStaleBatchTcp() {
    if (profiles.isEmpty || pinging || measuringSpeed) return;
    final stale = _staleProfiles(considerTcp: true);
    if (stale.isEmpty) return;
    unawaited(
      pingServers(
        candidates: stale.take(_kAutoPingBatch).toList(growable: false),
        tcpOnly: true,
      ),
    );
  }

  Future<void> setAutoPingInterval(AutoPingInterval v) async {
    if (autoPingInterval == v) return;
    autoPingInterval = v;
    _syncAutoPingTimer();
    notifyListeners();
    _saveSoon();
  }

  /// True while the Flutter UI is on screen (see [setAppForeground]).
  var _appForeground = true;

  /// Called from the lifecycle observer. Background auto-pinging was pure
  /// battery drain: the results were never on screen.
  void setAppForeground(bool foreground) {
    if (_appForeground == foreground) return;
    _appForeground = foreground;
    _syncAutoPingTimer();
  }

  void _syncAutoPingTimer() {
    _autoPingTimer?.cancel();
    _autoPingTimer = null;
    if (!autoPing || !_appForeground) return;
    _autoPingTimer = Timer.periodic(autoPingInterval.duration, (_) {
      if (!autoPing || pinging || measuringSpeed) return;
      if (vpnStatus == VpnUiStatus.connecting || profiles.isEmpty) return;
      // A connected through-probe would stop the live route. Use direct TCP
      // for the rolling refresh instead; disconnected runs still use the
      // real through-probe.
      if (vpnStatus == VpnUiStatus.connected &&
          pingMethod == PingMethod.through) {
        _pingStaleBatchTcp();
      } else {
        _pingStaleBatch();
      }
    });
  }

  Future<void> setMeasureServerSpeed(bool v) async {
    measureServerSpeed = v;
    notifyListeners();
    _saveSoon();
    if (v) {
      if (pingMethod != PingMethod.through) {
        pingMethod = PingMethod.through;
        notifyListeners();
      }
      // Batch pings are latency-only; measure the selected node so enabling
      // the setting shows a real number instead of silently doing nothing.
      unawaited(_pingSelectedNode());
    } else {
      speeds.clear();
      notifyListeners();
    }
  }

  Future<void> setCompactMode(bool v) async {
    compactMode = v;
    notifyListeners();
    _saveSoon();
  }

  Future<void> setDenseUi(bool v) async {
    if (denseUi == v) return;
    denseUi = v;
    notifyListeners();
    _saveSoon();
  }

  Future<void> setDiagLogEnabled(bool v) async {
    if (diagLogEnabled == v) return;
    diagLogEnabled = v;
    notifyListeners();
    _saveSoon();
    await _pushDiagSettings();
  }

  Future<void> setDiagLogLevel(DiagLogLevel v) async {
    if (diagLogLevel == v) return;
    diagLogLevel = v;
    notifyListeners();
    _saveSoon();
    await _pushDiagSettings();
  }

  /// Mirrors the setting into the native writer so a disabled journal costs
  /// nothing: the Kotlin side drops lines before formatting them.
  Future<void> _pushDiagSettings() async {
    try {
      await _bridge.setDiagLogSettings(
        enabled: diagLogEnabled,
        verbose: diagLogLevel == DiagLogLevel.verbose,
      );
    } catch (_) {}
  }

  Future<void> setSimpleServerList(bool v) async {
    simpleServerList = v;
    notifyListeners();
    _saveSoon();
  }

  Future<void> setGridServerList(bool v) async {
    if (gridServerList == v) return;
    gridServerList = v;
    notifyListeners();
    _saveSoon();
  }

  Future<void> setAppThemeMode(AppThemeMode v) async {
    if (appThemeMode == v) return;
    appThemeMode = v;
    notifyListeners();
    _saveSoon();
  }

  Future<void> setAppPalette(AppPalette v) async {
    if (appPalette == v) return;
    appPalette = v;
    notifyListeners();
    _saveSoon();
  }

  Future<void> setAppLockEnabled(bool v) async {
    if (appLockEnabled == v) return;
    appLockEnabled = v;
    notifyListeners();
    _saveSoon();
  }

  Future<void> setCloseToTray(bool v) async {
    if (closeToTray == v) return;
    closeToTray = v;
    notifyListeners();
    _saveSoon();
  }

  Future<void> setWindowsAutostart(bool v) async {
    if (windowsAutostart == v) return;
    windowsAutostart = v;
    notifyListeners();
    _saveSoon();
  }

  Future<void> setWindowsHotkeys(bool v) async {
    if (windowsHotkeys == v) return;
    windowsHotkeys = v;
    notifyListeners();
    _saveSoon();
  }

  Future<void> setWindowsProtocolHandlers(bool v) async {
    if (windowsProtocolHandlers == v) return;
    windowsProtocolHandlers = v;
    notifyListeners();
    _saveSoon();
  }

  Future<void> setSmoothScrolling(bool v) async {
    if (smoothScrolling == v) return;
    smoothScrolling = v;
    notifyListeners();
    _saveSoon();
  }

  Future<void> setDesktopLogHeight(int v) async {
    final n = v.clamp(96, 480);
    if (desktopLogHeight == n) return;
    desktopLogHeight = n;
    _saveSoon();
  }

  void setDesktopTableCols(Map<String, int> v) {
    desktopTableCols = Map<String, int>.from(v);
    _saveSoon();
  }

  Future<void> setDesktopUiScalePercent(int v) async {
    final n = _clampUiScale(v);
    if (desktopUiScalePercent == n) return;
    desktopUiScalePercent = n;
    uiScaleListenable.value = n;
    notifyListeners();
    _saveSoon();
  }

  Future<void> setHidePersonalInfo(bool v) async {
    if (hidePersonalInfo == v) return;
    hidePersonalInfo = v;
    notifyListeners();
    _saveSoon();
  }

  /// Tile / shortcut / share entry. Returns a snack message when import succeeds.
  Future<String?> handleExternalAction(String action, String? text) async {
    switch (action) {
      case 'connect':
        if (vpnStatus == VpnUiStatus.connected ||
            vpnStatus == VpnUiStatus.connecting) {
          return null;
        }
        await connect();
        return null;
      case 'disconnect':
        await disconnect();
        return null;
      case 'toggle':
        if (vpnStatus == VpnUiStatus.connected ||
            vpnStatus == VpnUiStatus.connecting) {
          await disconnect();
        } else {
          await connect();
        }
        return null;
      case 'import':
        final raw = text?.trim() ?? '';
        if (raw.isEmpty) return null;
        await addSubscription(raw);
        return t.linksImported;
      default:
        return null;
    }
  }

  Future<void> setShowOutlines(bool v) async {
    if (showOutlines == v) return;
    showOutlines = v;
    notifyListeners();
    _saveSoon();
  }

  Future<void> setSwipeSubscriptions(bool v) async {
    swipeSubscriptions = v;
    notifyListeners();
    _saveSoon();
  }

  Future<void> setShowConnectSteps(bool v) async {
    showConnectSteps = v;
    if (!v) _stepsPinnedOpen = false;
    notifyListeners();
    _saveSoon();
  }

  bool get connectStepsExpanded {
    if (connectTrace == null) return false;
    if (_stepsHiddenThisAttempt) return false;
    if (_stepsPinnedOpen) return true;
    if (vpnStatus == VpnUiStatus.connecting || vpnStatus == VpnUiStatus.error) {
      return showConnectSteps;
    }
    return false;
  }

  void toggleConnectSteps() {
    if (connectTrace == null) return;
    if (connectStepsExpanded) {
      _stepsHiddenThisAttempt = true;
      _stepsPinnedOpen = false;
    } else {
      _stepsPinnedOpen = true;
      _stepsHiddenThisAttempt = false;
    }
    notifyListeners();
  }

  /// Cycles active subscription. [delta] −1 = previous, +1 = next.
  Future<bool> cycleSubscription(int delta) async {
    if (subscriptions.length < 2) return false;
    final current = activeSubscriptionId;
    var idx = subscriptions.indexWhere((s) => s.id == current);
    if (idx < 0) idx = 0;
    final next = (idx + delta) % subscriptions.length;
    final normalized = next < 0 ? next + subscriptions.length : next;
    await switchSubscription(subscriptions[normalized].id);
    return true;
  }

  Future<void> setSortMode(ServerSortMode v) async {
    sortMode = v;
    _invalidateProfileViews();
    notifyListeners();
    _saveSoon();
  }

  Future<void> setPingMethod(PingMethod v) async {
    // The primary latency and Smart Connect always use a verified path.
    if (v == PingMethod.tcp) {
      final profile = selectedProfile;
      if (profile != null) await pingProfile(profile);
      return;
    }
    pingMethod = PingMethod.through;
    notifyListeners();
    _saveSoon();
    unawaited(pingServers());
  }

  Future<void> setPingTestUrl(String raw) async {
    pingTestUrl = normalizePingTestUrl(raw);
    notifyListeners();
    _saveSoon();
    if (pingMethod == PingMethod.through) unawaited(pingServers());
  }

  Future<void> addPingTestUrl(String raw) async {
    if (raw.trim().isEmpty) return;
    final url = normalizePingTestUrl(raw);
    pingTestUrlCustom = mergePingTestUrlCustom(
      saved: pingTestUrlCustom,
      candidate: url,
    );
    pingTestUrl = url;
    notifyListeners();
    _saveSoon();
    if (pingMethod == PingMethod.through) unawaited(pingServers());
  }

  Future<void> removePingTestUrl(String raw) async {
    final url = normalizePingTestUrl(raw);
    pingTestUrlCustom = pingTestUrlCustom
        .where((e) => e != url)
        .toList(growable: false);
    if (pingTestUrl == url) {
      pingTestUrl = kDefaultPingTestUrl;
    }
    notifyListeners();
    _saveSoon();
  }

  GeoRouteSet? get selectedGeoRouteSet =>
      GeoRouteCatalog.find(geoRouteSets, geoRouteId);

  RoutePolicy get routePolicy {
    final set = selectedGeoRouteSet;
    final geodataMode =
        (geoRouteId == 'russia' ||
                geoRouteId == 'iran' ||
                geoRouteId == 'china') &&
            GeodataCatalog.isAvailable
        ? GeoRoutingMode.geodata
        : GeoRoutingMode.inline;
    return RoutePolicy(
      geoId: geoRouteId,
      geoDomains: set?.domains ?? const [],
      bypassMode: bypassMode,
      packages: bypassPackages,
      hosts: [
        ...bypassHosts,
        if (russianServicesDirect) ...russianServiceDomains,
      ],
      adblockEnabled: adblockEnabled,
      adblockDomains: adblockEnabled ? AdblockCatalog.domains : const [],
      geoRoutingMode: geodataMode,
      geodataDir: GeodataCatalog.datDir,
    );
  }

  GeodataInstallInfo? get geodataInstall => GeodataCatalog.installInfo();

  /// Domain split / adblock need a routing datapath (not native AWG / Android TT TUN).
  bool get domainRoutingSupported {
    final profile = selectedProfile;
    final core =
        activeCore ??
        (profile == null
            ? null
            : CoreRouter.resolve(profile, preference: corePreference).core);
    if (core == VpnCoreId.amneziaWg) return false;
    if (core == VpnCoreId.trusttunnel && !isDesktopHost) return false;
    return true;
  }

  String geodataStatusLine() {
    final info = geodataInstall;
    final core = activeCore?.wireName;
    if (info == null || !info.readyFor(coreId: core, geoId: geoRouteId)) {
      return t.geodataNotInstalled;
    }
    final parts = <String>[];
    for (final f in info.files) {
      final mb = (f.bytes / (1024 * 1024)).toStringAsFixed(
        f.bytes >= 10 * 1024 * 1024 ? 0 : 1,
      );
      parts.add('${f.name} ${mb}MB');
    }
    return parts.join(' · ');
  }

  Future<GeodataTarget> importGeodataFromUrl(String url) async {
    geodataImporting = true;
    lastError = null;
    notifyListeners();
    try {
      final kind = await GeodataCatalog.importFromUrl(url);
      await GeodataCatalog.ensureInstalled(force: true);
      _reloadRouteIfConnected();
      return kind;
    } finally {
      geodataImporting = false;
      notifyListeners();
    }
  }

  /// Wi‑Fi download of Xray `geoip.dat` + `geosite.dat` (~90 MB).
  ///
  /// Not in the APK. sing-box Russia already uses the tiny bundled `.srs`.
  Future<List<GeodataTarget>> downloadBundledXrayDat() async {
    geodataImporting = true;
    lastError = null;
    notifyListeners();
    try {
      final kinds = await GeodataCatalog.installMissingXrayDat();
      await GeodataCatalog.ensureInstalled(force: true);
      _reloadRouteIfConnected();
      return kinds;
    } finally {
      geodataImporting = false;
      notifyListeners();
    }
  }

  Future<GeodataTarget> importGeodataFromPicker() async {
    geodataImporting = true;
    lastError = null;
    notifyListeners();
    try {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: const ['dat', 'srs'],
      );
      if (file == null) {
        throw GeodataImportException('cancelled');
      }
      final name = file.name;
      GeodataTarget kind;
      if (file.path != null && file.path!.isNotEmpty) {
        kind = await GeodataCatalog.importFromPath(file.path!, hint: name);
      } else {
        final bytes = await file.readAsBytes();
        kind = await GeodataCatalog.importBytes(name, bytes);
      }
      await GeodataCatalog.ensureInstalled(force: true);
      _reloadRouteIfConnected();
      return kind;
    } finally {
      geodataImporting = false;
      notifyListeners();
    }
  }

  String geodataImportLabel(GeodataTarget kind) => switch (kind) {
    GeodataTarget.geoip => 'geoip.dat',
    GeodataTarget.geosite => 'geosite.dat',
    GeodataTarget.geoipRuSrs => 'geoip-ru.srs',
    GeodataTarget.geositeRuInsideSrs => 'geosite-ru-available-only-inside.srs',
  };

  Future<void> setAdblockEnabled(bool v) async {
    if (adblockEnabled == v) return;
    adblockEnabled = v;
    notifyListeners();
    _saveSoon();
    _reloadRouteIfConnected();
  }

  Future<void> setKillSwitch(bool v) async {
    if (killSwitch == v) return;
    killSwitch = v;
    notifyListeners();
    _saveSoon();
    // Rebuild the live TUN so setBlocking() takes effect without a manual
    // disconnect. Always-on/lockdown still lives in Android VPN settings.
    _reloadRouteIfConnected();
  }

  /// Verifies the live path: exit IP, country, DNS resolver and IPv6.
  Future<LeakCheckResult> runConnectionLeakCheck() async {
    final core = activeCore;
    final profile = selectedProfile;
    if (vpnStatus != VpnUiStatus.connected || core == null || profile == null) {
      return const LeakCheckResult(
        verdict: LeakVerdict.unavailable,
        error: 'not-connected',
      );
    }
    final socks = liveSocksPort(core, profile);
    final sw = Stopwatch()..start();
    // Hard ceiling on top of the per-request timeouts. The sheet must always
    // end with an answer (even "timeout"), never an endless spinner.
    final result =
        await runLeakCheck(
          socksPort: socks,
          directIsTunnel: isTunOnlyLiveCore(core),
          expectedCountry: profile.countryCode,
          ipv6Enabled: tunTech.enableIpv6,
        ).timeout(
          const Duration(seconds: 15),
          onTimeout: () => const LeakCheckResult(
            verdict: LeakVerdict.unavailable,
            error: 'timeout',
          ),
        );
    unawaited(
      _bridge.appendDiagLog(
        tag: 'leak',
        message:
            'done ms=${sw.elapsedMilliseconds} verdict=${result.verdict.name} '
            'error=${result.error ?? '-'} socks=${socks ?? 'direct'}',
      ),
    );
    return result;
  }

  /// Native TUN builders read `_thujia_tun.block_on_drop` and call
  /// `VpnService.Builder.setBlocking(true)`. Non-JSON configs (AWG INI,
  /// TrustTunnel TOML) are left untouched; Android always-on covers those.
  String _applyKillSwitch(String config) {
    if (!killSwitch) return config;
    try {
      final decoded = jsonDecode(config);
      if (decoded is! Map) return config;
      final root = Map<String, dynamic>.from(decoded);
      final rawTun = root['_thujia_tun'];
      final tun = rawTun is Map
          ? Map<String, dynamic>.from(rawTun)
          : <String, dynamic>{};
      tun['block_on_drop'] = true;
      root['_thujia_tun'] = tun;
      return jsonEncode(root);
    } catch (_) {
      return config;
    }
  }

  Future<void> setBypassMode(AppBypassMode v) async {
    if (bypassMode == v) return;
    bypassMode = v;
    notifyListeners();
    _saveSoon();
    _reloadRouteIfConnected();
  }

  Future<void> setBypassPackages(List<String> packages) async {
    bypassPackages = packages.toSet().toList()..sort();
    notifyListeners();
    _saveSoon();
    _reloadRouteIfConnected();
  }

  Future<void> setBypassHosts(List<String> hosts) async {
    final seen = <String>{};
    bypassHosts = [
      for (final line in hosts)
        if (line.trim().isNotEmpty && seen.add(line.trim())) line.trim(),
    ];
    notifyListeners();
    _saveSoon();
    _reloadRouteIfConnected();
  }

  Future<void> setGeoRouteId(String id) async {
    final next = id.trim();
    if (next != GeoRouteSet.offId &&
        GeoRouteCatalog.find(geoRouteSets, next) == null) {
      return;
    }
    final resolved = next.isEmpty ? GeoRouteSet.offId : next;
    if (geoRouteId == resolved) return;
    geoRouteId = resolved;
    notifyListeners();
    _saveSoon();
    _reloadRouteIfConnected();
  }

  Future<void> upsertGeoRouteSet(GeoRouteSet set) async {
    final cleaned = set.copyWith(
      domains: BypassHostLists.normalizeDomainLines(set.domains),
      nameRu: set.nameRu.trim().isEmpty ? set.nameEn.trim() : set.nameRu.trim(),
      nameEn: set.nameEn.trim().isEmpty ? set.nameRu.trim() : set.nameEn.trim(),
    );
    if (cleaned.id.isEmpty ||
        cleaned.id == GeoRouteSet.offId ||
        cleaned.nameEn.isEmpty) {
      return;
    }
    final i = geoRouteSets.indexWhere((e) => e.id == cleaned.id);
    if (i >= 0) {
      geoRouteSets = [...geoRouteSets]..[i] = cleaned;
    } else {
      geoRouteSets = [...geoRouteSets, cleaned];
    }
    geoRouteSets = GeoRouteCatalog.merge(geoRouteSets);
    notifyListeners();
    _saveSoon();
  }

  Future<void> deleteGeoRouteSet(String id) async {
    if (id == GeoRouteSet.offId) return;
    final existing = GeoRouteCatalog.find(geoRouteSets, id);
    if (existing == null || existing.builtin) return;
    geoRouteSets = [
      for (final s in geoRouteSets)
        if (s.id != id) s,
    ];
    if (geoRouteId == id) geoRouteId = GeoRouteSet.offId;
    notifyListeners();
    _saveSoon();
  }

  Future<void> resetGeoRouteSet(String id) async {
    GeoRouteSet? builtin;
    for (final b in GeoRouteCatalog.builtins) {
      if (b.id == id) {
        builtin = b;
        break;
      }
    }
    if (builtin == null) return;
    geoRouteSets = [
      for (final s in geoRouteSets)
        if (s.id == id) builtin else s,
    ];
    geoRouteSets = GeoRouteCatalog.merge(geoRouteSets);
    notifyListeners();
    _saveSoon();
  }

  Future<void> setCountryFilter(String? code) async {
    countryFilter = (code == null || code.isEmpty) ? null : code.toUpperCase();
    _invalidateProfileViews();
    notifyListeners();
    _saveSoon();
  }

  Future<void> setProtocolFilterMode(ProtocolFilterMode mode) async {
    protocolFilterMode = mode;
    if (mode == ProtocolFilterMode.any) {
      protocolSelection = {};
    }
    _invalidateProfileViews();
    notifyListeners();
    _saveSoon();
  }

  Future<void> toggleProtocolInFilter(ProxyProtocol protocol) async {
    if (protocolFilterMode == ProtocolFilterMode.any) {
      protocolFilterMode = ProtocolFilterMode.only;
      protocolSelection = {protocol};
    } else if (protocolSelection.contains(protocol)) {
      protocolSelection = {...protocolSelection}..remove(protocol);
    } else {
      protocolSelection = {...protocolSelection, protocol};
    }
    _invalidateProfileViews();
    notifyListeners();
    _saveSoon();
  }

  Future<void> clearFilters() async {
    countryFilter = null;
    protocolFilterMode = ProtocolFilterMode.any;
    protocolSelection = {};
    latencyFilter = LatencyFilter.all;
    _invalidateProfileViews();
    notifyListeners();
    _saveSoon();
  }

  Future<void> setLatencyFilter(LatencyFilter filter) async {
    latencyFilter = filter;
    _invalidateProfileViews();
    notifyListeners();
    _saveSoon();
  }

  Future<void> setCountryLabelMode(CountryLabelMode mode) async {
    countryLabelMode = mode;
    notifyListeners();
    _saveSoon();
  }

  Future<void> addSubscription(String url, {String? name}) async {
    final trimmed = url.trim();
    if (trimmed.isEmpty) throw Exception(t.pasteUrlHint);
    final isRemoteUrl = _looksLikeRemoteUrl(trimmed);
    final shareProfile = isRemoteUrl
        ? UriParsers.parseShareLink(trimmed, id: 'preview')
        : null;
    if (!isRemoteUrl || shareProfile?.protocol == ProxyProtocol.httpProxy) {
      await importShareLinks(trimmed, name: name);
      return;
    }
    busy = true;
    lastError = null;
    notifyListeners();
    try {
      final loaded = await fetchFirstValidSubscription(
        urls: [trimmed],
        fetch: _fetchSubscription,
      );
      final fetched = loaded.result;
      final parsed = loaded.profiles;
      final idx = subscriptions.indexWhere((s) => s.url.trim() == trimmed);
      if (idx >= 0) {
        final live = _liveProfileIfHeld(subscriptions[idx].id);
        subscriptions[idx].profiles = retainProfileIds(
          subscriptions[idx].profiles,
          parsed,
        );
        subscriptions[idx].groups = _mergeGroupSelections(
          subscriptions[idx].groups,
          loaded.groups,
        );
        _keepLiveProfile(subscriptions[idx], live);
        subscriptions[idx].updatedAt = DateTime.now();
        if (fetched.userinfo != null) {
          subscriptions[idx].userinfo = fetched.userinfo;
        }
        subscriptions[idx].updateIntervalHours = fetched.updateIntervalHours;
        if (name != null && name.trim().isNotEmpty) {
          subscriptions[idx].name = name.trim();
        }
        activeSubscriptionId = subscriptions[idx].id;
      } else {
        final sub = Subscription(
          id: _uuid.v4(),
          name: (name != null && name.trim().isNotEmpty)
              ? name.trim()
              : (fetched.title ?? _host(trimmed)),
          url: trimmed,
          profiles: parsed,
          groups: loaded.groups,
          updatedAt: DateTime.now(),
          userinfo: fetched.userinfo,
          updateIntervalHours: fetched.updateIntervalHours,
        );
        subscriptions = [...subscriptions, sub];
        activeSubscriptionId = sub.id;
      }
      _prunePingCache();
      _validateActiveGroup();
      countryFilter = null;
      _fixSelection(retainIfMissing: _tunnelHeld);
      _markSubsDirty();
      await _save();
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  /// Direct first; while connected, falls back to the tunnel's local SOCKS
  /// (on Android this app is excluded from its own VPN, so a blocked
  /// subscription domain stayed unreachable even with the tunnel up).
  Future<SubscriptionFetchResult> _fetchSubscription(String url) {
    final core = activeCore;
    final profile = selectedProfile;
    final port =
        vpnStatus == VpnUiStatus.connected && core != null && profile != null
        ? liveSocksPort(core, profile)
        : null;
    return _fetcher.fetch(url, tunnelSocksPort: port);
  }

  /// Local SOCKS of the live tunnel when this app's own traffic does not go
  /// through it (Android services exclude the app; AWG/TrustTunnel do not
  /// and have no SOCKS, so the default route is already the tunnel).
  int? _appBypassSocksPort() {
    if (isDesktopHost || vpnStatus != VpnUiStatus.connected) return null;
    final core = activeCore;
    final profile = selectedProfile;
    if (core == null || profile == null) return null;
    return liveSocksPort(core, profile);
  }

  final _refreshing = <String>{};

  bool isRefreshingSubscription(String id) => _refreshing.contains(id);
  bool get subscriptionsRefreshing => _refreshing.isNotEmpty;

  Future<SubscriptionRefreshPlan?> refreshSubscription(
    String id, {
    bool confirm = true,
  }) async {
    final sub = subscriptions.where((s) => s.id == id).firstOrNull;
    if (sub == null) return null;
    if (sub.isLocal) return null;
    // Double-tap on "refresh" used to fetch the same subscription twice and
    // race the two results into the list.
    if (!_refreshing.add(id)) return null;
    busy = true;
    notifyListeners();
    try {
      final loaded = await fetchFirstValidSubscription(
        urls: [sub.url, ...sub.mirrors],
        fetch: _fetchSubscription,
      );
      final previousKeys = sub.profiles.map((p) => p.identityKey).toSet();
      final incomingKeys = loaded.profiles.map((p) => p.identityKey).toSet();
      final plan = SubscriptionRefreshPlan(
        subscriptionId: sub.id,
        subscriptionName: sub.name,
        incoming: loaded.profiles,
        groups: loaded.groups,
        fetched: loaded.result,
        added: loaded.profiles
            .where((p) => !previousKeys.contains(p.identityKey))
            .toList(),
        removed: sub.profiles
            .where((p) => !incomingKeys.contains(p.identityKey))
            .toList(),
        live: _liveProfileIfHeld(sub.id),
      );
      final protocolCounts = <String, int>{};
      for (final profile in loaded.profiles) {
        protocolCounts[profile.protocol.name] =
            (protocolCounts[profile.protocol.name] ?? 0) + 1;
      }
      unawaited(
        _bridge.appendDiagLog(
          tag: 'subs',
          level: 'I',
          message:
              'refresh ${sub.name}: current=${sub.profiles.length} '
              'incoming=${loaded.profiles.length} '
              'added=${plan.added.length} removed=${plan.removed.length} '
              'bytes=${loaded.result.body.length} protocols=$protocolCounts',
        ),
      );
      // Manual refresh: stage the result for the confirmation sheet.
      if (confirm && !subRefreshAutoConfirm) return plan;
      // Background refresh must never silently drop servers.
      if (!confirm && !subRefreshAutoConfirm && plan.removed.isNotEmpty) {
        sub.updatedAt = DateTime.now();
        _markSubsDirty();
        await _save();
        unawaited(
          _bridge.appendDiagLog(
            tag: 'subs',
            level: 'W',
            message:
                'refresh skipped ${sub.name}: ${plan.removed.length} removals '
                'need confirmation',
          ),
        );
        return plan;
      }
      await applySubscriptionRefresh(plan);
      return null;
    } finally {
      _refreshing.remove(id);
      busy = false;
      notifyListeners();
    }
  }

  /// Applies a staged subscription refresh (confirmed by the user or by the
  /// auto-confirm setting).
  Future<void> applySubscriptionRefresh(SubscriptionRefreshPlan plan) async {
    final sub = subscriptions
        .where((s) => s.id == plan.subscriptionId)
        .firstOrNull;
    if (sub == null) return;
    sub.profiles = retainProfileIds(sub.profiles, plan.incoming);
    sub.groups = _mergeGroupSelections(sub.groups, plan.groups);
    _keepLiveProfile(sub, plan.live);
    sub.updatedAt = DateTime.now();
    if (plan.fetched.userinfo != null) sub.userinfo = plan.fetched.userinfo;
    sub.updateIntervalHours = plan.fetched.updateIntervalHours;
    if (activeSubscriptionId == sub.id) {
      _fixSelection(retainIfMissing: _tunnelHeld);
    }
    _prunePingCache();
    _validateActiveGroup();
    _markSubsDirty();
    await _save();
    notifyListeners();
  }

  Future<SubscriptionRefreshPlan?> refreshActiveSubscription() async {
    final id = activeSubscriptionId;
    if (id == null) throw Exception(t.emptySubs);
    return refreshSubscription(id);
  }

  /// Refreshes every remote subscription and returns how many failed.
  ///
  /// The old version swallowed each error, so "обновить все" with no network
  /// looked like it had simply done nothing. Background-style apply: additions
  /// are safe, removals wait for a manual confirmation.
  Future<int> refreshAllSubscriptions() async {
    var failed = 0;
    for (final sub in List.of(subscriptions)) {
      if (sub.isLocal) continue;
      try {
        await refreshSubscription(sub.id, confirm: false);
      } catch (e) {
        failed++;
        unawaited(
          _bridge.appendDiagLog(
            tag: 'subs',
            level: 'W',
            message: 'update all failed for ${sub.id}: $e',
          ),
        );
      }
    }
    return failed;
  }

  Future<void> removeSubscription(String id) async {
    subscriptions = subscriptions.where((s) => s.id != id).toList();
    if (activeGroupSubId == id) {
      activeGroupSubId = null;
      activeGroupName = null;
    }
    if (activeSubscriptionId == id) {
      activeSubscriptionId = subscriptions.isEmpty
          ? null
          : subscriptions.first.id;
      countryFilter = null;
      _fixSelection();
      _validateActiveGroup();
    }
    _prunePingCache();
    _markSubsDirty();
    await _save();
    notifyListeners();
  }

  Future<void> renameSubscription(String id, String name) async {
    final n = name.trim();
    if (n.isEmpty) return;
    for (final s in subscriptions) {
      if (s.id == id) {
        s.name = n;
        break;
      }
    }
    _markSubsDirty();
    await _save();
    notifyListeners();
  }

  Future<void> setSubscriptionSources(
    String id,
    List<String> mirrors,
    int quota,
  ) async {
    final sub = subscriptions.where((s) => s.id == id).firstOrNull;
    if (sub == null || sub.isLocal) return;
    final clean = <String>[];
    for (final raw in mirrors) {
      final url = raw.trim();
      final uri = Uri.tryParse(url);
      if (uri == null ||
          !(uri.isScheme('http') || uri.isScheme('https')) ||
          uri.host.isEmpty) {
        throw const FormatException('Mirror URL must be http(s)');
      }
      if (url != sub.url && !clean.contains(url)) clean.add(url);
    }
    sub.mirrors = clean;
    sub.smartQuota = quota.clamp(0, 100).toInt();
    _markSubsDirty();
    await _save();
    notifyListeners();
  }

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
    _prunePingCache();
    countryFilter = null;
    _fixSelection();
    _markSubsDirty();
    await _save();
    notifyListeners();
  }

  /// Files above this size are parsed/decoded off the UI isolate. Isolate
  /// startup costs ~10-30 ms on ARM, so small payloads stay inline.
  static const _kParseIsolateBytes = 48 * 1024;

  Future<int> importShareLinks(
    String raw, {
    String? name,
    String? intoId,
  }) async {
    // A pasted 1000-link list is CPU-bound; keep the frame pump alive.
    final parsed = raw.length > _kParseIsolateBytes
        ? await compute(_parseLinksIsolate, raw)
        : SubscriptionParser.parseDetailed(raw);
    if (parsed.profiles.isEmpty) throw Exception(t.noNodes);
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
          profiles: parsed.profiles,
          groups: parsed.groups,
          updatedAt: DateTime.now(),
          isLocal: true,
        );
        subscriptions = [...subscriptions, target];
      } else {
        final existing = <String>{
          for (final p in target.profiles) (p.rawUri ?? p.id),
        };
        final merged = [...target.profiles];
        for (final p in parsed.profiles) {
          final key = p.rawUri ?? p.id;
          if (!existing.contains(key)) {
            merged.add(p);
            existing.add(key);
          }
        }
        target.profiles = merged;
        target.groups = _mergeGroupSelections(target.groups, parsed.groups);
        target.updatedAt = DateTime.now();
        target.isLocal = true;
      }
      activeSubscriptionId = target.id;
      _prunePingCache();
      _validateActiveGroup();
      countryFilter = null;
      _fixSelection(retainIfMissing: _tunnelHeld);
      _markSubsDirty();
      await _save();
      return parsed.profiles.length;
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<void> removeProfileFromSubscription(
    String subId,
    String profileId,
  ) async {
    final sub = subscriptions.where((s) => s.id == subId).firstOrNull;
    if (sub == null) return;
    sub.profiles = sub.profiles.where((p) => p.id != profileId).toList();
    sub.updatedAt = DateTime.now();
    if (selectedProfileId == profileId) {
      selectedProfileId = sub.profiles.isEmpty ? null : sub.profiles.first.id;
    }
    _markSubsDirty();
    await _save();
    notifyListeners();
  }

  Future<void> switchSubscription(String id) async {
    if (id == activeSubscriptionId) return;
    await _cancelPing();
    if (vpnStatus == VpnUiStatus.connected ||
        vpnStatus == VpnUiStatus.connecting) {
      await disconnect();
    }
    activeSubscriptionId = id;
    if (activeGroupSubId != id) {
      activeGroupSubId = null;
      activeGroupName = null;
    }
    countryFilter = null;
    _fixSelection();
    _validateActiveGroup();
    _invalidateProfileViews();
    notifyListeners();
    _saveSoon();
  }

  Future<void> selectProfile(String id, {bool fromAuto = false}) async {
    if (id == selectedProfileId) {
      if (!fromAuto &&
          (connectionGroup != ConnectionGroupMode.single ||
              activeProxyGroup != null)) {
        connectionGroup = ConnectionGroupMode.single;
        activeGroupSubId = null;
        activeGroupName = null;
        notifyListeners();
        _saveSoon();
      }
      return;
    }
    if (!fromAuto) {
      _holdAutoSelect = true;
      connectionGroup = ConnectionGroupMode.single;
      activeGroupSubId = null;
      activeGroupName = null;
    }
    selectedProfileId = id;
    notifyListeners();
    _saveSoon();
    final live =
        vpnStatus == VpnUiStatus.connected ||
        vpnStatus == VpnUiStatus.connecting ||
        vpnStatus == VpnUiStatus.error;
    if (!live) return;

    _selectDebounce?.cancel();
    // Longer debounce: rapid taps must not stack STOP/START races.
    _selectDebounce = Timer(const Duration(milliseconds: 550), () {
      unawaited(_reconnectAfterSelect());
    });
  }

  /// Adblock / geo / split-tunnel live in the TUN JSON. Toggle does nothing
  /// until the tunnel is rebuilt.
  void _reloadRouteIfConnected() {
    final live =
        vpnStatus == VpnUiStatus.connected ||
        vpnStatus == VpnUiStatus.connecting;
    if (!live) return;
    _routeReloadDebounce?.cancel();
    _routeReloadDebounce = Timer(const Duration(milliseconds: 400), () {
      unawaited(_reconnectAfterSelect());
    });
  }

  bool _recentlyFailed(String id) {
    final at = _connectFailedAt[id];
    return at != null &&
        DateTime.now().difference(at) < const Duration(minutes: 3);
  }

  /// Alive profiles sorted by the freshest latency first.
  List<Profile> _groupCandidatesNow() {
    final now = DateTime.now();
    final list = <Profile>[];
    for (final p in profiles) {
      if (!_eligibleForAutoVpn(p)) continue;
      if (_recentlyFailed(p.id)) continue;
      if (!pingIsFresh(pingMeasuredAt[p.id], now, displayedPingMaxAge)) {
        continue;
      }
      if (pings[p.id] == null) continue;
      list.add(p);
    }
    list.sort(
      (a, b) => (pings[a.id] ?? 1 << 30).compareTo(pings[b.id] ?? 1 << 30),
    );
    return list;
  }

  Profile? _selectedGroupCandidate(List<Profile> list) {
    final id = selectedProfileId;
    if (id == null) return null;
    for (final p in list) {
      if (p.id == id) return p;
    }
    return null;
  }

  /// Lowest fresh verified latency for the Lowest chip, if any.
  int? get bestGroupPing {
    final list = _groupCandidatesNow();
    if (list.isEmpty) return null;
    if (connectionGroup == ConnectionGroupMode.lowest) {
      final selected = _selectedGroupCandidate(list);
      if (selected != null) return pings[selected.id];
    }
    return pings[list.first.id];
  }

  /// Latency of the node Balance is using (or will use on the first tap), so
  /// the row does not show a number for a different server.
  int? get balanceGroupPing {
    final list = _groupCandidatesNow();
    if (list.isEmpty) return null;
    if (connectionGroup == ConnectionGroupMode.balance) {
      final selected = _selectedGroupCandidate(list);
      if (selected != null) return pings[selected.id];
    }
    return pings[list.first.id];
  }

  /// Small ranked slice for the first Lowest/Balance tap. Probing all 133
  /// nodes before the first connect would make the row feel broken; the
  /// background ping fills the rest of the list later.
  List<Profile> _groupPingSubset({int limit = 16}) {
    final now = DateTime.now();
    final list = <Profile>[
      for (final p in profiles)
        if (_eligibleForAutoVpn(p) &&
            !_recentlyFailed(p.id) &&
            !pingIsFresh(pingMeasuredAt[p.id], now, displayedPingMaxAge))
          p,
    ];
    list.sort((a, b) {
      final pa = pings[a.id] ?? 1 << 30;
      final pb = pings[b.id] ?? 1 << 30;
      if (pa != pb) return pa.compareTo(pb);
      return a.name.compareTo(b.name);
    });
    return list.take(limit).toList(growable: false);
  }

  /// A verified node for the virtual Lowest / Balance row.
  Profile? pickGroupNode({bool advance = false}) {
    final list = _groupCandidatesNow();
    if (list.isEmpty) return null;
    if (connectionGroup == ConnectionGroupMode.lowest && !advance) {
      return list.first;
    }
    if (advance) _balanceCursor++;
    return list[_balanceCursor % list.length];
  }

  Subscription? get _activeSub =>
      subscriptions.where((s) => s.id == activeSubscriptionId).firstOrNull;

  /// Groups shipped by the panel for the active subscription.
  List<ProxyGroup> get activeProxyGroups => _activeSub?.groups ?? const [];

  ProxyGroup? get activeProxyGroup {
    final sub = _activeSub;
    final name = activeGroupName;
    if (sub == null || name == null || activeGroupSubId != sub.id) return null;
    return sub.groups.where((g) => g.name == name).firstOrNull;
  }

  /// Expand a group to connectable profiles. Auto groups also require the same
  /// eligibility Smart Connect uses, so a dead/blocked member is never picked.
  List<Profile> proxyGroupMembers(ProxyGroup group, {bool autoOnly = true}) {
    final sub = _activeSub;
    if (sub == null) return const [];
    final all = resolveProxyGroupMembers(
      group: group,
      allGroups: sub.groups,
      profiles: sub.profiles,
    );
    final out = <Profile>[];
    for (final p in all) {
      if (p.protocol == ProxyProtocol.panelInbound ||
          p.protocol == ProxyProtocol.mtproto ||
          p.protocol == ProxyProtocol.unknown) {
        continue;
      }
      if (!p.canConnect(preference: corePreference)) continue;
      if (autoOnly && !_eligibleForAutoVpn(p)) continue;
      if (autoOnly && _recentlyFailed(p.id)) continue;
      out.add(p);
    }
    return out;
  }

  /// Pick a member according to the panel group type.
  Profile? pickProxyGroupMember(
    ProxyGroup group, {
    bool advance = false,
    String? memberName,
  }) {
    final members = proxyGroupMembers(
      group,
      autoOnly: group.type != ProxyGroupType.select,
    );
    if (members.isEmpty) return null;
    int? ping(String id) => displayPing(id);
    switch (group.type) {
      case ProxyGroupType.select:
        final wanted = memberName ?? group.selected;
        if (wanted != null) {
          final hit = members.where((p) => p.name == wanted).firstOrNull;
          if (hit != null) return hit;
        }
        return members.first;
      case ProxyGroupType.urlTest:
        final alive = members.where((p) => ping(p.id) != null).toList()
          ..sort(
            (a, b) => (ping(a.id) ?? 1 << 30).compareTo(ping(b.id) ?? 1 << 30),
          );
        if (alive.isEmpty) return members.first;
        if (advance && selectedProfileId != null) {
          final idx = alive.indexWhere((p) => p.id == selectedProfileId);
          if (idx >= 0) return alive[(idx + 1) % alive.length];
        }
        return alive.first;
      case ProxyGroupType.fallback:
        final alive = members.where((p) => ping(p.id) != null).toList();
        if (advance && selectedProfileId != null) {
          final idx = members.indexWhere((p) => p.id == selectedProfileId);
          if (idx >= 0) {
            for (var i = idx + 1; i < members.length; i++) {
              if (ping(members[i].id) != null) return members[i];
            }
            for (var i = 0; i <= idx; i++) {
              if (ping(members[i].id) != null) return members[i];
            }
          }
        }
        return alive.isNotEmpty ? alive.first : members.first;
      case ProxyGroupType.loadBalance:
        final key = '${activeGroupSubId ?? ''}::${group.name}';
        var cursor = _groupCursors[key] ?? 0;
        if (advance) cursor++;
        _groupCursors[key] = cursor;
        final alive = members.where((p) => ping(p.id) != null).toList();
        if (alive.isEmpty) return members[cursor % members.length];
        return alive[cursor % alive.length];
      case ProxyGroupType.unknown:
        return members.first;
    }
  }

  /// Representative ping for a real group row.
  int? proxyGroupPing(ProxyGroup group) {
    if (activeProxyGroup?.name == group.name && selectedProfileId != null) {
      final selected = displayPing(selectedProfileId!);
      if (selected != null) return selected;
    }
    final pick = pickProxyGroupMember(group, advance: false);
    return pick == null ? null : displayPing(pick.id);
  }

  void _validateActiveGroup() {
    if (activeProxyGroup != null) return;
    activeGroupSubId = null;
    activeGroupName = null;
  }

  /// A refresh rebuilds groups from the panel; keep the user's select choice.
  List<ProxyGroup> _mergeGroupSelections(
    List<ProxyGroup> old,
    List<ProxyGroup> incoming,
  ) {
    final byName = {for (final g in old) g.name: g};
    for (final g in incoming) {
      final prev = byName[g.name];
      if (prev?.selected != null && g.type == ProxyGroupType.select) {
        g.selected = prev!.selected;
      }
    }
    return incoming;
  }

  Future<void> setActiveProxyGroup(
    ProxyGroup group, {
    String? memberName,
    bool connectNow = true,
  }) async {
    final sub = _activeSub;
    if (sub == null) return;
    final gen = ++_groupSelectGen;
    activeGroupSubId = sub.id;
    activeGroupName = group.name;
    connectionGroup = ConnectionGroupMode.single;
    if (memberName != null && group.type == ProxyGroupType.select) {
      group.selected = memberName;
      _markSubsDirty();
      _saveSoon();
    }
    var pick = pickProxyGroupMember(group, memberName: memberName);
    if (pick == null) {
      // A group row must work on the first tap, like the virtual rows.
      notifyListeners();
      final candidates = proxyGroupMembers(
        group,
        autoOnly: group.type != ProxyGroupType.select,
      ).take(16).toList();
      if (candidates.isNotEmpty) {
        await pingServers(
          candidates: candidates,
          interactive: true,
          latencyOnly: true,
        );
      }
      if (gen != _groupSelectGen || activeProxyGroup?.name != group.name) {
        return;
      }
      pick = pickProxyGroupMember(group, memberName: memberName);
    }
    if (pick == null) {
      lastError = t.groupEmpty;
      notifyListeners();
      return;
    }
    selectedProfileId = pick.id;
    _holdAutoSelect = true;
    notifyListeners();
    _saveSoon();
    if (!connectNow) return;
    final live =
        vpnStatus == VpnUiStatus.connected ||
        vpnStatus == VpnUiStatus.connecting;
    if (live) {
      await _reconnectAfterSelect();
    } else {
      await connect();
    }
  }

  /// Tapping Lowest/Balance selects a real node and connects. Balance advances
  /// on every reconnect so the session is not pinned to one dead-ish server.
  Future<void> setConnectionGroupMode(
    ConnectionGroupMode mode, {
    bool connectNow = true,
  }) async {
    final wasMode = connectionGroup;
    connectionGroup = mode;
    // A virtual Lowest/Balance row takes over from a real panel group.
    activeGroupSubId = null;
    activeGroupName = null;
    if (mode == ConnectionGroupMode.single) {
      notifyListeners();
      return;
    }
    final gen = ++_groupSelectGen;
    // First tap on Balance starts from the best node; later reconnects rotate.
    final advance =
        mode == ConnectionGroupMode.balance &&
        wasMode == ConnectionGroupMode.balance;
    var pick = pickGroupNode(advance: advance);
    if (pick == null) {
      // A group row must work without asking the user to ping first. Probe a
      // small ranked slice with the fast pool, latency only, then pick.
      notifyListeners();
      final subset = _groupPingSubset();
      if (subset.isNotEmpty) {
        await pingServers(
          candidates: subset,
          interactive: true,
          latencyOnly: true,
        );
      }
      if (gen != _groupSelectGen || connectionGroup != mode) return;
      pick = pickGroupNode(advance: advance);
    }
    if (pick == null) {
      lastError = t.groupNeedsPing;
      notifyListeners();
      return;
    }
    selectedProfileId = pick.id;
    _holdAutoSelect = true;
    notifyListeners();
    _saveSoon();
    if (!connectNow) return;
    final live =
        vpnStatus == VpnUiStatus.connected ||
        vpnStatus == VpnUiStatus.connecting;
    if (live) {
      await _reconnectAfterSelect();
    } else {
      await connect();
    }
  }

  /// Swap to the next verified node after a failed attempt.
  void _advanceGroupForRetry() {
    if (smartConnect) return;
    final real = activeProxyGroup;
    if (real != null) {
      final next = pickProxyGroupMember(real, advance: true);
      if (next != null) selectedProfileId = next.id;
      return;
    }
    if (connectionGroup == ConnectionGroupMode.single) return;
    final next = pickGroupNode(advance: true);
    if (next != null) selectedProfileId = next.id;
  }

  Future<void> _reconnectAfterSelect() async {
    final gen = ++_selectGen;
    // A pending auto-reconnect would race this switch with a second connect.
    _reconnectTimer?.cancel();
    _netCheckTimer?.cancel();
    _reconnectTimer = null;
    lastError = null;
    _suppressDisconnectStatus = true;
    vpnStatus = VpnUiStatus.connecting;
    connectTrace = null;
    _armConnectWatchdog();
    notifyListeners();
    await _pausePingForRoute();
    var handoff = false;
    try {
      // Stop native only — do not flip UI to disconnected (that races START).
      await _bridge.stop();
      activeCore = null;
      if (gen != _selectGen) return;
      await Future<void>.delayed(const Duration(milliseconds: 500));
      if (gen != _selectGen) return;
      final profile = selectedProfile;
      if (!canConnectProfile(profile)) {
        _suppressDisconnectStatus = false;
        _clearConnectWatchdog();
        lastError = connectBlockMessage(profile);
        vpnStatus = VpnUiStatus.error;
        notifyListeners();
        return;
      }
      _didXrayFallback = false;
      _sessionCoreOverride = null;
      _autoCoreFallbackBusy = false;
      _suppressStaleCoreError = false;
      handoff = true;
      await connect(keepConnectingUi: true);
    } catch (_) {
      if (gen != _selectGen) return;
      _suppressDisconnectStatus = false;
    } finally {
      if (!handoff) unawaited(_resumePingAfterRoute());
    }
  }

  bool get _pingRoutePaused => _pingRoutePausedEpoch != 0;

  /// Stop probe processes without dropping the queue. In-flight replies from
  /// the previous epoch are ignored.
  Future<void> _pausePingForRoute() async {
    _pingRouteEpoch++;
    _pingRoutePausedEpoch = _pingRouteEpoch;
    if ((pinging || measuringSpeed) && pingMethod == PingMethod.through) {
      await _bridge.probeStop();
    }
  }

  /// After the tunnel has settled, wait for routes then let the same ping run on.
  Future<void> _resumePingAfterRoute() async {
    final epoch = _pingRoutePausedEpoch;
    if (epoch == 0) return;
    await Future<void>.delayed(const Duration(milliseconds: 400));
    if (_pingRoutePausedEpoch != epoch) return;
    _pingRoutePausedEpoch = 0;
  }

  Future<void> _waitPingRouteClear(int gen) async {
    final sw = Stopwatch()..start();
    while (gen == _pingGen && _pingRoutePaused && (pinging || measuringSpeed)) {
      // A route change whose resume never arrived (throw inside the unawaited
      // pause, cancelled reconnect) used to park this loop forever: `pinging`
      // stayed true, the Ping button stayed disabled and the progress banner
      // ticked until the app was restarted.
      if (sw.elapsed > const Duration(seconds: 20)) {
        _pingRoutePausedEpoch = 0;
        break;
      }
      await Future<void>.delayed(const Duration(milliseconds: 40));
    }
  }

  bool _acceptPingProbe(int gen, int epoch) {
    return pingResultIsCurrent(
      gen: gen,
      currentGen: _pingGen,
      epoch: epoch,
      currentEpoch: _pingRouteEpoch,
      routeHeld: _pingRoutePaused,
    );
  }

  Future<void> _cancelPing() async {
    _pingGen++;
    final wasBusy = pinging || measuringSpeed;
    _batchMeasuresSpeed = false;
    pinging = false;
    measuringSpeed = false;
    pingPendingIds.clear();
    _clearPingProgress();
    if (!wasBusy) return;
    if (pingMethod == PingMethod.through) {
      await _bridge.probeStop();
    }
    notifyListeners();
  }

  Future<void> _pingSelectedNode() async {
    if (_selectedPingBusy) return;
    _selectedPingBusy = true;
    try {
      await _pingSelectedNodeInner();
    } finally {
      _selectedPingBusy = false;
    }
  }

  Future<void> _pingSelectedNodeInner() async {
    final profile = selectedProfile;
    if (profile == null) return;
    if (pinging || measuringSpeed) return;
    try {
      if (pingMethod != PingMethod.through) {
        final ms = await _ping.ping(profile, method: pingMethod);
        _onPingUpdate(profile.id, ms);
        return;
      }
      final url = socksFriendlyThroughUrl(pingTestUrl);
      const xrayBasePort = 18765;
      const boxBasePort = 18780;
      const wgBasePort = 18800;
      if (PingService.isWireGuardThrough(profile)) {
        if (vpnStatus == VpnUiStatus.connected &&
            profile.id != selectedProfileId) {
          return;
        }
        final liveTun =
            vpnStatus == VpnUiStatus.connected &&
            profile.id == selectedProfileId &&
            (activeCore == VpnCoreId.amneziaWg ||
                activeCore == VpnCoreId.singbox);
        if (liveTun) {
          final useAmneziaSidecar =
              PingService.isAmneziaWg(profile) &&
              activeCore == VpnCoreId.amneziaWg;
          final result = await _bridge.urlTestThrough(
            coreId: useAmneziaSidecar ? 'awg' : 'singbox',
            configJson: '{}',
            url: url,
            // Android excludes this app from the libbox VPN: the default
            // route would measure the bare network, so use the mixed inbound.
            listenPort:
                !isDesktopHost &&
                    !useAmneziaSidecar &&
                    activeCore == VpnCoreId.singbox
                ? SingboxConfigBuilder.mixedListenPort
                : 0,
            measureSpeed: measureServerSpeed,
            measureLatency: true,
            useLiveInbound: true,
          );
          _applyThroughResult(profile.id, result);
          return;
        }
        if (PingService.isAmneziaWg(profile)) {
          if (vpnStatus == VpnUiStatus.connected) return;
          // Native sing-box carries the live tunnel, but its WireGuard
          // endpoint does not pass traffic inside the isolated probe process.
          // Desktop uses the :awg sidecar; Android falls back to host RTT.
          if (!isDesktopHost) {
            final ms = await _ping.endpointPing(profile);
            _applyHostPing(profile.id, ms);
            return;
          }
          final result = await _bridge.urlTestThrough(
            coreId: 'awg',
            configJson: AwgConfigBuilder.buildConnectPayload(profile),
            url: url,
            listenPort: 0,
            measureSpeed: measureServerSpeed,
            measureLatency: true,
          );
          _applyThroughResult(profile.id, result);
          await _bridge.probeStop();
          return;
        }
        var ob = Map<String, dynamic>.from(
          UriParsers.effectiveOutbound(profile),
        );
        ob = await SingboxConfigBuilder.resolveWireGuardPeer(ob);
        final config = SingboxConfigBuilder.buildWireGuardProbe(
          ob,
          listenPort: wgBasePort,
        );
        final result = await _bridge.urlTestThrough(
          coreId: 'singbox',
          configJson: config,
          url: url,
          listenPort: wgBasePort,
          measureSpeed: measureServerSpeed,
          measureLatency: true,
        );
        _applyThroughResult(profile.id, result);
        await _bridge.probeStop();
        return;
      }
      if (PingService.isUdpTunnel(profile)) {
        _onPingUpdate(profile.id, null);
        return;
      }
      final resolved = CoreRouter.resolve(profile, preference: corePreference);
      if (!PingService.canProbeThrough(profile, core: resolved.core) ||
          !resolved.isOk) {
        return;
      }
      final core = resolved.core!;
      if (PingService.isSocksSidecarProbe(profile, core: core)) {
        final livePort = liveSocksPort(core, profile);
        final useLive =
            livePort != null &&
            vpnStatus == VpnUiStatus.connected &&
            profile.id == selectedProfileId &&
            activeCore == core;
        if (vpnStatus == VpnUiStatus.connected && !useLive) {
          return;
        }
        final port = useLive ? livePort : probeSocksPort(core);
        final configText = _sidecarProbeConfig(core, profile, port);
        if (configText.isEmpty) return;
        final result = await _bridge.urlTestThroughSocks(
          coreId: core.wireName,
          configText: configText,
          url: url,
          socksPort: port,
          measureSpeed: measureServerSpeed,
          useLiveSocks: useLive,
        );
        _applyThroughResult(profile.id, result);
        await _bridge.probeStop();
        return;
      }
      if (vpnStatus == VpnUiStatus.connected) {
        final httpPort = liveHttpPort(core, profile);
        if (httpPort != null && activeCore == core) {
          final result = await _bridge.urlTestThrough(
            coreId: core.wireName,
            configJson: '{}',
            url: url,
            listenPort: httpPort,
            measureSpeed: measureServerSpeed,
            measureLatency: true,
            useLiveInbound: true,
          );
          _applyThroughResult(profile.id, result);
          await _bridge.appendDiagLog(
            tag: 'ping',
            message:
                'live-http ${profile.protocol.name} ms=${result.latencyMs} '
                'mbps=${result.mbps}',
          );
          return;
        }
        final live = liveSocksPort(core, profile);
        if (live != null && activeCore == core) {
          final result = await _bridge.urlTestThroughSocks(
            coreId: core.wireName,
            configText: '{}',
            url: url,
            socksPort: live,
            measureSpeed: measureServerSpeed,
            useLiveSocks: true,
          );
          _applyThroughResult(profile.id, result);
          return;
        }
        return;
      }
      final engine = switch (core) {
        VpnCoreId.xray => 'xray',
        VpnCoreId.mihomo => 'mihomo',
        _ => 'singbox',
      };
      final listenPort = switch (core) {
        VpnCoreId.xray => xrayBasePort,
        VpnCoreId.mihomo => 18790,
        _ => boxBasePort,
      };
      final config = switch (core) {
        VpnCoreId.xray => XrayConfigBuilder.buildProbe(
          profile,
          listenPort: listenPort,
        ),
        VpnCoreId.mihomo => MihomoConfigBuilder.buildProbe(
          profile,
          listenPort: listenPort,
        ),
        _ => SingboxConfigBuilder.buildProbe(profile, listenPort: listenPort),
      };
      final result = await _bridge.urlTestThrough(
        coreId: engine,
        configJson: config,
        url: url,
        listenPort: listenPort,
        measureSpeed: measureServerSpeed,
        measureLatency: true,
      );
      _applyThroughResult(profile.id, result);
      await _bridge.probeStop();
    } catch (e) {
      unawaited(
        _bridge.appendDiagLog(
          tag: 'ping',
          level: 'W',
          message: 'selected-node failed: $e',
        ),
      );
    }
  }

  void _applyThroughResult(String id, ThroughProbeResult result) {
    // Platforms already sanitize; do not re-drop real nearby RTTs as «dead».
    _onPingUpdate(id, result.latencyMs, sanitizeThrough: false);
    // Batch pings do not request a download, so mbps stays null there. A
    // selected-node or single-node ping does, and its result belongs in the
    // speed column.
    if (result.mbps != null) speeds[id] = result.mbps;
    _schedulePingUi();
  }

  void _applyHostPing(String id, int? ms) {
    tcpPings[id] = ms;
    _onPingUpdate(id, null, sanitizeThrough: false);
  }

  int? displayPing(String id, {DateTime? now}) {
    final at = now ?? DateTime.now();
    if (pingIsFresh(pingMeasuredAt[id], at, displayedPingMaxAge)) {
      return pings[id];
    }
    // A direct TCP probe is not a tunnel check, but it is still a useful
    // latency while the VPN is connected and through-probing is paused.
    if (pingIsFresh(tcpPingMeasuredAt[id], at, displayedPingMaxAge)) {
      return tcpPings[id];
    }
    return null;
  }

  /// True when [displayPing] is showing a direct TCP probe, not the tunnel.
  bool isTcpPing(String id, {DateTime? now}) {
    final at = now ?? DateTime.now();
    return !pingIsFresh(pingMeasuredAt[id], at, displayedPingMaxAge) &&
        pingIsFresh(tcpPingMeasuredAt[id], at, displayedPingMaxAge);
  }

  /// TCP because the method is TCP, or because auto-ping fell back to it
  /// while the tunnel was connected.
  bool isTcpDisplayPing(String id, {DateTime? now}) =>
      pingMethod == PingMethod.tcp || isTcpPing(id, now: now);

  bool isPingStale(String id, {DateTime? now}) {
    final at = now ?? DateTime.now();
    final hasAny = pings[id] != null || tcpPings[id] != null;
    return hasAny &&
        !pingIsFresh(pingMeasuredAt[id], at, displayedPingMaxAge) &&
        !pingIsFresh(tcpPingMeasuredAt[id], at, displayedPingMaxAge);
  }

  int? _freshSmartPing(String id, DateTime now) =>
      pingIsFresh(pingMeasuredAt[id], now, smartPingMaxAge) ? pings[id] : null;

  Future<void> pingProfile(Profile profile) async {
    pingPendingIds.add(profile.id);
    notifyListeners();
    try {
      final ms = await _ping.ping(profile, method: PingMethod.tcp);
      tcpPings[profile.id] = ms;
      tcpPingMeasuredAt[profile.id] = DateTime.now();
      pingPendingIds.remove(profile.id);
      notifyListeners();
    } catch (_) {
      pingPendingIds.remove(profile.id);
      notifyListeners();
    }
  }

  /// Per-node action: use the live tunnel for the active server, otherwise
  /// fall back to the same batch path (which labels TCP results explicitly).
  Future<void> pingNode(Profile profile) async {
    if (vpnStatus == VpnUiStatus.connected &&
        pingMethod == PingMethod.through &&
        profile.id == selectedProfileId) {
      await _pingSelectedNode();
      return;
    }
    await pingServers(candidates: [profile], interactive: true);
  }

  Future<void> pingServers({
    bool onlyMissing = false,
    bool onlyStale = false,
    bool interactive = false,
    List<Profile>? candidates,
    bool forSmart = false,
    bool latencyOnly = false,
    bool tcpOnly = false,
  }) async {
    if (profiles.isEmpty) return;
    if (vpnStatus == VpnUiStatus.connecting && !forSmart) return;
    // A through-probe starts a sidecar and can tear down the live route.
    // While connected, manual, header and auto batches use direct TCP
    // instead; Smart Connect explicitly asks for through (`forSmart`) and
    // owns the restart.
    if (!forSmart &&
        vpnStatus == VpnUiStatus.connected &&
        pingMethod == PingMethod.through) {
      tcpOnly = true;
    }
    final now = DateTime.now();
    final targets =
        candidates ??
        (onlyStale
            ? [
                for (final p in profiles)
                  if (!pingIsFresh(
                    pingMeasuredAt[p.id],
                    now,
                    displayedPingMaxAge,
                  ))
                    p,
              ]
            : PingService.selectTargets(
                profiles: profiles,
                pings: {for (final p in profiles) p.id: displayPing(p.id)},
                onlyMissing: onlyMissing,
              ));
    if (targets.isEmpty) return;
    await _cancelPing();
    final gen = ++_pingGen;
    pinging = true;
    // Batch pings stay latency-only. A 1 MB speed download per node pushed a
    // 24-node batch past the 28 s channel budget, so Dart timed out and marked
    // every node dead. Speed is measured for one explicitly pinged node.
    final singleTarget = candidates != null && candidates.length == 1;
    measuringSpeed =
        !tcpOnly &&
        pingMethod == PingMethod.through &&
        measureServerSpeed &&
        interactive &&
        singleTarget &&
        !latencyOnly;
    _batchMeasuresSpeed = measuringSpeed;
    pingViaTcp = tcpOnly;
    pingPendingIds
      ..clear()
      ..addAll(targets.map((p) => p.id));
    pingTargetIds = {for (final p in targets) p.id};
    pingTargetCount = targets.length;
    pingStartedAt = DateTime.now();
    pingPhase = PingProgressPhase.starting;
    _armPingTick();
    _invalidateProfileViews();
    _pingUiTimer?.cancel();
    _pingUiTimer = null;
    notifyListeners();
    final protoCounts = <String, int>{};
    for (final p in targets) {
      final k = p.protocol.name;
      protoCounts[k] = (protoCounts[k] ?? 0) + 1;
    }
    await _bridge.appendDiagLog(
      tag: 'ping',
      message:
          'start method=${pingMethod.name} targets=${targets.length}/'
          '${profiles.length} onlyMissing=$onlyMissing onlyStale=$onlyStale '
          'interactive=$interactive tcpOnly=$tcpOnly '
          'throughWorkers=${interactive ? kPingThroughWorkersInteractive : kPingThroughWorkersBackground} '
          'speed=$measuringSpeed '
          'protos=$protoCounts url=${normalizePingTestUrl(pingTestUrl)}',
    );
    try {
      if (!tcpOnly && (pingMethod == PingMethod.through || forSmart)) {
        await _pingThroughAll(gen, targets, interactive: interactive);
      } else {
        _setPingPhase(PingProgressPhase.tcp);
        var pendingTcp = List<Profile>.from(targets);
        var tcpWaves = 0;
        while (pendingTcp.isNotEmpty) {
          await _waitPingRouteClear(gen);
          if (gen != _pingGen || (!pinging && !measuringSpeed)) break;
          final epoch = _pingRouteEpoch;
          final wave = pendingTcp;
          final retry = <Profile>[];
          await _ping.pingAll(
            wave,
            method: tcpOnly ? PingMethod.tcp : pingMethod,
            concurrency: interactive
                ? kPingTcpWorkersInteractive
                : kPingTcpWorkersBackground,
            onUpdate: (id, ms) {
              if (!_acceptPingProbe(gen, epoch)) {
                final missed = wave.where((e) => e.id == id).firstOrNull;
                if (missed != null) retry.add(missed);
                return;
              }
              if (tcpOnly) {
                _onTcpPingUpdate(id, ms);
              } else {
                _onPingUpdate(id, ms);
              }
            },
          );
          if (gen != _pingGen || retry.isEmpty) break;
          if (++tcpWaves > _kMaxPingRetryWaves) break;
          pendingTcp = retry;
        }
      }
      if (gen != _pingGen) return;
      final source = tcpOnly ? tcpPings : pings;
      final alive = targets.where((p) => source[p.id] != null).length;
      final dead = targets.length - alive;
      await _bridge.appendDiagLog(
        tag: 'ping',
        message:
            'done alive=$alive dead=$dead method=${pingMethod.name} '
            'tcpOnly=$tcpOnly',
      );
    } finally {
      if (gen == _pingGen) {
        await _waitPingRouteClear(gen);
      }
      if (gen == _pingGen) {
        _setPingPhase(PingProgressPhase.finishing);
        if (tcpOnly) {
          _finalizeTcpPingBatch(gen);
        } else {
          _finalizePingBatch(gen);
        }
        pinging = false;
        measuringSpeed = false;
        _batchMeasuresSpeed = false;
        _clearPingProgress();
        notifyListeners();
        if (tcpOnly &&
            interactive &&
            vpnStatus == VpnUiStatus.connected &&
            pingMethod == PingMethod.through) {
          // The list just got TCP numbers; refresh the active server through
          // the live tunnel so the header and its row show real latency.
          unawaited(_pingSelectedNode());
        }
        if (pingMethod == PingMethod.through && !tcpOnly) {
          unawaited(_bridge.probeStop());
        }
      }
    }
  }

  bool _eligibleForAutoVpn(Profile profile) {
    if (isSmartBlocked(profile)) return false;
    final pref = smartConnect ? VpnCorePreference.auto : corePreference;
    if (!profile.canConnect(preference: pref)) return false;
    if (!protocolAllowed(profile.protocol)) return false;
    final core = CoreRouter.resolve(profile, preference: pref).core;
    return core != null && core != VpnCoreId.telegram;
  }

  /// Dump UI/VPN state into the native diag ring before share/export.
  Future<void> dumpDiagSnapshot({String reason = 'manual'}) async {
    final protoCounts = <String, int>{};
    for (final p in profiles) {
      final k = p.protocol.name;
      protoCounts[k] = (protoCounts[k] ?? 0) + 1;
    }
    final sel = selectedProfile;
    final lines = <String>[
      '===== app state ($reason) =====',
      'vpnStatus=${vpnStatus.name} activeCore=${activeCore?.wireName ?? '-'} '
          'pref=${corePreference.name} smart=$smartConnect '
          'protoFilter=${protocolFilterMode.name} '
          'protoSel=$_protocolSelectionNames',
      'pingMethod=${pingMethod.name} pinging=$pinging '
          'alive=${pings.values.where((e) => e != null).length}/'
          '${profiles.length} launchPolicy=${launchConnectPolicy.name}',
      'tech log=${tunTech.logLevel.name} trafficTrace=${tunTech.trafficTrace}',
      'subs=${subscriptions.length} activeSub=$activeSubscriptionId '
          'profiles=${profiles.length} protos=$protoCounts',
      if (sel != null)
        'selected=${sel.name} proto=${sel.protocol.name} '
            '${sel.server}:${sel.serverPort} '
            'awgConf=${'${sel.outbound['awg_conf'] ?? ''}'.contains('[Interface]')}',
      if (lastError != null && lastError!.isNotEmpty) 'lastError=$lastError',
    ];
    for (final line in lines) {
      await _bridge.appendDiagLog(tag: 'state', message: line);
    }
  }

  void _schedulePingUi() {
    _pingUiTimer ??= Timer(const Duration(milliseconds: 120), () {
      _pingUiTimer = null;
      _invalidatePingViews();
      notifyListeners();
    });
  }

  void _onPingUpdate(String id, int? ms, {bool sanitizeThrough = true}) {
    if (sanitizeThrough && pingMethod == PingMethod.through) {
      ms = sanitizeThroughPingMs(ms);
    }
    final now = DateTime.now();
    final previousAt = pingMeasuredAt[id];
    if (!pingIsFresh(previousAt, now, const Duration(minutes: 2))) {
      _recentThroughPings.remove(id);
    }
    pings[id] = ms;
    pingMeasuredAt[id] = now;
    if (ms != null && ms > 0 && pingMethod == PingMethod.through) {
      final history = _recentThroughPings.putIfAbsent(id, () => []);
      history.add(ms);
      if (history.length > 3) history.removeAt(0);
    } else if (ms == null) {
      _recentThroughPings.remove(id);
    }
    pingPendingIds.remove(id);
    if (vpnStatus == VpnUiStatus.connected && id == selectedProfileId) {
      _syncNotification();
    }
    _schedulePingUi();
    _savePingsSoon();
  }

  void _onTcpPingUpdate(String id, int? ms) {
    tcpPings[id] = ms;
    tcpPingMeasuredAt[id] = DateTime.now();
    pingPendingIds.remove(id);
    _schedulePingUi();
  }

  void _finalizeTcpPingBatch(int gen) {
    if (gen != _pingGen || pingPendingIds.isEmpty) return;
    final now = DateTime.now();
    for (final id in pingPendingIds) {
      tcpPings[id] = null;
      tcpPingMeasuredAt[id] = now;
    }
    pingPendingIds.clear();
    _invalidatePingViews();
    notifyListeners();
  }

  void _finalizePingBatch(int gen) {
    if (gen != _pingGen || pingPendingIds.isEmpty) return;
    for (final id in pingPendingIds) {
      pings[id] = null;
      pingMeasuredAt[id] = DateTime.now();
      _recentThroughPings.remove(id);
      if (measureServerSpeed) {
        speeds[id] = null;
      }
    }
    pingPendingIds.clear();
    _invalidatePingViews();
    notifyListeners();
    _saveSoon();
  }

  Future<void> _pingThroughAll(
    int gen,
    List<Profile> batch, {
    bool interactive = false,
  }) async {
    final url = socksFriendlyThroughUrl(pingTestUrl);
    const xrayBasePort = 18000;
    const boxBasePort = 18200;
    const wgBasePort = 18400;
    const mihomoBasePort = 18600;
    final throughWorkers = interactive
        ? kPingThroughWorkersInteractive
        : kPingThroughWorkersBackground;
    final socksWorkers = interactive
        ? kPingSocksWorkersInteractive
        : kPingSocksWorkersBackground;
    final wantSpeed = _batchMeasuresSpeed;
    final sidecarProbeCap = const Duration(seconds: 12);
    final groups = PingService.groupThroughTargets(
      batch: batch,
      preference: smartConnect ? VpnCorePreference.auto : corePreference,
      desktop: isDesktopHost,
    );
    final xray = groups.xray;
    final box = groups.box;
    final mihomo = groups.mihomo;
    final socks = groups.socks;
    final vanillaWg = groups.wireguard;
    final awg = groups.awgNative;
    final hostPing = groups.hostPing;
    await _bridge.appendDiagLog(
      tag: 'ping',
      message:
          'groups xray=${xray.length} box=${box.length} socks=${socks.length} '
          'wg=${vanillaWg.length} awg=${awg.length} host=${hostPing.length} '
          'mihomo=${mihomo.length}',
    );

    /// Bounded fan-out over the host-ping workers. `endpointPing` waits out a
    /// full connect timeout per dead node, so running it in a plain `for` loop
    /// made one unreachable subscription look like a frozen ping.
    Future<void> runHostPool(
      int count,
      Future<void> Function(int index) body,
    ) async {
      if (count <= 0) return;
      final n = kPingHostWorkers.clamp(1, count);
      var next = 0;
      Future<void> worker() async {
        while (true) {
          final i = next++;
          if (i >= count) return;
          await body(i);
        }
      }

      await Future.wait([for (var i = 0; i < n; i++) worker()]);
    }

    Future<void> runBatched(
      VpnCoreId probeEngine,
      List<Profile> group, {
      required int basePort,
      required int chunkSize,
    }) async {
      if (group.isEmpty) return;
      final engineWire = switch (probeEngine) {
        VpnCoreId.xray => 'xray',
        VpnCoreId.mihomo => 'mihomo',
        _ => 'singbox',
      };
      final n = chunkSize.clamp(1, kPingThroughWorkersInteractive);

      Future<_ProbeChunkOutcome> probeChunk(
        List<Profile> chunk, {
        required int listenBase,
      }) async {
        if (chunk.isEmpty) return _ProbeChunkOutcome.applied;
        await _waitPingRouteClear(gen);
        if (!pinging && !measuringSpeed) return _ProbeChunkOutcome.aborted;
        if (gen != _pingGen) return _ProbeChunkOutcome.aborted;
        final epoch = _pingRouteEpoch;
        _setPingPhase(switch (probeEngine) {
          VpnCoreId.xray => PingProgressPhase.xray,
          VpnCoreId.mihomo => PingProgressPhase.mihomo,
          _ => PingProgressPhase.singbox,
        });

        Future<ThroughProbeResult> probeOne(Profile p, int port) async {
          final config = switch (probeEngine) {
            VpnCoreId.xray => XrayConfigBuilder.buildProbe(p, listenPort: port),
            _ => SingboxConfigBuilder.buildProbe(p, listenPort: port),
          };
          return _bridge.urlTestThrough(
            coreId: engineWire,
            configJson: config,
            url: url,
            listenPort: port,
            measureSpeed: wantSpeed,
            measureLatency: true,
          );
        }

        Future<void> fillMissesSolo(
          List<Profile> nodes,
          List<ThroughProbeResult> results,
        ) async {
          final missIdx = <int>[
            for (var i = 0; i < nodes.length; i++)
              if (i >= results.length || results[i].latencyMs == null) i,
          ];
          if (missIdx.isEmpty) return;
          var next = 0;
          Future<void> worker() async {
            while (true) {
              if (!_acceptPingProbe(gen, epoch)) return;
              if (!pinging && !measuringSpeed) return;
              final slot = next++;
              if (slot >= missIdx.length) return;
              final i = missIdx[slot];
              try {
                final r = await probeOne(nodes[i], listenBase + i);
                if (!_acceptPingProbe(gen, epoch)) return;
                if (r.latencyMs != null) {
                  while (results.length <= i) {
                    results.add(const ThroughProbeResult());
                  }
                  results[i] = r;
                }
              } catch (_) {}
            }
          }

          final conc = throughBatchHttpConcurrency(
            desktop: isDesktopHost,
          ).clamp(1, missIdx.length);
          await Future.wait([for (var w = 0; w < conc; w++) worker()]);
        }

        void applyChunk(List<ThroughProbeResult> results) {
          for (var i = 0; i < chunk.length; i++) {
            final r = i < results.length
                ? results[i]
                : const ThroughProbeResult();
            _applyThroughResult(chunk[i].id, r);
          }
        }

        Future<List<ThroughProbeResult>> runBatchOnce() async {
          final ports = [for (var i = 0; i < chunk.length; i++) listenBase + i];
          final config = switch (probeEngine) {
            VpnCoreId.xray => XrayConfigBuilder.buildProbeBatch(
              chunk,
              basePort: listenBase,
            ),
            _ => SingboxConfigBuilder.buildProbeBatch(
              chunk,
              basePort: listenBase,
            ),
          };
          final raw = await _bridge.urlTestThroughBatch(
            coreId: engineWire,
            configJson: config,
            url: url,
            listenPorts: ports,
            measureSpeed: wantSpeed,
            measureLatency: true,
          );
          if (raw.length >= chunk.length) return raw;
          return [
            ...raw,
            for (var i = raw.length; i < chunk.length; i++)
              const ThroughProbeResult(),
          ];
        }

        try {
          var results = await runBatchOnce();
          if (gen != _pingGen) return _ProbeChunkOutcome.aborted;
          if (!_acceptPingProbe(gen, epoch)) return _ProbeChunkOutcome.stale;
          var alive = results.where((r) => r.latencyMs != null).length;
          // A whole chunk failing is usually a probe-core startup problem, not
          // every node being dead. One clean retry recovers it; recursively
          // splitting multiplied timeouts and made a full ping take minutes.
          if (alive == 0 && chunk.length > 1) {
            results = await runBatchOnce();
            if (gen != _pingGen) return _ProbeChunkOutcome.aborted;
            if (!_acceptPingProbe(gen, epoch)) return _ProbeChunkOutcome.stale;
            alive = results.where((r) => r.latencyMs != null).length;
          }
          final missIdx = <int>[
            for (var i = 0; i < chunk.length; i++)
              if (results[i].latencyMs == null) i,
          ];
          unawaited(
            _bridge.appendDiagLog(
              tag: 'ping',
              message:
                  'chunk $engineWire alive=$alive/${chunk.length} '
                  'stillDead=${missIdx.length}',
            ),
          );
          applyChunk(results);
          return _ProbeChunkOutcome.applied;
        } catch (_) {
          if (gen != _pingGen) return _ProbeChunkOutcome.aborted;
          if (!_acceptPingProbe(gen, epoch)) return _ProbeChunkOutcome.stale;
          // Last resort: probe each node alone. Do not recurse: a dead chunk
          // must cost one timeout per node, not a binary tree of them.
          final results = List<ThroughProbeResult>.filled(
            chunk.length,
            const ThroughProbeResult(),
            growable: true,
          );
          await fillMissesSolo(chunk, results);
          if (gen != _pingGen) return _ProbeChunkOutcome.aborted;
          if (!_acceptPingProbe(gen, epoch)) return _ProbeChunkOutcome.stale;
          applyChunk(results);
          return _ProbeChunkOutcome.applied;
        }
      }

      final parallel = throughParallelChunks(
        interactive: interactive,
        desktop: isDesktopHost,
      );
      var offset = 0;
      var waves = 0;
      while (offset < group.length) {
        await _waitPingRouteClear(gen);
        if (!pinging && !measuringSpeed) return;
        if (gen != _pingGen) return;
        final wave = <List<Profile>>[];
        final bases = <int>[];
        var cursor = offset;
        for (var p = 0; p < parallel && cursor < group.length; p++) {
          final end = (cursor + n).clamp(0, group.length);
          wave.add(group.sublist(cursor, end));
          bases.add(basePort + p * kPingThroughChunkPortStride);
          cursor = end;
        }
        final outcomes = await Future.wait([
          for (var i = 0; i < wave.length; i++)
            probeChunk(wave[i], listenBase: bases[i]),
        ]);
        if (outcomes.any((o) => o == _ProbeChunkOutcome.aborted)) return;
        if (outcomes.any((o) => o == _ProbeChunkOutcome.stale)) {
          if (++waves > _kMaxPingRetryWaves) return;
          continue;
        }
        waves = 0;
        offset = cursor;
      }
    }

    Future<void> runGroup(
      VpnCoreId probeEngine,
      List<Profile> group, {
      required int basePort,
      required int workers,
    }) async {
      if (group.isEmpty) return;
      _setPingPhase(switch (probeEngine) {
        VpnCoreId.xray => PingProgressPhase.xray,
        VpnCoreId.mihomo => PingProgressPhase.mihomo,
        _ => PingProgressPhase.singbox,
      });
      var pending = List<Profile>.from(group);
      var waves = 0;
      while (pending.isNotEmpty) {
        await _waitPingRouteClear(gen);
        if (!pinging && !measuringSpeed) return;
        if (gen != _pingGen) return;
        final wave = pending;
        final retry = <Profile>[];
        var next = 0;
        Future<void> worker(int workerId) async {
          final listenPort = basePort + workerId;
          while (true) {
            await _waitPingRouteClear(gen);
            if (!pinging && !measuringSpeed) return;
            if (gen != _pingGen) return;
            final idx = next++;
            if (idx >= wave.length) return;
            final p = wave[idx];
            final epoch = _pingRouteEpoch;
            var result = const ThroughProbeResult();
            try {
              final config = switch (probeEngine) {
                VpnCoreId.xray => XrayConfigBuilder.buildProbe(
                  p,
                  listenPort: listenPort,
                ),
                VpnCoreId.mihomo => MihomoConfigBuilder.buildProbe(
                  p,
                  listenPort: listenPort,
                ),
                _ => SingboxConfigBuilder.buildProbe(p, listenPort: listenPort),
              };
              final engineWire = switch (probeEngine) {
                VpnCoreId.xray => 'xray',
                VpnCoreId.mihomo => 'mihomo',
                _ => 'singbox',
              };
              result = await _bridge.urlTestThrough(
                coreId: engineWire,
                configJson: config,
                url: url,
                listenPort: listenPort,
                measureSpeed: wantSpeed,
                measureLatency: true,
              );
            } catch (_) {
              result = const ThroughProbeResult();
            }
            if (!_acceptPingProbe(gen, epoch)) {
              retry.add(p);
              continue;
            }
            _applyThroughResult(p.id, result);
          }
        }

        final n = workers.clamp(1, wave.length);
        await Future.wait([for (var w = 0; w < n; w++) worker(w)]);
        if (gen != _pingGen) return;
        if (retry.isEmpty) return;
        if (++waves > _kMaxPingRetryWaves) return;
        pending = List<Profile>.from(retry);
      }
    }

    Future<bool> probeSocksOne(Profile p, int workerSlot) async {
      await _waitPingRouteClear(gen);
      if (!pinging && !measuringSpeed) return true;
      if (gen != _pingGen) return true;
      final epoch = _pingRouteEpoch;
      final core = CoreRouter.resolve(
        p,
        preference: smartConnect ? VpnCorePreference.auto : corePreference,
      ).core;
      if (core == null) {
        if (!_acceptPingProbe(gen, epoch)) return false;
        _applyThroughResult(p.id, const ThroughProbeResult());
        return true;
      }
      try {
        final livePort = liveSocksPort(core, p);
        final useLive =
            livePort != null &&
            vpnStatus == VpnUiStatus.connected &&
            p.id == selectedProfileId &&
            activeCore == core;
        final port = useLive ? livePort : probeSocksPort(core) + workerSlot;
        final configText = _sidecarProbeConfig(core, p, port);
        if (configText.isEmpty) {
          if (!_acceptPingProbe(gen, epoch)) return false;
          _applyThroughResult(p.id, const ThroughProbeResult());
          return true;
        }
        final result = await _bridge.urlTestThroughSocks(
          coreId: core.wireName,
          configText: configText,
          url: url,
          socksPort: port,
          measureLatency: true,
          measureSpeed: wantSpeed,
          useLiveSocks: useLive,
        );
        if (!_acceptPingProbe(gen, epoch)) return false;
        _applyThroughResult(p.id, result);
        return true;
      } catch (_) {
        if (!_acceptPingProbe(gen, epoch)) return false;
        _applyThroughResult(p.id, const ThroughProbeResult());
        return true;
      }
    }

    Future<bool> probeSocksOneBounded(Profile p, int workerSlot) async {
      try {
        return await probeSocksOne(p, workerSlot).timeout(sidecarProbeCap);
      } on TimeoutException {
        if (gen != _pingGen) return true;
        if (_pingRoutePaused) return false;
        _applyThroughResult(p.id, const ThroughProbeResult());
        return true;
      }
    }

    Future<void> runVanillaWgGroup(List<Profile> group) async {
      if (group.isEmpty) return;
      _setPingPhase(PingProgressPhase.wireguard);
      final n = throughWorkers.clamp(1, kPingThroughWorkersInteractive);
      var offset = 0;
      var waves = 0;
      while (offset < group.length) {
        await _waitPingRouteClear(gen);
        if (!pinging && !measuringSpeed) return;
        if (gen != _pingGen) return;
        final end = (offset + n).clamp(0, group.length);
        final chunk = group.sublist(offset, end);
        final epoch = _pingRouteEpoch;
        var applied = false;
        try {
          final resolved = await Future.wait([
            for (final p in chunk)
              SingboxConfigBuilder.resolveWireGuardPeer(
                PingService.isAmneziaWg(p)
                    ? AwgConfigBuilder.wireGuardOutbound(p)
                    : Map<String, dynamic>.from(
                        UriParsers.effectiveOutbound(p),
                      ),
              ),
          ]);
          if (!_acceptPingProbe(gen, epoch)) continue;
          final ports = [for (var i = 0; i < chunk.length; i++) wgBasePort + i];
          final config = SingboxConfigBuilder.buildWireGuardProbeBatch(
            resolved,
            basePort: wgBasePort,
          );
          final results = await _bridge.urlTestThroughBatch(
            coreId: 'singbox',
            configJson: config,
            url: url,
            listenPorts: ports,
            measureSpeed: wantSpeed,
            measureLatency: true,
          );
          if (!_acceptPingProbe(gen, epoch)) continue;
          var chunkOk = true;
          // WireGuard nodes that lost the batch probe fall back to ICMP/TCP.
          // Doing that inline, one node at a time, meant a dead subscription
          // paid a full connect timeout per node before the wave could end.
          final fallback = <(Profile, ThroughProbeResult)>[];
          for (var i = 0; i < chunk.length; i++) {
            final r = i < results.length
                ? results[i]
                : const ThroughProbeResult();
            if (r.latencyMs != null) {
              _applyThroughResult(chunk[i].id, r);
            } else {
              fallback.add((chunk[i], r));
            }
          }
          await runHostPool(fallback.length, (i) async {
            if (!_acceptPingProbe(gen, epoch)) {
              chunkOk = false;
              return;
            }
            final (profile, r) = fallback[i];
            final ms = await _ping.endpointPing(profile);
            if (!_acceptPingProbe(gen, epoch)) {
              chunkOk = false;
              return;
            }
            if (ms != null) {
              _applyHostPing(profile.id, ms);
            } else {
              _applyThroughResult(profile.id, r);
            }
          });
          if (chunkOk) applied = true;
        } catch (_) {
          if (!_acceptPingProbe(gen, epoch)) continue;
          await runHostPool(chunk.length, (i) async {
            if (!_acceptPingProbe(gen, epoch)) return;
            final p = chunk[i];
            final ms = await _ping.endpointPing(p);
            if (!_acceptPingProbe(gen, epoch)) return;
            _applyHostPing(p.id, ms);
          });
          if (_acceptPingProbe(gen, epoch)) applied = true;
        }
        if (applied) {
          waves = 0;
          offset = end;
        } else if (++waves > _kMaxPingRetryWaves) {
          return;
        }
      }
    }

    Future<void> runEndpointGroup(List<Profile> group) async {
      if (group.isEmpty) return;
      _setPingPhase(PingProgressPhase.host);
      var pending = List<Profile>.from(group);
      var waves = 0;
      while (pending.isNotEmpty) {
        await _waitPingRouteClear(gen);
        if (!pinging && !measuringSpeed) return;
        if (gen != _pingGen) return;
        final wave = pending;
        final retry = <Profile>[];
        var next = 0;
        Future<void> worker() async {
          while (true) {
            await _waitPingRouteClear(gen);
            if (!pinging && !measuringSpeed) return;
            if (gen != _pingGen) return;
            final idx = next++;
            if (idx >= wave.length) return;
            final p = wave[idx];
            final epoch = _pingRouteEpoch;
            try {
              final ms = await _ping.endpointPing(p);
              if (!_acceptPingProbe(gen, epoch)) {
                retry.add(p);
                continue;
              }
              _applyHostPing(p.id, ms);
            } catch (_) {
              if (!_acceptPingProbe(gen, epoch)) {
                retry.add(p);
                continue;
              }
              _applyHostPing(p.id, null);
            }
          }
        }

        final n = kPingHostWorkers.clamp(1, wave.length);
        await Future.wait([for (var i = 0; i < n; i++) worker()]);
        if (gen != _pingGen) return;
        if (retry.isEmpty) return;
        if (++waves > _kMaxPingRetryWaves) return;
        pending = List<Profile>.from(retry);
      }
    }

    Future<void> runSocksGroup(List<Profile> group) async {
      if (group.isEmpty) return;
      _setPingPhase(PingProgressPhase.socks);
      var pending = List<Profile>.from(group);
      var waves = 0;
      while (pending.isNotEmpty) {
        await _waitPingRouteClear(gen);
        if (!pinging && !measuringSpeed) return;
        if (gen != _pingGen) return;
        final wave = pending;
        final retry = <Profile>[];
        if (socksWorkers > 1 && wave.length > 1) {
          var next = 0;
          Future<void> worker(int workerSlot) async {
            while (true) {
              await _waitPingRouteClear(gen);
              if (!pinging && !measuringSpeed) return;
              if (gen != _pingGen) return;
              final idx = next++;
              if (idx >= wave.length) return;
              final p = wave[idx];
              final ok = await probeSocksOneBounded(p, workerSlot);
              if (!ok) retry.add(p);
            }
          }

          final n = socksWorkers.clamp(1, wave.length);
          await Future.wait([for (var w = 0; w < n; w++) worker(w)]);
        } else {
          for (final p in wave) {
            if (!pinging && !measuringSpeed) return;
            if (gen != _pingGen) return;
            final ok = await probeSocksOneBounded(p, 0);
            if (!ok) retry.add(p);
          }
        }
        if (gen != _pingGen) return;
        if (retry.isEmpty) return;
        if (++waves > _kMaxPingRetryWaves) return;
        pending = List<Profile>.from(retry);
      }
    }

    Future<void> runAwgGroup(List<Profile> group) async {
      if (group.isEmpty) return;
      _setPingPhase(PingProgressPhase.awg);
      var index = 0;
      var staleRetries = 0;
      // True when this node's result is stale and the loop must `continue`.
      // Without the cap a flapping tunnel (new route epoch every pass) retried
      // the same node forever and the ping run never finished.
      bool staleSkip(int epoch) {
        if (_acceptPingProbe(gen, epoch)) {
          staleRetries = 0;
          return false;
        }
        if (++staleRetries > _kMaxPingRetryWaves) {
          staleRetries = 0;
          index++;
        }
        return true;
      }

      while (index < group.length) {
        await _waitPingRouteClear(gen);
        if (!pinging && !measuringSpeed) return;
        if (gen != _pingGen) return;
        final p = group[index];
        final epoch = _pingRouteEpoch;
        try {
          // Live AWG: native sing-box mixed inbound when that is the active
          // core; the :awg sidecar remains for the legacy/desktop core.
          final liveTun =
              vpnStatus == VpnUiStatus.connected &&
              p.id == selectedProfileId &&
              (activeCore == VpnCoreId.singbox ||
                  activeCore == VpnCoreId.amneziaWg);
          if (liveTun) {
            final native = activeCore == VpnCoreId.singbox;
            final result = await _bridge.urlTestThrough(
              coreId: native ? 'singbox' : 'awg',
              configJson: '{}',
              url: url,
              listenPort: native ? SingboxConfigBuilder.mixedListenPort : 0,
              measureSpeed: wantSpeed,
              measureLatency: true,
              useLiveInbound: true,
            );
            if (staleSkip(epoch)) continue;
            _applyThroughResult(p.id, result);
            index++;
            continue;
          }
          if (vpnStatus == VpnUiStatus.connected) {
            final ms = await _ping.endpointPing(p);
            if (staleSkip(epoch)) continue;
            _applyHostPing(p.id, ms);
            index++;
            continue;
          }
          final result = await _bridge.urlTestThrough(
            coreId: 'awg',
            configJson: AwgConfigBuilder.buildConnectPayload(p),
            url: url,
            listenPort: 0,
            measureSpeed: wantSpeed,
            measureLatency: true,
          );
          if (staleSkip(epoch)) continue;
          _applyThroughResult(p.id, result);
        } catch (_) {
          if (staleSkip(epoch)) continue;
          _applyThroughResult(p.id, const ThroughProbeResult());
        }
        index++;
      }
    }

    Future<void> recycleProbe() async {
      await _bridge.probeStop();
    }

    Future<void> runBoxStack() async {
      if (box.isNotEmpty) _setPingPhase(PingProgressPhase.singbox);
      await runBatched(
        VpnCoreId.singbox,
        box,
        basePort: boxBasePort,
        chunkSize: throughWorkers,
      );
      if (gen != _pingGen) return;
      await runVanillaWgGroup(vanillaWg);
    }

    if (xray.isNotEmpty) _setPingPhase(PingProgressPhase.xray);
    await Future.wait([
      runBatched(
        VpnCoreId.xray,
        xray,
        basePort: xrayBasePort,
        chunkSize: throughWorkers,
      ),
      runBoxStack(),
      runGroup(
        VpnCoreId.mihomo,
        mihomo,
        basePort: mihomoBasePort,
        workers: isDesktopHost ? throughWorkers : 1,
      ),
      runSocksGroup(socks),
      runAwgGroup(awg),
    ]);
    if (gen != _pingGen) return;
    await runEndpointGroup(hostPing);
    if (gen != _pingGen) return;
    await recycleProbe();
  }

  String _sidecarProbeConfig(VpnCoreId core, Profile profile, int port) {
    return switch (core) {
      VpnCoreId.mieru => MieruConfigBuilder.build(
        profile,
        socksListenPort: port,
        rpcListenPort: 0,
      ),
      VpnCoreId.trusttunnel => TrustTunnelConfigBuilder.build(
        profile,
        windowsSocks: true,
        socksPort: port,
      ),
      VpnCoreId.qwdtt => QwdttConfigBuilder.build(
        profile,
        socksListenPort: port,
      ),
      VpnCoreId.csqtt => CsqttConfigBuilder.build(
        profile,
        socksListenPort: port,
      ),
      VpnCoreId.openflux => OpenfluxConfigBuilder.build(
        profile,
        socksListenPort: port,
      ),
      VpnCoreId.olcrtc => OlcrtcConfigBuilder.build(
        profile,
        socksListenPort: port,
      ),
      VpnCoreId.mihomo => MihomoConfigBuilder.build(
        profile,
        socksListenPort: port,
      ),
      _ => '',
    };
  }

  Future<void> connect({bool keepConnectingUi = false}) async {
    final profile = selectedProfile;
    if (profile == null) throw Exception(t.noNodeSelected);

    if (!keepConnectingUi) {
      _didXrayFallback = false;
      _sessionCoreOverride = null;
      _autoCoreFallbackBusy = false;
      _suppressStaleCoreError = false;
    }
    final pref =
        _sessionCoreOverride ??
        (_smartTraceActive ? VpnCorePreference.auto : corePreference);
    final resolved = CoreRouter.resolve(profile, preference: pref);
    if (!resolved.isOk) {
      final msg = _coreErrorMessage(resolved.errorKey, profile: profile);
      lastError = msg;
      vpnStatus = VpnUiStatus.error;
      notifyListeners();
      throw Exception(msg);
    }
    final core = resolved.core!;

    lastError = null;
    _wantTunnel = true;
    _userStopAt = null;
    // disconnect() bumps _tunnelGen: every await below re-checks it so a
    // cancelled connect never starts (or leaves running) a tunnel.
    final gen = _tunnelGen;
    bool cancelled() => gen != _tunnelGen || !_wantTunnel;
    _syncDesktopNetWatch();
    if (!keepConnectingUi) {
      _reconnectTimer?.cancel();
      _netCheckTimer?.cancel();
      _reconnectTimer = null;
      _reconnectAttempts = 0;
      vpnStatus = VpnUiStatus.connecting;
      notifyListeners();
    }
    if (_smartTraceActive && connectTrace != null) {
      connectTrace = connectTrace?.withSession(
        core: core,
        host: '${profile.server}:${profile.serverPort}',
      );
    } else {
      _beginConnectTrace(profile, core);
    }
    _armConnectWatchdog();
    var awaitStatus = false;
    try {
      androidNotificationsEnabled = await _bridge
          .requestNotificationPermission();
      // Pause through-ping across the route change. Probe ports already sit
      // beside the live tunnel, so the same batch continues after settle.
      await _pausePingForRoute();
      if (cancelled()) return;
      final ok = await _bridge.prepare();
      if (cancelled()) return;
      if (!ok) {
        _clearConnectWatchdog();
        _clearTrafficProof();
        _suppressDisconnectStatus = false;
        vpnStatus = VpnUiStatus.disconnected;
        lastError = isDesktopHost ? t.desktopEngineMissing : t.permissionDenied;
        connectTrace = connectTrace
            ?.activate(ConnectStepId.start)
            .failActive(line: lastError);
        notifyListeners();
        throw Exception(lastError!);
      }
      final story = ConnectNarration(t, profile, core);
      final startStep = connectTrace?.hasStep(ConnectStepId.start) == true
          ? ConnectStepId.start
          : ConnectStepId.handshake;
      connectTrace = connectTrace?.activate(startStep, log: story.starting());
      notifyListeners();
      await AdblockCatalog.loadAsset();
      await GeodataCatalog.ensureInstalled();
      if (cancelled()) return;
      final policy = routePolicy;
      RoutePolicy.current = policy;
      final tech = _sessionUseFragment
          ? tunTech.copyWith(useFragment: true)
          : tunTech;
      TunTechOptions.current = tech;
      Map<String, dynamic>? wireGuardOverride;
      if (profile.protocol == ProxyProtocol.wireguard) {
        wireGuardOverride = await SingboxConfigBuilder.resolveWireGuardPeer(
          UriParsers.effectiveOutbound(profile),
        );
      } else if (profile.protocol == ProxyProtocol.awg) {
        wireGuardOverride = await SingboxConfigBuilder.resolveWireGuardPeer(
          AwgConfigBuilder.wireGuardOutbound(profile),
        );
      }
      final builtConfig = switch (core) {
        VpnCoreId.xray => XrayConfigBuilder.build(
          profile,
          bypassMode: bypassMode,
          bypassPackages: bypassPackages,
          tech: tech,
          route: policy,
        ),
        VpnCoreId.amneziaWg => AwgConfigBuilder.buildConnectPayload(
          profile,
          bypassMode: bypassMode,
          bypassPackages: bypassPackages,
          route: policy,
        ),
        VpnCoreId.trusttunnel => TrustTunnelConfigBuilder.build(
          profile,
          windowsSocks: isDesktopHost,
        ),
        VpnCoreId.olcrtc => OlcrtcConfigBuilder.build(
          profile,
          bypassMode: bypassMode,
          bypassPackages: bypassPackages,
          tech: tech,
          route: policy,
        ),
        VpnCoreId.mieru => MieruConfigBuilder.build(
          profile,
          bypassMode: bypassMode,
          bypassPackages: bypassPackages,
          tech: tech,
          route: policy,
        ),
        VpnCoreId.qwdtt => QwdttConfigBuilder.build(
          profile,
          bypassMode: bypassMode,
          bypassPackages: bypassPackages,
          tech: tech,
          route: policy,
        ),
        VpnCoreId.csqtt => CsqttConfigBuilder.build(
          profile,
          bypassMode: bypassMode,
          bypassPackages: bypassPackages,
          tech: tech,
          route: policy,
        ),
        VpnCoreId.openflux => OpenfluxConfigBuilder.build(
          profile,
          bypassMode: bypassMode,
          bypassPackages: bypassPackages,
          tech: tech,
          route: policy,
        ),
        VpnCoreId.mihomo => MihomoConfigBuilder.build(
          profile,
          bypassMode: bypassMode,
          bypassPackages: bypassPackages,
          tech: tech,
          route: policy,
        ),
        VpnCoreId.telegram => throw StateError('telegram core has no TUN'),
        VpnCoreId.singbox => SingboxConfigBuilder.build(
          profile,
          bypassMode: bypassMode,
          bypassPackages: bypassPackages,
          tech: tech,
          packageBypass: usesVpnServicePackages,
          androidHevSocks: !isDesktopHost,
          route: policy,
          outboundOverride: wireGuardOverride,
        ),
      };
      // Android: lock the loopback inbounds so other apps cannot use them.
      final configJson = _applyKillSwitch(
        LocalProxyAuth.apply(core, builtConfig),
      );
      _proofMarker =
          'traffic-proof ${DateTime.now().millisecondsSinceEpoch} ${core.wireName}';
      final via = UriParsers.effectiveOutbound(profile);
      await _bridge.appendDiagLog(
        tag: 'connect',
        message:
            'profile=${profile.name} proto=${profile.protocol.name} '
            'core=${core.wireName} pref=${pref.name} '
            '${profile.server}:${profile.serverPort} '
            'via=${via['server']}:${via['server_port']} '
            'bypass=${bypassMode.name} geo=$geoRouteId '
            'pkgs=${bypassPackages.length} hosts=${bypassHosts.length} '
            'fallback=$_didXrayFallback fragment=$_sessionUseFragment '
            'configBytes=${configJson.length} adblock=${policy.adblockEnabled} '
            'ads=${policy.adblockDomains.length} kill=$killSwitch',
      );
      await _bridge.appendDiagLog(tag: 'connect', message: _proofMarker);
      if (cancelled()) return;
      await _bridge.start(
        configJson: configJson,
        title: DisplayLabels.node(profile, unnamed: t.unnamedServer),
        coreId: core.wireName,
        text: reconnecting ? t.reconnecting : t.connecting,
        stopLabel: t.disconnect,
        subtext: core.label,
      );
      if (cancelled()) {
        // The user stopped while the native side was starting.
        await _bridge.stop();
        return;
      }
      activeCore = core;
      final live = connectTrace;
      connectTrace = live
          ?.complete(ConnectStepId.start, log: story.started())
          .activate(ConnectStepId.handshake, log: story.waiting());
      notifyListeners();
      await _bridge.appendDiagLog(
        tag: 'connect',
        message:
            'start() invoked, waiting ${connectTrace?.waitLabel}/${core.wireName}',
      );
      awaitStatus = true;
    } catch (e) {
      _clearConnectWatchdog();
      _clearTrafficProof();
      _suppressDisconnectStatus = false;
      await _bridge.appendDiagLog(
        tag: 'connect',
        level: 'E',
        message: 'connect failed: $e',
      );
      // Cancelled by the user: no error banner, no alert.
      if (cancelled()) return;
      if (_needsAdminElevation(e)) {
        if (!await WindowsHost.isElevated() && await _requestAdminRestart()) {
          return;
        }
        await dumpDiagSnapshot(reason: 'connect_error');
        vpnStatus = VpnUiStatus.error;
        lastError = t.desktopNeedsAdmin;
        connectTrace = connectTrace?.failActive(line: lastError);
        notifyListeners();
        return;
      }
      await dumpDiagSnapshot(reason: 'connect_error');
      if (lastError != t.permissionDenied && await _tryAutoCoreFallback()) {
        return;
      }
      if (lastError != t.permissionDenied) {
        vpnStatus = VpnUiStatus.error;
        lastError = _soft('$e');
        connectTrace = connectTrace?.failActive(line: lastError);
        _postVpnAlert(lastError!);
        notifyListeners();
      }
      rethrow;
    } finally {
      if (!awaitStatus) unawaited(_resumePingAfterRoute());
    }
  }

  /// Auto maps protocol → engine. Do not hop Xray ↔ sing-box on errors.
  bool _canAutoCoreFallback() => false;

  Future<bool> _tryAutoCoreFallback() async {
    if (!_canAutoCoreFallback()) return false;
    final profile = selectedProfile!;
    final failed =
        activeCore ??
        CoreRouter.resolve(profile, preference: corePreference).core!;
    final next = CoreRouter.alternateCore(profile, failed)!;
    final pref = CoreRouter.preferenceForCore(next)!;
    _autoCoreFallbackBusy = true;
    _didXrayFallback = true;
    _sessionCoreOverride = pref;
    _suppressDisconnectStatus = true;
    _suppressStaleCoreError = true;
    lastError = t.fallbackToXray;
    vpnStatus = VpnUiStatus.connecting;
    notifyListeners();
    await _bridge.appendDiagLog(
      tag: 'connect',
      message: 'auto core fallback ${failed.wireName} → ${next.wireName}',
    );
    try {
      await _bridge.stop();
      activeCore = null;
      await connect(keepConnectingUi: true);
      await Future<void>.delayed(const Duration(milliseconds: 800));
      _suppressStaleCoreError = false;
      return true;
    } catch (_) {
      _suppressStaleCoreError = false;
      return false;
    } finally {
      _autoCoreFallbackBusy = false;
    }
  }

  String _coreErrorMessage(String? key, {Profile? profile}) {
    if (key == 'coreNotReady' && profile != null) {
      return switch (profile.protocol) {
        ProxyProtocol.qwdtt => t.coreNotReady,
        ProxyProtocol.csqtt => t.coreNotReady,
        ProxyProtocol.mieru => t.coreNotReady,
        ProxyProtocol.mtproto => t.coreNotReady,
        ProxyProtocol.olcrtc => t.coreNotReady,
        ProxyProtocol.awg => t.coreNotReadyAwg,
        ProxyProtocol.trusttunnel => t.coreNotReady,
        _ => t.coreNotReady,
      };
    }
    return switch (key) {
      'unsupportedProtocol' => t.unsupportedProtocol,
      'coreNotReady' => t.coreNotReady,
      'coreProtocolMismatch' => t.coreProtocolMismatch,
      'mtprotoTelegramOnly' => t.mtprotoTelegramOnly,
      'panelInboundNotClient' => t.panelInboundNotClient,
      _ => t.unsupportedProtocol,
    };
  }

  bool canConnectProfile(Profile? profile) {
    if (profile == null) return false;
    return profile.canConnect(preference: corePreference);
  }

  String? connectBlockMessage(Profile? profile) {
    if (profile == null) return t.noNodeSelected;
    final key = profile.connectBlockKey(preference: corePreference);
    return key == null ? null : _coreErrorMessage(key, profile: profile);
  }

  /// Short list badge: block reason, Telegram, or experimental — never "Soon".
  String? nodeStatusLabel(Profile profile) {
    final key = profile.connectBlockKey(preference: corePreference);
    if (key != null) {
      return switch (key) {
        'panelInboundNotClient' => t.badgeNotClient,
        'coreProtocolMismatch' => t.badgeWrongCore,
        'unsupportedProtocol' => t.badgeCantConnect,
        'coreNotReady' => t.badgeIncomplete,
        _ => t.badgeCantConnect,
      };
    }
    if (profile.protocol == ProxyProtocol.mtproto) return t.mtprotoBadge;
    if (profile.protocol.isExperimental) return t.experimentalBadge;
    return null;
  }

  String? nodeStatusTooltip(Profile profile) {
    final blocked = connectBlockMessage(profile);
    if (blocked != null) return blocked;
    if (profile.protocol == ProxyProtocol.mtproto) return t.mtprotoTelegramOnly;
    if (profile.protocol.isExperimental) {
      return isDesktopHost ? t.experimentalHintDesktop : t.experimentalHint;
    }
    return null;
  }

  Future<void> markVpnPermissionExplained() async {
    vpnPermissionExplained = true;
    await _save();
    notifyListeners();
  }

  Future<void> toggleConnection() async {
    if (vpnStatus == VpnUiStatus.connected ||
        vpnStatus == VpnUiStatus.connecting) {
      await disconnect();
      return;
    }
    if (smartConnect) {
      try {
        await _runSmartConnect();
      } catch (e) {
        lastError = lastError == null || lastError == t.friendlyError
            ? _soft('$e')
            : lastError;
        if (vpnStatus != VpnUiStatus.connected) {
          vpnStatus = VpnUiStatus.error;
        }
        notifyListeners();
      }
      return;
    }
    final realGroup = activeProxyGroup;
    if (realGroup != null) {
      final gen = ++_groupSelectGen;
      var pick = pickProxyGroupMember(
        realGroup,
        advance:
            realGroup.type == ProxyGroupType.loadBalance ||
            realGroup.type == ProxyGroupType.fallback,
      );
      if (pick == null) {
        final candidates = proxyGroupMembers(
          realGroup,
          autoOnly: realGroup.type != ProxyGroupType.select,
        ).take(16).toList();
        if (candidates.isNotEmpty) {
          await pingServers(
            candidates: candidates,
            interactive: true,
            latencyOnly: true,
          );
        }
        if (gen != _groupSelectGen) return;
        pick = pickProxyGroupMember(realGroup);
      }
      if (pick == null) {
        lastError = t.groupEmpty;
        notifyListeners();
        return;
      }
      selectedProfileId = pick.id;
      _holdAutoSelect = true;
      notifyListeners();
      _saveSoon();
      try {
        await connect();
      } catch (e) {
        lastError = lastError == null || lastError == t.friendlyError
            ? _soft('$e')
            : lastError;
        notifyListeners();
      }
      return;
    }
    if (connectionGroup != ConnectionGroupMode.single) {
      await setConnectionGroupMode(connectionGroup);
      return;
    }
    final profile = selectedProfile;
    if (profile == null) {
      lastError = t.noNodeSelected;
      notifyListeners();
      return;
    }
    if (!profile.canConnect(preference: corePreference)) {
      lastError = connectBlockMessage(profile);
      vpnStatus = VpnUiStatus.error;
      notifyListeners();
      return;
    }
    try {
      await connect();
    } catch (e) {
      lastError = lastError == null || lastError == t.friendlyError
          ? _soft('$e')
          : lastError;
      notifyListeners();
    }
  }

  Profile? _traceProfile() {
    return selectedProfile ?? (profiles.isEmpty ? null : profiles.first);
  }

  void _beginSmartTrace() {
    _stepsHiddenThisAttempt = false;
    _stepsPinnedOpen = false;
    final profile = _traceProfile();
    final core = profile == null
        ? VpnCoreId.xray
        : (CoreRouter.resolve(
                profile,
                preference: VpnCorePreference.auto,
              ).core ??
              VpnCoreId.xray);
    connectTrace = ConnectTrace.start(
      core: core,
      host: profile == null ? '-' : '${profile.server}:${profile.serverPort}',
      smart: true,
    );
  }

  void _completeTunUp(bool ok) {
    final c = _tunUpCompleter;
    if (c != null && !c.isCompleted) c.complete(ok);
  }

  void _resetTunUp() {
    _completeTunUp(false);
    _tunUpCompleter = Completer<bool>();
  }

  Future<bool> _waitTunUp() async {
    final c = _tunUpCompleter;
    if (c == null) return false;
    try {
      return await c.future.timeout(const Duration(seconds: 15));
    } on TimeoutException {
      return false;
    }
  }

  String _smartDetail(PathSample? sample) {
    if (sample == null || !sample.alive) return '—';
    final ms = sample.throughMs ?? sample.meanMs;
    final bits = <String>[];
    if (ms != null) bits.add('$ms ms');
    if (sample.jitterMs >= 1) bits.add('j ${sample.jitterMs.round()}');
    if (sample.loss > 0) bits.add('loss ${(sample.loss * 100).round()}%');
    return bits.isEmpty ? '—' : bits.join(', ');
  }

  Future<void> _stopForSmartRetry() async {
    _suppressDisconnectStatus = true;
    await _pausePingForRoute();
    try {
      await _bridge.stop();
    } catch (_) {}
    activeCore = null;
    await Future<void>.delayed(const Duration(milliseconds: 400));
  }

  Future<Map<String, PathSample>> _measureSmartPaths(
    List<Profile> shortlist,
  ) async {
    // Smart Connect is interactive: use the fast worker pool and let
    // pingServers cancel any rolling auto-ping instead of waiting for it.
    final samples = <String, PathSample>{};
    final missing = <Profile>[];
    final now = DateTime.now();
    for (final p in shortlist) {
      if (pingIsFresh(pingMeasuredAt[p.id], now, smartPingMaxAge)) {
        final ms = _freshSmartPing(p.id, now);
        samples[p.id] = ms == null || ms <= 0
            ? const PathSample(loss: 1)
            : PathSample(
                meanMs: ms,
                throughMs: pingMethod == PingMethod.through ? ms : null,
                loss: 0,
              );
      } else {
        missing.add(p);
      }
    }
    if (missing.isNotEmpty) {
      await pingServers(
        candidates: missing,
        forSmart: true,
        interactive: true,
        latencyOnly: true,
      );
      for (final profile in missing) {
        final ms = _freshSmartPing(profile.id, DateTime.now());
        samples[profile.id] = ms == null || ms <= 0
            ? const PathSample(loss: 1)
            : PathSample(meanMs: ms, throughMs: ms, loss: 0);
      }
    }
    return samples;
  }

  Future<SmartVerifyOutcome> _verifySmartTunnel(Profile profile) async {
    final core =
        activeCore ??
        CoreRouter.resolve(profile, preference: VpnCorePreference.auto).core;
    if (core == null) return SmartVerifyOutcome.failed;

    // AWG / Android TrustTunnel: native TUN owns the default route, no SOCKS.
    if (isTunOnlyLiveCore(core)) {
      const tries = 5;
      for (var i = 0; i < tries; i++) {
        if (i > 0) {
          await Future<void>.delayed(const Duration(milliseconds: 900));
        }
        final probe = await probeThroughDirectHttp(
          url: kSmartVerifyUrl,
          measureLatency: true,
          timeout: kSmartVerifyTimeout,
        );
        // Do not apply the 25 ms through-ping floor: HttpClient RTT here is
        // real TUN traffic, not a local SOCKS echo.
        final ms = probe.latencyMs;
        final ok = ms != null && ms >= 0;
        await _bridge.appendDiagLog(
          tag: 'smart',
          message:
              'verify tun-direct core=${core.wireName} '
              'try=${i + 1}/$tries ok=$ok'
              '${ms == null ? '' : ' ms=$ms'}',
        );
        if (ok) return SmartVerifyOutcome.verified;
      }
      return SmartVerifyOutcome.failed;
    }

    final port = liveSocksPort(core, profile);
    if (port == null) {
      await _bridge.appendDiagLog(
        tag: 'smart',
        message: 'verify fail (no socks) core=${core.wireName}',
      );
      return SmartVerifyOutcome.failed;
    }
    final result = await verifyTunnelThroughSocks(
      proxyHost: '127.0.0.1',
      proxyPort: port,
      url: kSmartVerifyUrl,
      // Never soft-pass: SOCKS-up ≠ traffic works.
      acceptSocksWithoutHttp: false,
      // Two HTTPS 204s — HTTP:80 alone used to green-light dead VMess.
      requireBothUrls: true,
    );
    await _bridge.appendDiagLog(
      tag: 'smart',
      message:
          'verify socks=$port ok=${result.ok}'
          '${result.error == null ? '' : ' err=${result.error}'}',
    );
    if (!result.ok) return SmartVerifyOutcome.failed;
    // Soft-pass is not success — try the next node instead of lying.
    if (result.isSoftPass) return SmartVerifyOutcome.failed;
    return SmartVerifyOutcome.verified;
  }

  void _rememberSmartWinner(Profile profile) {
    _smartWinners[_activeSmartNetworkKey] = SmartConnectWinner(
      profileId: profile.id,
      family: transportFamilyOf(profile),
    );
    final current =
        _smartReserve[_activeSmartNetworkKey] ?? const <ReserveNode>[];
    _smartReserve[_activeSmartNetworkKey] = [
      ReserveNode(
        profileId: profile.id,
        fingerprint: reserveFingerprint(profile),
        verifiedAt: DateTime.now(),
        latencyMs: pings[profile.id],
      ),
      ...current.where((n) => n.profileId != profile.id),
    ].take(8).toList();
    _saveSoon();
  }

  void _markReserveFailure(Profile profile, String reason) {
    final list = _smartReserve[_activeSmartNetworkKey];
    if (list == null) return;
    final index = list.indexWhere((n) => n.profileId == profile.id);
    if (index < 0) return;
    final old = list[index];
    list[index] = ReserveNode(
      profileId: old.profileId,
      fingerprint: old.fingerprint,
      verifiedAt: old.verifiedAt,
      latencyMs: old.latencyMs,
      failure: reason,
    );
    _saveSoon();
  }

  void _retrySmartAfterCooldown(Iterable<Profile> candidates) {
    if (!smartConnect || smartCountryMode == null) return;
    final now = DateTime.now();
    final network = _activeSmartNetworkKey;
    DateTime? next;
    for (final p in candidates) {
      final expiry = _smartCooldowns.expires(network, p.id, now);
      if (expiry != null && (next == null || expiry.isBefore(next))) {
        next = expiry;
      }
    }
    final delay = next == null
        ? const Duration(seconds: 30)
        : next.difference(now) + const Duration(milliseconds: 250);
    _wantTunnel = true;
    vpnStatus = VpnUiStatus.connecting;
    _reconnectTimer?.cancel();
    _netCheckTimer?.cancel();
    _reconnectTimer = Timer(delay, () {
      _reconnectTimer = null;
      if (_wantTunnel && smartConnect) unawaited(_runSmartConnect());
    });
    notifyListeners();
  }

  Future<void> _failSmart(String message) async {
    _clearConnectWatchdog();
    _wantTunnel = false;
    _stopTunnelHealth();
    _stopDesktopNetWatch();
    lastError = message;
    vpnStatus = VpnUiStatus.error;
    connectTrace = connectTrace?.failActive(line: lastError);
    _postVpnAlert(message, force: true);
    notifyListeners();
  }

  Future<void> _runSmartConnect({bool skipReserve = false}) async {
    if (smartCountryMode == null) {
      await _failSmart(
        t.isRu
            ? 'Сначала выберите страны для умного подключения в настройках.'
            : 'Choose Smart connection countries in settings first.',
      );
      return;
    }
    final networkSnapshot = await NetworkIdentity.snapshot();
    _activeSmartNetworkKey =
        networkSnapshot.onWifi && networkSnapshot.normalizedSsid.isNotEmpty
        ? '${smartNetworkKey()}:wifi:${networkSnapshot.normalizedSsid}'
        : '${smartNetworkKey()}:${networkSnapshot.onWifi ? 'wifi' : 'other'}';
    final gen = ++_smartGen;
    _smartTraceActive = true;
    _smartRetrying = true;
    _sessionUseFragment = false;
    _wantTunnel = true;
    lastError = null;
    vpnStatus = VpnUiStatus.connecting;
    _syncDesktopNetWatch();
    _beginSmartTrace();
    _armConnectWatchdog(timeout: const Duration(seconds: 90));
    notifyListeners();

    try {
      final seed = _traceProfile();
      if (seed == null) {
        await _failSmart(t.noNodesEmpty);
        return;
      }
      var story = ConnectNarration(
        t,
        seed,
        connectTrace?.core ?? VpnCoreId.xray,
      );
      connectTrace = connectTrace?.activate(
        ConnectStepId.probe,
        log: story.probing(),
      );
      notifyListeners();

      final probeFuture = _networkProbe.probe(
        budget: smartThoroughProbe
            ? const Duration(seconds: 2)
            : const Duration(milliseconds: 700),
        quick: !smartThoroughProbe,
      );

      final eligible = [for (final sub in subscriptions) ...sub.profiles]
          .where(
            (p) =>
                _eligibleForAutoVpn(p) &&
                smartCandidateAllowed(
                  p,
                  smartCountryMode,
                  smartCountries,
                  smartBlockedProfileIds,
                ),
          )
          .toList();
      final heldCandidate = _holdAutoSelect ? selectedProfile : null;
      final held =
          heldCandidate != null && eligible.any((p) => p.id == heldCandidate.id)
          ? heldCandidate
          : null;
      if (held != null &&
          !held.canConnect(preference: VpnCorePreference.auto)) {
        await _failSmart(
          connectBlockMessage(held) ?? t.smartConnectNoCandidates,
        );
        return;
      }
      if (held == null && eligible.isEmpty) {
        await _failSmart(t.smartConnectNoCandidates);
        return;
      }

      final network = _activeSmartNetworkKey;
      final now = DateTime.now();
      final ready = eligible
          .where((p) => !_smartCooldowns.contains(network, p.id, now))
          .toList();
      if (held == null &&
          _activityAvoidProfileId != null &&
          ready.any((p) => p.id != _activityAvoidProfileId)) {
        ready.removeWhere((p) => p.id == _activityAvoidProfileId);
      }
      // A manual choice is explicit; automatic selection honors quarantine.
      final available = held == null ? ready : eligible;
      if (available.isEmpty) {
        await _bridge.appendDiagLog(
          tag: 'smart',
          message: 'all ${eligible.length} eligible nodes cooling down',
        );
        await _failSmart(t.smartConnectAllFailed);
        _retrySmartAfterCooldown(eligible);
        return;
      }
      final autoAvailable = held == null
          ? distributeSmartCandidates(available, subscriptions)
          : available;
      final pool = held == null ? autoAvailable : [held, ...available];
      final fastReserve =
          held == null &&
          !skipReserve &&
          smartReserve.any(
            (n) => autoAvailable.any((p) => p.id == n.profileId),
          );
      final stored = smartPreferWinner
          ? _smartWinners[_activeSmartNetworkKey]
          : null;
      String? country = held?.countryCode ?? smartFavoriteCountry;
      if (smartCountryMode == SmartCountryMode.prefer &&
          smartCountries.isNotEmpty) {
        country = smartCountries.first;
      }
      if (country == null && stored != null) {
        for (final p in pool) {
          if (p.id == stored.profileId) {
            country = p.countryCode;
            break;
          }
        }
      }

      final shortlist = held != null
          ? [held, ...siblingTransports(held, pool)]
          : shortlistProfiles(
              eligible: autoAvailable,
              lastWinnerId: stored?.profileId,
              countryCode: country,
              favoriteCountry: smartFavoriteCountry,
              preferredProtocol: smartPreferredProtocol,
              max: smartShortlist,
            );
      if (fastReserve) {
        final cached = smartReserve
            .where((n) => autoAvailable.any((p) => p.id == n.profileId))
            .toList();
        final byId = {for (final p in autoAvailable) p.id: p};
        shortlist
          ..clear()
          ..addAll([for (final n in cached) byId[n.profileId]!]);
      }

      final pickSw = Stopwatch()..start();
      final samples = await _measureSmartPaths(shortlist);
      if (gen != _smartGen) return;
      if (fastReserve && !samples.values.any((sample) => sample.alive)) {
        for (final profile in shortlist) {
          _markReserveFailure(profile, 'Path probe failed');
        }
        await _runSmartConnect(skipReserve: true);
        return;
      }

      final net = await probeFuture;
      if (gen != _smartGen) return;
      await _bridge.appendDiagLog(
        tag: 'smart',
        message:
            'net captive=${net.captive} reachable=${net.reachable} '
            'shortlist=${shortlist.length} cachedPing=${pings.length} '
            'pickMs=${pickSw.elapsedMilliseconds}',
      );
      final havePath = samples.values.any((s) => s.alive);
      // Public connectivity probes can fail on allowlisted networks while a
      // configured VPN endpoint is reachable. Let real tunnel starts and
      // HTTPS-through-tunnel verification decide.
      if ((net.captive || !net.reachable) && !havePath) {
        await _bridge.appendDiagLog(
          tag: 'smart',
          message: 'public probe blocked; trying configured endpoints',
        );
      }

      connectTrace = connectTrace
          ?.complete(ConnectStepId.probe, log: story.probeOk())
          .activate(ConnectStepId.pick);
      notifyListeners();

      final ranked = rankCandidates(
        profiles: shortlist,
        samples: samples,
        net: net,
      );
      final statsNow = DateTime.now();
      final priorities = <String, SmartPriority>{};
      for (final c in ranked) {
        final history = smartHistoryOf(c.profile.id, now: statsNow);
        priorities[c.profile.id] = smartPriorityFor(
          profile: c.profile,
          sample: c.sample,
          countryMode: smartCountryMode!,
          selectedCountries: smartCountries,
          favoriteCountry: smartFavoriteCountry,
          preferredProtocol: smartPreferredProtocol,
          successes: history.successes,
          failures: history.failures,
        );
      }
      ranked.sort((a, b) {
        double adjusted(ScoredCandidate c) {
          final appBonus = smartAnalyzeApps && _lastSmartApp != null
              ? -((_smartAppStats['$_lastSmartApp|${c.profile.id}']?['connections'] ??
                            0) *
                        2)
                    .clamp(0, 100)
              : 0;
          return c.score -
              (priorities[c.profile.id]!.total * 35) +
              appBonus +
              (c.profile.id == _activityAvoidProfileId ? 500 : 0) -
              (smartReserve.any((n) => n.profileId == c.profile.id) ? 350 : 0);
        }

        return adjusted(a).compareTo(adjusted(b));
      });
      final attempts = buildSmartAttempts(
        ranked: ranked,
        eligible: pool,
        held: held,
        dpiLikely: net.dpiLikely || !net.reachable,
        maxStarts: smartMaxStarts,
      );
      _activityAvoidProfileId = null;
      if (attempts.isEmpty) {
        await _failSmart(t.smartConnectNoCandidates);
        return;
      }

      final first = attempts.first;
      smartDecision = t.isRu
          ? 'Выбран ${first.profile.name}. Проверяем HTTPS через туннель.'
          : 'Selected ${first.profile.name}. Verifying HTTPS through the tunnel.';
      story = ConnectNarration(
        t,
        first.profile,
        connectTrace?.core ?? VpnCoreId.xray,
      );
      connectTrace = connectTrace?.complete(
        ConnectStepId.pick,
        log: story.picked(
          first.profile.name,
          _smartDetail(samples[first.profile.id]),
        ),
      );
      notifyListeners();

      var tunCameUp = false;
      Object? lastFail;
      for (final attempt in attempts) {
        if (gen != _smartGen) return;
        smartDecision = t.isRu
            ? 'Пробуем ${attempt.profile.name}.'
            : 'Trying ${attempt.profile.name}.';
        notifyListeners();
        lastError = null;
        vpnStatus = VpnUiStatus.connecting;
        _armConnectWatchdog(timeout: const Duration(seconds: 28));
        final source = subscriptions
            .where((s) => s.profiles.any((p) => p.id == attempt.profile.id))
            .firstOrNull;
        if (source != null && activeSubscriptionId != source.id) {
          activeSubscriptionId = source.id;
          _invalidateProfileViews();
        }
        selectedProfileId = attempt.profile.id;
        _saveSoon();
        _sessionUseFragment = attempt.fragment;
        _didXrayFallback = false;
        _sessionCoreOverride = null;
        _smartVerifyPending = true;
        _resetTunUp();
        await _bridge.appendDiagLog(
          tag: 'smart',
          message:
              'try name=${attempt.profile.name} id=${attempt.profile.id} '
              'proto=${attempt.profile.protocol.name} '
              'family=${transportFamilyOf(attempt.profile).name} '
              'fragment=${attempt.fragment}',
        );
        try {
          await connect(keepConnectingUi: true);
        } catch (e) {
          _recordSmartResult(attempt.profile, success: false);
          _markReserveFailure(attempt.profile, 'Start failed');
          smartDecision = t.isRu
              ? '${attempt.profile.name}: запуск не удался, пробуем следующий сервер.'
              : '${attempt.profile.name}: start failed, trying the next server.';
          notifyListeners();
          lastFail = e;
          _smartVerifyPending = false;
          _completeTunUp(false);
          await _bridge.appendDiagLog(
            tag: 'smart',
            message: 'skip name=${attempt.profile.name} err=$e',
          );
          continue;
        }
        if (gen != _smartGen) return;
        final up = await _waitTunUp();
        if (gen != _smartGen) return;
        if (!up) {
          _recordSmartResult(attempt.profile, success: false);
          _markReserveFailure(attempt.profile, 'Tunnel did not start');
          smartDecision = t.isRu
              ? '${attempt.profile.name}: туннель не запустился, пробуем следующий сервер.'
              : '${attempt.profile.name}: tunnel did not start, trying the next server.';
          notifyListeners();
          lastFail = 'tun not up';
          _smartVerifyPending = false;
          await _bridge.appendDiagLog(
            tag: 'smart',
            message: 'skip name=${attempt.profile.name} err=tun not up',
          );
          await _stopForSmartRetry();
          continue;
        }
        tunCameUp = true;
        await Future<void>.delayed(const Duration(milliseconds: 250));
        if (gen != _smartGen) return;
        final verified = await _verifySmartTunnel(attempt.profile);
        if (gen != _smartGen) return;
        if (verified == SmartVerifyOutcome.verified) {
          _recordSmartResult(attempt.profile, success: true);
          smartDecision = t.isRu
              ? '${attempt.profile.name}: HTTPS через туннель работает.'
              : '${attempt.profile.name}: HTTPS through the tunnel works.';
          _smartVerifyPending = false;
          _smartRetrying = false;
          _smartTraceActive = false;
          vpnStatus = VpnUiStatus.connected;
          lastError = null;
          _reconnectAttempts = 0;
          _didXrayFallback = false;
          _sessionCoreOverride = null;
          _clearConnectWatchdog();
          _connectedAt = DateTime.now();
          _startTrafficPoll();
          final narration = _connectNarration();
          connectTrace = connectTrace?.finishSuccess(
            log: verified == SmartVerifyOutcome.verified
                ? narration?.verified()
                : narration?.up(),
          );
          _rememberSmartWinner(attempt.profile);
          _stepsPinnedOpen = false;
          _stepsHiddenThisAttempt = false;
          _clearVpnAlert();
          _syncNotification();
          notifyListeners();
          unawaited(_resumePingAfterRoute());
          unawaited(_refreshExitIp());
          return;
        }
        lastFail = 'verify failed';
        _recordSmartResult(attempt.profile, success: false);
        _markReserveFailure(attempt.profile, 'HTTPS verification failed');
        smartDecision = t.isRu
            ? '${attempt.profile.name}: HTTPS через туннель не работает, пробуем следующий сервер.'
            : '${attempt.profile.name}: tunnel HTTPS failed, trying the next server.';
        notifyListeners();
        _smartVerifyPending = false;
        await _stopForSmartRetry();
      }

      await _bridge.appendDiagLog(
        tag: 'smart',
        message:
            'exhausted tries=${attempts.length} tun=$tunCameUp last=$lastFail',
      );
      if (fastReserve) {
        await _runSmartConnect(skipReserve: true);
        return;
      }
      await _failSmart(
        tunCameUp ? t.smartConnectVerifyFailed : t.smartConnectAllFailed,
      );
      await disconnect(keepError: true);
      _retrySmartAfterCooldown(eligible);
    } catch (e) {
      if (gen != _smartGen) return;
      if (vpnStatus == VpnUiStatus.connecting) {
        await _failSmart(_soft('$e'));
      }
    } finally {
      if (gen == _smartGen) {
        _smartVerifyPending = false;
        _smartRetrying = false;
        _sessionUseFragment = false;
        if (vpnStatus != VpnUiStatus.connected) {
          _smartTraceActive = false;
        }
      }
    }
  }

  ConnectNarration? _connectNarration() {
    final profile = selectedProfile;
    final core = connectTrace?.core ?? activeCore;
    if (profile == null || core == null) return null;
    return ConnectNarration(t, profile, core);
  }

  void _beginConnectTrace(Profile profile, VpnCoreId core) {
    _stepsHiddenThisAttempt = false;
    _stepsPinnedOpen = false;
    connectTrace = ConnectTrace.start(
      core: core,
      host: '${profile.server}:${profile.serverPort}',
    );
    final story = ConnectNarration(t, profile, core);
    connectTrace = connectTrace?.addLog(story.mode()).addLog(story.node());
    notifyListeners();
  }

  Future<void> clearSessionHistory() async {
    sessionHistory = const [];
    notifyListeners();
    _saveSoon();
  }

  Future<void> disconnect({bool keepError = false}) async {
    // `_onStatus` fires `disconnect()` from the status stream; a `disconnected`
    // that arrives mid-teardown used to start a second, overlapping teardown
    // (double `bridge.stop()`, double session record, racing status writes).
    if (_disconnecting) return;
    _disconnecting = true;
    try {
      await _pausePingForRoute();
      await _disconnectBody(keepError: keepError);
    } finally {
      _disconnecting = false;
      unawaited(_resumePingAfterRoute());
    }
  }

  Future<void> _disconnectBody({bool keepError = false}) async {
    _tunnelGen++;
    _wantTunnel = false;
    _userStopAt = DateTime.now();
    _reconnectTimer?.cancel();
    _netCheckTimer?.cancel();
    _reconnectTimer = null;
    _reconnectAttempts = 0;
    _reconnectStableTimer?.cancel();
    _reconnectStableTimer = null;
    _stopTunnelHealth();
    _stopDesktopNetWatch();
    _clearVpnAlert();
    _stopTrafficPoll();
    _smartGen++;
    _smartTraceActive = false;
    _smartVerifyPending = false;
    _smartRetrying = false;
    _sessionUseFragment = false;
    _completeTunUp(false);
    _holdAutoSelect = false;
    _clearConnectWatchdog();
    _clearTrafficProof();
    _suppressDisconnectStatus = false;
    _didXrayFallback = false;
    _sessionCoreOverride = null;
    _autoCoreFallbackBusy = false;
    _suppressStaleCoreError = false;
    _selectGen++;
    _selectDebounce?.cancel();
    _routeReloadDebounce?.cancel();
    await _bridge.stop();
    activeCore = null;
    exitIp = null;
    exitCountryCode = null;
    exitIpChecking = false;
    if (!keepError) {
      vpnStatus = VpnUiStatus.disconnected;
    }
    notifyListeners();
  }

  String? heroCoreLabel(Profile? profile) {
    final live =
        vpnStatus == VpnUiStatus.connected ||
        vpnStatus == VpnUiStatus.connecting;
    if (live && activeCore != null) {
      return t.coreOnCard(activeCore!.label);
    }
    if (profile == null) return null;
    final resolved = CoreRouter.resolve(profile, preference: corePreference);
    final core = resolved.core;
    if (core == null) return null;
    if (corePreference == VpnCorePreference.auto) {
      return t.coreOnCardAuto(core.label);
    }
    return t.coreOnCard(core.label);
  }

  String countryLabel(String iso) {
    switch (countryLabelMode) {
      case CountryLabelMode.flag:
      case CountryLabelMode.code:
        return iso.toUpperCase();
      case CountryLabelMode.name:
        return CountryCode.localizedName(iso, russian: locale == AppLocale.ru);
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _connectivityTimer?.cancel();
    _clearConnectWatchdog();
    _clearTrafficProof();
    _pingUiTimer?.cancel();
    _pingTickTimer?.cancel();
    _autoPingTimer?.cancel();
    _subCatchUpTimer?.cancel();
    _subRefreshTimer?.cancel();
    _trafficTimer?.cancel();
    _reconnectTimer?.cancel();
    _netCheckTimer?.cancel();
    _reconnectStableTimer?.cancel();
    _tunnelHealthTimer?.cancel();
    _netWatchTimer?.cancel();
    _statusSub?.cancel();
    _selectDebounce?.cancel();
    _routeReloadDebounce?.cancel();
    _saveDebounce?.cancel();
    _savePingsDebounce?.cancel();
    uiScaleListenable.dispose();
    traffic.dispose();
    super.dispose();
  }
}

int _clampUiScale(int? raw) => clampDesktopUiScalePercent(raw);

/// Large share-link blobs are parsed off the UI isolate ([importShareLinks]).
SubscriptionParseResult _parseLinksIsolate(String raw) =>
    SubscriptionParser.parseDetailed(raw);

Map<String, int> _readTableCols(String? raw) {
  if (raw == null || raw.isEmpty) return {};
  try {
    final map = jsonDecode(raw);
    if (map is! Map) return {};
    return {
      for (final e in map.entries)
        if (e.value is num) e.key.toString(): (e.value as num).round(),
    };
  } catch (_) {
    return {};
  }
}

class AppStateScope extends InheritedNotifier<AppState> {
  const AppStateScope({
    super.key,
    required AppState notifier,
    required super.child,
  }) : super(notifier: notifier);

  static AppState of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<AppStateScope>();
    assert(scope != null, 'AppStateScope not found');
    return scope!.notifier!;
  }

  static AppState? maybeOf(BuildContext context) {
    return context
        .dependOnInheritedWidgetOfExactType<AppStateScope>()
        ?.notifier;
  }

  /// Does not subscribe to [AppState] changes.
  static AppState read(BuildContext context) {
    final scope = context.getInheritedWidgetOfExactType<AppStateScope>();
    assert(scope != null, 'AppStateScope not found');
    return scope!.notifier!;
  }
}
