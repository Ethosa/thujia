import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import 'package:vpn_mastery/features/subscription/socks_http_bridge.dart';
import 'package:vpn_mastery/features/subscription/subscription_userinfo.dart';

class SubscriptionFetchResult {
  const SubscriptionFetchResult({
    required this.body,
    this.userinfo,
    this.title,
    this.updateIntervalHours,
  });

  final String body;
  final SubscriptionUserinfo? userinfo;

  /// `Profile-Title` header (plain or `base64:`), if the panel sent one.
  final String? title;

  /// `Profile-Update-Interval` (hours) the panel asks clients to refresh at.
  final int? updateIntervalHours;
}

class SubscriptionFetcher {
  SubscriptionFetcher({http.Client? client})
    : _client = client; // ignore: prefer_initializing_formals

  final http.Client? _client;
  static const _hwidKey = 'thujia_subscription_hwid';
  static const _timeout = Duration(seconds: 30);
  String? _hwid;

  /// Fetches [url] directly. If that fails and [tunnelSocksPort] is given
  /// (tunnel up), retries through the tunnel's local SOCKS5: this app is
  /// excluded from its own VPN, so a blocked subscription domain was
  /// unreachable even while connected.
  Future<SubscriptionFetchResult> fetch(
    String url, {
    int? tunnelSocksPort,
  }) async {
    final uri = Uri.parse(url.trim());
    if (!(uri.isScheme('http') || uri.isScheme('https'))) {
      throw Exception('Subscription URL must be http(s)');
    }
    final headers = await _headers();
    try {
      return await _get(
        _client ?? http.Client(),
        uri,
        headers,
        own: _client == null,
      );
    } catch (direct) {
      if (tunnelSocksPort == null) rethrow;
      try {
        return await withSocksHttpBridge(tunnelSocksPort, (proxyPort, auth) {
          final viaTunnel = IOClient(bridgeHttpClient(proxyPort, auth));
          return _get(viaTunnel, uri, headers, own: true);
        });
      } catch (_) {
        // The direct error says more about a bad link than the tunnel one.
        throw direct;
      }
    }
  }

  Future<SubscriptionFetchResult> _get(
    http.Client client,
    Uri uri,
    Map<String, String> headers, {
    required bool own,
  }) async {
    try {
      final response = await client
          .get(uri, headers: headers)
          .timeout(_timeout);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw Exception('HTTP ${response.statusCode} fetching subscription');
      }
      return SubscriptionFetchResult(
        body: decodeBody(response.bodyBytes),
        userinfo: SubscriptionUserinfo.parse(
          _header(response.headers, 'subscription-userinfo'),
        ),
        title: decodeProfileTitle(_header(response.headers, 'profile-title')),
        updateIntervalHours: parseUpdateInterval(
          _header(response.headers, 'profile-update-interval'),
        ),
      );
    } finally {
      if (own) client.close();
    }
  }

  /// Panels with a device limit (Remnawave HWID and similar) return an empty
  /// subscription without these. The id is random per install and only goes
  /// to the subscription server.
  Future<Map<String, String>> _headers() async {
    return {
      'User-Agent': 'Thujia/1.4',
      'Accept': '*/*',
      'x-hwid': await _deviceId(),
      'x-device-os': _osName(),
    };
  }

  Future<String> _deviceId() async {
    final cached = _hwid;
    if (cached != null) return cached;
    try {
      final prefs = await SharedPreferences.getInstance();
      var id = prefs.getString(_hwidKey);
      if (id == null || id.isEmpty) {
        id = const Uuid().v4();
        await prefs.setString(_hwidKey, id);
      }
      return _hwid = id;
    } catch (_) {
      return _hwid = const Uuid().v4();
    }
  }

  static String _osName() {
    if (Platform.isAndroid) return 'Android';
    if (Platform.isIOS) return 'iOS';
    if (Platform.isMacOS) return 'macOS';
    if (Platform.isWindows) return 'Windows';
    if (Platform.isLinux) return 'Linux';
    return Platform.operatingSystem;
  }

  /// Always UTF-8: package:http falls back to latin1 when the server omits
  /// `charset`, which turned flags and Cyrillic names into mojibake.
  static String decodeBody(List<int> bytes) {
    var text = utf8.decode(bytes, allowMalformed: true);
    if (text.startsWith('﻿')) text = text.substring(1);
    return text;
  }

  /// Whole hours, 1 h to 30 days; anything else is ignored.
  static int? parseUpdateInterval(String? raw) {
    final v = double.tryParse(raw?.trim() ?? '');
    if (v == null || !v.isFinite || v <= 0) return null;
    return v.ceil().clamp(1, 720);
  }

  static String? decodeProfileTitle(String? raw) {
    var v = raw?.trim() ?? '';
    if (v.isEmpty) return null;
    if (v.toLowerCase().startsWith('base64:')) {
      try {
        v = utf8.decode(
          base64.decode(base64.normalize(v.substring(7).trim())),
          allowMalformed: true,
        );
      } catch (_) {
        return null;
      }
    }
    v = v.replaceAll(RegExp(r'[\x00-\x1f\x7f]'), ' ').trim();
    if (v.isEmpty) return null;
    return v.length > 64 ? v.substring(0, 64) : v;
  }

  static String? _header(Map<String, String> headers, String name) {
    final want = name.toLowerCase();
    for (final e in headers.entries) {
      if (e.key.toLowerCase() == want) return e.value;
    }
    return null;
  }
}
