import 'package:vpn_mastery/features/vpn/core_router.dart';

enum ConnectLogKind { info, ok, wait, error }

class ConnectLogLine {
  const ConnectLogLine({
    required this.tag,
    required this.text,
    this.kind = ConnectLogKind.info,
  });

  final String tag;
  final String text;
  final ConnectLogKind kind;
}

/// Protocol pipeline shown on the home card. VPN permission / DNS are not steps.
enum ConnectStepId { probe, pick, start, handshake, ready }

enum ConnectStepPhase { pending, active, done, failed }

class ConnectStepState {
  const ConnectStepState({required this.id, required this.phase, this.detail});

  final ConnectStepId id;
  final ConnectStepPhase phase;
  final String? detail;

  ConnectStepState copyWith({ConnectStepPhase? phase, String? detail}) {
    return ConnectStepState(
      id: id,
      phase: phase ?? this.phase,
      detail: detail ?? this.detail,
    );
  }
}

class ConnectTrace {
  const ConnectTrace({
    required this.core,
    required this.host,
    required this.steps,
    required this.lines,
  });

  final VpnCoreId core;
  final String host;
  final List<ConnectStepState> steps;
  final List<ConnectLogLine> lines;

  String get coreLabel => core.label;

  /// Where the protocol actually waits after start().
  String get waitLabel => switch (core) {
    VpnCoreId.olcrtc || VpnCoreId.amneziaWg => 'Handshake',
    VpnCoreId.trusttunnel => 'CONNECT',
    VpnCoreId.xray ||
    VpnCoreId.mieru ||
    VpnCoreId.qwdtt ||
    VpnCoreId.csqtt ||
    VpnCoreId.openflux ||
    VpnCoreId.mihomo => 'SOCKS',
    VpnCoreId.singbox => 'TUN',
    VpnCoreId.telegram => core.label,
  };

  static const _maxLines = 12;

  factory ConnectTrace.start({
    required VpnCoreId core,
    required String host,
    bool smart = false,
  }) {
    final ids = smart
        ? const [
            ConnectStepId.probe,
            ConnectStepId.pick,
            ConnectStepId.handshake,
            ConnectStepId.ready,
          ]
        : const [
            ConnectStepId.start,
            ConnectStepId.handshake,
            ConnectStepId.ready,
          ];
    return ConnectTrace(
      core: core,
      host: host,
      steps: [
        for (final id in ids)
          ConnectStepState(id: id, phase: ConnectStepPhase.pending),
      ],
      lines: const [],
    );
  }

  bool get isSmart => hasStep(ConnectStepId.probe);

  bool hasStep(ConnectStepId id) => steps.any((s) => s.id == id);

  ConnectStepId? get activeId {
    for (final s in steps) {
      if (s.phase == ConnectStepPhase.active) return s.id;
    }
    return null;
  }

  ConnectStepId? get failedId {
    for (final s in steps) {
      if (s.phase == ConnectStepPhase.failed) return s.id;
    }
    return null;
  }

  bool get allDone => steps.every((s) => s.phase == ConnectStepPhase.done);

  /// Never throws: panels and cores disagree about which steps exist, and a
  /// missing id must not crash the connect panel.
  ConnectStepState step(ConnectStepId id) {
    for (final s in steps) {
      if (s.id == id) return s;
    }
    return ConnectStepState(id: id, phase: ConnectStepPhase.pending);
  }

  ConnectTrace addLog(ConnectLogLine log) {
    return ConnectTrace(
      core: core,
      host: host,
      steps: steps,
      lines: _push(log),
    );
  }

  ConnectTrace withSession({VpnCoreId? core, String? host}) {
    return ConnectTrace(
      core: core ?? this.core,
      host: host ?? this.host,
      steps: steps,
      lines: lines,
    );
  }

  ConnectTrace activate(ConnectStepId id, {ConnectLogLine? log}) {
    if (!hasStep(id)) return log == null ? this : addLog(log);
    return _map(id, ConnectStepPhase.active, log: log, pendingAfter: true);
  }

  ConnectTrace complete(ConnectStepId id, {ConnectLogLine? log}) {
    if (!hasStep(id)) return log == null ? this : addLog(log);
    return _map(id, ConnectStepPhase.done, log: log);
  }

  ConnectTrace failActive({ConnectLogLine? log, String? line}) {
    final entry =
        log ??
        (line == null
            ? null
            : ConnectLogLine(
                tag: coreLabel,
                text: line,
                kind: ConnectLogKind.error,
              ));
    final id = activeId;
    if (id == null) {
      return entry == null
          ? this
          : ConnectTrace(
              core: core,
              host: host,
              steps: steps,
              lines: _push(entry),
            );
    }
    return _map(id, ConnectStepPhase.failed, log: entry);
  }

  ConnectTrace finishSuccess({ConnectLogLine? log}) {
    final next = [
      for (final s in steps)
        s.phase == ConnectStepPhase.done
            ? s
            : s.copyWith(phase: ConnectStepPhase.done),
    ];
    return ConnectTrace(
      core: core,
      host: host,
      steps: next,
      lines: log == null ? lines : _push(log),
    );
  }

  /// Native said connecting: start() is done, waiting on protocol handshake.
  ConnectTrace ensureHandshakeWaiting({ConnectLogLine? log}) {
    var t = this;
    if (t.hasStep(ConnectStepId.start) &&
        t.step(ConnectStepId.start).phase != ConnectStepPhase.done) {
      t = t.complete(ConnectStepId.start);
    }
    if (!t.hasStep(ConnectStepId.handshake)) {
      return log == null ? t : t.addLog(log);
    }
    final wait = t.step(ConnectStepId.handshake);
    if (wait.phase == ConnectStepPhase.active) return t;
    return t.activate(ConnectStepId.handshake, log: log);
  }

  ConnectTrace _map(
    ConnectStepId id,
    ConnectStepPhase phase, {
    ConnectLogLine? log,
    bool pendingAfter = false,
  }) {
    final next = [
      for (final s in steps)
        if (s.id == id)
          s.copyWith(phase: phase)
        else if (pendingAfter &&
            s.phase == ConnectStepPhase.active &&
            s.id != id)
          s.copyWith(phase: ConnectStepPhase.pending)
        else
          s,
    ];
    return ConnectTrace(
      core: core,
      host: host,
      steps: next,
      lines: log == null ? lines : _push(log),
    );
  }

  List<ConnectLogLine> _push(ConnectLogLine log) {
    if (log.text.trim().isEmpty) return lines;
    if (lines.isNotEmpty &&
        lines.last.tag == log.tag &&
        lines.last.text == log.text) {
      return lines;
    }
    final next = [...lines, log];
    if (next.length <= _maxLines) return next;
    return next.sublist(next.length - _maxLines);
  }
}
