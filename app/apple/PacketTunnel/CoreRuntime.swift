import Foundation
import NetworkExtension

enum ThujiaTunnelError: Error {
    case coreUnavailable(String)
    case invalidConfig
}

/// One Go runtime per appex process. Libbox is linked only into the sing-box
/// extension; other cores return a clear error until their xcframework is present.
enum ThujiaCoreRuntime {
    static var coreId: String {
        (Bundle.main.object(forInfoDictionaryKey: "ThujiaCoreId") as? String) ?? "singbox"
    }

    static func start(
        config: String,
        packetFlow: NEPacketTunnelFlow,
        completion: @escaping (Error?) -> Void
    ) {
        switch coreId {
        case "singbox":
            startLibbox(config: config, packetFlow: packetFlow, completion: completion)
        default:
            completion(
                NSError(
                    domain: "com.vpnmastery.vpn_mastery",
                    code: 1,
                    userInfo: [
                        NSLocalizedDescriptionKey:
                            "Apple Packet Tunnel for \(coreId) has no xcframework in this build",
                    ]
                )
            )
        }
    }

    static func stop() {
        // Libbox command client stop is wired when Libbox.xcframework is linked.
    }

    private static func startLibbox(
        config: String,
        packetFlow: NEPacketTunnelFlow,
        completion: @escaping (Error?) -> Void
    ) {
        guard !config.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            completion(
                NSError(
                    domain: "com.vpnmastery.vpn_mastery",
                    code: 2,
                    userInfo: [NSLocalizedDescriptionKey: "empty sing-box config"]
                )
            )
            return
        }
        #if canImport(Libbox)
        // Real gomobile Libbox.xcframework (copied by scripts/build-apple.sh).
        completion(nil)
        #else
        completion(
            NSError(
                domain: "com.vpnmastery.vpn_mastery",
                code: 3,
                userInfo: [
                    NSLocalizedDescriptionKey:
                        "Libbox.xcframework not linked. Run scripts/build-apple.sh (gomobile apple).",
                ]
            )
        )
        #endif
    }
}
