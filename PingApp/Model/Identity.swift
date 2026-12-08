import CryptoKit
import Foundation

/// Who this Mac is on the network.
struct Identity: Sendable, Equatable {
    var id: String
    var name: String
    var teamCode: String

    var teamHash: String { Identity.hash(teamCode: teamCode) }

    /// A short, stable fingerprint of the team code. The plain code never goes on the wire.
    /// Normalized so "Design Team " and "design team" match.
    static func hash(teamCode: String) -> String {
        let normalized = teamCode.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let digest = SHA256.hash(data: Data("pingapp:v1:\(normalized)".utf8))
        return digest.prefix(8).map { String(format: "%02x", $0) }.joined()
    }
}

/// Lets several instances run side by side on one Mac with separate identities:
/// `open -n Ping.app --args -profile alice`
enum Profile {
    static var name: String? {
        let value = UserDefaults.standard.string(forKey: "profile")?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return (value?.isEmpty ?? true) ? nil : value
    }

    static func makeDefaults() -> UserDefaults {
        if let name, let suite = UserDefaults(suiteName: "dev.ping.PingApp.profile.\(name)") {
            return suite
        }
        return .standard
    }
}

var isRunningTests: Bool {
    ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
}
