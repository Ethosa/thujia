import 'package:flutter/material.dart';
import 'package:vpn_mastery/l10n/app_strings.dart';

void showAppSnack(BuildContext context, String message) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
}

/// Human-readable VPN / import errors. Keep engine dumps out of the card.
String errorMessage(Object e, AppStrings t) {
  final mapped = mapEngineError('$e', t);
  if (mapped != t.friendlyError) return mapped;
  final raw = e.toString().trim();
  final lower = raw.toLowerCase();
  if (lower.contains('subscription url must be http')) {
    return t.invalidSubscriptionUrl;
  }
  if (RegExp(r'http \d{3} fetching subscription').hasMatch(lower)) {
    return t.subscriptionLoadFailed;
  }
  if (e is FormatException) {
    return t.invalidSubscriptionData;
  }
  if (e is Exception) {
    final s = e.toString();
    const prefix = 'Exception: ';
    if (s.startsWith(prefix)) {
      final rest = s.substring(prefix.length).trim();
      final userMessages = {
        t.pasteUrlHint,
        t.noNodes,
        t.emptySubs,
        t.noNodeSelected,
        t.unsupportedProtocol,
        t.coreNotReady,
        t.coreNotReadyAwg,
        t.coreProtocolMismatch,
        t.panelInboundNotClient,
        t.mtprotoTelegramMissing,
        t.desktopNeedsAdmin,
        t.desktopSidecarMissing,
        t.desktopSocksPortBusy,
        t.engineStartFailed,
        t.incompleteCredentials,
        t.awgNeedsSidecar,
        t.qwdttConnectFailed,
        t.mieruConnectFailed,
        t.olcrtcConnectFailed,
        t.proxyNotResponding,
        t.backupInvalid,
      };
      if (userMessages.contains(rest)) return rest;
    }
  }
  return t.friendlyError;
}

String mapEngineError(String raw, AppStrings t) {
  final l = raw.toLowerCase();
  if (l.contains('needsadministrator') || l.contains('access is denied')) {
    return t.desktopNeedsAdmin;
  }
  if (l.contains('sidecarmissing')) {
    return t.desktopSidecarMissing;
  }
  if (l.contains('socks port') && l.contains('already in use')) {
    return t.desktopSocksPortBusy;
  }
  if (l.contains('amneziawg') ||
      l.contains('amnezia junk') ||
      l.contains('no amneziawg-go')) {
    return t.awgNeedsSidecar;
  }
  if (l.contains('qwdtt') || l.contains('wdtt')) {
    return t.qwdttConnectFailed;
  }
  if (l.contains('csqtt')) {
    return t.csqttConnectFailed;
  }
  if (l.contains('openflux')) {
    return t.openfluxConnectFailed;
  }
  if (l.contains('mieru')) {
    return t.mieruConnectFailed;
  }
  if (l.contains('olcrtc')) {
    return t.olcrtcConnectFailed;
  }
  if (l.contains('missing credentials') ||
      l.contains('missing peer') ||
      l.contains('missing provider') ||
      l.contains('awg profile missing')) {
    return t.incompleteCredentials;
  }
  if (l.contains('proxy not responding')) {
    return t.proxyNotResponding;
  }
  if (l.contains('exited immediately') ||
      l.contains('exited during startup') ||
      l.contains('bad state:') ||
      l.contains('fatal')) {
    return t.engineStartFailed;
  }
  return t.friendlyError;
}
