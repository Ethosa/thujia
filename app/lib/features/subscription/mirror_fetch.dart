import 'package:vpn_mastery/features/subscription/subscription_fetcher.dart';
import 'package:vpn_mastery/features/subscription/subscription_parser.dart';
import 'package:vpn_mastery/models/profile.dart';

class ParsedSubscriptionFetch {
  const ParsedSubscriptionFetch(this.result, this.profiles);
  final SubscriptionFetchResult result;
  final List<Profile> profiles;
}

Future<ParsedSubscriptionFetch> fetchFirstValidSubscription({
  required List<String> urls,
  required Future<SubscriptionFetchResult> Function(String) fetch,
}) async {
  final errors = <String>[];
  for (final url in urls.toSet()) {
    try {
      final result = await fetch(url);
      final profiles = SubscriptionParser.parseSubscription(
        result.body,
        subscriptionUrl: url,
      );
      if (profiles.isEmpty) throw const FormatException('No usable nodes');
      return ParsedSubscriptionFetch(result, profiles);
    } catch (error) {
      errors.add('${_hostOf(url)}: ${redactSubscriptionUrl('$error', url)}');
    }
  }
  throw StateError('All subscription sources failed: ${errors.join('; ')}');
}

String _hostOf(String url) {
  final host = Uri.tryParse(url.trim())?.host ?? '';
  return host.isEmpty ? 'subscription' : host;
}

/// The path and query of a subscription link are the access token: keep
/// them out of error text the user may screenshot or paste into a chat.
String redactSubscriptionUrl(String text, String url) {
  final trimmed = url.trim();
  final uri = Uri.tryParse(trimmed);
  final forms = <String>{
    trimmed,
    if (uri != null) uri.toString(),
    if (uri != null && uri.hasAuthority) '${uri.path}${uri.hasQuery ? '?${uri.query}' : ''}',
  }..removeWhere((f) => f.length < 2 || f == '/');
  var out = text;
  for (final f in forms.toList()..sort((a, b) => b.length - a.length)) {
    out = out.replaceAll(f, '<${_hostOf(url)}>');
  }
  return out;
}
