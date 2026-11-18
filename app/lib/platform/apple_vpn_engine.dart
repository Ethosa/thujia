import 'package:vpn_mastery/platform/android_vpn_engine.dart';
import 'package:vpn_mastery/services/through_http_probe.dart';
import 'package:vpn_mastery/services/through_probe_result.dart';

/// Same method/event channels as Android; native Swift implements them.
class AppleVpnEngine extends AndroidVpnEngine {
  AppleVpnEngine({super.methods, super.events});

  @override
  Future<ThroughProbeResult> urlTestThrough({
    required String coreId,
    required String configJson,
    required String url,
    int listenPort = 18765,
    bool measureSpeed = false,
    bool measureLatency = true,
    bool useLiveInbound = false,
  }) {
    // Packet Tunnel has no local HTTP inbound in the host app. A live probe
    // uses the OS route after the extension has installed it.
    if (!useLiveInbound) return Future.value(const ThroughProbeResult());
    return probeThroughDirectHttp(
      url: url,
      measureLatency: measureLatency,
      measureSpeed: measureSpeed,
    );
  }
}
