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
      errors.add('$url: $error');
    }
  }
  throw StateError('All subscription sources failed: ${errors.join('; ')}');
}
