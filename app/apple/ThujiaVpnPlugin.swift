import Foundation
import NetworkExtension

#if os(macOS)
import AppKit
import FlutterMacOS
#else
import Flutter
import UIKit
#endif

/// Method/event channels match Android so Dart can share ChannelVpnEngine.
final class ThujiaVpnPlugin: NSObject, FlutterPlugin, FlutterStreamHandler {
    static let methodName = "com.vpnmastery.vpn_mastery/vpn"
    static let eventName = "com.vpnmastery.vpn_mastery/vpn_status"
    static let appGroup = "group.com.vpnmastery.vpn_mastery"

    private var eventSink: FlutterEventSink?
    private var observer: NSObjectProtocol?
    private var diagLines: [String] = []

    static func register(with registrar: FlutterPluginRegistrar) {
        let instance = ThujiaVpnPlugin()
        let methods = FlutterMethodChannel(
            name: methodName,
            binaryMessenger: registrar.messenger()
        )
        registrar.addMethodCallDelegate(instance, channel: methods)
        let events = FlutterEventChannel(
            name: eventName,
            binaryMessenger: registrar.messenger()
        )
        events.setStreamHandler(instance)
    }

    func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
        eventSink = events
        events(statusString())
        return nil
    }

    func onCancel(withArguments arguments: Any?) -> FlutterError? {
        eventSink = nil
        return nil
    }

    func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        switch call.method {
        case "prepare":
            prepare(result: result)
        case "requestNotificationPermission", "areNotificationsEnabled":
            result(true)
        case "openNotificationSettings":
            result(nil)
        case "start":
            let args = call.arguments as? [String: Any] ?? [:]
            start(
                config: args["config"] as? String ?? "",
                coreId: args["coreId"] as? String ?? "singbox",
                result: result
            )
        case "stop":
            stop(result: result)
        case "removeVpnConfigurations":
            removeVpnConfigurations(result: result)
        case "updateNotification", "showVpnAlert", "cancelVpnAlert", "probeStop":
            result(nil)
        case "status":
            result(statusString())
        case "version":
            result(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "unknown")
        case "aboutInfo":
            result(aboutMap())
        case "listInstalledApps":
            result([])
        case "getAppIcon":
            result(nil)
        case "getDiagLogs":
            result(diagLines.joined(separator: "\n"))
        case "clearDiagLogs":
            diagLines.removeAll()
            result(nil)
        case "exportDiagLogs", "shareDiagLogs":
            result(writeDiagFile())
        case "openUri":
            let uri = (call.arguments as? [String: Any])?["uri"] as? String
            openUri(uri)
            result(nil)
        case "urlTestThrough", "urlTestThroughSocks", "urlTestThroughBatch":
            result(["ms": NSNull(), "mbps": NSNull()])
        case "appendDiagLog":
            let args = call.arguments as? [String: Any] ?? [:]
            let level = args["level"] as? String ?? "I"
            let tag = args["tag"] as? String ?? "flutter"
            let message = args["message"] as? String ?? ""
            diagLines.append("\(level)/\(tag): \(message)")
            if diagLines.count > 4000 {
                diagLines.removeFirst(diagLines.count - 4000)
            }
            result(nil)
        case "trafficSnapshot":
            result(["rxBytes": 0, "txBytes": 0])
        case "availableCores":
            result(["singbox", "telegram"])
        default:
            result(FlutterMethodNotImplemented)
        }
    }

    private func bundleId(for coreId: String) -> String {
        let id: String
        switch coreId {
        case "awg", "amneziaWg": id = "awg"
        case "tt": id = "trusttunnel"
        default: id = coreId
        }
        return "com.vpnmastery.vpn_mastery.tunnel.\(id)"
    }

    private func isOwned(_ manager: NETunnelProviderManager) -> Bool {
        let proto = manager.protocolConfiguration as? NETunnelProviderProtocol
        return manager.localizedDescription == "Thujia" &&
            (proto?.providerBundleIdentifier ?? "").hasPrefix(
                "com.vpnmastery.vpn_mastery.tunnel.")
    }

    private func prepare(result: @escaping FlutterResult) {
        NETunnelProviderManager.loadAllFromPreferences { managers, error in
            if let error {
                result(FlutterError(code: "prepare", message: error.localizedDescription, details: nil))
                return
            }
            result(true)
        }
    }

    private func start(config: String, coreId: String, result: @escaping FlutterResult) {
        let targetId = bundleId(for: coreId)
        NETunnelProviderManager.loadAllFromPreferences { managers, error in
            if let error {
                result(FlutterError(code: "start", message: error.localizedDescription, details: nil))
                return
            }
            let manager = managers?.first { mgr in
                let proto = mgr.protocolConfiguration as? NETunnelProviderProtocol
                return self.isOwned(mgr) && proto?.providerBundleIdentifier == targetId
            } ?? NETunnelProviderManager()
            let proto = NETunnelProviderProtocol()
            proto.providerBundleIdentifier = targetId
            proto.serverAddress = "Thujia"
            proto.providerConfiguration = [
                "config": config,
                "coreId": coreId,
            ]
            manager.protocolConfiguration = proto
            manager.localizedDescription = "Thujia"
            manager.isEnabled = true
            manager.saveToPreferences { saveError in
                if let saveError {
                    result(FlutterError(code: "start", message: saveError.localizedDescription, details: nil))
                    return
                }
                manager.loadFromPreferences { _ in
                    do {
                        try manager.connection.startVPNTunnel()
                        self.pushStatus("connected")
                        result(nil)
                    } catch {
                        result(FlutterError(code: "start", message: error.localizedDescription, details: nil))
                    }
                }
            }
        }
    }

    private func stop(result: @escaping FlutterResult) {
        NETunnelProviderManager.loadAllFromPreferences { managers, _ in
            managers?.filter(self.isOwned).forEach { $0.connection.stopVPNTunnel() }
            self.pushStatus("disconnected")
            result(nil)
        }
    }

    private func removeVpnConfigurations(result: @escaping FlutterResult) {
        NETunnelProviderManager.loadAllFromPreferences { managers, error in
            if let error {
                result(FlutterError(code: "remove", message: error.localizedDescription, details: nil))
                return
            }
            let owned = (managers ?? []).filter(self.isOwned)
            let group = DispatchGroup()
            let errorLock = NSLock()
            var firstError: Error?
            for manager in owned {
                group.enter()
                manager.connection.stopVPNTunnel()
                manager.removeFromPreferences { removeError in
                    errorLock.lock()
                    if firstError == nil { firstError = removeError }
                    errorLock.unlock()
                    group.leave()
                }
            }
            group.notify(queue: .main) {
                if let firstError {
                    result(FlutterError(code: "remove", message: firstError.localizedDescription, details: nil))
                } else {
                    self.pushStatus("disconnected")
                    result(nil)
                }
            }
        }
    }

    private func statusString() -> String {
        "disconnected"
    }

    private func pushStatus(_ value: String) {
        DispatchQueue.main.async {
            self.eventSink?(value)
        }
    }

    private func aboutMap() -> [String: Any] {
        let ver = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        let code = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? ""
        #if os(iOS)
        let device = UIDevice.current.model
        let osLabel = "iOS \(UIDevice.current.systemVersion)"
        #else
        let device = "Mac"
        let osLabel = "macOS"
        #endif
        return [
            "appName": "Thujia",
            "packageName": "com.vpnmastery.vpn_mastery",
            "versionName": ver,
            "versionCode": code,
            "libboxVersion": "apple-packet-tunnel",
            "singboxVersion": "apple-packet-tunnel",
            "xrayVersion": "",
            "mihomoVersion": "",
            "awgVersion": "",
            "trusttunnelVersion": "",
            "olcrtcVersion": "",
            "androidSdk": "—",
            "androidRelease": osLabel,
            "device": device,
            "abi": osLabel,
            "abis": osLabel,
            "cores": "sing-box Packet Tunnel (other cores: separate appex when xcframeworks are linked)",
            "protocols": "VLESS · VMess · Trojan · SS · HY2 · WG · Naive",
            "processes": "Thujia · PacketTunnel",
        ]
    }

    private func writeDiagFile() -> String {
        let dir = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: Self.appGroup
        ) ?? FileManager.default.temporaryDirectory
        let url = dir.appendingPathComponent("thujia-diag.txt")
        try? diagLines.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
        return url.path
    }

    private func openUri(_ uri: String?) {
        guard let uri, let url = URL(string: uri) else { return }
        #if os(iOS)
        UIApplication.shared.open(url)
        #else
        NSWorkspace.shared.open(url)
        #endif
    }
}
