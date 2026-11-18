import 'package:vpn_mastery/features/vpn/core_router.dart';
import 'package:vpn_mastery/l10n/app_strings.dart';
import 'package:vpn_mastery/models/profile.dart';
import 'package:vpn_mastery/services/connect_trace.dart';
import 'package:vpn_mastery/utils/display_labels.dart';

/// Human-readable connect log lines for the home-card stepper.
class ConnectNarration {
  ConnectNarration(this.t, this.profile, this.core);

  final AppStrings t;
  final Profile profile;
  final VpnCoreId core;

  String get _host {
    final h = profile.server.trim();
    if (h.isEmpty) return core.label;
    if (profile.serverPort <= 0) return h;
    return '$h:${profile.serverPort}';
  }

  String get _room {
    final room = '${profile.outbound['room'] ?? profile.server}'.trim();
    return room.isEmpty ? profile.server : room;
  }

  ConnectLogLine mode() {
    final proto = profile.protocol.label;
    final transport = DisplayLabels.transportBadge(profile);
    return ConnectLogLine(
      tag: t.connectLogTagNet,
      text: t.connectLogMode(proto, transport),
      kind: ConnectLogKind.ok,
    );
  }

  ConnectLogLine node() {
    if (core == VpnCoreId.olcrtc) {
      return ConnectLogLine(
        tag: core.label,
        text: t.connectLogOlcrtcRoom(_room),
      );
    }
    return ConnectLogLine(
      tag: t.connectLogTagNode,
      text: t.connectLogNode(_host),
    );
  }

  ConnectLogLine starting() => ConnectLogLine(
    tag: core.label,
    text: t.connectLogStarting(core.label),
    kind: ConnectLogKind.wait,
  );

  ConnectLogLine started() => ConnectLogLine(
    tag: core.label,
    text: t.connectLogStarted(core.label),
    kind: ConnectLogKind.ok,
  );

  ConnectLogLine waiting() => ConnectLogLine(
    tag: core.label,
    text: _waitingText(),
    kind: ConnectLogKind.wait,
  );

  ConnectLogLine up() => ConnectLogLine(
    tag: t.connectLogTagNet,
    text: t.connectLogUp(core.label),
    kind: ConnectLogKind.ok,
  );

  ConnectLogLine fail(String raw) => ConnectLogLine(
    tag: core.label,
    text: raw.trim().isEmpty ? t.connectLogFailed : raw.trim(),
    kind: ConnectLogKind.error,
  );

  ConnectLogLine probing([String detail = '']) => ConnectLogLine(
    tag: t.connectLogTagNet,
    text: t.connectLogProbing(detail).trim(),
    kind: ConnectLogKind.wait,
  );

  ConnectLogLine probeOk() => ConnectLogLine(
    tag: t.connectLogTagNet,
    text: t.connectLogProbeOk,
    kind: ConnectLogKind.ok,
  );

  ConnectLogLine picked(String name, String detail) => ConnectLogLine(
    tag: t.connectLogTagNode,
    text: t.connectLogPicked(name, detail),
    kind: ConnectLogKind.ok,
  );

  ConnectLogLine verifying() => ConnectLogLine(
    tag: t.connectLogTagNet,
    text: t.connectLogVerifying,
    kind: ConnectLogKind.wait,
  );

  ConnectLogLine verified() => ConnectLogLine(
    tag: t.connectLogTagNet,
    text: t.connectLogVerified,
    kind: ConnectLogKind.ok,
  );

  String _waitingText() => switch (core) {
    VpnCoreId.olcrtc => t.connectLogOlcrtcWait,
    VpnCoreId.amneziaWg => t.connectLogAwgWait,
    VpnCoreId.xray => t.connectLogXrayWait,
    VpnCoreId.trusttunnel => t.connectLogTtWait,
    VpnCoreId.mieru => t.connectLogMieruWait,
    VpnCoreId.qwdtt => t.connectLogQwdttWait,
    VpnCoreId.csqtt => t.connectLogCsqttWait,
    VpnCoreId.openflux => t.connectLogOpenfluxWait,
    VpnCoreId.mihomo => t.connectLogMihomoWait,
    VpnCoreId.singbox => t.connectLogSingboxWait(profile.protocol.label),
    VpnCoreId.telegram => t.connectLogStarting(core.label),
  };
}
