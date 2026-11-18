class NetworkCondition {
  const NetworkCondition({
    this.captive = false,
    this.udpBlocked = false,
    this.dpiLikely = false,
    this.reachable = true,
  });

  final bool captive;
  final bool udpBlocked;
  final bool dpiLikely;
  final bool reachable;

  bool get blocked => captive || !reachable;
}
