import 'package:http/http.dart' as http;
import 'package:vpn_mastery/features/subscription/subscription_userinfo.dart';

class SubscriptionFetchResult {
  const SubscriptionFetchResult({required this.body, this.userinfo});

  final String body;
  final SubscriptionUserinfo? userinfo;
}

class SubscriptionFetcher {
  SubscriptionFetcher({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  Future<SubscriptionFetchResult> fetch(String url) async {
    final uri = Uri.parse(url.trim());
    if (!(uri.isScheme('http') || uri.isScheme('https'))) {
      throw Exception('Subscription URL must be http(s)');
    }
    final response = await _client
        .get(
          uri,
          headers: {
            'User-Agent': 'Thujia/1.4',
            'Accept': '*/*',
          },
        )
        .timeout(const Duration(seconds: 30));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('HTTP ${response.statusCode} fetching subscription');
    }
    final header = _header(
      response.headers,
      'subscription-userinfo',
    );
    return SubscriptionFetchResult(
      body: response.body,
      userinfo: SubscriptionUserinfo.parse(header),
    );
  }

  static String? _header(Map<String, String> headers, String name) {
    final want = name.toLowerCase();
    for (final e in headers.entries) {
      if (e.key.toLowerCase() == want) return e.value;
    }
    return null;
  }
}
